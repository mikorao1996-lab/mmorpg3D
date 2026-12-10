extends Node

## Loopback check of the protected channel and the accounts of the characters.
##
## The scenario walks through the whole life of an account: the client sets a
## password, the server keeps it as a hash, a wrong password is refused, an
## old secret is refused, a session without the key exchange is refused, a
## captured packet is refused, and a client with another pin of the server
## refuses the server.

const ServerListenerType: GDScript = preload("res://server/net/server_listener.gd")
const CharacterSessionServiceType: GDScript = preload("res://server/systems/character_session_service.gd")
const InMemoryRepositoryType: GDScript = preload("res://tests/support/in_memory_character_repository.gd")
const MemoryAccountRepositoryType: GDScript = preload("res://server/db/memory_account_repository.gd")
const ClientNetType: GDScript = preload("res://client/scripts/client_net.gd")
const CharacterIdentityType: GDScript = preload("res://client/scripts/character_identity.gd")
const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")
const ServerIdentityType: GDScript = preload("res://shared/protocol/server_identity.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")

const PORT: int = 7800
const PASSWORD: String = "the-password-of-the-character"
const WRONG_PASSWORD: String = "another-password"
const TIMEOUT_SECONDS: float = 120.0
const IDENTITY_PATHS: Array[String] = [
	"user://auth_loopback_a.json",
	"user://auth_loopback_b.json",
	"user://auth_loopback_c.json",
	"user://auth_loopback_d.json",
	"user://auth_loopback_e.json",
	"user://auth_loopback_f.json",
]

var _listener: RefCounted
var _repository: RefCounted
var _accounts: RefCounted
var _service: RefCounted
var _raw_peer: ENetMultiplayerPeer = null
var _raw_channel: Dictionary = {}
var _raw_key_pair: Dictionary = {}
var _raw_accepted_count: int = 0
var _raw_rejection_reason: String = ""
var _elapsed_seconds: float = 0.0


func _ready() -> void:
	_run()


## Drives the server and the raw peer while the scenario waits.
func _process(delta: float) -> void:
	_elapsed_seconds += delta
	if _listener != null:
		_listener.poll()
	if _raw_peer != null:
		_raw_peer.poll()
		_read_raw_packets()


