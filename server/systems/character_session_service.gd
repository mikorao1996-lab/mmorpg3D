class_name CharacterSessionService
extends RefCounted

## Server-authoritative character sessions.
##
## The service owns the identity of a character: it resolves the handshake of
## a client into a stored character, hands the stored progress to the world,
## and writes the progress back when the session ends.
##
## The client never sends progress. It only sends the identifier of its
## character and the secret that belongs to it, and the server decides whether
## that pair may open the character. The secret is stored as a SHA-256 digest,
## so the database never holds the value the client knows.
##
## The transport is still plain ENet, so the secret travels in clear text. A
## full credential login with a protected transport stays a separate step; this
## service only guarantees that a client cannot take over a character it does
## not own.

const CharacterRepositoryType: GDScript = preload("res://server/db/character_repository.gd")
const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const CryptoJobsType: GDScript = preload("res://server/crypto/crypto_jobs.gd")

const TOKEN_BYTE_COUNT: int = 32
const CHARACTER_NAME_MAX_LENGTH: int = 32
const DEFAULT_CLASS_ID: String = "warrior"
const DEFAULT_ZONE_ID: String = "starter"

## The state of a prepared authentication.
##
## A prepared authentication is either finished, so the result is ready, or
## it is a job, so the arithmetic of the password waits for a thread of the
## worker pool.
const STATUS_FINISHED: String = "finished"
const STATUS_JOB: String = "job"

## The kinds of the jobs the service waits for.
const PENDING_AUTHENTICATE: String = "authenticate"
const PENDING_PASSWORD_CHANGE: String = "password_change"

## The stages of the password of a handshake.
##
## The stage of a verify checks the password of an account that exists, the
## stage of a hash writes the password of an account that does not exist
## yet.
const STAGE_VERIFY: String = "verify"
const STAGE_HASH: String = "hash"

## The ways a character reaches the service.
const MODE_EXISTING: String = "existing"
const MODE_NEW: String = "new"

var _repository: RefCounted
var _account_repository: RefCounted = null
var _default_class_id: String
var _default_zone_id: String
var _default_position: Vector3
var _default_gold: int
var _metadata: Dictionary = {}
var _active_sessions: Dictionary = {}
## The pool of the threads that do the heavy arithmetic of the login.
##
## The pool is empty when the service works without one, and then the
## arithmetic runs in the thread of the server.
var _crypto_pool: RefCounted = null
## The check of the session that holds a character.
##
## The check belongs to the listener: it knows the sessions of the server and
## their traffic. The service asks it whether the session of a character is
## gone, so a client that comes back after a broken connection does not wait
## for the timeout of the transport.
var _session_probe: Callable = Callable()
## The jobs of the pool that wait for their result.
##
## The key of the map is the id of the job, and the value carries the kind
## of the job and the numbers of the work that waits for it.
var _pending_jobs: Dictionary = {}


func _init(
	repository: RefCounted,
	default_zone_id: String = DEFAULT_ZONE_ID,
	default_class_id: String = DEFAULT_CLASS_ID,
	default_position: Vector3 = Vector3.ZERO,
	default_gold: int = 0,
	account_repository: RefCounted = null,
) -> void:
	_repository = repository
	_default_zone_id = default_zone_id
	_default_class_id = default_class_id
	_default_position = default_position
	_default_gold = default_gold
	_account_repository = account_repository


## Builds a service on top of a PostgreSQL connection.
static func from_connection(
	connection: RefCounted,
	default_zone_id: String = DEFAULT_ZONE_ID,
	default_class_id: String = DEFAULT_CLASS_ID,
	default_position: Vector3 = Vector3.ZERO,
	default_gold: int = 0,
	account_repository: RefCounted = null,
) -> CharacterSessionService:
	return CharacterSessionService.new(
		CharacterRepositoryType.new(connection),
		default_zone_id,
		default_class_id,
		default_position,
		default_gold,
		account_repository,
	)


## Builds a service on top of an already built repository.
##
## The repository carries the characters, so the service does not care whether
## they live in PostgreSQL or in the memory of the server.
static func from_repository(
	repository: RefCounted,
	default_zone_id: String = DEFAULT_ZONE_ID,
	default_class_id: String = DEFAULT_CLASS_ID,
	default_position: Vector3 = Vector3.ZERO,
	default_gold: int = 0,
	account_repository: RefCounted = null,
) -> CharacterSessionService:
	return CharacterSessionService.new(
		repository,
		default_zone_id,
		default_class_id,
		default_position,
		default_gold,
		account_repository,
	)


