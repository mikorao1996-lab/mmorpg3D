class_name ClientNet
extends Node

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const CharacterIdentityType: GDScript = preload("res://client/scripts/character_identity.gd")

const MAX_IDENTITY_RECOVERIES: int = 1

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


func connect_to_server(address: String, port: int = ProtocolConstantsType.SERVER_PORT) -> Error:
	_server_address = address
	_server_port = port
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
		peer.close()
		peer = null
	is_connected = false
	_transport_connected = false
	_hello_sent = false


func _process(delta: float) -> void:
	if peer == null:
		return
	peer.poll()
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_transport_connected = true
		if not _hello_sent:
			var send_error: Error = send_hello()
			if send_error != OK:
				push_error("Failed to send hello packet: %s" % send_error)
			else:
				_hello_sent = true
	elif _transport_connected and peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_transport_connected = false
		is_connected = false
		disconnected.emit()

	_send_keepalive_if_due(delta)

	while peer.get_available_packet_count() > 0:
		var channel: int = peer.get_packet_channel()
		var packet: PackedByteArray = peer.get_packet()
		handle_packet(channel, packet)


func handle_packet(channel: int, packet: PackedByteArray) -> void:
	if channel != ProtocolConstantsType.EVENT_CHANNEL \
			and channel != ProtocolConstantsType.SNAPSHOT_CHANNEL:
		push_warning("Rejected packet on unsupported channel")
		return
	var envelope: Dictionary = PacketCodecType.decode(packet)
	if envelope.is_empty():
		return

	var opcode: int = envelope["opcode"]
	var payload: Dictionary = envelope["payload"]
	if channel == ProtocolConstantsType.SNAPSHOT_CHANNEL:
		if not is_connected or opcode != ProtocolConstantsType.OPCODE_WORLD_SNAPSHOT:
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
			is_connected = true
			connected.emit()
			hello_accepted.emit(protocol_value, player_id_value)
		ProtocolConstantsType.OPCODE_HELLO_REJECTED:
			var rejection_reason: String = str(payload.get("reason", "unknown"))
			if rejection_reason == "unknown_character":
				_recover_from_unknown_character()
				return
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


## Sends the handshake to the server.
##
## The handshake carries the identity of the character, so the server can find
## the stored progress of this client.
func send_hello() -> Error:
	if player_name.strip_edges().is_empty():
		player_name = "Traveler-%d" % (randi() % 900 + 100)
	var identity: RefCounted = _ensure_identity()
	return send_packet(ProtocolConstantsType.OPCODE_HELLO, {
		"protocol": ProtocolConstantsType.PROTOCOL_VERSION,
		"name": player_name,
		"character_id": str(identity.get("character_id")),
		"character_token": str(identity.get("character_token")),
	})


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
	var error: Error = connect_to_server(_server_address, _server_port)
	if error != OK:
		push_error("Failed to reconnect to the server: %s" % error)


func send_keepalive() -> Error:
	return send_packet(ProtocolConstantsType.OPCODE_KEEPALIVE)


## Sends a keepalive when the interval has passed.
##
## The keepalive shows the server that the connection is alive, and the
## answer of the server keeps the transport from timing the connection out.
func _send_keepalive_if_due(delta: float) -> void:
	if not is_connected:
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


func send_packet(opcode: int, payload: Dictionary = {}) -> Error:
	if peer == null:
		return ERR_UNCONFIGURED
	var sequence: int = PacketCodecType.next_sequence(_sequence)
	var packet: PackedByteArray = PacketCodecType.encode(opcode, payload, sequence)
	if packet.is_empty():
		return ERR_INVALID_DATA
	var server_peer: ENetPacketPeer = peer.get_peer(1)
	if server_peer == null:
		return ERR_UNAVAILABLE
	var send_error: Error = server_peer.send(
		ProtocolConstantsType.to_transport_channel(ProtocolConstantsType.EVENT_CHANNEL),
		packet,
		ProtocolConstantsType.PACKET_FLAG_RELIABLE,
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
