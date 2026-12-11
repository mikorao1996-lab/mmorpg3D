class_name ClientNet
extends Node

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")
const ServerIdentityType: GDScript = preload("res://shared/protocol/server_identity.gd")
const CharacterIdentityType: GDScript = preload("res://client/scripts/character_identity.gd")

const MAX_IDENTITY_RECOVERIES: int = 1
## The reason of a refusal that means the character belongs to another
## session.
##
## The server holds the session of a character until it notices the loss of
## the connection of the old client, so the refusal is a matter of time.
const REASON_CHARACTER_IN_USE: String = "character_in_use"
## The time the client waits before it repeats a refused handshake.
const HANDSHAKE_RETRY_INTERVAL_SECONDS: float = 0.5
## The time the client keeps repeating a refused handshake.
const HANDSHAKE_RETRY_TIMEOUT_SECONDS: float = 30.0
## The number of frames a connection lives after the client said goodbye.
##
## The goodbye of the client is reliable, so it reaches the server only
## after the round trip of the acknowledgement. The connection lives a few
## frames, so the goodbye reaches the server before the connection closes.
const CLOSING_FRAMES: int = 12

signal connected()
signal disconnected()
signal hello_accepted(protocol: int, player_id: int)
signal hello_rejected(reason: String)
signal world_snapshot(snapshot: Dictionary)
signal zone_transfer_completed(zone_id: String, accepted: bool, reason: String)
signal ability_cast_completed(
	accepted: bool,
	reason: String,
	mob_id: String,
	health: float,
	max_health: float,
)
signal loot_pickup_completed(accepted: bool, reason: String, item_id: String)
signal equipment_action_completed(
	operation: String,
	accepted: bool,
	reason: String,
	item_id: String,
	slot_id: String,
)
signal item_use_completed(
	accepted: bool,
	reason: String,
	item_id: String,
	health: float,
	max_health: float,
	resource: float,
	max_resource: float,
)
signal npc_interaction_completed(
	accepted: bool,
	reason: String,
	action: String,
	npc_id: String,
	npc_name_key: String,
	dialogue_key: String,
	quests: Array,
	quest_id: String,
	reward_experience: int,
	reward_gold: int,
	reward_item_ids: Array,
	vendor_items: Array,
)
signal trade_completed(
	accepted: bool,
	reason: String,
	action: String,
	npc_id: String,
	item_id: String,
	quantity: int,
	price: int,
	gold: int,
)
signal chat_message_received(
	channel: String,
	sender_peer_id: int,
	sender_name: String,
	text: String,
	system_key: String,
	reason: String,
)
signal party_result_received(
	accepted: bool,
	reason: String,
	action: String,
	party_id: int,
	leader_peer_id: int,
	members: Array,
	inviter_peer_id: int,
	inviter_name: String,
)
signal password_change_completed(accepted: bool, reason: String)
## The protected channel of the connection is open.
##
## The signal tells the client that the credentials of the player may travel
## now: every message after it is protected by the channel of the server.
signal channel_ready()
## The server answered the registration of a login.
signal account_register_result(accepted: bool, reason: String, login: String)
## The server answered a login.
##
## The list carries the characters of the login: every entry holds the
## identifier, the name, the level, and the zone of a character.
signal account_login_result(
	accepted: bool,
	reason: String,
	login: String,
	characters: Array,
)
## The server answered the choice of a character.
signal character_select_result(
	accepted: bool,
	reason: String,
	character_id: String,
	character_token: String,
	character_name: String,
)
## The server answered the creation of a character.
signal character_create_result(
	accepted: bool,
	reason: String,
	character_id: String,
	character_token: String,
	character_name: String,
)

var peer: ENetMultiplayerPeer
var is_connected: bool = false
var player_name: String = ""
var identity_path: String = CharacterIdentityType.DEFAULT_PATH
var character_identity: RefCounted = null
var _transport_connected: bool = false
var _hello_sent: bool = false
var _server_address: String = ""
var _server_port: int = ProtocolConstantsType.SERVER_PORT
var _identity_recoveries: int = 0
var _sequence: int = 0
var _keepalive_accumulator: float = 0.0
## The state of the protected channel of the connection.
##
## The channel is empty until the client proved that it knows the key
## exchange of the connection, and every packet after that travels
## inside the channel.
var _channel_state: Dictionary = {}
var _channel_ready: bool = false
var _client_key_pair: Dictionary = {}
var _key_exchange_sent: bool = false
var _password_setup_sent: bool = false
## The fingerprint of the server the client expects.
##
## The value is empty for the pinned identity of the build. A test can
## replace it to check that a client refuses another server.
var _expected_fingerprint: PackedByteArray = PackedByteArray()
## Reports whether the client opens a session of the world on its own.
##
## The client sends the handshake of the world as soon as the protected
## channel is open. A client that starts with the screen of the login turns
## this off, so the credentials of the player travel in the messages of the
## account instead.
var auto_hello: bool = true
## Reports whether the client waits for the answer of the server that opens
## a character.
##
## The server puts the player into the world before it answers, so the first
## snapshot of the world can arrive before the answer. The flag keeps that
## snapshot instead of throwing it away.
var _world_entry_pending: bool = false
## The moment the client repeats the handshake of the world.
var _retry_at_ms: int = 0
## The moment the client started to repeat a refused handshake.
var _retry_started_at_ms: int = 0
## The kind of the handshake the client repeats.
var _retry_kind: String = ""
## The payload of the handshake the client repeats.
var _retry_payload: Dictionary = {}
## The peer of a connection that said goodbye and is closing.
var _closing_peer: ENetMultiplayerPeer = null
## The number of frames the closing connection still has to live.
var _closing_frames: int = 0


