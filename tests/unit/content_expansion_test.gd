extends RefCounted

## Checks the content that the project gained with the new mobs, the new
## quests, the new NPC and the new assortment of the vendor.
##
## The test checks that the content is wide and that it hangs together:
##
## - every kind of the mob plays its own role: its own level, its own health,
##   its own loot and its own size;
## - every quest of the new content has a valid objective and is offered by
##   an NPC;
## - the vendor sells the new items with prices that make sense;
## - every new entity has a key of the translation table, so the client shows
##   a name and not an identifier.

const GameDataRegistryType: GDScript = preload(
	"res://shared/data/game_data_registry.gd"
)
const SimulationConfigType: GDScript = preload(
	"res://shared/data/simulation_config.gd"
)
const ZoneContentType: GDScript = preload(
	"res://shared/data/zone_content.gd"
)

const TRANSLATION_FILE: String = "res://resources/translations/bootstrap.csv"

const EXPECTED_MOB_COUNT: int = 7
const EXPECTED_ITEM_COUNT: int = 30
const EXPECTED_QUEST_COUNT: int = 9
const EXPECTED_NPC_COUNT: int = 4
const EXPECTED_VENDOR_COUNT: int = 1

# The kinds of the mobs that the project gained. Every one of them has to
# differ from the others by its level, its health, and its loot.
const NEW_MOB_IDS: PackedStringArray = [
	"cave_rat",
	"bog_lurker",
	"venom_spider",
	"ruin_sentinel",
]

# The quests that the project gained.
const NEW_QUEST_IDS: PackedStringArray = [
	"rat_cull",
	"hide_contract",
	"venom_ledger",
	"sentinel_bounty",
]

# The items that the vendor gained.
const NEW_VENDOR_ITEM_IDS: PackedStringArray = [
	"rusty_dagger",
	"bone_mace",
	"steel_blade",
	"tough_leather_vest",
	"steel_helm",
	"steel_chestplate",
	"antidote",
	"greater_tonic",
]


func run() -> bool:
	var registries: Dictionary = GameDataRegistryType.load_all()
	var config: Dictionary = SimulationConfigType.load_config()
	if registries.is_empty() or config.is_empty():
		return false
	if not _check_counts(registries):
		return false
	if not _check_mob_roles(registries):
		return false
	if not _check_quests(registries):
		return false
	if not _check_vendor(registries):
		return false
	if not _check_translations(registries):
		return false
	if not _check_zones(config, registries):
		return false
	return true


## Checks that the content of the project grew as it should.
func _check_counts(registries: Dictionary) -> bool:
	var expected: Dictionary = {
		"mobs": EXPECTED_MOB_COUNT,
		"items": EXPECTED_ITEM_COUNT,
		"quests": EXPECTED_QUEST_COUNT,
		"npcs": EXPECTED_NPC_COUNT,
		"vendors": EXPECTED_VENDOR_COUNT,
	}
	for registry_name: String in expected:
		var actual: int = (registries[registry_name] as Dictionary).size()
		if actual != int(expected[registry_name]):
			push_error(
				"The registry %s holds %d entries instead of %d"
				% [registry_name, actual, int(expected[registry_name])]
			)
			return false
	return true


## Checks that every kind of the mob plays its own role.
##
## Two kinds of the mob that share their level, their health, and their loot
## would be copies of each other, so the test reports them.
func _check_mob_roles(registries: Dictionary) -> bool:
	var mobs: Dictionary = registries["mobs"]
	for mob_id: String in NEW_MOB_IDS:
		if not mobs.has(mob_id):
			push_error("The kind of the mob %s is missing" % mob_id)
			return false
	var signatures: Dictionary = {}
	for mob_id: String in mobs:
		var definition: Dictionary = mobs[mob_id]
		var signature: String = "%d|%d|%d|%s" % [
			int(definition["level"]),
			int(definition["health"]),
			int(definition["attack"]),
			",".join(definition["loot_item_ids"]),
		]
		if signatures.has(signature):
			push_error(
				"The kinds of the mob %s and %s play the same role"
				% [str(signatures[signature]), mob_id]
			)
			return false
		signatures[signature] = mob_id
		var size: float = float(definition["visual_height"])
		var radius: float = float(definition["visual_radius"])
		if size <= 0.0 or radius <= 0.0:
			push_error("The kind of the mob %s has no size" % mob_id)
			return false
	return true


