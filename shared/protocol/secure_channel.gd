class_name SecureChannel
extends RefCounted

## The protected channel of protocol version 11.
##
## The channel is an application layer secret channel over the plain ENet
## transport of the project. It gives the two peers of a connection three
## guarantees:
##
## - Confidentiality: the payload of every packet is encrypted with
##   AES-256-CBC, so the character token and the password of a player are not
##   readable on the wire.
## - Integrity: every packet carries an HMAC-SHA256 over its nonce, its
##   initialization vector, and its cipher text. A packet that was changed on
##   the way is rejected before it is read.
## - Freshness: the server keeps a sliding window of 64 sequence numbers, so a
##   packet that was captured earlier cannot be sent a second time.
##
## The keys of the channel come from two Diffie-Hellman exchanges: an
## ephemeral one, which gives forward secrecy, and one against the long term
## key of the server, which binds the channel to the identity that the client
## pinned. The client verifies the fingerprint of the long term key against
## `resources/data/server_identity.json` and refuses the connection when it
## does not match.
##
## The trust boundary of the channel is the server: the channel protects the
## way to the server, it does not make the server trustworthy. The server
## decides which character a session owns, whether a password is correct, and
## which packets it accepts. A client that breaks the channel only talks to
## itself.

const X25519Type: GDScript = preload("res://shared/protocol/x25519.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")

const KEY_SIZE: int = 32
const NONCE_SIZE: int = 16
const IV_SIZE: int = 16
const MAC_SIZE: int = 32
const CHALLENGE_SIZE: int = 32

## The label of the key derivation of the channel.
const HKDF_INFO: String = "mmorpg3d v11 channel"

## The number of sequence numbers the server remembers.
##
## A packet with a sequence number that is too far behind the last one is
## rejected without a lookup, so the window bounds the work of a replay.
const REPLAY_WINDOW: int = 64

## The largest packet the channel accepts.
const MAX_PACKET_SIZE_BYTES: int = 65536

## The reason codes of a rejected packet.
const REJECT_BAD_MAC: String = "bad_mac"
const REJECT_BAD_PADDING: String = "bad_padding"
const REJECT_REPLAY: String = "replay"
const REJECT_TOO_LARGE: String = "packet_too_large"
const REJECT_MALFORMED: String = "malformed_packet"


## Generates a key pair for the key exchange.
##
## The private key stays in the process of the peer that generated it.
static func generate_key_pair() -> Dictionary:
	return X25519Type.generate_key_pair()


## Returns the fingerprint of a public key.
##
## The fingerprint is the SHA-256 digest of the public key, and it is the
## value the client pins in `resources/data/server_identity.json`.
static func fingerprint(public_key: PackedByteArray) -> PackedByteArray:
	var hashing_context: HashingContext = HashingContext.new()
	hashing_context.start(HashingContext.HASH_SHA256)
	hashing_context.update(public_key)
	return hashing_context.finish()


## Builds the message of the client that starts the key exchange.
##
## The client sends its public key in the clear: the message is the only part
## of the handshake that an attacker can read and change without breaking the
## channel, because every later packet is encrypted.
static func build_key_exchange(client_public_key: PackedByteArray) -> Dictionary:
	return {"client_public_key": client_public_key}


## Builds the answer of the server to the key exchange.
##
## The answer carries the ephemeral public key of the server, the long term
## public key of the server, and the challenge that salts the key
## derivation.
static func build_key_exchange_result(
	server_ephemeral_public_key: PackedByteArray,
	server_static_public_key: PackedByteArray,
	challenge: PackedByteArray,
) -> Dictionary:
	return {
		"server_ephemeral_public_key": server_ephemeral_public_key,
		"server_static_public_key": server_static_public_key,
		"server_static_fingerprint": fingerprint(server_static_public_key),
		"server_challenge": challenge,
	}