## Resolves the identity of a handshake.
##
## `character_id` is empty for a first connection: the service then creates a
## character and issues a secret for it. A known identifier is only accepted
## together with the secret that belongs to it.
##
## The password of the account of the character is checked as well. A
## character without an account is accepted with `password_setup_required`,
## so the client can send the password in a second handshake.
##
## The service issues a new secret for every accepted handshake, so the
## secret of a session is short lived and an old secret cannot be used
## again.
##
## The result carries `ok`, `reason`, `character_id`, `character_name`,
## `state`, `character_token`, and `password_setup_required`. The token is
## only present when the service issued it, so it is never sent back to a
## client that already owns it.

func authenticate(
	character_id: String,
	character_token: String,
	character_name: String,
	password: String = "",
	peer_id: int = -1,
) -> Dictionary:
	var prepared: Dictionary = _prepare_authentication(
		character_id,
		character_token,
		character_name,
		password,
		peer_id,
	)
	if str(prepared.get("status", "")) == STATUS_FINISHED:
		return prepared.get("result", {})
	# The synchronous path does the arithmetic of the password in this
	# thread, so the result is the same result the staged path gives.
	var worker_result: Dictionary = CryptoJobsType.run(
		str(prepared.get("kind", "")),
		prepared.get("job_data", {}),
	)
	return _finish_authentication(prepared.get("context", {}), worker_result)


## Resolves the identity of a handshake with the arithmetic in the pool.
##
## The result of the call is either a finished authentication, or a job that
## waits for a thread of the worker pool. The caller polls the pool and
## hands the result of the job back to `complete_job`, and the service
## finishes the authentication in the thread of the server.
##
## The service without a pool answers like the synchronous path, so a
## caller that knows nothing about the pool still gets its result.
func authenticate_async(
	character_id: String,
	character_token: String,
	character_name: String,
	password: String = "",
	peer_id: int = -1,
) -> Dictionary:
	var prepared: Dictionary = _prepare_authentication(
		character_id,
		character_token,
		character_name,
		password,
		peer_id,
	)
	if str(prepared.get("status", "")) == STATUS_FINISHED:
		return {"pending": false, "job_id": -1, "result": prepared.get("result", {})}
	var kind: String = str(prepared.get("kind", ""))
	var job_data: Dictionary = prepared.get("job_data", {})
	var context: Dictionary = prepared.get("context", {})
	if _crypto_pool == null:
		var worker_result: Dictionary = CryptoJobsType.run(kind, job_data)
		return {
			"pending": false,
			"job_id": -1,
			"result": _finish_authentication(context, worker_result),
		}
	var job_id: int = int(_crypto_pool.call("submit", kind, job_data))
	_pending_jobs[job_id] = {"kind": PENDING_AUTHENTICATE, "context": context}
	return {"pending": true, "job_id": job_id}


## Sets the check of the session that holds a character.
##
## The check takes the identifier of the character and the identifier of the
## peer that wants it, and reports whether the session that holds the
## character is gone.
func set_session_probe(probe: Callable) -> void:
	_session_probe = probe


## Returns the peer that holds the session of a character.
##
## The result is -1 when no session holds the character.
func session_owner(character_id: String) -> int:
	return int(_active_sessions.get(character_id, -1))


## Sets the pool of the threads that do the heavy arithmetic of the login.
##
## The pool is the worker pool of the server. The service only gives the
## arithmetic to the pool and takes the numbers back, so the repository and
## the scene stay in the thread of the server.
func set_crypto_pool(pool: RefCounted) -> void:
	_crypto_pool = pool


## Finishes a job of the pool.
##
## The result of the job comes from a thread of the pool, and the service
## writes the account and the character in the thread of the server. The
## result of the call is the result of the authentication or of the change
## of the password.
func complete_job(job_id: int, worker_result: Dictionary) -> Dictionary:
	var pending: Dictionary = _pending_jobs.get(job_id, {})
	_pending_jobs.erase(job_id)
	if pending.is_empty():
		return {}
	var kind: String = str(pending.get("kind", ""))
	var context: Dictionary = pending.get("context", {})
	if kind == PENDING_AUTHENTICATE:
		return _finish_authentication(context, worker_result)
	if kind == PENDING_PASSWORD_CHANGE:
		return _finish_password_change(context, worker_result)
	return {}


## Drops a job of the pool that nobody waits for anymore.
##
## A client that leaves while its password is hashed leaves the job behind,
## and the result of the job is dropped with it.
func cancel_job(job_id: int) -> void:
	_pending_jobs.erase(job_id)


