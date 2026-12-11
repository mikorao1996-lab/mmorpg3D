extends Node

## Loopback check of the logins of the players and of the choice of a
## character.
##
## The scenario plays the whole life of an account: the client registers a
## login, a wrong password is refused, the right password opens the account,
## the account creates a character, the character shows up in the list of the
## login, the character opens the world, and the client comes back with the
## secret of the character instead of the password. A client with a foreign
## secret stays outside, and a session that sends the password without the
## protected channel is refused.

const ServerListenerType: GDScript = preload("res://server/net/server_listener.gd")
const ServerWorldType: GDScript = preload("res://server/world/server_world.gd")
const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")
const CharacterSessionServiceType: GDScript = preload(
	"res://server/systems/character_session_service.gd"
)
const AccountSessionServiceType: GDScript = preload(
	"res://server/systems/account_session_service.gd"
)
const InMemoryRepositoryType: GDScript = preload(
	"res://tests/support/in_memory_character_repository.gd"
)
const MemoryAccountRepositoryType: GDScript = preload(
	"res://server/db/memory_account_repository.gd"
)
const MemoryLoginAccountRepositoryType: GDScript = preload(
	"res://server/db/memory_login_account_repository.gd"
)
const ClientNetType: GDScript = preload("res://client/scripts/client_net.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const ProtocolConstantsType: GDScript = preload(
	"res://shared/protocol/protocol_constants.gd"
)

const PORT: int = 7802
const LOGIN: String = "the_player"
const PASSWORD: String = "the-password-of-the-player"
const WRONG_PASSWORD: String = "another-password"
const CHARACTER_NAME: String = "Hero"
const TIMEOUT_SECONDS: float = 60.0

var _listener: RefCounted
var _world: RefCounted
var _service: RefCounted
var _account_service: RefCounted
var _character_ids: Dictionary = {}
var _snapshots: Array = []
var _raw_peer: ENetMultiplayerPeer = null
var _raw_rejection_reason: String = ""


func _ready() -> void:
	_run()


## Drives the server while the scenario waits for the network.
func _process(_delta: float) -> void:
	if _listener != null:
		_listener.poll()
	if _world != null and _world.advance(_delta):
		_listener.broadcast_world_snapshots(_world.create_snapshots())
	if _raw_peer != null:
		_raw_peer.poll()
		_read_raw_packets()


