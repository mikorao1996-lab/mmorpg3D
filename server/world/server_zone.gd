class_name ServerZone
extends RefCounted

const MovementSimulationType: GDScript = preload("res://shared/sim/movement_simulation.gd")
const ZoneContentType: GDScript = preload("res://shared/data/zone_content.gd")
const InventoryComponentType: GDScript = preload("res://server/systems/inventory_component.gd")
const EquipmentComponentType: GDScript = preload("res://server/systems/equipment_component.gd")
const EquipmentSystemType: GDScript = preload("res://server/systems/equipment_system.gd")
const LootSystemType: GDScript = preload("res://server/systems/loot_system.gd")
const ConsumableSystemType: GDScript = preload("res://server/systems/consumable_system.gd")
const QuestSystemType: GDScript = preload("res://server/systems/quest_system.gd")
const NpcSystemType: GDScript = preload("res://server/systems/npc_system.gd")
const TradeSystemType: GDScript = preload("res://server/systems/trade_system.gd")
const ZoneSnapshotBuilderType: GDScript = preload("res://server/systems/zone_snapshot_builder.gd")
const CharacterStateSystemType: GDScript = preload("res://server/systems/character_state_system.gd")
const MobBehaviorSystemType: GDScript = preload("res://server/systems/mob_behavior_system.gd")

## The time the character may keep the last direction of its owner.
##
## The client sends its direction every tenth of a second, so a character
## that hears nothing for a moment belongs to a client that lost its
## connection. The character stops then, so it does not run away from its
## owner while the server waits for the timeout of the transport.
const INPUT_TIMEOUT_SECONDS: float = 1.5

var zone_id: String
var _movement_speed: float
var _player_respawn_seconds: float
var _max_input_magnitude: float
var _world_half_extent: float
var _interest_radius: float
var _spawn_spacing: float
var _simulation_step_seconds: float
var _snapshot_interval_seconds: float
var _inventory_slot_count: int
var _loot_pickup_range: float
var _players: Dictionary = {}
var _simulation_accumulator: float = 0.0
var _snapshot_accumulator: float = 0.0
var _next_spawn_index: int = 0
var _mob_definitions: Dictionary = {}
var _mob_definitions_by_instance: Dictionary = {}
var _mob_types_by_instance: Dictionary = {}
var _item_definitions: Dictionary = {}
var _progression_definitions: Dictionary = {}
var _quest_definitions: Dictionary = {}
var _npc_definitions: Dictionary = {}
var _zone_definition: Dictionary = {}
var _vendor_definitions: Dictionary = {}
var _starting_gold: int = 0
var _mobs: Dictionary = {}
var _npcs: Dictionary = {}
var _loot_system: LootSystem = LootSystemType.new()


func _init(
	configured_zone_id: String,
	config: Dictionary,
	game_data_registry: Dictionary,
) -> void:
	zone_id = configured_zone_id
	_movement_speed = float(config["movement_speed"])
	_player_respawn_seconds = float(config["player_respawn_seconds"])
	_max_input_magnitude = float(config["max_input_magnitude"])
	_world_half_extent = float(config["world_half_extent"])
	_interest_radius = float(config["interest_radius"])
	_spawn_spacing = float(config["spawn_spacing"])
	_simulation_step_seconds = float(config["simulation_step_seconds"])
	_snapshot_interval_seconds = float(config["snapshot_interval_seconds"])
	_inventory_slot_count = int(config["inventory_slot_count"])
	_loot_pickup_range = float(config["loot_pickup_range"])
	_mob_definitions = game_data_registry["mobs"]
	_item_definitions = game_data_registry["items"]
	_progression_definitions = game_data_registry["progression"]
	_quest_definitions = game_data_registry["quests"]
	_npc_definitions = game_data_registry["npcs"]
	_vendor_definitions = game_data_registry["vendors"]
	_starting_gold = int(config.get("starting_gold", 0))
	_zone_definition = ZoneContentType.get_zone_definition(config, configured_zone_id)
	_npcs = NpcSystemType.build_states(
		_npc_definitions,
		ZoneContentType.build_npc_ids(_zone_definition),
	)
	# The places of the mobs are collected first, so the route of the patrol
	# of a mob can be built from every place of the kind of the mob.
	var mob_instances: Array = ZoneContentType.build_mob_instances(
		_zone_definition,
		_mob_definitions,
	)
	var mob_positions_by_type: Dictionary = {}
	for instance: Dictionary in mob_instances:
		var type_id: String = str(instance["type_id"])
		var type_positions: Array = mob_positions_by_type.get(type_id, [])
		type_positions.append(instance["position"])
		mob_positions_by_type[type_id] = type_positions
	var instance_index_by_type: Dictionary = {}
	for instance: Dictionary in mob_instances:
		var instance_id: String = str(instance["instance_id"])
		var type_id: String = str(instance["type_id"])
		var definition: Dictionary = _mob_definitions[type_id]
		var spawn_position: Vector3 = instance["position"]
		var type_positions: Array = mob_positions_by_type[type_id]
		var home_index: int = int(instance_index_by_type.get(type_id, 0))
		instance_index_by_type[type_id] = home_index + 1
		var patrol_route: Array = MobBehaviorSystemType.build_patrol_route(
			type_positions,
			home_index,
		)
		_mobs[instance_id] = {
			"position": spawn_position,
			"home_position": spawn_position,
			"health": float(definition["health"]),
			"respawn_remaining_seconds": 0.0,
			"attack_remaining_seconds": 0.0,
			"loot_spawned": false,
			"behavior": MobBehaviorSystemType.BEHAVIOR_IDLE,
			"patrol_route": patrol_route,
			"patrol_radius": MobBehaviorSystemType.measure_route_radius(
				patrol_route,
				spawn_position,
			),
			"patrol_index": 0,
			"patrol_rest_seconds": 0.0,
			"target_peer_id": 0,
		}
		_mob_definitions_by_instance[instance_id] = definition
		_mob_types_by_instance[instance_id] = type_id


