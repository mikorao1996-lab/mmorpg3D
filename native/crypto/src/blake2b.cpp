#include "blake2b.h"

#include <cstring>

namespace mmorpg3d {
namespace crypto {

namespace {

/// The initial state of BLAKE2b.
const uint64_t BLAKE2B_IV[8] = {
	0x6a09e667f3bcc908ULL,
	0xbb67ae8584caa73bULL,
	0x3c6ef372fe94f82bULL,
	0xa54ff53a5f1d36f1ULL,
	0x510e527fade682d1ULL,
	0x9b05688c2b3e6c1fULL,
	0x1f83d9abfb41bd6bULL,
	0x5be0cd19137e2179ULL,
};

/// The order of the words of the message in the rounds of BLAKE2b.
const uint8_t BLAKE2B_SIGMA[12][16] = {
	{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 },
	{ 14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3 },
	{ 11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4 },
	{ 7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8 },
	{ 9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13 },
	{ 2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9 },
	{ 12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11 },
	{ 13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10 },
	{ 6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5 },
	{ 10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0 },
	{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 },
	{ 14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3 },
};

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

inline void store64(uint8_t *p_target, uint64_t p_value) {
	for (size_t i = 0; i < 8; ++i) {
		p_target[i] = static_cast<uint8_t>((p_value >> (8 * i)) & 0xFF);
	}
}

inline uint64_t rotr64(uint64_t p_value, unsigned p_count) {
	return (p_value >> p_count) | (p_value << (64 - p_count));
}

/// The round function of BLAKE2b.
inline void blake2b_g(
	uint64_t &r_a,
	uint64_t &r_b,
	uint64_t &r_c,
	uint64_t &r_d,
	uint64_t p_x,
	uint64_t p_y
) {
	r_a = r_a + r_b + p_x;
	r_d = rotr64(r_d ^ r_a, 32);
	r_c = r_c + r_d;
	r_b = rotr64(r_b ^ r_c, 24);
	r_a = r_a + r_b + p_y;
	r_d = rotr64(r_d ^ r_a, 16);
	r_c = r_c + r_d;
	r_b = rotr64(r_b ^ r_c, 63);
}

/// Compresses one block of the message into the state.
void blake2b_compress(
	Blake2bContext &r_context,
	const uint8_t *p_block,
	bool p_last
) {
	uint64_t message[16];
	for (size_t i = 0; i < 16; ++i) {
		message[i] = load64(p_block + i * 8);
	}
	uint64_t v[16];
	for (size_t i = 0; i < 8; ++i) {
		v[i] = r_context.state[i];
		v[i + 8] = BLAKE2B_IV[i];
	}
	v[12] ^= r_context.counter[0];
	v[13] ^= r_context.counter[1];
	if (p_last) {
		v[14] = ~v[14];
	}
	for (size_t round = 0; round < 12; ++round) {
		const uint8_t *sigma = BLAKE2B_SIGMA[round];
		blake2b_g(v[0], v[4], v[8], v[12], message[sigma[0]], message[sigma[1]]);
		blake2b_g(v[1], v[5], v[9], v[13], message[sigma[2]], message[sigma[3]]);
		blake2b_g(v[2], v[6], v[10], v[14], message[sigma[4]], message[sigma[5]]);
		blake2b_g(v[3], v[7], v[11], v[15], message[sigma[6]], message[sigma[7]]);
		blake2b_g(v[0], v[5], v[10], v[15], message[sigma[8]], message[sigma[9]]);
		blake2b_g(v[1], v[6], v[11], v[12], message[sigma[10]], message[sigma[11]]);
		blake2b_g(v[2], v[7], v[8], v[13], message[sigma[12]], message[sigma[13]]);
		blake2b_g(v[3], v[4], v[9], v[14], message[sigma[14]], message[sigma[15]]);
	}
	for (size_t i = 0; i < 8; ++i) {
		r_context.state[i] ^= v[i] ^ v[i + 8];
	}
}

/// Adds the number of the bytes to the counter of the message.
void blake2b_increment(Blake2bContext &r_context, uint64_t p_amount) {
	r_context.counter[0] += p_amount;
	if (r_context.counter[0] < p_amount) {
		r_context.counter[1]++;
	}
}

} // namespace


void blake2b_init(Blake2bContext &r_context, size_t p_digest_length) {
	std::memset(&r_context, 0, sizeof(r_context));
	if (p_digest_length < 1 || p_digest_length > BLAKE2B_DIGEST_SIZE) {
		return;
	}
	for (size_t i = 0; i < 8; ++i) {
		r_context.state[i] = BLAKE2B_IV[i];
	}
	// The parameter block of BLAKE2b: the length of the digest, the length
	// of the key (there is none here), the fanout and the depth.
	r_context.state[0] ^= 0x01010000ULL | static_cast<uint64_t>(p_digest_length);
	r_context.digest_length = p_digest_length;
}


void blake2b_update(Blake2bContext &r_context, const uint8_t *p_data, size_t p_length) {
	if (p_length == 0 || r_context.digest_length == 0) {
		return;
	}
	const size_t left = r_context.buffer_length;
	const size_t fill = BLAKE2B_BLOCK_SIZE - left;
	if (p_length > fill) {
		std::memcpy(r_context.buffer + left, p_data, fill);
		r_context.buffer_length = 0;
		blake2b_increment(r_context, BLAKE2B_BLOCK_SIZE);
		blake2b_compress(r_context, r_context.buffer, false);
		p_data += fill;
		p_length -= fill;
		while (p_length > BLAKE2B_BLOCK_SIZE) {
			blake2b_increment(r_context, BLAKE2B_BLOCK_SIZE);
			blake2b_compress(r_context, p_data, false);
			p_data += BLAKE2B_BLOCK_SIZE;
			p_length -= BLAKE2B_BLOCK_SIZE;
		}
		std::memcpy(r_context.buffer, p_data, p_length);
		r_context.buffer_length = p_length;
		return;
	}
	std::memcpy(r_context.buffer + left, p_data, p_length);
	r_context.buffer_length += p_length;
}


void blake2b_final(Blake2bContext &r_context, uint8_t *p_digest) {
	if (r_context.digest_length == 0) {
		return;
	}
	blake2b_increment(r_context, r_context.buffer_length);
	std::memset(
		r_context.buffer + r_context.buffer_length,
		0,
		BLAKE2B_BLOCK_SIZE - r_context.buffer_length
	);
	r_context.buffer_length = 0;
	blake2b_compress(r_context, r_context.buffer, true);
	uint8_t full[BLAKE2B_DIGEST_SIZE];
	for (size_t i = 0; i < 8; ++i) {
		store64(full + i * 8, r_context.state[i]);
	}
	std::memcpy(p_digest, full, r_context.digest_length);
	std::memset(full, 0, sizeof(full));
}


void blake2b_hash(
	const uint8_t *p_data,
	size_t p_length,
	uint8_t *p_digest,
	size_t p_digest_length
) {
	Blake2bContext context;
	blake2b_init(context, p_digest_length);
	if (context.digest_length == 0) {
		return;
	}
	blake2b_update(context, p_data, p_length);
	blake2b_final(context, p_digest);
}


void blake2b_long(
	uint8_t *p_output,
	size_t p_output_length,
	const uint8_t *p_input,
	size_t p_input_length
) {
	uint8_t length_bytes[4];
	length_bytes[0] = static_cast<uint8_t>(p_output_length & 0xFF);
	length_bytes[1] = static_cast<uint8_t>((p_output_length >> 8) & 0xFF);
	length_bytes[2] = static_cast<uint8_t>((p_output_length >> 16) & 0xFF);
	length_bytes[3] = static_cast<uint8_t>((p_output_length >> 24) & 0xFF);

	if (p_output_length <= BLAKE2B_DIGEST_SIZE) {
		Blake2bContext context;
		blake2b_init(context, p_output_length);
		if (context.digest_length == 0) {
			return;
		}
		blake2b_update(context, length_bytes, sizeof(length_bytes));
		blake2b_update(context, p_input, p_input_length);
		blake2b_final(context, p_output);
		return;
	}

	uint8_t out_buffer[BLAKE2B_DIGEST_SIZE];
	uint8_t in_buffer[BLAKE2B_DIGEST_SIZE];
	Blake2bContext context;
	blake2b_init(context, BLAKE2B_DIGEST_SIZE);
	blake2b_update(context, length_bytes, sizeof(length_bytes));
	blake2b_update(context, p_input, p_input_length);
	blake2b_final(context, out_buffer);

	std::memcpy(p_output, out_buffer, BLAKE2B_DIGEST_SIZE / 2);
	p_output += BLAKE2B_DIGEST_SIZE / 2;
	size_t to_produce = p_output_length - BLAKE2B_DIGEST_SIZE / 2;
	while (to_produce > BLAKE2B_DIGEST_SIZE) {
		std::memcpy(in_buffer, out_buffer, BLAKE2B_DIGEST_SIZE);
		blake2b_hash(in_buffer, BLAKE2B_DIGEST_SIZE, out_buffer, BLAKE2B_DIGEST_SIZE);
		std::memcpy(p_output, out_buffer, BLAKE2B_DIGEST_SIZE / 2);
		p_output += BLAKE2B_DIGEST_SIZE / 2;
		to_produce -= BLAKE2B_DIGEST_SIZE / 2;
	}
	std::memcpy(in_buffer, out_buffer, BLAKE2B_DIGEST_SIZE);
	blake2b_hash(in_buffer, BLAKE2B_DIGEST_SIZE, out_buffer, to_produce);
	std::memcpy(p_output, out_buffer, to_produce);
	std::memset(out_buffer, 0, sizeof(out_buffer));
	std::memset(in_buffer, 0, sizeof(in_buffer));
}

} // namespace crypto
} // namespace mmorpg3d
