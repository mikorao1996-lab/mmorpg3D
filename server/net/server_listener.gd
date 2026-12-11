class_name ServerListener
extends RefCounted

signal player_authenticated(peer_id: int)
signal player_authorized(peer_id: int, character_id: String, restored_state: Dictionary)
signal player_disconnected(peer_id: int)
signal movement_intent(peer_id: int, input_direction: Vector2)
signal zone_transfer_requested(peer_id: int, zone_id: String)
signal ability_cast_requested(peer_id: int, ability_id: String, target_mob_id: String)
signal loot_pickup_requested(peer_id: int, drop_id: int)
signal equip_item_requested(peer_id: int, item_id: String)
signal unequip_item_requested(peer_id: int, slot_id: String)
signal use_item_requested(peer_id: int, item_id: String)
signal npc_interact_requested(peer_id: int, npc_id: String, action: String, quest_id: String)
signal trade_requested(
	peer_id: int,
	npc_id: String,
	action: String,
	item_id: String,
	quantity: int,
)
signal player_named(peer_id: int, player_name: String)
signal chat_requested(peer_id: int, channel: String, text: String)
signal party_requested(peer_id: int, action: String, target_peer_id: int)

const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const PacketCodecType: GDScript = preload("res://shared/protocol/packet_codec.gd")
const SecureChannelType: GDScript = preload("res://shared/protocol/secure_channel.gd")
const ServerKeyProviderType: GDScript = preload("res://server/net/server_key_provider.gd")
const PROJECT_LOGGER: GDScript = preload("res://shared/logging/project_logger.gd")
const CryptoJobsType: GDScript = preload("res://server/crypto/crypto_jobs.gd")
const SessionLivenessType: GDScript = preload("res://server/net/session_liveness.gd")

## The number of clients the server accepts at the same time.
##
## A client that comes back after a broken connection opens a new connection
## before the server noticed the loss of the old one, so the number of the
## connections of the server grows for a moment. The limit leaves room for
## that moment, so a storm of reconnects does not fill the server with
## refused connections.
const MAX_CLIENTS: int = 128

## The kinds of the jobs the listener waits for.
##
## The job of the key exchange derives the keys of the channel, the job of
## the handshake checks the password of a character, and the job of the
## password change writes a new password.
const JOB_KEY_EXCHANGE: String = "key_exchange"
const JOB_AUTHENTICATE: String = "authenticate"
const JOB_PASSWORD_CHANGE: String = "password_change"
const JOB_ACCOUNT: String = "account"

## The actions of a job of an account.
const ACCOUNT_ACTION_REGISTER: String = "register"
const ACCOUNT_ACTION_LOGIN: String = "login"

var peer: ENetMultiplayerPeer
var sessions: Dictionary = {}
var started: bool = false
var character_service: RefCounted = null
## The service of the logins of the players.
##
## The service is empty when the server runs without a database of the
## logins, and then the screen of the client cannot log a player in.
var account_service: RefCounted = null
## The long term key pair of the server.
##
## The key belongs to the identity of the server, so every client that
## pins that identity can check that it talks to the right server.
var _server_static_key: Dictionary = {}
## The pool of the threads that do the heavy arithmetic of the handshake.
##
## The pool is empty when the server runs without one, and then the
## arithmetic of a handshake runs in the thread of the server.
var _crypto_pool: RefCounted = null
## The jobs of the pool that wait for their result.
##
## The key of the map is the id of the job, and the value carries the peer
## the job belongs to and the kind of the job.
var _pending_jobs: Dictionary = {}
## The liveness of the sessions of the server.
##
## The liveness tells the server which sessions stopped talking, so the
## server can ask them whether they are still there and release the ones
## that do not answer.
var _liveness: RefCounted = SessionLivenessType.new()
## The releases of the sessions of the server.
##
## Every release carries the identifier of the character, the reason of it,
## and the moment of it, so a check of the server can see why a character
## was released.
var _session_releases: Array[Dictionary] = []
## The number of the questions the server asked the clients.
var _questions_asked: int = 0
## The peers that left and wait for the packets of their connection.
##
## The transport reports the loss of a connection before the packets of that
## connection are read, so the goodbye of a client would be lost. The
## cleanup of the session waits for the packets of the connection.
var _disconnected_peers: Array[int] = []


## Sets the service that resolves the identity of a handshake.
##
## Without the service the server keeps the session-only behaviour: the
## character lives in the memory of the session and is gone after a reconnect.
func set_character_service(service: RefCounted) -> void:
	character_service = service
	if _crypto_pool != null:
		character_service.call("set_crypto_pool", _crypto_pool)
	# The service asks the listener about the sessions of the server, so a
	# character of a client that is gone can be opened again.
	character_service.call("set_session_probe", Callable(self, "_probe_stale_session"))


## Reports whether the session that holds a character is gone.
##
## The client of a session sends a keepalive every second, so a session that
## is quiet for a moment belongs to a client that lost its connection. The
## server asks such a client whether it is still there and waits for the
## answer, and it releases the session only when the answer does not come.
## The progress of the character is stored before the session is released, so
## a player that comes back after a broken connection enters the world with
## the state of the old session.
func _probe_stale_session(character_id: String, peer_id: int) -> bool:
	if character_service == null:
		return false
	var owner_id: int = int(character_service.call("session_owner", character_id))
	if owner_id < 0 or owner_id == peer_id:
		return false
	var owner_session: RefCounted = sessions.get(owner_id)
	if owner_session == null:
		# The session of the peer is gone, so the claim of the character is
		# stale and has to go.
		character_service.call("release_session", character_id)
		return true
	# The session of the peer is still there. The server asks it whether
	# it is alive when it stopped talking, and the session is released when
	# the answer does not come. A session that answers keeps the character
	# of the session.
	var silence_seconds: float = float(
		Time.get_ticks_msec() - int(owner_session.get("last_activity_ms"))
	) / 1000.0
	if silence_seconds < SessionLivenessType.SILENCE_SECONDS:
		return false
	_ask_session(owner_session, owner_id)
	return false


## Asks a quiet session whether it is still there.
##
## The question goes to the client of the session, and the client answers it
## at once. A session that answers keeps its character, so two sessions
## never hold the same character at the same time.
func _ask_session(session: RefCounted, peer_id: int) -> void:
	if not bool(session.get("secure_ready")):
		# The client of the session cannot read a protected question yet,
		# so the server waits for the transport.
		return
	if bool(_liveness.call("is_waiting", peer_id)):
		return
	var now_ms: int = Time.get_ticks_msec()
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_PING,
		{"nonce": str(now_ms)},
	)
	if send_error != OK:
		return
	_liveness.call("ask", peer_id, now_ms)
	_questions_asked += 1
	PROJECT_LOGGER.log_info(
		"Peer %d is silent for %.2f s, the server asks it whether it is still there"
		% [
			peer_id,
			float(now_ms - int(session.get("last_activity_ms"))) / 1000.0,
		]
	)