## Returns the type of a mob instance.
##
## The quests count the defeats of a mob type, so the type of the instance has
## to be known before a defeat is recorded.
func get_mob_type(mob_id: String) -> String:
	return str(_mob_types_by_instance.get(mob_id, ""))


## Returns the definition of a mob instance.
func _mob_definition(mob_id: String) -> Dictionary:
	return _mob_definitions_by_instance.get(mob_id, {})


func add_player(peer_id: int) -> void:
	if _players.has(peer_id):
		return
	var spawn_x: float = float(_next_spawn_index) * _spawn_spacing
	_next_spawn_index += 1
	add_player_at(peer_id, Vector3(spawn_x, 0.0, 0.0))


func add_player_at(peer_id: int, position: Vector3) -> void:
	if _players.has(peer_id):
		return
	_players[peer_id] = _create_player_state(position)


func add_player_with_state(peer_id: int, player_state: Dictionary) -> void:
	if _players.has(peer_id):
		return
	var copied_state: Dictionary = player_state.duplicate(true)
	copied_state["spawn_position"] = copied_state["position"]
	copied_state["input"] = Vector2.ZERO
	_players[peer_id] = copied_state


## Restores a stored character into this zone.
##
## The stored character is converted into the live player state, so the zone
## keeps a single shape of a player no matter where the progress came from.
func add_player_with_restored_state(peer_id: int, restored_state: Dictionary) -> bool:
	if _players.has(peer_id):
		return false
	var player_state: Dictionary = CharacterStateSystemType.build_restored_state(
		restored_state,
		{
			"progression": _progression_definitions,
			"items": _item_definitions,
			"quests": _quest_definitions,
			"inventory_slot_count": _inventory_slot_count,
		},
	)
	if player_state.is_empty():
		return false
	_players[peer_id] = player_state
	return true


## Exports the live player state for the persistence.
func export_player_state(peer_id: int) -> Dictionary:
	if not _players.has(peer_id):
		return {}
	return CharacterStateSystemType.export_state(_players[peer_id], zone_id)


func remove_player(peer_id: int) -> void:
	if not _players.has(peer_id):
		return
	_players.erase(peer_id)


func get_player_position(peer_id: int) -> Vector3:
	if not _players.has(peer_id):
		push_error("Cannot retrieve position for missing player %d in zone %s" % [peer_id, zone_id])
		return Vector3.ZERO
	var player_state: Dictionary = _players[peer_id]
	return player_state["position"]


func get_player_state(peer_id: int) -> Dictionary:
	if not _players.has(peer_id):
		return {}
	return _players[peer_id].duplicate(true)


## Returns the peers of the players in this zone.
func get_player_ids() -> Array[int]:
	var player_ids: Array[int] = []
	for peer_id: Variant in _players:
		player_ids.append(int(peer_id))
	return player_ids


