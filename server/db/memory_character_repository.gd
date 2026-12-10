extends RefCounted

## The in-memory repository of the characters.
##
## The repository follows the contract of `server/db/character_repository.gd`,
## so the character service and the server work the same way with and without
## PostgreSQL. It is the mode of the server on a machine that has no native
## driver and no database: the characters live as long as the process lives,
## and the progress of a character is gone with it.
##
## The behaviour follows `tests/support/in_memory_character_repository.gd`,
## which is the double of the same contract in the tests.

var characters: Dictionary = {}


## Stores a character and fails when it already exists.
func create_character(character: Dictionary) -> Dictionary:
	var character_id: String = str(character["character_id"])
	if characters.has(character_id):
		return {"ok": false, "error": "The character already exists."}
	characters[character_id] = character.duplicate(true)
	return {"ok": true, "error": ""}


## Stores a character and replaces an existing one.
func save_character(character: Dictionary) -> Dictionary:
	characters[str(character["character_id"])] = character.duplicate(true)
	return {"ok": true, "error": ""}


## Reads a character by its identifier.
##
## The result carries `found`, so the caller can tell an unknown character
## from a failed read.
func load_character(character_id: String) -> Dictionary:
	if not characters.has(character_id):
		return {"ok": true, "found": false}
	return {
		"ok": true,
		"found": true,
		"character": characters[character_id].duplicate(true),
	}