func connect_to_server(address: String, port: int = ProtocolConstantsType.SERVER_PORT) -> Error:
	_server_address = address
	_server_port = port
	# A new connection starts a new session, so the state of the old one is
	# forgotten. The client then opens the channel and sends the handshake
	# again, even when the old connection died in the middle of a session.
	reset_session()
	peer = ENetMultiplayerPeer.new()
	var error: Error = peer.create_client(address, port, 2)
	if error != OK:
		push_error("Failed to create ENet client")
		return error
	var server_peer: ENetPacketPeer = peer.get_peer(1)
	if server_peer == null:
		push_error("ENet client did not create its server peer")
		peer.close()
		return ERR_UNCONFIGURED
	server_peer.set_timeout(3000, 5000, 10000)
	return OK


## Closes the connection to the server.
##
## The peer is released, so the client stops polling a closed connection.
func disconnect_from_server() -> void:
	if peer != null:
		_send_logout()
		# The goodbye of the client is reliable, and a reliable packet
		# reaches the server only after the round trip of the
		# acknowledgement. The connection lives a few frames, so the
		# goodbye reaches the server before the connection closes.
		_closing_peer = peer
		_closing_frames = CLOSING_FRAMES
		peer = null
	reset_session()


## Polls the connection that said goodbye and is closing.
##
## The goodbye of the client is reliable, so it needs the round trip of the
## acknowledgement of the server. The connection lives a few frames, so the
## goodbye reaches the server before the connection closes.
func _poll_closing_peer() -> void:
	if _closing_peer == null:
		return
	_closing_frames -= 1
	_closing_peer.poll()
	if _closing_frames > 0:
		return
	_closing_peer.close()
	_closing_peer = null


## Says goodbye to the server.
##
## The server stores the progress of the character at once, so the client
## does not wait for the timeout of the transport when it leaves. The
## goodbye is a courtesy: a client that does not say goodbye is released
## by the server when it stops talking.
func _send_logout() -> void:
	if not _channel_ready:
		return
	var error: Error = send_packet(ProtocolConstantsType.OPCODE_LOGOUT, {}, false)
	if error != OK:
		push_warning("Could not say goodbye to the server: %s" % error)


## Forgets the state of the session of the client.
##
## The flags of the handshake belong to one session, so a new connection has
## to start from scratch: the client opens the protected channel again and
## sends its handshake again.
func reset_session() -> void:
	is_connected = false
	_transport_connected = false
	_hello_sent = false
	_key_exchange_sent = false
	_channel_ready = false
	_channel_state = {}
	_retry_at_ms = 0
	_retry_started_at_ms = 0
	_retry_kind = ""
	_retry_payload = {}


func _process(delta: float) -> void:
	_poll_closing_peer()
	if peer == null:
		return
	peer.poll()
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_transport_connected = true
		if not _key_exchange_sent:
			# The handshake of the session starts with the key exchange, so
			# the credentials of the client travel inside the channel.
			var exchange_error: Error = send_key_exchange()
			if exchange_error != OK:
				push_error("Failed to send key exchange packet: %s" % exchange_error)
			else:
				_key_exchange_sent = true
	elif _transport_connected and peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_transport_connected = false
		is_connected = false
		disconnected.emit()

	_send_keepalive_if_due(delta)
	_process_retry()

	# The peer can be closed while a packet is read, for example when the
	# client refuses the server, so the loop watches the peer.
	while peer != null and peer.get_available_packet_count() > 0:
		var channel: int = peer.get_packet_channel()
		var packet: PackedByteArray = peer.get_packet()
		handle_packet(channel, packet)


