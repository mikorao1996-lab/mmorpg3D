extends RefCounted

## The checks of the hash of a password.
##
## The server never stores a password, so the hash has to hide it, has to
## depend on the salt, and has to tell a right password from a wrong one.
##
## The checks of this file are the checks of the hash of PBKDF2-HMAC-SHA256,
## so they ask for that algorithm by name. The checks of the choice of the
## algorithm and of the hash of Argon2id are in the file of the algorithm of
## the hash of a password.

const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")

## The number of the iterations of the checks.
##
## The checks use a small number of the iterations, so the suite stays fast.
## The format of the hash does not depend on the number of the iterations.
const TEST_ITERATIONS: int = 1000


func run() -> bool:
	if not _check_format():
		return false
	if not _check_salt_matters():
		return false
	if not _check_verify():
		return false
	if not _check_password_is_hidden():
		return false
	if not _check_broken_hash():
		return false
	if not _check_production_iterations():
		return false
	return true


## The hash has to carry the algorithm and the number of the iterations.
func _check_format() -> bool:
	var result: Dictionary = _hash_password("a-password")
	if result.is_empty():
		push_error("The password hasher did not produce a hash")
		return false
	var hash: String = str(result.get("hash", ""))
	var salt: String = str(result.get("salt", ""))
	var algo: String = str(result.get("algo", ""))
	if algo != PasswordHasherType.ALGORITHM_PBKDF2:
		push_error("The password hasher used another algorithm")
		return false
	var expected_prefix: String = "%s$%d$" % [
		PasswordHasherType.ALGORITHM_PBKDF2,
		TEST_ITERATIONS,
	]
	if not hash.begins_with(expected_prefix):
		push_error("The hash does not carry the algorithm and the iterations")
		return false
	if salt.length() != PasswordHasherType.SALT_SIZE_BYTES * 2:
		push_error("The salt of the hash has the wrong size")
		return false
	if hash.contains("a-password"):
		push_error("The hash holds the password")
		return false
	return true


## The same password with another salt has to give another hash.
func _check_salt_matters() -> bool:
	var first: Dictionary = _hash_password("a-password")
	var second: Dictionary = _hash_password("a-password")
	if first["hash"] == second["hash"]:
		push_error("The hash of a password does not depend on the salt")
		return false
	if first["salt"] == second["salt"]:
		push_error("The salt of the hash is always the same")
		return false
	return true


## The right password has to be accepted and the wrong one has to be refused.
func _check_verify() -> bool:
	var stored: Dictionary = _hash_password("a-password")
	if not PasswordHasherType.verify_password(
		"a-password",
		str(stored["hash"]),
		str(stored["salt"]),
		str(stored["algo"]),
	):
		push_error("The password hasher refused the right password")
		return false
	if PasswordHasherType.verify_password(
		"another-password",
		str(stored["hash"]),
		str(stored["salt"]),
		str(stored["algo"]),
	):
		push_error("The password hasher accepted a wrong password")
		return false
	return true


## The hash of a password must not hold the password.
func _check_password_is_hidden() -> bool:
	var password: String = "the-secret-of-the-character"
	var stored: Dictionary = _hash_password(password)
	if str(stored["hash"]).contains(password):
		push_error("The hash holds the password")
		return false
	if str(stored["salt"]).contains(password):
		push_error("The salt holds the password")
		return false
	return true


## A broken hash has to be refused instead of accepted by chance.
func _check_broken_hash() -> bool:
	var stored: Dictionary = _hash_password("a-password")
	if PasswordHasherType.verify_password(
		"a-password",
		"not-a-hash",
		str(stored["salt"]),
		str(stored["algo"]),
	):
		push_error("The password hasher accepted a broken hash")
		return false
	if PasswordHasherType.verify_password(
		"a-password",
		str(stored["hash"]),
		"",
		str(stored["algo"]),
	):
		push_error("The password hasher accepted a hash without a salt")
		return false
	if PasswordHasherType.verify_password(
		"a-password",
		str(stored["hash"]),
		str(stored["salt"]),
		"argon2id",
	):
		push_error("The password hasher accepted a hash of another algorithm")
		return false
	return true


## The hash of the server has to work with the number of the iterations of
## the production path.
func _check_production_iterations() -> bool:
	if PasswordHasherType.DEFAULT_ITERATIONS < 100000:
		push_error("The password hasher uses too few iterations")
		return false
	var stored: Dictionary = PasswordHasherType.hash_password(
		"a-password",
		"",
		PasswordHasherType.DEFAULT_ITERATIONS,
		PasswordHasherType.ALGORITHM_PBKDF2,
	)
	var expected_prefix: String = "$%d$" % PasswordHasherType.DEFAULT_ITERATIONS
	if not str(stored["hash"]).contains(expected_prefix):
		push_error("The hash does not carry the number of the iterations")
		return false
	if not PasswordHasherType.verify_password(
		"a-password",
		str(stored["hash"]),
		str(stored["salt"]),
		str(stored["algo"]),
	):
		push_error("The password hasher refused the right password")
		return false
	return true


## A hash of PBKDF2 with the number of the iterations of the checks.
func _hash_password(password: String) -> Dictionary:
	return PasswordHasherType.hash_password(
		password,
		"",
		TEST_ITERATIONS,
		PasswordHasherType.ALGORITHM_PBKDF2,
	)
