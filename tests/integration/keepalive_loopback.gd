extends Node

## End-to-end check for the keepalive of the client.
##
## The test starts the real server listener in-process and connects a real
## client over the loopback. The client has to send a keepalive on its own,
## the server has to count it and answer it, and the connection has to stay
## alive while the client waits. The sequence of both sides has to grow with
## the packets they exchange.

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

const TEST_PORT: int = 7799
const TIMEOUT_SECONDS: float = 15.0
## The time the test gives the client to send its first keepalive.
const KEEPALIVE_WAIT_SECONDS: float = 3.0

var listener: RefCounted
var client: ClientNet
var elapsed_seconds: float = 0.0
var authenticated: bool = false
var peer_id: int = 0


func _ready() -> void:
	listener = load("res://server/net/server_listener.gd").new()
	if not listener.start(TEST_PORT):
		get_tree().quit(1)
		return

	client = ClientNet.new()
	add_child(client)
	client.hello_accepted.connect(_on_hello_accepted)
	client.disconnected.connect(_on_disconnected)
	var error: Error = client.connect_to_server("127.0.0.1", TEST_PORT)
	if error != OK:
		push_error("Failed to connect the keepalive client: %s" % error)
		get_tree().quit(1)
		return


func _process(delta: float) -> void:
	elapsed_seconds += delta
	listener.poll()

	if not authenticated or elapsed_seconds < KEEPALIVE_WAIT_SECONDS:
		if elapsed_seconds > TIMEOUT_SECONDS:
			push_error("KEEPALIVE_LOOPBACK_TIMEOUT")
			get_tree().quit(1)
		return

	if not listener.sessions.has(peer_id):
		push_error("The server forgot the session of the client")
		get_tree().quit(1)
		return
	var session: RefCounted = listener.sessions[peer_id]
	if int(session.keepalives_received) < 1:
		push_error("The server did not receive a keepalive of the client")
		get_tree().quit(1)
		return
	if not client.is_connected:
		push_error("The connection of the client did not stay alive")
		get_tree().quit(1)
		return
	if client.get_sequence() < 1:
		push_error("The client did not count the packets it sent")
		get_tree().quit(1)
		return
	if int(session.get_sequence()) < 1:
		push_error("The server did not count the packets it sent")
		get_tree().quit(1)
		return
	if ProtocolConstantsType.KEEPALIVE_INTERVAL_SECONDS >= KEEPALIVE_WAIT_SECONDS:
		push_error("The keepalive interval is longer than the time the test waits")
		get_tree().quit(1)
		return
	print("KEEPALIVE_LOOPBACK_OK")
	get_tree().quit(0)


func _on_hello_accepted(_protocol: int, player_id: int) -> void:
	authenticated = true
	peer_id = player_id


func _on_disconnected() -> void:
	push_error("The connection of the client was closed")
	get_tree().quit(1)