func handle_packet(channel: int, packet: PackedByteArray) -> void:
	if channel != ProtocolConstantsType.EVENT_CHANNEL \
			and channel != ProtocolConstantsType.SNAPSHOT_CHANNEL:
		push_warning("Rejected packet on unsupported channel")
		return
	var envelope: Dictionary = {}
	if _channel_ready:
		envelope = SecureChannelType.unwrap_secure(packet, _channel_state)
		if envelope.is_empty():
			# The packet was changed on the way, or it was captured earlier.
			return
	else:
		envelope = PacketCodecType.decode(packet)
		if envelope.is_empty():
			return

	var opcode: int = envelope["opcode"]
	var payload: Dictionary = envelope["payload"]
	if opcode == ProtocolConstantsType.OPCODE_KEY_EXCHANGE_RESULT:
		_handle_key_exchange_result(payload)
		return
	if not _channel_ready:
		# Before the channel is open, the client only understands the
		# rejection of the server.
		if opcode == ProtocolConstantsType.OPCODE_HELLO_REJECTED:
			hello_rejected.emit(str(payload.get("reason", "unknown")))
		return
	if channel == ProtocolConstantsType.SNAPSHOT_CHANNEL:
		if (
			not (is_connected or _world_entry_pending)
			or opcode != ProtocolConstantsType.OPCODE_WORLD_SNAPSHOT
		):
			push_warning("Rejected unexpected snapshot packet")
			return
		world_snapshot.emit(payload)
		return

	match opcode:
		ProtocolConstantsType.OPCODE_HELLO_ACCEPTED:
			var protocol_value: Variant = payload.get("protocol", -1)
			var player_id_value: Variant = payload.get("player_id", -1)
			if protocol_value is not int or player_id_value is not int:
				push_warning("Rejected malformed hello response")
				return
			if protocol_value != ProtocolConstantsType.PROTOCOL_VERSION:
				hello_rejected.emit("protocol_mismatch")
				return
			_store_issued_identity(payload)
			if bool(payload.get("password_setup_required", false)) \
					and not _password_setup_sent:
				# The character has no password yet. The client makes one and
				# sends the handshake again, so every character owns a password
				# and the server can ask for it on the next login.
				_password_setup_sent = true
				var identity: RefCounted = _ensure_identity()
				if str(identity.get("password")).is_empty():
					identity.call("set_password", _generate_password())
				var setup_error: Error = send_hello()
				if setup_error != OK:
					push_error("Failed to send the hello with the password: %s" % setup_error)
				return
			is_connected = true
			connected.emit()
			hello_accepted.emit(protocol_value, player_id_value)
		ProtocolConstantsType.OPCODE_HELLO_REJECTED:
			var rejection_reason: String = str(payload.get("reason", "unknown"))
			if rejection_reason == "unknown_character":
				_recover_from_unknown_character()
				return
			if rejection_reason == REASON_CHARACTER_IN_USE:
				# The server still holds the session of the character, so it
				# refuses the handshake. The client repeats it until the server
				# notices the loss of the old connection.
				_schedule_retry("hello")
			hello_rejected.emit(rejection_reason)
		ProtocolConstantsType.OPCODE_ZONE_TRANSFER_RESULT:
			var zone_id_value: Variant = payload.get("zone_id", null)
			var accepted_value: Variant = payload.get("accepted", null)
			var reason_value: Variant = payload.get("reason", "")
			if (
				zone_id_value is not String
				or accepted_value is not bool
				or reason_value is not String
			):
				push_warning("Rejected malformed zone transfer result")
				return
			zone_transfer_completed.emit(zone_id_value, accepted_value, reason_value)
		ProtocolConstantsType.OPCODE_ABILITY_CAST_RESULT:
			var accepted_value: Variant = payload.get("accepted", null)
			var reason_value: Variant = payload.get("reason", null)
			var mob_id_value: Variant = payload.get("mob_id", null)
			var health_value: Variant = payload.get("health", null)
			var max_health_value: Variant = payload.get("max_health", null)
			if (
				accepted_value is not bool
				or reason_value is not String
				or mob_id_value is not String
				or not _is_number(health_value)
				or not _is_number(max_health_value)
			):
				push_warning("Rejected malformed ability cast result")
				return
			ability_cast_completed.emit(
				accepted_value,
				reason_value,
				mob_id_value,
				float(health_value),
				float(max_health_value),
			)
		ProtocolConstantsType.OPCODE_LOOT_PICKUP_RESULT:
			var accepted_value: Variant = payload.get("accepted", null)
			var reason_value: Variant = payload.get("reason", null)
			var item_id_value: Variant = payload.get("item_id", null)
			if (
				accepted_value is not bool
				or reason_value is not String
				or item_id_value is not String
			):
				push_warning("Rejected malformed loot pickup result")
				return
			loot_pickup_completed.emit(accepted_value, reason_value, item_id_value)
		ProtocolConstantsType.OPCODE_EQUIPMENT_RESULT:
			var operation_value: Variant = payload.get("operation", null)
			var accepted_value: Variant = payload.get("accepted", null)
			var reason_value: Variant = payload.get("reason", null)
			var item_id_value: Variant = payload.get("item_id", null)
			var slot_id_value: Variant = payload.get("slot_id", null)
			if (
				operation_value is not String
				or not ["equip", "unequip"].has(operation_value)
				or accepted_value is not bool
				or reason_value is not String
				or item_id_value is not String
				or slot_id_value is not String
			):
				push_warning("Rejected malformed equipment result")
				return
			equipment_action_completed.emit(
				operation_value,
				accepted_value,
				reason_value,
				item_id_value,
				slot_id_value,
			)
		ProtocolConstantsType.OPCODE_KEEPALIVE_ACK:
			pass
		ProtocolConstantsType.OPCODE_PING:
			# The server asks whether this client is still there, so the
			# client answers at once. The answer tells the server that the
			# session is alive, so the server keeps the character of the
			# client instead of releasing it.
			send_packet(
				ProtocolConstantsType.OPCODE_PONG,
				{"nonce": str(payload.get("nonce", ""))},
			)
		ProtocolConstantsType.OPCODE_ITEM_USE_RESULT:
			var accepted_value: Variant = payload.get("accepted", null)
			var reason_value: Variant = payload.get("reason", null)
			var item_id_value: Variant = payload.get("item_id", null)
			var health_value: Variant = payload.get("health", null)
			var max_health_value: Variant = payload.get("max_health", null)
			var resource_value: Variant = payload.get("resource", null)
			var max_resource_value: Variant = payload.get("max_resource", null)
			if (
				accepted_value is not bool
				or reason_value is not String
				or item_id_value is not String
				or not _is_number(health_value)
				or not _is_number(max_health_value)
				or not _is_number(resource_value)
				or not _is_number(max_resource_value)
			):
				push_warning("Rejected malformed item use result")
				return
			item_use_completed.emit(
				accepted_value,
				reason_value,
				item_id_value,
				float(health_value),
				float(max_health_value),
				float(resource_value),
				float(max_resource_value),
			)
		ProtocolConstantsType.OPCODE_NPC_INTERACT_RESULT:
			var interact_accepted: Variant = payload.get("accepted", null)
			var interact_reason: Variant = payload.get("reason", null)
			var interact_action: Variant = payload.get("action", null)
			var interact_npc_id: Variant = payload.get("npc_id", null)
			var interact_name_key: Variant = payload.get("npc_name_key", null)
			var interact_dialogue_key: Variant = payload.get("dialogue_key", null)
			var interact_quests: Variant = payload.get("quests", null)
			var interact_quest_id: Variant = payload.get("quest_id", null)
			var interact_reward_experience: Variant = payload.get("reward_experience", null)
			var interact_reward_gold: Variant = payload.get("reward_gold", null)
			var interact_reward_items: Variant = payload.get("reward_item_ids", null)
			var interact_vendor_items: Variant = payload.get("vendor_items", null)
			if (
				interact_accepted is not bool
				or interact_reason is not String
				or interact_action is not String
				or interact_npc_id is not String
				or interact_name_key is not String
				or interact_dialogue_key is not String
				or not interact_quests is Array
				or interact_quest_id is not String
				or not _is_number(interact_reward_experience)
				or not _is_number(interact_reward_gold)
				or not interact_reward_items is Array
				or not interact_vendor_items is Array
			):
				push_warning("Rejected malformed NPC interaction result")
				return
			npc_interaction_completed.emit(
				interact_accepted,
				interact_reason,
				interact_action,
				interact_npc_id,
				interact_name_key,
				interact_dialogue_key,
				interact_quests,
				interact_quest_id,
				int(interact_reward_experience),
				int(interact_reward_gold),
				interact_reward_items,
				interact_vendor_items,
			)
		ProtocolConstantsType.OPCODE_TRADE_RESULT:
			var trade_accepted: Variant = payload.get("accepted", null)
			var trade_reason: Variant = payload.get("reason", null)
			var trade_action: Variant = payload.get("action", null)
			var trade_npc_id: Variant = payload.get("npc_id", null)
			var trade_item_id: Variant = payload.get("item_id", null)
			var trade_quantity: Variant = payload.get("quantity", null)
			var trade_price: Variant = payload.get("price", null)
			var trade_gold: Variant = payload.get("gold", null)
			if (
				trade_accepted is not bool
				or trade_reason is not String
				or trade_action is not String
				or trade_npc_id is not String
				or trade_item_id is not String
				or not trade_quantity is int
				or not trade_price is int
				or not trade_gold is int
			):
				push_warning("Rejected malformed trade result")
				return
			trade_completed.emit(
				trade_accepted,
				trade_reason,
				trade_action,
				trade_npc_id,
				trade_item_id,
				trade_quantity,
				trade_price,
				trade_gold,
			)
		ProtocolConstantsType.OPCODE_CHAT_MESSAGE:
			var chat_channel: Variant = payload.get("channel", null)
			var chat_sender_peer_id: Variant = payload.get("sender_peer_id", null)
			var chat_sender_name: Variant = payload.get("sender_name", null)
			var chat_text: Variant = payload.get("text", null)
			var chat_system_key: Variant = payload.get("system_key", null)
			var chat_reason: Variant = payload.get("reason", null)
			if (
				chat_channel is not String
				or not chat_sender_peer_id is int
				or chat_sender_name is not String
				or chat_text is not String
				or chat_system_key is not String
				or chat_reason is not String
			):
				push_warning("Rejected malformed chat message")
				return
			chat_message_received.emit(
				chat_channel,
				chat_sender_peer_id,
				chat_sender_name,
				chat_text,
				chat_system_key,
				chat_reason,
			)
		ProtocolConstantsType.OPCODE_PASSWORD_CHANGE_RESULT:
			var change_accepted: Variant = payload.get("accepted", null)
			var change_reason: Variant = payload.get("reason", null)
			if not change_accepted is bool or not change_reason is String:
				push_warning("Rejected malformed password change result")
				return
			password_change_completed.emit(change_accepted, change_reason)
		ProtocolConstantsType.OPCODE_PARTY_RESULT:
			var party_accepted: Variant = payload.get("accepted", null)
			var party_reason: Variant = payload.get("reason", null)
			var party_action: Variant = payload.get("action", null)
			var party_id: Variant = payload.get("party_id", null)
			var party_leader_peer_id: Variant = payload.get("leader_peer_id", null)
			var party_members: Variant = payload.get("members", null)
			var party_inviter_peer_id: Variant = payload.get("inviter_peer_id", null)
			var party_inviter_name: Variant = payload.get("inviter_name", null)
			if (
				party_accepted is not bool
				or party_reason is not String
				or party_action is not String
				or not party_id is int
				or not party_leader_peer_id is int
				or not party_members is Array
				or not party_inviter_peer_id is int
				or party_inviter_name is not String
			):
				push_warning("Rejected malformed party result")
				return
			party_result_received.emit(
				party_accepted,
				party_reason,
				party_action,
				party_id,
				party_leader_peer_id,
				party_members,
				party_inviter_peer_id,
				party_inviter_name,
			)
		ProtocolConstantsType.OPCODE_ACCOUNT_REGISTER_RESULT:
			var accepted_value: Variant = payload.get("accepted", false)
			var reason_value: Variant = payload.get("reason", "")
			var login_value: Variant = payload.get("login", "")
			if (
				not accepted_value is bool
				or not reason_value is String
				or not login_value is String
			):
				push_warning("Rejected malformed registration result")
				return
			account_register_result.emit(
				accepted_value,
				reason_value,
				login_value,
			)
		ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN_RESULT:
			var accepted_value: Variant = payload.get("accepted", false)
			var reason_value: Variant = payload.get("reason", "")
			var login_value: Variant = payload.get("login", "")
			var characters_value: Variant = payload.get("characters", [])
			if (
				not accepted_value is bool
				or not reason_value is String
				or not login_value is String
				or not characters_value is Array
			):
				push_warning("Rejected malformed login result")
				return
			account_login_result.emit(
				accepted_value,
				reason_value,
				login_value,
				characters_value,
			)
		ProtocolConstantsType.OPCODE_CHARACTER_SELECT_RESULT:
			var accepted_value: Variant = payload.get("accepted", false)
			var reason_value: Variant = payload.get("reason", "")
			var character_id_value: Variant = payload.get("character_id", "")
			var character_token_value: Variant = payload.get("character_token", "")
			var character_name_value: Variant = payload.get("character_name", "")
			if (
				not accepted_value is bool
				or not reason_value is String
				or not character_id_value is String
				or not character_token_value is String
				or not character_name_value is String
			):
				push_warning("Rejected malformed character selection result")
				return
			_world_entry_pending = false
			if (
				not bool(accepted_value)
				and str(reason_value) == REASON_CHARACTER_IN_USE
			):
				# The character belongs to the session of another client, so the
				# client repeats the choice until the old session is gone.
				_schedule_retry("character_select", {
					"character_id": character_id_value,
					"character_token": character_token_value,
				})
			character_select_result.emit(
				accepted_value,
				reason_value,
				character_id_value,
				character_token_value,
				character_name_value,
			)
			if bool(accepted_value):
				_open_world_session(payload)
		ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT:
			var accepted_value: Variant = payload.get("accepted", false)
			var reason_value: Variant = payload.get("reason", "")
			var character_id_value: Variant = payload.get("character_id", "")
			var character_token_value: Variant = payload.get("character_token", "")
			var character_name_value: Variant = payload.get("character_name", "")
			if (
				not accepted_value is bool
				or not reason_value is String
				or not character_id_value is String
				or not character_token_value is String
				or not character_name_value is String
			):
				push_warning("Rejected malformed character creation result")
				return
			_world_entry_pending = false
			character_create_result.emit(
				accepted_value,
				reason_value,
				character_id_value,
				character_token_value,
				character_name_value,
			)
			if bool(accepted_value):
				_open_world_session(payload)


