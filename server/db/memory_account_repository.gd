extends RefCounted

## The in-memory repository of the accounts.
##
## The repository follows the contract of `server/db/account_repository.gd`,
## so the session service and the server work the same way with and without
## PostgreSQL. It is the mode of the server on a machine that has no native
## driver and no database: the credentials live as long as the process lives.

var accounts: Dictionary = {}


## Stores the credentials of a character and fails when they are there.
func create_account(account: Dictionary) -> Dictionary:
	var character_id: String = str(account["character_id"])
	if accounts.has(character_id):
		return {"ok": false, "error": "The account already exists."}
	var stored: Dictionary = account.duplicate(true)
	stored["created_at"] = ""
	stored["rotated_at"] = ""
	stored["revoked_at"] = ""
	accounts[character_id] = stored
	return {"ok": true, "error": ""}


## Reads the credentials of a character.
func load_account(character_id: String) -> Dictionary:
	if not accounts.has(character_id):
		return {"ok": true, "found": false}
	return {
		"ok": true,
		"found": true,
		"account": accounts[character_id].duplicate(true),
	}


## Writes a new hash of a password over the old one.
func update_password(
	character_id: String,
	password_hash: String,
	password_salt: String,
	password_algo: String,
) -> Dictionary:
	if not accounts.has(character_id):
		return {"ok": false, "error": "The account does not exist."}
	var account: Dictionary = accounts[character_id]
	account["password_hash"] = password_hash
	account["password_salt"] = password_salt
	account["password_algo"] = password_algo
	account["rotated_at"] = "rotated"
	return {"ok": true, "error": ""}


## Revokes the credentials of a character.
func revoke_account(character_id: String) -> Dictionary:
	if not accounts.has(character_id):
		return {"ok": false, "error": "The account does not exist."}
	var account: Dictionary = accounts[character_id]
	account["revoked_at"] = "revoked"
	return {"ok": true, "error": ""}
