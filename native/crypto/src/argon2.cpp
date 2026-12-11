#include "argon2.h"
#include "blake2b.h"

#include <cstring>
#include <vector>

namespace mmorpg3d {
namespace crypto {

namespace {

/// The state of the filling of the memory.
struct Argon2Instance {
	uint32_t memory_blocks;
	uint32_t segment_length;
	uint32_t lane_length;
	uint32_t lanes;
	uint32_t passes;
	uint32_t type;
	std::vector<Argon2Block> memory;
};

/// The place of a block in the memory of Argon2.
struct Argon2Position {
	uint32_t pass;
	uint32_t lane;
	uint32_t slice;
	uint32_t index;
};

inline uint64_t rotr64(uint64_t p_value, unsigned p_count) {
	return (p_value >> p_count) | (p_value << (64 - p_count));
}

inline void store32(uint8_t *p_target, uint32_t p_value) {
	p_target[0] = static_cast<uint8_t>(p_value & 0xFF);
	p_target[1] = static_cast<uint8_t>((p_value >> 8) & 0xFF);
	p_target[2] = static_cast<uint8_t>((p_value >> 16) & 0xFF);
	p_target[3] = static_cast<uint8_t>((p_value >> 24) & 0xFF);
}

inline void store64(uint8_t *p_target, uint64_t p_value) {
	for (size_t i = 0; i < 8; ++i) {
		p_target[i] = static_cast<uint8_t>((p_value >> (8 * i)) & 0xFF);
	}
}

inline uint64_t load64(const uint8_t *p_source) {
	return static_cast<uint64_t>(p_source[0]) |
		(static_cast<uint64_t>(p_source[1]) << 8) |
		(static_cast<uint64_t>(p_source[2]) << 16) |
		(static_cast<uint64_t>(p_source[3]) << 24) |
		(static_cast<uint64_t>(p_source[4]) << 32) |
		(static_cast<uint64_t>(p_source[5]) << 40) |
		(static_cast<uint64_t>(p_source[6]) << 48) |
		(static_cast<uint64_t>(p_source[7]) << 56);
}

/// The mix of the two halves of the words of the permutation of Argon2.
inline uint64_t blamka_mix(uint64_t p_x, uint64_t p_y) {
	const uint64_t mask = 0xFFFFFFFFULL;
	const uint64_t product = (p_x & mask) * (p_y & mask);
	return p_x + p_y + 2 * product;
}

/// The round of the permutation of Argon2 over four words.
inline void blamka_g(
	uint64_t &r_a,
	uint64_t &r_b,
	uint64_t &r_c,
	uint64_t &r_d
) {
	r_a = blamka_mix(r_a, r_b);
	r_d = rotr64(r_d ^ r_a, 32);
	r_c = blamka_mix(r_c, r_d);
	r_b = rotr64(r_b ^ r_c, 24);
	r_a = blamka_mix(r_a, r_b);
	r_d = rotr64(r_d ^ r_a, 16);
	r_c = blamka_mix(r_c, r_d);
	r_b = rotr64(r_b ^ r_c, 63);
}


/// The permutation of Argon2 over sixteen words of a row or of a column.
void blamka_round(uint64_t *p_words) {
	uint64_t v0 = p_words[0];
	uint64_t v1 = p_words[1];
	uint64_t v2 = p_words[2];
	uint64_t v3 = p_words[3];
	uint64_t v4 = p_words[4];
	uint64_t v5 = p_words[5];
	uint64_t v6 = p_words[6];
	uint64_t v7 = p_words[7];
	uint64_t v8 = p_words[8];
	uint64_t v9 = p_words[9];
	uint64_t v10 = p_words[10];
	uint64_t v11 = p_words[11];
	uint64_t v12 = p_words[12];
	uint64_t v13 = p_words[13];
	uint64_t v14 = p_words[14];
	uint64_t v15 = p_words[15];

	blamka_g(v0, v4, v8, v12);
	blamka_g(v1, v5, v9, v13);
	blamka_g(v2, v6, v10, v14);
	blamka_g(v3, v7, v11, v15);
	blamka_g(v0, v5, v10, v15);
	blamka_g(v1, v6, v11, v12);
	blamka_g(v2, v7, v8, v13);
	blamka_g(v3, v4, v9, v14);

	p_words[0] = v0;
	p_words[1] = v1;
	p_words[2] = v2;
	p_words[3] = v3;
	p_words[4] = v4;
	p_words[5] = v5;
	p_words[6] = v6;
	p_words[7] = v7;
	p_words[8] = v8;
	p_words[9] = v9;
	p_words[10] = v10;
	p_words[11] = v11;
	p_words[12] = v12;
	p_words[13] = v13;
	p_words[14] = v14;
	p_words[15] = v15;
}

/// Fills a new block of the memory and, in the passes after the first one,
/// mixes the old block of that place into the new one.
void fill_block(
	const Argon2Block &p_previous,
	const Argon2Block &p_reference,
	Argon2Block &r_next,
	bool p_with_xor
) {
	Argon2Block mixed;
	Argon2Block saved;
	for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
		mixed.words[i] = p_reference.words[i] ^ p_previous.words[i];
		saved.words[i] = mixed.words[i];
	}
	if (p_with_xor) {
		for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
			saved.words[i] ^= r_next.words[i];
		}
	}