## Prepares the authentication of a character.
##
## The preparation reads the character and the account of the character and
## checks the secret of the character. Those are the parts of the handshake
## that belong to the repository, so they stay in the thread of the server.
## The preparation ends either with a finished authentication or with the
## job of the password that waits for the pool.
func _prepare_authentication(
	character_id: String,
	character_token: String,
	character_name: String,
	password: String,
	peer_id: int = -1,
) -> Dictionary:
	var result: Dictionary = _empty_result()
	var trimmed_id: String = character_id.strip_edges()
	var trimmed_token: String = character_token.strip_edges()
	if trimmed_id.is_empty():
		return _prepare_new_character(character_name, password, result)
	if not CharacterRepositoryType.is_valid_character_id(trimmed_id):
		result["reason"] = "invalid_identity"
		return {"status": STATUS_FINISHED, "result": result}
	if _is_held_by_another_peer(trimmed_id, peer_id):
		# The session of the character may belong to a client that is gone.
		# The probe releases such a session, and the character is read after
		# that, so the new client gets the state that the old session stored.
		# The secret of the character is checked below, so a client with a
		# foreign secret never learns anything about the character.
		_probe_stale_session(trimmed_id, peer_id)

	var load_result: Dictionary = _repository.call("load_character", trimmed_id)
	if not bool(load_result.get("ok", false)):
		result["reason"] = "database_error"
		return {"status": STATUS_FINISHED, "result": result}
	if not bool(load_result.get("found", false)):
		result["reason"] = "unknown_character"
		return {"status": STATUS_FINISHED, "result": result}

	var character: Dictionary = load_result["character"]
	var stored_hash: String = str(character.get("character_token_hash", ""))
	if stored_hash.is_empty():
		# A character that predates the identity column has no owner yet, so the
		# first client that presents it claims it.
		var claim_result: Dictionary = _claim_character(character, trimmed_token)
		if not bool(claim_result.get("ok", false)):
			result["reason"] = str(claim_result.get("reason", "identity_mismatch"))
			return {"status": STATUS_FINISHED, "result": result}
	elif not _token_matches(trimmed_token, stored_hash):
		result["reason"] = "identity_mismatch"
		return {"status": STATUS_FINISHED, "result": result}
	if _is_held_by_another_peer(trimmed_id, peer_id):
		# The character belongs to the session of another peer. The secret of
		# the character stays as it is, so the client that owns it can come
		# back when the old session is gone.
		result["reason"] = "character_in_use"
		return {"status": STATUS_FINISHED, "result": result}

	var stage: Dictionary = _prepare_password_stage(trimmed_id, password, character, result)
	var context: Dictionary = {
		"mode": MODE_EXISTING,
		"character_id": trimmed_id,
		"character": character,
		"result": result,
		"peer_id": peer_id,
	}
	if str(stage.get("status", "")) == STATUS_FINISHED:
		if not str(result.get("reason", "")).is_empty():
			return {"status": STATUS_FINISHED, "result": result}
		# The password of the character needed no hash, so the session of the
		# character opens right away.
		return {
			"status": STATUS_FINISHED,
			"result": _finish_authentication(context, {}),
		}
	context = stage.get("context", {})
	context["mode"] = MODE_EXISTING
	context["character_id"] = trimmed_id
	context["character"] = character
	context["result"] = result
	context["peer_id"] = peer_id
	return {
		"status": STATUS_JOB,
		"kind": str(stage.get("kind", "")),
		"job_data": stage.get("job_data", {}),
		"context": context,
	}


## Prepares the character of a first connection.
##
## The character is written before the password is checked, so a client
## that comes back with the identifier of the character finds it.
func _prepare_new_character(
	character_name: String,
	password: String,
	result: Dictionary,
) -> Dictionary:
	var created: Dictionary = _create_new_character(character_name)
	if not bool(created.get("ok", false)):
		result["reason"] = str(created.get("reason", "database_error"))
		return {"status": STATUS_FINISHED, "result": result}
	var character: Dictionary = created["character"]
	var new_character_id: String = str(character["character_id"])
	var new_token: String = str(created["character_token"])

	var stage: Dictionary = _prepare_password_stage(
		new_character_id,
		password,
		character,
		result,
	)
	var context: Dictionary = {
		"mode": MODE_NEW,
		"character_id": new_character_id,
		"new_token": new_token,
		"character": character,
		"result": result,
	}
	if str(stage.get("status", "")) == STATUS_FINISHED:
		if not str(result.get("reason", "")).is_empty():
			return {"status": STATUS_FINISHED, "result": result}
		# The password of the new character needed no hash, so the character
		# opens right away.
		return {
			"status": STATUS_FINISHED,
			"result": _finish_authentication(context, {}),
		}
	context = stage.get("context", {})
	context["mode"] = MODE_NEW
	context["character_id"] = new_character_id
	context["new_token"] = new_token
	context["character"] = character
	context["result"] = result
	return {
		"status": STATUS_JOB,
		"kind": str(stage.get("kind", "")),
		"job_data": stage.get("job_data", {}),
		"context": context,
	}


