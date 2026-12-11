class_name PasswordHasher
extends RefCounted

## The hash of a password.
##
## The server never stores a password. It stores the hash of it, the salt
## that was used for the hash, and the name of the algorithm, so the
## password can be verified and changed later.
##
## The algorithm of a new hash is Argon2id, the memory hard function of
## RFC 9106, and the algorithm of an old hash is PBKDF2-HMAC-SHA256, which
## is built from the HMAC of Godot and needs nothing but the engine. The
## column `accounts.password_algo` carries the algorithm of the row, so
## both formats can live next to each other and a row is always checked
## with the algorithm it was written with.
##
## The hash of PBKDF2 is written as `pbkdf2_sha256$<iterations>$<hash>`,
## and the hash of Argon2id as `argon2id$v=19$m=<kib>,t=<passes>,p=<lanes>
##$<salt>$<hash>`, so the parameters of the hash travel with it and the
## row does not depend on the settings of the server to be read.
##
## The arithmetic of the hash runs in the native module of the project when
## it is there, and in the GDScript of the project otherwise. PBKDF2 gives
## the same bytes in both, so the hashes of the database stay the same.
## Argon2id needs the native module, and a server without that module
## falls back to PBKDF2 and writes the algorithm of the row, so the server
## never falls over because of a missing build.

const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")
const PROJECT_LOGGER: GDScript = preload("res://shared/logging/project_logger.gd")

## The algorithms of a hash of a password.
const ALGORITHM_PBKDF2: String = "pbkdf2_sha256"
const ALGORITHM_ARGON2ID: String = "argon2id"

## The number of the iterations of the hash of PBKDF2.
##
## The value follows the recommendation for PBKDF2-HMAC-SHA256. The hash of a
## password takes about two seconds on a machine of 2026, so the server does
## not hash a password on every packet, only on a login and on a change.
const DEFAULT_ITERATIONS: int = 600000

const SALT_SIZE_BYTES: int = 32
const KEY_SIZE_BYTES: int = 32
const HASH_SEPARATOR: String = "$"

## The salt of Argon2id.
##
## The size of the salt of RFC 9106 is 16 bytes, and the tag of the hash
## is 32 bytes long.
const ARGON2_SALT_SIZE_BYTES: int = 16
const ARGON2_TAG_SIZE_BYTES: int = 32

## The parameters of Argon2id of the server.
##
## The memory of 19 mebibytes and the three passes are the smallest
## parameters that the recommendation of the year 2026 gives for a server
## that hashes the passwords of the players. The hash costs about sixty
## milliseconds instead of the seconds of the hash of PBKDF2.
const ARGON2_MEMORY_KIB: int = 19456
const ARGON2_TIME_COST: int = 3
const ARGON2_LANES: int = 1

## The version of Argon2id that the server writes.
const ARGON2_VERSION: String = "v=19"

## The report of the missing native module is written once.
static var _argon2id_reported: bool = false


## The algorithm of a new hash of a password.
##
## The result is Argon2id when the native module of the project is there,
## and PBKDF2 when it is not, so a server without the build of the module
## still hashes the passwords of the players.
static func primary_algorithm() -> String:
	if CryptoBackendType.argon2id_available():
		return ALGORITHM_ARGON2ID
	return ALGORITHM_PBKDF2


## The size of the salt of an algorithm.
static func salt_size_bytes(algo: String) -> int:
	if algo == ALGORITHM_ARGON2ID:
		return ARGON2_SALT_SIZE_BYTES
	return SALT_SIZE_BYTES


## A new salt for a hash of a password.
##
## The salt is made in the thread of the server, so the random numbers of
## the engine stay in that thread.
static func new_salt_hex(algo: String = "") -> String:
	var chosen: String = algo
	if chosen.is_empty():
		chosen = primary_algorithm()
	return Crypto.new().generate_random_bytes(
		salt_size_bytes(chosen),
	).hex_encode()