func _run() -> void:
	_cleanup_identity_files()
	_accounts = MemoryAccountRepositoryType.new()
	_repository = InMemoryRepositoryType.new()
	_service = CharacterSessionServiceType.new(
		_repository,
		"starter",
		"warrior",
		Vector3.ZERO,
		100,
		_accounts,
	)
	_listener = ServerListenerType.new()
	_listener.set_character_service(_service)
	if not _listener.start(PORT):
		_fail("The server of the accounts did not start")
		return

	# The first login creates the character and stores the password of the
	# account as a hash.
	var first_login: Dictionary = await _login(IDENTITY_PATHS[0], "", "", PASSWORD)
	if not _is_accepted(first_login):
		_fail("The first login was refused: %s" % str(first_login.get("reason", "")))
		return
	var character_id: String = str(first_login.get("character_id", ""))
	var token: String = str(first_login.get("character_token", ""))
	if character_id.is_empty() or token.is_empty():
		_fail("The server did not issue an identity")
		return

	# The password of the account is not stored as it is.
	var account: Dictionary = _accounts.accounts.get(character_id, {})
	if account.is_empty():
		_fail("The server did not store an account for the character")
		return
	if str(account.get("password_hash", "")).contains(PASSWORD):
		_fail("The account holds the password as it is")
		return
	if str(account.get("password_salt", "")).is_empty():
		_fail("The account holds no salt")
		return
	if not PasswordHasherType.verify_password(
		PASSWORD,
		str(account.get("password_hash", "")),
		str(account.get("password_salt", "")),
		str(account.get("password_algo", "")),
	):
		_fail("The stored hash does not match the password")
		return
	var stored_character: Dictionary = _repository.characters.get(character_id, {})
	if str(stored_character.get("password", "")).contains(PASSWORD):
		_fail("The character holds the password as it is")
		return
	if not bool(stored_character.get("password_set", false)):
		_fail("The character does not know that it owns a password")
		return

	# A character belongs to one session at a time, so the first client
	# leaves before the next one logs in.
	await _logout(first_login)

	# The second login rotates the secret of the session.
	var second_login: Dictionary = await _login(IDENTITY_PATHS[1], character_id, token, PASSWORD)
	if not _is_accepted(second_login):
		_fail("The second login was refused: %s" % str(second_login.get("reason", "")))
		return
	var rotated_token: String = str(second_login.get("character_token", ""))
	if rotated_token.is_empty() or rotated_token == token:
		_fail("The server did not rotate the secret of the session")
		return

	await _logout(second_login)

	# The old secret does not open the character any more.
	var stale_login: Dictionary = await _login(IDENTITY_PATHS[2], character_id, token, PASSWORD)
	if _is_accepted(stale_login):
		_fail("An old secret opened the character")
		return
	if str(stale_login.get("reason", "")) != "identity_mismatch":
		_fail("The old secret was refused for the wrong reason: %s" % str(stale_login.get("reason", "")))
		return

	await _logout(stale_login)

	# A wrong password does not open the character.
	var wrong_login: Dictionary = await _login(IDENTITY_PATHS[3], character_id, rotated_token, WRONG_PASSWORD)
	if _is_accepted(wrong_login):
		_fail("A wrong password opened the character")
		return
	if str(wrong_login.get("reason", "")) != "password_mismatch":
		_fail("The wrong password was refused for the wrong reason: %s" % str(wrong_login.get("reason", "")))
		return

	await _logout(wrong_login)

	# The right password opens the character again.
	var third_login: Dictionary = await _login(IDENTITY_PATHS[4], character_id, rotated_token, PASSWORD)
	if not _is_accepted(third_login):
		_fail("The right password was refused: %s" % str(third_login.get("reason", "")))
		return
	# The third login rotated the secret of the session again.
	var third_token: String = str(third_login.get("character_token", ""))
	if third_token.is_empty():
		_fail("The server did not send a secret for the third login")
		return

	# A session without the key exchange is refused.
	var unprotected_reason: String = await _unprotected_session()
	if unprotected_reason != "secure_channel_required":
		_fail("An unprotected session was refused for the wrong reason: %s" % unprotected_reason)
		return

	# A packet that was captured earlier is refused.
	var replay_answers: int = await _replayed_packet()
	if replay_answers != 1:
		_fail("The server answered a captured packet again: %d answers" % replay_answers)
		return

	# A client with another pin of the server refuses the server.
	var pinned_reason: String = await _wrong_pin()
	if pinned_reason != "server_identity_mismatch":
		_fail("The client did not refuse the server: %s" % pinned_reason)
		return

	# The password of the account can be changed.
	var change_result: Dictionary = await _change_password(third_login)
	if not bool(change_result.get("accepted", false)):
		_fail("The server refused the change of the password: %s" % str(change_result.get("reason", "")))
		return
	await _logout(third_login)
	var old_password_login: Dictionary = await _login(IDENTITY_PATHS[5], character_id, third_token, PASSWORD)
	if _is_accepted(old_password_login):
		_fail("The old password opened the account after the change")
		return
	var new_password_login: Dictionary = await _login(IDENTITY_PATHS[5], character_id, third_token, "the-new-password")
	if not _is_accepted(new_password_login):
		_fail("The new password was refused: %s" % str(new_password_login.get("reason", "")))
		return

	_cleanup_identity_files()
	print("AUTH_LOOPBACK_OK")
	get_tree().quit(0)


## Logs a client in and waits for the answer of the server.
##
## The result carries the state of the client, the reason of a rejection, and
## the secret of the session that the server issued.
func _login(
	identity_path: String,
	character_id: String,
	character_token: String,
	password: String,
) -> Dictionary:
	var identity: RefCounted = CharacterIdentityType.new(identity_path)
	if not character_id.is_empty():
		identity.call("store", character_id, character_token, password)
	else:
		# A new character has no identifier yet, so the client only gets
		# the password of the scenario.
		identity.call("set_password", password)
	var client: Node = ClientNetType.new()
	add_child(client)
	client.identity_path = identity_path
	client.character_identity = identity

	var state: Dictionary = {
		"accepted": false,
		"reason": "",
		"client": client,
		"character_id": "",
		"character_token": "",
	}
	client.hello_accepted.connect(
		func(_protocol: int, _player_id: int) -> void: state["accepted"] = true
	)
	client.hello_rejected.connect(
		func(reason: String) -> void: state["reason"] = reason
	)
	var connect_error: Error = client.connect_to_server("127.0.0.1", PORT)
	if connect_error != OK:
		state["reason"] = "connect_failed"
		return state
	await _wait_for(
		func() -> bool: return bool(state["accepted"]) or not str(state["reason"]).is_empty()
	)
	if bool(state["accepted"]):
		var stored: RefCounted = client.character_identity
		state["character_id"] = str(stored.get("character_id"))
		state["character_token"] = str(stored.get("character_token"))
	return state


