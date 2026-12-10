class_name PasswordHasher
extends RefCounted

## The hash of a password.
##
## The server never stores a password. It stores the hash of it, the salt
## that was used for the hash, and the name of the algorithm, so the
## password can be verified and changed later.
##
## The algorithm is PBKDF2-HMAC-SHA256, which is built from the HMAC of
## Godot and needs nothing but the engine. Argon2id is the better choice for
## a server that has pgcrypto in its database, and the column
## `accounts.password_algo` carries the algorithm of the row, so both
## formats can live next to each other.
##
## The hash is written as `pbkdf2_sha256$<iterations>$<hash>`, so the
## parameters of the hash travel with it.

const ALGORITHM_PBKDF2: String = "pbkdf2_sha256"
const ALGORITHM_ARGON2ID: String = "argon2id"

## The number of the iterations of the hash.
##
## The value follows the recommendation for PBKDF2-HMAC-SHA256. The hash of a
## password takes about two seconds on a machine of 2026, so the server does
## not hash a password on every packet, only on a login and on a change.
const DEFAULT_ITERATIONS: int = 600000

const SALT_SIZE_BYTES: int = 32
const KEY_SIZE_BYTES: int = 32
const HASH_SEPARATOR: String = "$"


## Hashes a password with a new salt.
##
## The result carries `hash`, `salt`, and `algo`, which are the values
## the account repository stores.
static func hash_password(
	password: String,
	salt_hex: String = "",
	iterations: int = DEFAULT_ITERATIONS,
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


## Verifies a password against a stored hash.
##
## The stored hash carries the algorithm and the number of the iterations, so
## a row that was written with another number of iterations is still checked
## the way it was written. The result is false when the hash is broken or was
## written with an algorithm the server does not know.
static func verify_password(
	password: String,
	stored_hash: String,
	stored_salt: String,
	algo: String = "",
) -> bool:
	var parts: PackedStringArray = stored_hash.split(HASH_SEPARATOR)
	if parts.size() != 3:
		return false
	var algorithm: String = parts[0]
	if not algo.is_empty() and algo != algorithm:
		return false
	if algorithm != ALGORITHM_PBKDF2:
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


## The PBKDF2 of RFC 2898 with HMAC-SHA256.
##
## The bytes of the result are gathered in four words of 64 bits, so the loop
## does not walk the bytes of the hash one by one.
static func _pbkdf2_sha256(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	key_length: int,
) -> PackedByteArray:
	var output: PackedByteArray = PackedByteArray()
	var block_index: int = 1
	while output.size() < key_length:
		output.append_array(_pbkdf2_block(password, salt, iterations, block_index))
		block_index += 1
	return output.slice(0, key_length)


## The block of the PBKDF2 that belongs to a block index.
static func _pbkdf2_block(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	block_index: int,
) -> PackedByteArray:
	var block_input: PackedByteArray = salt.duplicate()
	block_input.append((block_index >> 24) & 0xFF)
	block_input.append((block_index >> 16) & 0xFF)
	block_input.append((block_index >> 8) & 0xFF)
	block_input.append(block_index & 0xFF)

	# The context of the HMAC is built once for the block and reused for
	# every iteration of the loop. A context for every iteration is the
	# part of the loop that does not scale over the threads of the worker
	# pool: the engine builds the context of the digest in its own memory
	# every time, and the threads of the pool fight for that memory. The
	# bytes of the digest are the bytes of the HMAC-SHA256 of the standard,
	# and the unit checks hold a golden hash of the project, so the hash of
	# a password does not change with this.
	var context: HMACContext = HMACContext.new()
	var u: PackedByteArray = _hmac(context, password, block_input)
	var word0: int = u.decode_u64(0)
	var word1: int = u.decode_u64(8)
	var word2: int = u.decode_u64(16)
	var word3: int = u.decode_u64(24)
	for _iteration: int in range(iterations - 1):
		u = _hmac(context, password, u)
		word0 ^= u.decode_u64(0)
		word1 ^= u.decode_u64(8)
		word2 ^= u.decode_u64(16)
		word3 ^= u.decode_u64(24)

	var result: PackedByteArray = PackedByteArray()
	result.resize(KEY_SIZE_BYTES)
	result.encode_u64(0, word0)
	result.encode_u64(8, word1)
	result.encode_u64(16, word2)
	result.encode_u64(24, word3)
	return result


## The HMAC-SHA256 of a message.
##
## The context of the engine does the work in its own code, so the hash of
## a password can run in the threads of the worker pool of the server. The
## context belongs to the block that uses it, and the block belongs to one
## thread, so no thread shares a context with another one.
static func _hmac(
	context: HMACContext,
	key: PackedByteArray,
	message: PackedByteArray,
) -> PackedByteArray:
	context.start(HashingContext.HASH_SHA256, key)
	context.update(message)
	return context.finish()