## Asks the sessions that stopped talking whether they are still there.
##
## The check runs with every poll of the server, so a client that lost its
## connection is noticed in a moment. The client does not hold its character
## and its place on the server for the timeout of the transport, so a player
## that comes back enters the world without waiting.
func _check_liveness() -> void:
	var now_ms: int = Time.get_ticks_msec()
	var gone_peers: Array[int] = []
	for peer_id: int in sessions:
		var session: RefCounted = sessions[peer_id]
		if not bool(session.get("authenticated")):
			continue
		var state: String = str(_liveness.call(
			"evaluate",
			peer_id,
			int(session.get("last_activity_ms")),
			now_ms,
		))
		if state == SessionLivenessType.STATE_ASK:
			_ask_session(session, peer_id)
			continue
		if state == SessionLivenessType.STATE_GONE:
			gone_peers.append(peer_id)
	for peer_id: int in gone_peers:
		var gone_session: RefCounted = sessions.get(peer_id)
		if gone_session == null:
			continue
		_release_dead_session(
			peer_id,
			str(gone_session.get("character_id")),
			now_ms,
		)


## Releases the session of a client that did not answer the question of the
## server.
##
## The world stores the progress of the character before the session is
## released, so the new client gets the state of the old session.
func _release_dead_session(peer_id: int, character_id: String, now_ms: int) -> void:
	var session: RefCounted = sessions.get(peer_id)
	var silence_seconds: float = 0.0
	if session != null:
		silence_seconds = float(
			now_ms - int(session.get("last_activity_ms"))
		) / 1000.0
	_log_session_release(peer_id, character_id, "no_answer", silence_seconds)
	if session != null and bool(session.get("authenticated")):
		player_disconnected.emit(peer_id)
	if character_service != null and not character_id.is_empty():
		character_service.call("release_session", character_id)
	sessions.erase(peer_id)
	_liveness.call("forget", peer_id)
	_drop_pending_jobs(peer_id)
	if peer != null:
		peer.disconnect_peer(peer_id)


## Releases the session of a client that says goodbye.
##
## The client says goodbye before it closes the connection, so the server
## stores the progress of the character at once and does not wait for the
## timeout of the transport.
func _handle_logout(session: RefCounted, peer_id: int) -> void:
	var character_id: String = str(session.get("character_id"))
	_log_session_release(peer_id, character_id, "logout", 0.0)
	if bool(session.get("authenticated")):
		player_disconnected.emit(peer_id)
	if character_service != null and not character_id.is_empty():
		character_service.call("release_session", character_id)
	sessions.erase(peer_id)
	_liveness.call("forget", peer_id)
	_drop_pending_jobs(peer_id)


## Writes the release of a session into the log of the server.
##
## The line carries the identifier of the character, the moment of the
## release, and the reason of it, so the numbers of the load test can be
## put together with the numbers of the clients: the delay of a reconnect
## is measured from the moment the client lost its connection to the moment
## the server released the character.
func _log_session_release(
	peer_id: int,
	character_id: String,
	reason: String,
	silence_seconds: float,
) -> void:
	var at_unix: float = Time.get_unix_time_from_system()
	_session_releases.append({
		"peer_id": peer_id,
		"character_id": character_id,
		"reason": reason,
		"at_unix": at_unix,
		"silence_seconds": silence_seconds,
	})
	PROJECT_LOGGER.log_info(
		"Session release: character=%s peer=%d reason=%s at_unix=%.3f silence_s=%.2f"
		% [
			character_id,
			peer_id,
			reason,
			at_unix,
			silence_seconds,
		]
	)


## Returns the releases of the sessions of the server.
func get_session_releases() -> Array[Dictionary]:
	return _session_releases


## Returns the number of the questions the server asked the clients.
func get_questions_asked() -> int:
	return _questions_asked


## Sets the service that owns the logins of the players.
##
## The service of the characters opens the characters, and the service of the
## accounts owns the logins and the list of the characters of a login.
func set_account_service(service: RefCounted) -> void:
	account_service = service
	if _crypto_pool != null and account_service != null:
		account_service.call("set_crypto_pool", _crypto_pool)


## Sets the pool of the threads that do the heavy arithmetic of the
## handshake.
##
## The pool belongs to the server, and the service of the characters takes
## it as well, so the hash of a password runs in a thread of the pool and
## not in the thread of the server.
func set_crypto_pool(pool: RefCounted) -> void:
	_crypto_pool = pool
	if character_service != null:
		character_service.call("set_crypto_pool", pool)
	if account_service != null:
		account_service.call("set_crypto_pool", pool)


func start(port: int = ProtocolConstantsType.SERVER_PORT) -> bool:
	if _server_static_key.is_empty():
		_server_static_key = _load_server_key()
		if _server_static_key.is_empty():
			push_error("The server has no long term key for the protected channel")
			return false
	peer = ENetMultiplayerPeer.new()
	var error: Error = peer.create_server(port, MAX_CLIENTS, 2, 0, 0)
	if error != OK:
		push_error("Failed to start ENet server: %s" % error)
		return false
	peer.peer_disconnected.connect(_on_peer_disconnected)
	started = true
	print("[INFO] ENet server listening on port %d" % port)
	return true


func poll() -> void:
	if not started:
		return
	peer.poll()
	while peer.get_available_packet_count() > 0:
		var peer_id: int = peer.get_packet_peer()
		var channel: int = peer.get_packet_channel()
		var packet: PackedByteArray = peer.get_packet()
		handle_packet(peer_id, channel, packet)

	_release_disconnected_peers()

	_poll_crypto_jobs()
	_check_liveness()

	var now_ms: int = Time.get_ticks_msec()
	var timed_out_peers: Array[int] = []
	for peer_id: int in sessions:
		var session: RefCounted = sessions[peer_id]
		if session.is_handshake_timed_out(now_ms):
			timed_out_peers.append(peer_id)
	for peer_id: int in timed_out_peers:
		var timeout_session: RefCounted = sessions[peer_id]
		timeout_session.peer.peer_disconnect_now(0)
		sessions.erase(peer_id)
		push_warning("Handshake timeout for peer %d" % peer_id)


