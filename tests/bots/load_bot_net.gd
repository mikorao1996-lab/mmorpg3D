class_name LoadBotNet
extends ClientNet

## The net layer of the load bot.
##
## The bot speaks to the server exactly like the windowed client does: this
## class is the production `ClientNet` with the counters of the traffic and
## the moments of the handshake added. The production code is not changed, so
## the numbers of the load test belong to the code that the players use.
##
## The counters are read from the wire, so they show what the server really
## sent: the size of a snapshot is the size of the protected packet, not the
## size of the decoded payload.

## The number of the snapshots the server sent to this bot.
var snapshot_packets: int = 0
## The number of the bytes of the snapshots on the wire.
var snapshot_bytes: int = 0
## The size of the largest snapshot on the wire.
var max_snapshot_bytes: int = 0
## The number of the event packets the server sent to this bot.
var event_packets: int = 0
## The number of the bytes of the event packets on the wire.
var event_bytes: int = 0
## The moment the client sent the key exchange.
var key_exchange_sent_at_ms: int = 0
## The moment the client received the answer of the key exchange.
var key_exchange_result_at_ms: int = 0
## The moment the client sent the handshake.
var hello_sent_at_ms: int = 0
## The moment the client received the answer of the handshake.
var hello_accepted_at_ms: int = 0
## The moment the client sent the key exchange of the last session.
##
## The moment of the first session stays in `key_exchange_sent_at_ms`, and
## this moment belongs to the last session, so the stages of a reconnect can
## be measured with it.
var last_key_exchange_sent_at_ms: int = 0
## The moment the client received the answer of the key exchange of the
## last session.
var last_key_exchange_result_at_ms: int = 0
## The moment the client sent the last handshake.
var last_hello_sent_at_ms: int = 0


## Sends the key exchange and remembers when it left.
##
## The key exchange is the expensive part of the handshake: the X25519 of the
## project runs in GDScript, so the moment of the request and the moment of
## the answer show the cost of the handshake of the server.
func send_key_exchange() -> Error:
	var now_ms: int = Time.get_ticks_msec()
	if key_exchange_sent_at_ms == 0:
		key_exchange_sent_at_ms = now_ms
	last_key_exchange_sent_at_ms = now_ms
	return super.send_key_exchange()


## Handles the answer of the key exchange and remembers when it arrived.
func _handle_key_exchange_result(payload: Dictionary) -> void:
	var now_ms: int = Time.get_ticks_msec()
	key_exchange_result_at_ms = now_ms
	last_key_exchange_result_at_ms = now_ms
	super._handle_key_exchange_result(payload)


## Sends the handshake and remembers when it left.
func send_hello() -> Error:
	var now_ms: int = Time.get_ticks_msec()
	if hello_sent_at_ms == 0:
		hello_sent_at_ms = now_ms
	last_hello_sent_at_ms = now_ms
	return super.send_hello()


## Counts the packets of the server and passes them to the production code.
##
## The channel of the packet is the channel of the protocol: the snapshots
## arrive on the snapshot channel and the events on the event channel.
func handle_packet(channel: int, packet: PackedByteArray) -> void:
	if channel == ProtocolConstantsType.SNAPSHOT_CHANNEL:
		snapshot_packets += 1
		snapshot_bytes += packet.size()
		max_snapshot_bytes = maxi(max_snapshot_bytes, packet.size())
	else:
		event_packets += 1
		event_bytes += packet.size()
	super.handle_packet(channel, packet)
