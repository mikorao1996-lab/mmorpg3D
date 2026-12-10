extends RefCounted

## Checks the content of the zones.
##
## Every zone of the world describes the mobs it holds and the NPCs it holds,
## and the server builds a zone from the description of that zone. The test
## checks that every zone has a description, that the zones differ, that the
## content of a zone is built from its own description, and that a broken
## description is reported.

const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")
const ZoneContentType: GDScript = preload("res://shared/data/zone_content.gd")

const STARTER_ZONE_ID: String = "starter"
const DUNGEON_ZONE_ID: String = "dungeon"


func run() -> bool:
	var config: Dictionary = SimulationConfigType.load_config()
	var registries: Dictionary = GameDataRegistryType.load_all()
	if config.is_empty() or registries.is_empty():
		return false
	if not _check_descriptions(config, registries):
		return false
	if not _check_zones_differ(config):
		return false
	if not _check_mob_instances(config, registries):
		return false
	if not _check_validation(registries):
		return false
	return true


## Checks that every zone of the world has a usable description.
func _check_descriptions(config: Dictionary, registries: Dictionary) -> bool:
	var zone_ids: Array = ZoneContentType.list_zone_ids(config)
	if zone_ids.size() < 2:
		push_error("The world has to hold more than one zone")
		return false
	for zone_id: String in zone_ids:
		var definition: Dictionary = ZoneContentType.get_zone_definition(config, zone_id)
		if definition.is_empty():
			push_error("The zone %s has no description" % zone_id)
			return false
		var problem: String = ZoneContentType.validate(definition, registries)
		if not problem.is_empty():
			push_error(problem)
			return false
	return true


## Checks that the zones of the world hold different content.
func _check_zones_differ(config: Dictionary) -> bool:
	var starter: Dictionary = ZoneContentType.get_zone_definition(config, STARTER_ZONE_ID)
	var dungeon: Dictionary = ZoneContentType.get_zone_definition(config, DUNGEON_ZONE_ID)
	var starter_mobs: Array = starter.get("mob_types", [])
	var dungeon_mobs: Array = dungeon.get("mob_types", [])
	if starter_mobs == dungeon_mobs:
		push_error("The zones of the world hold the same mobs")
		return false
	if (starter.get("npc_ids", []) as Array) == (dungeon.get("npc_ids", []) as Array):
		push_error("The zones of the world hold the same NPCs")
		return false
	if (dungeon.get("mob_positions", {}) as Dictionary).is_empty():
		push_error("The dungeon does not lay its own mobs out")
		return false
	return true


## Checks that the mobs of a zone are built from the description of that zone.
func _check_mob_instances(config: Dictionary, registries: Dictionary) -> bool:
	var starter: Dictionary = ZoneContentType.get_zone_definition(config, STARTER_ZONE_ID)
	var dungeon: Dictionary = ZoneContentType.get_zone_definition(config, DUNGEON_ZONE_ID)
	var starter_instances: Array = ZoneContentType.build_mob_instances(starter, registries["mobs"])
	var dungeon_instances: Array = ZoneContentType.build_mob_instances(dungeon, registries["mobs"])
	if starter_instances.is_empty() or dungeon_instances.is_empty():
		push_error("A zone of the world holds no mobs")
		return false
	# The hub keeps the layout of the registry, so the first instance of a
	# type stands where the registry puts it.
	var registry_positions: Array = registries["mobs"]["training_slime"]["spawn_positions"]
	if (starter_instances[0]["position"] as Vector3) != _to_vector(registry_positions[0]):
		push_error("The hub does not keep the layout of the registry")
		return false
	# The dungeon lays its own mobs out.
	var dungeon_positions: Dictionary = dungeon["mob_positions"]
	var first_dungeon_position: Array = (dungeon_positions[dungeon["mob_types"][0]] as Array)[0]
	if (dungeon_instances[0]["position"] as Vector3) != _to_vector(first_dungeon_position):
		push_error("The dungeon does not lay its own mobs out")
		return false
	# The client resolves the type of an instance from the registry, so every
	# instance of a zone has to be known to the client.
	var instance_types: Dictionary = GameDataRegistryType.build_mob_instance_types(registries["mobs"])
	for instance: Dictionary in starter_instances + dungeon_instances:
		if not instance_types.has(str(instance["instance_id"])):
			push_error("The client does not know the mob instance %s" % str(instance["instance_id"]))
			return false
	return true


## Checks that a broken description of a zone is reported.
func _check_validation(registries: Dictionary) -> bool:
	var unknown_mob: Dictionary = {"mob_types": ["unknown_mob"], "npc_ids": []}
	if ZoneContentType.validate(unknown_mob, registries).is_empty():
		push_error("The zone check did not report an unknown mob type")
		return false
	var unknown_npc: Dictionary = {"mob_types": [], "npc_ids": ["unknown_npc"]}
	if ZoneContentType.validate(unknown_npc, registries).is_empty():
		push_error("The zone check did not report an unknown NPC")
		return false
	var foreign_positions: Dictionary = {
		"mob_types": ["training_slime"],
		"npc_ids": [],
		"mob_positions": {"training_wolf": [[0.0, 0.0, 0.0]]},
	}
	if ZoneContentType.validate(foreign_positions, registries).is_empty():
		push_error("The zone check did not report the positions of a foreign mob type")
		return false
	return true


## Turns a position of the data into a position of the world.
func _to_vector(position: Array) -> Vector3:
	return Vector3(
		float(position[0]),
		float(position[1]),
		float(position[2]),
	)