## Repeats a handshake the server refused because the character belongs
## to another session.
##
## The server keeps the session of a character until it notices the loss of
## the connection of the old client, and that takes a few seconds. The client
## waits for that moment and repeats its handshake, so a player that comes
## back after a broken connection enters the world instead of losing the
## character.
func _schedule_retry(kind: String, payload: Dictionary = {}) -> void:
	if _retry_started_at_ms == 0:
		_retry_started_at_ms = Time.get_ticks_msec()
	if (
		float(Time.get_ticks_msec() - _retry_started_at_ms) / 1000.0
		> HANDSHAKE_RETRY_TIMEOUT_SECONDS
	):
		return
	_retry_kind = kind
	_retry_payload = payload
	_retry_at_ms = Time.get_ticks_msec() + int(HANDSHAKE_RETRY_INTERVAL_SECONDS * 1000.0)


## Sends the handshake again when the time of the retry has come.
func _process_retry() -> void:
	if _retry_at_ms == 0:
		return
	if Time.get_ticks_msec() < _retry_at_ms:
		return
	_retry_at_ms = 0
	if peer == null:
		return
	var error: Error = ERR_UNCONFIGURED
	if _retry_kind == "hello":
		error = send_hello()
	elif _retry_kind == "character_select":
		error = send_packet(
			ProtocolConstantsType.OPCODE_CHARACTER_SELECT,
			_retry_payload,
		)
	if error != OK:
		push_warning("Failed to repeat the handshake: %s" % error)