## Prepares the password of a handshake.
##
## The account of the character is read in the thread of the server, and the
## checks that need no arithmetic happen there as well: a revoked account
## and a missing password are refused before the hash of the password is
## asked for.
##
## The salt of a new hash is made here, so the random numbers of the engine
## stay in the thread of the server.
func _prepare_password_stage(
	character_id: String,
	password: String,
	character: Dictionary,
	result: Dictionary,
) -> Dictionary:
	if _account_repository == null:
		return {"status": STATUS_FINISHED}
	var load_result: Dictionary = _account_repository.call("load_account", character_id)
	if not bool(load_result.get("ok", false)):
		result["reason"] = "database_error"
		return {"status": STATUS_FINISHED}
	if not bool(load_result.get("found", false)):
		if password.is_empty():
			# The character has no password yet, so the client sends it in a
			# second handshake.
			result["password_setup_required"] = true
			return {"status": STATUS_FINISHED}
		return {
			"status": STATUS_JOB,
			"kind": CryptoJobsType.KIND_HASH_PASSWORD,
			"job_data": {
				"password": password,
				"salt_hex": _new_salt_hex(),
				"iterations": PasswordHasherType.DEFAULT_ITERATIONS,
				"algo": PasswordHasherType.primary_algorithm(),
			},
			"context": {"stage": STAGE_HASH},
		}

	var account: Dictionary = load_result["account"]
	if not str(account.get("revoked_at", "")).is_empty():
		result["reason"] = "account_revoked"
		return {"status": STATUS_FINISHED}
	if password.is_empty():
		result["reason"] = "password_required"
		return {"status": STATUS_FINISHED}
	return {
		"status": STATUS_JOB,
		"kind": CryptoJobsType.KIND_VERIFY_PASSWORD,
		"job_data": {
			"password": password,
			"stored_hash": str(account.get("password_hash", "")),
			"stored_salt": str(account.get("password_salt", "")),
			"algo": str(account.get("password_algo", "")),
		},
		"context": {"stage": STAGE_VERIFY},
	}


## Finishes an authentication with the numbers of a job of the pool.
##
## The account of the character and the character itself are written here,
## in the thread of the server.
func _finish_authentication(context: Dictionary, worker_result: Dictionary) -> Dictionary:
	var result: Dictionary = context.get("result", {})
	var character: Dictionary = context.get("character", {})
	var character_id: String = str(context.get("character_id", ""))
	var stage: String = str(context.get("stage", ""))
	var mode: String = str(context.get("mode", ""))

	if stage == STAGE_VERIFY:
		if not bool(worker_result.get("verified", false)):
			result["reason"] = "password_mismatch"
			return result
	elif stage == STAGE_HASH:
		if not bool(worker_result.get("ok", false)):
			result["reason"] = str(worker_result.get("reason", "password_error"))
			return result
		var create_result: Dictionary = _account_repository.call("create_account", {
			"character_id": character_id,
			"password_hash": str(worker_result.get("hash", "")),
			"password_salt": str(worker_result.get("salt", "")),
			"password_algo": str(worker_result.get("algo", "")),
		})
		if not bool(create_result.get("ok", false)):
			result["reason"] = "database_error"
			return result
		character["password_set"] = true

	if mode == MODE_NEW:
		if bool(character.get("password_set", false)):
			var password_save: Dictionary = _repository.call("save_character", character)
			if not bool(password_save.get("ok", false)):
				result["reason"] = "database_error"
				return result
		result["ok"] = true
		result["character_id"] = character_id
		result["character_name"] = str(character["character_name"])
		result["character_token"] = str(context.get("new_token", ""))
		result["state"] = _build_restored_state(character)
		_remember_metadata(character)
		return result

	# The character has to belong to the session before its secret
	# changes. A handshake that the server refuses has to leave the secret of
	# the character as it is, or the client would lose the only secret it
	# knows and could never come back to its character.
	var peer_id: int = int(context.get("peer_id", -1))
	if peer_id >= 0:
		var claim_result: Dictionary = claim_session(character_id, peer_id)
		if not bool(claim_result.get("ok", false)):
			result["reason"] = str(claim_result.get("reason", "character_in_use"))
			return result
	# The secret of the session is new for every login, so a secret that was
	# captured earlier cannot be used again.
	var rotated_token: String = generate_token()
	character["character_token_hash"] = hash_token(rotated_token)
	var rotation_result: Dictionary = _repository.call("save_character", character)
	if not bool(rotation_result.get("ok", false)):
		result["reason"] = "database_error"
		return result

	result["ok"] = true
	result["character_id"] = character_id
	result["character_name"] = str(character["character_name"])
	result["character_token"] = rotated_token
	result["state"] = _build_restored_state(character)
	_remember_metadata(character)
	return result