## Checks that the new quests are valid and that an NPC offers them.
func _check_quests(registries: Dictionary) -> bool:
	var quests: Dictionary = registries["quests"]
	var offered: Dictionary = {}
	for npc_definition: Dictionary in registries["npcs"].values():
		for quest_id: String in npc_definition["quest_ids"]:
			offered[quest_id] = true
	for quest_id: String in NEW_QUEST_IDS:
		if not quests.has(quest_id):
			push_error("The quest %s is missing" % quest_id)
			return false
		if not offered.has(quest_id):
			push_error("The quest %s is offered by no NPC" % quest_id)
			return false
		var definition: Dictionary = quests[quest_id]
		var objective_type: String = str(definition["objective_type"])
		var objective_target: String = str(definition["objective_target"])
		match objective_type:
			"kill":
				if not registries["mobs"].has(objective_target):
					push_error("The quest %s targets an unknown mob" % quest_id)
					return false
			"collect":
				if not registries["items"].has(objective_target):
					push_error("The quest %s targets an unknown item" % quest_id)
					return false
			"talk":
				if not registries["npcs"].has(objective_target):
					push_error("The quest %s targets an unknown NPC" % quest_id)
					return false
			_:
				push_error("The quest %s has an unknown objective type" % quest_id)
				return false
		if int(definition["reward_experience"]) <= 0:
			push_error("The quest %s pays no experience" % quest_id)
			return false
		if (definition["reward_item_ids"] as Array).is_empty():
			push_error("The quest %s pays no item" % quest_id)
			return false
	return true


## Checks that the vendor sells the new items with sane prices.
func _check_vendor(registries: Dictionary) -> bool:
	var vendor_items: Dictionary = {}
	for vendor_definition: Dictionary in registries["vendors"].values():
		for vendor_item: Dictionary in vendor_definition["items"]:
			vendor_items[str(vendor_item["item_id"])] = vendor_item
	for item_id: String in NEW_VENDOR_ITEM_IDS:
		if not vendor_items.has(item_id):
			push_error("The vendor does not sell %s" % item_id)
			return false
		var vendor_item: Dictionary = vendor_items[item_id]
		var buy_price: int = int(vendor_item["buy_price"])
		var sell_price: int = int(vendor_item["sell_price"])
		if buy_price <= 0 or sell_price <= 0 or sell_price >= buy_price:
			push_error("The vendor prices %s unreasonably" % item_id)
			return false
	return true


## Checks that every entity of the game has a key of the translation table.
func _check_translations(registries: Dictionary) -> bool:
	var keys: Dictionary = _translation_keys()
	for registry_name: String in ["items", "mobs", "quests", "npcs"]:
		for definition: Dictionary in registries[registry_name].values():
			var name_key: String = str(definition.get("name_key", ""))
			if not keys.has(name_key):
				push_error(
					"The translation of the key %s is missing" % name_key
				)
				return false
			if registry_name == "npcs":
				var dialogue_key: String = str(definition.get("dialogue_key", ""))
				if not keys.has(dialogue_key):
					push_error(
						"The translation of the key %s is missing" % dialogue_key
					)
					return false
	return true


## Collects the keys of the translation table of the client.
func _translation_keys() -> Dictionary:
	var keys: Dictionary = {}
	var file: FileAccess = FileAccess.open(TRANSLATION_FILE, FileAccess.READ)
	if file == null:
		push_error("The translation table of the client is not readable")
		return keys
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line.is_empty():
			continue
		keys[line.split(",")[0]] = true
	return keys


## Checks that the new content stands in the zones of the world.
func _check_zones(config: Dictionary, registries: Dictionary) -> bool:
	var placed_types: Dictionary = {}
	for zone_id: String in ZoneContentType.list_zone_ids(config):
		var definition: Dictionary = ZoneContentType.get_zone_definition(config, zone_id)
		if definition.is_empty():
			push_error("The zone %s has no description" % zone_id)
			return false
		for mob_id: String in definition.get("mob_types", []):
			placed_types[mob_id] = true
		for npc_id: String in definition.get("npc_ids", []):
			placed_types[npc_id] = true
	for mob_id: String in NEW_MOB_IDS:
		if not placed_types.has(mob_id):
			push_error("The kind of the mob %s stands in no zone" % mob_id)
			return false
	if not placed_types.has("quest_giver_varn"):
		push_error("The new quest giver stands in no zone")
		return false
	return true
