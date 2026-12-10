extends Node

## One bot of the load test.
##
## The bot drives the production client net layer: it connects to the server
## with the protocol of version 11, it passes the handshake with the key
## exchange of X25519, it receives the snapshots of the zone, and it plays
## the simple actions of a player: it walks, it attacks a mob, and it works
## with the inventory.
##
## The bot holds its own identity in its own directory of `user://`, so the
## bots of a run never overwrite the identity of each other.
##
## The run of a bot has two phases. The first phase is the login: the bot
## connects and waits for the signal of the runner, so every bot of a run is
## in the world at the same time when the load starts. The second phase is
## the load itself: the bot walks, it attacks, and it works with the
## inventory for the time of the run.

const LoadBotNetType: GDScript = preload("res://tests/bots/load_bot_net.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

## The report is ready and the bot has finished its run.
signal finished(report: Dictionary)

## The interval between two movement intents.
##
## The real client sends its input every 0.1 seconds, the bot is a little
## slower, so the load of a bot stays below the rate limit of the server
## (20 requests per second and per session).
const MOVEMENT_INTERVAL_SECONDS: float = 0.2
## The interval between two attacks.
const ATTACK_INTERVAL_SECONDS: float = 1.0
## The interval between two inventory actions.
const INVENTORY_INTERVAL_SECONDS: float = 2.0
## The ability the bot uses against a mob.
const ATTACK_ABILITY_ID: String = "starter_slash"

## The number of the bot inside the run.
var bot_id: int = 0
## The name of the run, so every bot keeps its identity in its own directory.
var run_id: String = "run"
## The address of the server.
var server_address: String = "127.0.0.1"
## The port of the server.
var server_port: int = ProtocolConstantsType.SERVER_PORT
## The time the bot stays in the world after the signal of the runner.
var duration_seconds: float = 30.0
## The time the bot waits for the handshake before it gives up.
var connect_timeout_seconds: float = 120.0
## The path of the file that tells the bot that it is logged in.
var ready_file_path: String = ""
## The path of the file that tells the bot that the load starts.
var go_file_path: String = ""

var _net: LoadBotNetType = null
var _started_at_ms: int = 0
var _transport_connected_at_ms: int = 0
var _connected_at_ms: int = 0
var _hello_accepted_at_ms: int = 0
var _load_started_at_ms: int = 0
var _finished: bool = false
var _failure_reason: String = ""
## The moment of the login of the bot in the UNIX time.
var _connected_at_unix: float = 0.0
## The moment the load of the bot started in the UNIX time.
var _load_started_at_unix: float = 0.0
## The moment the bot finished in the UNIX time.
var _finished_at_unix: float = 0.0
var _last_snapshot: Dictionary = {}
var _movement_accumulator: float = 0.0
var _attack_accumulator: float = 0.0
var _inventory_accumulator: float = 0.0
var _bucket_accumulator: float = 0.0
var _direction_angle: float = 0.0
var _movement_requests: int = 0
var _attack_requests: int = 0
var _inventory_requests: int = 0
var _attack_accepted: int = 0
var _attack_rejected: int = 0
var _inventory_accepted: int = 0
var _inventory_rejected: int = 0
var _disconnects: int = 0
var _buckets: Array[Dictionary] = []
var _snapshots_before: int = 0
var _snapshot_bytes_before: int = 0
var _events_before: int = 0


## Connects the bot to the server and starts the run.
func start() -> void:
	_started_at_ms = Time.get_ticks_msec()
	_net = LoadBotNetType.new()
	_net.name = "LoadBotNet"
	# Every bot keeps its identity in its own directory, so the file of the
	# character of one bot never replaces the file of another one.
	_net.identity_path = _identity_path()
	_net.player_name = "Bot-%04d" % bot_id
	add_child(_net)
	_net.connected.connect(_on_connected)
	_net.disconnected.connect(_on_disconnected)
	_net.hello_rejected.connect(_on_hello_rejected)
	_net.hello_accepted.connect(_on_hello_accepted)
	_net.world_snapshot.connect(_on_world_snapshot)
	_net.ability_cast_completed.connect(_on_ability_cast_completed)
	_net.equipment_action_completed.connect(_on_equipment_action_completed)
	# The direction of the walk is different for every bot, so the bots do
	# not walk as one block.
	_direction_angle = float(bot_id) * 0.37
	_ensure_identity_directory()
	var error: Error = _net.connect_to_server(server_address, server_port)
	if error != OK:
		_failure_reason = "connect_failed"
		_finish()


## Creates the directory of the identity of the character of this bot.
##
## The file of the identity is written by the client net layer, and the
## layer does not create the directory of the file, so the bot does it.
func _ensure_identity_directory() -> void:
	var directory: String = _identity_path().get_base_dir()
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(directory)):
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))


## Returns the path of the identity of the character of this bot.
func _identity_path() -> String:
	return "user://load_test/%s/bot_%04d/character_identity.json" % [run_id, bot_id]