## Sends the handshake to the server.
##
## The handshake carries the identity of the character and the password of
## the account, so the server can find the stored progress of this client
## and can check the password. It travels inside the protected channel.
func send_hello() -> Error:
	if player_name.strip_edges().is_empty():
		player_name = "Traveler-%d" % (randi() % 900 + 100)
	var identity: RefCounted = _ensure_identity()
	if str(identity.get("password")).is_empty():
		# A character without a password gets one before the first
		# handshake, so the server can store it with the account.
		identity.call("set_password", _generate_password())
	return send_packet(ProtocolConstantsType.OPCODE_HELLO, {
		"protocol": ProtocolConstantsType.PROTOCOL_VERSION,
		"name": player_name,
		"character_id": str(identity.get("character_id")),
		"character_token": str(identity.get("character_token")),
		"password": str(identity.get("password")),
	})


## Sends the key exchange to the server.
##
## The message carries the public key of the client and travels in the
## clear: it is the only part of the handshake that an attacker can read,
## and it holds no secret of the channel.
func send_key_exchange() -> Error:
	_client_key_pair = SecureChannelType.generate_key_pair()
	return send_packet(
		ProtocolConstantsType.OPCODE_KEY_EXCHANGE,
		SecureChannelType.build_key_exchange(_client_key_pair["public_key"]),
	)


