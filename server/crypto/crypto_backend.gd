class_name CryptoBackend
extends RefCounted

## The backend of the arithmetic of the handshake.
##
## The login of a player costs about two seconds of arithmetic: the hash of
## the password with PBKDF2 and the scalar multiplications of X25519. The
## arithmetic of the project lives in two places:
##
## - the native module of C++ in `native/crypto`, which is constant time
##   and is much faster;
## - the GDScript of the project in `shared/protocol/x25519.gd` and in this
##   file, which is the fallback of a server without the build of the
##   module.
##
## Both implementations give the same bytes, so the choice of the backend
## does not change the protocol of version 11 and does not change the hashes
## in the database. The unit checks compare the two implementations byte by
## byte.
##
## The backend comes from the argument `--crypto-mode=` or from the
## environment variable `MMORPG3D_CRYPTO_MODE`, the same way the storage of
## the characters comes from `--db-mode=` and `MMORPG3D_DB_MODE`:
##
## - `auto` (the default) takes the native module when it is there and the
##   GDScript otherwise;
## - `native` asks for the native module and falls back to the GDScript when
##   the module is not there, so a missing build never keeps the server from
##   starting;
## - `gdscript` takes the GDScript of the project.
##
## The module is loaded in the thread of the server, before the pool of the
## threads of the handshake starts. The functions of the module are pure
## arithmetic, so the threads of the pool can call them.

const X25519Type: GDScript = preload("res://shared/protocol/x25519.gd")
const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")
const PROJECT_LOGGER: GDScript = preload("res://shared/logging/project_logger.gd")

## The modes of the backend.
const MODE_AUTO: String = "auto"
const MODE_NATIVE: String = "native"
const MODE_GDSCRIPT: String = "gdscript"

## The argument of the command line that sets the mode.
const MODE_ARGUMENT: String = "--crypto-mode="

## The environment variable that sets the mode.
const MODE_ENVIRONMENT: String = "MMORPG3D_CRYPTO_MODE"

## The path of the module of the project.
const EXTENSION_PATH: String = "res://native/crypto/crypto.gdextension"

## The name of the class of the module.
const NATIVE_CLASS: String = "NativeCrypto"

## The size of a key of the protocol.
const KEY_SIZE: int = 32

## The size of a block of PBKDF2 with HMAC-SHA256.
const PBKDF2_BLOCK_SIZE: int = 32

## The mode that was asked for.
static var _requested_mode: String = ""

## The module is registered and its functions can be called.
static var _native_loaded: bool = false


## Loads the module and reports the backend of the server.
##
## The result carries the mode that is used ("native" or "gdscript"), the
## mode that was asked for, and the state of the module. The server calls
## this in its own thread, before the pool of the threads of the handshake
## starts, so the module is loaded once and in one thread.
static func prepare() -> Dictionary:
	var requested: String = resolve_mode()
	var native: bool = false
	if requested != MODE_GDSCRIPT:
		native = native_module_loaded()
	var effective: String = MODE_GDSCRIPT
	if native:
		effective = MODE_NATIVE
	elif requested == MODE_NATIVE:
		PROJECT_LOGGER.log_error(
			"The native crypto module is not there; the server uses the GDScript implementation"
		)
	PROJECT_LOGGER.log_info(
		"Crypto backend: %s (asked for: %s)" % [effective, requested]
	)
	return {
		"mode": effective,
		"requested_mode": requested,
		"native": native,
	}


## Returns the mode that was asked for.
##
## The mode is read once, so the threads of the pool of the handshake see
## the same mode as the thread of the server.
static func resolve_mode() -> String:
	if not _requested_mode.is_empty():
		return _requested_mode
	_requested_mode = resolve_mode_from(
		OS.get_cmdline_args(),
		OS.get_cmdline_user_args(),
		OS.get_environment(MODE_ENVIRONMENT),
	)
	return _requested_mode