func award_experience(peer_id: int, amount: int) -> Dictionary:
	if not _players.has(peer_id):
		return {"ok": false, "error": "Player is not in this zone."}
	if amount < 0:
		return {"ok": false, "error": "Experience award must not be negative."}

	var player_state: Dictionary = _players[peer_id]
	player_state["experience"] = int(player_state["experience"]) + amount
	var old_level: int = int(player_state["level"])
	var max_level: int = _progression_definitions.size()
	while int(player_state["level"]) < max_level:
		var next_level: int = int(player_state["level"]) + 1
		var next_definition: Dictionary = _progression_definitions["level_%d" % next_level]
		if int(player_state["experience"]) < int(next_definition["experience_required"]):
			break
		_apply_level_definition(player_state, next_definition)

	return {
		"ok": true,
		"leveled_up": int(player_state["level"]) > old_level,
		"level": int(player_state["level"]),
		"experience": int(player_state["experience"]),
	}


## Awards gold to a player.
##
## The gold is the currency of the vertical slice: it is earned from quests and
## from mob defeats and spent at a vendor.
func award_gold(peer_id: int, amount: int) -> Dictionary:
	if not _players.has(peer_id):
		return {"ok": false, "error": "Player is not in this zone."}
	if amount < 0:
		return {"ok": false, "error": "Gold award must not be negative."}
	var player_state: Dictionary = _players[peer_id]
	player_state["gold"] = int(player_state.get("gold", 0)) + amount
	return {
		"ok": true,
		"gold": int(player_state["gold"]),
	}


func spend_player_resource(peer_id: int, cost: float) -> bool:
	if not _players.has(peer_id) or not is_finite(cost) or cost < 0.0:
		return false
	var player_state: Dictionary = _players[peer_id]
	if float(player_state["health"]) <= 0.0:
		return false
	if float(player_state["resource"]) < cost:
		return false
	player_state["resource"] = float(player_state["resource"]) - cost
	return true


func heal_player(peer_id: int, amount: float) -> bool:
	if not _players.has(peer_id) or not is_finite(amount) or amount <= 0.0:
		return false
	var player_state: Dictionary = _players[peer_id]
	if float(player_state["health"]) <= 0.0:
		return false
	player_state["health"] = minf(
		float(player_state["max_health"]),
		float(player_state["health"]) + amount,
	)
	return true


func damage_player(peer_id: int, damage: float) -> bool:
	if not _players.has(peer_id) or not is_finite(damage) or damage <= 0.0:
		return false
	var player_state: Dictionary = _players[peer_id]
	if float(player_state["health"]) <= 0.0:
		return false
	var effective_damage: float = maxf(
		0.0,
		damage - float(player_state["defense"]),
	)
	player_state["health"] = maxf(0.0, float(player_state["health"]) - effective_damage)
	if float(player_state["health"]) == 0.0:
		player_state["input"] = Vector2.ZERO
		player_state["respawn_remaining_seconds"] = _player_respawn_seconds
	return true


func get_mob_state(mob_id: String) -> Dictionary:
	if not _mobs.has(mob_id):
		return {}
	var mob_state: Dictionary = _mobs[mob_id]
	var mob_definition: Dictionary = _mob_definition(mob_id)
	return {
		"position": mob_state["position"],
		"health": mob_state["health"],
		"max_health": float(mob_definition["health"]),
	}


func damage_mob(mob_id: String, damage: float) -> bool:
	if not _mobs.has(mob_id) or not is_finite(damage) or damage <= 0.0:
		return false
	var mob_state: Dictionary = _mobs[mob_id]
	if float(mob_state["health"]) <= 0.0:
		return false
	var definition: Dictionary = _mob_definition(mob_id)
	var effective_damage: float = maxf(
		0.0,
		damage - float(definition["defense"]),
	)
	mob_state["health"] = maxf(0.0, float(mob_state["health"]) - effective_damage)
	if float(mob_state["health"]) == 0.0:
		mob_state["respawn_remaining_seconds"] = float(definition["respawn_seconds"])
		mob_state["loot_spawned"] = false
	return true


func spawn_loot_for_mob(mob_id: String) -> Dictionary:
	if not _mobs.has(mob_id):
		return {"ok": false, "error": "Mob is not present in this zone."}
	return _loot_system.spawn_for_mob(_mobs[mob_id], _mob_definition(mob_id))