## The result of a handshake that did not succeed yet.
func _empty_result() -> Dictionary:
	return {
		"ok": false,
		"reason": "",
		"character_id": "",
		"character_name": "",
		"character_token": "",
		"state": {},
		"password_setup_required": false,
	}


## A salt for a new hash of a password.
##
## The salt is made in the thread of the server, so the random numbers of
## the engine stay in that thread.
func _new_salt_hex() -> String:
	return PasswordHasherType.new_salt_hex(PasswordHasherType.primary_algorithm())


## Stores the progress of a character.
##
## The state is the exported player state of the world; the service adds the
## metadata it remembered during the handshake.
func save_state(character_id: String, state: Dictionary) -> Dictionary:
	var metadata: Dictionary = _metadata.get(character_id, {})
	if metadata.is_empty():
		return {"ok": false, "error": "The character is not an open session."}
	var character: Dictionary = metadata.duplicate(true)
	character["level"] = int(state.get("level", 1))
	character["experience"] = int(state.get("experience", 0))
	character["gold"] = int(state.get("gold", 0))
	character["zone_id"] = str(state.get("zone_id", _default_zone_id))
	character["position"] = state.get("position", _default_position)
	character["health"] = float(state.get("health", 0.0))
	character["resource"] = float(state.get("resource", 0.0))
	character["inventory"] = _normalize_inventory(state.get("inventory", []))
	character["equipment"] = _normalize_equipment(state.get("equipment", {}))
	character["quests"] = _normalize_quests(state.get("quests", {}))
	var save_result: Dictionary = _repository.call("save_character", character)
	if not bool(save_result.get("ok", false)):
		return {
			"ok": false,
			"error": str(save_result.get("error", "Unknown database error.")),
		}
	return {"ok": true, "error": ""}


## Asks the listener whether the session that holds the character is gone.
##
## The result is true when the session was released, so the character can be
## opened by the peer that asks for it.
func _probe_stale_session(character_id: String, peer_id: int) -> bool:
	if not _session_probe.is_valid():
		return false
	return bool(_session_probe.call(character_id, peer_id))


## Reports whether another session holds the character.
##
## A character belongs to one session at a time, so a second client with the
## same identity has to wait for the old session instead of taking the
## character away from it.
func _is_held_by_another_peer(character_id: String, peer_id: int) -> bool:
	if peer_id < 0:
		return false
	if not _active_sessions.has(character_id):
		return false
	return int(_active_sessions[character_id]) != peer_id


## Marks a character as taken by a session.
##
## A character belongs to one session at a time, so a second client with the
## same identity is rejected instead of overwriting the progress of the first.
func claim_session(character_id: String, peer_id: int) -> Dictionary:
	if _active_sessions.has(character_id):
		return {"ok": false, "reason": "character_in_use"}
	_active_sessions[character_id] = peer_id
	return {"ok": true, "reason": ""}


## Releases the session of a character.
func release_session(character_id: String) -> void:
	_active_sessions.erase(character_id)


## Reports whether a peer holds the session of a character.
func is_session_owner(character_id: String, peer_id: int) -> bool:
	return int(_active_sessions.get(character_id, 0)) == peer_id


## Creates a character and returns the identity of its first session.
##
## The service writes the character and hands the secret of the session to
## the caller, so the account service can bind the character to a login.
func create_character(character_name: String) -> Dictionary:
	var created: Dictionary = _create_new_character(character_name)
	if not bool(created.get("ok", false)):
		return {
			"ok": false,
			"reason": str(created.get("reason", "database_error")),
			"character_id": "",
			"character_token": "",
			"character_name": "",
			"state": {},
		}
	var character: Dictionary = created["character"]
	_remember_metadata(character)
	return {
		"ok": true,
		"reason": "",
		"character_id": str(character["character_id"]),
		"character_token": str(created.get("character_token", "")),
		"character_name": str(character["character_name"]),
		"state": _build_restored_state(character),
	}