## Hashes a password with a new salt.
##
## The result carries `hash`, `salt`, and `algo`, which are the values
## the account repository stores. The algorithm of the hash is the one of
## the argument, or the algorithm of the server when the argument is
## empty. A hash of Argon2id that the native module cannot compute falls
## back to PBKDF2, and the result carries the algorithm that was really
## used, so the row is always written with the algorithm of its hash.
static func hash_password(
	password: String,
	salt_hex: String = "",
	iterations: int = DEFAULT_ITERATIONS,
	algo: String = "",
) -> Dictionary:
	var chosen: String = algo
	if chosen.is_empty():
		chosen = primary_algorithm()
	if chosen == ALGORITHM_ARGON2ID:
		var result: Dictionary = _hash_password_argon2id(password, salt_hex)
		if not result.is_empty():
			return result
		chosen = ALGORITHM_PBKDF2
	return _hash_password_pbkdf2(password, salt_hex, iterations)


## Verifies a password against a stored hash.
##
## The stored hash carries the algorithm and its parameters, so a row that
## was written with another algorithm or with other parameters is still
## checked the way it was written. The result is false when the hash is
## broken or was written with an algorithm the server does not know.
static func verify_password(
	password: String,
	stored_hash: String,
	stored_salt: String,
	algo: String = "",
) -> bool:
	var parts: PackedStringArray = stored_hash.split(HASH_SEPARATOR)
	if parts.is_empty():
		return false
	var algorithm: String = parts[0]
	if not algo.is_empty() and algo != algorithm:
		return false
	if algorithm == ALGORITHM_ARGON2ID:
		return _verify_password_argon2id(password, parts, stored_salt)
	if algorithm == ALGORITHM_PBKDF2:
		return _verify_password_pbkdf2(password, parts, stored_salt)
	return false


## The hash of a password with Argon2id.
static func _hash_password_argon2id(password: String, salt_hex: String) -> Dictionary:
	var salt: PackedByteArray = PackedByteArray()
	if salt_hex.length() == ARGON2_SALT_SIZE_BYTES * 2:
		salt = PackedByteArray(salt_hex.hex_decode())
	if salt.size() != ARGON2_SALT_SIZE_BYTES:
		salt = Crypto.new().generate_random_bytes(ARGON2_SALT_SIZE_BYTES)
	var tag: PackedByteArray = CryptoBackendType.argon2id(
		password.to_utf8_buffer(),
		salt,
		ARGON2_MEMORY_KIB,
		ARGON2_TIME_COST,
		ARGON2_LANES,
		ARGON2_TAG_SIZE_BYTES,
	)
	if tag.size() != ARGON2_TAG_SIZE_BYTES:
		_report_missing_argon2id()
		return {}
	var parts: PackedStringArray = PackedStringArray([
		ALGORITHM_ARGON2ID,
		ARGON2_VERSION,
		"m=%d,t=%d,p=%d" % [ARGON2_MEMORY_KIB, ARGON2_TIME_COST, ARGON2_LANES],
		Marshalls.raw_to_base64(salt),
		Marshalls.raw_to_base64(tag),
	])
	return {
		"hash": HASH_SEPARATOR.join(parts),
		"salt": salt.hex_encode(),
		"algo": ALGORITHM_ARGON2ID,
	}


## The hash of a password with PBKDF2-HMAC-SHA256.
static func _hash_password_pbkdf2(
	password: String,
	salt_hex: String,
	iterations: int,
) -> Dictionary:
	var salt: PackedByteArray = PackedByteArray()
	if salt_hex.length() == SALT_SIZE_BYTES * 2:
		salt = PackedByteArray(salt_hex.hex_decode())
	if salt.size() != SALT_SIZE_BYTES:
		salt = Crypto.new().generate_random_bytes(SALT_SIZE_BYTES)
	var key: PackedByteArray = _pbkdf2_sha256(
		password.to_utf8_buffer(),
		salt,
		iterations,
		KEY_SIZE_BYTES,
	)
	if key.size() != KEY_SIZE_BYTES:
		return {}
	return {
		"hash": "%s%s%d%s%s" % [
			ALGORITHM_PBKDF2,
			HASH_SEPARATOR,
			iterations,
			HASH_SEPARATOR,
			key.hex_encode(),
		],
		"salt": salt.hex_encode(),
		"algo": ALGORITHM_PBKDF2,
	}