## Handles the answer of the server to the key exchange.
##
## The client checks the fingerprint of the long term key of the server
## against the pinned one, and it derives the keys of the channel with the
## pinned key. A server with another key is refused, so the client never
## sends its credentials to a server it does not know.
func _handle_key_exchange_result(payload: Dictionary) -> void:
	var ephemeral_public_value: Variant = payload.get("server_ephemeral_public_key")
	var static_public_value: Variant = payload.get("server_static_public_key")
	var challenge_value: Variant = payload.get("server_challenge")
	if not ephemeral_public_value is PackedByteArray \
			or not static_public_value is PackedByteArray \
			or not challenge_value is PackedByteArray:
		push_warning("Rejected malformed key exchange answer")
		hello_rejected.emit("invalid_key_exchange")
		_disconnect_after_rejection()
		return

	var identity: Dictionary = ServerIdentityType.load_identity()
	if identity.is_empty():
		push_warning("The pinned identity of the server is missing")
		hello_rejected.emit("server_identity_missing")
		_disconnect_after_rejection()
		return
	var pinned_public_key: PackedByteArray = identity["server_public_key"]
	var expected_fingerprint: PackedByteArray = identity["fingerprint"]
	if _expected_fingerprint.size() == SecureChannelType.KEY_SIZE:
		# A test of a wrong pin replaces the fingerprint of the identity.
		expected_fingerprint = _expected_fingerprint
	if not ServerIdentityType.matches_pin(static_public_value, expected_fingerprint):
		push_warning("The server does not have the pinned identity")
		hello_rejected.emit("server_identity_mismatch")
		_disconnect_after_rejection()
		return

	var keys: Dictionary = SecureChannelType.derive_client_keys(
		_client_key_pair["private_key"],
		ephemeral_public_value,
		pinned_public_key,
		challenge_value,
	)
	if keys.is_empty():
		hello_rejected.emit("key_exchange_failed")
		_disconnect_after_rejection()
		return

	_channel_state = SecureChannelType.new_channel(keys["enc_key"], keys["mac_key"])
	_channel_ready = true
	if not auto_hello:
		# The client drives the login itself, so the screen of the login can
		# ask for the credentials now.
		channel_ready.emit()
		return
	var hello_error: Error = send_hello()
	if hello_error != OK:
		push_error("Failed to send the hello packet: %s" % hello_error)