## Sends a handshake without the key exchange and waits for the answer.
##
## The server refuses a session that is not protected, so the answer is a
## rejection with the reason of the refusal.
func _unprotected_session() -> String:
	_raw_peer = ENetMultiplayerPeer.new()
	var create_error: Error = _raw_peer.create_client("127.0.0.1", PORT, 2)
	if create_error != OK:
		return "connect_failed"
	_raw_rejection_reason = ""
	_raw_accepted_count = 0
	await _wait_for(
		func() -> bool: return _raw_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	)
	var packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_HELLO,
		{"protocol": ProtocolConstantsType.PROTOCOL_VERSION},
		1,
	)
	_send_raw(packet)
	await _wait_for(func() -> bool: return not _raw_rejection_reason.is_empty())
	var reason: String = _raw_rejection_reason
	_close_raw_peer()
	return reason


## Sends a packet of the protected channel twice and counts the answers.
##
## The server keeps a window of the sequence numbers, so the second packet of
## the pair is a replay and has to be refused.
func _replayed_packet() -> int:
	_raw_peer = ENetMultiplayerPeer.new()
	var create_error: Error = _raw_peer.create_client("127.0.0.1", PORT, 2)
	if create_error != OK:
		return -1
	_raw_rejection_reason = ""
	_raw_accepted_count = 0
	_raw_channel = {}
	await _wait_for(
		func() -> bool: return _raw_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	)

	# The key exchange of the raw peer.
	_raw_key_pair = SecureChannelType.generate_key_pair()
	var exchange_packet: PackedByteArray = PacketCodecType.encode(
		ProtocolConstantsType.OPCODE_KEY_EXCHANGE,
		SecureChannelType.build_key_exchange(_raw_key_pair["public_key"]),
		1,
	)
	_send_raw(exchange_packet)
	await _wait_for(func() -> bool: return not _raw_channel.is_empty())
	if _raw_channel.is_empty():
		_close_raw_peer()
		return -1

	# The same protected packet, twice.
	var hello_packet: PackedByteArray = SecureChannelType.wrap_secure(
		PacketCodecType.build_envelope(
			ProtocolConstantsType.OPCODE_HELLO,
			{"protocol": ProtocolConstantsType.PROTOCOL_VERSION},
			5,
		),
		_raw_channel,
	)
	_send_raw(hello_packet)
	await _wait_for(func() -> bool: return _raw_accepted_count > 0)
	_send_raw(hello_packet)
	await _wait_seconds(1.0)
	var answers: int = _raw_accepted_count
	_close_raw_peer()
	return answers


## Connects a client that expects another identity of the server.
##
## The client checks the fingerprint of the key of the server against the
## pinned one, so a client with another pin refuses the connection.
func _wrong_pin() -> String:
	var client: Node = ClientNetType.new()
	add_child(client)
	client.identity_path = IDENTITY_PATHS[5]
	var wrong_fingerprint: PackedByteArray = PackedByteArray()
	wrong_fingerprint.resize(SecureChannelType.KEY_SIZE)
	client.set_expected_server_fingerprint(wrong_fingerprint)

	var state: Dictionary = {"reason": ""}
	client.hello_rejected.connect(
		func(reason: String) -> void: state["reason"] = reason
	)
	var connect_error: Error = client.connect_to_server("127.0.0.1", PORT)
	if connect_error != OK:
		return "connect_failed"
	await _wait_for(func() -> bool: return not str(state["reason"]).is_empty())
	client.disconnect_from_server()
	return str(state["reason"])