func pickup_loot(peer_id: int, drop_id: int) -> Dictionary:
	var result: Dictionary = {
		"accepted": false,
		"reason": "",
		"item_id": "",
	}
	if not _players.has(peer_id):
		result["reason"] = "invalid_player"
		return result
	var pickup_result: Dictionary = _loot_system.pickup(
		_players[peer_id],
		drop_id,
		_loot_pickup_range,
		_item_definitions,
	)
	if bool(pickup_result.get("accepted", false)):
		QuestSystemType.record_collect(
			_players[peer_id],
			str(pickup_result["item_id"]),
			_quest_definitions,
		)
	return pickup_result


## Handles a player interaction with an NPC.
##
## Supported actions are `talk`, `accept` and `turn_in`. The NPC system checks
## the NPC, the interaction distance, the level requirement, and the quest
## state; the reward of a handed-in quest is granted here, so the inventory and
## the experience stay consistent.
func interact_npc(
	peer_id: int,
	npc_id: String,
	action: String,
	quest_id: String,
) -> Dictionary:
	if not _players.has(peer_id):
		return {
			"accepted": false,
			"reason": "invalid_player",
			"action": action,
			"npc_id": npc_id,
			"npc_name_key": "",
			"dialogue_key": "",
			"quests": [],
			"quest_id": quest_id,
			"reward_experience": 0,
			"reward_gold": 0,
			"reward_item_ids": [],
			"grant_rewards": false,
			"vendor_items": [],
		}
	var npc_state: Dictionary = NpcSystemType.get_npc_state(_npcs, npc_id)
	var result: Dictionary = NpcSystemType.interact(
		_players[peer_id],
		npc_state,
		_npc_definitions.get(npc_id, {}),
		npc_id,
		action,
		quest_id,
		_quest_definitions,
		_item_definitions,
	)
	result["vendor_items"] = _build_vendor_assortment(npc_id)
	if not bool(result.get("grant_rewards", false)):
		return result
	_grant_quest_rewards(peer_id, quest_id, result)
	result["quests"] = NpcSystemType.build_quest_list(
		_players[peer_id],
		npc_state,
		_quest_definitions,
	)
	return result


## Grants the experience, the gold, and the items of a handed-in quest.
func _grant_quest_rewards(
	peer_id: int,
	quest_id: String,
	result: Dictionary,
) -> void:
	var quest_definition: Dictionary = _quest_definitions[quest_id]
	var inventory: InventoryComponent = _players[peer_id]["inventory"]
	for reward_item_id: String in quest_definition["reward_item_ids"]:
		var add_result: Dictionary = inventory.add_item(
			reward_item_id,
			_item_definitions[reward_item_id],
		)
		if not bool(add_result["ok"]):
			push_error(
				"Could not grant quest reward item %s for quest %s"
				% [reward_item_id, quest_id]
			)
			result["reason"] = "inventory_error"
			return
	var experience_result: Dictionary = award_experience(
		peer_id,
		int(quest_definition["reward_experience"]),
	)
	if not bool(experience_result.get("ok", false)):
		push_error(
			"Could not award quest experience for quest %s: %s"
			% [quest_id, str(experience_result.get("error", "Unknown error."))]
		)
	var gold_result: Dictionary = award_gold(
		peer_id,
		int(quest_definition["reward_gold"]),
	)
	if not bool(gold_result.get("ok", false)):
		push_error(
			"Could not award quest gold for quest %s: %s"
			% [quest_id, str(gold_result.get("error", "Unknown error."))]
		)
	QuestSystemType.mark_turned_in(_players[peer_id], quest_id)


## Builds the assortment of the vendor that belongs to an NPC.
##
## An NPC that is not a vendor has an empty assortment, so the client simply
## does not show a trade section.
func _build_vendor_assortment(npc_id: String) -> Array:
	var vendor: Dictionary = TradeSystemType.find_vendor(_vendor_definitions, npc_id)
	if vendor.is_empty():
		return []
	return TradeSystemType.build_assortment(vendor)


## Handles a trade request from a player.
##
## The vendor is resolved from the registry, so a request to an NPC that is
## not a vendor is rejected. The trade system owns the price and the balance
## check, so the client cannot influence what a trade costs.
func trade(
	peer_id: int,
	npc_id: String,
	action: String,
	item_id: String,
	quantity: int,
) -> Dictionary:
	if not _players.has(peer_id):
		return {
			"accepted": false,
			"reason": "invalid_player",
			"action": action,
			"npc_id": npc_id,
			"item_id": item_id,
			"quantity": quantity,
			"price": 0,
			"gold": 0,
		}
	var vendor: Dictionary = TradeSystemType.find_vendor(_vendor_definitions, npc_id)
	var result: Dictionary = TradeSystemType.trade(
		_players[peer_id],
		vendor,
		action,
		item_id,
		quantity,
		_item_definitions,
	)
	result["npc_id"] = npc_id
	return result


