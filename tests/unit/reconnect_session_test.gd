extends RefCounted

## Unit checks of the reconnect of a character.
##
## The service of the characters owns the secret of a character. A handshake
## that the server refuses has to leave that secret as it is, or the client
## that owns the character would lose the only secret it knows and could
## never come back to its character.

const CharacterSessionServiceType: GDScript = preload("res://server/systems/character_session_service.gd")
const InMemoryRepositoryType: GDScript = preload("res://tests/support/in_memory_character_repository.gd")

## The service of the characters of the check.
var _service: RefCounted = null


func run() -> bool:
	var repository: RefCounted = InMemoryRepositoryType.new()
	_service = CharacterSessionServiceType.new(
		repository,
		"starter",
		"warrior",
		Vector3.ZERO,
		100,
	)

	# The first handshake creates a character and issues its secret.
	var created: Dictionary = _service.call("authenticate", "", "", "Hero")
	if not _check(bool(created.get("ok", false)), "a first handshake must create a character"):
		return false
	var character_id: String = str(created.get("character_id", ""))
	var first_token: String = str(created.get("character_token", ""))
	if character_id.is_empty() or first_token.is_empty():
		push_error("a created character needs an identifier and a secret")
		return false

	# The first session opens the character and gets a new secret.
	var opened: Dictionary = _service.call(
		"authenticate",
		character_id,
		first_token,
		"",
		"",
		11,
	)
	if not _check(bool(opened.get("ok", false)), "the owner of a character must open it"):
		return false
	var session_token: String = str(opened.get("character_token", ""))
	if session_token.is_empty() or session_token == first_token:
		push_error("an opened session must get a new secret")
		return false

	# A second peer asks for the same character while the first one holds
	# it. The server refuses it.
	var busy: Dictionary = _service.call(
		"authenticate",
		character_id,
		session_token,
		"",
		"",
		12,
	)
	if not _check(
		not bool(busy.get("ok", true)) and str(busy.get("reason", "")) == "character_in_use",
		"a character belongs to one session at a time",
	):
		return false

	# The refused handshake has to leave the secret of the character as it
	# was, or the client that owns it could never come back.
	var stored: Dictionary = repository.characters.get(character_id, {})
	if not _check(
		str(stored.get("character_token_hash", ""))
		== CharacterSessionServiceType.hash_token(session_token),
		"a refused handshake must not change the secret of the character",
	):
		return false

	# The secret of the client is still the secret of the character, so the
	# client can come back when the old session is gone.
	_service.call("release_session", character_id)
	var returned: Dictionary = _service.call(
		"authenticate",
		character_id,
		session_token,
		"",
		"",
		12,
	)
	if not _check(
		bool(returned.get("ok", false)),
		"the client must come back with its secret after the old session is gone",
	):
		return false

	# A session that belongs to a client that is gone is released, so the
	# client that comes back does not wait for the timeout of the transport.
	_service.call("set_session_probe", Callable(self, "_release_stale_session"))
	var stale: Dictionary = _service.call(
		"authenticate",
		character_id,
		str(returned.get("character_token", "")),
		"",
		"",
		13,
	)
	if not _check(
		bool(stale.get("ok", false)),
		"a session of a client that is gone must be released",
	):
		return false

	# A foreign secret never opens a character, even when the session of the
	# character is gone.
	var foreign: Dictionary = _service.call(
		"authenticate",
		character_id,
		"a-secret-of-another-client",
		"",
		"",
		14,
	)
	if not _check(
		not bool(foreign.get("ok", true))
		and str(foreign.get("reason", "")) == "identity_mismatch",
		"a foreign secret must not open a character",
	):
		return false

	return true


## Releases the session of a character, like the listener does when it sees
## that the client of the session is gone.
func _release_stale_session(character_id: String, _peer_id: int) -> bool:
	if _service == null:
		return false
	_service.call("release_session", character_id)
	return true


func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
	return condition
