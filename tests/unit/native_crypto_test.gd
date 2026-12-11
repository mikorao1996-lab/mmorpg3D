extends RefCounted

## The checks of the native cryptography of the project.
##
## The native module of C++ in `native/crypto` and the GDScript of the
## project have to give the same bytes, so the server can use either of them
## without changing the protocol of version 11 and without changing the
## hashes in the database. The checks compare the two implementations byte
## by byte, and they hold the vectors of RFC 7748 for the curve of X25519
## and the vectors of RFC 7914 for the hash of a password.
##
## The checks of the native module are skipped when the module is not
## built, so a machine without the build of the module still runs the suite
## of the project. The skip is printed, so the report of the suite never
## looks like a full pass of the native backend. The environment variable
## MMORPG3D_REQUIRE_NATIVE_CRYPTO turns the skip into a failure, so a
## build that has the module in it never passes the suite by accident.

const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")
const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")

## The number of the random key pairs of the checks of the curve.
const RANDOM_KEY_PAIRS: int = 25

## The number of the iterations of the checks of the hash.
const TEST_ITERATIONS: Array[int] = [1, 2, 10, 1000, 600000]

## The environment variable that turns the missing module into a failure.
const REQUIRE_MODULE_ENV: String = "MMORPG3D_REQUIRE_NATIVE_CRYPTO"

## The vectors of PBKDF2 with HMAC-SHA256 of RFC 7914.
##
## Every vector holds the password, the salt, the number of the iterations
## and the expected key.
const PBKDF2_VECTORS: Array[Dictionary] = [
	{
		"password": "password",
		"salt": "salt",
		"iterations": 1,
		"key": "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b",
	},
	{
		"password": "password",
		"salt": "salt",
		"iterations": 2,
		"key": "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43",
	},
	{
		"password": "password",
		"salt": "salt",
		"iterations": 4096,
		"key": "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a",
	},
]


func run() -> bool:
	if not CryptoBackendType.native_module_loaded():
		print(
			"[NATIVE_CRYPTO_TESTS_SKIPPED] the native crypto module is not built, "
			+ "so the checks of the native backend were skipped"
		)
		push_warning(
			"The native crypto module is not built; the checks of the native backend were skipped"
		)
		if _module_is_required():
			push_error(
				"The native crypto module is required, but it is not built"
			)
			return false
		return true
	if not _check_x25519_vectors():
		return false
	if not _check_x25519_matches_gdscript():
		return false
	if not _check_small_order():
		return false
	if not _check_wrong_size():
		return false
	if not _check_pbkdf2_vectors():
		return false
	if not _check_pbkdf2_matches_gdscript():
		return false
	if not _check_password_hash():
		return false
	if not _check_derived_keys():
		return false
	return true


## Reports whether the module has to be there for the checks.
func _module_is_required() -> bool:
	var value: String = OS.get_environment(REQUIRE_MODULE_ENV).strip_edges().to_lower()
	return value == "1" or value == "true"


## The native module has to hold the vectors of RFC 7748 for X25519.
func _check_x25519_vectors() -> bool:
	var alice_private: PackedByteArray = PackedByteArray(
		"77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a".hex_decode(),
	)
	var bob_private: PackedByteArray = PackedByteArray(
		"5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb".hex_decode(),
	)
	var alice_public_expected: String = (
		"8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
	)
	var bob_public_expected: String = (
		"de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"
	)
	var shared_expected: String = (
		"4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"
	)

	var alice_public: PackedByteArray = CryptoBackendType.native_x25519_public_key(
		alice_private,
	)
	var bob_public: PackedByteArray = CryptoBackendType.native_x25519_public_key(
		bob_private,
	)
	if alice_public.hex_encode() != alice_public_expected:
		push_error("The native public key of X25519 does not match the vector of RFC 7748")
		return false
	if bob_public.hex_encode() != bob_public_expected:
		push_error("The native public key of X25519 does not match the vector of RFC 7748")
		return false

	var secret_alice: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
		alice_private,
		bob_public,
	)
	var secret_bob: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
		bob_private,
		alice_public,
	)
	if secret_alice.hex_encode() != shared_expected:
		push_error("The native shared secret of X25519 does not match the vector of RFC 7748")
		return false
	if secret_bob != secret_alice:
		push_error("The native shared secret of X25519 is not the same on both sides")
		return false
	return true