## Returns the mode for the given arguments and the given environment value.
##
## The mode comes from the arguments of the command line first and from the
## environment variable after them. The arguments are read from the user
## arguments and from the arguments of the engine, so the mode can be set
## in both ways: `godot --crypto-mode=gdscript` and `godot --
## --crypto-mode=gdscript` say the same thing. The user arguments win when
## both of them carry the mode, because they are the arguments of the
## program itself.
##
## The function takes the arguments and the value of the environment as its
## input, so the unit checks can cover every way of setting the mode.
static func resolve_mode_from(
	engine_arguments: PackedStringArray,
	user_arguments: PackedStringArray,
	environment_value: String,
) -> String:
	var argument_value: String = _read_argument_from(user_arguments, MODE_ARGUMENT)
	if argument_value.is_empty():
		argument_value = _read_argument_from(engine_arguments, MODE_ARGUMENT)
	if not argument_value.is_empty():
		return _normalize_mode(argument_value)
	var environment_mode: String = environment_value.strip_edges()
	if not environment_mode.is_empty():
		return _normalize_mode(environment_mode)
	return MODE_AUTO


## Reports whether the native module is registered and can be called.
##
## The module is loaded the first time this is asked for. The load happens
## in the thread of the server, so the threads of the pool of the handshake
## never load a library.
static func native_module_loaded() -> bool:
	if _native_loaded:
		return true
	if ClassDB.class_exists(NATIVE_CLASS):
		_native_loaded = true
		return true
	var error: int = GDExtensionManager.load_extension(EXTENSION_PATH)
	if error != OK:
		PROJECT_LOGGER.log_warning(
			"The native crypto module could not be loaded (%d)" % error
		)
		return false
	if not ClassDB.class_exists(NATIVE_CLASS):
		PROJECT_LOGGER.log_warning(
			"The native crypto module does not have the class %s" % NATIVE_CLASS
		)
		return false
	_native_loaded = true
	return true


## Reports whether the arithmetic runs in the native module.
##
## The mode `gdscript` always takes the GDScript of the project. The other
## modes take the native module when it is loaded.
static func use_native() -> bool:
	if resolve_mode() == MODE_GDSCRIPT:
		return false
	if _native_loaded:
		return true
	# The module is loaded in the thread of the server, so the threads of
	# the pool of the handshake never load a library.
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return false
	return native_module_loaded()


## Returns the backend of the arithmetic: "native" or "gdscript".
static func effective_mode() -> String:
	return MODE_NATIVE if use_native() else MODE_GDSCRIPT


## The public key of a private key of X25519.
##
## The result is empty when the private key is not 32 bytes long, or when
## the peer sent a public key of a point of a small order.
static func x25519_public_key(private_key: PackedByteArray) -> PackedByteArray:
	if use_native():
		return native_x25519_public_key(private_key)
	return gdscript_x25519_public_key(private_key)


## The shared secret of X25519.
##
## The result is empty when the peer sent a public key of a point of a small
## order: such a secret is the all zero secret and it protects nothing.
static func x25519_shared_secret(
	private_key: PackedByteArray,
	peer_public_key: PackedByteArray,
) -> PackedByteArray:
	if use_native():
		return native_x25519_shared_secret(private_key, peer_public_key)
	return gdscript_x25519_shared_secret(private_key, peer_public_key)


## The PBKDF2 of RFC 2898 with HMAC-SHA256.
##
## The result is empty when the number of the iterations is smaller than
## one or when the length of the key is not positive.
static func pbkdf2_sha256(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	key_length: int,
) -> PackedByteArray:
	if use_native():
		return native_pbkdf2_sha256(password, salt, iterations, key_length)
	return gdscript_pbkdf2_sha256(password, salt, iterations, key_length)


## Reports whether the native module can compute Argon2id.
##
## Argon2id is the memory hard function of RFC 9106 and it needs the native
## module of the project. The mode `gdscript` never takes it, so a server
## without the build of the module falls back to PBKDF2.
static func argon2id_available() -> bool:
	if resolve_mode() == MODE_GDSCRIPT:
		return false
	if _native_loaded:
		return true
	# The module is loaded in the thread of the server, so the threads of
	# the pool of the handshake never load a library.
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return false
	return native_module_loaded()


