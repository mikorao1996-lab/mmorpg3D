extends SceneTree

## Headless check of a live server.
##
## The scenario connects to a server that runs in another process, so the
## proof covers the whole path: the ENet transport, the handshake, the world
## snapshot, and a game action that the server answers.
##
## The address and the port come from the command line, so the scenario can
## join any server:
##
##     godot --headless --path . --script res://tests/integration/live_server_client_probe.gd -- --server-address=127.0.0.1 --server-port=7788
##
## The scenario uses the production `ClientNet`, so the client side of the
## proof is the code that the windowed client runs.

const ClientNetType: GDScript = preload("res://client/scripts/client_net.gd")
const ConnectionOptionsType: GDScript = preload("res://shared/net/connection_options.gd")

const DEFAULT_ADDRESS: String = "127.0.0.1"
const DEFAULT_PORT: int = 7788
const IDENTITY_PATH: String = "user://live_server_client_probe_identity.json"
const TARGET_ZONE_ID: String = "dungeon"
const TIMEOUT_SECONDS: float = 30.0

var _client: Node
var _address: String = DEFAULT_ADDRESS
var _port: int = DEFAULT_PORT
var _started_at_ms: int = 0
var _hello_accepted: bool = false
var _player_id: int = 0
var _snapshot_count: int = 0
var _snapshot_zone_id: String = ""
var _snapshot_player_count: int = 0
var _reported_zone_id: String = ""
var _transfer_requested: bool = false
var _transfer_accepted: bool = false
var _transfer_reason: String = ""
var _finished: bool = false


func _initialize() -> void:
	_address = ConnectionOptionsType.resolve_address(DEFAULT_ADDRESS)
	_port = ConnectionOptionsType.resolve_port(DEFAULT_PORT)
	_started_at_ms = Time.get_ticks_msec()
	print("LIVE_PROBE connecting to %s:%d" % [_address, _port])

	# The identity of the probe lives in its own file, so the check does not
	# touch the character of the player of this machine.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(IDENTITY_PATH))

	_client = ClientNetType.new()
	_client.identity_path = IDENTITY_PATH
	_client.hello_accepted.connect(_on_hello_accepted)
	_client.hello_rejected.connect(_on_hello_rejected)
	_client.disconnected.connect(_on_disconnected)
	_client.world_snapshot.connect(_on_world_snapshot)
	_client.zone_transfer_completed.connect(_on_zone_transfer_completed)
	root.add_child(_client)
	var error: Error = _client.connect_to_server(_address, _port)
	if error != OK:
		_finish("could not start the ENet client: %s" % error)
		return


func _process(_delta: float) -> bool:
	if _finished:
		return true
	if _client == null:
		return true
	if Time.get_ticks_msec() - _started_at_ms > int(TIMEOUT_SECONDS * 1000.0):
		_finish("timeout of %.0f seconds" % TIMEOUT_SECONDS)
		return true

	if _hello_accepted and not _transfer_requested and _snapshot_count > 0:
		# The game action of the proof: the client asks the server for another
		# zone, and the server answers with the result of the transfer.
		_transfer_requested = true
		var error: Error = _client.request_zone_transfer(TARGET_ZONE_ID)
		if error != OK:
			_finish("could not request the zone transfer: %s" % error)
			return true

	if _transfer_accepted and _snapshot_zone_id == TARGET_ZONE_ID:
		_finish("ok")
		return true
	if _transfer_accepted and _transfer_reason.is_empty():
		return false
	if _transfer_accepted:
		_finish("the server refused the zone transfer: %s" % _transfer_reason)
		return true
	return false


func _on_hello_accepted(protocol: int, player_id: int) -> void:
	_hello_accepted = true
	_player_id = player_id
	print("LIVE_PROBE hello_accepted protocol=%d player_id=%d" % [protocol, player_id])


func _on_hello_rejected(reason: String) -> void:
	_finish("the server rejected the handshake: %s" % reason)


func _on_disconnected() -> void:
	_finish("the connection to the server was closed")


func _on_world_snapshot(snapshot: Dictionary) -> void:
	_snapshot_count += 1
	_snapshot_zone_id = str(snapshot.get("zone_id", ""))
	_snapshot_player_count = (snapshot.get("players", []) as Array).size()
	if _snapshot_count == 1 or _snapshot_zone_id != _reported_zone_id:
		_reported_zone_id = _snapshot_zone_id
		print(
			"LIVE_PROBE snapshot zone=%s players=%d mobs=%d npcs=%d"
			% [
				_snapshot_zone_id,
				_snapshot_player_count,
				(snapshot.get("mobs", []) as Array).size(),
				(snapshot.get("npcs", []) as Array).size(),
			]
		)


func _on_zone_transfer_completed(zone_id: String, accepted: bool, reason: String) -> void:
	_transfer_accepted = accepted
	_transfer_reason = reason
	print(
		"LIVE_PROBE zone_transfer zone=%s accepted=%s reason=%s"
		% [zone_id, str(accepted), reason]
	)


## Ends the scenario and prints the facts of the run.
func _finish(status: String) -> void:
	if _finished:
		return
	_finished = true
	print("LIVE_PROBE snapshots=%d last_zone=%s player_id=%d" % [
		_snapshot_count,
		_snapshot_zone_id,
		_player_id,
	])
	if status == "ok":
		print("LIVE_PROBE_OK")
		quit(0)
		return
	print("LIVE_PROBE_FAILED %s" % status)
	quit(1)