## The native module and the GDScript of the project have to give the same
## bytes for every key pair.
func _check_x25519_matches_gdscript() -> bool:
	for index: int in range(RANDOM_KEY_PAIRS):
		var private_a: PackedByteArray = Crypto.new().generate_random_bytes(32)
		var private_b: PackedByteArray = Crypto.new().generate_random_bytes(32)

		var public_a_native: PackedByteArray = CryptoBackendType.native_x25519_public_key(
			private_a,
		)
		var public_a_gdscript: PackedByteArray = CryptoBackendType.gdscript_x25519_public_key(
			private_a,
		)
		if public_a_native != public_a_gdscript:
			push_error("The native and the GDScript public keys of X25519 are not equal")
			return false

		var public_b_native: PackedByteArray = CryptoBackendType.native_x25519_public_key(
			private_b,
		)
		var public_b_gdscript: PackedByteArray = CryptoBackendType.gdscript_x25519_public_key(
			private_b,
		)
		if public_b_native != public_b_gdscript:
			push_error("The native and the GDScript public keys of X25519 are not equal")
			return false

		var secret_native: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
			private_a,
			public_b_native,
		)
		var secret_gdscript: PackedByteArray = CryptoBackendType.gdscript_x25519_shared_secret(
			private_a,
			public_b_gdscript,
		)
		if secret_native != secret_gdscript:
			push_error("The native and the GDScript shared secrets of X25519 are not equal")
			return false

		var reverse_native: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
			private_b,
			public_a_native,
		)
		var reverse_gdscript: PackedByteArray = CryptoBackendType.gdscript_x25519_shared_secret(
			private_b,
			public_a_gdscript,
		)
		if reverse_native != reverse_gdscript:
			push_error("The native and the GDScript shared secrets of X25519 are not equal")
			return false
	return true


## A public key of a point of a small order has to be refused by both
## implementations.
func _check_small_order() -> bool:
	var private_key: PackedByteArray = Crypto.new().generate_random_bytes(32)
	var zero_point: PackedByteArray = PackedByteArray()
	zero_point.resize(32)
	var native_secret: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
		private_key,
		zero_point,
	)
	var gdscript_secret: PackedByteArray = CryptoBackendType.gdscript_x25519_shared_secret(
		private_key,
		zero_point,
	)
	if not native_secret.is_empty():
		push_error("The native module accepted a public key of a small order point")
		return false
	if not gdscript_secret.is_empty():
		push_error("The GDScript accepted a public key of a small order point")
		return false
	return true


## A key of the wrong size has to be refused by both implementations.
func _check_wrong_size() -> bool:
	var short_key: PackedByteArray = PackedByteArray()
	short_key.resize(31)
	if not CryptoBackendType.native_x25519_public_key(short_key).is_empty():
		push_error("The native module accepted a private key of the wrong size")
		return false
	if not CryptoBackendType.gdscript_x25519_public_key(short_key).is_empty():
		push_error("The GDScript accepted a private key of the wrong size")
		return false
	var valid_key: PackedByteArray = Crypto.new().generate_random_bytes(32)
	if CryptoBackendType.native_x25519_public_key(valid_key).is_empty():
		push_error("The native module refused a private key of the right size")
		return false
	return true


## The native module has to hold the vectors of PBKDF2 with HMAC-SHA256.
func _check_pbkdf2_vectors() -> bool:
	for vector: Dictionary in PBKDF2_VECTORS:
		var password: PackedByteArray = str(vector["password"]).to_utf8_buffer()
		var salt: PackedByteArray = str(vector["salt"]).to_utf8_buffer()
		var iterations: int = int(vector["iterations"])
		var expected: String = str(vector["key"])
		var native_key: PackedByteArray = CryptoBackendType.native_pbkdf2_sha256(
			password,
			salt,
			iterations,
			32,
		)
		if native_key.hex_encode() != expected:
			push_error(
				"The native PBKDF2 does not match the vector with %d iterations"
				% iterations
			)
			return false
		var gdscript_key: PackedByteArray = CryptoBackendType.gdscript_pbkdf2_sha256(
			password,
			salt,
			iterations,
			32,
		)
		if gdscript_key.hex_encode() != expected:
			push_error(
				"The GDScript PBKDF2 does not match the vector with %d iterations"
				% iterations
			)
			return false
	return true


## The native module and the GDScript of the project have to give the same
## bytes for every number of the iterations.
func _check_pbkdf2_matches_gdscript() -> bool:
	var password: PackedByteArray = "the-password-of-the-character".to_utf8_buffer()
	var salt: PackedByteArray = PackedByteArray(
		"00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff".hex_decode(),
	)
	for iterations: int in TEST_ITERATIONS:
		var native_key: PackedByteArray = CryptoBackendType.native_pbkdf2_sha256(
			password,
			salt,
			iterations,
			32,
		)
		var gdscript_key: PackedByteArray = CryptoBackendType.gdscript_pbkdf2_sha256(
			password,
			salt,
			iterations,
			32,
		)
		if native_key != gdscript_key:
			push_error(
				"The native and the GDScript PBKDF2 are not equal at %d iterations"
				% iterations
			)
			return false
	return true