## Opens a character for a session.
##
## The secret of the character is checked against the digest of the
## database. An empty secret is refused, because a character without a
## secret would belong to everybody.
##
## The secret of the session is new for every opening, so a secret that was
## captured earlier cannot be used again.
##
## The peer of the session is optional. When it is known, the character has to
## belong to that session before its secret changes, so a refused opening
## leaves the secret of the character as it is.
func open_character(
	character_id: String,
	character_token: String,
	check_token: bool = true,
	peer_id: int = -1,
) -> Dictionary:
	var trimmed_id: String = character_id.strip_edges()
	var trimmed_token: String = character_token.strip_edges()
	if not CharacterRepositoryType.is_valid_character_id(trimmed_id):
		return {"ok": false, "reason": "invalid_identity"}
	if _is_held_by_another_peer(trimmed_id, peer_id):
		# The session of the character may belong to a client that is gone.
		# The probe releases such a session, and the character is read after
		# that, so the new client gets the state that the old session stored.
		_probe_stale_session(trimmed_id, peer_id)
	var load_result: Dictionary = _repository.call("load_character", trimmed_id)
	if not bool(load_result.get("ok", false)):
		return {"ok": false, "reason": "database_error"}
	if not bool(load_result.get("found", false)):
		return {"ok": false, "reason": "unknown_character"}
	var character: Dictionary = load_result["character"]
	var stored_hash: String = str(character.get("character_token_hash", ""))
	if not check_token:
		# The caller has already proven that the client owns the character,
		# so the secret of the character is not checked again.
		pass
	elif stored_hash.is_empty():
		# A character that predates the identity column has no owner yet, so
		# the first client that presents a secret claims it.
		var claim_result: Dictionary = _claim_character(character, trimmed_token)
		if not bool(claim_result.get("ok", false)):
			return {"ok": false, "reason": str(claim_result.get("reason", "identity_mismatch"))}
	elif not _token_matches(trimmed_token, stored_hash):
		return {"ok": false, "reason": "identity_mismatch"}
	if _is_held_by_another_peer(trimmed_id, peer_id):
		# The character belongs to the session of another peer. The session is
		# released when it belongs to a client that is gone, and the secret of
		# the character stays as it is when it is not, so the client that owns
		# it can come back.
		if not _probe_stale_session(trimmed_id, peer_id):
			return {"ok": false, "reason": "character_in_use"}

	if peer_id >= 0:
		# The character has to belong to the session before its secret
		# changes, so a refused opening never takes the secret away from the
		# client that owns it.
		var session_claim: Dictionary = claim_session(trimmed_id, peer_id)
		if not bool(session_claim.get("ok", false)):
			return {
				"ok": false,
				"reason": str(session_claim.get("reason", "character_in_use")),
			}
	var rotated_token: String = generate_token()
	character["character_token_hash"] = hash_token(rotated_token)
	var rotation_result: Dictionary = _repository.call("save_character", character)
	if not bool(rotation_result.get("ok", false)):
		return {"ok": false, "reason": "database_error"}
	_remember_metadata(character)
	return {
		"ok": true,
		"reason": "",
		"character_id": trimmed_id,
		"character_token": rotated_token,
		"character_name": str(character["character_name"]),
		"state": _build_restored_state(character),
	}


## Reads the data of a character for the list of a login.
##
## The result carries the name, the level, the zone, and the class of the
## character, so the screen of the client can show it without asking the
## service of the characters again.
func describe_character(character_id: String) -> Dictionary:
	var trimmed_id: String = character_id.strip_edges()
	if not CharacterRepositoryType.is_valid_character_id(trimmed_id):
		return {"ok": false}
	var load_result: Dictionary = _repository.call("load_character", trimmed_id)
	if not bool(load_result.get("ok", false)):
		return {"ok": false}
	if not bool(load_result.get("found", false)):
		return {"ok": false}
	var character: Dictionary = load_result["character"]
	return {
		"ok": true,
		"character_id": trimmed_id,
		"character_name": str(character["character_name"]),
		"level": int(character["level"]),
		"zone_id": str(character["zone_id"]),
		"class_id": str(character["class_id"]),
	}


## Creates a character and returns it with the secret of its first session.
##
## The character is written with the default values of the world, so a new
## character starts in the zone of the spawn point with the class of the
## server.
func _create_new_character(character_name: String) -> Dictionary:
	var new_character_id: String = _generate_uuid()
	var new_token: String = generate_token()
	var character: Dictionary = {
		"character_id": new_character_id,
		"character_name": _normalize_character_name(character_name),
		"character_token_hash": hash_token(new_token),
		"class_id": _default_class_id,
		"level": 1,
		"experience": 0,
		"gold": _default_gold,
		"zone_id": _default_zone_id,
		"position": _default_position,
		"health": 0.0,
		"resource": 0.0,
		"inventory": [],
		"equipment": {},
		"quests": {},
		"password_set": false,
	}
	var create_result: Dictionary = _repository.call("create_character", character)
	if not bool(create_result.get("ok", false)):
		return {"ok": false, "reason": "database_error"}
	return {
		"ok": true,
		"reason": "",
		"character": character,
		"character_token": new_token,
	}


