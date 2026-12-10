#include "sha256.h"

#include <cstring>
#include <vector>

namespace mmorpg3d {
namespace crypto {

namespace {

const uint32_t SHA256_K[64] = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};

inline uint32_t rotr(uint32_t p_value, uint32_t p_bits) {
	return (p_value >> p_bits) | (p_value << (32 - p_bits));
}

inline uint32_t load_be32(const uint8_t *p_bytes) {
	return (static_cast<uint32_t>(p_bytes[0]) << 24)
			| (static_cast<uint32_t>(p_bytes[1]) << 16)
			| (static_cast<uint32_t>(p_bytes[2]) << 8)
			| static_cast<uint32_t>(p_bytes[3]);
}

inline void store_be32(uint8_t *p_bytes, uint32_t p_value) {
	p_bytes[0] = static_cast<uint8_t>((p_value >> 24) & 0xFF);
	p_bytes[1] = static_cast<uint8_t>((p_value >> 16) & 0xFF);
	p_bytes[2] = static_cast<uint8_t>((p_value >> 8) & 0xFF);
	p_bytes[3] = static_cast<uint8_t>(p_value & 0xFF);
}

/// Compresses one block of 64 bytes into the state of the digest.
void sha256_compress(uint32_t *p_state, const uint8_t *p_block) {
	uint32_t w[64];
	for (size_t index = 0; index < 16; index++) {
		w[index] = load_be32(p_block + index * 4);
	}
	for (size_t index = 16; index < 64; index++) {
		const uint32_t s0 = rotr(w[index - 15], 7) ^ rotr(w[index - 15], 18) ^ (w[index - 15] >> 3);
		const uint32_t s1 = rotr(w[index - 2], 17) ^ rotr(w[index - 2], 19) ^ (w[index - 2] >> 10);
		w[index] = w[index - 16] + s0 + w[index - 7] + s1;
	}

	uint32_t a = p_state[0];
	uint32_t b = p_state[1];
	uint32_t c = p_state[2];
	uint32_t d = p_state[3];
	uint32_t e = p_state[4];
	uint32_t f = p_state[5];
	uint32_t g = p_state[6];
	uint32_t h = p_state[7];

	for (size_t index = 0; index < 64; index++) {
		const uint32_t s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
		const uint32_t ch = (e & f) ^ ((~e) & g);
		const uint32_t temp1 = h + s1 + ch + SHA256_K[index] + w[index];
		const uint32_t s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
		const uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
		const uint32_t temp2 = s0 + maj;

		h = g;
		g = f;
		f = e;
		e = d + temp1;
		d = c;
		c = b;
		b = a;
		a = temp1 + temp2;
	}

	p_state[0] += a;
	p_state[1] += b;
	p_state[2] += c;
	p_state[3] += d;
	p_state[4] += e;
	p_state[5] += f;
	p_state[6] += g;
	p_state[7] += h;
}

} // namespace

void sha256_init(Sha256Context &r_context) {
	r_context.state[0] = 0x6a09e667;
	r_context.state[1] = 0xbb67ae85;
	r_context.state[2] = 0x3c6ef372;
	r_context.state[3] = 0xa54ff53a;
	r_context.state[4] = 0x510e527f;
	r_context.state[5] = 0x9b05688c;
	r_context.state[6] = 0x1f83d9ab;
	r_context.state[7] = 0x5be0cd19;
	r_context.length = 0;
	r_context.buffer_length = 0;
}

void sha256_update(Sha256Context &r_context, const uint8_t *p_data, size_t p_length) {
	r_context.length += static_cast<uint64_t>(p_length);

	size_t offset = 0;
	if (r_context.buffer_length > 0) {
		const size_t missing = SHA256_BLOCK_SIZE - r_context.buffer_length;
		const size_t taken = p_length < missing ? p_length : missing;
		memcpy(r_context.buffer + r_context.buffer_length, p_data, taken);
		r_context.buffer_length += taken;
		offset += taken;
		if (r_context.buffer_length < SHA256_BLOCK_SIZE) {
			return;
		}
		sha256_compress(r_context.state, r_context.buffer);
		r_context.buffer_length = 0;
	}

	while (offset + SHA256_BLOCK_SIZE <= p_length) {
		sha256_compress(r_context.state, p_data + offset);
		offset += SHA256_BLOCK_SIZE;
	}

	if (offset < p_length) {
		memcpy(r_context.buffer, p_data + offset, p_length - offset);
		r_context.buffer_length = p_length - offset;
	}
}

void sha256_final(Sha256Context &r_context, uint8_t *p_digest) {
	const uint64_t bit_length = r_context.length * 8;

	uint8_t padding[SHA256_BLOCK_SIZE * 2];
	memset(padding, 0, sizeof(padding));
	padding[0] = 0x80;

	size_t padding_length = (r_context.buffer_length < 56)
			? (56 - r_context.buffer_length)
			: (120 - r_context.buffer_length);
	sha256_update(r_context, padding, padding_length);

	uint8_t length_bytes[8];
	store_be32(length_bytes, static_cast<uint32_t>((bit_length >> 32) & 0xFFFFFFFF));
	store_be32(length_bytes + 4, static_cast<uint32_t>(bit_length & 0xFFFFFFFF));
	sha256_update(r_context, length_bytes, 8);

	for (size_t index = 0; index < 8; index++) {
		store_be32(p_digest + index * 4, r_context.state[index]);
	}
}

void sha256_hash(const uint8_t *p_data, size_t p_length, uint8_t *p_digest) {
	Sha256Context context;
	sha256_init(context);
	sha256_update(context, p_data, p_length);
	sha256_final(context, p_digest);
}

void hmac_sha256_prepare(HmacSha256Key &r_key, const uint8_t *p_secret, size_t p_length) {
	uint8_t block[SHA256_BLOCK_SIZE];
	memset(block, 0, sizeof(block));

	if (p_length > SHA256_BLOCK_SIZE) {
		sha256_hash(p_secret, p_length, block);
	} else {
		memcpy(block, p_secret, p_length);
	}

	uint8_t inner_pad[SHA256_BLOCK_SIZE];
	uint8_t outer_pad[SHA256_BLOCK_SIZE];
	for (size_t index = 0; index < SHA256_BLOCK_SIZE; index++) {
		inner_pad[index] = static_cast<uint8_t>(block[index] ^ 0x36);
		outer_pad[index] = static_cast<uint8_t>(block[index] ^ 0x5C);
	}

	sha256_init(r_key.inner);
	sha256_update(r_key.inner, inner_pad, SHA256_BLOCK_SIZE);
	sha256_init(r_key.outer);
	sha256_update(r_key.outer, outer_pad, SHA256_BLOCK_SIZE);

	memset(block, 0, sizeof(block));
	memset(inner_pad, 0, sizeof(inner_pad));
	memset(outer_pad, 0, sizeof(outer_pad));
}

void hmac_sha256_compute(
		const HmacSha256Key &p_key,
		const uint8_t *p_message,
		size_t p_length,
		uint8_t *p_mac
) {
	Sha256Context inner = p_key.inner;
	sha256_update(inner, p_message, p_length);

	uint8_t inner_digest[SHA256_DIGEST_SIZE];
	sha256_final(inner, inner_digest);

	Sha256Context outer = p_key.outer;
	sha256_update(outer, inner_digest, SHA256_DIGEST_SIZE);
	sha256_final(outer, p_mac);

	memset(inner_digest, 0, sizeof(inner_digest));
}

void pbkdf2_sha256(
		const uint8_t *p_password,
		size_t p_password_length,
		const uint8_t *p_salt,
		size_t p_salt_length,
		uint32_t p_iterations,
		uint8_t *p_output,
		size_t p_output_length
) {
	if (p_iterations < 1 || p_output_length == 0) {
		return;
	}

	HmacSha256Key key;
	hmac_sha256_prepare(key, p_password, p_password_length);

	// The input of a block of RFC 2898 is the salt with the number of the
	// block in its last four bytes.
	std::vector<uint8_t> block_input(p_salt_length + 4);
	if (p_salt_length > 0) {
		memcpy(block_input.data(), p_salt, p_salt_length);
	}
	const size_t message_length = block_input.size();

	uint8_t u[SHA256_DIGEST_SIZE];
	uint8_t result[SHA256_DIGEST_SIZE];
	size_t produced = 0;
	uint32_t block_index = 1;

	while (produced < p_output_length) {
		block_input[message_length - 4] = static_cast<uint8_t>((block_index >> 24) & 0xFF);
		block_input[message_length - 3] = static_cast<uint8_t>((block_index >> 16) & 0xFF);
		block_input[message_length - 2] = static_cast<uint8_t>((block_index >> 8) & 0xFF);
		block_input[message_length - 1] = static_cast<uint8_t>(block_index & 0xFF);

		hmac_sha256_compute(key, block_input.data(), message_length, u);
		memcpy(result, u, SHA256_DIGEST_SIZE);

		for (uint32_t iteration = 1; iteration < p_iterations; iteration++) {
			hmac_sha256_compute(key, u, SHA256_DIGEST_SIZE, u);
			for (size_t index = 0; index < SHA256_DIGEST_SIZE; index++) {
				result[index] = static_cast<uint8_t>(result[index] ^ u[index]);
			}
		}

		const size_t remaining = p_output_length - produced;
		const size_t copied = remaining < SHA256_DIGEST_SIZE ? remaining : SHA256_DIGEST_SIZE;
		memcpy(p_output + produced, result, copied);
		produced += copied;
		block_index++;
	}

	memset(u, 0, sizeof(u));
	memset(result, 0, sizeof(result));
	memset(block_input.data(), 0, block_input.size());
}

} // namespace crypto
} // namespace mmorpg3d