func _run() -> void:
	var config: Dictionary = SimulationConfigType.load_config()
	var game_data_registry: Dictionary = GameDataRegistryType.load_all()
	if config.is_empty() or game_data_registry.is_empty():
		_fail("The registries of the game are missing")
		return

	_world = ServerWorldType.new(config, game_data_registry)
	_service = CharacterSessionServiceType.new(
		InMemoryRepositoryType.new(),
		str((config["zone_ids"] as Array)[0]),
		str(config.get("player_class_id", "warrior")),
		Vector3.ZERO,
		int(config.get("starting_gold", 100)),
		MemoryAccountRepositoryType.new(),
	)
	_account_service = AccountSessionServiceType.new(
		MemoryLoginAccountRepositoryType.new(),
		_service,
	)
	_listener = ServerListenerType.new()
	_listener.set_character_service(_service)
	_listener.set_account_service(_account_service)
	_listener.player_authorized.connect(_on_player_authorized)
	_listener.player_disconnected.connect(_on_player_disconnected)
	if not _listener.start(PORT):
		_fail("The server of the accounts did not start")
		return

	var client: Node = ClientNetType.new()
	add_child(client)
	# The client opens the channel of the connection itself, so the
	# credentials of the player travel inside it.
	client.set("auto_hello", false)
	var state: Dictionary = {
		"ready": false,
		"register": {},
		"login": {},
		"select": {},
		"create": {},
		"snapshot_count": 0,
	}
	client.channel_ready.connect(
		func() -> void: state["ready"] = true
	)
	client.account_register_result.connect(
		func(accepted: bool, reason: String, login: String) -> void:
			state["register"] = {
				"accepted": accepted,
				"reason": reason,
				"login": login,
			}
	)
	client.account_login_result.connect(
		func(accepted: bool, reason: String, login: String, characters: Array) -> void:
			state["login"] = {
				"accepted": accepted,
				"reason": reason,
				"login": login,
				"characters": characters,
			}
	)
	client.character_select_result.connect(
		func(
			accepted: bool,
			reason: String,
			character_id: String,
			character_token: String,
			character_name: String,
		) -> void:
			state["select"] = {
				"accepted": accepted,
				"reason": reason,
				"character_id": character_id,
				"character_token": character_token,
				"character_name": character_name,
			}
	)
	client.character_create_result.connect(
		func(
			accepted: bool,
			reason: String,
			character_id: String,
			character_token: String,
			character_name: String,
		) -> void:
			state["create"] = {
				"accepted": accepted,
				"reason": reason,
				"character_id": character_id,
				"character_token": character_token,
				"character_name": character_name,
			}
	)
	client.world_snapshot.connect(
		func(_snapshot: Dictionary) -> void:
			state["snapshot_count"] = int(state["snapshot_count"]) + 1
	)
	var connect_error: Error = client.connect_to_server("127.0.0.1", PORT)
	if connect_error != OK:
		_fail("The client did not connect: %s" % connect_error)
		return
	if not await _wait_for(func() -> bool: return bool(state["ready"])):
		_fail("The client did not open the protected channel")
		return

	# A session that sends the password without the protected channel is
	# refused, so the password never travels in the clear.
	var plain_reason: String = await _unprotected_login()
	if plain_reason != "secure_channel_required":
		_fail(
			"An unprotected login was refused for the wrong reason: %s"
			% plain_reason
		)
		return

	# The registration of the login.
	client.request_account_register(LOGIN, PASSWORD)
	if not await _wait_for(func() -> bool: return not (state["register"] as Dictionary).is_empty()):
		_fail("The server did not answer the registration")
		return
	var registration: Dictionary = state["register"]
	if not bool(registration.get("accepted", false)):
		_fail(
			"The registration was refused: %s"
			% str(registration.get("reason", ""))
		)
		return
	if str(registration.get("login", "")) != LOGIN:
		_fail("The registration did not keep the name of the login")
		return

	# A login that exists already is refused.
	client.request_account_register(LOGIN, PASSWORD)
	await _wait_for(func() -> bool: return str((state["register"] as Dictionary).get("reason", "")) == "login_taken")
	if str((state["register"] as Dictionary).get("reason", "")) != "login_taken":
		_fail("The login that exists was not refused")
		return

	# A wrong password is refused.
	client.request_account_login(LOGIN, WRONG_PASSWORD)
	if not await _wait_for(
		func() -> bool: return str((state["login"] as Dictionary).get("reason", "")) != ""
	):
		_fail("The server did not answer the wrong password")
		return
	if bool((state["login"] as Dictionary).get("accepted", false)):
		_fail("A wrong password opened the account")
		return
	if str((state["login"] as Dictionary).get("reason", "")) != "password_mismatch":
		_fail(
			"The wrong password was refused for the wrong reason: %s"
			% str((state["login"] as Dictionary).get("reason", ""))
		)
		return

	# The right password opens the account, and the account has no character
	# yet.
	client.request_account_login(LOGIN, PASSWORD)
	if not await _wait_for(
		func() -> bool: return bool((state["login"] as Dictionary).get("accepted", false))
	):
		_fail(
			"The login was refused: %s"
			% str((state["login"] as Dictionary).get("reason", ""))
		)
		return
	if not (state["login"] as Dictionary).get("characters", []).is_empty():
		_fail("A new account must not have characters yet")
		return

	# The account creates a character and enters the world with it.
	client.request_character_create(CHARACTER_NAME)
	if not await _wait_for(func() -> bool: return not (state["create"] as Dictionary).is_empty()):
		_fail("The server did not answer the creation of the character")
		return
	var creation: Dictionary = state["create"]
	if not bool(creation.get("accepted", false)):
		_fail(
			"The character was not created: %s"
			% str(creation.get("reason", ""))
		)
		return
	var character_id: String = str(creation.get("character_id", ""))
	var character_token: String = str(creation.get("character_token", ""))
	if character_id.is_empty() or character_token.is_empty():
		_fail("The new character has no identity")
		return
	if str(creation.get("character_name", "")) != CHARACTER_NAME:
		_fail("The character does not have the name of the player")
		return
	if not await _wait_for(
		func() -> bool: return int(state["snapshot_count"]) > 0
	):
		_fail("The player did not receive a snapshot of the world")
		return
	if _character_ids.is_empty():
		_fail("The server did not put the player into the world")
		return

	# The list of the account holds the character of the player.
	client.request_account_login(LOGIN, PASSWORD)
	await _wait_for(
		func() -> bool: return not (state["login"] as Dictionary).get("characters", []).is_empty()
	)
	var characters: Array = (state["login"] as Dictionary).get("characters", [])
	if characters.size() != 1:
		_fail("The account must own exactly one character: %d" % characters.size())
		return
	var entry: Dictionary = characters[0]
	if str(entry.get("character_id", "")) != character_id:
		_fail("The list of the account holds the wrong character")
		return
	if str(entry.get("character_name", "")) != CHARACTER_NAME:
		_fail("The list of the account holds the wrong name")
		return
	if int(entry.get("level", 0)) != 1:
		_fail("The list of the account holds the wrong level")
		return
	if str(entry.get("zone_id", "")).is_empty():
		_fail("The list of the account holds no zone")
		return

	# The client leaves the world and comes back with the secret of the
	# character instead of the password of the account.
	client.disconnect_from_server()
	await _wait_seconds(0.5)

	var returning: Node = ClientNetType.new()
	add_child(returning)
	returning.set("auto_hello", false)
	var returning_state: Dictionary = {"ready": false, "select": {}, "snapshot_count": 0}
	returning.channel_ready.connect(
		func() -> void: returning_state["ready"] = true
	)
	returning.character_select_result.connect(
		func(
			accepted: bool,
			reason: String,
			selected_id: String,
			selected_token: String,
			selected_name: String,
		) -> void:
			returning_state["select"] = {
				"accepted": accepted,
				"reason": reason,
				"character_id": selected_id,
				"character_token": selected_token,
				"character_name": selected_name,
			}
	)
	returning.world_snapshot.connect(
		func(_snapshot: Dictionary) -> void:
			returning_state["snapshot_count"] = (
				int(returning_state["snapshot_count"]) + 1
			)
	)
	var returning_error: Error = returning.connect_to_server("127.0.0.1", PORT)
	if returning_error != OK:
		_fail("The returning client did not connect: %s" % returning_error)
		return
	if not await _wait_for(func() -> bool: return bool(returning_state["ready"])):
		_fail("The returning client did not open the protected channel")
		return
	returning.request_character_select(character_id, character_token)
	if not await _wait_for(
		func() -> bool: return not (returning_state["select"] as Dictionary).is_empty()
	):
		_fail("The server did not answer the choice of the character")
		return
	var resumed: Dictionary = returning_state["select"]
	if not bool(resumed.get("accepted", false)):
		_fail(
			"The character did not open with its secret: %s"
			% str(resumed.get("reason", ""))
		)
		return
	if not await _wait_for(
		func() -> bool: return int(returning_state["snapshot_count"]) > 0
	):
		_fail("The returning player did not receive a snapshot of the world")
		return
	returning.disconnect_from_server()

	# A client with a foreign secret stays outside.
	var foreign: Node = ClientNetType.new()
	add_child(foreign)
	foreign.set("auto_hello", false)
	var foreign_state: Dictionary = {"ready": false, "select": {}}
	foreign.channel_ready.connect(
		func() -> void: foreign_state["ready"] = true
	)
	foreign.character_select_result.connect(
		func(
			accepted: bool,
			reason: String,
			_selected_id: String,
			_selected_token: String,
			_selected_name: String,
		) -> void:
			foreign_state["select"] = {"accepted": accepted, "reason": reason}
	)
	var foreign_error: Error = foreign.connect_to_server("127.0.0.1", PORT)
	if foreign_error != OK:
		_fail("The foreign client did not connect: %s" % foreign_error)
		return
	if not await _wait_for(func() -> bool: return bool(foreign_state["ready"])):
		_fail("The foreign client did not open the protected channel")
		return
	foreign.request_character_select(character_id, "a-secret-of-another-client")
	if not await _wait_for(
		func() -> bool: return not (foreign_state["select"] as Dictionary).is_empty()
	):
		_fail("The server did not answer the foreign client")
		return
	if bool((foreign_state["select"] as Dictionary).get("accepted", false)):
		_fail("A foreign secret opened the character")
		return
	if str((foreign_state["select"] as Dictionary).get("reason", "")) != "identity_mismatch":
		_fail(
			"The foreign secret was refused for the wrong reason: %s"
			% str((foreign_state["select"] as Dictionary).get("reason", ""))
		)
		return
	foreign.disconnect_from_server()

	print("ACCOUNT_LOGIN_LOOPBACK_OK")
	get_tree().quit(0)


