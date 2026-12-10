class_name ServerKeyProvider
extends RefCounted

## The long term key pair of the server.
##
## The private key comes from the environment variable
## `MMORPG3D_SERVER_X25519_PRIVATE_KEY`, which holds 32 bytes as a hex
## string. Without the variable the server uses the development key of the
## repository, so the client and the server agree without any setup.
##
## A production server sets the variable and writes the fingerprint of its
## own key into `resources/data/server_identity.json`. The development key
## is public: everybody who reads the repository knows it, so it protects
## nothing but the local play against a listener in the middle.

const X25519Type: GDScript = preload("res://shared/protocol/x25519.gd")
const ServerIdentityType: GDScript = preload("res://shared/protocol/server_identity.gd")

const PRIVATE_KEY_VARIABLE: String = "MMORPG3D_SERVER_X25519_PRIVATE_KEY"
const KEY_SIZE: int = 32

## The development key of the repository.
##
## The fingerprint of its public key is written into
## `resources/data/server_identity.json`, so the client accepts it.
const DEVELOPMENT_PRIVATE_KEY_HEX: String = (
	"da31a30827d07a48b34612dc18c9302d8def5a3f52f9bf968283673ca6374dcf"
)


## Returns the long term key pair of the server.
##
## The result carries `private_key`, `public_key`, and `source`, which
## tells where the key came from. It is empty when the environment holds a
## key that is not 32 bytes long.
static func load_key_pair() -> Dictionary:
	var private_key_hex: String = str(
		OS.get_environment(PRIVATE_KEY_VARIABLE),
	).strip_edges()
	var source: String = "environment"
	if private_key_hex.is_empty():
		private_key_hex = DEVELOPMENT_PRIVATE_KEY_HEX
		source = "development"
	if private_key_hex.length() != KEY_SIZE * 2:
		return {}
	var private_key: PackedByteArray = PackedByteArray(private_key_hex.hex_decode())
	if private_key.size() != KEY_SIZE:
		return {}
	return {
		"private_key": private_key,
		"public_key": X25519Type.public_key_for(private_key),
		"source": source,
	}


## Reports whether the public key of the server is the pinned one.
##
## A server that runs with another key than the pinned one cannot be reached
## by a client that checks the pin, so the server reports the mismatch at the
## start instead of waiting for the connections that never come.
static func matches_pinned_identity(public_key: PackedByteArray) -> bool:
	var identity: Dictionary = ServerIdentityType.load_identity()
	if identity.is_empty():
		return false
	return ServerIdentityType.matches_pin(
		public_key,
		identity["fingerprint"],
	)
