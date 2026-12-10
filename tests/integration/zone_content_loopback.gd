extends Node

## End-to-end check for the content of the zones.
##
## The test starts the real server listener and world in-process and connects
## a real client over the loopback. The client has to see the content of the
## hub, travel to the dungeon, and see a different content there: the dungeon
## holds other mobs, lays them out on its own, and has no slime at all.

const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")

const TEST_PORT: int = 7798
const STARTER_ZONE_ID: String = "starter"
const DUNGEON_ZONE_ID: String = "dungeon"
const SLIME_TYPE_ID: String = "training_slime"
const WOLF_TYPE_ID: String = "training_wolf"
const GUARDIAN_TYPE_ID: String = "training_guardian"
const TIMEOUT_SECONDS: float = 20.0

var listener: RefCounted
var server_world: RefCounted
var client: ClientNet
var elapsed_seconds: float = 0.0
var authenticated: bool = false
var transfer_sent: bool = false
var transfer_accepted: bool = false
var starter_snapshot: Dictionary = {}
var dungeon_snapshot: Dictionary = {}


func _ready() -> void:
	var simulation_config: Dictionary = SimulationConfigType.load_config()
	var game_data_registry: Dictionary = GameDataRegistryType.load_all()
	if simulation_config.is_empty() or game_data_registry.is_empty():
		get_tree().quit(1)
		return

	listener = load("res://server/net/server_listener.gd").new()
	if not listener.start(TEST_PORT):
		get_tree().quit(1)
		return
	server_world = load("res://server/world/server_world.gd").new(
		simulation_config,
		game_data_registry,
	)
	listener.player_authenticated.connect(server_world.add_player)
	listener.player_disconnected.connect(server_world.remove_player)
	listener.zone_transfer_requested.connect(_on_zone_transfer_requested)

	client = ClientNet.new()
	add_child(client)
	client.hello_accepted.connect(_on_hello_accepted)
	client.world_snapshot.connect(_on_world_snapshot)
	client.zone_transfer_completed.connect(_on_zone_transfer_completed)
	var error: Error = client.connect_to_server("127.0.0.1", TEST_PORT)
	if error != OK:
		push_error("Failed to connect the zone content client: %s" % error)
		get_tree().quit(1)
		return


func _process(delta: float) -> void:
	elapsed_seconds += delta
	listener.poll()
	if server_world.advance(delta):
		listener.broadcast_world_snapshots(server_world.create_snapshots())

	if authenticated and not starter_snapshot.is_empty() and not transfer_sent:
		var error: Error = client.request_zone_transfer(DUNGEON_ZONE_ID)
		if error != OK:
			push_error("Failed to request the transfer to the dungeon: %s" % error)
			get_tree().quit(1)
			return
		transfer_sent = true

	if transfer_accepted and not dungeon_snapshot.is_empty():
		if not _check_starter_content():
			get_tree().quit(1)
			return
		if not _check_dungeon_content():
			get_tree().quit(1)
			return
		print("ZONE_CONTENT_LOOPBACK_OK")
		get_tree().quit(0)
		return

	if elapsed_seconds > TIMEOUT_SECONDS:
		push_error("ZONE_CONTENT_LOOPBACK_TIMEOUT")
		get_tree().quit(1)


## Checks the content of the hub.
func _check_starter_content() -> bool:
	if str(starter_snapshot.get("zone_id", "")) != STARTER_ZONE_ID:
		push_error("The client did not start in the hub")
		return false
	if not _holds_mob(starter_snapshot, SLIME_TYPE_ID):
		push_error("The hub holds no slime")
		return false
	if (starter_snapshot.get("npcs", []) as Array).size() != 3:
		push_error("The hub does not hold its three NPCs")
		return false
	return true


## Checks the content of the dungeon.
func _check_dungeon_content() -> bool:
	if str(dungeon_snapshot.get("zone_id", "")) != DUNGEON_ZONE_ID:
		push_error("The client did not arrive in the dungeon")
		return false
	if _holds_mob(dungeon_snapshot, SLIME_TYPE_ID):
		push_error("The dungeon holds a slime of the hub")
		return false
	if not _holds_mob(dungeon_snapshot, WOLF_TYPE_ID):
		push_error("The dungeon holds no wolf")
		return false
	if not _holds_mob(dungeon_snapshot, GUARDIAN_TYPE_ID):
		push_error("The dungeon holds no guardian")
		return false
	if not (dungeon_snapshot.get("npcs", []) as Array).is_empty():
		push_error("The dungeon holds the NPCs of the hub")
		return false
	return true


## Reports whether a snapshot holds a mob of a type.
func _holds_mob(snapshot: Dictionary, type_id: String) -> bool:
	for mob_entry: Variant in snapshot.get("mobs", []):
		if mob_entry is Array and str(mob_entry[0]).begins_with(type_id):
			return true
	return false


func _on_hello_accepted(_protocol: int, _player_id: int) -> void:
	authenticated = true


func _on_world_snapshot(snapshot: Dictionary) -> void:
	var zone_id: String = str(snapshot.get("zone_id", ""))
	if zone_id == STARTER_ZONE_ID and starter_snapshot.is_empty():
		starter_snapshot = snapshot
	elif zone_id == DUNGEON_ZONE_ID and dungeon_snapshot.is_empty():
		dungeon_snapshot = snapshot


func _on_zone_transfer_requested(peer_id: int, zone_id: String) -> void:
	var accepted: bool = server_world.move_player_to_zone(peer_id, zone_id)
	var reason: String = "" if accepted else "unknown_zone"
	listener.send_zone_transfer_result(peer_id, zone_id, accepted, reason)


func _on_zone_transfer_completed(zone_id: String, accepted: bool, _reason: String) -> void:
	if zone_id == DUNGEON_ZONE_ID:
		transfer_accepted = accepted