## Generates a random identifier for a new character.
func generate_character_id() -> String:
	return _generate_uuid()


## Hashes a secret the way the repository stores it.
static func hash_token(token: String) -> String:
	var hashing_context: HashingContext = HashingContext.new()
	hashing_context.start(HashingContext.HASH_SHA256)
	hashing_context.update(token.to_utf8_buffer())
	return hashing_context.finish().hex_encode()


## Generates a secret for a new character.
static func generate_token() -> String:
	return Crypto.new().generate_random_bytes(TOKEN_BYTE_COUNT).hex_encode()




## Claims a character that has no owner yet and stores the digest of the secret.
func _claim_character(character: Dictionary, token: String) -> Dictionary:
	if token.strip_edges().is_empty():
		return {"ok": false, "reason": "identity_mismatch"}
	var claimed: Dictionary = character.duplicate(true)
	claimed["character_token_hash"] = hash_token(token)
	var save_result: Dictionary = _repository.call("save_character", claimed)
	if not bool(save_result.get("ok", false)):
		return {"ok": false, "reason": "database_error"}
	character["character_token_hash"] = claimed["character_token_hash"]
	return {"ok": true, "reason": ""}


func _token_matches(token: String, stored_hash: String) -> bool:
	if token.strip_edges().is_empty():
		return false
	return hash_token(token) == stored_hash


## Changes the password of the account of a character.
##
## The old password has to be right, so a session that does not know the
## password of the character cannot change it. The new password is stored
## as a hash with a new salt, and the old hash is gone.
func change_password(
	character_id: String,
	old_password: String,
	new_password: String,
) -> Dictionary:
	var prepared: Dictionary = _prepare_password_change(
		character_id,
		old_password,
		new_password,
	)
	if str(prepared.get("status", "")) == STATUS_FINISHED:
		return prepared.get("result", {})
	var worker_result: Dictionary = CryptoJobsType.run(
		str(prepared.get("kind", "")),
		prepared.get("job_data", {}),
	)
	return _finish_password_change(prepared.get("context", {}), worker_result)


## Changes the password of the account of a character with the arithmetic in
## the pool.
##
## The result of the call is either a finished change, or a job that waits
## for a thread of the worker pool. The caller polls the pool and hands the
## result of the job back to `complete_job`, and the service writes the
## new password in the thread of the server.
func change_password_async(
	character_id: String,
	old_password: String,
	new_password: String,
) -> Dictionary:
	var prepared: Dictionary = _prepare_password_change(
		character_id,
		old_password,
		new_password,
	)
	if str(prepared.get("status", "")) == STATUS_FINISHED:
		return {"pending": false, "job_id": -1, "result": prepared.get("result", {})}
	var kind: String = str(prepared.get("kind", ""))
	var job_data: Dictionary = prepared.get("job_data", {})
	var context: Dictionary = prepared.get("context", {})
	if _crypto_pool == null:
		var worker_result: Dictionary = CryptoJobsType.run(kind, job_data)
		return {
			"pending": false,
			"job_id": -1,
			"result": _finish_password_change(context, worker_result),
		}
	var job_id: int = int(_crypto_pool.call("submit", kind, job_data))
	_pending_jobs[job_id] = {"kind": PENDING_PASSWORD_CHANGE, "context": context}
	return {"pending": true, "job_id": job_id}


## Prepares the change of a password.
##
## The account is read in the thread of the server, and the salt of the new
## hash is made there as well, so the random numbers of the engine stay in
## that thread.
func _prepare_password_change(
	character_id: String,
	old_password: String,
	new_password: String,
) -> Dictionary:
	if _account_repository == null:
		return {
			"status": STATUS_FINISHED,
			"result": {"ok": false, "reason": "accounts_unavailable"},
		}
	var load_result: Dictionary = _account_repository.call("load_account", character_id)
	if not bool(load_result.get("ok", false)):
		return {
			"status": STATUS_FINISHED,
			"result": {"ok": false, "reason": "database_error"},
		}
	if not bool(load_result.get("found", false)):
		return {
			"status": STATUS_FINISHED,
			"result": {"ok": false, "reason": "account_not_found"},
		}
	var account: Dictionary = load_result["account"]
	if not str(account.get("revoked_at", "")).is_empty():
		return {
			"status": STATUS_FINISHED,
			"result": {"ok": false, "reason": "account_revoked"},
		}
	return {
		"status": STATUS_JOB,
		"kind": CryptoJobsType.KIND_CHANGE_PASSWORD,
		"job_data": {
			"old_password": old_password,
			"new_password": new_password,
			"stored_hash": str(account.get("password_hash", "")),
			"stored_salt": str(account.get("password_salt", "")),
			"algo": str(account.get("password_algo", "")),
			"salt_hex": _new_salt_hex(),
			"iterations": PasswordHasherType.DEFAULT_ITERATIONS,
			"new_algo": PasswordHasherType.primary_algorithm(),
		},
		"context": {"character_id": character_id},
	}


