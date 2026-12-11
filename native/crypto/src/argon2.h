#pragma once

#include <cstdint>
#include <cstddef>

namespace mmorpg3d {
namespace crypto {

/// The size of a block of the memory of Argon2.
constexpr size_t ARGON2_BLOCK_SIZE = 1024;

/// The number of the words of 64 bits in a block of Argon2.
constexpr size_t ARGON2_QWORDS_IN_BLOCK = ARGON2_BLOCK_SIZE / 8;

/// The number of the slices of the memory of Argon2.
constexpr size_t ARGON2_SYNC_POINTS = 4;

/// The number of the addresses in one block of addresses.
constexpr size_t ARGON2_ADDRESSES_IN_BLOCK = 128;

/// The length of the first hash of Argon2.
constexpr size_t ARGON2_PREHASH_DIGEST_LENGTH = 64;

/// The length of the seed of the first blocks of Argon2.
constexpr size_t ARGON2_PREHASH_SEED_LENGTH = ARGON2_PREHASH_DIGEST_LENGTH + 8;

/// The version of Argon2 that this module computes.
constexpr uint32_t ARGON2_VERSION_13 = 0x13;

/// The types of Argon2.
///
/// Argon2d and Argon2i are the two first variants of the function, and
/// Argon2id is the mix of them that the protocol uses.
enum Argon2Type {
	ARGON2_TYPE_D = 0,
	ARGON2_TYPE_I = 1,
	ARGON2_TYPE_ID = 2,
};

/// A block of the memory of Argon2.
struct Argon2Block {
	uint64_t words[ARGON2_QWORDS_IN_BLOCK];
};

/// Computes the tag of Argon2.
///
/// The function is the one of RFC 9106 with the version 0x13 of the
/// function. The result is false when the parameters are not allowed, so a
/// caller never writes a half computed tag into a database.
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
);

} // namespace crypto
} // namespace mmorpg3d
