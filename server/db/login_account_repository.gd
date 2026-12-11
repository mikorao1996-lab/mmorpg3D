extends RefCounted

## The repository of the logins of the players.
##
## The repository owns the SQL of the logins and of the characters they own.
## It never decides whether a password is correct and never decides whether a
## character may be opened: the account service asks the hasher and the
## service of the characters and writes the result here.
##
## The stored hash, the salt, and the algorithm of the row are enough to
## verify a password, so the table never holds a password itself.

const CREATE_LOGIN_SQL: String = (
	"INSERT INTO account_logins ("
	+ "login, password_hash, password_salt, password_algo"
	+ ") VALUES ($1::text, $2::text, $3::text, $4::text)"
)

const LOAD_LOGIN_SQL: String = (
	"SELECT login, password_hash, password_salt, password_algo, "
	+ "created_at::text AS created_at, rotated_at::text AS rotated_at, "
	+ "revoked_at::text AS revoked_at "
	+ "FROM account_logins WHERE login = $1::text"
)

const LIST_CHARACTERS_SQL: String = (
	"SELECT c.character_id::text AS character_id, c.character_name, "
	+ "c.level::text AS level, c.zone_id, c.class_id "
	+ "FROM account_characters a "
	+ "JOIN characters c ON c.character_id = a.character_id "
	+ "WHERE a.login = $1::text "
	+ "ORDER BY c.character_name, c.character_id::text"
)

const LINK_CHARACTER_SQL: String = (
	"INSERT INTO account_characters (login, character_id) "
	+ "VALUES ($1::text, $2::uuid) ON CONFLICT DO NOTHING"
)

const OWNS_CHARACTER_SQL: String = (
	"SELECT login FROM account_characters "
	+ "WHERE login = $1::text AND character_id = $2::uuid"
)

const LOGIN_FIELDS: Array[String] = [
	"login",
	"password_hash",
	"password_salt",
	"password_algo",
]

var _connection: RefCounted


func _init(connection: RefCounted) -> void:
	_connection = connection


## Stores a login with the hash of its password.
func create_login(
	login: String,
	password_hash: String,
	password_salt: String,
	password_algo: String,
) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return _failure("Login must not be empty.")
	if password_hash.is_empty() or password_salt.is_empty():
		return _failure("The hash and the salt of the password must not be empty.")
	if password_algo.is_empty():
		return _failure("The algorithm of the password must not be empty.")
	var query_result: Dictionary = _execute(
		CREATE_LOGIN_SQL,
		[trimmed_login, password_hash, password_salt, password_algo],
	)
	if not _is_ok(query_result):
		return query_result
	if int(query_result.get("affected_rows", 0)) != 1:
		return _failure("PostgreSQL did not confirm the login write.")
	return query_result


## Reads the credentials of a login.
##
## The result carries `found`, so the caller can tell an unknown login from
## a failed query.
func load_login(login: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return _failure("Login must not be empty.")
	var query_result: Dictionary = _execute(LOAD_LOGIN_SQL, [trimmed_login])
	if not _is_ok(query_result):
		return query_result
	if typeof(query_result.get("rows")) != TYPE_ARRAY:
		return _failure("PostgreSQL returned a malformed login query result.")

	var rows: Array = query_result["rows"]
	if rows.is_empty():
		return {"ok": true, "found": false}
	if rows.size() != 1 or typeof(rows[0]) != TYPE_DICTIONARY:
		return _failure("PostgreSQL returned an invalid login row count or shape.")

	var decode_result: Dictionary = _decode_login(rows[0])
	if not _is_ok(decode_result):
		return decode_result
	return {
		"ok": true,
		"found": true,
		"login": decode_result["login"],
	}


## Reads the characters of a login.
##
## The result carries the name, the level, and the zone of every character,
## so the screen of the client can show the characters of the player without
## asking the server for every one of them again.
func list_characters(login: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return _failure("Login must not be empty.")
	var query_result: Dictionary = _execute(LIST_CHARACTERS_SQL, [trimmed_login])
	if not _is_ok(query_result):
		return query_result
	if typeof(query_result.get("rows")) != TYPE_ARRAY:
		return _failure("PostgreSQL returned a malformed character list result.")

	var rows: Array = query_result["rows"]
	var characters: Array = []
	for row_value: Variant in rows:
		if typeof(row_value) != TYPE_DICTIONARY:
			return _failure("PostgreSQL returned an invalid character list row.")
		var row: Dictionary = row_value
		var level_text: String = str(row.get("level", ""))
		if not level_text.is_valid_int():
			return _failure("PostgreSQL returned an invalid character level.")
		characters.append({
			"character_id": str(row.get("character_id", "")),
			"character_name": str(row.get("character_name", "")),
			"level": int(level_text),
			"zone_id": str(row.get("zone_id", "")),
			"class_id": str(row.get("class_id", "")),
		})
	return {"ok": true, "characters": characters}


## Binds a character to a login.
func link_character(login: String, character_id: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return _failure("Login must not be empty.")
	if character_id.strip_edges().is_empty():
		return _failure("Character ID must not be empty.")
	var query_result: Dictionary = _execute(
		LINK_CHARACTER_SQL,
		[trimmed_login, character_id],
	)
	if not _is_ok(query_result):
		return query_result
	return {"ok": true, "error": ""}


## Reports whether a login owns a character.
func owns_character(login: String, character_id: String) -> Dictionary:
	var trimmed_login: String = login.strip_edges()
	if trimmed_login.is_empty():
		return {"ok": true, "owned": false}
	if character_id.strip_edges().is_empty():
		return {"ok": true, "owned": false}
	var query_result: Dictionary = _execute(
		OWNS_CHARACTER_SQL,
		[trimmed_login, character_id],
	)
	if not _is_ok(query_result):
		return query_result
	if typeof(query_result.get("rows")) != TYPE_ARRAY:
		return _failure("PostgreSQL returned a malformed ownership result.")
	var rows: Array = query_result["rows"]
	return {"ok": true, "owned": not rows.is_empty()}


func _decode_login(row: Dictionary) -> Dictionary:
	for field: String in LOGIN_FIELDS:
		if not row.has(field):
			return _failure("PostgreSQL login row is missing field %s." % field)
	return {
		"ok": true,
		"login": {
			"login": str(row["login"]),
			"password_hash": str(row["password_hash"]),
			"password_salt": str(row["password_salt"]),
			"password_algo": str(row["password_algo"]),
			"created_at": _text_of(row.get("created_at", "")),
			"rotated_at": _text_of(row.get("rotated_at", "")),
			"revoked_at": _text_of(row.get("revoked_at", "")),
		},
	}


## Returns the text of a column of the row.
##
## A column that is NULL comes back from the driver as a null value, and the
## text of a null value is the word "<null>". A timestamp that was never
## set must be an empty text, so a null value becomes an empty text here.
func _text_of(value: Variant) -> String:
	if value == null:
		return ""
	return str(value)


func _execute(query: String, parameters: Array = []) -> Dictionary:
	var result: Variant = _connection.call("execute_query", query, parameters)
	if typeof(result) != TYPE_DICTIONARY:
		return _failure("PostgreSQL driver returned a malformed query result.")
	return result


func _is_ok(result: Dictionary) -> bool:
	return bool(result.get("ok", false))


func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