## Finishes the change of a password with the numbers of a job of the pool.
##
## The new password is written in the thread of the server.
func _finish_password_change(context: Dictionary, worker_result: Dictionary) -> Dictionary:
	if not bool(worker_result.get("verified", false)):
		return {"ok": false, "reason": "password_mismatch"}
	var reason: String = str(worker_result.get("reason", ""))
	if reason == "empty_password":
		return {"ok": false, "reason": "empty_password"}
	if not bool(worker_result.get("ok", false)):
		return {
			"ok": false,
			"reason": reason if not reason.is_empty() else "password_error",
		}
	var character_id: String = str(context.get("character_id", ""))
	var update_result: Dictionary = _account_repository.call(
		"update_password",
		character_id,
		str(worker_result.get("hash", "")),
		str(worker_result.get("salt", "")),
		str(worker_result.get("algo", "")),
	)
	if not bool(update_result.get("ok", false)):
		return {"ok": false, "reason": "database_error"}
	return {"ok": true, "reason": ""}


func _remember_metadata(character: Dictionary) -> void:
	var character_id: String = str(character["character_id"])
	_metadata[character_id] = {
		"character_id": character_id,
		"character_name": str(character["character_name"]),
		"character_token_hash": str(character["character_token_hash"]),
		"class_id": str(character["class_id"]),
		"password_set": bool(character.get("password_set", false)),
	}


## Builds the player state the world restores for a character.
func _build_restored_state(character: Dictionary) -> Dictionary:
	return {
		"zone_id": str(character["zone_id"]),
		"position": character["position"],
		"level": int(character["level"]),
		"experience": int(character["experience"]),
		"gold": int(character["gold"]),
		"health": float(character["health"]),
		"resource": float(character["resource"]),
		"inventory": _normalize_inventory(character.get("inventory", [])),
		"equipment": _normalize_equipment(character.get("equipment", {})),
		"quests": _normalize_quests(character.get("quests", {})),
	}


func _normalize_character_name(character_name: String) -> String:
	var trimmed: String = character_name.strip_edges()
	if trimmed.is_empty():
		return "Traveler"
	return trimmed.substr(0, CHARACTER_NAME_MAX_LENGTH)


## Keeps only the inventory records that the repository accepts.
func _normalize_inventory(inventory: Variant) -> Array:
	var normalized: Array = []
	if typeof(inventory) != TYPE_ARRAY:
		return normalized
	for entry: Variant in inventory:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var slot: Dictionary = entry
		var item_id: String = str(slot.get("item_id", ""))
		var quantity: int = int(slot.get("quantity", 0))
		if item_id.strip_edges().is_empty() or quantity < 1:
			continue
		normalized.append({"item_id": item_id, "quantity": quantity})
	return normalized


## Keeps only the equipment records that the repository accepts.
func _normalize_equipment(equipment: Variant) -> Dictionary:
	var normalized: Dictionary = {}
	if typeof(equipment) != TYPE_DICTIONARY:
		return normalized
	for slot_id: Variant in equipment:
		var item_id: String = str(equipment[slot_id])
		if str(slot_id).strip_edges().is_empty() or item_id.strip_edges().is_empty():
			continue
		normalized[str(slot_id)] = item_id
	return normalized


## Keeps only the quest records that the repository accepts.
func _normalize_quests(quests: Variant) -> Dictionary:
	var normalized: Dictionary = {}
	if typeof(quests) != TYPE_DICTIONARY:
		return normalized
	for quest_id: Variant in quests:
		if typeof(quests[quest_id]) != TYPE_DICTIONARY:
			continue
		var quest_state: Dictionary = quests[quest_id]
		var status: String = str(quest_state.get("status", ""))
		var progress: int = int(quest_state.get("progress", 0))
		if str(quest_id).strip_edges().is_empty() or status.is_empty() or progress < 0:
			continue
		normalized[str(quest_id)] = {"status": status, "progress": progress}
	return normalized


func _generate_uuid() -> String:
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	var hex: String = bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [
		hex.substr(0, 8),
		hex.substr(8, 4),
		hex.substr(12, 4),
		hex.substr(16, 4),
		hex.substr(20, 12),
	]