## The hash of a password with Argon2id.
##
## The result is empty when the native module is not there or when the
## parameters are not allowed, so the caller can fall back to PBKDF2.
static func argon2id(
	password: PackedByteArray,
	salt: PackedByteArray,
	memory_kib: int,
	time_cost: int,
	lanes: int,
	tag_length: int,
) -> PackedByteArray:
	if not argon2id_available():
		return PackedByteArray()
	return native_argon2id(
		password,
		salt,
		memory_kib,
		time_cost,
		lanes,
		tag_length,
	)


## The hash of a password with Argon2id in the native module.
static func native_argon2id(
	password: PackedByteArray,
	salt: PackedByteArray,
	memory_kib: int,
	time_cost: int,
	lanes: int,
	tag_length: int,
) -> PackedByteArray:
	if not native_module_loaded():
		return PackedByteArray()
	var result: Variant = ClassDB.class_call_static(
		NATIVE_CLASS,
		"argon2id",
		password,
		salt,
		memory_kib,
		time_cost,
		lanes,
		tag_length,
	)
	if result is PackedByteArray:
		return result
	return PackedByteArray()


## The public key of a private key of X25519 in the native module.
static func native_x25519_public_key(private_key: PackedByteArray) -> PackedByteArray:
	if not native_module_loaded():
		return PackedByteArray()
	var result: Variant = ClassDB.class_call_static(
		NATIVE_CLASS,
		"x25519_public_key",
		private_key,
	)
	if result is PackedByteArray:
		return result
	return PackedByteArray()


## The shared secret of X25519 in the native module.
static func native_x25519_shared_secret(
	private_key: PackedByteArray,
	peer_public_key: PackedByteArray,
) -> PackedByteArray:
	if not native_module_loaded():
		return PackedByteArray()
	var result: Variant = ClassDB.class_call_static(
		NATIVE_CLASS,
		"x25519_shared_secret",
		private_key,
		peer_public_key,
	)
	if result is PackedByteArray:
		return result
	return PackedByteArray()


## The PBKDF2 of RFC 2898 with HMAC-SHA256 in the native module.
static func native_pbkdf2_sha256(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	key_length: int,
) -> PackedByteArray:
	if not native_module_loaded():
		return PackedByteArray()
	var result: Variant = ClassDB.class_call_static(
		NATIVE_CLASS,
		"pbkdf2_sha256",
		password,
		salt,
		iterations,
		key_length,
	)
	if result is PackedByteArray:
		return result
	return PackedByteArray()


## The public key of a private key of X25519 in the GDScript of the project.
static func gdscript_x25519_public_key(private_key: PackedByteArray) -> PackedByteArray:
	return X25519Type.public_key_for(private_key)


## The shared secret of X25519 in the GDScript of the project.
static func gdscript_x25519_shared_secret(
	private_key: PackedByteArray,
	peer_public_key: PackedByteArray,
) -> PackedByteArray:
	return X25519Type.shared_secret(private_key, peer_public_key)


## The PBKDF2 of RFC 2898 with HMAC-SHA256 in the GDScript of the project.
##
## The bytes of the result are gathered in four words of 64 bits, so the loop
## does not walk the bytes of the hash one by one.
static func gdscript_pbkdf2_sha256(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	key_length: int,
) -> PackedByteArray:
	var output: PackedByteArray = PackedByteArray()
	var block_index: int = 1
	while output.size() < key_length:
		output.append_array(_pbkdf2_block(password, salt, iterations, block_index))
		block_index += 1
	return output.slice(0, key_length)


