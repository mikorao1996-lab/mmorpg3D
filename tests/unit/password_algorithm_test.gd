extends RefCounted

## The checks of the algorithm of a hash of a password.
##
## The server writes Argon2id for a new password and keeps the hashes of
## PBKDF2 that are already in the database. The column
## `accounts.password_algo` carries the algorithm of the row, so the
## checks cover the choice of the algorithm, the two formats of the hash,
## and the fallback to PBKDF2 when the native module of the project is not
## there.

const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")
const CryptoJobsType: GDScript = preload("res://server/crypto/crypto_jobs.gd")

## A hash of PBKDF2 that an older server wrote.
##
## The hash is the one of the password "a-password" with the salt of the
## bytes 0x11 and with the number of the iterations of the production
## path, so the row of an account of the database is still read.
const OLD_PBKDF2_HASH: String = "pbkdf2_sha256$600000$b71b9902deced6acae6a357879f644b9592918074fa62ae81a2e81c16e066769"
const OLD_PBKDF2_SALT: String = "1111111111111111111111111111111111111111111111111111111111111111"

## A hash of Argon2id with the parameters of the server.
##
## The hash is the one of the password "a-password" with the salt of the
## bytes 0x00 to 0x0f, so the format of the hash and the arithmetic of the
## native module are checked against a known value.
const ARGON2ID_HASH: String = "argon2id$v=19$m=19456,t=3,p=1$AAECAwQFBgcICQoLDA0ODw==$Kr1inBMGfFKxs9BtMW779HTYjFzh59ulE36CP45B0ak="
const ARGON2ID_SALT: String = "000102030405060708090a0b0c0d0e0f"


func run() -> bool:
	if not _check_algorithm_of_the_server():
		return false
	if not _check_new_hash_uses_the_algorithm():
		return false
	if not _check_format_of_argon2id():
		return false
	if not _check_old_hash_is_still_read():
		return false
	if not _check_known_hash_of_argon2id():
		return false
	if not _check_job_carries_the_algorithm():
		return false
	if not _check_fallback_of_the_algorithm():
		return false
	return true


## The algorithm of the server has to follow the native module.
func _check_algorithm_of_the_server() -> bool:
	var available: bool = CryptoBackendType.argon2id_available()
	var algo: String = PasswordHasherType.primary_algorithm()
	if available and algo != PasswordHasherType.ALGORITHM_ARGON2ID:
		push_error("The server does not use Argon2id with the native module")
		return false
	if not available and algo != PasswordHasherType.ALGORITHM_PBKDF2:
		push_error("The server does not fall back to PBKDF2 without the module")
		return false
	return true


## A new hash has to carry the algorithm of the server.
func _check_new_hash_uses_the_algorithm() -> bool:
	var algo: String = PasswordHasherType.primary_algorithm()
	var stored: Dictionary = PasswordHasherType.hash_password("a-password")
	if stored.is_empty():
		push_error("The password hasher did not produce a hash")
		return false
	if str(stored.get("algo", "")) != algo:
		push_error("The hash does not carry the algorithm of the server")
		return false
	var hash: String = str(stored.get("hash", ""))
	if not hash.begins_with("%s$" % algo):
		push_error("The hash does not begin with the algorithm of the row")
		return false
	var salt: String = str(stored.get("salt", ""))
	if salt.length() != PasswordHasherType.salt_size_bytes(algo) * 2:
		push_error("The salt of the hash has the wrong size")
		return false
	if not PasswordHasherType.verify_password(
		"a-password",
		hash,
		salt,
		algo,
	):
		push_error("The password hasher refused the right password")
		return false
	return true


## The hash of Argon2id has to carry its parameters, its salt and its hash.
func _check_format_of_argon2id() -> bool:
	if not CryptoBackendType.argon2id_available():
		return true
	var stored: Dictionary = PasswordHasherType.hash_password(
		"a-password",
		"",
		PasswordHasherType.DEFAULT_ITERATIONS,
		PasswordHasherType.ALGORITHM_ARGON2ID,
	)
	if str(stored.get("algo", "")) != PasswordHasherType.ALGORITHM_ARGON2ID:
		push_error("The hash of Argon2id does not carry its algorithm")
		return false
	var parts: PackedStringArray = str(stored.get("hash", "")).split("$")
	if parts.size() != 5:
		push_error("The hash of Argon2id does not carry all its parts")
		return false
	if parts[0] != PasswordHasherType.ALGORITHM_ARGON2ID:
		push_error("The hash of Argon2id does not begin with its algorithm")
		return false
	if parts[1] != PasswordHasherType.ARGON2_VERSION:
		push_error("The hash of Argon2id does not carry its version")
		return false
	var parameters: String = parts[2]
	if not parameters.contains("m=%d" % PasswordHasherType.ARGON2_MEMORY_KIB):
		push_error("The hash of Argon2id does not carry the memory")
		return false
	if not parameters.contains("t=%d" % PasswordHasherType.ARGON2_TIME_COST):
		push_error("The hash of Argon2id does not carry the number of the passes")
		return false
	if not parameters.contains("p=%d" % PasswordHasherType.ARGON2_LANES):
		push_error("The hash of Argon2id does not carry the number of the lanes")
		return false
	var salt: String = str(stored.get("salt", ""))
	if Marshalls.base64_to_raw(parts[3]).hex_encode() != salt:
		push_error("The salt of the hash and the salt of the row are not the same")
		return false
	if Marshalls.base64_to_raw(parts[4]).size() != PasswordHasherType.ARGON2_TAG_SIZE_BYTES:
		push_error("The hash of Argon2id has the wrong size")
		return false
	return true


