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
## The interval between two pickups of the loot on the ground.
const LOOT_INTERVAL_SECONDS: float = 1.0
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
## The path of the file that tells the bot to drop its connection.
##
## The runner writes the file in the middle of the load phase, so the bots
## of the check lose their connection while the other bots keep the load.
var reconnect_signal_path: String = ""
## The step of the bots that drop their connection.
##
## A bot takes part in the check when the number of it fits the step and the
## offset, so the runner chooses how many bots of the run drop their
## connection.
var reconnect_stride: int = 0
## The offset of the bots that drop their connection.
var reconnect_offset: int = 0
## The time the bot waits between the drop of the connection and the new one.
var reconnect_delay_seconds: float = 0.5
## The time the bot waits for the new session before it gives up.
var reconnect_timeout_seconds: float = 60.0
## The distance the position of the character may drift while it is away.
##
## The server keeps the last direction of the character while the client is
## gone, so the character walks on until the server notices the loss of the
## connection. The position of the character therefore moves a little while
## the client is away, and the check of the state allows that distance.
var reconnect_position_tolerance: float = 25.0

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
var _loot_requests: int = 0
var _loot_accepted: int = 0
var _loot_rejected: int = 0
var _loot_accumulator: float = 0.0
var _disconnects: int = 0
var _buckets: Array[Dictionary] = []
var _snapshots_before: int = 0
var _snapshot_bytes_before: int = 0
var _events_before: int = 0
## The phase of the reconnect of the bot.
##
## The phases are "idle" before the signal of the runner, "dropped" while the
## connection is gone, "waiting" while the server answers the new handshake,
## and "done" when the check is over.
var _reconnect_phase: String = "idle"
## The moment the bot dropped its connection.
var _reconnect_dropped_at_ms: int = 0
## The moment the bot opened the new connection.
var _reconnect_sent_at_ms: int = 0
## The moment the server opened the character again.
var _reconnect_accepted_at_ms: int = 0
## The moment the bot sent the key exchange of the new connection.
var _reconnect_key_exchange_sent_at_ms: int = 0
## The moment the bot received the answer of the key exchange of the new
## connection.
var _reconnect_key_exchange_result_at_ms: int = 0
## The moment the first snapshot of the world of the new session arrived.
var _reconnect_snapshot_at_ms: int = 0
## The moment of the loss of the connection in the UNIX time.
##
## The moment of the UNIX time belongs to the clock of the machine, so the
## log of the server and the report of the bot can be compared with each
## other: the delay between the loss of the connection and the release of
## the character belongs to the server.
var _reconnect_dropped_at_unix: float = 0.0
## The moment of the accepted handshake of the new session in the UNIX time.
var _reconnect_accepted_at_unix: float = 0.0
## The moment of the first snapshot of the new session in the UNIX time.
var _reconnect_snapshot_at_unix: float = 0.0
## The number of the refusals the server gave to the new handshake.
var _reconnect_rejections: int = 0
## The reason of the last refusal of the server.
var _reconnect_rejection_reason: String = ""
## The state of the character before the disconnect.
var _state_before: Dictionary = {}
## The state of the character after the reconnect.
var _state_after: Dictionary = {}
## The fields of the state that changed over the reconnect.
var _state_diff: Array = []
## The distance between the position before the disconnect and the position
## after the reconnect.
var _position_delta: float = 0.0
## The identifier of the character before the disconnect.
var _character_id_before: String = ""
## The identifier of the character after the reconnect.
var _character_id_after: String = ""
## The secret of the character before the disconnect.
var _token_before: String = ""
## The secret of the character after the reconnect.
var _token_after: String = ""
## The number of the handshakes the server accepted.
var _hello_count: int = 0
## The number of the peer of the bot in the world.
var _player_id: int = 0
## Reports whether a snapshot of the new session arrived.
var _snapshot_after_reconnect: bool = false
## The socket of the connection that was lost.
##
## The socket stays open and silent, so the server does not get a goodbye
## and has to notice the loss of the connection by its own timeout.
var _stale_peer: ENetMultiplayerPeer = null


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
	_net.loot_pickup_completed.connect(_on_loot_pickup_completed)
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
	# The bot drops its connection in the middle of the load when the
	# runner asks for it, so the check of the reconnect runs under the load
	# of the other bots.
	if _reconnect_phase == "idle" and _reconnect_planned():
		if _reconnect_signal_exists():
			_begin_reconnect()
	if _reconnect_phase == "dropped" or _reconnect_phase == "waiting":
		# The bot does not play while its connection is gone, and the end of
		# the load does not stop the check of the reconnect.
		_process_reconnect()
		return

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


