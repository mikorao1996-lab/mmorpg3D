extends RefCounted

## Checks the keepalive of the client.
##
## The client sends a keepalive on a fixed interval, and the server answers it.
## The interval has to stay inside the timeout of the transport, so the
## connection cannot be called dead while the client is alive, and far below
## the rate limit of the server, so the keepalive is never dropped.

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")

## The timeout of the transport of the client, in seconds.
const TRANSPORT_TIMEOUT_SECONDS: float = 3.0


func run() -> bool:
	var interval: float = ProtocolConstantsType.KEEPALIVE_INTERVAL_SECONDS
	if interval <= 0.0:
		push_error("The keepalive interval has to be a positive number of seconds")
		return false
	if interval >= TRANSPORT_TIMEOUT_SECONDS:
		push_error("The keepalive interval is longer than the timeout of the transport")
		return false
	if interval > 1.0:
		push_error("The keepalive interval is longer than the heartbeat of the protocol")
		return false
	if 1.0 / interval >= float(ProtocolConstantsType.MAX_REQUESTS_PER_SECOND):
		push_error("The keepalive uses more requests than the server accepts")
		return false
	if interval >= ProtocolConstantsType.HANDSHAKE_TIMEOUT_SECONDS:
		push_error("The keepalive interval is longer than the handshake timeout")
		return false
	# The keepalive is a normal event packet, so it carries a sequence number
	# of its own.
	var packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_KEEPALIVE,
		{},
		PacketCodecType.next_sequence(0),
	)
	if packet.is_empty():
		push_error("The keepalive packet did not fit into a packet")
		return false
	var envelope: Dictionary = PacketCodecType.decode(packet)
	if envelope.is_empty():
		push_error("The keepalive packet did not survive the codec round trip")
		return false
	if envelope["opcode"] != ProtocolConstantsType.OPCODE_KEEPALIVE:
		push_error("The keepalive packet changed its opcode on the way")
		return false
	if int(envelope["sequence"]) != 1:
		push_error("The keepalive packet did not carry the sequence number")
		return false
	return true
