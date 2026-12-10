class_name ZoneContent
extends RefCounted

## The content of a zone.
##
## Every zone of the world is described by its own definition in the
## simulation config: the mob types it holds, the NPCs it holds, and the
## positions of its mobs. The zone resolves its definition by its identifier,
## so the server builds every zone from the data of that zone instead of from
## a shared copy of the whole world.

const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")


## Returns the definition of a zone, or an empty dictionary.
static func get_zone_definition(config: Dictionary, zone_id: String) -> Dictionary:
	var zones: Dictionary = config.get("zones", {})
	return zones.get(zone_id, {})


## Returns the identifiers of the zones of the world, in the configured order.
static func list_zone_ids(config: Dictionary) -> Array:
	return config.get("zone_ids", [])


## Returns the translation key of the name of a zone.
static func get_zone_name_key(zone_definition: Dictionary) -> String:
	return str(zone_definition.get("name_key", ""))


## Returns the mob instances of a zone.
##
## The zone lists the mob types it holds. The positions of a type come from
## the zone definition, and from the mob registry when the zone does not
## override them, so the hub keeps the layout of the registry while another
## zone can lay its own mobs out.
static func build_mob_instances(
	zone_definition: Dictionary,
	mob_definitions: Dictionary,
) -> Array:
	var instances: Array = []
	var mob_types: Array = zone_definition.get("mob_types", [])
	var positions_by_type: Dictionary = zone_definition.get("mob_positions", {})
	for type_id: String in mob_types:
		if not mob_definitions.has(type_id):
			push_error("Zone refers to unknown mob type %s" % type_id)
			continue
		var definition: Dictionary = mob_definitions[type_id]
		var positions: Array = positions_by_type.get(
			type_id,
			definition.get("spawn_positions", []),
		)
		for index: int in range(positions.size()):
			var position: Array = positions[index]
			instances.append({
				"instance_id": GameDataRegistryType.mob_instance_id(type_id, index),
				"type_id": type_id,
				"position": Vector3(
					float(position[0]),
					float(position[1]),
					float(position[2]),
				),
			})
	return instances


## Returns the identifiers of the NPCs of a zone.
static func build_npc_ids(zone_definition: Dictionary) -> Array:
	return zone_definition.get("npc_ids", [])


## Checks that a zone refers to content the registries know.
##
## The check returns an empty string when the zone is consistent, and the
## reason of the first problem otherwise.
static func validate(
	zone_definition: Dictionary,
	registries: Dictionary,
) -> String:
	var mob_types: Array = zone_definition.get("mob_types", [])
	for type_id: String in mob_types:
		if not registries.get("mobs", {}).has(type_id):
			return "Zone refers to unknown mob type %s" % type_id
	var npc_ids: Array = zone_definition.get("npc_ids", [])
	for npc_id: String in npc_ids:
		if not registries.get("npcs", {}).has(npc_id):
			return "Zone refers to unknown NPC %s" % npc_id
	var positions_by_type: Dictionary = zone_definition.get("mob_positions", {})
	for type_id: String in positions_by_type:
		if not mob_types.has(type_id):
			return (
				"Zone sets positions for the mob type %s it does not hold"
				% type_id
			)
	return ""
