extends RefCounted

## Checks the reports of the changes of the quests.
##
## The reporter tells the player about a new quest, about the progress of a
## quest, about a quest that is ready to be handed in, and about a quest that
## is done. The first snapshot of the world is not a change, so it is not
## reported.

const QuestProgressReporterType: GDScript = preload(
	"res://client/scripts/quest_progress_reporter.gd"
)


func run() -> bool:
	if not _check_first_snapshot():
		return false
	if not _check_accepted():
		return false
	if not _check_progress():
		return false
	if not _check_ready():
		return false
	if not _check_done():
		return false
	return true


## Checks that the first snapshot is not a change.
func _check_first_snapshot() -> bool:
	var reporter: RefCounted = QuestProgressReporterType.new()
	var messages: Array = reporter.update([
		["slime_problem", "active", 0, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	if messages.size() != 0:
		push_error("The first snapshot was reported as a change")
		return false
	return true


## Checks that a new quest is reported.
func _check_accepted() -> bool:
	var reporter: RefCounted = QuestProgressReporterType.new()
	reporter.update([])
	var messages: Array = reporter.update([
		["slime_problem", "active", 0, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	if messages.size() != 1:
		push_error("A new quest was not reported")
		return false
	if str(messages[0].get("key", "")) != "quest_accepted":
		push_error("A new quest was reported as the wrong event")
		return false
	return true


## Checks that the progress of a quest is reported.
func _check_progress() -> bool:
	var reporter: RefCounted = QuestProgressReporterType.new()
	reporter.update([])
	reporter.update([
		["slime_problem", "active", 0, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	var messages: Array = reporter.update([
		["slime_problem", "active", 1, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	if messages.size() != 1:
		push_error("The progress of a quest was not reported")
		return false
	if str(messages[0].get("key", "")) != "quest_progress":
		push_error("The progress of a quest was reported as the wrong event")
		return false
	var params: Array = messages[0].get("params", [])
	if params.size() < 3 or int(params[1]) != 1 or int(params[2]) != 3:
		push_error("The report of the progress holds the wrong numbers")
		return false
	return true


## Checks that a quest that is ready to be handed in is reported.
func _check_ready() -> bool:
	var reporter: RefCounted = QuestProgressReporterType.new()
	reporter.update([])
	reporter.update([
		["slime_problem", "active", 2, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	var messages: Array = reporter.update([
		["slime_problem", "completed", 3, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	if messages.size() != 1:
		push_error("A quest that is ready was not reported")
		return false
	if str(messages[0].get("key", "")) != "quest_ready":
		push_error("A quest that is ready was reported as the wrong event")
		return false
	return true


## Checks that a quest that is done is reported.
func _check_done() -> bool:
	var reporter: RefCounted = QuestProgressReporterType.new()
	reporter.update([])
	reporter.update([
		["slime_problem", "completed", 3, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	var messages: Array = reporter.update([
		["slime_problem", "turned_in", 3, 3, "quest_slime_problem", "kill", "training_slime"],
	])
	if messages.size() != 1:
		push_error("A quest that is done was not reported")
		return false
	if str(messages[0].get("key", "")) != "quest_done":
		push_error("A quest that is done was reported as the wrong event")
		return false
	return true