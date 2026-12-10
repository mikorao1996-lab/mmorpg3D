class_name PacketCodec
extends RefCounted

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

## The largest number of the sequence of a connection.
const MAX_SEQUENCE: int = 2147483647


## Returns the next number of the sequence of a connection.
##
## The number grows by one for every packet and stays inside the positive
## range of the envelope. The counter is not a replay protection: it only
## tells the two sides how many packets they have exchanged.
static func next_sequence(current: int) -> int:
	var next_value: int = current + 1
	if next_value > MAX_SEQUENCE:
		next_value = 1
	return next_value


## Builds the envelope of a packet.
##
## The envelope is the same for a packet in the clear and for a packet
## inside the protected channel, so the code that reads it does not have to
## know how the packet was protected.
static func build_envelope(
	opcode: int,
	payload: Dictionary = {},
	sequence: int = 0,
) -> Dictionary:
	return {
		"protocol": ProtocolConstantsType.PROTOCOL_VERSION,
		"opcode": opcode,
		"sequence": sequence,
		"payload": payload,
	}


static func encode(opcode: int, payload: Dictionary = {}, sequence: int = 0) -> PackedByteArray:
	var envelope: Dictionary = build_envelope(opcode, payload, sequence)
	var packet: PackedByteArray = var_to_bytes(envelope)
	if packet.size() > ProtocolConstantsType.MAX_PACKET_SIZE_BYTES:
		push_error(
			"Packet exceeds maximum size: %d bytes (opcode %d)"
			% [packet.size(), opcode]
		)
		return PackedByteArray()
	return packet


## Writes an envelope without the checks of the public API.
##
## The protected channel uses these two functions for the plain text
## inside a protected packet. The checks of `encode` and `decode` belong
## to the packets that travel in the clear.
static func encode_envelope(
	opcode: int,
	payload: Dictionary = {},
	sequence: int = 0,
) -> PackedByteArray:
	return var_to_bytes(build_envelope(opcode, payload, sequence))


## Writes an envelope that was built already.
##
## The protected channel builds the envelope itself and writes it into
## the cipher text of the packet.
static func serialize_envelope(envelope: Dictionary) -> PackedByteArray:
	return var_to_bytes(envelope)


## Reads an envelope without the checks of the public API.
static func decode_envelope(packet: PackedByteArray) -> Dictionary:
	if packet.is_empty():
		return {}
	var envelope: Variant = bytes_to_var(packet)
	if not envelope is Dictionary:
		return {}
	var dictionary: Dictionary = envelope
	if not dictionary.has("opcode") or not dictionary.has("sequence"):
		return {}
	if not dictionary.has("payload") or not dictionary["payload"] is Dictionary:
		return {}
	return dictionary


static func decode(packet: PackedByteArray) -> Dictionary:
	if packet.is_empty():
		push_error("Rejected empty packet")
		return {}
	if packet.size() > ProtocolConstantsType.MAX_PACKET_SIZE_BYTES:
		push_error("Rejected oversized packet")
		return {}

	var envelope: Variant = bytes_to_var(packet)
	if not envelope is Dictionary:
		push_error("Rejected packet with invalid envelope")
		return {}

	var dictionary: Dictionary = envelope
	if not dictionary.has("protocol") or not dictionary.has("opcode"):
		push_error("Rejected packet missing required fields")
		return {}
	if dictionary["protocol"] is not int:
		push_error("Rejected packet with invalid protocol type")
		return {}
	if dictionary["protocol"] != ProtocolConstantsType.PROTOCOL_VERSION:
		push_error("Rejected packet with unsupported protocol")
		return {}
	if dictionary["opcode"] is not int:
		push_error("Rejected packet with invalid opcode type")
		return {}
	if not dictionary.has("payload") or not dictionary["payload"] is Dictionary:
		push_error("Rejected packet with invalid payload")
		return {}

	dictionary["packet_size"] = packet.size()
	return dictionary
