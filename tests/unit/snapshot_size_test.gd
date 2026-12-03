extends RefCounted

## Guards the size of the world snapshot.
##
## The drops stay on the ground until they are picked up, so a long session
## piles them up. The test fills a zone with far more loot than a snapshot may
## carry, and expects the snapshot to stay small enough to fit into a packet.

const ZoneSnapshotBuilderType: GDScript = preload("res://server/systems/zone_snapshot_builder.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

const DROP_COUNT: int = 500
const PLAYER_COUNT: int = 12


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
	var drops: Array = snapshot.get("drops", [])
	if drops.size() != ZoneSnapshotBuilderType.MAX_DROPS_PER_SNAPSHOT:
		push_error(
			"Snapshot carried %d drops instead of the cap of %d"
			% [drops.size(), ZoneSnapshotBuilderType.MAX_DROPS_PER_SNAPSHOT]
		)
		return false
	var nearest_drop_id: int = int(drops[0][0])
	if nearest_drop_id != 1:
		push_error("Snapshot dropped the nearest loot first")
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


## Builds a zone with a crowd of players and a huge pile of loot.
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
	for index: int in range(1, 21):
		var mob_id: String = "mob_%d" % index
		mobs[mob_id] = {
			"position": Vector3(float(index), 0.0, float(index)),
			"health": 40.0,
		}
		mob_definitions[mob_id] = {"health": 40.0}
	var npcs: Dictionary = {}
	for index: int in range(1, 4):
		npcs["npc_%d" % index] = {"position": Vector3(float(index), 0.0, 2.0)}
	return {
		"zone_id": "starter",
		"players": players,
		"mobs": mobs,
		"mob_definitions": mob_definitions,
		"npcs": npcs,
		"drops": drops,
		"interest_radius": 16.0,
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
