extends RefCounted

## Unit checks of the decoding of a row of the accounts.
##
## The driver returns a column that is NULL as a null value, and the text of
## a null value is the word "<null>". A timestamp that was never set must
## be an empty text, or the server reads every account as a revoked one and
## refuses the login of a character that never was revoked.

const AccountRepositoryType: GDScript = preload("res://server/db/account_repository.gd")


func run() -> bool:
	var repository: RefCounted = AccountRepositoryType.new(null)
	var decoded: Dictionary = repository.call("_decode_account", {
		"character_id": "11111111-2222-3333-4444-555555555555",
		"password_hash": "a-hash",
		"password_salt": "a-salt",
		"password_algo": "pbkdf2_sha256",
		"created_at": "2026-12-10 12:00:00+00",
		"rotated_at": null,
		"revoked_at": null,
	})
	if not bool(decoded.get("ok", false)):
		push_error("a row of an account must decode")
		return false
	var account: Dictionary = decoded.get("account", {})

	if str(account.get("revoked_at", "x")) != "":
		push_error("a revoked_at that is NULL must decode as an empty text")
		return false
	if str(account.get("rotated_at", "x")) != "":
		push_error("a rotated_at that is NULL must decode as an empty text")
		return false
	if str(account.get("created_at", "")) != "2026-12-10 12:00:00+00":
		push_error("a created_at that is set must keep its text")
		return false
	if str(account.get("password_algo", "")) != "pbkdf2_sha256":
		push_error("the algorithm of an account must survive the decoding")
		return false

	return true