## Expects another fingerprint of the server.
##
## The value replaces the pinned fingerprint of the build, so a test can
## check that a client refuses a server with another identity.
func set_expected_server_fingerprint(fingerprint: PackedByteArray) -> void:
	_expected_fingerprint = fingerprint.duplicate()


## Closes the connection after the server was refused.
func _disconnect_after_rejection() -> void:
	if peer != null:
		peer.close()
	peer = null
	is_connected = false
	_transport_connected = false
	_channel_ready = false


## Makes a password for a character that has none.
func _generate_password() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


## Returns the identity of the character of this client.
func _ensure_identity() -> RefCounted:
	if character_identity == null:
		character_identity = CharacterIdentityType.new(identity_path)
	return character_identity


## Forgets the stored character and connects again.
##
## The server reports a character it does not know when its database was
## replaced, so the client starts a new character instead of staying broken.
func _recover_from_unknown_character() -> void:
	if _identity_recoveries >= MAX_IDENTITY_RECOVERIES:
		return
	_identity_recoveries += 1
	var identity: RefCounted = _ensure_identity()
	identity.call("clear")
	push_warning("The stored character is unknown to the server, starting a new character")
	if peer != null:
		peer.close()
	peer = null
	is_connected = false
	_transport_connected = false
	_hello_sent = false
	_key_exchange_sent = false
	_channel_ready = false
	_channel_state = {}
	var error: Error = connect_to_server(_server_address, _server_port)
	if error != OK:
		push_error("Failed to reconnect to the server: %s" % error)


func send_keepalive() -> Error:
	return send_packet(ProtocolConstantsType.OPCODE_KEEPALIVE)


## Sends a keepalive when the interval has passed.
##
## The keepalive shows the server that the connection is alive, and the
## answer of the server keeps the transport from timing the connection out.
## The client sends it as soon as the protected channel is open, so the
## session survives the wait on the screen of the login.
func _send_keepalive_if_due(delta: float) -> void:
	if not (_channel_ready or is_connected):
		_keepalive_accumulator = 0.0
		return
	_keepalive_accumulator += delta
	if _keepalive_accumulator < ProtocolConstantsType.KEEPALIVE_INTERVAL_SECONDS:
		return
	_keepalive_accumulator = 0.0
	var keepalive_error: Error = send_keepalive()
	if keepalive_error != OK:
		push_warning("Could not send keepalive: %s" % keepalive_error)


func send_movement_intent(input_direction: Vector2) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	return send_packet(ProtocolConstantsType.OPCODE_MOVE_INPUT, {
		"direction": input_direction,
	})


func request_zone_transfer(zone_id: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if zone_id.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_ZONE_TRANSFER, {
		"zone_id": zone_id,
	})


func request_ability_cast(ability_id: String, target_mob_id: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if ability_id.strip_edges().is_empty() or target_mob_id.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_ABILITY_CAST, {
		"ability_id": ability_id,
		"target_mob_id": target_mob_id,
	})


func request_loot_pickup(drop_id: int) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if drop_id < 1:
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_LOOT_PICKUP, {
		"drop_id": drop_id,
	})


func request_equip_item(item_id: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if item_id.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_EQUIP_ITEM, {
		"item_id": item_id,
	})


func request_unequip_item(slot_id: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if slot_id.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_UNEQUIP_ITEM, {
		"slot_id": slot_id,
	})


func request_use_item(item_id: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if item_id.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_USE_ITEM, {
		"item_id": item_id,
	})


## Requests an NPC interaction. Supported actions are `talk`, `accept` and
## `turn_in`; the server decides whether the request is allowed.
func request_npc_interact(
	npc_id: String,
	action: String,
	quest_id: String = "",
) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if npc_id.strip_edges().is_empty() or action.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_NPC_INTERACT, {
		"npc_id": npc_id,
		"action": action,
		"quest_id": quest_id,
	})


## Requests a trade with a vendor.
##
## The request names the action (`buy` or `sell`), the item, and the quantity.
## The price is decided by the server, so it is not part of the request.
func request_trade(
	npc_id: String,
	action: String,
	item_id: String,
	quantity: int = 1,
) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if (
		npc_id.strip_edges().is_empty()
		or action.strip_edges().is_empty()
		or item_id.strip_edges().is_empty()
	):
		return ERR_INVALID_PARAMETER
	if quantity < 1:
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_TRADE_REQUEST, {
		"npc_id": npc_id,
		"action": action,
		"item_id": item_id,
		"quantity": quantity,
	})


## Sends a chat message.
##
## The channel is `say` for the zone or `party` for the party of the player;
## the server decides who receives the message.
func request_chat(channel: String, text: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if channel.strip_edges().is_empty() or text.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_CHAT_SAY_REQUEST, {
		"channel": channel,
		"text": text,
	})


## Sends a party request.
##
## The supported actions are `invite`, `accept`, and `leave`. The target is
## only used by an invitation.
func request_party_action(action: String, target_peer_id: int = 0) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if action.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	if target_peer_id < 0:
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_PARTY_REQUEST, {
		"action": action,
		"target_peer_id": target_peer_id,
	})