## Restores a character into the world and remembers which peer owns it.
func _on_player_authorized(
	peer_id: int,
	character_id: String,
	restored_state: Dictionary,
) -> void:
	if not _world.add_player_with_restored_state(peer_id, restored_state):
		_fail("The world did not restore the character")
		return
	_character_ids[peer_id] = character_id


## Stores the progress of a character that leaves the session.
func _on_player_disconnected(peer_id: int) -> void:
	if _character_ids.has(peer_id):
		_character_ids.erase(peer_id)
	_world.remove_player(peer_id)


## Sends a login without the protected channel and waits for the refusal.
##
## The server refuses a session that did not open the channel, so the
## password of a player never travels in the clear.
func _unprotected_login() -> String:
	_raw_peer = ENetMultiplayerPeer.new()
	var create_error: Error = _raw_peer.create_client("127.0.0.1", PORT, 2)
	if create_error != OK:
		return "connect_failed"
	_raw_rejection_reason = ""
	await _wait_for(
		func() -> bool: return (
			_raw_peer != null
			and _raw_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
		)
	)
	var packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN,
		{"login": LOGIN, "password": PASSWORD},
		1,
	)
	var server_peer: ENetPacketPeer = _raw_peer.get_peer(1)
	if server_peer == null:
		_close_raw_peer()
		return "no_peer"
	server_peer.send(
		ProtocolConstantsType.to_transport_channel(ProtocolConstantsType.EVENT_CHANNEL),
		packet,
		ProtocolConstantsType.PACKET_FLAG_RELIABLE,
	)
	await _wait_for(
		func() -> bool: return not _raw_rejection_reason.is_empty()
	)
	var reason: String = _raw_rejection_reason
	_close_raw_peer()
	return reason


