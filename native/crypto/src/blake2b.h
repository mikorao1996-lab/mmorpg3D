#pragma once

#include <cstdint>
#include <cstddef>

namespace mmorpg3d {
namespace crypto {

/// The size of the digest of BLAKE2b.
constexpr size_t BLAKE2B_DIGEST_SIZE = 64;

/// The size of the block of BLAKE2b.
constexpr size_t BLAKE2B_BLOCK_SIZE = 128;

/// The context of BLAKE2b.
///
/// The context carries the state of the digest, so a message can be hashed
/// in parts. Argon2 uses BLAKE2b as its hash function, and it needs the
/// digest of a length that is not the length of the block, so the length of
/// the digest belongs to the context.
struct Blake2bContext {
	uint64_t state[8];
	uint64_t counter[2];
	uint8_t buffer[BLAKE2B_BLOCK_SIZE];
	size_t buffer_length;
	size_t digest_length;
};

/// Prepares the context of a digest of the given length.
///
/// The result is empty when the length of the digest is not between one
/// byte and the size of the digest of BLAKE2b.
void blake2b_init(Blake2bContext &r_context, size_t p_digest_length);

/// Adds a part of a message to the digest.
void blake2b_update(Blake2bContext &r_context, const uint8_t *p_data, size_t p_length);

/// Finishes the digest and writes it into the buffer.
void blake2b_final(Blake2bContext &r_context, uint8_t *p_digest);

/// Hashes a whole message into a digest of the given length.
void blake2b_hash(
	const uint8_t *p_data,
	size_t p_length,
	uint8_t *p_digest,
	size_t p_digest_length
);

/// The variable length hash function H' of Argon2.
///
/// The result carries the length of the wanted digest in front of the
/// message, and the digest is built in pieces when it is longer than the
/// digest of BLAKE2b. The function is the one of RFC 9106.
void blake2b_long(
	uint8_t *p_output,
	size_t p_output_length,
	const uint8_t *p_input,
	size_t p_input_length
);

} // namespace crypto
} // namespace mmorpg3d
