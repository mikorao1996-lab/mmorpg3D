class_name QuestProgressReporter
extends RefCounted

## Reports the changes of the quests of the player.
##
## The tracker of the client shows the state of the quests, but the player also
## needs to know what happened: a quest was taken, the progress of a quest
## grew, a quest is ready to be handed in, or a quest is done. The reporter
## compares the quest states of the last snapshot with the states of the new
## one and reports the changes, so the client tells the player what the server
## decided without changing the state of the quests itself.

const STATUS_ACTIVE: String = "active"
const STATUS_COMPLETED: String = "completed"
const STATUS_TURNED_IN: String = "turned_in"

## The states of the quests of the last snapshot.
var _states: Dictionary = {}
## Reports whether the first snapshot was already read.
##
## The first snapshot tells the state of the quests of the character, so it is
## not a change and it is not reported.
var _primed: bool = false


## Reads the quest states of a snapshot and returns the changes.
##
## Every message carries the key of the translation and its arguments, so the
## client formats the message in the language of the player.
func update(quest_states: Array) -> Array:
	var messages: Array = []
	var current: Dictionary = {}
	for entry: Variant in quest_states:
		if not entry is Array or (entry as Array).size() < 7:
			continue
		var values: Array = entry
		current[str(values[0])] = {
			"status": str(values[1]),
			"progress": int(values[2]),
			"count": int(values[3]),
			"name_key": str(values[4]),
		}
	if not _primed:
		_primed = true
		_states = current
		return messages
	for quest_id: String in current:
		var state: Dictionary = current[quest_id]
		var previous: Dictionary = _states.get(quest_id, {})
		if previous.is_empty():
			if str(state["status"]) == STATUS_ACTIVE:
				messages.append({
					"key": "quest_accepted",
					"params": [str(state["name_key"])],
				})
			continue
		var previous_status: String = str(previous["status"])
		var previous_progress: int = int(previous["progress"])
		var status: String = str(state["status"])
		var progress: int = int(state["progress"])
		if status == previous_status and progress == previous_progress:
			continue
		if status == STATUS_COMPLETED and previous_status != STATUS_COMPLETED:
			messages.append({
				"key": "quest_ready",
				"params": [str(state["name_key"]), progress, int(state["count"])],
			})
		elif status == STATUS_TURNED_IN and previous_status != STATUS_TURNED_IN:
			messages.append({
				"key": "quest_done",
				"params": [str(state["name_key"])],
			})
		elif progress > previous_progress:
			messages.append({
				"key": "quest_progress",
				"params": [str(state["name_key"]), progress, int(state["count"])],
			})
	_states = current
	return messages
