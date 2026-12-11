#include "argon2.h"
#include "crypto_types.h"
#include "sha256.h"
#include "x25519.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <cstring>

using namespace godot;

/// The native cryptography of the protocol.
///
/// The class carries the arithmetic of the handshake that the server spends
/// most of its CPU time in: the curve of X25519 and the hash of a password
/// with PBKDF2. The GDScript implementation of the protocol stays in the
/// project as the fallback of a server without the module, and both
/// implementations have to give the same bytes.
class NativeCrypto : public RefCounted {
	GDCLASS(NativeCrypto, RefCounted)

protected:
	static void _bind_methods();

public:
	/// The public key of a private key of X25519.
	///
	/// The result is empty when the private key is not 32 bytes long.
	static PackedByteArray x25519_public_key(const PackedByteArray &p_private_key);

	/// The shared secret of X25519.
	///
	/// The result is empty when the private key or the public key of the peer
	/// is not 32 bytes long, or when the secret is the all zero secret of a
	/// point of a small order: such a secret is readable for everyone.
	static PackedByteArray x25519_shared_secret(
			const PackedByteArray &p_private_key,
			const PackedByteArray &p_peer_public_key);

	/// The PBKDF2 of RFC 2898 with HMAC-SHA256.
	///
	/// The result is empty when the number of the iterations is smaller than
	/// one or when the length of the key is not positive.
	static PackedByteArray pbkdf2_sha256(
			const PackedByteArray &p_password,
			const PackedByteArray &p_salt,
			int64_t p_iterations,
			int64_t p_key_length);

	/// The hash of a password with Argon2id.
	///
	/// The result is empty when the parameters are not allowed, so a caller
	/// never writes a half computed hash into a database.
	static PackedByteArray argon2id(
			const PackedByteArray &p_password,
			const PackedByteArray &p_salt,
			int64_t p_memory_kib,
			int64_t p_time_cost,
			int64_t p_lanes,
			int64_t p_tag_length);
};


void NativeCrypto::_bind_methods() {
	ClassDB::bind_static_method(
			"NativeCrypto",
			D_METHOD("x25519_public_key", "private_key"),
			&NativeCrypto::x25519_public_key
	);
	ClassDB::bind_static_method(
			"NativeCrypto",
			D_METHOD("x25519_shared_secret", "private_key", "peer_public_key"),
			&NativeCrypto::x25519_shared_secret
	);
	ClassDB::bind_static_method(
			"NativeCrypto",
			D_METHOD("pbkdf2_sha256", "password", "salt", "iterations", "key_length"),
			&NativeCrypto::pbkdf2_sha256
	);
	ClassDB::bind_static_method(
			"NativeCrypto",
			D_METHOD(
					"argon2id",
					"password",
					"salt",
					"memory_kib",
					"time_cost",
					"lanes",
					"tag_length"
			),
			&NativeCrypto::argon2id
	);
}


PackedByteArray NativeCrypto::x25519_public_key(const PackedByteArray &p_private_key) {
	PackedByteArray result;
	if (p_private_key.size() != static_cast<int64_t>(mmorpg3d::crypto::X25519_KEY_SIZE)) {
		return result;
	}
	result.resize(static_cast<int64_t>(mmorpg3d::crypto::X25519_KEY_SIZE));
	if (!mmorpg3d::crypto::x25519_public_key(p_private_key.ptr(), result.ptrw())) {
		result.clear();
	}
	return result;
}


PackedByteArray NativeCrypto::x25519_shared_secret(
		const PackedByteArray &p_private_key,
		const PackedByteArray &p_peer_public_key
) {
	PackedByteArray result;
	if (p_private_key.size() != static_cast<int64_t>(mmorpg3d::crypto::X25519_KEY_SIZE)) {
		return result;
	}
	if (p_peer_public_key.size() != static_cast<int64_t>(mmorpg3d::crypto::X25519_KEY_SIZE)) {
		return result;
	}
	result.resize(static_cast<int64_t>(mmorpg3d::crypto::X25519_KEY_SIZE));
	if (!mmorpg3d::crypto::x25519_shared_secret(
			p_private_key.ptr(),
			p_peer_public_key.ptr(),
			result.ptrw()
	)) {
		result.clear();
	}
	return result;
}


PackedByteArray NativeCrypto::pbkdf2_sha256(
		const PackedByteArray &p_password,
		const PackedByteArray &p_salt,
		int64_t p_iterations,
		int64_t p_key_length
) {
	PackedByteArray result;
	if (p_iterations < 1 || p_key_length < 1) {
		return result;
	}
	result.resize(p_key_length);
	mmorpg3d::crypto::pbkdf2_sha256(
			p_password.ptr(),
			static_cast<size_t>(p_password.size()),
			p_salt.ptr(),
			static_cast<size_t>(p_salt.size()),
			static_cast<uint32_t>(p_iterations),
			result.ptrw(),
			static_cast<size_t>(p_key_length)
	);
	return result;
}


PackedByteArray NativeCrypto::argon2id(
		const PackedByteArray &p_password,
		const PackedByteArray &p_salt,
		int64_t p_memory_kib,
		int64_t p_time_cost,
		int64_t p_lanes,
		int64_t p_tag_length
) {
	PackedByteArray result;
	if (p_memory_kib < 8 || p_time_cost < 1 || p_lanes < 1 || p_tag_length < 4) {
		return result;
	}
	if (p_salt.size() < 8 || p_salt.size() > 0xFFFFFFFF) {
		return result;
	}
	if (p_password.size() > 0xFFFFFFFF) {
		return result;
	}
	result.resize(p_tag_length);
	if (!mmorpg3d::crypto::argon2_hash(
			mmorpg3d::crypto::ARGON2_TYPE_ID,
			mmorpg3d::crypto::ARGON2_VERSION_13,
			static_cast<uint32_t>(p_lanes),
			static_cast<uint32_t>(p_memory_kib),
			static_cast<uint32_t>(p_time_cost),
			static_cast<uint32_t>(p_tag_length),
			p_password.ptr(),
			static_cast<size_t>(p_password.size()),
			p_salt.ptr(),
			static_cast<size_t>(p_salt.size()),
			nullptr,
			0,
			nullptr,
			0,
			result.ptrw()
	)) {
		result.clear();
	}
	return result;
}


void initialize_crypto_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(NativeCrypto);
}


void uninitialize_crypto_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
}


extern "C" {
GDExtensionBool GDE_EXPORT crypto_extension_init(
		GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_object(p_get_proc_address, p_library, r_initialization);
	init_object.register_initializer(initialize_crypto_module);
	init_object.register_terminator(uninitialize_crypto_module);
	init_object.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_object.init();
}
}
