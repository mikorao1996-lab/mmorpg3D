class_name CharacterIdentity
extends RefCounted

## The identity of the client on this machine.
##
## The server issues the identifier and the secret of a character on the
## first connection, and the client keeps them in the user directory. The
## client only sends the pair back to the server: it never stores or sends
## the progress of a character.
##
## The secret is a bearer token of the session. Since protocol version 11
## the transport is protected, so the token and the password travel
## inside the protected channel and are not readable on the wire.
##
## The file holds the login of the account of the player and the secret of
## every character of it, so the client can offer the player the character
## he played last without asking for the password again.
##
## The password of the character is kept next to the identity. The file
## lives in the user directory of the machine, so the password is only as
## safe as that directory; a build that has to keep it safe has to move
## it into the key store of the system.

const DEFAULT_PATH: String = "user://character_identity.json"

var character_id: String = ""
var character_token: String = ""
var character_name: String = ""
var password: String = ""
## The login of the account of the player.
var account_login: String = ""
## The secret of every character of the account, by its identifier.
var character_tokens: Dictionary = {}
var identity_path: String = DEFAULT_PATH


func _init(path: String = DEFAULT_PATH) -> void:
	identity_path = path
	load_identity()


## Loads the stored identity of the client.
##
## The result is `false` when there is no identity yet, which is the normal
## state of a fresh installation.
func load_identity() -> bool:
	if not FileAccess.file_exists(identity_path):
		return false
	var file: FileAccess = FileAccess.open(identity_path, FileAccess.READ)
	if file == null:
		push_error("Could not read the character identity: %s" % identity_path)
		return false
	var content: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(content)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("The character identity is not a valid document")
		return false
	var data: Dictionary = parsed
	character_id = str(data.get("character_id", ""))
	character_token = str(data.get("character_token", ""))
	character_name = str(data.get("character_name", ""))
	password = str(data.get("password", ""))
	account_login = str(data.get("account_login", ""))
	character_tokens = {}
	var stored_tokens: Variant = data.get("character_tokens", {})
	if stored_tokens is Dictionary:
		for key: Variant in (stored_tokens as Dictionary):
			character_tokens[str(key)] = str((stored_tokens as Dictionary)[key])
	return not character_id.is_empty()


## Stores the identity of the character and keeps it on disk.
##
## An empty secret keeps the stored one, because the server only sends the
## secret when it issues it. The same holds for the password.
func store(
	new_character_id: String,
	new_character_token: String = "",
	new_password: String = "",
) -> bool:
	if new_character_id.strip_edges().is_empty():
		return false
	character_id = new_character_id.strip_edges()
	if not new_character_token.strip_edges().is_empty():
		character_token = new_character_token.strip_edges()
		character_tokens[character_id] = character_token
	if not new_password.is_empty():
		password = new_password
	return _write_identity()


## Stores the secret of a character and the name of it.
##
## The client keeps the secret of every character of the account, so the
## player can come back to any of them without typing the password again.
func store_character(
	new_character_id: String,
	new_character_token: String,
	new_character_name: String = "",
) -> bool:
	if new_character_id.strip_edges().is_empty():
		return false
	character_id = new_character_id.strip_edges()
	if not new_character_token.strip_edges().is_empty():
		character_token = new_character_token.strip_edges()
	if not new_character_name.strip_edges().is_empty():
		character_name = new_character_name.strip_edges()
	character_tokens[character_id] = character_token
	return _write_identity()


## Keeps the login of the account of the player on disk.
func set_account_login(new_account_login: String) -> bool:
	account_login = new_account_login.strip_edges()
	return _write_identity()


## Returns the secret of a character.
func token_for(stored_character_id: String) -> String:
	if stored_character_id.strip_edges() == character_id:
		return character_token
	return str(character_tokens.get(stored_character_id.strip_edges(), ""))


## Reports whether the client knows a character it can come back to.
func has_saved_character() -> bool:
	return not character_id.is_empty() and not character_token.is_empty()


## Stores the password of the character and keeps it on disk.
##
## The client sends the password inside the protected channel, so the
## server can verify it without reading it on the wire.
func set_password(new_password: String) -> bool:
	password = new_password
	return _write_identity()


## Writes the identity of the character to the disk.
func _write_identity() -> bool:
	var file: FileAccess = FileAccess.open(identity_path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write the character identity: %s" % identity_path)
		return false
	file.store_string(JSON.stringify({
		"character_id": character_id,
		"character_token": character_token,
		"character_name": character_name,
		"password": password,
		"account_login": account_login,
		"character_tokens": character_tokens,
	}))
	file.close()
	return true


## Forgets the stored identity.
##
## The next connection then starts a new character.
func clear() -> void:
	character_id = ""
	character_token = ""
	character_name = ""
	password = ""
	account_login = ""
	character_tokens = {}
	var directory: DirAccess = DirAccess.open("user://")
	if directory != null:
		directory.remove(identity_path.get_file())
