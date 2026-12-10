extends SceneTree

## The live check of the persistence of a character in PostgreSQL.
##
## The scenario is the client side of the check of a deployment: it uses the
## production `ClientNet`, so it speaks the protocol of version 11 to the
## server exactly like the windowed client does.
##
## The scenario has two phases, and the phase comes from the command line:
##
## - the phase `register` starts without an identity, so the server creates
##   a character and issues its secret. The client stores the identity and
##   the account of the character is written to the database;
## - the phase `login` reads the stored identity, so the server has to find
##   the same character in the database and to check the password of the
##   account. The scenario reports the identifier of the character and the
##   state that the server restored.
##
## The identity of the scenario lives in its own file, so the check does not
## touch the character of the player of the machine:
##
##     godot --headless --path . --script res://tests/integration/postgres_persistence_probe.gd -- --server-address=127.0.0.1 --server-port=7788 --phase=register --identity=user://postgres_persistence_probe.json

const ClientNetType: GDScript = preload("res://client/scripts/client_net.gd")
const ConnectionOptionsType: GDScript = preload("res://shared/net/connection_options.gd")

const DEFAULT_ADDRESS: String = "127.0.0.1"
const DEFAULT_PORT: int = 7788
const DEFAULT_IDENTITY_PATH: String = "user://postgres_persistence_probe.json"
const TIMEOUT_SECONDS: float = 60.0

var _client: Node
var _phase: String = "register"
var _identity_path: String = DEFAULT_IDENTITY_PATH
var _started_at_ms: int = 0
var _hello_accepted: bool = false
var _hello_accepted_at_ms: int = 0
var _player_id: int = 0
var _snapshot_count: int = 0
var _gold: int = -1
var _level: int = -1
var _finished: bool = false


func _initialize() -> void:
	_phase = _read_string("--phase=", "register")
	_identity_path = _read_string("--identity=", DEFAULT_IDENTITY_PATH)
	var address: String = ConnectionOptionsType.resolve_address(DEFAULT_ADDRESS)
	var port: int = ConnectionOptionsType.resolve_port(DEFAULT_PORT)
	_started_at_ms = Time.get_ticks_msec()
	print("PROBE phase=%s connecting to %s:%d" % [_phase, address, port])

	if _phase == "register":
		# The phase of the registration starts without an identity, so the
		# server creates a character for this client.
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_identity_path))

	_client = ClientNetType.new()
	_client.identity_path = _identity_path
	_client.player_name = "Probe-" + _phase
	_client.hello_accepted.connect(_on_hello_accepted)
	_client.hello_rejected.connect(_on_hello_rejected)
	_client.disconnected.connect(_on_disconnected)
	_client.world_snapshot.connect(_on_world_snapshot)
	root.add_child(_client)
	var error: Error = _client.connect_to_server(address, port)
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
	if _hello_accepted and _snapshot_count > 0:
		_finish("ok")
		return true
	return false


func _on_hello_accepted(protocol: int, player_id: int) -> void:
	_hello_accepted = true
	_hello_accepted_at_ms = Time.get_ticks_msec()
	_player_id = player_id
	print("PROBE hello_accepted protocol=%d player_id=%d" % [protocol, player_id])


func _on_hello_rejected(reason: String) -> void:
	_finish("the server rejected the handshake: %s" % reason)


func _on_disconnected() -> void:
	if not _hello_accepted:
		_finish("the connection to the server was closed")


func _on_world_snapshot(snapshot: Dictionary) -> void:
	_snapshot_count += 1
	if _snapshot_count == 1:
		_gold = int(snapshot.get("gold", -1))
		_level = _level_of_self(snapshot)
		print(
			"PROBE snapshot zone=%s gold=%d level=%d"
			% [str(snapshot.get("zone_id", "")), _gold, _level]
		)


## Returns the level of the player of this client in a snapshot.
func _level_of_self(snapshot: Dictionary) -> int:
	for player: Variant in (snapshot.get("players", []) as Array):
		if typeof(player) != TYPE_ARRAY:
			continue
		var fields: Array = player
		if fields.size() > 4 and int(fields[0]) == _player_id:
			return int(fields[4])
	return -1


## Ends the scenario and prints the facts of the run.
func _finish(status: String) -> void:
	if _finished:
		return
	_finished = true
	var identity: Dictionary = _read_identity()
	print("PROBE phase=%s status=%s character_id=%s gold=%d level=%d login_ms=%d" % [
		_phase,
		status,
		str(identity.get("character_id", "")),
		_gold,
		_level,
		_login_ms(),
	])
	if status == "ok":
		print("PROBE_OK")
		quit(0)
		return
	print("PROBE_FAILED %s" % status)
	quit(1)


## Returns the time of the login in milliseconds.
##
## The time starts when the client starts the connection and ends when the
## server accepts the handshake, so the number holds the whole path of the
## login: the connection, the key exchange, and the handshake.
func _login_ms() -> int:
	if _hello_accepted_at_ms <= 0:
		return -1
	return _hello_accepted_at_ms - _started_at_ms


## Reads the identity that the client stored on the disk.
func _read_identity() -> Dictionary:
	if not FileAccess.file_exists(_identity_path):
		return {}
	var file: FileAccess = FileAccess.open(_identity_path, FileAccess.READ)
	if file == null:
		return {}
	var content: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(content)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


## Reads a string argument of the command line of the project.
func _read_string(prefix: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length()).strip_edges()
	return fallback
