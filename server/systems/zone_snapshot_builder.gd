class_name ZoneSnapshotBuilder
extends RefCounted

## Builds the world snapshot of a zone for one observer.
##
## The builder only formats the zone state; it never changes it. The zone
## passes its own state, so the snapshot format stays in one place while the
## zone keeps the ownership of the simulation.

const QuestSystemType: GDScript = preload("res://server/systems/quest_system.gd")

## The most ground loot one snapshot carries.
##
## The drops stay in the zone until they are picked up, so a player who farms
## in one spot leaves a pile that grows without a bound. The snapshot keeps the
## nearest drops, so the packet keeps its size whatever happened on the ground.
const MAX_DROPS_PER_SNAPSHOT: int = 128


## Builds the snapshot for the observer.
##
## `zone_data` carries the shared zone state: `players`, `mobs`,
## `mob_definitions`, `npcs`, `drops`, `interest_radius`, `quest_definitions`,
## and `zone_id`.
static func build(
	observer_id: int,
	observer_state: Dictionary,
	zone_data: Dictionary,
) -> Dictionary:
	var players: Dictionary = zone_data["players"]
	var mobs: Dictionary = zone_data["mobs"]
	var mob_definitions: Dictionary = zone_data["mob_definitions"]
	var npcs: Dictionary = zone_data["npcs"]
	var drops: Dictionary = zone_data["drops"]
	var interest_radius: float = float(zone_data["interest_radius"])
	var interest_radius_squared: float = interest_radius * interest_radius
	var observer_position: Vector3 = observer_state["position"]

	var player_ids: Array = players.keys()
	player_ids.sort()
	var player_states: Array = []
	for peer_id: int in player_ids:
		var player_state: Dictionary = players[peer_id]
		var player_position: Vector3 = player_state["position"]
		if (
			peer_id == observer_id
			or observer_position.distance_squared_to(player_position)
			<= interest_radius_squared
		):
			player_states.append([
				peer_id,
				player_position,
				player_state["health"],
				player_state["max_health"],
				player_state["level"],
				player_state["experience"],
				player_state["resource"],
				player_state["max_resource"],
				player_state["attack_multiplier"],
				player_state["defense"],
			])

	var mob_ids: Array = mobs.keys()
	mob_ids.sort()
	var mob_states: Array = []
	for mob_id: String in mob_ids:
		var mob_state: Dictionary = mobs[mob_id]
		var mob_definition: Dictionary = mob_definitions[mob_id]
		mob_states.append([
			mob_id,
			mob_state["position"],
			mob_state["health"],
			float(mob_definition["health"]),
		])

	var npc_ids: Array = npcs.keys()
	npc_ids.sort()
	var npc_states: Array = []
	for npc_id: String in npc_ids:
		npc_states.append([
			npc_id,
			npcs[npc_id]["position"],
		])

	var visible_drops: Array = []
	for drop_id: int in drops.keys():
		var drop: Dictionary = drops[drop_id]
		var drop_distance_squared: float = observer_position.distance_squared_to(
			drop["position"]
		)
		if drop_distance_squared > interest_radius_squared:
			continue
		visible_drops.append([drop_distance_squared, drop_id])
	visible_drops.sort_custom(
		func(left: Array, right: Array) -> bool: return left[0] < right[0]
	)
	var drop_states: Array = []
	var drop_count: int = mini(visible_drops.size(), MAX_DROPS_PER_SNAPSHOT)
	for index: int in range(drop_count):
		var drop_id: int = int(visible_drops[index][1])
		var drop: Dictionary = drops[drop_id]
		drop_states.append([
			drop_id,
			drop["item_id"],
			drop["position"],
		])

	var inventory: RefCounted = observer_state["inventory"]
	var equipment: RefCounted = observer_state["equipment"]
	return {
		"zone_id": str(zone_data["zone_id"]),
		"server_time_ms": Time.get_ticks_msec(),
		"gold": int(observer_state.get("gold", 0)),
		"players": player_states,
		"mobs": mob_states,
		"npcs": npc_states,
		"drops": drop_states,
		"inventory": inventory.call("get_snapshot"),
		"equipment": equipment.call("get_snapshot"),
		"quests": QuestSystemType.build_snapshot(
			observer_state,
			zone_data["quest_definitions"],
		),
	}