## Reports whether this bot takes part in the check of the reconnect.
func _reconnect_planned() -> bool:
	if reconnect_signal_path.is_empty() or reconnect_stride <= 0:
		return false
	return bot_id % reconnect_stride == reconnect_offset % reconnect_stride


## Reports whether the signal of the runner to drop the connection is there.
func _reconnect_signal_exists() -> bool:
	if reconnect_signal_path.is_empty():
		return false
	return FileAccess.file_exists(reconnect_signal_path)


## Drops the connection of the bot and remembers the state of the character.
##
## The client stops talking to the server without saying goodbye, so the
## server has to notice the loss of the connection by itself. That is the
## case a real player meets when the network dies.
func _begin_reconnect() -> void:
	_reconnect_phase = "dropped"
	_reconnect_dropped_at_ms = Time.get_ticks_msec()
	_reconnect_dropped_at_unix = Time.get_unix_time_from_system()
	_state_before = _capture_state()
	var identity: RefCounted = _net.character_identity
	if identity != null:
		_character_id_before = str(identity.call("get", "character_id"))
		_token_before = str(identity.call("get", "character_token"))
	# The net layer stops polling the socket and stops the keepalives, so the
	# server sees a silent peer and has to drop it by its own timeout.
	_net.set_process(false)


## Opens a new connection and waits for the answer of the server.
func _process_reconnect() -> void:
	var now_ms: int = Time.get_ticks_msec()
	if _reconnect_phase == "dropped":
		if now_ms - _reconnect_dropped_at_ms < reconnect_delay_seconds * 1000:
			return
		_reconnect_phase = "waiting"
		_net.set_process(true)
		# The socket of the lost connection stays open and silent: the server
		# does not get a goodbye, so it has to notice the loss of the
		# connection by its own timeout, like it happens when the network of a
		# player dies.
		_stale_peer = _net.peer
		_net.peer = null
		var error: Error = _net.connect_to_server(server_address, server_port)
		if error != OK:
			_failure_reason = "reconnect_failed"
			_reconnect_phase = "done"
			_finish()
			return
		_reconnect_sent_at_ms = now_ms
		return
	if _reconnect_phase != "waiting":
		return
	if _reconnect_accepted_at_ms > 0 and _snapshot_after_reconnect:
		_reconnect_phase = "done"
		_state_after = _capture_state()
		_compare_states()
		return
	if now_ms - _reconnect_dropped_at_ms > reconnect_timeout_seconds * 1000:
		_failure_reason = "reconnect_timeout"
		_reconnect_phase = "done"
		_finish()


## Reads the state of the character from the last snapshot of the server.
##
## The snapshot is the state the server showed to this client, so the state
## before the disconnect and the state after the reconnect come from the same
## source and can be compared with each other.
func _capture_state() -> Dictionary:
	if _last_snapshot.is_empty():
		return {}
	var level: int = 0
	var experience: int = 0
	var position: Vector3 = Vector3.ZERO
	var found: bool = false
	var players_value: Variant = _last_snapshot.get("players", [])
	if players_value is Array:
		for entry: Variant in (players_value as Array):
			if not entry is Array:
				continue
			var player: Array = entry
			if player.size() < 6:
				continue
			if int(player[0]) != _player_id:
				continue
			position = player[1]
			level = int(player[4])
			experience = int(player[5])
			found = true
			break
	return {
		"zone_id": str(_last_snapshot.get("zone_id", "")),
		"gold": int(_last_snapshot.get("gold", 0)),
		"level": level,
		"experience": experience,
		"position": position,
		"inventory": _last_snapshot.get("inventory", []),
		"equipment": _last_snapshot.get("equipment", {}),
		"quests": _last_snapshot.get("quests", []),
		"player_found": found,
	}


