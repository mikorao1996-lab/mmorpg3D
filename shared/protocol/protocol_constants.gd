class_name ProtocolConstants
extends RefCounted

const PROTOCOL_VERSION: int = 13
const SNAPSHOT_CHANNEL: int = 0
const EVENT_CHANNEL: int = 1
const ENET_USER_CHANNEL_OFFSET: int = 1
## The largest packet the codec accepts.
##
## A world snapshot carries every entity of the interest area, so the payload
## grows with the play session: the limit has to leave room for a busy zone
## instead of dropping the whole snapshot of the player.
const MAX_PACKET_SIZE_BYTES: int = 65536
## The largest packet of the protected channel of version 11.
##
## The protected channel wraps the payload of a packet into the nonce,
## the initialization vector, the cipher text, and the message
## authentication code, so it keeps the limit of a plain packet.
const MAX_SECURE_PACKET_SIZE_BYTES: int = 65536
## The sizes of the parts of a protected packet.
const SECURE_NONCE_SIZE_BYTES: int = 16
const SECURE_IV_SIZE_BYTES: int = 16
const SECURE_MAC_SIZE_BYTES: int = 32
## The number of the sequence numbers the server keeps for the replay
## window of the protected channel.
const SECURE_REPLAY_WINDOW: int = 64
## The longest password the server accepts in the handshake.
const MAX_PASSWORD_LENGTH: int = 128
## The longest login of an account the server accepts.
##
## The login is the name a player types into the screen of the client, so it
## stays short enough to be read at a glance.
const MAX_LOGIN_LENGTH: int = 32
## The shortest password the server accepts for a new account.
const MIN_PASSWORD_LENGTH: int = 4
## The longest name of a character the server accepts.
const MAX_CHARACTER_NAME_LENGTH: int = 32
const PACKET_FLAG_RELIABLE: int = 1
const PACKET_FLAG_UNRELIABLE: int = 0
const HANDSHAKE_TIMEOUT_SECONDS: float = 10.0
const MAX_REQUESTS_PER_SECOND: int = 20
## The interval between two keepalives of a client.
##
## The client sends a keepalive to show that the connection is alive, and
## the server answers with an acknowledgement. The interval is the heartbeat
## of the protocol: the server knows that a client is gone after a missed
## keepalive, so it does not have to wait for the timeout of the transport.
## The interval stays far below the rate limit of the server.
const KEEPALIVE_INTERVAL_SECONDS: float = 1.0
const SERVER_PORT: int = 7788
const DEFAULT_SERVER_ADDRESS: String = "127.0.0.1"
const OPCODE_HELLO: int = 1
const OPCODE_HELLO_ACCEPTED: int = 2
const OPCODE_HELLO_REJECTED: int = 3
const OPCODE_KEEPALIVE: int = 4
const OPCODE_KEEPALIVE_ACK: int = 5
const OPCODE_MOVE_INPUT: int = 6
const OPCODE_WORLD_SNAPSHOT: int = 7
const OPCODE_ZONE_TRANSFER: int = 8
const OPCODE_ZONE_TRANSFER_RESULT: int = 9
const OPCODE_ABILITY_CAST: int = 10
const OPCODE_ABILITY_CAST_RESULT: int = 11
const OPCODE_LOOT_PICKUP: int = 12
const OPCODE_LOOT_PICKUP_RESULT: int = 13
const OPCODE_EQUIP_ITEM: int = 14
const OPCODE_UNEQUIP_ITEM: int = 15
const OPCODE_EQUIPMENT_RESULT: int = 16
const OPCODE_USE_ITEM: int = 17
const OPCODE_ITEM_USE_RESULT: int = 18
const OPCODE_NPC_INTERACT: int = 19
const OPCODE_NPC_INTERACT_RESULT: int = 20
const OPCODE_TRADE_REQUEST: int = 21
const OPCODE_TRADE_RESULT: int = 22
const OPCODE_CHAT_SAY_REQUEST: int = 23
const OPCODE_CHAT_MESSAGE: int = 24
const OPCODE_PARTY_REQUEST: int = 25
const OPCODE_PARTY_RESULT: int = 26
const OPCODE_KEY_EXCHANGE: int = 27
const OPCODE_KEY_EXCHANGE_RESULT: int = 28
const OPCODE_PASSWORD_CHANGE: int = 29
const OPCODE_PASSWORD_CHANGE_RESULT: int = 30
const OPCODE_ACCOUNT_REGISTER: int = 31
const OPCODE_ACCOUNT_REGISTER_RESULT: int = 32
const OPCODE_ACCOUNT_LOGIN: int = 33
const OPCODE_ACCOUNT_LOGIN_RESULT: int = 34
const OPCODE_CHARACTER_SELECT: int = 35
const OPCODE_CHARACTER_SELECT_RESULT: int = 36
const OPCODE_CHARACTER_CREATE: int = 37
const OPCODE_CHARACTER_CREATE_RESULT: int = 38
## The goodbye of a client.
##
## The client says goodbye before it closes the connection, so the server
## stores the progress of the character at once and releases the character
## without waiting for the timeout of the transport.
const OPCODE_LOGOUT: int = 39
## The question of the server whether a client is still there.
##
## The server asks a client that stopped talking whether it is still there,
## and it releases the character of the session only when the client does
## not answer the question.
const OPCODE_PING: int = 40
## The answer of a client to the question of the server.
const OPCODE_PONG: int = 41


static func to_transport_channel(protocol_channel: int) -> int:
	return protocol_channel + ENET_USER_CHANNEL_OFFSET
