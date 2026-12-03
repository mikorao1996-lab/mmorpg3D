extends RefCounted

const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")


func run() -> bool:
	var packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_HELLO,
		{"protocol": ProtocolConstantsType.PROTOCOL_VERSION},
	)
	if packet.is_empty():
		push_error("Packet encoding returned empty data")
		return false

	var envelope: Dictionary = PacketCodecType.decode(packet)
	if envelope.is_empty():
		push_error("Packet decoding failed")
		return false
	if envelope["opcode"] != ProtocolConstantsType.OPCODE_HELLO:
		push_error("Packet opcode changed during codec round trip")
		return false
	if envelope["payload"].get("protocol", -1) != ProtocolConstantsType.PROTOCOL_VERSION:
		push_error("Packet payload changed during codec round trip")
		return false

	# A busy world snapshot is far larger than a handshake, so the codec has to
	# carry a payload of several kilobytes instead of rejecting it.
	var large_payload: Dictionary = {"entities": []}
	var entries: Array = large_payload["entities"]
	for index: int in range(400):
		entries.append([index, Vector3(float(index), 0.0, float(index)), 100.0, 100.0])
	var large_packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_WORLD_SNAPSHOT,
		large_payload,
	)
	if large_packet.is_empty():
		push_error("Codec rejected a large world snapshot")
		return false
	if large_packet.size() > ProtocolConstantsType.MAX_PACKET_SIZE_BYTES:
		push_error("Large world snapshot exceeded the packet limit")
		return false
	var large_envelope: Dictionary = PacketCodecType.decode(large_packet)
	if large_envelope.is_empty():
		push_error("Large world snapshot failed to decode")
		return false
	if (large_envelope["payload"]["entities"] as Array).size() != 400:
		push_error("Large world snapshot lost entities during the round trip")
		return false

	return true
