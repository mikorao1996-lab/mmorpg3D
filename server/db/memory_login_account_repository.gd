extends RefCounted

## The in-memory repository of the logins of the players.
##
## The repository follows the contract of
## `server/db/login_account_repository.gd`, so the account service and the
## server work the same way with and without PostgreSQL. It is the mode of
## the server on a machine that has no native driver and no database: the
## logins live as long as the process lives.

var logins: Dictionary = {}
var characters: Dictionary = {}


## Stores a login with the hash of its password.
func create_login(
	login: String,
	password_hash: String,
	password_salt: String,
	password_algo: String,
) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return {"ok": false, "error": "Login must not be empty."}
	if logins.has(trimmed_login):
		return {"ok": false, "error": "The login already exists."}
	logins[trimmed_login] = {
		"login": trimmed_login,
		"password_hash": password_hash,
		"password_salt": password_salt,
		"password_algo": password_algo,
		"created_at": "",
		"rotated_at": "",
		"revoked_at": "",
	}
	if not characters.has(trimmed_login):
		characters[trimmed_login] = []
	return {"ok": true, "error": ""}


## Reads the credentials of a login.
func load_login(login: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if not logins.has(trimmed_login):
		return {"ok": true, "found": false}
	return {
		"ok": true,
		"found": true,
		"login": (logins[trimmed_login] as Dictionary).duplicate(true),
	}


## Reads the characters of a login.
##
## The characters of the memory repository are the rows the account service
## hands to it, so the list carries the same fields as the list of the
## PostgreSQL repository.
func list_characters(login: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	var entries: Array = characters.get(trimmed_login, [])
	var result: Array = []
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		result.append((entry as Dictionary).duplicate(true))
	return {"ok": true, "characters": result}


## Binds a character to a login.
func link_character(login: String, character_id: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return {"ok": false, "error": "Login must not be empty."}
	if character_id.strip_edges().is_empty():
		return {"ok": false, "error": "Character ID must not be empty."}
	if not logins.has(trimmed_login):
		return {"ok": false, "error": "The login does not exist."}
	var entries: Array = characters.get(trimmed_login, [])
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		if str((entry as Dictionary).get("character_id", "")) == character_id:
			return {"ok": true, "error": ""}
	entries.append({
		"character_id": character_id,
		"character_name": "",
		"level": 1,
		"zone_id": "",
		"class_id": "",
	})
	characters[trimmed_login] = entries
	return {"ok": true, "error": ""}


## Reports whether a login owns a character.
func owns_character(login: String, character_id: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	var entries: Array = characters.get(trimmed_login, [])
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		if str((entry as Dictionary).get("character_id", "")) == character_id:
			return {"ok": true, "owned": true}
	return {"ok": true, "owned": false}


## Keeps the data of a character in the list of its login.
##
## The service of the characters knows the name, the level, and the zone of a
## character after it has opened it, so the memory repository updates the
## list with them. The PostgreSQL repository reads them from the table of the
## characters itself.
func update_character(
	login: String,
	character_id: String,
	character_name: String,
	level: int,
	zone_id: String,
	class_id: String,
) -> void:
	var trimmed_login: String = login.strip_edges()
	var entries: Array = characters.get(trimmed_login, [])
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		var character: Dictionary = entry
		if str(character.get("character_id", "")) != character_id:
			continue
		character["character_name"] = character_name
		character["level"] = level
		character["zone_id"] = zone_id
		character["class_id"] = class_id
		return