	// The permutation over the rows of the block.
	for (size_t i = 0; i < 8; ++i) {
		blamka_round(mixed.words + 16 * i);
	}

	// The permutation over the columns of the block.
	for (size_t i = 0; i < 8; ++i) {
		uint64_t column[16];
		for (size_t j = 0; j < 8; ++j) {
			column[2 * j] = mixed.words[2 * i + 16 * j];
			column[2 * j + 1] = mixed.words[2 * i + 16 * j + 1];
		}
		blamka_round(column);
		for (size_t j = 0; j < 8; ++j) {
			mixed.words[2 * i + 16 * j] = column[2 * j];
			mixed.words[2 * i + 16 * j + 1] = column[2 * j + 1];
		}
	}

	for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
		r_next.words[i] = saved.words[i] ^ mixed.words[i];
	}
}

/// Fills the next block of the addresses of the segments that take their
/// addresses from the memory.
void next_addresses(
	Argon2Block &r_address_block,
	Argon2Block &r_input_block,
	const Argon2Block &p_zero_block
) {
	r_input_block.words[6]++;
	fill_block(p_zero_block, r_input_block, r_address_block, false);
	fill_block(p_zero_block, r_address_block, r_address_block, false);
}
/// The place of the block that a new block takes as its reference.
///
/// The result is the column of the block in its lane. The place is spread
/// over the area of the blocks that are ready to be used, with the
/// approximation of RFC 9106.
uint32_t index_alpha(
	const Argon2Instance &p_instance,
	const Argon2Position &p_position,
	uint32_t p_pseudo_random,
	bool p_same_lane
) {
	uint32_t reference_area_size = 0;
	if (p_position.pass == 0) {
		if (p_position.slice == 0) {
			reference_area_size = p_position.index - 1;
		} else if (p_same_lane) {
			reference_area_size =
				p_position.slice * p_instance.segment_length + p_position.index - 1;
		} else {
			reference_area_size = p_position.slice * p_instance.segment_length +
				((p_position.index == 0) ? 0xFFFFFFFFu : 0u);
		}
	} else {
		if (p_same_lane) {
			reference_area_size = p_instance.lane_length -
					p_instance.segment_length + p_position.index - 1;
		} else {
			reference_area_size = p_instance.lane_length -
					p_instance.segment_length +
					((p_position.index == 0) ? 0xFFFFFFFFu : 0u);
		}
	}

	uint64_t relative_position = p_pseudo_random;
	relative_position = relative_position * relative_position >> 32;
	relative_position = reference_area_size - 1 -
			(reference_area_size * relative_position >> 32);

	uint32_t start_position = 0;
	if (p_position.pass != 0) {
		start_position = (p_position.slice == ARGON2_SYNC_POINTS - 1)
				? 0
				: (p_position.slice + 1) * p_instance.segment_length;
	}
	return static_cast<uint32_t>(
		(start_position + relative_position) % p_instance.lane_length
	);
}

