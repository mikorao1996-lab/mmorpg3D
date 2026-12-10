class_name SimulationConfig
extends RefCounted

const CONFIG_PATH: String = "res://resources/data/simulation.json"
const REQUIRED_NUMBER_KEYS: PackedStringArray = [
	"simulation_step_seconds",
	"movement_speed",
	"player_respawn_seconds",
	"max_input_magnitude",
	"world_half_extent",
	"interest_radius",
	"spawn_spacing",
	"snapshot_interval_seconds",
	"input_send_interval_seconds",
	"interpolation_buffer_seconds",
	"snapshot_buffer_capacity",
	"local_reconciliation_factor",
	"inventory_slot_count",
	"loot_pickup_range",
	"loot_visual_radius",
	"player_visual_radius",
	"player_visual_height",
	"camera_height",
	"camera_distance",
	"camera_look_height",
]


## Checks that every zone of the world has a description.
##
## A zone describes the mobs it holds, the NPCs it holds, and the positions of
## its mobs. The server builds a zone from its own description, so a zone
## without one would be an empty copy of the world.
static func _validate_zones(config: Dictionary, zone_ids: Array) -> bool:
	var zones_value: Variant = config.get("zones", null)
	if not zones_value is Dictionary:
		push_error("Simulation config must describe the zones of the world")
		return false
	var zones: Dictionary = zones_value
	for zone_id: Variant in zone_ids:
		if not zones.has(zone_id):
			push_error("Simulation config has no description for zone %s" % zone_id)
			return false
		if not _validate_zone_definition(str(zone_id), zones[zone_id]):
			return false
	return true


## Checks that the content of a zone is described in a usable way.
static func _validate_zone_definition(zone_id: String, definition: Variant) -> bool:
	if not definition is Dictionary:
		push_error("Simulation config zone %s must be an object" % zone_id)
		return false
	var zone_definition: Dictionary = definition
	var mob_types_value: Variant = zone_definition.get("mob_types", null)
	if not mob_types_value is Array:
		push_error("Simulation config zone %s must list its mob types" % zone_id)
		return false
	for type_id: Variant in mob_types_value:
		if not type_id is String or str(type_id).strip_edges().is_empty():
			push_error("Simulation config zone %s has an invalid mob type" % zone_id)
			return false
	var npc_ids_value: Variant = zone_definition.get("npc_ids", null)
	if not npc_ids_value is Array:
		push_error("Simulation config zone %s must list its NPCs" % zone_id)
		return false
	for npc_id: Variant in npc_ids_value:
		if not npc_id is String or str(npc_id).strip_edges().is_empty():
			push_error("Simulation config zone %s has an invalid NPC" % zone_id)
			return false
	var positions_value: Variant = zone_definition.get("mob_positions", {})
	if not positions_value is Dictionary:
		push_error("Simulation config zone %s has invalid mob positions" % zone_id)
		return false
	var positions_by_type: Dictionary = positions_value
	for type_id: Variant in positions_by_type:
		if not (mob_types_value as Array).has(type_id):
			push_error(
				"Simulation config zone %s sets positions for a mob type it does not hold"
				% zone_id
			)
			return false
		var positions: Variant = positions_by_type[type_id]
		if not positions is Array:
			push_error("Simulation config zone %s has invalid mob positions" % zone_id)
			return false
		for position: Variant in positions:
			if not position is Array or (position as Array).size() != 3:
				push_error("Simulation config zone %s has an invalid mob position" % zone_id)
				return false
			for coordinate: Variant in position:
				if not (coordinate is int or coordinate is float):
					push_error("Simulation config zone %s has an invalid mob position" % zone_id)
					return false
	return true

static func load_config() -> Dictionary:
	var file: FileAccess = FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		push_error("Cannot open simulation config: %s" % CONFIG_PATH)
		return {}

	var parser: JSON = JSON.new()
	var parse_error: Error = parser.parse(file.get_as_text())
	if parse_error != OK:
		push_error(
			"Invalid simulation config at line %d: %s"
			% [parser.get_error_line(), parser.get_error_message()]
		)
		return {}
	if not parser.data is Dictionary:
		push_error("Simulation config root must be a JSON object")
		return {}

	var config: Dictionary = parser.data
	var zone_ids_value: Variant = config.get("zone_ids", null)
	if not zone_ids_value is Array or zone_ids_value.is_empty():
		push_error("Simulation config must define at least one zone ID")
		return {}
	var seen_zone_ids: Dictionary = {}
	for zone_id: Variant in zone_ids_value:
		if zone_id is not String or zone_id.strip_edges().is_empty():
			push_error("Simulation config zone IDs must be non-empty strings")
			return {}
		if seen_zone_ids.has(zone_id):
			push_error("Simulation config contains a duplicate zone ID: %s" % zone_id)
			return {}
		seen_zone_ids[zone_id] = true

	if not _validate_zones(config, zone_ids_value):
		return {}

	for key: String in REQUIRED_NUMBER_KEYS:
		if not config.has(key):
			push_error("Simulation config is missing required key: %s" % key)
			return {}
		var value: Variant = config[key]
		if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
			push_error("Simulation config value must be numeric: %s" % key)
			return {}
		var number: float = float(value)
		if not is_finite(number) or number <= 0.0:
			push_error("Simulation config value must be finite and positive: %s" % key)
			return {}

	if float(config["local_reconciliation_factor"]) > 1.0:
		push_error("local_reconciliation_factor cannot exceed 1")
		return {}
	if int(config["snapshot_buffer_capacity"]) < 2:
		push_error("snapshot_buffer_capacity must be at least 2")
		return {}
	var inventory_slot_count: Variant = config["inventory_slot_count"]
	if (
		(typeof(inventory_slot_count) != TYPE_INT and typeof(inventory_slot_count) != TYPE_FLOAT)
		or float(inventory_slot_count) != floor(float(inventory_slot_count))
	):
		push_error("inventory_slot_count must be a positive integer")
		return {}
	var server_address_value: Variant = config.get("server_address", null)
	if (
		server_address_value is not String
		or str(server_address_value).strip_edges().is_empty()
	):
		push_error("Simulation config server_address must be a non-empty string")
		return {}
	var server_port_value: Variant = config.get("server_port", null)
	if (
		(typeof(server_port_value) != TYPE_INT and typeof(server_port_value) != TYPE_FLOAT)
		or float(server_port_value) != floor(float(server_port_value))
		or float(server_port_value) <= 0.0
		or float(server_port_value) > 65535.0
	):
		push_error("Simulation config server_port must be a valid TCP/UDP port")
		return {}
	return config
