extends RefCounted

## Unit checks of the logins of the players and of the characters they own.
##
## The service of the accounts owns the name of a player: it registers a
## login with a password, checks the password, lists the characters of the
## login, and opens the character that the player picked. A client that only
## knows the secret of a character may open that character and nothing else.

const AccountSessionServiceType: GDScript = preload(
	"res://server/systems/account_session_service.gd"
)
const CharacterSessionServiceType: GDScript = preload(
	"res://server/systems/character_session_service.gd"
)
const MemoryLoginAccountRepositoryType: GDScript = preload(
	"res://server/db/memory_login_account_repository.gd"
)
const InMemoryRepositoryType: GDScript = preload(
	"res://tests/support/in_memory_character_repository.gd"
)

const LOGIN: String = "the_player"
const PASSWORD: String = "the-password-of-the-player"
const WRONG_PASSWORD: String = "another-password"


func run() -> bool:
	var logins: RefCounted = MemoryLoginAccountRepositoryType.new()
	var characters: RefCounted = InMemoryRepositoryType.new()
	var character_service: RefCounted = CharacterSessionServiceType.new(
		characters,
		"starter",
		"warrior",
		Vector3.ZERO,
		100,
		null,
	)
	var service: RefCounted = AccountSessionServiceType.new(
		logins,
		character_service,
	)

	if not _check_registration(service, logins):
		return false
	if not _check_login(service):
		return false
	if not _check_characters(service):
		return false
	return true


## Checks the registration of a login and the hash of its password.
func _check_registration(service: RefCounted, logins: RefCounted) -> bool:
	var short_login: Dictionary = service.call(
		"register_async",
		"ab",
		PASSWORD,
	)
	if bool(short_login.get("result", {}).get("ok", false)):
		push_error("A login that is too short must be refused")
		return false

	var short_password: Dictionary = service.call(
		"register_async",
		LOGIN,
		"ab",
	)
	if bool(short_password.get("result", {}).get("ok", false)):
		push_error("A password that is too short must be refused")
		return false

	var registration: Dictionary = service.call(
		"register_async",
		LOGIN,
		PASSWORD,
	)
	var result: Dictionary = registration.get("result", {})
	if not bool(result.get("ok", false)):
		push_error(
			"The registration was refused: %s" % str(result.get("reason", ""))
		)
		return false
	if str(result.get("login", "")) != LOGIN:
		push_error("The registration did not keep the name of the login")
		return false

	var stored: Dictionary = logins.logins.get(LOGIN, {})
	if stored.is_empty():
		push_error("The server did not store the login")
		return false
	if str(stored.get("password_hash", "")).contains(PASSWORD):
		push_error("The login holds the password as it is")
		return false
	if str(stored.get("password_salt", "")).is_empty():
		push_error("The login holds no salt")
		return false

	var second: Dictionary = service.call(
		"register_async",
		LOGIN,
		PASSWORD,
	)
	if bool(second.get("result", {}).get("ok", false)):
		push_error("A login that exists must not be registered again")
		return false
	if str(second.get("result", {}).get("reason", "")) != "login_taken":
		push_error("The login was refused for the wrong reason")
		return false
	return true


## Checks the login of a player with the right and with a wrong password.
func _check_login(service: RefCounted) -> bool:
	var unknown: Dictionary = service.call("login_async", "nobody", PASSWORD)
	if bool(unknown.get("result", {}).get("ok", false)):
		push_error("A login that does not exist must be refused")
		return false
	if str(unknown.get("result", {}).get("reason", "")) != "unknown_login":
		push_error("The unknown login was refused for the wrong reason")
		return false

	var wrong: Dictionary = service.call("login_async", LOGIN, WRONG_PASSWORD)
	if bool(wrong.get("result", {}).get("ok", false)):
		push_error("A wrong password must be refused")
		return false
	if str(wrong.get("result", {}).get("reason", "")) != "password_mismatch":
		push_error("The wrong password was refused for the wrong reason")
		return false

	var login: Dictionary = service.call("login_async", LOGIN, PASSWORD)
	var result: Dictionary = login.get("result", {})
	if not bool(result.get("ok", false)):
		push_error("The login was refused: %s" % str(result.get("reason", "")))
		return false
	if str(result.get("login", "")) != LOGIN:
		push_error("The login did not keep the name of the account")
		return false
	if not (result.get("characters", []) as Array).is_empty():
		push_error("A new account has no characters yet")
		return false
	return true


## Checks the characters of a login and the choice of one of them.
func _check_characters(service: RefCounted) -> bool:
	var created: Dictionary = service.call(
		"create_character",
		LOGIN,
		"Hero",
	)
	if not bool(created.get("ok", false)):
		push_error(
			"The character was not created: %s" % str(created.get("reason", ""))
		)
		return false
	var character_id: String = str(created.get("character_id", ""))
	var character_token: String = str(created.get("character_token", ""))
	if character_id.is_empty() or character_token.is_empty():
		push_error("The new character has no identity")
		return false

	var list_result: Dictionary = service.call("list_characters", LOGIN)
	if not bool(list_result.get("ok", false)):
		push_error("The list of the characters failed")
		return false
	var characters: Array = list_result.get("characters", [])
	if characters.size() != 1:
		push_error("The account must own exactly one character")
		return false
	var entry: Dictionary = characters[0]
	if str(entry.get("character_name", "")) != "Hero":
		push_error("The list of the characters has the wrong name")
		return false
	if int(entry.get("level", 0)) != 1:
		push_error("The list of the characters has the wrong level")
		return false

	var foreign: Dictionary = service.call(
		"select_character",
		character_id,
		"",
		"another_player",
	)
	if bool(foreign.get("ok", false)):
		push_error("A character of another account must not open")
		return false
	if str(foreign.get("reason", "")) != "not_your_character":
		push_error("The foreign character was refused for the wrong reason")
		return false

	var wrong_secret: Dictionary = service.call(
		"select_character",
		character_id,
		"a-secret-of-another-client",
		"",
	)
	if bool(wrong_secret.get("ok", false)):
		push_error("A wrong secret must not open a character")
		return false
	if str(wrong_secret.get("reason", "")) != "identity_mismatch":
		push_error("The wrong secret was refused for the wrong reason")
		return false

	var opened: Dictionary = service.call(
		"select_character",
		character_id,
		"",
		LOGIN,
	)
	if not bool(opened.get("ok", false)):
		push_error(
			"The character did not open: %s" % str(opened.get("reason", ""))
		)
		return false
	var rotated_token: String = str(opened.get("character_token", ""))
	if rotated_token.is_empty():
		push_error("The server did not issue a secret for the session")
		return false
	if rotated_token == character_token:
		push_error("The secret of the session must be new for every session")
		return false

	var resumed: Dictionary = service.call(
		"select_character",
		character_id,
		rotated_token,
		"",
	)
	if not bool(resumed.get("ok", false)):
		push_error(
			"The character did not open with its secret: %s"
			% str(resumed.get("reason", ""))
		)
		return false
	return true
