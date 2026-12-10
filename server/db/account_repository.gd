extends RefCounted

## The repository of the accounts of the characters.
##
## The repository owns the SQL of the credentials of a character and the shape
## of the stored data. It never decides whether a password is correct: the
## session service asks the hasher and writes the result here.
##
## The stored hash, the salt, and the algorithm of the row are enough to
## verify a password, so the table never holds a password itself.

const INSERT_SQL: String = (
	"INSERT INTO accounts ("
	+ "character_id, password_hash, password_salt, password_algo"
	+ ") VALUES ($1::uuid, $2::text, $3::text, $4::text)"
)

const LOAD_SQL: String = (
	"SELECT character_id::text AS character_id, password_hash, password_salt, "
	+ "password_algo, created_at::text AS created_at, "
	+ "rotated_at::text AS rotated_at, revoked_at::text AS revoked_at "
	+ "FROM accounts WHERE character_id = $1::uuid"
)

const UPDATE_PASSWORD_SQL: String = (
	"UPDATE accounts SET password_hash = $2::text, password_salt = $3::text, "
	+ "password_algo = $4::text, rotated_at = CURRENT_TIMESTAMP "
	+ "WHERE character_id = $1::uuid"
)

const REVOKE_SQL: String = (
	"UPDATE accounts SET revoked_at = CURRENT_TIMESTAMP "
	+ "WHERE character_id = $1::uuid"
)

const ACCOUNT_FIELDS: Array[String] = [
	"character_id",
	"password_hash",
	"password_salt",
	"password_algo",
]

var _connection: RefCounted


func _init(connection: RefCounted) -> void:
	_connection = connection


## Stores the credentials of a character and fails when they are there.
func create_account(account: Dictionary) -> Dictionary:
	var validation_error: String = _validate_account(account)
	if not validation_error.is_empty():
		return _failure(validation_error)
	var query_result: Dictionary = _execute(
		INSERT_SQL,
		[
			account["character_id"],
			account["password_hash"],
			account["password_salt"],
			account["password_algo"],
		],
	)
	if not _is_ok(query_result):
		return query_result
	if int(query_result.get("affected_rows", 0)) != 1:
		return _failure("PostgreSQL did not confirm the account write.")
	return query_result


## Reads the credentials of a character.
##
## The result carries `found`, so the caller can tell an account that is not
## there from a failed query.
func load_account(character_id: String) -> Dictionary:
	if character_id.strip_edges().is_empty():
		return _failure("Character ID must not be empty.")
	var query_result: Dictionary = _execute(LOAD_SQL, [character_id])
	if not _is_ok(query_result):
		return query_result
	if typeof(query_result.get("rows")) != TYPE_ARRAY:
		return _failure("PostgreSQL returned a malformed account query result.")

	var rows: Array = query_result["rows"]
	if rows.is_empty():
		return {"ok": true, "found": false}
	if rows.size() != 1 or typeof(rows[0]) != TYPE_DICTIONARY:
		return _failure("PostgreSQL returned an invalid account row count or shape.")

	var decode_result: Dictionary = _decode_account(rows[0])
	if not _is_ok(decode_result):
		return decode_result
	return {
		"ok": true,
		"found": true,
		"account": decode_result["account"],
	}


## Writes a new hash of a password over the old one.
func update_password(
	character_id: String,
	password_hash: String,
	password_salt: String,
	password_algo: String,
) -> Dictionary:
	if character_id.strip_edges().is_empty():
		return _failure("Character ID must not be empty.")
	var query_result: Dictionary = _execute(
		UPDATE_PASSWORD_SQL,
		[character_id, password_hash, password_salt, password_algo],
	)
	if not _is_ok(query_result):
		return query_result
	if int(query_result.get("affected_rows", 0)) != 1:
		return _failure("PostgreSQL did not confirm the password change.")
	return query_result


## Revokes the credentials of a character.
##
## A revoked account keeps its hash, so the history of the account stays
## readable, but the next login of the character is refused.
func revoke_account(character_id: String) -> Dictionary:
	if character_id.strip_edges().is_empty():
		return _failure("Character ID must not be empty.")
	var query_result: Dictionary = _execute(REVOKE_SQL, [character_id])
	if not _is_ok(query_result):
		return query_result
	if int(query_result.get("affected_rows", 0)) != 1:
		return _failure("PostgreSQL did not confirm the account revocation.")
	return query_result


func _decode_account(row: Dictionary) -> Dictionary:
	for field: String in ACCOUNT_FIELDS:
		if not row.has(field):
			return _failure("PostgreSQL account row is missing field %s." % field)
	return {
		"ok": true,
		"account": {
			"character_id": str(row["character_id"]),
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


func _validate_account(account: Dictionary) -> String:
	for field: String in ACCOUNT_FIELDS:
		if not account.has(field):
			return "Account is missing field %s." % field
	for field: String in ["character_id", "password_hash", "password_salt", "password_algo"]:
		if typeof(account[field]) != TYPE_STRING or str(account[field]).strip_edges().is_empty():
			return "Account field %s must be a non-empty string." % field
	return ""


func _execute(query: String, parameters: Array = []) -> Dictionary:
	var result: Variant = _connection.call("execute_query", query, parameters)
	if typeof(result) != TYPE_DICTIONARY:
		return _failure("PostgreSQL driver returned a malformed query result.")
	return result


func _is_ok(result: Dictionary) -> bool:
	return bool(result.get("ok", false))


func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
