extends Node

const PROJECT_LOGGER: GDScript = preload("res://shared/logging/project_logger.gd")
const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const CharacterStorageType: GDScript = preload("res://server/db/character_storage.gd")
const ConnectionOptionsType: GDScript = preload("res://shared/net/connection_options.gd")
const CharacterSessionServiceType: GDScript = preload("res://server/systems/character_session_service.gd")
const AccountSessionServiceType: GDScript = preload("res://server/systems/account_session_service.gd")
const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")

var server_listener: RefCounted
var server_world: RefCounted
var database_connection: RefCounted
var crypto_pool: RefCounted = null
var character_service: RefCounted
var account_service: RefCounted
var game_data_registry: Dictionary = {}
var _character_ids: Dictionary = {}
var _autosave_accumulator: float = 0.0
var _autosave_interval_seconds: float = 30.0


func _ready() -> void:
	var display_server_name: String = DisplayServer.get_name().to_lower()
	if display_server_name != "headless":
		push_error("Server must be launched with --headless")
		get_tree().quit(2)
		return

	# The arithmetic of the handshake runs in the native module of the
	# project when it is there, and in the GDScript of the project
	# otherwise. The module is loaded here, in the thread of the server,
	# before the pool of the threads of the handshake starts.
	var crypto_backend: Dictionary = CryptoBackendType.prepare()
	if crypto_backend.is_empty():
		get_tree().quit(2)
		return

	var simulation_config: Dictionary = SimulationConfigType.load_config()
	if simulation_config.is_empty():
		get_tree().quit(2)
		return

	game_data_registry = GameDataRegistryType.load_all()
	if game_data_registry.is_empty():
		get_tree().quit(2)
		return

	# The storage decides where the characters live. Without PostgreSQL the
	# server falls back to the in-memory repository, so it starts on a machine
	# that has no database.
	var storage_result: Dictionary = CharacterStorageType.new().open(
		CharacterStorageType.resolve_mode(),
	)
	if not bool(storage_result.get("ok", false)):
		PROJECT_LOGGER.log_error(
			"Server database initialization failed: %s"
			% str(storage_result.get("error", "Unknown database error.")),
		)
		get_tree().quit(2)
		return
	database_connection = storage_result.get("connection", null)

	PROJECT_LOGGER.log_info("Server bootstrap initialized")
	server_listener = load("res://server/net/server_listener.gd").new()
	server_world = load("res://server/world/server_world.gd").new(
		simulation_config,
		game_data_registry,
	)
	# The accounts of the characters live next to the characters, so the
	# server can check the password of a character in both modes.
	character_service = CharacterSessionServiceType.from_repository(
		storage_result["repository"],
		str((simulation_config["zone_ids"] as Array)[0]),
		str(simulation_config.get("player_class_id", "warrior")),
		Vector3.ZERO,
		int(simulation_config.get("starting_gold", 0)),
		storage_result.get("account_repository", null),
	)
	_autosave_interval_seconds = float(
		simulation_config.get("character_autosave_interval_seconds", 30.0)
	)
	server_listener.set_character_service(character_service)
	# The logins of the players own the characters they may open, so the
	# screen of the client can ask the server for the characters of a login.
	account_service = AccountSessionServiceType.new(
		storage_result.get("login_repository", null),
		character_service,
	)
	server_listener.set_account_service(account_service)
	# The pool of the threads does the heavy arithmetic of the handshake, so
	# the main thread of the server keeps reading the packets of the clients.
	crypto_pool = load("res://server/net/crypto_worker_pool.gd").new()
	server_listener.set_crypto_pool(crypto_pool)
	server_listener.player_authorized.connect(_on_player_authorized)
	server_listener.player_named.connect(_on_player_named)
	server_listener.player_disconnected.connect(_on_player_disconnected)
	server_listener.movement_intent.connect(_on_movement_intent)
	server_listener.zone_transfer_requested.connect(_on_zone_transfer_requested)
	server_listener.ability_cast_requested.connect(_on_ability_cast_requested)
	server_listener.loot_pickup_requested.connect(_on_loot_pickup_requested)
	server_listener.equip_item_requested.connect(_on_equip_item_requested)
	server_listener.unequip_item_requested.connect(_on_unequip_item_requested)
	server_listener.use_item_requested.connect(_on_use_item_requested)
	server_listener.npc_interact_requested.connect(_on_npc_interact_requested)
	server_listener.trade_requested.connect(_on_trade_requested)
	server_listener.chat_requested.connect(_on_chat_requested)
	server_listener.party_requested.connect(_on_party_requested)
	# The listener takes the port of the command line or of the environment, so
	# a second server can run next to the first one.
	var server_port: int = ConnectionOptionsType.resolve_port(
		ProtocolConstantsType.SERVER_PORT,
	)
	if not server_listener.start(server_port):
		get_tree().quit(2)


func _exit_tree() -> void:
	_save_all_characters()
	if crypto_pool != null:
		# The threads of the pool are joined before the server leaves, so no
		# thread of the pool runs while the server is gone.
		crypto_pool.call("shutdown")
		crypto_pool = null
	if database_connection != null:
		database_connection.call("close_connection")
		database_connection = null


func _process(delta: float) -> void:
	if server_listener != null:
		server_listener.poll()
	if server_world != null and server_world.advance(delta):
		server_listener.broadcast_world_snapshots(server_world.create_snapshots())
	_autosave_accumulator += delta
	if _autosave_accumulator >= _autosave_interval_seconds:
		_autosave_accumulator = 0.0
		_save_all_characters()


func _on_movement_intent(peer_id: int, input_direction: Vector2) -> void:
	if not server_world.set_input_direction(peer_id, input_direction):
		push_warning("Rejected movement intent outside configured limits from peer %d" % peer_id)


