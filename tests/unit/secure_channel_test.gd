extends RefCounted

## The checks of the protected channel of protocol version 11.
##
## The channel has to keep the payload of a packet unreadable for a third
## party, has to reject a packet that was changed on the way, and has to
## refuse a packet that was captured earlier. The key exchange itself is
## checked against the test vectors of RFC 7748.

const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")
const X25519Type: GDScript = preload("res://shared/protocol/x25519.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")


func run() -> bool:
	if not _check_x25519_vectors():
		return false
	if not _check_derived_keys():
		return false
	if not _check_round_trip():
		return false
	if not _check_foreign_key():
		return false
	if not _check_broken_mac():
		return false
	if not _check_replay():
		return false
	if not _check_oversized_packet():
		return false
	if not _check_plain_text_is_hidden():
		return false
	return true


## The test vectors of RFC 7748 for X25519.
func _check_x25519_vectors() -> bool:
	var alice_private: PackedByteArray = PackedByteArray(
		"77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a".hex_decode(),
	)
	var alice_public_expected: String = (
		"8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
	)
	var bob_private: PackedByteArray = PackedByteArray(
		"5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb".hex_decode(),
	)
	var bob_public_expected: String = (
		"de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"
	)
	var shared_expected: String = (
		"4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"
	)

	var alice_public: PackedByteArray = X25519Type.public_key_for(alice_private)
	var bob_public: PackedByteArray = X25519Type.public_key_for(bob_private)
	if alice_public.hex_encode() != alice_public_expected:
		push_error("The public key of X25519 does not match the vector of RFC 7748")
		return false
	if bob_public.hex_encode() != bob_public_expected:
		push_error("The public key of X25519 does not match the vector of RFC 7748")
		return false

	var secret_alice: PackedByteArray = X25519Type.shared_secret(alice_private, bob_public)
	var secret_bob: PackedByteArray = X25519Type.shared_secret(bob_private, alice_public)
	if secret_alice.hex_encode() != shared_expected:
		push_error("The shared secret of X25519 does not match the vector of RFC 7748")
		return false
	if secret_bob != secret_alice:
		push_error("The shared secret of X25519 is not the same on both sides")
		return false
	return true


## The two sides of the handshake have to derive the same keys.
func _check_derived_keys() -> bool:
	var keys: Dictionary = _handshake_keys()
	if keys.is_empty():
		push_error("The key exchange of the channel did not produce keys")
		return false
	if keys["client_keys"] != keys["server_keys"]:
		push_error("The two sides of the channel derived different keys")
		return false
	return true


## A packet has to survive the trip through the channel.
func _check_round_trip() -> bool:
	var keys: Dictionary = _handshake_keys()
	var client_channel: Dictionary = SecureChannelType.new_channel(
		keys["client_keys"]["enc_key"],
		keys["client_keys"]["mac_key"],
	)
	var server_channel: Dictionary = SecureChannelType.new_channel(
		keys["server_keys"]["enc_key"],
		keys["server_keys"]["mac_key"],
	)
	var envelope: Dictionary = PacketCodecType.build_envelope(
		ProtocolConstantsType.OPCODE_HELLO,
		{"character_id": "0f0d6e1e-0000-4000-8000-000000000001"},
		7,
	)
	var packet: PackedByteArray = SecureChannelType.wrap_secure(envelope, client_channel)
	if packet.is_empty():
		push_error("The channel did not wrap a packet")
		return false
	var decoded: Dictionary = SecureChannelType.unwrap_secure(packet, server_channel)
	if decoded.is_empty():
		push_error("The channel did not unwrap its own packet")
		return false
	if int(decoded.get("opcode", 0)) != ProtocolConstantsType.OPCODE_HELLO:
		push_error("The channel changed the opcode of a packet")
		return false
	if int(decoded.get("sequence", 0)) != 7:
		push_error("The channel changed the sequence of a packet")
		return false
	var payload: Dictionary = decoded.get("payload", {})
	if str(payload.get("character_id", "")) != "0f0d6e1e-0000-4000-8000-000000000001":
		push_error("The channel changed the payload of a packet")
		return false
	return true


## A packet that was protected with another key has to be rejected.
func _check_foreign_key() -> bool:
	var keys: Dictionary = _handshake_keys()
	var client_channel: Dictionary = SecureChannelType.new_channel(
		keys["client_keys"]["enc_key"],
		keys["client_keys"]["mac_key"],
	)
	var foreign_channel: Dictionary = SecureChannelType.new_channel(
		keys["client_keys"]["enc_key"],
		Crypto.new().generate_random_bytes(SecureChannelType.KEY_SIZE),
	)
	var packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(ProtocolConstantsType.OPCODE_HELLO, {}, 1),
		client_channel,
	)
	if not SecureChannelType.unwrap_secure(packet, foreign_channel).is_empty():
		push_error("The channel accepted a packet of another key")
		return false
	return true