## Checks a password against a hash of Argon2id.
static func _verify_password_argon2id(
	password: String,
	parts: PackedStringArray,
	stored_salt: String,
) -> bool:
	if parts.size() != 5:
		return false
	if parts[1] != ARGON2_VERSION:
		return false
	var parameters: Dictionary = _parse_argon2id_parameters(parts[2])
	if parameters.is_empty():
		return false
	var memory_kib: int = int(parameters.get("m", 0))
	var time_cost: int = int(parameters.get("t", 0))
	var lanes: int = int(parameters.get("p", 0))
	if memory_kib < 8 or time_cost < 1 or lanes < 1:
		return false
	var salt: PackedByteArray = Marshalls.base64_to_raw(parts[3])
	var expected: PackedByteArray = Marshalls.base64_to_raw(parts[4])
	if salt.size() < 8 or expected.size() < 4:
		return false
	if not stored_salt.is_empty() and stored_salt != salt.hex_encode():
		return false
	var tag: PackedByteArray = CryptoBackendType.argon2id(
		password.to_utf8_buffer(),
		salt,
		memory_kib,
		time_cost,
		lanes,
		expected.size(),
	)
	if tag.size() != expected.size():
		_report_missing_argon2id()
		return false
	return Crypto.new().constant_time_compare(tag, expected)


## Checks a password against a hash of PBKDF2-HMAC-SHA256.
static func _verify_password_pbkdf2(
	password: String,
	parts: PackedStringArray,
	stored_salt: String,
) -> bool:
	if parts.size() != 3:
		return false
	if not parts[1].is_valid_int():
		return false
	var iterations: int = int(parts[1])
	if iterations < 1:
		return false
	var salt: PackedByteArray = PackedByteArray(stored_salt.hex_decode())
	if salt.size() != SALT_SIZE_BYTES:
		return false
	var expected: PackedByteArray = PackedByteArray(parts[2].hex_decode())
	if expected.size() != KEY_SIZE_BYTES:
		return false
	var key: PackedByteArray = _pbkdf2_sha256(
		password.to_utf8_buffer(),
		salt,
		iterations,
		KEY_SIZE_BYTES,
	)
	return Crypto.new().constant_time_compare(key, expected)


## The parameters of a hash of Argon2id.
static func _parse_argon2id_parameters(text: String) -> Dictionary:
	var parameters: Dictionary = {}
	for part: String in text.split(",", false):
		var pair: PackedStringArray = part.split("=", false)
		if pair.size() != 2:
			return {}
		if not pair[1].is_valid_int():
			return {}
		parameters[pair[0]] = int(pair[1])
	return parameters


## The PBKDF2 of RFC 2898 with HMAC-SHA256.
##
## The backend of the project runs the arithmetic in the native module when
## it is there, and in the GDScript of the project otherwise. Both give the
## same bytes.
static func _pbkdf2_sha256(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	key_length: int,
) -> PackedByteArray:
	return CryptoBackendType.pbkdf2_sha256(
		password,
		salt,
		iterations,
		key_length,
	)


## Reports that the native module of the project is not there.
##
## The report is written once, so a server without the build of the module
## does not fill its log with the same line on every login.
static func _report_missing_argon2id() -> void:
	if _argon2id_reported:
		return
	_argon2id_reported = true
	PROJECT_LOGGER.log_error(
		"Argon2id is not available; the new hashes of the passwords use PBKDF2"
	)

