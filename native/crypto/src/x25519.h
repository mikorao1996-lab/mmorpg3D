#pragma once

#include "crypto_types.h"

namespace mmorpg3d {
namespace crypto {

/// Computes the public key of a private key of X25519.
///
/// The private key is clamped the way the function of RFC 7748 asks for it.
/// The result is empty when the private key is not 32 bytes long.
bool x25519_public_key(const uint8_t *p_private_key, uint8_t *p_public_key);

/// Computes the shared secret of X25519.
///
/// The result is false when the private key or the public key of the peer is
/// not 32 bytes long, or when the secret is the all zero secret of a point of
/// a small order: such a secret is readable for everyone, so the channel on
/// it would protect nothing.
bool x25519_shared_secret(
		const uint8_t *p_private_key,
		const uint8_t *p_peer_public_key,
		uint8_t *p_shared_secret
);

} // namespace crypto
} // namespace mmorpg3d
