#pragma once

#include <cstdint>
#include <cstddef>

namespace mmorpg3d {
namespace crypto {

/// The size of the keys and of the shared secrets of X25519.
constexpr size_t X25519_KEY_SIZE = 32;

/// The size of the salt of PBKDF2.
constexpr size_t PBKDF2_SALT_SIZE = 32;

/// The size of the derived key of PBKDF2.
constexpr size_t PBKDF2_KEY_SIZE = 32;

} // namespace crypto
} // namespace mmorpg3d