## Derives the keys of the channel on the side of the client.
##
## The client uses its own private key twice: once against the ephemeral
## public key of the server, and once against the long term public key of the
## server. The second exchange needs the private key of the client, so an
## attacker in the middle cannot compute it and cannot read the channel.
static func derive_client_keys(
	client_private_key: PackedByteArray,
	server_ephemeral_public_key: PackedByteArray,
	server_static_public_key: PackedByteArray,
	challenge: PackedByteArray,
) -> Dictionary:
	var ephemeral_secret: PackedByteArray = X25519Type.shared_secret(
		client_private_key,
		server_ephemeral_public_key,
	)
	var static_secret: PackedByteArray = X25519Type.shared_secret(
		client_private_key,
		server_static_public_key,
	)
	return _derive_keys(ephemeral_secret, static_secret, challenge)


## Derives the keys of the channel on the side of the server.
##
## The server uses the public key of the client for both exchanges, so the
## two sides compute the same secrets.
static func derive_server_keys(
	server_ephemeral_private_key: PackedByteArray,
	server_static_private_key: PackedByteArray,
	client_public_key: PackedByteArray,
	challenge: PackedByteArray,
) -> Dictionary:
	var ephemeral_secret: PackedByteArray = X25519Type.shared_secret(
		server_ephemeral_private_key,
		client_public_key,
	)
	var static_secret: PackedByteArray = X25519Type.shared_secret(
		server_static_private_key,
		client_public_key,
	)
	return _derive_keys(ephemeral_secret, static_secret, challenge)


## Derives the keys of the channel on the side of the server and returns the
## public key of the ephemeral key pair.
##
## The function is the one the server uses when the arithmetic of the key
## exchange runs in a thread of the worker pool: the caller makes the
## ephemeral private key and the challenge in the thread of the server, so
## the random numbers of the engine stay in that thread, and the thread of
## the pool only does the arithmetic.
##
## The keys are the same keys that `derive_server_keys` returns, so the
## protocol of version 11 does not change.
static func derive_server_keys_with_ephemeral(
	server_ephemeral_private_key: PackedByteArray,
	server_static_private_key: PackedByteArray,
	client_public_key: PackedByteArray,
	challenge: PackedByteArray,
) -> Dictionary:
	var ephemeral_public_key: PackedByteArray = X25519Type.public_key_for(
		server_ephemeral_private_key,
	)
	if ephemeral_public_key.is_empty():
		return {}
	var ephemeral_secret: PackedByteArray = X25519Type.shared_secret(
		server_ephemeral_private_key,
		client_public_key,
	)
	var static_secret: PackedByteArray = X25519Type.shared_secret(
		server_static_private_key,
		client_public_key,
	)
	var keys: Dictionary = _derive_keys(ephemeral_secret, static_secret, challenge)
	if keys.is_empty():
		return {}
	keys["server_ephemeral_public_key"] = ephemeral_public_key
	return keys


## Builds the state of a channel from the derived keys.
static func new_channel(enc_key: PackedByteArray, mac_key: PackedByteArray) -> Dictionary:
	return {
		"enc_key": enc_key,
		"mac_key": mac_key,
		"highest_sequence": 0,
		"seen_sequences": {},
	}


## Wraps an envelope into a protected packet.
##
## The packet is built as the nonce, the initialization vector, the cipher
## text of the envelope, and the message authentication code over the three
## of them. The sequence and the opcode of the envelope are inside the cipher
## text, so the code of the packet covers them as well.
static func wrap_secure(envelope: Dictionary, channel: Dictionary) -> PackedByteArray:
	var enc_key: PackedByteArray = channel.get("enc_key", PackedByteArray())
	var mac_key: PackedByteArray = channel.get("mac_key", PackedByteArray())
	if enc_key.size() != KEY_SIZE or mac_key.size() != KEY_SIZE:
		return PackedByteArray()

	var plaintext: PackedByteArray = PacketCodecType.serialize_envelope(envelope)
	if plaintext.is_empty():
		return PackedByteArray()

	var nonce: PackedByteArray = Crypto.new().generate_random_bytes(NONCE_SIZE)
	var iv: PackedByteArray = Crypto.new().generate_random_bytes(IV_SIZE)
	var cipher_text: PackedByteArray = _encrypt(enc_key, iv, plaintext)
	if cipher_text.is_empty():
		return PackedByteArray()

	var packet: PackedByteArray = PackedByteArray()
	packet.append_array(nonce)
	packet.append_array(iv)
	packet.append_array(cipher_text)
	packet.append_array(_mac(mac_key, nonce, iv, cipher_text))
	return packet