func _on_zone_transfer_requested(peer_id: int, zone_id: String) -> void:
	var accepted: bool = server_world.move_player_to_zone(peer_id, zone_id)
	var reason: String = "" if accepted else "unknown_zone"
	PROJECT_LOGGER.log_info(
		"Peer %d moved to the zone %s (accepted: %s)"
		% [peer_id, zone_id, str(accepted)]
	)
	server_listener.send_zone_transfer_result(peer_id, zone_id, accepted, reason)
	if not accepted:
		push_warning("Rejected transfer for peer %d to unknown zone %s" % [peer_id, zone_id])


func _on_ability_cast_requested(peer_id: int, ability_id: String, target_mob_id: String) -> void:
	var result: Dictionary = server_world.cast_ability(peer_id, ability_id, target_mob_id)
	server_listener.send_ability_cast_result(peer_id, result)


func _on_loot_pickup_requested(peer_id: int, drop_id: int) -> void:
	var result: Dictionary = server_world.pickup_loot(peer_id, drop_id)
	server_listener.send_loot_pickup_result(peer_id, result)


func _on_equip_item_requested(peer_id: int, item_id: String) -> void:
	var result: Dictionary = server_world.equip_item(peer_id, item_id)
	server_listener.send_equipment_result(peer_id, "equip", result)


func _on_unequip_item_requested(peer_id: int, slot_id: String) -> void:
	var result: Dictionary = server_world.unequip_item(peer_id, slot_id)
	server_listener.send_equipment_result(peer_id, "unequip", result)


func _on_use_item_requested(peer_id: int, item_id: String) -> void:
	var result: Dictionary = server_world.use_item(peer_id, item_id)
	server_listener.send_item_use_result(peer_id, result)


func _on_npc_interact_requested(
	peer_id: int,
	npc_id: String,
	action: String,
	quest_id: String,
) -> void:
	var result: Dictionary = server_world.interact_npc(peer_id, npc_id, action, quest_id)
	server_listener.send_npc_interact_result(peer_id, result)


func _on_trade_requested(
	peer_id: int,
	npc_id: String,
	action: String,
	item_id: String,
	quantity: int,
) -> void:
	var result: Dictionary = server_world.trade(
		peer_id,
		npc_id,
		action,
		item_id,
		quantity,
	)
	server_listener.send_trade_result(peer_id, result)


func _on_player_named(peer_id: int, player_name: String) -> void:
	server_world.set_player_name(peer_id, player_name)


## Adds a player whose identity the server has resolved.
##
## The stored progress of the character is restored, so the player continues
## where the last session ended.
func _on_player_authorized(
	peer_id: int,
	character_id: String,
	restored_state: Dictionary,
) -> void:
	if not server_world.add_player_with_restored_state(peer_id, restored_state):
		push_error(
			"Could not restore the character %s for peer %d" % [character_id, peer_id]
		)
		server_world.add_player(peer_id)
	_character_ids[peer_id] = character_id
	_send_system_message("chat_system_player_joined", peer_id)


func _on_player_disconnected(peer_id: int) -> void:
	# The peer that left the zone is no longer a valid recipient.
	PROJECT_LOGGER.log_info("Peer %d left the server" % peer_id)
	_save_character(peer_id)
	_character_ids.erase(peer_id)
	_send_system_message("chat_system_player_left", peer_id, peer_id)
	server_world.remove_player(peer_id)


## Saves the progress of every character of an open session.
func _save_all_characters() -> void:
	for peer_id: Variant in _character_ids:
		_save_character(int(peer_id))


## Saves the progress of a single character.
func _save_character(peer_id: int) -> void:
	if not _character_ids.has(peer_id) or character_service == null:
		return
	var character_id: String = str(_character_ids[peer_id])
	var state: Dictionary = server_world.export_player_state(peer_id)
	if state.is_empty():
		return
	var save_result: Dictionary = character_service.call(
		"save_state",
		character_id,
		state,
	)
	if not bool(save_result.get("ok", false)):
		push_error(
			"Could not save the character %s: %s"
			% [character_id, str(save_result.get("error", "Unknown database error."))]
		)


## Sends a system message to every player of the zone of the peer.
func _send_system_message(
	system_key: String,
	peer_id: int,
	exclude_peer_id: int = -1,
) -> void:
	var system_message: Dictionary = server_world.build_system_message(system_key, peer_id)
	for recipient_id: int in system_message["recipients"]:
		if recipient_id == exclude_peer_id:
			continue
		server_listener.send_chat_message(recipient_id, system_message["message"])


func _on_chat_requested(peer_id: int, channel: String, text: String) -> void:
	var result: Dictionary = server_world.chat(peer_id, channel, text)
	if not bool(result["accepted"]):
		server_listener.send_chat_message(peer_id, {
			"channel": "system",
			"sender_peer_id": 0,
			"sender_name": "",
			"text": "",
			"system_key": "",
			"reason": str(result["reason"]),
		})
		return
	var message: Dictionary = result["message"]
	for recipient_id: int in result["recipients"]:
		server_listener.send_chat_message(recipient_id, message)


func _on_party_requested(
	peer_id: int,
	action: String,
	target_peer_id: int,
) -> void:
	var result: Dictionary = server_world.party_request(
		peer_id,
		action,
		target_peer_id,
	)
	server_listener.send_party_result(peer_id, result)
	for notification: Dictionary in result["notifications"]:
		server_listener.send_party_result(int(notification["peer_id"]), notification["result"])
	for chat_message: Dictionary in result["chat_messages"]:
		for recipient_id: int in chat_message["recipients"]:
			server_listener.send_chat_message(recipient_id, chat_message["message"])