## Derives the keys of the channel of a client and the public key of the
## ephemeral key pair of the server.
##
## The keys are the keys of the protocol of version 11, so the client and
## the server derive the same keys in both backends.
static func derive_server_keys_with_ephemeral(
	server_ephemeral_private_key: PackedByteArray,
	server_static_private_key: PackedByteArray,
	client_public_key: PackedByteArray,
	challenge: PackedByteArray,
) -> Dictionary:
	var ephemeral_public_key: PackedByteArray = x25519_public_key(
		server_ephemeral_private_key,
	)
	if ephemeral_public_key.is_empty():
		return {}
	var ephemeral_secret: PackedByteArray = x25519_shared_secret(
		server_ephemeral_private_key,
		client_public_key,
	)
	var static_secret: PackedByteArray = x25519_shared_secret(
		server_static_private_key,
		client_public_key,
	)
	if ephemeral_secret.is_empty() or static_secret.is_empty():
		return {}
	var input_key: PackedByteArray = PackedByteArray()
	input_key.append_array(ephemeral_secret)
	input_key.append_array(static_secret)
	var output_key: PackedByteArray = SecureChannelType.hkdf_sha256(
		input_key,
		challenge,
		SecureChannelType.HKDF_INFO.to_utf8_buffer(),
		SecureChannelType.KEY_SIZE * 2,
	)
	if output_key.size() != SecureChannelType.KEY_SIZE * 2:
		return {}
	return {
		"enc_key": output_key.slice(0, SecureChannelType.KEY_SIZE),
		"mac_key": output_key.slice(
			SecureChannelType.KEY_SIZE,
			SecureChannelType.KEY_SIZE * 2,
		),
		"server_ephemeral_public_key": ephemeral_public_key,
	}


## The block of the PBKDF2 that belongs to a block index.
##
## The context of the HMAC is built once for the block and reused for every
## iteration of the loop. A context for every iteration is the part of the
## loop that does not scale over the threads of the worker pool: the engine
## builds the context of the digest in its own memory every time, and the
## threads of the pool fight for that memory. The bytes of the digest are
## the bytes of the HMAC-SHA256 of the standard, so the hash of a password
## does not change with this.
static func _pbkdf2_block(
	password: PackedByteArray,
	salt: PackedByteArray,
	iterations: int,
	block_index: int,
) -> PackedByteArray:
	var block_input: PackedByteArray = salt.duplicate()
	block_input.append((block_index >> 24) & 0xFF)
	block_input.append((block_index >> 16) & 0xFF)
	block_input.append((block_index >> 8) & 0xFF)
	block_input.append(block_index & 0xFF)

	var context: HMACContext = HMACContext.new()
	var u: PackedByteArray = _hmac(context, password, block_input)
	var word0: int = u.decode_u64(0)
	var word1: int = u.decode_u64(8)
	var word2: int = u.decode_u64(16)
	var word3: int = u.decode_u64(24)
	for _iteration: int in range(iterations - 1):
		u = _hmac(context, password, u)
		word0 ^= u.decode_u64(0)
		word1 ^= u.decode_u64(8)
		word2 ^= u.decode_u64(16)
		word3 ^= u.decode_u64(24)

	var result: PackedByteArray = PackedByteArray()
	result.resize(PBKDF2_BLOCK_SIZE)
	result.encode_u64(0, word0)
	result.encode_u64(8, word1)
	result.encode_u64(16, word2)
	result.encode_u64(24, word3)
	return result


## The HMAC-SHA256 of a message.
##
## The context of the engine does the work in its own code, so the hash of
## a password can run in the threads of the worker pool of the server. The
## context belongs to the block that uses it, and the block belongs to one
## thread, so no thread shares a context with another one.
static func _hmac(
	context: HMACContext,
	key: PackedByteArray,
	message: PackedByteArray,
) -> PackedByteArray:
	context.start(HashingContext.HASH_SHA256, key)
	context.update(message)
	return context.finish()


## Returns the value of an argument of a list of arguments.
static func _read_argument_from(arguments: PackedStringArray, prefix: String) -> String:
	for argument: String in arguments:
		if argument.begins_with(prefix):
			return argument.substr(prefix.length()).strip_edges()
	return ""


## Returns the mode of a text, or `auto` when the text names no mode.
static func _normalize_mode(value: String) -> String:
	match value.strip_edges().to_lower():
		MODE_NATIVE:
			return MODE_NATIVE
		MODE_GDSCRIPT:
			return MODE_GDSCRIPT
	return MODE_AUTO