## Changes the password of the account of a client.
func _change_password(login: Dictionary) -> Dictionary:
	var client: Node = login.get("client")
	var state: Dictionary = {"accepted": false, "reason": "", "answered": false}
	client.password_change_completed.connect(
		func(accepted: bool, reason: String) -> void:
			state["accepted"] = accepted
			state["reason"] = reason
			state["answered"] = true
	)
	var change_error: Error = client.request_password_change(PASSWORD, "the-new-password")
	if change_error != OK:
		return {"accepted": false, "reason": "request_failed"}
	# The answer of the server has no reason when the change was accepted,
	# so the scenario waits for the answer itself.
	await _wait_for(func() -> bool: return bool(state["answered"]))
	return state


## Reads the packets of the raw peer.
func _read_raw_packets() -> void:
	while _raw_peer != null and _raw_peer.get_available_packet_count() > 0:
		var channel: int = _raw_peer.get_packet_channel()
		var packet: PackedByteArray = _raw_peer.get_packet()
		if channel != ProtocolConstantsType.EVENT_CHANNEL:
			continue
		if not _raw_channel.is_empty():
			var envelope: Dictionary = SecureChannelType.unwrap_secure(packet, _raw_channel)
			if envelope.is_empty():
				continue
			if int(envelope.get("opcode", 0)) == ProtocolConstantsType.OPCODE_HELLO_ACCEPTED:
				_raw_accepted_count += 1
			continue
		var plain: Dictionary = PacketCodecType.decode(packet)
		if plain.is_empty():
			continue
		var opcode: int = int(plain.get("opcode", 0))
		var payload: Dictionary = plain.get("payload", {})
		if opcode == ProtocolConstantsType.OPCODE_HELLO_REJECTED:
			_raw_rejection_reason = str(payload.get("reason", ""))
		elif opcode == ProtocolConstantsType.OPCODE_KEY_EXCHANGE_RESULT:
			_open_raw_channel(payload)


## Opens the protected channel of the raw peer.
func _open_raw_channel(payload: Dictionary) -> void:
	var identity: Dictionary = ServerIdentityType.load_identity()
	if identity.is_empty():
		return
	var keys: Dictionary = SecureChannelType.derive_client_keys(
		_raw_key_pair["private_key"],
		payload.get("server_ephemeral_public_key", PackedByteArray()),
		identity["server_public_key"],
		payload.get("server_challenge", PackedByteArray()),
	)
	if keys.is_empty():
		return
	_raw_channel = SecureChannelType.new_channel(keys["enc_key"], keys["mac_key"])


## Sends a packet with the raw peer.
func _send_raw(packet: PackedByteArray) -> void:
	if _raw_peer == null:
		return
	var server_peer: ENetPacketPeer = _raw_peer.get_peer(1)
	if server_peer == null:
		return
	server_peer.send(
		ProtocolConstantsType.to_transport_channel(ProtocolConstantsType.EVENT_CHANNEL),
		packet,
		ProtocolConstantsType.PACKET_FLAG_RELIABLE,
	)


## Closes the raw peer.
func _close_raw_peer() -> void:
	if _raw_peer != null:
		_raw_peer.close()
	_raw_peer = null
	_raw_channel = {}


## Closes the session of a client and waits for the release.
##
## A character belongs to one session at a time, so the client of the
## previous step has to leave before the next one logs in.
func _logout(login: Dictionary) -> void:
	var client: Node = login.get("client")
	if client != null:
		client.disconnect_from_server()
	await _wait_seconds(0.5)


## Reports whether the server accepted the login.
func _is_accepted(login: Dictionary) -> bool:
	return bool(login.get("accepted", false))


## Waits until the condition holds or the timeout passes.
func _wait_for(condition: Callable) -> bool:
	var deadline_ms: int = Time.get_ticks_msec() + int(TIMEOUT_SECONDS * 1000.0)
	while Time.get_ticks_msec() < deadline_ms:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


## Waits for the given time.
func _wait_seconds(seconds: float) -> void:
	var deadline_ms: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline_ms:
		await get_tree().process_frame


## Removes the identity files of the scenario.
func _cleanup_identity_files() -> void:
	for path: String in IDENTITY_PATHS:
		var directory: DirAccess = DirAccess.open("user://")
		if directory != null:
			directory.remove(path.get_file())


func _fail(message: String) -> void:
	push_error("AUTH_LOOPBACK_FAILED: %s" % message)
	_cleanup_identity_files()
	get_tree().quit(1)