## Records a mob defeat for the quests of the attacking player.
##
## The quest counts the defeats of a mob type, so the type of the defeated
## instance is recorded instead of the instance itself.
func record_quest_kill(peer_id: int, mob_id: String) -> void:
	if not _players.has(peer_id):
		return
	var mob_type: String = get_mob_type(mob_id)
	if mob_type.is_empty():
		return
	QuestSystemType.record_kill(_players[peer_id], mob_type, _quest_definitions)


## Returns the NPC states of this zone for the world snapshot.
func get_npc_states() -> Dictionary:
	return _npcs


func equip_item(peer_id: int, item_id: String) -> Dictionary:
	if not _players.has(peer_id):
		return {
			"accepted": false,
			"reason": "invalid_player",
			"item_id": item_id,
			"slot_id": "",
		}
	return EquipmentSystemType.equip_item(_players[peer_id], item_id, _item_definitions)


func unequip_item(peer_id: int, slot_id: String) -> Dictionary:
	if not _players.has(peer_id):
		return {
			"accepted": false,
			"reason": "invalid_player",
			"item_id": "",
			"slot_id": slot_id,
		}
	return EquipmentSystemType.unequip_item(
		_players[peer_id],
		slot_id,
		_item_definitions,
	)


## Uses a consumable item owned by the player.
func use_item(peer_id: int, item_id: String) -> Dictionary:
	if not _players.has(peer_id):
		return {
			"accepted": false,
			"reason": "invalid_player",
			"item_id": item_id,
			"health": 0.0,
			"max_health": 0.0,
			"resource": 0.0,
			"max_resource": 0.0,
		}
	return ConsumableSystemType.use_item(
		_players[peer_id],
		item_id,
		_item_definitions,
	)


func set_input_direction(peer_id: int, input_direction: Vector2) -> bool:
	if not _players.has(peer_id):
		return false
	var input_magnitude: float = input_direction.length()
	if not is_finite(input_magnitude) or input_magnitude > _max_input_magnitude:
		return false
	var player_state: Dictionary = _players[peer_id]
	player_state["input"] = (
		Vector2.ZERO if float(player_state["health"]) <= 0.0 else input_direction
	)
	player_state["input_updated_at_ms"] = Time.get_ticks_msec()
	return true


func advance(delta: float) -> bool:
	_simulation_accumulator += delta
	var snapshot_due: bool = false
	while _simulation_accumulator >= _simulation_step_seconds:
		for peer_id: int in _players:
			var player_state: Dictionary = _players[peer_id]
			if float(player_state["health"]) <= 0.0:
				player_state["input"] = Vector2.ZERO
				continue
			if _is_input_outdated(player_state):
				# The client of the character is gone, so the character stops
				# instead of running away from its owner.
				player_state["input"] = Vector2.ZERO
				continue
			player_state["position"] = MovementSimulationType.advance(
				player_state["position"],
				player_state["input"],
				_simulation_step_seconds,
				_movement_speed,
				_max_input_magnitude,
				_world_half_extent,
			)
		_advance_mob_respawns()
		_advance_player_respawns()
		_advance_mob_ai()
		_simulation_accumulator -= _simulation_step_seconds
		_snapshot_accumulator += _simulation_step_seconds
		if _snapshot_accumulator >= _snapshot_interval_seconds:
			_snapshot_accumulator -= _snapshot_interval_seconds
			snapshot_due = true
	return snapshot_due


## Reports whether the last direction of a character is too old.
##
## The client sends its direction every tenth of a second, so a direction
## that is older than the timeout belongs to a client that is gone.
func _is_input_outdated(player_state: Dictionary) -> bool:
	var updated_at_ms: int = int(player_state.get("input_updated_at_ms", 0))
	if updated_at_ms <= 0:
		return false
	return (
		float(Time.get_ticks_msec() - updated_at_ms) / 1000.0
		> INPUT_TIMEOUT_SECONDS
	)


