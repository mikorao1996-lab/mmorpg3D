extends RefCounted

## Checks when an NPC greets the player.
##
## An NPC greets the player when the player walks into its reach, and it greets
## the player again when the player walks away and comes back.

const NpcGreetingTrackerType: GDScript = preload(
	"res://client/scripts/npc_greeting_tracker.gd"
)

const NPC_ID: String = "quest_giver_mira"


func run() -> bool:
	if not _check_greeting():
		return false
	if not _check_no_second_greeting():
		return false
	if not _check_greeting_again():
		return false
	return true


## Checks that the NPC greets the player when the player comes close.
func _check_greeting() -> bool:
	var tracker: RefCounted = NpcGreetingTrackerType.new()
	var greetings: Array = tracker.update(
		Vector3(10.0, 0.0, 0.0),
		_npc_states(),
		_npc_definitions(),
	)
	if greetings.size() != 0:
		push_error("An NPC greeted a player that stands far away")
		return false
	greetings = tracker.update(
		Vector3(1.0, 0.0, 0.0),
		_npc_states(),
		_npc_definitions(),
	)
	if greetings.size() != 1:
		push_error("An NPC did not greet the player that came close")
		return false
	if str(greetings[0]) != NPC_ID:
		push_error("An NPC greeted the player with the wrong identifier")
		return false
	return true


## Checks that an NPC greets the player only once.
func _check_no_second_greeting() -> bool:
	var tracker: RefCounted = NpcGreetingTrackerType.new()
	tracker.update(Vector3(1.0, 0.0, 0.0), _npc_states(), _npc_definitions())
	var greetings: Array = tracker.update(
		Vector3(1.5, 0.0, 0.0),
		_npc_states(),
		_npc_definitions(),
	)
	if greetings.size() != 0:
		push_error("An NPC greeted the player twice in a row")
		return false
	return true


## Checks that an NPC greets the player again after the player left.
func _check_greeting_again() -> bool:
	var tracker: RefCounted = NpcGreetingTrackerType.new()
	tracker.update(Vector3(1.0, 0.0, 0.0), _npc_states(), _npc_definitions())
	tracker.update(Vector3(20.0, 0.0, 0.0), _npc_states(), _npc_definitions())
	var greetings: Array = tracker.update(
		Vector3(1.0, 0.0, 0.0),
		_npc_states(),
		_npc_definitions(),
	)
	if greetings.size() != 1:
		push_error("An NPC did not greet the player that came back")
		return false
	return true


## The place of the NPC of the test.
func _npc_states() -> Dictionary:
	return {
		NPC_ID: {"position": Vector3(0.0, 0.0, 0.0)},
	}


## The definition of the NPC of the test.
func _npc_definitions() -> Dictionary:
	return {
		NPC_ID: {"interaction_range": 3.0},
	}