## The hash of a password has to keep its format, and the bytes of the key
## have to be the bytes of the native key.
func _check_password_hash() -> bool:
	var salt_hex: String = (
		"00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
	)
	var iterations: int = 1000
	var stored: Dictionary = PasswordHasherType.hash_password(
		"the-password-of-the-character",
		salt_hex,
		iterations,
		PasswordHasherType.ALGORITHM_PBKDF2,
	)
	if stored.is_empty():
		push_error("The password hasher did not produce a hash")
		return false
	var expected_prefix: String = "%s$%d$" % [
		PasswordHasherType.ALGORITHM_PBKDF2,
		iterations,
	]
	var hash: String = str(stored.get("hash", ""))
	if not hash.begins_with(expected_prefix):
		push_error("The hash does not carry the algorithm and the iterations")
		return false
	var native_key: PackedByteArray = CryptoBackendType.native_pbkdf2_sha256(
		"the-password-of-the-character".to_utf8_buffer(),
		PackedByteArray(salt_hex.hex_decode()),
		iterations,
		32,
	)
	if hash != "%s%s" % [expected_prefix, native_key.hex_encode()]:
		push_error("The hash of the password does not hold the bytes of the native key")
		return false
	if not PasswordHasherType.verify_password(
		"the-password-of-the-character",
		hash,
		salt_hex,
		PasswordHasherType.ALGORITHM_PBKDF2,
	):
		push_error("The password hasher refused the right password")
		return false
	return true


## The server has to derive the keys of the channel with the native curve
## exactly like the protocol of version 11 derives them.
func _check_derived_keys() -> bool:
	var client_private: PackedByteArray = Crypto.new().generate_random_bytes(32)
	var client_public: PackedByteArray = CryptoBackendType.native_x25519_public_key(
		client_private,
	)
	var server_ephemeral_private: PackedByteArray = Crypto.new().generate_random_bytes(32)
	var server_static_private: PackedByteArray = Crypto.new().generate_random_bytes(32)
	var challenge: PackedByteArray = Crypto.new().generate_random_bytes(32)

	var expected: Dictionary = SecureChannelType.derive_server_keys_with_ephemeral(
		server_ephemeral_private,
		server_static_private,
		client_public,
		challenge,
	)
	if expected.is_empty():
		push_error("The key exchange of the protocol did not produce keys")
		return false

	var ephemeral_secret: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
		server_ephemeral_private,
		client_public,
	)
	var static_secret: PackedByteArray = CryptoBackendType.native_x25519_shared_secret(
		server_static_private,
		client_public,
	)
	var input_key: PackedByteArray = PackedByteArray()
	input_key.append_array(ephemeral_secret)
	input_key.append_array(static_secret)
	var output_key: PackedByteArray = SecureChannelType.hkdf_sha256(
		input_key,
		challenge,
		SecureChannelType.HKDF_INFO.to_utf8_buffer(),
		SecureChannelType.KEY_SIZE * 2,
	)
	if output_key.slice(0, SecureChannelType.KEY_SIZE) != expected["enc_key"]:
		push_error("The native key exchange derived another encryption key")
		return false
	if output_key.slice(SecureChannelType.KEY_SIZE, SecureChannelType.KEY_SIZE * 2) != expected["mac_key"]:
		push_error("The native key exchange derived another authentication key")
		return false

	# The backend of the server has to give the keys of the protocol, and the
	# client of the GDScript has to agree with them.
	var backend_keys: Dictionary = CryptoBackendType.derive_server_keys_with_ephemeral(
		server_ephemeral_private,
		server_static_private,
		client_public,
		challenge,
	)
	if backend_keys.get("enc_key", PackedByteArray()) != expected["enc_key"]:
		push_error("The backend of the server derived another encryption key")
		return false
	if backend_keys.get("mac_key", PackedByteArray()) != expected["mac_key"]:
		push_error("The backend of the server derived another authentication key")
		return false
	if backend_keys.get("server_ephemeral_public_key", PackedByteArray()) != expected["server_ephemeral_public_key"]:
		push_error("The backend of the server derived another ephemeral public key")
		return false

	var server_static_public: PackedByteArray = CryptoBackendType.native_x25519_public_key(
		server_static_private,
	)
	var client_keys: Dictionary = SecureChannelType.derive_client_keys(
		client_private,
		expected["server_ephemeral_public_key"],
		server_static_public,
		challenge,
	)
	if client_keys.is_empty():
		push_error("The client did not derive the keys of the channel")
		return false
	if client_keys.get("enc_key", PackedByteArray()) != expected["enc_key"]:
		push_error("The client and the server derived another encryption key")
		return false
	if client_keys.get("mac_key", PackedByteArray()) != expected["mac_key"]:
		push_error("The client and the server derived another authentication key")
		return false
	return true
