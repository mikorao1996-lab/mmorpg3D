class_name SessionLiveness
extends RefCounted

## The liveness of the sessions of the server.
##
## The client of a session sends a keepalive every second, so a session that
## stays quiet for a moment belongs to a client that lost its connection.
## The server does not release such a session right away: it asks the client
## whether it is still there and waits for the answer. Only a session that
## does not answer the question is released, so two sessions never hold the
## same character at the same time.

## The time a session may stay quiet before the server asks it whether it is
## still there.
##
## The client sends a keepalive every second, so a session that is quiet for
## a second and a half missed a keepalive.
const SILENCE_SECONDS: float = 1.5

## The time the server waits for the answer of a session.
##
## The answer of a client that is alive comes within a few milliseconds, so
## the server waits long enough for a client that is busy and short enough
## for a player that waits for the world.
const ANSWER_TIMEOUT_SECONDS: float = 1.2

## The results of the check of a session.
##
## The result "alive" means that the session talks and nothing has to be
## done, "ask" means that the session is quiet and the server has to ask it
## whether it is still there, "waiting" means that the question is on its
## way, and "gone" means that the session did not answer the question, so
## its socket is dead.
const STATE_ALIVE: String = "alive"
const STATE_ASK: String = "ask"
const STATE_WAITING: String = "waiting"
const STATE_GONE: String = "gone"

## The questions of the server, by the peer they belong to.
##
## The value of the map carries the moment of the question and the moment
## the answer has to arrive.
var _questions: Dictionary = {}


## Reports what the server has to do with a session.
##
## The moment of the last packet of the session is the input, so the server
## does not have to keep the traffic of the session itself.
func evaluate(peer_id: int, last_activity_ms: int, now_ms: int) -> String:
	var question: Dictionary = _questions.get(peer_id, {})
	if not question.is_empty():
		if now_ms >= int(question.get("deadline_ms", 0)):
			_questions.erase(peer_id)
			return STATE_GONE
		return STATE_WAITING
	var silence_seconds: float = float(now_ms - last_activity_ms) / 1000.0
	if silence_seconds < SILENCE_SECONDS:
		return STATE_ALIVE
	return STATE_ASK


## Asks the session whether it is still there.
##
## The result carries the moment of the question and the moment the answer
## has to arrive.
func ask(peer_id: int, now_ms: int) -> Dictionary:
	var question: Dictionary = {
		"started_at_ms": now_ms,
		"deadline_ms": now_ms + int(ANSWER_TIMEOUT_SECONDS * 1000.0),
	}
	_questions[peer_id] = question
	return question


## Remembers that the session answered the question of the server.
##
## A session that answers is alive, so the server keeps the character of the
## session and refuses the clients that want the same character.
func answered(peer_id: int) -> void:
	_questions.erase(peer_id)


## Forgets the session of a peer that left.
func forget(peer_id: int) -> void:
	_questions.erase(peer_id)


## Reports whether a question of the server is on its way to the peer.
func is_waiting(peer_id: int) -> bool:
	return _questions.has(peer_id)


## Returns the peers the server asked whether they are still there.
func pending_peers() -> Array[int]:
	var peers: Array[int] = []
	for peer_id: Variant in _questions:
		peers.append(int(peer_id))
	return peers


## Returns the moment the answer of the session has to arrive.
func deadline_ms(peer_id: int) -> int:
	var question: Dictionary = _questions.get(peer_id, {})
	return int(question.get("deadline_ms", 0))