## Unwraps a protected packet into an envelope.
##
## The result is empty when the packet is rejected. The reason is written into
## the `reject_reason` of the channel, so the caller can tell a broken
## packet from a replayed one.
static func unwrap_secure(
	packet: PackedByteArray,
	channel: Dictionary,
) -> Dictionary:
	var enc_key: PackedByteArray = channel.get("enc_key", PackedByteArray())
	var mac_key: PackedByteArray = channel.get("mac_key", PackedByteArray())
	if enc_key.size() != KEY_SIZE or mac_key.size() != KEY_SIZE:
		channel["reject_reason"] = REJECT_MALFORMED
		return {}
	if packet.size() > MAX_PACKET_SIZE_BYTES:
		channel["reject_reason"] = REJECT_TOO_LARGE
		return {}
	if packet.size() < NONCE_SIZE + IV_SIZE + MAC_SIZE + 16:
		channel["reject_reason"] = REJECT_MALFORMED
		return {}

	var nonce: PackedByteArray = packet.slice(0, NONCE_SIZE)
	var iv: PackedByteArray = packet.slice(NONCE_SIZE, NONCE_SIZE + IV_SIZE)
	var cipher_text: PackedByteArray = packet.slice(
		NONCE_SIZE + IV_SIZE,
		packet.size() - MAC_SIZE,
	)
	var received_mac: PackedByteArray = packet.slice(packet.size() - MAC_SIZE, packet.size())

	var expected_mac: PackedByteArray = _mac(mac_key, nonce, iv, cipher_text)
	if not Crypto.new().constant_time_compare(expected_mac, received_mac):
		channel["reject_reason"] = REJECT_BAD_MAC
		return {}

	var plaintext: PackedByteArray = _decrypt(enc_key, iv, cipher_text)
	if plaintext.is_empty():
		channel["reject_reason"] = REJECT_BAD_PADDING
		return {}

	var envelope: Dictionary = PacketCodecType.decode_envelope(plaintext)
	if envelope.is_empty():
		channel["reject_reason"] = REJECT_MALFORMED
		return {}

	var sequence: int = int(envelope.get("sequence", 0))
	if not accept_sequence(channel, sequence):
		channel["reject_reason"] = REJECT_REPLAY
		return {}
	return envelope


## Accepts a sequence number of an incoming packet.
##
## The window keeps the last 64 sequence numbers, so a packet that was
## captured earlier is rejected instead of being read a second time.
static func accept_sequence(channel: Dictionary, sequence: int) -> bool:
	if sequence <= 0:
		return false
	var seen: Dictionary = channel.get("seen_sequences", {})
	var highest: int = int(channel.get("highest_sequence", 0))
	if seen.has(sequence):
		return false
	if highest > 0 and sequence <= highest - REPLAY_WINDOW:
		return false
	seen[sequence] = true
	if sequence > highest:
		highest = sequence
	for old_sequence: Variant in seen.keys():
		if int(old_sequence) <= highest - REPLAY_WINDOW:
			seen.erase(old_sequence)
	channel["highest_sequence"] = highest
	channel["seen_sequences"] = seen
	return true


## Derives the keys of the channel from the two shared secrets.
static func _derive_keys(
	ephemeral_secret: PackedByteArray,
	static_secret: PackedByteArray,
	challenge: PackedByteArray,
) -> Dictionary:
	if ephemeral_secret.is_empty() or static_secret.is_empty():
		return {}
	var input_key: PackedByteArray = PackedByteArray()
	input_key.append_array(ephemeral_secret)
	input_key.append_array(static_secret)
	var output_key: PackedByteArray = hkdf_sha256(
		input_key,
		challenge,
		HKDF_INFO.to_utf8_buffer(),
		KEY_SIZE * 2,
	)
	if output_key.size() != KEY_SIZE * 2:
		return {}
	return {
		"enc_key": output_key.slice(0, KEY_SIZE),
		"mac_key": output_key.slice(KEY_SIZE, KEY_SIZE * 2),
	}