## Compares the state of the character before and after the reconnect.
##
## The health of the character is not compared: the mobs of the zone keep
## hitting an idle character, so the health changes over the reconnect
## without a loss of the progress of the player.
func _compare_states() -> void:
	_state_diff = []
	if _state_before.is_empty() or _state_after.is_empty():
		_state_diff.append("no_state")
		return
	for field: String in [
		"zone_id",
		"gold",
		"level",
		"experience",
		"inventory",
		"equipment",
		"quests",
	]:
		if str(_state_before.get(field, "")) != str(_state_after.get(field, "")):
			_state_diff.append(field)
	var before_position: Vector3 = _state_before.get("position", Vector3.ZERO)
	var after_position: Vector3 = _state_after.get("position", Vector3.ZERO)
	_position_delta = before_position.distance_to(after_position)
	if _position_delta > reconnect_position_tolerance:
		_state_diff.append("position")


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
		var direction: Vector2 = _walk_direction()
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

	_loot_accumulator += delta
	if _loot_accumulator >= LOOT_INTERVAL_SECONDS:
		_loot_accumulator = 0.0
		var drop_id: int = _nearest_drop_id()
		if drop_id > 0:
			if _net.request_loot_pickup(drop_id) == OK:
				_loot_requests += 1


## Returns the direction the bot walks to.
##
## The bot walks to the nearest living mob it knows, so it fights the mobs
## and picks up the loot of the kill. Without a mob in sight the bot keeps
## walking in a circle, so the bots of a run spread over the zone.
func _walk_direction() -> Vector2:
	var target: Variant = _nearest_living_mob_position()
	if target == null:
		_direction_angle += MOVEMENT_INTERVAL_SECONDS * 0.9
		return Vector2.from_angle(_direction_angle)
	var own_position: Vector3 = _own_position()
	var offset: Vector3 = (target as Vector3) - own_position
	var direction: Vector2 = Vector2(offset.x, offset.z)
	if direction.length_squared() <= 0.0:
		return Vector2.from_angle(_direction_angle)
	return direction.normalized()


## Returns the position of the nearest living mob of the last snapshot.
##
## The result is null when the snapshot holds no living mob.
func _nearest_living_mob_position() -> Variant:
	var mobs_value: Variant = _last_snapshot.get("mobs", [])
	if not mobs_value is Array:
		return null
	var own_position: Vector3 = _own_position()
	var nearest_position: Variant = null
	var nearest_distance: float = INF
	for mob_value: Variant in (mobs_value as Array):
		if not mob_value is Array:
			continue
		var mob: Array = mob_value
		if mob.size() < 3:
			continue
		if float(mob[2]) <= 0.0:
			continue
		var mob_position: Vector3 = mob[1]
		var distance: float = own_position.distance_to(mob_position)
		if distance >= nearest_distance:
			continue
		nearest_distance = distance
		nearest_position = mob_position
	return nearest_position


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


## Returns the identifier of the drop that lies nearest to the character.
##
## A drop is [drop_id, item_id, position], so the distance to the character
## decides which drop the bot goes for.
func _nearest_drop_id() -> int:
	var drops_value: Variant = _last_snapshot.get("drops", [])
	if not drops_value is Array:
		return -1
	var player_position: Vector3 = _own_position()
	var nearest_id: int = -1
	var nearest_distance: float = INF
	for drop_value: Variant in (drops_value as Array):
		if not drop_value is Array:
			continue
		var drop: Array = drop_value
		if drop.size() < 3:
			continue
		var drop_position: Vector3 = drop[2]
		var distance: float = player_position.distance_to(drop_position)
		if distance >= nearest_distance:
			continue
		nearest_distance = distance
		nearest_id = int(drop[0])
	return nearest_id


## Returns the position of the character in the last snapshot.
func _own_position() -> Vector3:
	var players_value: Variant = _last_snapshot.get("players", [])
	if not players_value is Array:
		return Vector3.ZERO
	for entry: Variant in (players_value as Array):
		if not entry is Array:
			continue
		var player: Array = entry
		if player.size() < 2:
			continue
		if int(player[0]) != _player_id:
			continue
		return player[1]
	return Vector3.ZERO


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
	if _reconnect_accepted_at_ms > 0 and _reconnect_phase == "waiting":
		_snapshot_after_reconnect = true
		if _reconnect_snapshot_at_ms == 0:
			_reconnect_snapshot_at_ms = Time.get_ticks_msec()
			_reconnect_snapshot_at_unix = Time.get_unix_time_from_system()


## Remembers that the bot is in the world.
func _on_connected() -> void:
	# The moment of the login belongs to the first session of the bot, so the
	# numbers of the handshake are not mixed with the numbers of the
	# reconnect.
	if _connected_at_ms == 0:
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
	if _reconnect_phase == "waiting":
		# The loss of the connection is part of the check of the reconnect,
		# so it is not a failure of the bot.
		return
	if not _finished:
		_failure_reason = "disconnected"


