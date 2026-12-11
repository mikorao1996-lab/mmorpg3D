extends RefCounted

## Chooses where the server keeps the characters.
##
## The server has two storages: PostgreSQL and the in-memory repository. The
## mode decides which one is used:
##
## - `postgres` asks for PostgreSQL and fails when it is not there.
## - `memory` keeps the characters in the memory of the process.
## - `auto` asks for PostgreSQL and falls back to the memory, so a machine
##   without a database can still start the server.
##
## The mode comes from the argument `--db-mode=` or from the environment
## variable `MMORPG3D_DB_MODE`, and the default is `auto`.

const CharacterRepositoryType: GDScript = preload("res://server/db/character_repository.gd")
const MemoryCharacterRepositoryType: GDScript = preload("res://server/db/memory_character_repository.gd")
const AccountRepositoryType: GDScript = preload("res://server/db/account_repository.gd")
const MemoryAccountRepositoryType: GDScript = preload("res://server/db/memory_account_repository.gd")
const LoginAccountRepositoryType: GDScript = preload("res://server/db/login_account_repository.gd")
const MemoryLoginAccountRepositoryType: GDScript = preload("res://server/db/memory_login_account_repository.gd")
const DatabaseBootstrapType: GDScript = preload("res://server/db/database_bootstrap.gd")
const PROJECT_LOGGER: GDScript = preload("res://shared/logging/project_logger.gd")

const MODE_POSTGRES: String = "postgres"
const MODE_MEMORY: String = "memory"
const MODE_AUTO: String = "auto"

const MODE_ARGUMENT: String = "--db-mode="
const MODE_ENVIRONMENT: String = "MMORPG3D_DB_MODE"


## Returns the mode of the storage that the server should use.
##
## An unknown mode falls back to `auto`, so a wrong value in the environment
## never keeps the server from starting.
static func resolve_mode() -> String:
	var argument_value: String = _read_argument(MODE_ARGUMENT)
	if not argument_value.is_empty():
		return _normalize_mode(argument_value)
	var environment_value: String = OS.get_environment(MODE_ENVIRONMENT).strip_edges()
	if not environment_value.is_empty():
		return _normalize_mode(environment_value)
	return MODE_AUTO


## Opens the storage of the characters.
##
## The result carries the repository, the mode that was used, and the
## connection of PostgreSQL when there is one. The connection belongs to the
## caller, so the server can close it when it stops.
func open(mode: String = MODE_AUTO) -> Dictionary:
	if mode == MODE_MEMORY:
		return _open_memory()
	if mode == MODE_POSTGRES:
		return _open_postgres(true)
	return _open_postgres(false)


## Opens the in-memory repository.
func _open_memory() -> Dictionary:
	PROJECT_LOGGER.log_info(
		"Character storage: in-memory repository (the characters are gone with the server)"
	)
	return {
		"ok": true,
		"mode": MODE_MEMORY,
		"repository": MemoryCharacterRepositoryType.new(),
		"account_repository": MemoryAccountRepositoryType.new(),
		"login_repository": MemoryLoginAccountRepositoryType.new(),
		"connection": null,
		"error": "",
	}


## Opens the PostgreSQL repository.
##
## With `required` the mode `postgres` fails when PostgreSQL is not there.
## Without it the mode `auto` falls back to the memory, so the server starts
## on a machine without a database.
func _open_postgres(required: bool) -> Dictionary:
	var database_result: Dictionary = DatabaseBootstrapType.new().connect_and_migrate()
	if bool(database_result.get("ok", false)):
		var connection: RefCounted = database_result["connection"]
		PROJECT_LOGGER.log_info(
			"Character storage: PostgreSQL (connection and migrations are ready)"
		)
		return {
			"ok": true,
			"mode": MODE_POSTGRES,
			"repository": CharacterRepositoryType.new(connection),
			"account_repository": AccountRepositoryType.new(connection),
			"login_repository": LoginAccountRepositoryType.new(connection),
			"connection": connection,
			"error": "",
		}

	var error_message: String = str(database_result.get("error", "Unknown database error."))
	if required:
		return {
			"ok": false,
			"mode": MODE_POSTGRES,
			"repository": null,
			"account_repository": null,
			"login_repository": null,
			"connection": null,
			"error": error_message,
		}
	PROJECT_LOGGER.log_warning(
		"PostgreSQL is not available (%s); the server uses the in-memory repository"
		% error_message
	)
	return _open_memory()


## Returns the mode of a text, or `auto` when the text names no mode.
static func _normalize_mode(value: String) -> String:
	match value.strip_edges().to_lower():
		MODE_POSTGRES:
			return MODE_POSTGRES
		MODE_MEMORY:
			return MODE_MEMORY
	return MODE_AUTO


## Reads the value of an argument of the command line.
static func _read_argument(prefix: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length()).strip_edges()
	return ""
