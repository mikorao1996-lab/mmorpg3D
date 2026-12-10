#pragma once

#include <cstdint>
#include <cstddef>

namespace mmorpg3d {
namespace crypto {

/// The size of the digest of SHA-256.
constexpr size_t SHA256_DIGEST_SIZE = 32;

/// The size of the block of SHA-256.
constexpr size_t SHA256_BLOCK_SIZE = 64;

/// The context of SHA-256.
///
/// The context carries the state of the digest, so a caller can hash a
/// message in parts and can copy the state when the same key is used for
/// many messages.
struct Sha256Context {
	uint32_t state[8];
	uint64_t length;
	uint8_t buffer[SHA256_BLOCK_SIZE];
	size_t buffer_length;
};

/// The state of HMAC-SHA256 for one key.
///
/// The two states of the pads of the key are prepared once, so a message
/// costs two digests and not three.
struct HmacSha256Key {
	Sha256Context inner;
	Sha256Context outer;
};

/// Prepares the context of a digest.
void sha256_init(Sha256Context &r_context);

/// Adds a part of a message to the digest.
void sha256_update(Sha256Context &r_context, const uint8_t *p_data, size_t p_length);

/// Finishes the digest and writes it into the buffer.
void sha256_final(Sha256Context &r_context, uint8_t *p_digest);

/// Hashes a whole message.
void sha256_hash(const uint8_t *p_data, size_t p_length, uint8_t *p_digest);

/// Prepares the state of the HMAC of a key.
void hmac_sha256_prepare(HmacSha256Key &r_key, const uint8_t *p_secret, size_t p_length);

/// Computes the HMAC-SHA256 of a message.
void hmac_sha256_compute(
		const HmacSha256Key &p_key,
		const uint8_t *p_message,
		size_t p_length,
		uint8_t *p_mac
);

/// The PBKDF2 of RFC 2898 with HMAC-SHA256.
void pbkdf2_sha256(
		const uint8_t *p_password,
		size_t p_password_length,
		const uint8_t *p_salt,
		size_t p_salt_length,
		uint32_t p_iterations,
		uint8_t *p_output,
		size_t p_output_length
);

} // namespace crypto
} // namespace mmorpg3d
