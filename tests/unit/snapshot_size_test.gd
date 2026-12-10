extends RefCounted

## Guards the size and the content of the world snapshot.
##
## A snapshot only carries the entities of the interest area of its observer:
## the mobs and the NPCs that stand inside of the radius. Every kind of
## entity has its own cap, so a busy zone cannot grow the packet without
## bound. The test fills a zone with far more loot, mobs, and NPCs than a
## snapshot may carry, and expects the snapshot to stay small enough to fit
## into a packet.

const ZoneSnapshotBuilderType: GDScript = preload("res://server/systems/zone_snapshot_builder.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

const DROP_COUNT: int = 500
const PLAYER_COUNT: int = 12
const INTEREST_RADIUS: float = 16.0
## The mobs that stand inside of the interest area of the observer.
const NEAR_MOB_COUNT: int = 80
## The mobs that stand outside of it.
const FAR_MOB_COUNT: int = 20
## The NPCs that stand inside of the interest area of the observer.
const NEAR_NPC_COUNT: int = 24
## The NPCs that stand outside of it.
const FAR_NPC_COUNT: int = 8


class Component:
	extends RefCounted

	var _snapshot: Variant

	func _init(snapshot: Variant) -> void:
		_snapshot = snapshot

	func get_snapshot() -> Variant:
		return _snapshot


func run() -> bool:
	var zone_data: Dictionary = _busy_zone()
	var observer_state: Dictionary = _observer_state()
	var snapshot: Dictionary = ZoneSnapshotBuilderType.build(1, observer_state, zone_data)
	if not _check_drops(snapshot):
		return false
	if not _check_mobs(snapshot):
		return false
	if not _check_npcs(snapshot):
		return false

	var packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_WORLD_SNAPSHOT,
		snapshot,
		0,
	)
	if packet.is_empty():
		push_error("Busy zone snapshot did not fit into a packet")
		return false
	if packet.size() > ProtocolConstantsType.MAX_PACKET_SIZE_BYTES:
		push_error("Busy zone snapshot exceeded the packet limit")
		return false
	var decoded: Dictionary = PacketCodecType.decode(packet)
	if decoded.is_empty():
		push_error("Busy zone snapshot did not survive the codec round trip")
		return false
	return true


## Checks that the loot of the snapshot is capped and keeps the nearest drops.
func _check_drops(snapshot: Dictionary) -> bool:
	var drops: Array = snapshot.get("drops", [])
	if drops.size() != ZoneSnapshotBuilderType.MAX_DROPS_PER_SNAPSHOT:
		push_error(
			"Snapshot carried %d drops instead of the cap of %d"
			% [drops.size(), ZoneSnapshotBuilderType.MAX_DROPS_PER_SNAPSHOT]
		)
		return false
	if int(drops[0][0]) != 1:
		push_error("Snapshot dropped the nearest loot first")
		return false
	return true


## Checks that the snapshot only carries the mobs of the interest area.
func _check_mobs(snapshot: Dictionary) -> bool:
	var mobs: Array = snapshot.get("mobs", [])
	if mobs.size() != ZoneSnapshotBuilderType.MAX_MOBS_PER_SNAPSHOT:
		push_error(
			"Snapshot carried %d mobs instead of the cap of %d"
			% [mobs.size(), ZoneSnapshotBuilderType.MAX_MOBS_PER_SNAPSHOT]
		)
		return false
	if not _entries_are_inside_of_the_radius(mobs):
		push_error("Snapshot carried a mob outside of the interest area")
		return false
	return true


## Checks that the snapshot only carries the NPCs of the interest area.
func _check_npcs(snapshot: Dictionary) -> bool:
	var npcs: Array = snapshot.get("npcs", [])
	if npcs.size() != ZoneSnapshotBuilderType.MAX_NPCS_PER_SNAPSHOT:
		push_error(
			"Snapshot carried %d NPCs instead of the cap of %d"
			% [npcs.size(), ZoneSnapshotBuilderType.MAX_NPCS_PER_SNAPSHOT]
		)
		return false
	if not _entries_are_inside_of_the_radius(npcs):
		push_error("Snapshot carried an NPC outside of the interest area")
		return false
	return true


## Reports whether every entity of the snapshot stands inside of the radius.
func _entries_are_inside_of_the_radius(entries: Array) -> bool:
	for entry: Array in entries:
		var position: Vector3 = entry[1]
		if position.length() > INTEREST_RADIUS:
			return false
	return true


## Builds a zone with a crowd of players, a huge pile of loot, and mobs and
## NPCs inside and outside of the interest area.
func _busy_zone() -> Dictionary:
	var players: Dictionary = {}
	for peer_id: int in range(1, PLAYER_COUNT + 1):
		players[peer_id] = {
			"position": Vector3(float(peer_id), 0.0, 0.0),
			"health": 100.0,
			"max_health": 100.0,
			"level": 5,
			"experience": 1200,
			"resource": 50.0,
			"max_resource": 100.0,
			"attack_multiplier": 1.2,
			"defense": 3.0,
		}
	var drops: Dictionary = {}
	for drop_id: int in range(1, DROP_COUNT + 1):
		drops[drop_id] = {
			"item_id": "training_blade",
			"position": Vector3(float(drop_id) * 0.05, 0.0, 0.0),
		}
	var mobs: Dictionary = {}
	var mob_definitions: Dictionary = {}
	for index: int in range(1, NEAR_MOB_COUNT + 1):
		var mob_id: String = "near_mob_%d" % index
		mobs[mob_id] = {
			"position": Vector3(float(index) * 0.1, 0.0, 0.0),
			"health": 40.0,
		}
		mob_definitions[mob_id] = {"health": 40.0}
	for index: int in range(1, FAR_MOB_COUNT + 1):
		var mob_id: String = "far_mob_%d" % index
		mobs[mob_id] = {
			"position": Vector3(100.0 + float(index), 0.0, 0.0),
			"health": 40.0,
		}
		mob_definitions[mob_id] = {"health": 40.0}
	var npcs: Dictionary = {}
	for index: int in range(1, NEAR_NPC_COUNT + 1):
		npcs["near_npc_%d" % index] = {
			"position": Vector3(float(index) * 0.1, 0.0, 1.0),
		}
	for index: int in range(1, FAR_NPC_COUNT + 1):
		npcs["far_npc_%d" % index] = {
			"position": Vector3(100.0 + float(index), 0.0, 1.0),
		}
	return {
		"zone_id": "starter",
		"players": players,
		"mobs": mobs,
		"mob_definitions": mob_definitions,
		"npcs": npcs,
		"drops": drops,
		"interest_radius": INTEREST_RADIUS,
		"quest_definitions": {},
	}


func _observer_state() -> Dictionary:
	return {
		"position": Vector3.ZERO,
		"health": 100.0,
		"max_health": 100.0,
		"level": 5,
		"experience": 1200,
		"resource": 50.0,
		"max_resource": 100.0,
		"attack_multiplier": 1.2,
		"defense": 3.0,
		"gold": 100,
		"quest_states": {},
		"inventory": Component.new([]),
		"equipment": Component.new({}),
	}
