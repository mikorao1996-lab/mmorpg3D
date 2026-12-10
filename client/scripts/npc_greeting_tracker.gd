class_name NpcGreetingTracker
extends RefCounted

## Decides when an NPC greets the player.
##
## The tracker watches the distance between the player and the NPCs of the
## zone. When the player walks into the reach of an NPC, the NPC greets it
## once, and the greeting happens again when the player walks away and comes
## back. The tracker only decides when the greeting happens: the client shows
## it and the server keeps the state of the quest.

## The share of the reach of an NPC that the player has to leave before the
## NPC greets it again.
const LEAVE_FACTOR: float = 1.35

## The NPCs that already greeted the player.
var _greeted: Dictionary = {}


## Returns the NPCs that greet the player at the moment.
##
## The player position comes from the last snapshot, and the definitions hold
## the reach of every NPC.
func update(
	player_position: Vector3,
	npc_states: Dictionary,
	npc_definitions: Dictionary,
) -> Array:
	var greetings: Array = []
	for npc_id: String in npc_states:
		var definition: Dictionary = npc_definitions.get(npc_id, {})
		var interaction_range: float = float(definition.get("interaction_range", 0.0))
		if interaction_range <= 0.0:
			continue
		var npc_state: Dictionary = npc_states[npc_id]
		var distance: float = _horizontal_distance(
			player_position,
			npc_state.get("position", Vector3.ZERO),
		)
		var inside: bool = distance <= interaction_range
		var was_greeted: bool = bool(_greeted.get(npc_id, false))
		if inside and not was_greeted:
			_greeted[npc_id] = true
			greetings.append(npc_id)
		elif not inside and distance > interaction_range * LEAVE_FACTOR:
			_greeted.erase(npc_id)
	return greetings


## Returns the distance between two places along the ground.
func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x - to.x, from.z - to.z).length()
