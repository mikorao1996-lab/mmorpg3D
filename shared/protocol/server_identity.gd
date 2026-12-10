class_name ServerIdentity
extends RefCounted

## The pinned identity of the server.
##
## The file `resources/data/server_identity.json` carries the long term
## public key of the server and the fingerprint of that key. The client
## compares the fingerprint of the key that the server sends during the key
## exchange with the pinned fingerprint, and it refuses the connection when
## the two differ.
##
## The pinned public key is also the key of the second Diffie-Hellman
## exchange of the handshake, so the client computes the keys of the channel
## with the pinned key and not with the key that arrived over the wire.

const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")

const IDENTITY_PATH: String = "res://resources/data/server_identity.json"
const KEY_SIZE: int = 32


## Reads the pinned identity of the server.
##
## The result carries `server_public_key` and `fingerprint`. It is empty
## when the file is missing, broken, or when the fingerprint does not match
## the key it belongs to.
static func load_identity() -> Dictionary:
	var file: FileAccess = FileAccess.open(IDENTITY_PATH, FileAccess.READ)
	if file == null:
		return {}
	var content: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(content)
	if not parsed is Dictionary:
		return {}
	var data: Dictionary = parsed
	var key_hex: String = str(data.get("server_public_key", ""))
	var fingerprint_hex: String = str(
		data.get("server_public_key_fingerprint_sha256", ""),
	)
	if key_hex.length() != KEY_SIZE * 2 or fingerprint_hex.length() != KEY_SIZE * 2:
		return {}
	var public_key: PackedByteArray = PackedByteArray(key_hex.hex_decode())
	var fingerprint: PackedByteArray = PackedByteArray(fingerprint_hex.hex_decode())
	if public_key.size() != KEY_SIZE or fingerprint.size() != KEY_SIZE:
		return {}
	# The fingerprint has to belong to the key, otherwise the file was
	# changed by hand and the pin cannot be trusted.
	if not SecureChannelType.fingerprint(public_key) == fingerprint:
		return {}
	return {
		"server_public_key": public_key,
		"fingerprint": fingerprint,
	}


## Reports whether a public key belongs to the pinned identity.
##
## The comparison is constant time, so a wrong server cannot be found by
## measuring the answer.
static func matches_pin(
	public_key: PackedByteArray,
	pinned_fingerprint: PackedByteArray,
) -> bool:
	if public_key.size() != KEY_SIZE or pinned_fingerprint.size() != KEY_SIZE:
		return false
	return Crypto.new().constant_time_compare(
		SecureChannelType.fingerprint(public_key),
		pinned_fingerprint,
	)