/// Fills the segment of one lane of one slice of one pass.
void fill_segment(
	Argon2Instance &p_instance,
	Argon2Position p_position
) {
	Argon2Block address_block;
	Argon2Block input_block;
	Argon2Block zero_block;
	std::memset(&address_block, 0, sizeof(address_block));
	std::memset(&input_block, 0, sizeof(input_block));
	std::memset(&zero_block, 0, sizeof(zero_block));

	const bool data_independent_addressing =
			(p_instance.type == ARGON2_TYPE_I) ||
			(p_instance.type == ARGON2_TYPE_ID && p_position.pass == 0 &&
					p_position.slice < ARGON2_SYNC_POINTS / 2);

	if (data_independent_addressing) {
		input_block.words[0] = p_position.pass;
		input_block.words[1] = p_position.lane;
		input_block.words[2] = p_position.slice;
		input_block.words[3] = p_instance.memory_blocks;
		input_block.words[4] = p_instance.passes;
		input_block.words[5] = p_instance.type;
	}

	uint32_t starting_index = 0;
	if (p_position.pass == 0 && p_position.slice == 0) {
		// The first two blocks of the lane are the seed of the lane.
		starting_index = 2;
		if (data_independent_addressing) {
			next_addresses(address_block, input_block, zero_block);
		}
	}

	uint32_t current_offset = p_position.lane * p_instance.lane_length +
			p_position.slice * p_instance.segment_length + starting_index;
	uint32_t previous_offset = 0;
	if (current_offset % p_instance.lane_length == 0) {
		previous_offset = current_offset + p_instance.lane_length - 1;
	} else {
		previous_offset = current_offset - 1;
	}

	for (uint32_t i = starting_index; i < p_instance.segment_length;
			++i, ++current_offset, ++previous_offset) {
		if (current_offset % p_instance.lane_length == 1) {
			previous_offset = current_offset - 1;
		}

		uint64_t pseudo_random = 0;
		if (data_independent_addressing) {
			if (i % ARGON2_ADDRESSES_IN_BLOCK == 0) {
				next_addresses(address_block, input_block, zero_block);
			}
			pseudo_random = address_block.words[i % ARGON2_ADDRESSES_IN_BLOCK];
		} else {
			pseudo_random = p_instance.memory[previous_offset].words[0];
		}

		uint64_t reference_lane = (pseudo_random >> 32) % p_instance.lanes;
		if (p_position.pass == 0 && p_position.slice == 0) {
			// The other lanes are not ready yet in the first slice.
			reference_lane = p_position.lane;
		}

		p_position.index = i;
		const uint32_t reference_index = index_alpha(
			p_instance,
			p_position,
			static_cast<uint32_t>(pseudo_random & 0xFFFFFFFFu),
			reference_lane == p_position.lane
		);

		Argon2Block &next_block = p_instance.memory[current_offset];
		const Argon2Block &reference_block = p_instance.memory[
				p_instance.lane_length * reference_lane + reference_index
		];
		fill_block(
				p_instance.memory[previous_offset],
				reference_block,
				next_block,
				p_position.pass != 0
		);
	}
}
/// The first hash of Argon2, the hash of all the inputs of the function.
void initial_hash(
	uint8_t *r_hash,
	uint32_t p_lanes,
	uint32_t p_tag_length,
	uint32_t p_memory_kib,
	uint32_t p_time_cost,
	uint32_t p_version,
	uint32_t p_type,
	const uint8_t *p_password,
	size_t p_password_length,
	const uint8_t *p_salt,
	size_t p_salt_length,
	const uint8_t *p_secret,
	size_t p_secret_length,
	const uint8_t *p_associated_data,
	size_t p_associated_data_length
) {
	Blake2bContext context;
	blake2b_init(context, ARGON2_PREHASH_DIGEST_LENGTH);
	uint8_t value[4];

	store32(value, p_lanes);
	blake2b_update(context, value, sizeof(value));
	store32(value, p_tag_length);
	blake2b_update(context, value, sizeof(value));
	store32(value, p_memory_kib);
	blake2b_update(context, value, sizeof(value));
	store32(value, p_time_cost);
	blake2b_update(context, value, sizeof(value));
	store32(value, p_version);
	blake2b_update(context, value, sizeof(value));
	store32(value, p_type);
	blake2b_update(context, value, sizeof(value));

	store32(value, static_cast<uint32_t>(p_password_length));
	blake2b_update(context, value, sizeof(value));
	if (p_password_length > 0) {
		blake2b_update(context, p_password, p_password_length);
	}

	store32(value, static_cast<uint32_t>(p_salt_length));
	blake2b_update(context, value, sizeof(value));
	if (p_salt_length > 0) {
		blake2b_update(context, p_salt, p_salt_length);
	}

	store32(value, static_cast<uint32_t>(p_secret_length));
	blake2b_update(context, value, sizeof(value));
	if (p_secret_length > 0) {
		blake2b_update(context, p_secret, p_secret_length);
	}

	store32(value, static_cast<uint32_t>(p_associated_data_length));
	blake2b_update(context, value, sizeof(value));
	if (p_associated_data_length > 0) {
		blake2b_update(context, p_associated_data, p_associated_data_length);
	}

	blake2b_final(context, r_hash);
}