func handle_packet(peer_id: int, channel: int, packet: PackedByteArray) -> void:
	if not sessions.has(peer_id):
		var packet_peer: ENetPacketPeer = peer.get_peer(peer_id)
		if packet_peer == null:
			return
		sessions[peer_id] = load("res://server/net/server_session.gd").new(packet_peer)

	var session: RefCounted = sessions[peer_id]
	if channel != ProtocolConstantsType.EVENT_CHANNEL:
		push_warning("Rejected packet on invalid channel from peer %d" % peer_id)
		return
	if not session.accept_packet(Time.get_ticks_msec()):
		push_warning("Rate limit exceeded for peer %d" % peer_id)
		return
	# The session got a packet, so it is alive.
	session.touch_activity(Time.get_ticks_msec())

	var envelope: Dictionary = {}
	if session.secure_ready:
		envelope = SecureChannelType.unwrap_secure(packet, session.secure_channel)
		if envelope.is_empty():
			push_warning(
				"Rejected protected packet from peer %d: %s"
				% [peer_id, str(session.secure_channel.get("reject_reason", "unknown"))]
			)
			return
	else:
		# Before the channel is open, the only packet the server accepts is
		# the key exchange. Every other packet is an unprotected session,
		# and the server refuses it.
		envelope = PacketCodecType.decode(packet)
		if envelope.is_empty():
			return
		if envelope["opcode"] != ProtocolConstantsType.OPCODE_KEY_EXCHANGE:
			session.send(
				ProtocolConstantsType.OPCODE_HELLO_REJECTED,
				{"reason": "secure_channel_required"},
			)
			push_warning("Rejected unprotected packet from peer %d" % peer_id)
			return

	var opcode: int = envelope["opcode"]
	var payload: Dictionary = envelope["payload"]
	if opcode == ProtocolConstantsType.OPCODE_KEY_EXCHANGE:
		handle_key_exchange(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_HELLO:
		handle_hello(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_KEEPALIVE:
		if session.secure_ready:
			# The keepalive is allowed as soon as the protected channel is
			# open: the client waits on the screen of the login before it
			# enters the world, and the session has to stay alive.
			session.keepalives_received += 1
			session.send(ProtocolConstantsType.OPCODE_KEEPALIVE_ACK)
		else:
			push_warning("Keepalive before the protected channel from peer %d" % peer_id)
	elif opcode == ProtocolConstantsType.OPCODE_PING:
		# The server asks whether the client is still there, so the client
		# answers at once. The answer tells the server that the session is
		# alive, so the server keeps the character of the session.
		_liveness.call("answered", peer_id)
		session.send(
			ProtocolConstantsType.OPCODE_PONG,
			{"nonce": str(payload.get("nonce", ""))},
		)
	elif opcode == ProtocolConstantsType.OPCODE_PONG:
		# The client answered the question of the server, so the session is
		# alive and the server does not release the character of the session.
		_liveness.call("answered", peer_id)
	elif opcode == ProtocolConstantsType.OPCODE_LOGOUT:
		_handle_logout(session, peer_id)
	elif opcode == ProtocolConstantsType.OPCODE_MOVE_INPUT:
		handle_movement_intent(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_ZONE_TRANSFER:
		handle_zone_transfer(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_ABILITY_CAST:
		handle_ability_cast(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_LOOT_PICKUP:
		handle_loot_pickup(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_EQUIP_ITEM:
		handle_equip_item(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_UNEQUIP_ITEM:
		handle_unequip_item(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_USE_ITEM:
		handle_use_item(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_NPC_INTERACT:
		handle_npc_interact(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_TRADE_REQUEST:
		handle_trade_request(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_CHAT_SAY_REQUEST:
		handle_chat_request(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_PARTY_REQUEST:
		handle_party_request(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_PASSWORD_CHANGE:
		handle_password_change(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_ACCOUNT_REGISTER:
		handle_account_register(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN:
		handle_account_login(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_CHARACTER_SELECT:
		handle_character_select(session, peer_id, payload)
	elif opcode == ProtocolConstantsType.OPCODE_CHARACTER_CREATE:
		handle_character_create(session, peer_id, payload)
	else:
		push_warning("Unknown opcode %d from peer %d" % [opcode, peer_id])


## Handles the key exchange of a client.
##
## The client sends its public key, and the server answers with its
## ephemeral public key, its long term public key, and a challenge. The
## two sides derive the keys of the channel from the two shared secrets.
##
## The answer travels in the clear, because the client needs it to derive
## the keys. It holds no secret of the channel itself.
func handle_key_exchange(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if session.secure_ready:
		push_warning("Rejected a second key exchange from peer %d" % peer_id)
		return
	var client_public_key_value: Variant = payload.get("client_public_key")
	if not client_public_key_value is PackedByteArray:
		session.send(ProtocolConstantsType.OPCODE_HELLO_REJECTED, {"reason": "invalid_key_exchange"})
		push_warning("Rejected malformed key exchange from peer %d" % peer_id)
		return
	var client_public_key: PackedByteArray = client_public_key_value
	if client_public_key.size() != SecureChannelType.KEY_SIZE:
		session.send(ProtocolConstantsType.OPCODE_HELLO_REJECTED, {"reason": "invalid_key_exchange"})
		push_warning("Rejected malformed key exchange from peer %d" % peer_id)
		return

	# The random numbers of the engine are made in this thread, so the
	# random source of the engine stays in the thread of the server.
	var ephemeral_private_key: PackedByteArray = Crypto.new().generate_random_bytes(
		SecureChannelType.KEY_SIZE,
	)
	var challenge: PackedByteArray = Crypto.new().generate_random_bytes(
		SecureChannelType.CHALLENGE_SIZE,
	)
	if _crypto_pool == null:
		# Without a pool the arithmetic of the exchange runs in this thread.
		var keys: Dictionary = SecureChannelType.derive_server_keys_with_ephemeral(
			ephemeral_private_key,
			_server_static_key["private_key"],
			client_public_key,
			challenge,
		)
		if keys.is_empty():
			session.send(
				ProtocolConstantsType.OPCODE_HELLO_REJECTED,
				{"reason": "key_exchange_failed"},
			)
			push_warning("Rejected key exchange of peer %d: the shared secret is empty" % peer_id)
			return
		_open_channel_and_answer(session, peer_id, keys, challenge)
		return

	# The arithmetic of the exchange runs in a thread of the pool, so the
	# main thread of the server keeps reading the packets of the clients.
	var job_id: int = int(_crypto_pool.call("submit", CryptoJobsType.KIND_KEY_EXCHANGE, {
		"ephemeral_private_key": ephemeral_private_key,
		"server_static_private_key": _server_static_key["private_key"],
		"client_public_key": client_public_key,
		"challenge": challenge,
	}))
	_pending_jobs[job_id] = {"peer_id": peer_id, "kind": JOB_KEY_EXCHANGE}


## Opens the protected channel and answers the key exchange.
##
## The answer travels in the clear, because the client needs it to derive
## the keys. It holds no secret of the channel itself.
func _open_channel_and_answer(
	session: RefCounted,
	peer_id: int,
	keys: Dictionary,
	challenge: PackedByteArray,
) -> void:
	session.open_secure_channel(keys["enc_key"], keys["mac_key"])
	var answer: Dictionary = SecureChannelType.build_key_exchange_result(
		keys["server_ephemeral_public_key"],
		_server_static_key["public_key"],
		challenge,
	)
	var send_error: Error = session.send_plain(
		ProtocolConstantsType.OPCODE_KEY_EXCHANGE_RESULT,
		answer,
	)
	if send_error != OK:
		push_warning("Failed to send the key exchange answer to peer %d: %s" % [peer_id, send_error])


## Answers the key exchange of a client with the keys of a job of the pool.
func _finish_key_exchange(peer_id: int, worker_result: Dictionary) -> void:
	if not sessions.has(peer_id):
		return
	var session: RefCounted = sessions[peer_id]
	if not bool(worker_result.get("ok", false)):
		session.send(
			ProtocolConstantsType.OPCODE_HELLO_REJECTED,
			{"reason": "key_exchange_failed"},
		)
		push_warning("Rejected key exchange of peer %d: the shared secret is empty" % peer_id)
		return
	var keys: Dictionary = worker_result.get("result", {})
	_open_channel_and_answer(session, peer_id, keys, keys.get("challenge", PackedByteArray()))

## Reads the long term key of the server.
##
## The key comes from the environment, and the development key of the
## repository is the fallback. A server whose key is not the pinned one
## cannot be reached by a client that checks the pin, so the server says
## it at the start instead of waiting for connections that never come.
func _load_server_key() -> Dictionary:
	var key_pair: Dictionary = ServerKeyProviderType.load_key_pair()
	if key_pair.is_empty():
		return {}
	if not ServerKeyProviderType.matches_pinned_identity(key_pair["public_key"]):
		PROJECT_LOGGER.log_warning(
			"The long term key of the server does not match the pinned identity "
			+ "in resources/data/server_identity.json"
		)
	return key_pair


## Handles the handshake of a client.
##
## With a character service the handshake carries the identity of the
## character: the client sends the identifier and the secret it owns, and the
## server answers with the stored progress. Without the service the character
## is session-only and the handshake only carries the display name.
func handle_hello(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	var client_version: Variant = payload.get("protocol", -1)
	if client_version is not int or client_version != ProtocolConstantsType.PROTOCOL_VERSION:
		session.send(ProtocolConstantsType.OPCODE_HELLO_REJECTED, {"reason": "protocol_mismatch"})
		push_warning("Rejected protocol mismatch")
		return

	var first_handshake: bool = not session.authenticated
	var name_value: Variant = payload.get("name", "")
	var requested_name: String = ""
	if name_value is String and not name_value.strip_edges().is_empty():
		requested_name = name_value

	if character_service == null:
		session.authenticated = true
		if first_handshake:
			player_authenticated.emit(peer_id)
			if not requested_name.is_empty():
				session.player_name = requested_name
				player_named.emit(peer_id, requested_name)
		_send_hello_accepted(session, peer_id, "", "")
		return

	if _has_pending_job(peer_id):
		# The handshake of this peer already runs in a thread of the pool.
		push_warning("Ignored a second handshake of peer %d" % peer_id)
		return

	var character_id_value: Variant = payload.get("character_id", "")
	var character_token_value: Variant = payload.get("character_token", "")
	var password_value: Variant = payload.get("password", "")
	var started: Dictionary = character_service.call(
		"authenticate_async",
		str(character_id_value),
		str(character_token_value),
		requested_name,
		str(password_value),
		peer_id,
	)
	if bool(started.get("pending", false)):
		# The hash of the password runs in a thread of the pool, and the
		# handshake finishes when the result of the job comes back.
		var job_id: int = int(started.get("job_id", -1))
		_pending_jobs[job_id] = {"peer_id": peer_id, "kind": JOB_AUTHENTICATE}
		return
	_finish_hello(session, peer_id, started.get("result", {}), requested_name)


## Finishes the handshake of a client.
##
## The result of the authentication comes from a thread of the pool when
## the password needed a hash, and the session is opened here in the thread
## of the server.
func _finish_hello(
	session: RefCounted,
	peer_id: int,
	authentication: Dictionary,
	requested_name: String = "",
) -> void:
	if not bool(authentication.get("ok", false)):
		var reason: String = str(authentication.get("reason", "identity_error"))
		session.send(ProtocolConstantsType.OPCODE_HELLO_REJECTED, {"reason": reason})
		push_warning("Rejected handshake of peer %d: %s" % [peer_id, reason])
		return

	var character_id: String = str(authentication.get("character_id", ""))
	var character_name: String = str(authentication.get("character_name", requested_name))
	# A client that authenticates a second time with the same identity owns
	# the session already, so the claim of the session is no conflict. The
	# second handshake is the setup of the password of the character.
	var opened: Dictionary = _open_character_session(
		session,
		peer_id,
		character_id,
		character_name,
		authentication.get("state", {}),
	)
	if not bool(opened.get("ok", false)):
		var claim_reason: String = str(opened.get("reason", "character_in_use"))
		session.send(ProtocolConstantsType.OPCODE_HELLO_REJECTED, {"reason": claim_reason})
		push_warning("Rejected handshake of peer %d: %s" % [peer_id, claim_reason])
		return
	_send_hello_accepted(
		session,
		peer_id,
		character_id,
		str(authentication.get("character_token", "")),
		bool(authentication.get("password_setup_required", false)),
	)

## Sends the accepted handshake to a client.
##
## The token is only sent when the server issued it, so a client that already
## owns a character never receives its secret again.
func _send_hello_accepted(
	session: RefCounted,
	peer_id: int,
	character_id: String,
	character_token: String,
	password_setup_required: bool = false,
) -> void:
	var send_error: Error = session.send(ProtocolConstantsType.OPCODE_HELLO_ACCEPTED, {
		"protocol": ProtocolConstantsType.PROTOCOL_VERSION,
		"player_id": peer_id,
		"character_id": character_id,
		"character_token": character_token,
		"password_setup_required": password_setup_required,
	})
	if send_error != OK:
		push_warning("Failed to send hello response to peer %d: %s" % [peer_id, send_error])


func handle_movement_intent(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Movement intent before authentication from peer %d" % peer_id)
		return
	var input_value: Variant = payload.get("direction")
	if not input_value is Vector2:
		push_warning("Rejected malformed movement intent from peer %d" % peer_id)
		return
	movement_intent.emit(peer_id, input_value)


func handle_zone_transfer(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Zone transfer before authentication from peer %d" % peer_id)
		return
	var zone_id_value: Variant = payload.get("zone_id")
	if zone_id_value is not String or zone_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed zone transfer from peer %d" % peer_id)
		return
	PROJECT_LOGGER.log_info(
		"Peer %d asked for the zone %s" % [peer_id, str(zone_id_value)]
	)
	zone_transfer_requested.emit(peer_id, zone_id_value)


func handle_ability_cast(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Ability cast before authentication from peer %d" % peer_id)
		return
	var ability_id_value: Variant = payload.get("ability_id")
	var target_mob_id_value: Variant = payload.get("target_mob_id")
	if (
		ability_id_value is not String
		or ability_id_value.strip_edges().is_empty()
		or target_mob_id_value is not String
		or target_mob_id_value.strip_edges().is_empty()
	):
		push_warning("Rejected malformed ability cast from peer %d" % peer_id)
		return
	ability_cast_requested.emit(peer_id, ability_id_value, target_mob_id_value)


func handle_loot_pickup(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Loot pickup before authentication from peer %d" % peer_id)
		return
	var drop_id_value: Variant = payload.get("drop_id", null)
	if drop_id_value is not int or drop_id_value < 1:
		push_warning("Rejected malformed loot pickup from peer %d" % peer_id)
		return
	loot_pickup_requested.emit(peer_id, drop_id_value)


func handle_equip_item(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Equipment request before authentication from peer %d" % peer_id)
		return
	var item_id_value: Variant = payload.get("item_id")
	if item_id_value is not String or item_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed equip request from peer %d" % peer_id)
		return
	equip_item_requested.emit(peer_id, item_id_value)


func handle_unequip_item(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Equipment request before authentication from peer %d" % peer_id)
		return
	var slot_id_value: Variant = payload.get("slot_id")
	if slot_id_value is not String or slot_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed unequip request from peer %d" % peer_id)
		return
	unequip_item_requested.emit(peer_id, slot_id_value)


func handle_use_item(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Item use before authentication from peer %d" % peer_id)
		return
	var item_id_value: Variant = payload.get("item_id")
	if item_id_value is not String or item_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed item use request from peer %d" % peer_id)
		return
	use_item_requested.emit(peer_id, item_id_value)


func handle_npc_interact(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("NPC interaction before authentication from peer %d" % peer_id)
		return
	var npc_id_value: Variant = payload.get("npc_id")
	var action_value: Variant = payload.get("action")
	var quest_id_value: Variant = payload.get("quest_id", "")
	if npc_id_value is not String or npc_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed NPC interaction from peer %d" % peer_id)
		return
	if action_value is not String or action_value.strip_edges().is_empty():
		push_warning("Rejected malformed NPC interaction action from peer %d" % peer_id)
		return
	if quest_id_value is not String:
		push_warning("Rejected malformed NPC interaction quest id from peer %d" % peer_id)
		return
	npc_interact_requested.emit(
		peer_id,
		npc_id_value,
		action_value,
		quest_id_value,
	)


## Handles a trade request.
##
## The request only names the NPC, the action, the item, and the quantity. The
## price is never part of the request: the server reads it from the vendor
## registry, so a client cannot change what an item costs.
func handle_trade_request(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Trade request before authentication from peer %d" % peer_id)
		return
	var npc_id_value: Variant = payload.get("npc_id")
	var action_value: Variant = payload.get("action")
	var item_id_value: Variant = payload.get("item_id")
	var quantity_value: Variant = payload.get("quantity", 1)
	if npc_id_value is not String or npc_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed trade request from peer %d" % peer_id)
		return
	if action_value is not String or action_value.strip_edges().is_empty():
		push_warning("Rejected malformed trade action from peer %d" % peer_id)
		return
	if item_id_value is not String or item_id_value.strip_edges().is_empty():
		push_warning("Rejected malformed trade item from peer %d" % peer_id)
		return
	if quantity_value is not int or quantity_value < 1:
		push_warning("Rejected malformed trade quantity from peer %d" % peer_id)
		return
	trade_requested.emit(
		peer_id,
		npc_id_value,
		action_value,
		item_id_value,
		quantity_value,
	)


func broadcast_world_snapshots(snapshots_by_peer: Dictionary) -> void:
	for peer_id: int in sessions:
		var session: RefCounted = sessions[peer_id]
		if not session.authenticated:
			continue
		if not snapshots_by_peer.has(peer_id) or not snapshots_by_peer[peer_id] is Dictionary:
			push_warning("No world snapshot generated for authenticated peer %d" % peer_id)
			continue
		var send_error: Error = session.send(
			ProtocolConstantsType.OPCODE_WORLD_SNAPSHOT,
			snapshots_by_peer[peer_id],
			ProtocolConstantsType.SNAPSHOT_CHANNEL,
		)
		if send_error != OK:
			push_warning("Failed to send snapshot to peer %d: %s" % [peer_id, send_error])


## Handles a chat message request.
##
## The request names the channel and the text; the server decides who receives
## the message and whether it is accepted at all.
func handle_chat_request(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Chat request before authentication from peer %d" % peer_id)
		return
	var channel_value: Variant = payload.get("channel")
	var text_value: Variant = payload.get("text")
	if channel_value is not String or channel_value.strip_edges().is_empty():
		push_warning("Rejected malformed chat channel from peer %d" % peer_id)
		return
	if text_value is not String:
		push_warning("Rejected malformed chat text from peer %d" % peer_id)
		return
	chat_requested.emit(peer_id, channel_value, text_value)


## Handles a party request.
##
## The request names the action (`invite`, `accept`, or `leave`) and the peer
## the invitation is meant for.
func handle_party_request(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Party request before authentication from peer %d" % peer_id)
		return
	var action_value: Variant = payload.get("action")
	var target_value: Variant = payload.get("target_peer_id", 0)
	if action_value is not String or action_value.strip_edges().is_empty():
		push_warning("Rejected malformed party action from peer %d" % peer_id)
		return
	if not target_value is int:
		push_warning("Rejected malformed party target from peer %d" % peer_id)
		return
	party_requested.emit(peer_id, action_value, target_value)


## Sends a chat message to a client.
func send_chat_message(peer_id: int, message: Dictionary) -> void:
	if not sessions.has(peer_id):
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_CHAT_MESSAGE,
		{
			"channel": str(message.get("channel", "system")),
			"sender_peer_id": int(message.get("sender_peer_id", 0)),
			"sender_name": str(message.get("sender_name", "")),
			"text": str(message.get("text", "")),
			"system_key": str(message.get("system_key", "")),
			"reason": str(message.get("reason", "")),
		},
	)
	if send_error != OK:
		push_warning("Failed to send chat message to peer %d: %s" % [peer_id, send_error])


## Sends the result of a party request to a client.
func send_party_result(peer_id: int, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send party result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send party result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_PARTY_RESULT,
		{
			"accepted": bool(result.get("accepted", false)),
			"reason": str(result.get("reason", "party_error")),
			"action": str(result.get("action", "invite")),
			"party_id": int(result.get("party_id", 0)),
			"leader_peer_id": int(result.get("leader_peer_id", 0)),
			"members": result.get("members", []),
			"inviter_peer_id": int(result.get("inviter_peer_id", 0)),
			"inviter_name": str(result.get("inviter_name", "")),
		},
	)
	if send_error != OK:
		push_warning("Failed to send party result to peer %d: %s" % [peer_id, send_error])


func send_zone_transfer_result(
	peer_id: int,
	zone_id: String,
	accepted: bool,
	reason: String = "",
) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send zone transfer result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send zone transfer result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_ZONE_TRANSFER_RESULT,
		{
			"zone_id": zone_id,
			"accepted": accepted,
			"reason": reason,
		},
	)
	if send_error != OK:
		push_warning("Failed to send zone transfer result to peer %d: %s" % [peer_id, send_error])


## Handles a request to change the password of the character.
##
## The request carries the old password and the new one. The server only
## writes the new password when the old one is right, so a session that
## does not know the password cannot change it.
func handle_password_change(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if not session.authenticated:
		push_warning("Password change before authentication from peer %d" % peer_id)
		return
	var old_password_value: Variant = payload.get("old_password", "")
	var new_password_value: Variant = payload.get("new_password", "")
	if not old_password_value is String or not new_password_value is String:
		push_warning("Rejected malformed password change from peer %d" % peer_id)
		return
	if character_service == null:
		session.send(
			ProtocolConstantsType.OPCODE_PASSWORD_CHANGE_RESULT,
			{"accepted": false, "reason": "accounts_unavailable"},
		)
		return
	var started: Dictionary = character_service.call(
		"change_password_async",
		str(session.character_id),
		str(old_password_value),
		str(new_password_value),
	)
	if bool(started.get("pending", false)):
		# The hash of the old password and the hash of the new one run in a
		# thread of the pool.
		var job_id: int = int(started.get("job_id", -1))
		_pending_jobs[job_id] = {"peer_id": peer_id, "kind": JOB_PASSWORD_CHANGE}
		return
	var change_result: Dictionary = started.get("result", {})
	session.send(
		ProtocolConstantsType.OPCODE_PASSWORD_CHANGE_RESULT,
		{
			"accepted": bool(change_result.get("ok", false)),
			"reason": str(change_result.get("reason", "password_error")),
		},
	)


## Handles the registration of a login.
##
## The request carries the name of the login and the password of it. The
## password is hashed in a thread of the pool, so the main thread of the
## server keeps reading the packets of the clients.
func handle_account_register(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if account_service == null:
		session.send(
			ProtocolConstantsType.OPCODE_ACCOUNT_REGISTER_RESULT,
			{"accepted": false, "reason": "accounts_unavailable"},
		)
		return
	var login_value: Variant = payload.get("login", "")
	var password_value: Variant = payload.get("password", "")
	if not login_value is String or not password_value is String:
		session.send(
			ProtocolConstantsType.OPCODE_ACCOUNT_REGISTER_RESULT,
			{"accepted": false, "reason": "invalid_login"},
		)
		return
	var started: Dictionary = account_service.call(
		"register_async",
		str(login_value),
		str(password_value),
	)
	if bool(started.get("pending", false)):
		var job_id: int = int(started.get("job_id", -1))
		_pending_jobs[job_id] = {
			"peer_id": peer_id,
			"kind": JOB_ACCOUNT,
			"action": ACCOUNT_ACTION_REGISTER,
		}
		return
	_send_account_register_result(session, peer_id, started.get("result", {}))


## Handles the login of a player.
##
## The request carries the name of the login and the password of it. The
## answer carries the characters of the login, so the client can show them
## without asking again.
func handle_account_login(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if account_service == null:
		session.send(
			ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN_RESULT,
			{"accepted": false, "reason": "accounts_unavailable", "characters": []},
		)
		return
	var login_value: Variant = payload.get("login", "")
	var password_value: Variant = payload.get("password", "")
	if not login_value is String or not password_value is String:
		session.send(
			ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN_RESULT,
			{"accepted": false, "reason": "invalid_login", "characters": []},
		)
		return
	var started: Dictionary = account_service.call(
		"login_async",
		str(login_value),
		str(password_value),
	)
	if bool(started.get("pending", false)):
		var job_id: int = int(started.get("job_id", -1))
		_pending_jobs[job_id] = {
			"peer_id": peer_id,
			"kind": JOB_ACCOUNT,
			"action": ACCOUNT_ACTION_LOGIN,
		}
		return
	_send_account_login_result(session, peer_id, started.get("result", {}))


## Handles the choice of a character.
##
## The request carries the identifier of the character and, for a client
## that knows only the secret of a character, the secret itself. A client
## that logged in with its password may pick any character of its login.
func handle_character_select(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if account_service == null:
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_SELECT_RESULT,
			{"accepted": false, "reason": "accounts_unavailable"},
		)
		return
	var character_id_value: Variant = payload.get("character_id", "")
	var character_token_value: Variant = payload.get("character_token", "")
	if not character_id_value is String or not character_token_value is String:
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_SELECT_RESULT,
			{"accepted": false, "reason": "invalid_identity"},
		)
		return
	var result: Dictionary = account_service.call(
		"select_character",
		str(character_id_value),
		str(character_token_value),
		str(session.account_login),
		peer_id,
	)
	if not bool(result.get("ok", false)):
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_SELECT_RESULT,
			{"accepted": false, "reason": str(result.get("reason", "identity_error"))},
		)
		push_warning(
			"Rejected the choice of a character by peer %d: %s"
			% [peer_id, str(result.get("reason", "identity_error"))]
		)
		return
	var character_id: String = str(result.get("character_id", ""))
	var character_name: String = str(result.get("character_name", ""))
	var opened: Dictionary = _open_character_session(
		session,
		peer_id,
		character_id,
		character_name,
		result.get("state", {}),
	)
	if not bool(opened.get("ok", false)):
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_SELECT_RESULT,
			{"accepted": false, "reason": str(opened.get("reason", "character_in_use"))},
		)
		return
	session.send(
		ProtocolConstantsType.OPCODE_CHARACTER_SELECT_RESULT,
		{
			"accepted": true,
			"reason": "",
			"player_id": peer_id,
			"character_id": character_id,
			"character_token": str(result.get("character_token", "")),
			"character_name": character_name,
		},
	)


## Handles the creation of a character.
##
## The request carries the name of the new character. The character belongs
## to the login of the session, so it shows up in the list of the player.
func handle_character_create(session: RefCounted, peer_id: int, payload: Dictionary) -> void:
	if account_service == null:
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT,
			{"accepted": false, "reason": "accounts_unavailable"},
		)
		return
	var character_name_value: Variant = payload.get("character_name", "")
	if not character_name_value is String:
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT,
			{"accepted": false, "reason": "invalid_character_name"},
		)
		return
	if str(session.account_login).strip_edges().is_empty():
		# A character belongs to a login, so the player has to be logged in
		# before a character can be created.
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT,
			{"accepted": false, "reason": "account_required"},
		)
		return
	var result: Dictionary = account_service.call(
		"create_character",
		str(session.account_login),
		str(character_name_value),
	)
	if not bool(result.get("ok", false)):
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT,
			{"accepted": false, "reason": str(result.get("reason", "database_error"))},
		)
		push_warning(
			"Rejected the creation of a character by peer %d: %s"
			% [peer_id, str(result.get("reason", "database_error"))]
		)
		return
	var character_id: String = str(result.get("character_id", ""))
	var character_name: String = str(result.get("character_name", ""))
	var opened: Dictionary = _open_character_session(
		session,
		peer_id,
		character_id,
		character_name,
		result.get("state", {}),
	)
	if not bool(opened.get("ok", false)):
		session.send(
			ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT,
			{"accepted": false, "reason": str(opened.get("reason", "character_in_use"))},
		)
		return
	session.send(
		ProtocolConstantsType.OPCODE_CHARACTER_CREATE_RESULT,
		{
			"accepted": true,
			"reason": "",
			"player_id": peer_id,
			"character_id": character_id,
			"character_token": str(result.get("character_token", "")),
			"character_name": character_name,
		},
	)


## Sends the result of a registration to the client.
func _send_account_register_result(
	session: RefCounted,
	peer_id: int,
	result: Dictionary,
) -> void:
	var accepted: bool = bool(result.get("ok", false))
	session.send(
		ProtocolConstantsType.OPCODE_ACCOUNT_REGISTER_RESULT,
		{
			"accepted": accepted,
			"reason": str(result.get("reason", "")),
			"login": str(result.get("login", "")),
		},
	)
	if accepted:
		PROJECT_LOGGER.log_info(
			"Peer %d registered the login %s" % [peer_id, str(result.get("login", ""))]
		)


## Sends the result of a login to the client.
func _send_account_login_result(
	session: RefCounted,
	peer_id: int,
	result: Dictionary,
) -> void:
	var accepted: bool = bool(result.get("ok", false))
	if accepted:
		# The session owns the login now, so the client may pick any
		# character of it.
		session.account_login = str(result.get("login", ""))
		session.account_authenticated = true
	session.send(
		ProtocolConstantsType.OPCODE_ACCOUNT_LOGIN_RESULT,
		{
			"accepted": accepted,
			"reason": str(result.get("reason", "")),
			"login": str(result.get("login", "")),
			"characters": result.get("characters", []),
		},
	)
	if accepted:
		PROJECT_LOGGER.log_info(
			"Peer %d logged in as %s" % [peer_id, str(result.get("login", ""))]
		)


## Opens the session of a character and puts the player into the world.
##
## The character belongs to one session at a time, so a second client with
## the same character is refused instead of overwriting the progress of the
## first one.
func _open_character_session(
	session: RefCounted,
	peer_id: int,
	character_id: String,
	character_name: String,
	state: Dictionary,
) -> Dictionary:
	if character_service == null:
		return {"ok": false, "reason": "characters_unavailable"}
	if not character_service.call("is_session_owner", character_id, peer_id):
		var claim_result: Dictionary = character_service.call(
			"claim_session",
			character_id,
			peer_id,
		)
		if not bool(claim_result.get("ok", false)):
			return {
				"ok": false,
				"reason": str(claim_result.get("reason", "character_in_use")),
			}
	# The identifier of the character belongs to the session before the
	# session is opened, so the claim of the character is released even when
	# the session fails to open.
	session.character_id = character_id
	session.authenticated = true
	if not character_name.is_empty():
		session.player_name = character_name
	PROJECT_LOGGER.log_info(
		"Peer %d authenticated as %s (character %s)"
		% [peer_id, session.player_name, character_id]
	)
	player_named.emit(peer_id, session.player_name)
	player_authorized.emit(peer_id, character_id, state)
	return {"ok": true, "reason": ""}

func send_ability_cast_result(peer_id: int, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send ability cast result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send ability cast result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_ABILITY_CAST_RESULT,
		result,
	)
	if send_error != OK:
		push_warning("Failed to send ability cast result to peer %d: %s" % [peer_id, send_error])


func send_loot_pickup_result(peer_id: int, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send loot pickup result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send loot pickup result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_LOOT_PICKUP_RESULT,
		result,
	)
	if send_error != OK:
		push_warning("Failed to send loot pickup result to peer %d: %s" % [peer_id, send_error])


func send_equipment_result(peer_id: int, operation: String, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send equipment result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send equipment result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_EQUIPMENT_RESULT,
		{
			"operation": operation,
			"accepted": bool(result.get("accepted", false)),
			"reason": str(result.get("reason", "equipment_error")),
			"item_id": str(result.get("item_id", "")),
			"slot_id": str(result.get("slot_id", "")),
		},
	)
	if send_error != OK:
		push_warning("Failed to send equipment result to peer %d: %s" % [peer_id, send_error])


func send_item_use_result(peer_id: int, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send item use result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send item use result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_ITEM_USE_RESULT,
		{
			"accepted": bool(result.get("accepted", false)),
			"reason": str(result.get("reason", "item_use_error")),
			"item_id": str(result.get("item_id", "")),
			"health": float(result.get("health", 0.0)),
			"max_health": float(result.get("max_health", 0.0)),
			"resource": float(result.get("resource", 0.0)),
			"max_resource": float(result.get("max_resource", 0.0)),
		},
	)
	if send_error != OK:
		push_warning("Failed to send item use result to peer %d: %s" % [peer_id, send_error])


func send_npc_interact_result(peer_id: int, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send NPC interaction result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send NPC interaction result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_NPC_INTERACT_RESULT,
		{
			"accepted": bool(result.get("accepted", false)),
			"reason": str(result.get("reason", "npc_interact_error")),
			"action": str(result.get("action", "talk")),
			"npc_id": str(result.get("npc_id", "")),
			"npc_name_key": str(result.get("npc_name_key", "")),
			"dialogue_key": str(result.get("dialogue_key", "")),
			"quests": result.get("quests", []),
			"quest_id": str(result.get("quest_id", "")),
			"reward_experience": int(result.get("reward_experience", 0)),
			"reward_gold": int(result.get("reward_gold", 0)),
			"reward_item_ids": result.get("reward_item_ids", []),
			"vendor_items": result.get("vendor_items", []),
		},
	)
	if send_error != OK:
		push_warning(
			"Failed to send NPC interaction result to peer %d: %s" % [peer_id, send_error]
		)


## Sends the result of a trade to the client.
func send_trade_result(peer_id: int, result: Dictionary) -> void:
	if not sessions.has(peer_id):
		push_warning("Cannot send trade result to missing peer %d" % peer_id)
		return
	var session: RefCounted = sessions[peer_id]
	if not session.authenticated:
		push_warning("Cannot send trade result to unauthenticated peer %d" % peer_id)
		return
	var send_error: Error = session.send(
		ProtocolConstantsType.OPCODE_TRADE_RESULT,
		{
			"accepted": bool(result.get("accepted", false)),
			"reason": str(result.get("reason", "trade_error")),
			"action": str(result.get("action", "buy")),
			"npc_id": str(result.get("npc_id", "")),
			"item_id": str(result.get("item_id", "")),
			"quantity": int(result.get("quantity", 0)),
			"price": int(result.get("price", 0)),
			"gold": int(result.get("gold", 0)),
		},
	)
	if send_error != OK:
		push_warning("Failed to send trade result to peer %d: %s" % [peer_id, send_error])


## Remembers that the transport lost the connection of a peer.
##
## The transport reports the loss of a connection before the packets of that
## connection are read, so the goodbye of the client would be lost. The
## cleanup of the session waits for the packets of the connection.
func _on_peer_disconnected(peer_id: int) -> void:
	if _disconnected_peers.has(peer_id):
		return
	_disconnected_peers.append(peer_id)


## Releases the sessions of the peers that left.
func _release_disconnected_peers() -> void:
	for peer_id: int in _disconnected_peers:
		_release_peer_session(peer_id)
	_disconnected_peers.clear()


## Releases the session of a peer that left.
func _release_peer_session(peer_id: int) -> void:
	if not sessions.has(peer_id):
		return
	var session: RefCounted = sessions[peer_id]
	var silence_seconds: float = float(
		Time.get_ticks_msec() - int(session.get("last_activity_ms"))
	) / 1000.0
	_log_session_release(
		peer_id,
		str(session.get("character_id")),
		"transport",
		silence_seconds,
	)
	if session.authenticated:
		# The world saves the progress of the character before the session is
		# released, so a new client cannot write over a character that is
		# still being saved.
		player_disconnected.emit(peer_id)
	# The claim of the character is released even when the session was not
	# opened, so a character of a client that left in the middle of the
	# handshake does not stay locked.
	if character_service != null and not str(session.character_id).is_empty():
		character_service.call("release_session", str(session.character_id))
	sessions.erase(peer_id)
	_liveness.call("forget", peer_id)
	_drop_pending_jobs(peer_id)


## Takes the finished jobs of the pool and applies them.
##
## The result of a job comes from a thread of the pool, and the session of
## the client is opened here in the thread of the server.
func _poll_crypto_jobs() -> void:
	if _crypto_pool == null:
		return
	for worker_result: Dictionary in _crypto_pool.call("poll_results"):
		var job_id: int = int(worker_result.get("id", -1))
		var pending: Dictionary = _pending_jobs.get(job_id, {})
		if pending.is_empty():
			continue
		_pending_jobs.erase(job_id)
		var peer_id: int = int(pending.get("peer_id", -1))
		var kind: String = str(pending.get("kind", ""))
		if kind == JOB_KEY_EXCHANGE:
			_finish_key_exchange(peer_id, worker_result)
			continue
		if kind == JOB_ACCOUNT:
			if not sessions.has(peer_id):
				continue
			var account_session: RefCounted = sessions[peer_id]
			var account_result: Dictionary = account_service.call(
				"complete_job",
				job_id,
				worker_result.get("result", {}),
			)
			var account_action: String = str(pending.get("action", ""))
			if account_action == ACCOUNT_ACTION_REGISTER:
				_send_account_register_result(account_session, peer_id, account_result)
			else:
				_send_account_login_result(account_session, peer_id, account_result)
			continue
		if not sessions.has(peer_id):
			continue
		var session: RefCounted = sessions[peer_id]
		if kind == JOB_AUTHENTICATE:
			var authentication: Dictionary = character_service.call(
				"complete_job",
				job_id,
				worker_result.get("result", {}),
			)
			_finish_hello(session, peer_id, authentication)
			continue
		if kind == JOB_PASSWORD_CHANGE:
			var change_result: Dictionary = character_service.call(
				"complete_job",
				job_id,
				worker_result.get("result", {}),
			)
			session.send(
				ProtocolConstantsType.OPCODE_PASSWORD_CHANGE_RESULT,
				{
					"accepted": bool(change_result.get("ok", false)),
					"reason": str(change_result.get("reason", "password_error")),
				},
			)


## Reports whether a job of the pool still runs for a peer.
func _has_pending_job(peer_id: int) -> bool:
	for job_id: Variant in _pending_jobs:
		var pending: Dictionary = _pending_jobs[job_id]
		if int(pending.get("peer_id", -1)) == peer_id:
			return true
	return false


## Drops the jobs of a peer that left.
##
## The result of a job of a peer that left is of no use, and the service
## drops its part of the job as well.
func _drop_pending_jobs(peer_id: int) -> void:
	var dropped: Array[int] = []
	for job_id: Variant in _pending_jobs:
		var pending: Dictionary = _pending_jobs[job_id]
		if int(pending.get("peer_id", -1)) == peer_id:
			dropped.append(int(job_id))
	for job_id: int in dropped:
		_pending_jobs.erase(job_id)
		if character_service != null:
			character_service.call("cancel_job", job_id)