## Runs the actions of the bot and watches the life of the connection.
func _process(delta: float) -> void:
	if _finished or _net == null:
		return
	if _transport_connected_at_ms == 0 and _net.peer != null:
		if _net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_transport_connected_at_ms = Time.get_ticks_msec()
	if _connected_at_ms == 0:
		if Time.get_ticks_msec() - _started_at_ms > connect_timeout_seconds * 1000:
			_failure_reason = "connect_timeout"
			_finish()
			return
		return

	if _load_started_at_ms == 0:
		# The bot waits for the signal of the runner, so the load of the run
		# starts when every bot of the run is in the world.
		if not _go_file_exists():
			return
		_load_started_at_ms = Time.get_ticks_msec()
		_load_started_at_unix = Time.get_unix_time_from_system()
		# The counters of the buckets start here, so the numbers of the load
		# hold the traffic of the load phase only and not the traffic of the
		# wait before it.
		_snapshots_before = _net.snapshot_packets
		_snapshot_bytes_before = _net.snapshot_bytes
		_events_before = _net.event_packets
	if Time.get_ticks_msec() - _load_started_at_ms >= duration_seconds * 1000:
		_finish()
		return

	_run_actions(delta)
	_record_bucket(delta)


## Reports whether the signal of the runner is there.
func _go_file_exists() -> bool:
	if go_file_path.is_empty():
		return true
	return FileAccess.file_exists(go_file_path)


## Sends the actions of the bot.
##
## The bot walks, it attacks the nearest living mob it knows, and it asks the
## server to equip a carried item. The protocol of version 11 has no
## separate request for the inventory: the inventory is the authoritative
## part of every world snapshot, so the bot reads it from the snapshots and
## drives the inventory of the server with the equipment request.
func _run_actions(delta: float) -> void:
	_movement_accumulator += delta
	if _movement_accumulator >= MOVEMENT_INTERVAL_SECONDS:
		_movement_accumulator = 0.0
		_direction_angle += delta * 0.9
		var direction: Vector2 = Vector2.from_angle(_direction_angle)
		if _net.send_movement_intent(direction) == OK:
			_movement_requests += 1

	_attack_accumulator += delta
	if _attack_accumulator >= ATTACK_INTERVAL_SECONDS:
		_attack_accumulator = 0.0
		var mob_id: String = _nearest_living_mob_id()
		if not mob_id.is_empty():
			if _net.request_ability_cast(ATTACK_ABILITY_ID, mob_id) == OK:
				_attack_requests += 1

	_inventory_accumulator += delta
	if _inventory_accumulator >= INVENTORY_INTERVAL_SECONDS:
		_inventory_accumulator = 0.0
		var item_id: String = _first_carried_item_id()
		if not item_id.is_empty():
			if _net.request_equip_item(item_id) == OK:
				_inventory_requests += 1


## Returns the identifier of the nearest living mob of the last snapshot.
func _nearest_living_mob_id() -> String:
	var mobs_value: Variant = _last_snapshot.get("mobs", [])
	if not mobs_value is Array:
		return ""
	var mobs: Array = mobs_value
	for mob_value: Variant in mobs:
		if not mob_value is Array:
			continue
		var mob: Array = mob_value
		if mob.size() < 3:
			continue
		if float(mob[2]) > 0.0:
			return str(mob[0])
	return ""


## Returns the identifier of the first item the character carries.
func _first_carried_item_id() -> String:
	var inventory_value: Variant = _last_snapshot.get("inventory", [])
	if not inventory_value is Array:
		return ""
	var inventory: Array = inventory_value
	for slot_value: Variant in inventory:
		if not slot_value is Array:
			continue
		var slot: Array = slot_value
		if slot.is_empty():
			continue
		return str(slot[0])
	return ""


## Keeps the counters of every second, so the report can show the load over
## the time and a possible degradation.
func _record_bucket(delta: float) -> void:
	_bucket_accumulator += delta
	if _bucket_accumulator < 1.0:
		return
	_bucket_accumulator = 0.0
	_buckets.append({
		"t_seconds": float(_buckets.size()),
		"snapshots": _net.snapshot_packets - _snapshots_before,
		"snapshot_bytes": _net.snapshot_bytes - _snapshot_bytes_before,
		"events": _net.event_packets - _events_before,
	})
	_snapshots_before = _net.snapshot_packets
	_snapshot_bytes_before = _net.snapshot_bytes
	_events_before = _net.event_packets


## Remembers the snapshot of the zone.
func _on_world_snapshot(snapshot: Dictionary) -> void:
	_last_snapshot = snapshot


## Remembers that the bot is in the world.
func _on_connected() -> void:
	_connected_at_ms = Time.get_ticks_msec()
	_connected_at_unix = Time.get_unix_time_from_system()
	_write_ready_file()


