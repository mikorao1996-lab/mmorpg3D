extends RefCounted

## Unit checks of the liveness of the sessions of the server.
##
## The server asks a quiet session whether it is still there, and it
## releases the session only when the session does not answer. A session
## that answers keeps the character of the session, so two sessions never
## hold the same character at the same time.

const SessionLivenessType: GDScript = preload("res://server/net/session_liveness.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")

## The peer of the session of the check.
const PEER_ID: int = 7


func run() -> bool:
	if SessionLivenessType.SILENCE_SECONDS <= 0.0:
		push_error("The silence of a session has to be a positive time")
		return false
	if SessionLivenessType.ANSWER_TIMEOUT_SECONDS <= 0.0:
		push_error("The wait for the answer of a session has to be a positive time")
		return false
	if SessionLivenessType.SILENCE_SECONDS <= ProtocolConstantsType.KEEPALIVE_INTERVAL_SECONDS:
		push_error("The silence of a session has to be longer than the keepalive of the client")
		return false

	var liveness: RefCounted = SessionLivenessType.new()
	var now_ms: int = 100000

	# A session that sent a packet a moment ago is alive.
	if not _check(
		str(liveness.call("evaluate", PEER_ID, now_ms, now_ms)) == SessionLivenessType.STATE_ALIVE,
		"a session that sent a packet is alive",
	):
		return false

	# A session that is quiet for less than the silence time is alive too:
	# the client has not missed a keepalive yet.
	var quiet_ms: int = now_ms + int((SessionLivenessType.SILENCE_SECONDS - 0.2) * 1000.0)
	if not _check(
		str(liveness.call("evaluate", PEER_ID, now_ms, quiet_ms)) == SessionLivenessType.STATE_ALIVE,
		"a session that missed no keepalive is alive",
	):
		return false

	# A session that is quiet for longer than the silence time has to be
	# asked whether it is still there. The session is not released before
	# the question, so a client that is alive keeps its character.
	var ask_ms: int = now_ms + int((SessionLivenessType.SILENCE_SECONDS + 0.2) * 1000.0)
	if not _check(
		str(liveness.call("evaluate", PEER_ID, now_ms, ask_ms)) == SessionLivenessType.STATE_ASK,
		"a quiet session has to be asked whether it is still there",
	):
		return false

	# The question of the server waits for the answer of the session.
	var question: Dictionary = liveness.call("ask", PEER_ID, ask_ms)
	var deadline_ms: int = int(question.get("deadline_ms", 0))
	if not _check(deadline_ms > ask_ms, "the question of the server has a deadline"):
		return false
	if not _check(
		str(liveness.call("evaluate", PEER_ID, now_ms, deadline_ms - 1))
		== SessionLivenessType.STATE_WAITING,
		"the server waits for the answer of the session",
	):
		return false

	# A session that does not answer the question is gone: its socket is
	# dead, so the server may release the character of the session.
	if not _check(
		str(liveness.call("evaluate", PEER_ID, now_ms, deadline_ms))
		== SessionLivenessType.STATE_GONE,
		"a session that does not answer the question is gone",
	):
		return false

	# A session that answered the question is alive, and the question is
	# gone, so the server does not release the character of the session.
	var answered_liveness: RefCounted = SessionLivenessType.new()
	answered_liveness.call("ask", PEER_ID, ask_ms)
	answered_liveness.call("answered", PEER_ID)
	if not _check(
		str(answered_liveness.call("evaluate", PEER_ID, now_ms, deadline_ms + 1000))
		== SessionLivenessType.STATE_ASK,
		"a session that answered the question keeps its character",
	):
		return false

	# A peer that left is forgotten, so the server does not ask a peer
	# that is not there anymore.
	var forgotten_liveness: RefCounted = SessionLivenessType.new()
	forgotten_liveness.call("ask", PEER_ID, ask_ms)
	forgotten_liveness.call("forget", PEER_ID)
	if not _check(
		(forgotten_liveness.call("pending_peers") as Array).is_empty(),
		"a peer that left is forgotten",
	):
		return false
	if not _check(
		not bool(forgotten_liveness.call("is_waiting", PEER_ID)),
		"a peer that left is not waiting for an answer",
	):
		return false

	return true


func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
	return condition
