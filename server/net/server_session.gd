class_name ServerSession
extends RefCounted

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")

var peer: ENetPacketPeer
var authenticated: bool = false
var player_name: String = ""
var character_id: String = ""
var connected_at_ms: int = Time.get_ticks_msec()
var rate_window_started_ms: int = connected_at_ms
var requests_in_window: int = 0
var keepalives_received: int = 0
var _sequence: int = 0
## The keys of the protected channel of the session.
##
## The channel is empty until the client proved that it knows the key
## exchange of the session.
var secure_channel: Dictionary = {}
var secure_ready: bool = false


func _init(packet_peer: ENetPacketPeer) -> void:
	peer = packet_peer


func is_handshake_timed_out(now_ms: int) -> bool:
	if authenticated:
		return false
	return float(now_ms - connected_at_ms) / 1000.0 > ProtocolConstantsType.HANDSHAKE_TIMEOUT_SECONDS


func accept_packet(now_ms: int) -> bool:
	if now_ms - rate_window_started_ms >= 1000:
		rate_window_started_ms = now_ms
		requests_in_window = 0
	requests_in_window += 1
	return requests_in_window <= ProtocolConstantsType.MAX_REQUESTS_PER_SECOND


## Opens the protected channel of the session.
##
## Every packet the session sends after the call travels inside the
## channel, and every packet it receives has to be unwrapped.
func open_secure_channel(enc_key: PackedByteArray, mac_key: PackedByteArray) -> void:
	secure_channel = SecureChannelType.new_channel(enc_key, mac_key)
	secure_ready = true


func send(
	opcode: int,
	payload: Dictionary = {},
	protocol_channel: int = ProtocolConstantsType.EVENT_CHANNEL,
) -> Error:
	if protocol_channel != ProtocolConstantsType.SNAPSHOT_CHANNEL \
			and protocol_channel != ProtocolConstantsType.EVENT_CHANNEL:
		push_error("Cannot send on unsupported protocol channel")
		return ERR_INVALID_PARAMETER

	var flags: int = ProtocolConstantsType.PACKET_FLAG_UNRELIABLE
	if protocol_channel == ProtocolConstantsType.EVENT_CHANNEL:
		flags = ProtocolConstantsType.PACKET_FLAG_RELIABLE
	var sequence: int = PacketCodecType.next_sequence(_sequence)
	var packet: PackedByteArray = _build_packet(opcode, payload, sequence, secure_ready)
	if packet.is_empty():
		return ERR_INVALID_DATA
	var send_error: Error = peer.send(
		ProtocolConstantsType.to_transport_channel(protocol_channel),
		packet,
		flags,
	)
	if send_error == OK:
		_sequence = sequence
	return send_error


## Sends a packet in the clear.
##
## The answer of the key exchange travels in the clear: the client needs
## it to derive the keys of the channel, so it cannot be protected.
func send_plain(
	opcode: int,
	payload: Dictionary = {},
	protocol_channel: int = ProtocolConstantsType.EVENT_CHANNEL,
) -> Error:
	var sequence: int = PacketCodecType.next_sequence(_sequence)
	var packet: PackedByteArray = _build_packet(opcode, payload, sequence, false)
	if packet.is_empty():
		return ERR_INVALID_DATA
	var flags: int = ProtocolConstantsType.PACKET_FLAG_UNRELIABLE
	if protocol_channel == ProtocolConstantsType.EVENT_CHANNEL:
		flags = ProtocolConstantsType.PACKET_FLAG_RELIABLE
	var send_error: Error = peer.send(
		ProtocolConstantsType.to_transport_channel(protocol_channel),
		packet,
		flags,
	)
	if send_error == OK:
		_sequence = sequence
	return send_error


## Builds the packet of a message.
##
## A protected packet is the encrypted envelope with the message
## authentication code over it, a packet in the clear is the envelope
## itself.
func _build_packet(
	opcode: int,
	payload: Dictionary,
	sequence: int,
	protected: bool,
) -> PackedByteArray:
	if protected:
		return SecureChannelType.wrap_secure(
			PacketCodecType.build_envelope(opcode, payload, sequence),
			secure_channel,
		)
	return PacketCodecType.encode(opcode, payload, sequence)


## Returns the number of the last packet this session has sent.
##
## The number grows with every packet, so the two sides can tell how many
## packets they have exchanged.
func get_sequence() -> int:
	return _sequence