## A packet that was changed on the way has to be rejected.
func _check_broken_mac() -> bool:
	var keys: Dictionary = _handshake_keys()
	var client_channel: Dictionary = SecureChannelType.new_channel(
		keys["client_keys"]["enc_key"],
		keys["client_keys"]["mac_key"],
	)
	var server_channel: Dictionary = SecureChannelType.new_channel(
		keys["server_keys"]["enc_key"],
		keys["server_keys"]["mac_key"],
	)
	var packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(ProtocolConstantsType.OPCODE_HELLO, {}, 1),
		client_channel,
	)
	if packet.is_empty():
		push_error("The channel did not wrap a packet")
		return false
	var broken: PackedByteArray = packet.duplicate()
	broken[broken.size() - 1] = broken[broken.size() - 1] ^ 0xFF
	if not SecureChannelType.unwrap_secure(broken, server_channel).is_empty():
		push_error("The channel accepted a packet with a broken code")
		return false
	if str(server_channel.get("reject_reason", "")) != SecureChannelType.REJECT_BAD_MAC:
		push_error("The channel did not report a broken code")
		return false

	# A changed cipher text has to be rejected as well.
	var changed: PackedByteArray = packet.duplicate()
	changed[SecureChannelType.NONCE_SIZE + SecureChannelType.IV_SIZE] = (
		changed[SecureChannelType.NONCE_SIZE + SecureChannelType.IV_SIZE] ^ 0xFF
	)
	if not SecureChannelType.unwrap_secure(changed, server_channel).is_empty():
		push_error("The channel accepted a packet with a changed cipher text")
		return false
	return true


## A packet that was captured earlier has to be rejected.
func _check_replay() -> bool:
	var keys: Dictionary = _handshake_keys()
	var client_channel: Dictionary = SecureChannelType.new_channel(
		keys["client_keys"]["enc_key"],
		keys["client_keys"]["mac_key"],
	)
	var server_channel: Dictionary = SecureChannelType.new_channel(
		keys["server_keys"]["enc_key"],
		keys["server_keys"]["mac_key"],
	)
	var packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(ProtocolConstantsType.OPCODE_HELLO, {}, 5),
		client_channel,
	)
	if SecureChannelType.unwrap_secure(packet, server_channel).is_empty():
		push_error("The channel rejected the first packet of a sequence")
		return false
	if not SecureChannelType.unwrap_secure(packet, server_channel).is_empty():
		push_error("The channel accepted the same packet twice")
		return false
	if str(server_channel.get("reject_reason", "")) != SecureChannelType.REJECT_REPLAY:
		push_error("The channel did not report a replay")
		return false

	# A packet that is too far behind the last one is rejected as well.
	var high_packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(ProtocolConstantsType.OPCODE_HELLO, {}, 100),
		client_channel,
	)
	if SecureChannelType.unwrap_secure(high_packet, server_channel).is_empty():
		push_error("The channel rejected a packet inside of the replay window")
		return false
	var old_packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(ProtocolConstantsType.OPCODE_HELLO, {}, 1),
		client_channel,
	)
	if not SecureChannelType.unwrap_secure(old_packet, server_channel).is_empty():
		push_error("The channel accepted a packet outside of the replay window")
		return false
	return true


## A packet that is too large has to be rejected before it is read.
func _check_oversized_packet() -> bool:
	var keys: Dictionary = _handshake_keys()
	var server_channel: Dictionary = SecureChannelType.new_channel(
		keys["server_keys"]["enc_key"],
		keys["server_keys"]["mac_key"],
	)
	var oversized: PackedByteArray = PackedByteArray()
	oversized.resize(SecureChannelType.MAX_PACKET_SIZE_BYTES + 1)
	if not SecureChannelType.unwrap_secure(oversized, server_channel).is_empty():
		push_error("The channel accepted an oversized packet")
		return false
	if str(server_channel.get("reject_reason", "")) != SecureChannelType.REJECT_TOO_LARGE:
		push_error("The channel did not report an oversized packet")
		return false
	return true


## The payload of a packet must not be readable on the wire.
func _check_plain_text_is_hidden() -> bool:
	var keys: Dictionary = _handshake_keys()
	var client_channel: Dictionary = SecureChannelType.new_channel(
		keys["client_keys"]["enc_key"],
		keys["client_keys"]["mac_key"],
	)
	var secret: String = "a-password-that-must-not-be-seen"
	var packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(
			ProtocolConstantsType.OPCODE_HELLO,
			{"password": secret},
			1,
		),
		client_channel,
	)
	if packet.is_empty():
		push_error("The channel did not wrap a packet")
		return false
	if packet.hex_encode().find(secret.to_utf8_buffer().hex_encode()) >= 0:
		push_error("The channel left the payload readable on the wire")
		return false
	return true


## Runs a handshake of the channel and returns the keys of both sides.
##
## The result carries the client keys, the server keys, and the key pairs of
## the two peers.
func _handshake_keys() -> Dictionary:
	var client_pair: Dictionary = X25519Type.generate_key_pair()
	var server_static_pair: Dictionary = X25519Type.generate_key_pair()
	var server_ephemeral_pair: Dictionary = X25519Type.generate_key_pair()
	var challenge: PackedByteArray = Crypto.new().generate_random_bytes(
		SecureChannelType.CHALLENGE_SIZE,
	)
	var client_keys: Dictionary = SecureChannelType.derive_client_keys(
		client_pair["private_key"],
		server_ephemeral_pair["public_key"],
		server_static_pair["public_key"],
		challenge,
	)
	var server_keys: Dictionary = SecureChannelType.derive_server_keys(
		server_ephemeral_pair["private_key"],
		server_static_pair["private_key"],
		client_pair["public_key"],
		challenge,
	)
	return {
		"client_keys": client_keys,
		"server_keys": server_keys,
		"client_pair": client_pair,
		"server_static_pair": server_static_pair,
		"server_ephemeral_pair": server_ephemeral_pair,
		"challenge": challenge,
	}