## Reads the packets of the raw peer.
func _read_raw_packets() -> void:
	while _raw_peer != null and _raw_peer.get_available_packet_count() > 0:
		var channel: int = _raw_peer.get_packet_channel()
		var packet: PackedByteArray = _raw_peer.get_packet()
		if channel != ProtocolConstantsType.EVENT_CHANNEL:
			continue
		var plain: Dictionary = PacketCodecType.decode(packet)
		if plain.is_empty():
			continue
		var opcode: int = int(plain.get("opcode", 0))
		if opcode == ProtocolConstantsType.OPCODE_HELLO_REJECTED:
			var payload: Dictionary = plain.get("payload", {})
			_raw_rejection_reason = str(payload.get("reason", ""))


## Closes the raw peer.
func _close_raw_peer() -> void:
	if _raw_peer != null:
		_raw_peer.close()
	_raw_peer = null


## Waits until the condition holds or the timeout passes.
func _wait_for(condition: Callable) -> bool:
	var deadline_ms: int = Time.get_ticks_msec() + int(TIMEOUT_SECONDS * 1000.0)
	while Time.get_ticks_msec() < deadline_ms:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


## Waits for the given time.
func _wait_seconds(seconds: float) -> void:
	var deadline_ms: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline_ms:
		await get_tree().process_frame


func _fail(message: String) -> void:
	push_error("ACCOUNT_LOGIN_LOOPBACK_FAILED: %s" % message)
	get_tree().quit(1)
