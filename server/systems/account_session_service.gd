class_name AccountSessionService
extends RefCounted

## The logins of the players and the characters they own.
##
## The service is the part of the server that owns the name of a player: it
## registers a login with a password, checks the password of a login, lists
## the characters of a login, and opens the character that the player picked.
##
## The service never decides the outcome of the game: it opens a character
## through the service of the characters, which owns the progress and the
## rules of a session.
##
## The hash of a password costs about two seconds of arithmetic, so the
## service works in two steps like the service of the characters: the
## preparation reads the row of the login and returns either a finished
## result or a job that waits for a thread of the worker pool.

const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const CryptoJobsType: GDScript = preload("res://server/crypto/crypto_jobs.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

## The state of a prepared step.
const STATUS_FINISHED: String = "finished"
const STATUS_JOB: String = "job"

## The kinds of the jobs the service waits for.
const PENDING_REGISTER: String = "register"
const PENDING_LOGIN: String = "login"

## The reasons of a refusal.
const REASON_INVALID_LOGIN: String = "invalid_login"
const REASON_LOGIN_TAKEN: String = "login_taken"
const REASON_UNKNOWN_LOGIN: String = "unknown_login"
const REASON_PASSWORD_MISMATCH: String = "password_mismatch"
const REASON_PASSWORD_REQUIRED: String = "password_required"
const REASON_PASSWORD_TOO_SHORT: String = "password_too_short"
const REASON_ACCOUNT_REVOKED: String = "account_revoked"
const REASON_DATABASE_ERROR: String = "database_error"
const REASON_UNKNOWN_CHARACTER: String = "unknown_character"
const REASON_IDENTITY_MISMATCH: String = "identity_mismatch"
const REASON_NOT_YOUR_CHARACTER: String = "not_your_character"
const REASON_INVALID_CHARACTER_NAME: String = "invalid_character_name"

var _login_repository: RefCounted
var _character_service: RefCounted
## The pool of the threads that do the heavy arithmetic of the login.
var _crypto_pool: RefCounted = null
## The jobs of the pool that wait for their result.
var _pending_jobs: Dictionary = {}


func _init(login_repository: RefCounted, character_service: RefCounted) -> void:
	_login_repository = login_repository
	_character_service = character_service


## Sets the pool of the threads that do the heavy arithmetic of the login.
func set_crypto_pool(pool: RefCounted) -> void:
	_crypto_pool = pool


## Registers a login with a password.
##
## The result is either a finished registration, or a job that waits for a
## thread of the worker pool: the hash of the password runs there.
func register_async(login: String, password: String) -> Dictionary:
	var validation_error: String = _validate_registration(login, password)
	if not validation_error.is_empty():
		return {"pending": false, "job_id": -1, "result": _failure(validation_error)}
	var trimmed_login: String = login.strip_edges()
	var load_result: Dictionary = _login_repository.call("load_login", trimmed_login)
	if not bool(load_result.get("ok", false)):
		return {"pending": false, "job_id": -1, "result": _failure(REASON_DATABASE_ERROR)}
	if bool(load_result.get("found", false)):
		return {
			"pending": false,
			"job_id": -1,
			"result": _failure(REASON_LOGIN_TAKEN),
		}
	var prepared: Dictionary = {
		"kind": CryptoJobsType.KIND_HASH_PASSWORD,
		"job_data": {
			"password": password,
			"salt_hex": _new_salt_hex(),
			"iterations": PasswordHasherType.DEFAULT_ITERATIONS,
			"algo": PasswordHasherType.primary_algorithm(),
		},
		"context": {"kind": PENDING_REGISTER, "login": trimmed_login},
	}
	return _submit(prepared)


## Checks the password of a login and returns the characters of it.
##
## The result is either a finished login, or a job that waits for a thread
## of the worker pool: the hash of the password runs there.
func login_async(login: String, password: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty() or trimmed_login.length() > ProtocolConstantsType.MAX_LOGIN_LENGTH:
		return {
			"pending": false,
			"job_id": -1,
			"result": _failure(REASON_INVALID_LOGIN),
		}
	if password.is_empty():
		return {
			"pending": false,
			"job_id": -1,
			"result": _failure(REASON_PASSWORD_REQUIRED),
		}
	var load_result: Dictionary = _login_repository.call("load_login", trimmed_login)
	if not bool(load_result.get("ok", false)):
		return {"pending": false, "job_id": -1, "result": _failure(REASON_DATABASE_ERROR)}
	if not bool(load_result.get("found", false)):
		return {
			"pending": false,
			"job_id": -1,
			"result": _failure(REASON_UNKNOWN_LOGIN),
		}
	var login_row: Dictionary = load_result["login"]
	if not str(login_row.get("revoked_at", "")).is_empty():
		return {
			"pending": false,
			"job_id": -1,
			"result": _failure(REASON_ACCOUNT_REVOKED),
		}
	var prepared: Dictionary = {
		"kind": CryptoJobsType.KIND_VERIFY_PASSWORD,
		"job_data": {
			"password": password,
			"stored_hash": str(login_row.get("password_hash", "")),
			"stored_salt": str(login_row.get("password_salt", "")),
			"algo": str(login_row.get("password_algo", "")),
		},
		"context": {"kind": PENDING_LOGIN, "login": trimmed_login},
	}
	return _submit(prepared)


## Finishes a job of the pool.
##
## The result of the job comes from a thread of the pool, and the service
## writes the login in the thread of the server.
func complete_job(job_id: int, worker_result: Dictionary) -> Dictionary:
	var pending: Dictionary = _pending_jobs.get(job_id, {})
	_pending_jobs.erase(job_id)
	if pending.is_empty():
		return {}
	var kind: String = str(pending.get("kind", ""))
	var context: Dictionary = pending.get("context", {})
	if kind == PENDING_REGISTER:
		return _finish_register(context, worker_result)
	if kind == PENDING_LOGIN:
		return _finish_login(context, worker_result)
	return {}


## Drops a job of the pool that nobody waits for anymore.
func cancel_job(job_id: int) -> void:
	_pending_jobs.erase(job_id)


## Reads the characters of a login.
##
## The list carries the name, the level, and the zone of every character, so
## the screen of the client can show them at once.
func list_characters(login: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return {"ok": false, "reason": REASON_INVALID_LOGIN, "characters": []}
	var list_result: Dictionary = _login_repository.call("list_characters", trimmed_login)
	if not bool(list_result.get("ok", false)):
		return {"ok": false, "reason": REASON_DATABASE_ERROR, "characters": []}
	var rows: Array = list_result.get("characters", [])
	var characters: Array = []
	for row: Variant in rows:
		if not row is Dictionary:
			continue
		var entry: Dictionary = row
		var character_id: String = str(entry.get("character_id", ""))
		if character_id.is_empty():
			continue
		var description: Dictionary = _describe_character(character_id)
		characters.append({
			"character_id": character_id,
			"character_name": str(
				description.get("character_name", entry.get("character_name", ""))
			),
			"level": int(description.get("level", entry.get("level", 1))),
			"zone_id": str(description.get("zone_id", entry.get("zone_id", ""))),
			"class_id": str(description.get("class_id", entry.get("class_id", ""))),
		})
	return {"ok": true, "reason": "", "characters": characters}


## Creates a character for a login.
##
## The character belongs to the login from the moment it is created, so it
## shows up in the list of the login right away.
func create_character(login: String, character_name: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return _character_failure(REASON_INVALID_LOGIN)
	var trimmed_name: String = character_name.strip_edges()
	if trimmed_name.is_empty() or trimmed_name.length() > ProtocolConstantsType.MAX_CHARACTER_NAME_LENGTH:
		return _character_failure(REASON_INVALID_CHARACTER_NAME)
	var created: Dictionary = _character_service.call("create_character", trimmed_name)
	if not bool(created.get("ok", false)):
		return _character_failure(str(created.get("reason", REASON_DATABASE_ERROR)))
	var character_id: String = str(created.get("character_id", ""))
	var link_result: Dictionary = _login_repository.call(
		"link_character",
		trimmed_login,
		character_id,
	)
	if not bool(link_result.get("ok", false)):
		return _character_failure(REASON_DATABASE_ERROR)
	return {
		"ok": true,
		"reason": "",
		"character_id": character_id,
		"character_token": str(created.get("character_token", "")),
		"character_name": str(created.get("character_name", trimmed_name)),
		"state": created.get("state", {}),
	}


## Opens the character that the player picked.
##
## A client that logged in with its password owns the characters of its
## login, so it may open any of them. A client that only knows the secret of
## a character may open that character and nothing else.
##
## The secret of the character is new for every session, so a secret that
## was captured earlier cannot be used again.
func select_character(
	character_id: String,
	character_token: String,
	account_login: String,
	peer_id: int = -1,
) -> Dictionary:
	var trimmed_id: String = character_id.strip_edges()
	if trimmed_id.is_empty():
		return _character_failure(REASON_UNKNOWN_CHARACTER)
	var trimmed_login: String = account_login.strip_edges()
	if not trimmed_login.is_empty():
		var owns_result: Dictionary = _login_repository.call(
			"owns_character",
			trimmed_login,
			trimmed_id,
		)
		if not bool(owns_result.get("ok", false)):
			return _character_failure(REASON_DATABASE_ERROR)
		if not bool(owns_result.get("owned", false)):
			return _character_failure(REASON_NOT_YOUR_CHARACTER)
		var opened: Dictionary = _character_service.call(
			"open_character",
			trimmed_id,
			"",
			false,
			peer_id,
		)
		if not bool(opened.get("ok", false)):
			return _character_failure(str(opened.get("reason", REASON_DATABASE_ERROR)))
		return opened
	var opened_by_token: Dictionary = _character_service.call(
		"open_character",
		trimmed_id,
		character_token,
		true,
		peer_id,
	)
	if not bool(opened_by_token.get("ok", false)):
		return _character_failure(str(opened_by_token.get("reason", REASON_IDENTITY_MISMATCH)))
	return opened_by_token


## Submits a prepared step to the pool of the threads.
func _submit(prepared: Dictionary) -> Dictionary:
	var kind: String = str(prepared.get("kind", ""))
	var job_data: Dictionary = prepared.get("job_data", {})
	var context: Dictionary = prepared.get("context", {})
	if _crypto_pool == null:
		var worker_result: Dictionary = CryptoJobsType.run(kind, job_data)
		return {
			"pending": false,
			"job_id": -1,
			"result": _finish_job(context, worker_result),
		}
	var job_id: int = int(_crypto_pool.call("submit", kind, job_data))
	_pending_jobs[job_id] = {"kind": str(context.get("kind", "")), "context": context}
	return {"pending": true, "job_id": job_id}


## Finishes a job of the pool with the numbers of the worker.
func _finish_job(context: Dictionary, worker_result: Dictionary) -> Dictionary:
	var kind: String = str(context.get("kind", ""))
	if kind == PENDING_REGISTER:
		return _finish_register(context, worker_result)
	if kind == PENDING_LOGIN:
		return _finish_login(context, worker_result)
	return _failure(REASON_DATABASE_ERROR)


## Writes the login of a registration.
func _finish_register(context: Dictionary, worker_result: Dictionary) -> Dictionary:
	if not bool(worker_result.get("ok", false)):
		return _failure(REASON_DATABASE_ERROR)
	var login: String = str(context.get("login", ""))
	var create_result: Dictionary = _login_repository.call(
		"create_login",
		login,
		str(worker_result.get("hash", "")),
		str(worker_result.get("salt", "")),
		str(worker_result.get("algo", "")),
	)
	if not bool(create_result.get("ok", false)):
		return _failure(REASON_DATABASE_ERROR)
	return {"ok": true, "reason": "", "login": login}


## Reads the characters of a login after the password was checked.
func _finish_login(context: Dictionary, worker_result: Dictionary) -> Dictionary:
	if not bool(worker_result.get("verified", false)):
		return _failure(REASON_PASSWORD_MISMATCH)
	var login: String = str(context.get("login", ""))
	var list_result: Dictionary = list_characters(login)
	return {
		"ok": true,
		"reason": "",
		"login": login,
		"characters": list_result.get("characters", []),
	}


## Reads the data of a character for the list of a login.
func _describe_character(character_id: String) -> Dictionary:
	var description: Dictionary = _character_service.call(
		"describe_character",
		character_id,
	)
	if not bool(description.get("ok", false)):
		return {}
	return description


## Checks the name and the password of a new login.
func _validate_registration(login: String, password: String) -> String:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.length() < 3:
		return REASON_INVALID_LOGIN
	if trimmed_login.length() > ProtocolConstantsType.MAX_LOGIN_LENGTH:
		return REASON_INVALID_LOGIN
	for character: String in trimmed_login:
		if not _is_allowed_login_character(character):
			return REASON_INVALID_LOGIN
	if password.length() < ProtocolConstantsType.MIN_PASSWORD_LENGTH:
		return REASON_PASSWORD_TOO_SHORT
	if password.length() > ProtocolConstantsType.MAX_PASSWORD_LENGTH:
		return REASON_PASSWORD_TOO_SHORT
	return ""


## Reports whether a character of a login name is allowed.
##
## The name of a login ends up in the logs and in the rows of the database,
## so it stays a plain name: letters, digits, and a few marks.
func _is_allowed_login_character(character: String) -> bool:
	if character == "_" or character == "-" or character == ".":
		return true
	var code: int = character.unicode_at(0)
	if code >= 48 and code <= 57:
		return true
	if code >= 65 and code <= 90:
		return true
	if code >= 97 and code <= 122:
		return true
	return false


## A salt for a new hash of a password.
##
## The salt is made in the thread of the server, so the random numbers of
## the engine stay in that thread.
func _new_salt_hex() -> String:
	return PasswordHasherType.new_salt_hex(PasswordHasherType.primary_algorithm())


## The result of a refusal.
func _failure(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "login": ""}


## The result of a refusal of a character.
func _character_failure(reason: String) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"character_id": "",
		"character_token": "",
		"character_name": "",
		"state": {},
	}