## Remembers that the server refused the handshake.
func _on_hello_rejected(reason: String) -> void:
	if reason == "character_in_use" and _reconnect_phase != "idle":
		# The server still holds the old session of the character, so it
		# refuses the new handshake. The client repeats the handshake until
		# the server notices the loss of the old connection.
		_reconnect_rejections += 1
		_reconnect_rejection_reason = reason
		return
	if not _finished:
		_failure_reason = reason


## Remembers that the server accepted the handshake.
func _on_hello_accepted(_protocol: int, player_id: int) -> void:
	_hello_count += 1
	_player_id = player_id
	if _hello_count == 1:
		_hello_accepted_at_ms = Time.get_ticks_msec()
		return
	# The second handshake is the one of the reconnect: the server opened the
	# character of the bot again.
	_reconnect_accepted_at_ms = Time.get_ticks_msec()
	_reconnect_accepted_at_unix = Time.get_unix_time_from_system()
	# The key exchange of the new session belongs to the reconnect, so the
	# stages of the reconnect are measured with the moments of it.
	_reconnect_key_exchange_sent_at_ms = _net.last_key_exchange_sent_at_ms
	_reconnect_key_exchange_result_at_ms = _net.last_key_exchange_result_at_ms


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


## Counts the answer of a pickup of the loot.
func _on_loot_pickup_completed(accepted: bool, _reason: String, _item_id: String) -> void:
	if accepted:
		_loot_accepted += 1
	else:
		_loot_rejected += 1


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
## Returns the identifier of the character of the bot after the run.
func _final_character_id() -> String:
	if _net == null:
		return _character_id_after
	var identity: RefCounted = _net.character_identity
	if identity == null:
		return _character_id_after
	_character_id_after = str(identity.call("get", "character_id"))
	_token_after = str(identity.call("get", "character_token"))
	return _character_id_after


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
		"loot_requests": _loot_requests,
		"loot_accepted": _loot_accepted,
		"loot_rejected": _loot_rejected,
		"disconnects": _disconnects,
		"reconnect_planned": _reconnect_planned(),
		"reconnect_attempted": _reconnect_dropped_at_ms > 0,
		"reconnect_succeeded": _reconnect_accepted_at_ms > 0,
		"reconnect_ms": _reconnect_accepted_at_ms - _reconnect_dropped_at_ms \
			if _reconnect_accepted_at_ms > 0 else -1,
		"reconnect_connect_ms": _reconnect_sent_at_ms - _reconnect_dropped_at_ms \
			if _reconnect_sent_at_ms > 0 else -1,
		"reconnect_rejections": _reconnect_rejections,
		"reconnect_key_exchange_ms": _reconnect_key_exchange_result_at_ms
			- _reconnect_dropped_at_ms
			if _reconnect_key_exchange_result_at_ms > 0 else -1,
		"reconnect_key_exchange_duration_ms": _reconnect_key_exchange_result_at_ms
			- _reconnect_key_exchange_sent_at_ms
			if _reconnect_key_exchange_result_at_ms > 0
				and _reconnect_key_exchange_sent_at_ms > 0 else -1,
		"reconnect_handshake_ms": _reconnect_accepted_at_ms - _reconnect_dropped_at_ms
			if _reconnect_accepted_at_ms > 0 else -1,
		"reconnect_world_entry_ms": _reconnect_snapshot_at_ms - _reconnect_dropped_at_ms
			if _reconnect_snapshot_at_ms > 0 else -1,
		"reconnect_dropped_at_unix": _reconnect_dropped_at_unix,
		"reconnect_accepted_at_unix": _reconnect_accepted_at_unix,
		"reconnect_snapshot_at_unix": _reconnect_snapshot_at_unix,
		"reconnect_rejection_reason": _reconnect_rejection_reason,
		"reconnect_state_matched": _state_diff.is_empty(),
		"reconnect_state_diff": _state_diff,
		"reconnect_position_delta": snappedf(_position_delta, 0.01),
		"reconnect_character_id_before": _character_id_before,
		"reconnect_character_id_after": _final_character_id(),
		"reconnect_identity_stable": _character_id_before == _final_character_id(),
		"reconnect_token_rotated": _token_before != _token_after,
		"reconnect_state_before": _state_before,
		"reconnect_state_after": _state_after,
		"buckets": _buckets,
	}
