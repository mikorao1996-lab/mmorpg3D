class_name CryptoJobs
extends RefCounted

## The heavy arithmetic of the handshake, in one place.
##
## The login of a player costs about two seconds of arithmetic: the hash of
## the password with PBKDF2 and the scalar multiplications of X25519. The
## functions of this class are the pure arithmetic of that work, so they run
## in the threads of the worker pool of the server as well as in the thread
## of the server itself.
##
## A job never reads the repository and never touches the scene: it carries
## the numbers of the work and returns the numbers of the result. The caller
## decides what to do with the result.
##
## The random numbers of a job are made by the caller in the thread of the
## server, so the random source of the engine stays in that thread: the salt
## of a hash and the ephemeral key of an exchange travel with the job.

const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")

## The kinds of the jobs.
const KIND_VERIFY_PASSWORD: String = "verify_password"
const KIND_HASH_PASSWORD: String = "hash_password"
const KIND_CHANGE_PASSWORD: String = "change_password"
const KIND_KEY_EXCHANGE: String = "key_exchange"


## Runs a job and returns its result.
##
## The result of a job of the password carries "verified" or the hash of
## the password, the result of a job of the key exchange carries the keys
## of the channel.
static func run(kind: String, data: Dictionary) -> Dictionary:
	match kind:
		KIND_VERIFY_PASSWORD:
			return _verify_password(data)
		KIND_HASH_PASSWORD:
			return _hash_password(data)
		KIND_CHANGE_PASSWORD:
			return _change_password(data)
		KIND_KEY_EXCHANGE:
			return _key_exchange(data)
	return {"ok": false, "reason": "unknown_job"}


## Checks a password against the hash of an account.
##
## The result carries "verified", so the caller knows whether the
## password of the player is right.
static func _verify_password(data: Dictionary) -> Dictionary:
	var verified: bool = PasswordHasherType.verify_password(
		str(data.get("password", "")),
		str(data.get("stored_hash", "")),
		str(data.get("stored_salt", "")),
		str(data.get("algo", "")),
	)
	return {"ok": true, "verified": verified}


## Hashes a password with the salt of the job.
##
## The salt is made by the caller in the thread of the server, so the
## random numbers of the engine stay in that thread. A job without a salt
## of the right size is refused, because the hasher would have to make a
## random salt in the thread of the pool.
##
## The algorithm of the hash is the one of the job, or the algorithm of the
## server when the job does not name one. The result carries the algorithm
## that was really used, so a hash of PBKDF2 that stands in for a hash of
## Argon2id is written with the algorithm of PBKDF2.
static func _hash_password(data: Dictionary) -> Dictionary:
	var algo: String = str(data.get("algo", ""))
	if algo.is_empty():
		algo = PasswordHasherType.primary_algorithm()
	var salt_hex: String = str(data.get("salt_hex", ""))
	if salt_hex.length() != PasswordHasherType.salt_size_bytes(algo) * 2:
		return {"ok": false, "reason": "password_error"}
	var hash_result: Dictionary = PasswordHasherType.hash_password(
		str(data.get("password", "")),
		salt_hex,
		int(data.get("iterations", PasswordHasherType.DEFAULT_ITERATIONS)),
		algo,
	)
	if hash_result.is_empty():
		return {"ok": false, "reason": "password_error"}
	return {
		"ok": true,
		"hash": str(hash_result.get("hash", "")),
		"salt": str(hash_result.get("salt", "")),
		"algo": str(hash_result.get("algo", "")),
	}


## Checks the old password of an account and hashes the new one.
##
## The order of the checks is the order of the service: a wrong old
## password is refused before the new password is looked at.
static func _change_password(data: Dictionary) -> Dictionary:
	var verified: bool = PasswordHasherType.verify_password(
		str(data.get("old_password", "")),
		str(data.get("stored_hash", "")),
		str(data.get("stored_salt", "")),
		str(data.get("algo", "")),
	)
	if not verified:
		return {"ok": true, "verified": false}
	var new_password: String = str(data.get("new_password", ""))
	if new_password.is_empty():
		return {"ok": true, "verified": true, "reason": "empty_password"}
	var algo: String = str(data.get("new_algo", ""))
	if algo.is_empty():
		algo = PasswordHasherType.primary_algorithm()
	var salt_hex: String = str(data.get("salt_hex", ""))
	if salt_hex.length() != PasswordHasherType.salt_size_bytes(algo) * 2:
		return {"ok": true, "verified": true, "reason": "password_error"}
	var hash_result: Dictionary = PasswordHasherType.hash_password(
		new_password,
		salt_hex,
		int(data.get("iterations", PasswordHasherType.DEFAULT_ITERATIONS)),
		algo,
	)
	if hash_result.is_empty():
		return {"ok": true, "verified": true, "reason": "password_error"}
	return {
		"ok": true,
		"verified": true,
		"hash": str(hash_result.get("hash", "")),
		"salt": str(hash_result.get("salt", "")),
		"algo": str(hash_result.get("algo", "")),
	}


## Derives the keys of the channel of a client.
##
## The server builds the public key of its ephemeral key pair and the two
## shared secrets of the exchange. The random numbers of the engine are
## made by the caller in the thread of the server.
static func _key_exchange(data: Dictionary) -> Dictionary:
	var challenge: PackedByteArray = data.get("challenge", PackedByteArray())
	var keys: Dictionary = CryptoBackendType.derive_server_keys_with_ephemeral(
		data.get("ephemeral_private_key", PackedByteArray()),
		data.get("server_static_private_key", PackedByteArray()),
		data.get("client_public_key", PackedByteArray()),
		challenge,
	)
	if keys.is_empty():
		return {"ok": false, "reason": "key_exchange_failed"}
	return {
		"ok": true,
		"enc_key": keys.get("enc_key", PackedByteArray()),
		"mac_key": keys.get("mac_key", PackedByteArray()),
		"server_ephemeral_public_key": keys.get(
			"server_ephemeral_public_key",
			PackedByteArray(),
		),
		"challenge": challenge,
	}