func _advance_mob_respawns() -> void:
	for mob_id: String in _mobs:
		var mob_state: Dictionary = _mobs[mob_id]
		if float(mob_state["health"]) > 0.0:
			continue
		mob_state["respawn_remaining_seconds"] = maxf(
			0.0,
			float(mob_state["respawn_remaining_seconds"]) - _simulation_step_seconds,
		)
		if float(mob_state["respawn_remaining_seconds"]) == 0.0:
			var definition: Dictionary = _mob_definition(mob_id)
			mob_state["health"] = float(definition["health"])
			mob_state["position"] = mob_state["home_position"]
			mob_state["attack_remaining_seconds"] = 0.0
			mob_state["behavior"] = MobBehaviorSystemType.BEHAVIOR_IDLE
			mob_state["patrol_index"] = 0
			mob_state["patrol_rest_seconds"] = 0.0
			mob_state["target_peer_id"] = 0


## Moves the mobs of the zone and lets them hit the players.
##
## The behavior of a mob is decided by the behavior system, and the damage of
## the attack is applied here, so the combat of the zone stays the only place
## that changes the health of a player.
func _advance_mob_ai() -> void:
	for mob_id: String in _mobs:
		var mob_state: Dictionary = _mobs[mob_id]
		var definition: Dictionary = _mob_definition(mob_id)
		var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
			mob_state,
			definition,
			_players,
			_simulation_step_seconds,
		)
		if not bool(behavior.get("attacked", false)):
			continue
		var target_peer_id: int = int(behavior.get("target_peer_id", 0))
		if target_peer_id == 0:
			continue
		damage_player(target_peer_id, float(definition["attack"]))

func _advance_player_respawns() -> void:
	for peer_id: int in _players:
		var player_state: Dictionary = _players[peer_id]
		if float(player_state["health"]) > 0.0:
			continue
		player_state["respawn_remaining_seconds"] = maxf(
			0.0,
			float(player_state["respawn_remaining_seconds"]) - _simulation_step_seconds,
		)
		if float(player_state["respawn_remaining_seconds"]) == 0.0:
			player_state["health"] = player_state["max_health"]
			player_state["resource"] = player_state["max_resource"]
			player_state["position"] = player_state["spawn_position"]
			player_state["input"] = Vector2.ZERO


func create_snapshots() -> Dictionary:
	var snapshots: Dictionary = {}
	for observer_id: int in _players:
		snapshots[observer_id] = _create_snapshot_for(observer_id)
	return snapshots


func _create_snapshot_for(observer_id: int) -> Dictionary:
	return ZoneSnapshotBuilderType.build(
		observer_id,
		_players[observer_id],
		{
			"zone_id": zone_id,
			"players": _players,
			"mobs": _mobs,
			"mob_definitions": _mob_definitions_by_instance,
			"npcs": _npcs,
			"drops": _loot_system.get_drops(),
			"interest_radius": _interest_radius,
			"quest_definitions": _quest_definitions,
		},
	)


func _create_player_state(position: Vector3) -> Dictionary:
	var initial_definition: Dictionary = _progression_definitions["level_1"]
	return {
		"position": position,
		"spawn_position": position,
		"input": Vector2.ZERO,
		"input_updated_at_ms": 0,
		"health": float(initial_definition["max_health"]),
		"max_health": float(initial_definition["max_health"]),
		"resource": float(initial_definition["max_resource"]),
		"max_resource": float(initial_definition["max_resource"]),
		"level": 1,
		"experience": 0,
		"gold": _starting_gold,
		"attack_multiplier": float(initial_definition["attack_multiplier"]),
		"defense": float(initial_definition["defense"]),
		"base_max_health": float(initial_definition["max_health"]),
		"base_max_resource": float(initial_definition["max_resource"]),
		"base_defense": float(initial_definition["defense"]),
		"equipment_attack": 0.0,
		"respawn_remaining_seconds": 0.0,
		"inventory": InventoryComponentType.new(_inventory_slot_count),
		"equipment": EquipmentComponentType.new(),
		"quests": {},
	}


func _apply_level_definition(
	player_state: Dictionary,
	level_definition: Dictionary,
) -> void:
	var health_ratio: float = float(player_state["health"]) / float(player_state["max_health"])
	var resource_ratio: float = float(player_state["resource"]) / float(player_state["max_resource"])
	player_state["level"] = int(level_definition["level"])
	player_state["base_max_health"] = float(level_definition["max_health"])
	player_state["base_max_resource"] = float(level_definition["max_resource"])
	player_state["base_defense"] = float(level_definition["defense"])
	player_state["attack_multiplier"] = float(level_definition["attack_multiplier"])
	EquipmentSystemType.refresh_stats(
		player_state,
		_item_definitions,
		health_ratio,
		resource_ratio,
	)