## The key derivation of RFC 5869 on top of HMAC-SHA256.
static func hkdf_sha256(
	input_key: PackedByteArray,
	salt: PackedByteArray,
	info: PackedByteArray,
	length: int,
) -> PackedByteArray:
	var pseudo_random_key: PackedByteArray = _hmac(salt, input_key)
	var output: PackedByteArray = PackedByteArray()
	var previous: PackedByteArray = PackedByteArray()
	var block_index: int = 1
	while output.size() < length and block_index <= 255:
		var block_input: PackedByteArray = PackedByteArray()
		block_input.append_array(previous)
		block_input.append_array(info)
		block_input.append(block_index)
		var block: PackedByteArray = _hmac(pseudo_random_key, block_input)
		output.append_array(block)
		previous = block
		block_index += 1
	return output.slice(0, mini(length, output.size()))


## Encrypts a payload with AES-256-CBC and the padding of PKCS#7.
static func _encrypt(
	key: PackedByteArray,
	iv: PackedByteArray,
	plaintext: PackedByteArray,
) -> PackedByteArray:
	var padded: PackedByteArray = _pad(plaintext)
	if padded.is_empty():
		return PackedByteArray()
	var context: AESContext = AESContext.new()
	if context.start(AESContext.MODE_CBC_ENCRYPT, key, iv) != OK:
		return PackedByteArray()
	var cipher_text: PackedByteArray = context.update(padded)
	context.finish()
	return cipher_text


## Decrypts a payload with AES-256-CBC and removes the padding.
##
## The result is empty when the padding is broken, so a changed packet is
## never read as a valid one.
static func _decrypt(
	key: PackedByteArray,
	iv: PackedByteArray,
	cipher_text: PackedByteArray,
) -> PackedByteArray:
	if cipher_text.is_empty() or cipher_text.size() % 16 != 0:
		return PackedByteArray()
	var context: AESContext = AESContext.new()
	if context.start(AESContext.MODE_CBC_DECRYPT, key, iv) != OK:
		return PackedByteArray()
	var padded: PackedByteArray = context.update(cipher_text)
	context.finish()
	return _unpad(padded)


## Adds the padding of PKCS#7 to a payload.
static func _pad(plaintext: PackedByteArray) -> PackedByteArray:
	var padded: PackedByteArray = plaintext.duplicate()
	var padding_size: int = 16 - (padded.size() % 16)
	for _index: int in range(padding_size):
		padded.append(padding_size)
	return padded


## Removes the padding of PKCS#7 from a payload.
static func _unpad(padded: PackedByteArray) -> PackedByteArray:
	if padded.is_empty() or padded.size() % 16 != 0:
		return PackedByteArray()
	var padding_size: int = padded[padded.size() - 1]
	if padding_size < 1 or padding_size > 16 or padding_size > padded.size():
		return PackedByteArray()
	for index: int in range(padded.size() - padding_size, padded.size()):
		if padded[index] != padding_size:
			return PackedByteArray()
	return padded.slice(0, padded.size() - padding_size)


## The message authentication code of a packet.
static func _mac(
	mac_key: PackedByteArray,
	nonce: PackedByteArray,
	iv: PackedByteArray,
	cipher_text: PackedByteArray,
) -> PackedByteArray:
	var signed: PackedByteArray = PackedByteArray()
	signed.append_array(nonce)
	signed.append_array(iv)
	signed.append_array(cipher_text)
	return _hmac(mac_key, signed)


## The HMAC-SHA256 of a message.
static func _hmac(key: PackedByteArray, message: PackedByteArray) -> PackedByteArray:
	var context: HMACContext = HMACContext.new()
	context.start(HashingContext.HASH_SHA256, key)
	context.update(message)
	return context.finish()
