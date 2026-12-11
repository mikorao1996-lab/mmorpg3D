extends RefCounted

## Checks the validation of the JSONB fields of a stored character.
##
## Godot parses every JSON number as a float. A quest progress that comes back
## from PostgreSQL is therefore a float even when the column held an integer.
## The repository has to accept a whole float and turn it into an integer,
## otherwise a character loaded from the database can never be saved again.

const CharacterRepositoryType: GDScript = preload(
	"res://server/db/character_repository.gd"
)


func run() -> bool:
	var repository: RefCounted = CharacterRepositoryType.new(null)
	var quests: Dictionary = {
		"rat_cull": {"status": "active", "progress": 4.0},
		"pelt_hunt": {"status": "turned_in", "progress": 2.0},
	}
	var error: String = str(repository.call("_validate_quests", quests))
	if not error.is_empty():
		push_error("A whole JSONB quest progress was rejected: %s" % error)
		return false
	var fractional: Dictionary = {"rat_cull": {"status": "active", "progress": 4.5}}
	error = str(repository.call("_validate_quests", fractional))
	if error.is_empty():
		push_error("A fractional quest progress was accepted")
		return false
	repository.call("_normalize_quest_progress", quests)
	for quest_id: Variant in quests:
		var progress: Variant = (quests[quest_id] as Dictionary)["progress"]
		if typeof(progress) != TYPE_INT:
			push_error("The quest progress of %s was not converted to an integer" % quest_id)
			return false
	return true