## Requests a change of the password of the character.
##
## The request carries the old password and the new one. The server only
## accepts it when the old password is right.
func request_password_change(old_password: String, new_password: String) -> Error:
	if not is_connected:
		return ERR_UNCONFIGURED
	if old_password.is_empty() or new_password.is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_PASSWORD_CHANGE, {
		"old_password": old_password,
		"new_password": new_password,
	})



## Opens the session of the world after the server accepted a character.
##
## The server puts the player into the world before it answers, so the client
## marks the session as open here and tells the rest of the client about it.
func _open_world_session(payload: Dictionary) -> void:
	var player_id_value: Variant = payload.get("player_id", 0)
	if not player_id_value is int:
		return
	is_connected = true
	connected.emit()
	hello_accepted.emit(ProtocolConstantsType.PROTOCOL_VERSION, int(player_id_value))


## Registers a login with a password.
##
## The message travels inside the protected channel of the connection, so
## the password is not readable on the wire.
func request_account_register(login: String, password: String) -> Error:
	if not _channel_ready:
		return ERR_UNCONFIGURED
	if login.strip_edges().is_empty() or password.is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_ACCOUNT_REGISTER, {
		"login": login.strip_edges(),
		"password": password,
	})


## Logs a player in with the name of the login and the password of it.
##
## The answer carries the characters of the login, so the client can show
## them without asking the server again.
func request_account_login(login: String, password: String) -> Error:
	if not _channel_ready:
		return ERR_UNCONFIGURED
	if login.strip_edges().is_empty() or password.is_empty():
		return ERR_INVALID_PARAMETER
	return send_packet(ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN, {
		"login": login.strip_edges(),
		"password": password,
	})


## Opens a character of the account of the player.
##
## The secret of the character is only needed for a client that did not log
## in with the password of the account, so it may be empty.
func request_character_select(
	character_id: String,
	character_token: String = "",
) -> Error:
	if not _channel_ready:
		return ERR_UNCONFIGURED
	if character_id.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	_world_entry_pending = true
	return send_packet(ProtocolConstantsType.OPCODE_CHARACTER_SELECT, {
		"character_id": character_id.strip_edges(),
		"character_token": character_token,
	})


## Creates a character for the account of the player.
func request_character_create(character_name: String) -> Error:
	if not _channel_ready:
		return ERR_UNCONFIGURED
	if character_name.strip_edges().is_empty():
		return ERR_INVALID_PARAMETER
	_world_entry_pending = true
	return send_packet(ProtocolConstantsType.OPCODE_CHARACTER_CREATE, {
		"character_name": character_name.strip_edges(),
	})

## Keeps the identity the server issued for this client.
##
## The server sends the secret only when it issues it, so an existing
## character keeps the secret the client already stored.
func _store_issued_identity(payload: Dictionary) -> void:
	var character_id_value: Variant = payload.get("character_id", "")
	if not character_id_value is String or str(character_id_value).is_empty():
		return
	var character_token_value: Variant = payload.get("character_token", "")
	var identity: RefCounted = _ensure_identity()
	var stored: bool = identity.call(
		"store",
		str(character_id_value),
		str(character_token_value),
	)
	if not stored:
		push_warning("Could not store the identity of the character")


func send_packet(
	opcode: int,
	payload: Dictionary = {},
	reliable: bool = true,
) -> Error:
	if peer == null:
		return ERR_UNCONFIGURED
	var sequence: int = PacketCodecType.next_sequence(_sequence)
	var packet: PackedByteArray = PackedByteArray()
	if _channel_ready:
		# Every packet after the key exchange travels inside the protected
		# channel, so the payload of the game is not readable on the wire.
		packet = SecureChannelType.wrap_secure(
			PacketCodecType.build_envelope(opcode, payload, sequence),
			_channel_state,
		)
	else:
		packet = PacketCodecType.encode(opcode, payload, sequence)
	if packet.is_empty():
		return ERR_INVALID_DATA
	var server_peer: ENetPacketPeer = peer.get_peer(1)
	if server_peer == null:
		return ERR_UNAVAILABLE
	var send_error: Error = server_peer.send(
		ProtocolConstantsType.to_transport_channel(ProtocolConstantsType.EVENT_CHANNEL),
		packet,
		ProtocolConstantsType.PACKET_FLAG_RELIABLE if reliable
			else ProtocolConstantsType.PACKET_FLAG_UNRELIABLE,
	)
	if send_error == OK:
		_sequence = sequence
	return send_error


## Returns the number of the last packet this client has sent.
##
## The number grows with every packet, so the two sides can tell how many
## packets they have exchanged.
func get_sequence() -> int:
	return _sequence


func _is_number(value: Variant) -> bool:
	var value_type: int = typeof(value)
	return (
		(value_type == TYPE_INT or value_type == TYPE_FLOAT)
		and is_finite(float(value))
	)