## Writes the file that tells the runner that the bot is logged in.
func _write_ready_file() -> void:
	if ready_file_path.is_empty():
		return
	var file: FileAccess = FileAccess.open(ready_file_path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write the ready file of the bot: %s" % ready_file_path)
		return
	file.store_string(str(Time.get_unix_time_from_system()))
	file.close()


## Remembers that the connection of the bot is gone.
func _on_disconnected() -> void:
	_disconnects += 1
	if not _finished:
		_failure_reason = "disconnected"


## Remembers that the server refused the handshake.
func _on_hello_rejected(reason: String) -> void:
	if not _finished:
		_failure_reason = reason


## Remembers that the server accepted the handshake.
func _on_hello_accepted(_protocol: int, _player_id: int) -> void:
	_hello_accepted_at_ms = Time.get_ticks_msec()


## Counts the answer of an attack.
func _on_ability_cast_completed(
	accepted: bool,
	_reason: String,
	_mob_id: String,
	_health: float,
	_max_health: float,
) -> void:
	if accepted:
		_attack_accepted += 1
	else:
		_attack_rejected += 1


## Counts the answer of an equipment request.
func _on_equipment_action_completed(
	_operation: String,
	accepted: bool,
	_reason: String,
	_item_id: String,
	_slot_id: String,
) -> void:
	if accepted:
		_inventory_accepted += 1
	else:
		_inventory_rejected += 1


## Ends the run of the bot and reports the numbers.
func _finish() -> void:
	if _finished:
		return
	_finished = true
	_finished_at_unix = Time.get_unix_time_from_system()
	finished.emit(build_report())


## Builds the report of the bot.
##
## The report holds the times of the handshake, the counters of the traffic,
## the results of the actions, and the buckets of every second, so the
## runner can aggregate the numbers of all the bots.
func build_report() -> Dictionary:
	var now_ms: int = Time.get_ticks_msec()
	var snapshot_packets: int = 0
	var snapshot_bytes: int = 0
	var max_snapshot_bytes: int = 0
	var event_packets: int = 0
	var event_bytes: int = 0
	var key_exchange_ms: int = -1
	var hello_ms: int = -1
	if _net != null:
		snapshot_packets = _net.snapshot_packets
		snapshot_bytes = _net.snapshot_bytes
		max_snapshot_bytes = _net.max_snapshot_bytes
		event_packets = _net.event_packets
		event_bytes = _net.event_bytes
		if _net.key_exchange_sent_at_ms > 0 and _net.key_exchange_result_at_ms > 0:
			key_exchange_ms = _net.key_exchange_result_at_ms - _net.key_exchange_sent_at_ms
		if _net.hello_sent_at_ms > 0 and _hello_accepted_at_ms > 0:
			hello_ms = _hello_accepted_at_ms - _net.hello_sent_at_ms
	var load_seconds: float = 0.0
	if _load_started_at_ms > 0:
		load_seconds = float(now_ms - _load_started_at_ms) / 1000.0
	# The buckets hold the traffic of the load phase, so the rates of the
	# report belong to the load and not to the wait before it.
	var load_snapshot_packets: int = 0
	var load_snapshot_bytes: int = 0
	var load_event_packets: int = 0
	for bucket: Dictionary in _buckets:
		load_snapshot_packets += int(bucket.get("snapshots", 0))
		load_snapshot_bytes += int(bucket.get("snapshot_bytes", 0))
		load_event_packets += int(bucket.get("events", 0))
	var load_snapshot_rate: float = float(load_snapshot_packets) / maxf(load_seconds, 0.001)
	var load_event_rate: float = float(load_event_packets) / maxf(load_seconds, 0.001)
	var load_snapshot_size: float = float(load_snapshot_bytes) / float(maxi(load_snapshot_packets, 1))
	return {
		"bot_id": bot_id,
		"name": "Bot-%04d" % bot_id,
		"pid": OS.get_process_id(),
		"identity_path": _identity_path(),
		"connected": _connected_at_ms > 0,
		"failure_reason": _failure_reason,
		"connected_at_unix": _connected_at_unix,
		"load_started_at_unix": _load_started_at_unix,
		"finished_at_unix": _finished_at_unix,
		"transport_connect_ms": _transport_connected_at_ms - _started_at_ms \
			if _transport_connected_at_ms > 0 else -1,
		"key_exchange_ms": key_exchange_ms,
		"hello_ms": hello_ms,
		"handshake_ms": _connected_at_ms - _started_at_ms if _connected_at_ms > 0 else -1,
		"load_seconds": load_seconds,
		"snapshot_packets": snapshot_packets,
		"snapshot_bytes": snapshot_bytes,
		"load_snapshot_packets": load_snapshot_packets,
		"load_snapshot_bytes": load_snapshot_bytes,
		"avg_snapshot_bytes": load_snapshot_size,
		"max_snapshot_bytes": max_snapshot_bytes,
		"snapshot_rate_hz": load_snapshot_rate,
		"snapshot_bytes_per_second": float(load_snapshot_bytes) / maxf(load_seconds, 0.001),
		"event_packets": event_packets,
		"event_bytes": event_bytes,
		"load_event_packets": load_event_packets,
		"event_rate_hz": load_event_rate,
		"movement_requests": _movement_requests,
		"attack_requests": _attack_requests,
		"attack_accepted": _attack_accepted,
		"attack_rejected": _attack_rejected,
		"inventory_requests": _inventory_requests,
		"inventory_accepted": _inventory_accepted,
		"inventory_rejected": _inventory_rejected,
		"disconnects": _disconnects,
		"buckets": _buckets,
	}