/// Fills the first two blocks of every lane of the memory.
void fill_first_blocks(
	uint8_t *p_seed,
	Argon2Instance &p_instance
) {
	uint8_t block_bytes[ARGON2_BLOCK_SIZE];
	for (uint32_t lane = 0; lane < p_instance.lanes; ++lane) {
		store32(p_seed + ARGON2_PREHASH_DIGEST_LENGTH, 0);
		store32(p_seed + ARGON2_PREHASH_DIGEST_LENGTH + 4, lane);
		blake2b_long(
				block_bytes,
				ARGON2_BLOCK_SIZE,
				p_seed,
				ARGON2_PREHASH_SEED_LENGTH
		);
		for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
			p_instance.memory[lane * p_instance.lane_length].words[i] =
					load64(block_bytes + i * 8);
		}

		store32(p_seed + ARGON2_PREHASH_DIGEST_LENGTH, 1);
		blake2b_long(
				block_bytes,
				ARGON2_BLOCK_SIZE,
				p_seed,
				ARGON2_PREHASH_SEED_LENGTH
		);
		for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
			p_instance.memory[lane * p_instance.lane_length + 1].words[i] =
					load64(block_bytes + i * 8);
		}
	}
	std::memset(block_bytes, 0, sizeof(block_bytes));
}

} // namespace


bool argon2_hash(
	uint32_t p_type,
	uint32_t p_version,
	uint32_t p_lanes,
	uint32_t p_memory_kib,
	uint32_t p_time_cost,
	uint32_t p_tag_length,
	const uint8_t *p_password,
	size_t p_password_length,
	const uint8_t *p_salt,
	size_t p_salt_length,
	const uint8_t *p_secret,
	size_t p_secret_length,
	const uint8_t *p_associated_data,
	size_t p_associated_data_length,
	uint8_t *p_tag
) {
	if (p_version != ARGON2_VERSION_13) {
		return false;
	}
	if (p_type != ARGON2_TYPE_D && p_type != ARGON2_TYPE_I &&
			p_type != ARGON2_TYPE_ID) {
		return false;
	}
	if (p_lanes < 1 || p_time_cost < 1 || p_tag_length < 4) {
		return false;
	}
	if (p_memory_kib < 8 * p_lanes) {
		return false;
	}

	Argon2Instance instance;
	instance.memory_blocks = p_memory_kib;
	instance.segment_length =
			instance.memory_blocks / (p_lanes * ARGON2_SYNC_POINTS);
	if (instance.segment_length < 1) {
		return false;
	}
	instance.lane_length = instance.segment_length * ARGON2_SYNC_POINTS;
	instance.memory_blocks = instance.lane_length * p_lanes;
	instance.lanes = p_lanes;
	instance.passes = p_time_cost;
	instance.type = p_type;
	instance.memory.assign(instance.memory_blocks, Argon2Block());

	uint8_t seed[ARGON2_PREHASH_SEED_LENGTH];
	std::memset(seed, 0, sizeof(seed));
	initial_hash(
			seed,
			p_lanes,
			p_tag_length,
			p_memory_kib,
			p_time_cost,
			p_version,
			p_type,
			p_password,
			p_password_length,
			p_salt,
			p_salt_length,
			p_secret,
			p_secret_length,
			p_associated_data,
			p_associated_data_length
	);
	fill_first_blocks(seed, instance);
	std::memset(seed, 0, sizeof(seed));

	for (uint32_t pass = 0; pass < instance.passes; ++pass) {
		for (uint32_t slice = 0; slice < ARGON2_SYNC_POINTS; ++slice) {
			for (uint32_t lane = 0; lane < instance.lanes; ++lane) {
				Argon2Position position;
				position.pass = pass;
				position.lane = lane;
				position.slice = slice;
				position.index = 0;
				fill_segment(instance, position);
			}
		}
	}

	Argon2Block final_block = instance.memory[instance.lane_length - 1];
	for (uint32_t lane = 1; lane < instance.lanes; ++lane) {
		const Argon2Block &last =
				instance.memory[lane * instance.lane_length + instance.lane_length - 1];
		for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
			final_block.words[i] ^= last.words[i];
		}
	}
	uint8_t final_bytes[ARGON2_BLOCK_SIZE];
	for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
		store64(final_bytes + i * 8, final_block.words[i]);
	}
	blake2b_long(p_tag, p_tag_length, final_bytes, ARGON2_BLOCK_SIZE);
	std::memset(final_bytes, 0, sizeof(final_bytes));
	return true;
}

} // namespace crypto
} // namespace mmorpg3d
