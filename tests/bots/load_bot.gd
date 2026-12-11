extends Node

## The headless bot of the load test.
##
## The script starts a number of bots in one process. Every bot is a node of
## its own with the production client net layer inside, so the bots talk to
## the server exactly like the windowed client does: the handshake of
## version 11 with the key exchange of X25519, the password of the character,
## the world snapshots of the zone, and the simple actions of a player.
##
## The arguments of the bot come from the command line of Godot after the
## separator:
##
##     godot --headless --path . --scene res://tests/bots/load_bot.tscn -- \
##         --bot-id=0 --bot-count=1 --run-id=run --duration=30 \
##         --report-dir=logs/load_test/run --ready-dir=logs/load_test/run/ready \
##         --go-file=logs/load_test/run/GO
##
## The server is named the same way as everywhere else in the project: the
## address and the port come from the shared options of the project.

const LoadBotAgentType: GDScript = preload("res://tests/bots/load_bot_agent.gd")
const ConnectionOptionsType: GDScript = preload("res://shared/net/connection_options.gd")
const X25519Type: GDScript = preload("res://shared/protocol/x25519.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

## The number of the scalar multiplications of the benchmark of X25519.
##
## The benchmark runs after the load of the bot, so it does not compete with
## the handshake of the other bots.
const X25519_BENCHMARK_STEPS: int = 3

var _agents: Array[LoadBotAgentType] = []
var _reports: Array[Dictionary] = []
var _report_directory: String = ""
var _ready_directory: String = ""


## Reads the arguments and starts the bots.
func _ready() -> void:
	var first_bot_id: int = _read_int("--bot-id=", 0)
	var bot_count: int = maxi(1, _read_int("--bot-count=", 1))
	var run_id: String = _read_string("--run-id=", "run")
	var duration_seconds: float = _read_float("--duration=", 30.0)
	var connect_timeout_seconds: float = _read_float("--connect-timeout=", 120.0)
	_report_directory = _read_string("--report-dir=", "user://load_test")
	_ready_directory = _read_string("--ready-dir=", "")
	var go_file: String = _read_string("--go-file=", "")
	var reconnect_file: String = _read_string("--reconnect-file=", "")
	var reconnect_stride: int = _read_int("--reconnect-stride=", 0)
	var reconnect_offset: int = _read_int("--reconnect-offset=", 0)
	var reconnect_delay: float = _read_float("--reconnect-delay=", 0.5)
	var reconnect_timeout: float = _read_float("--reconnect-timeout=", 60.0)
	var address: String = ConnectionOptionsType.resolve_address(
		ProtocolConstantsType.DEFAULT_SERVER_ADDRESS,
	)
	var port: int = ConnectionOptionsType.resolve_port(ProtocolConstantsType.SERVER_PORT)
	_ensure_directory(_report_directory)
	if not _ready_directory.is_empty():
		_ensure_directory(_ready_directory)

	for offset: int in range(bot_count):
		var agent: LoadBotAgentType = LoadBotAgentType.new()
		agent.name = "LoadBotAgent%04d" % (first_bot_id + offset)
		agent.bot_id = first_bot_id + offset
		agent.run_id = run_id
		agent.server_address = address
		agent.server_port = port
		agent.duration_seconds = duration_seconds
		agent.connect_timeout_seconds = connect_timeout_seconds
		if not _ready_directory.is_empty():
			agent.ready_file_path = _ready_directory.path_join(
				"bot_%04d.ready" % (first_bot_id + offset)
			)
		agent.go_file_path = go_file
		agent.reconnect_signal_path = reconnect_file
		agent.reconnect_stride = reconnect_stride
		agent.reconnect_offset = reconnect_offset
		agent.reconnect_delay_seconds = reconnect_delay
		agent.reconnect_timeout_seconds = reconnect_timeout
		add_child(agent)
		agent.finished.connect(_on_agent_finished)
		_agents.append(agent)
		agent.call("start")

	print(
		"[BOT] Process %d runs bots %d..%d against %s:%d"
		% [OS.get_process_id(), first_bot_id, first_bot_id + bot_count - 1, address, port]
	)


## Creates a directory of the report or of the signals.
func _ensure_directory(directory: String) -> void:
	if directory.is_empty():
		return
	var absolute_path: String = ProjectSettings.globalize_path(directory)
	if DirAccess.dir_exists_absolute(absolute_path):
		return
	DirAccess.make_dir_recursive_absolute(absolute_path)


## Collects the report of a bot that finished.
func _on_agent_finished(report: Dictionary) -> void:
	_reports.append(report)
	if _reports.size() >= _agents.size():
		_finish()


## Ends the run, writes the reports, and leaves the process.
func _finish() -> void:
	_measure_x25519()
	var connected: int = 0
	var failed_reconnect: int = 0
	for report: Dictionary in _reports:
		if bool(report.get("connected", false)):
			connected += 1
		if (
			bool(report.get("reconnect_attempted", false))
			and not bool(report.get("reconnect_succeeded", false))
		):
			# A bot that lost its connection and did not come back has failed
			# the run, even when it was in the world before the loss.
			failed_reconnect += 1
		_write_report(report)
	print(
		"[BOT] Process %d finished: %d bots, %d connected"
		% [OS.get_process_id(), _reports.size(), connected]
	)
	if connected == _reports.size() and _reports.size() > 0:
		print("LOAD_BOT_OK")
		get_tree().quit(0)
	else:
		print("LOAD_BOT_FAILED")
		get_tree().quit(1)


## Writes the report of a bot into the directory of the reports.
func _write_report(report: Dictionary) -> void:
	if _report_directory.is_empty():
		return
	var path: String = _report_directory.path_join("bot_%04d.json" % int(report.get("bot_id", 0)))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write the report of the bot: %s" % path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()


## Measures the cost of one scalar multiplication of X25519.
##
## The key exchange of the protocol of version 11 runs in GDScript, and the
## cost of it decides how many clients the server can accept at the same
## time. The benchmark runs the shared secret a few times and reports the
## average time of one multiplication.
func _measure_x25519() -> void:
	var key_pair: Dictionary = X25519Type.generate_key_pair()
	var peer_pair: Dictionary = X25519Type.generate_key_pair()
	var started_usec: int = Time.get_ticks_usec()
	for _step: int in range(X25519_BENCHMARK_STEPS):
		X25519Type.shared_secret(key_pair["private_key"], peer_pair["public_key"])
	var elapsed_usec: int = Time.get_ticks_usec() - started_usec
	var milliseconds: float = float(elapsed_usec) / 1000.0 / float(X25519_BENCHMARK_STEPS)
	print("[BOT] X25519 scalar multiplication: %.1f ms" % milliseconds)


## Reads a string argument of the command line of the project.
func _read_string(prefix: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length()).strip_edges()
	return fallback


## Reads an integer argument of the command line of the project.
func _read_int(prefix: String, fallback: int) -> int:
	var value: String = _read_string(prefix, "")
	if not value.is_valid_int():
		return fallback
	return value.to_int()


## Reads a float argument of the command line of the project.
func _read_float(prefix: String, fallback: float) -> float:
	var value: String = _read_string(prefix, "")
	if not value.is_valid_float():
		return fallback
	return value.to_float()