## A hash of PBKDF2 of an older server has to be read as it is.
func _check_old_hash_is_still_read() -> bool:
	if not PasswordHasherType.verify_password(
		"a-password",
		OLD_PBKDF2_HASH,
		OLD_PBKDF2_SALT,
		PasswordHasherType.ALGORITHM_PBKDF2,
	):
		push_error("The password hasher refused an old hash of PBKDF2")
		return false
	if PasswordHasherType.verify_password(
		"another-password",
		OLD_PBKDF2_HASH,
		OLD_PBKDF2_SALT,
		PasswordHasherType.ALGORITHM_PBKDF2,
	):
		push_error("The password hasher accepted a wrong password of an old hash")
		return false
	if PasswordHasherType.verify_password(
		"a-password",
		OLD_PBKDF2_HASH,
		OLD_PBKDF2_SALT,
		PasswordHasherType.ALGORITHM_ARGON2ID,
	):
		push_error("The password hasher accepted an old hash with another algorithm")
		return false
	return true


## A known hash of Argon2id has to be read as it is.
func _check_known_hash_of_argon2id() -> bool:
	if not CryptoBackendType.argon2id_available():
		return true
	if not PasswordHasherType.verify_password(
		"a-password",
		ARGON2ID_HASH,
		ARGON2ID_SALT,
		PasswordHasherType.ALGORITHM_ARGON2ID,
	):
		push_error("The password hasher refused a known hash of Argon2id")
		return false
	if PasswordHasherType.verify_password(
		"another-password",
		ARGON2ID_HASH,
		ARGON2ID_SALT,
		PasswordHasherType.ALGORITHM_ARGON2ID,
	):
		push_error("The password hasher accepted a wrong password of Argon2id")
		return false
	return true


## A job of the pool has to write the algorithm of the hash in the row.
func _check_job_carries_the_algorithm() -> bool:
	var algo: String = PasswordHasherType.primary_algorithm()
	var salt_hex: String = PasswordHasherType.new_salt_hex(algo)
	var result: Dictionary = CryptoJobsType.run(
		CryptoJobsType.KIND_HASH_PASSWORD,
		{
			"password": "a-password",
			"salt_hex": salt_hex,
			"iterations": PasswordHasherType.DEFAULT_ITERATIONS,
			"algo": algo,
		},
	)
	if not bool(result.get("ok", false)):
		push_error("The job of the pool did not hash the password")
		return false
	if str(result.get("algo", "")) != algo:
		push_error("The job of the pool did not carry the algorithm of the row")
		return false
	if not str(result.get("hash", "")).begins_with("%s$" % algo):
		push_error("The hash of the job does not begin with the algorithm")
		return false
	if str(result.get("salt", "")) != salt_hex:
		push_error("The job of the pool did not use the salt of the job")
		return false
	if not PasswordHasherType.verify_password(
		"a-password",
		str(result.get("hash", "")),
		str(result.get("salt", "")),
		str(result.get("algo", "")),
	):
		push_error("The password hasher refused the hash of the job")
		return false
	return true


## An algorithm that the server does not know has to fall back to PBKDF2.
func _check_fallback_of_the_algorithm() -> bool:
	var stored: Dictionary = PasswordHasherType.hash_password(
		"a-password",
		"",
		PasswordHasherType.DEFAULT_ITERATIONS,
		"argon2_unknown",
	)
	if stored.is_empty():
		push_error("The password hasher did not fall back to PBKDF2")
		return false
	if str(stored.get("algo", "")) != PasswordHasherType.ALGORITHM_PBKDF2:
		push_error("The fallback of the hash does not carry the algorithm of PBKDF2")
		return false
	var hash: String = str(stored.get("hash", ""))
	if not hash.contains("$%d$" % PasswordHasherType.DEFAULT_ITERATIONS):
		push_error("The fallback of the hash does not carry the iterations")
		return false
	if not PasswordHasherType.verify_password(
		"a-password",
		hash,
		str(stored.get("salt", "")),
		str(stored.get("algo", "")),
	):
		push_error("The password hasher refused the hash of the fallback")
		return false
	return true
