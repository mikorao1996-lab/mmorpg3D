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

	# The sequence counts the packets of a connection, so it grows by one for
	# every packet and stays inside the positive range of the envelope.
	if PacketCodecType.next_sequence(0) != 1:
		push_error("The sequence did not start at one")
		return false
	if PacketCodecType.next_sequence(41) != 42:
		push_error("The sequence did not grow by one")
		return false
	if PacketCodecType.next_sequence(PacketCodecType.MAX_SEQUENCE) != 1:
		push_error("The sequence did not wrap around")
		return false
	var sequenced_packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_HELLO,
		{"protocol": ProtocolConstantsType.PROTOCOL_VERSION},
		7,
	)
	var sequenced_envelope: Dictionary = PacketCodecType.decode(sequenced_packet)
	if sequenced_envelope.is_empty() or int(sequenced_envelope["sequence"]) != 7:
		push_error("The sequence did not survive the codec round trip")
		return false

	return true
