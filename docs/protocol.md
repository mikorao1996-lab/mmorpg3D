# Protocol

## Bootstrap protocol constants

- Protocol version: `13`
- Snapshot channel: `0`, unreliable.
- Event channel: `1`, reliable.
- Maximum packet size: `65536` bytes.
- Maximum packet size of the protected channel: `65536` bytes.
- Parts of a protected packet: nonce `16`, iv `16`, mac `32` bytes.
- Replay window of the protected channel: `64` sequence numbers.
- Maximum length of a password: `128` characters.
- Maximum length of a login: `32` characters.
- Minimum length of a password of an account: `4` characters.
- Maximum length of the name of a character: `32` characters.
- Default server port: `7788`.
- Maximum requests: `20` per peer in a one-second rate window.
- Unauthenticated handshake timeout: `10` seconds of idle time.
- Client keepalive interval: `1` second.

The channel IDs above are protocol channel IDs. Godot's `ENetMultiplayerPeer`
reserves two underlying ENet channels, so direct `ENetPacketPeer.send()` calls
map a protocol channel to the transport channel by adding one.

## Packet envelope

Packets are serialized with `var_to_bytes` and decode with `bytes_to_var`.
Envelope fields:

- `protocol`: integer protocol version.
- `opcode`: integer opcode.
- `sequence`: integer sequence number.
- `payload`: dictionary.

The sequence grows by one for every packet a side sends and stays inside the
positive range of the envelope. The counter is not a replay protection: the
two sides use it to tell how many packets they have exchanged.

Opcodes:

- `1`: `HELLO`
- `2`: `HELLO_ACCEPTED`
- `3`: `HELLO_REJECTED`
- `4`: `KEEPALIVE`
- `5`: `KEEPALIVE_ACK`
- `6`: `MOVE_INPUT`
- `7`: `WORLD_SNAPSHOT`
- `8`: `ZONE_TRANSFER`
- `9`: `ZONE_TRANSFER_RESULT`
- `10`: `ABILITY_CAST`
- `11`: `ABILITY_CAST_RESULT`
- `12`: `LOOT_PICKUP`
- `13`: `LOOT_PICKUP_RESULT`
- `14`: `EQUIP_ITEM`
- `15`: `UNEQUIP_ITEM`
- `16`: `EQUIPMENT_RESULT`
- `17`: `USE_ITEM`
- `18`: `ITEM_USE_RESULT`
- `19`: `NPC_INTERACT`
- `20`: `NPC_INTERACT_RESULT`
- `21`: `TRADE_REQUEST`
- `22`: `TRADE_RESULT`
- `23`: `CHAT_SAY_REQUEST`
- `24`: `CHAT_MESSAGE`
- `25`: `PARTY_REQUEST`
- `26`: `PARTY_RESULT`
- `27`: `KEY_EXCHANGE`
- `28`: `KEY_EXCHANGE_RESULT`
- `29`: `PASSWORD_CHANGE`
- `30`: `PASSWORD_CHANGE_RESULT`
- `31`: `ACCOUNT_REGISTER`
- `32`: `ACCOUNT_REGISTER_RESULT`
- `33`: `ACCOUNT_LOGIN`
- `34`: `ACCOUNT_LOGIN_RESULT`
- `35`: `CHARACTER_SELECT`
- `36`: `CHARACTER_SELECT_RESULT`
- `37`: `CHARACTER_CREATE`
- `38`: `CHARACTER_CREATE_RESULT`
- `39`: `LOGOUT`
- `40`: `PING`
- `41`: `PONG`

Channel `0` is for unreliable snapshots. Channel `1` is reliable events.

The client sends a `KEEPALIVE` on a fixed interval of `1` second
(`KEEPALIVE_INTERVAL_SECONDS` in `shared/protocol/protocol_constants.gd`), as
long as the connection is up. The server answers every keepalive of an
authenticated peer with a `KEEPALIVE_ACK` and counts it, so a live connection
can be told apart from a connection that died. The interval stays inside the
timeout of the transport and far below the limit of `20` requests per second,
so a keepalive is never dropped. The heartbeat of the protocol is the first of
the three levels of the detection of a lost connection; the other two levels
are described in the section about the liveness of a session.

`MOVE_INPUT` payloads contain a `direction` Vector2; the server validates its
magnitude and applies it during the fixed simulation step. `WORLD_SNAPSHOT`
payloads contain `zone_id`, `server_time_ms` and a `players` array of
`[peer_id, position, health, max_health, level, experience, resource,
max_resource, attack_multiplier, defense]` entries. Each snapshot is filtered
to the configured interest radius around its recipient and always includes
that recipient. The current default radius is `16` world units in
`resources/data/simulation.json`.

Progression is server-authoritative. Killing a mob awards its configured
`experience_reward`; level thresholds and derived stats are loaded from
`resources/data/progression.json`. Stats update on the next snapshot. At the
level cap, further experience does not raise the level. The progress of a
character is stored in PostgreSQL and survives a reconnect, as described in the
section about the character identity.

`ZONE_TRANSFER` requests contain a configured `zone_id`. Only authenticated
peers can request a transfer. The server replies reliably with
`ZONE_TRANSFER_RESULT`, containing the requested `zone_id`, an `accepted` boolean,
and a `reason` string (`unknown_zone` when the zone is not configured). Player
snapshots are routed only within the player's current zone.

Every zone has its own content: the mob types it holds, the NPCs it holds, and
the positions of its mobs are described in `resources/data/simulation.json` and
built by the server under the identifier of the zone. The client offers the
zones of the world in the zone panel, which the player opens with the `Z` key;
the panel asks the server to move the player, and the server decides whether
the transfer is allowed.

`WORLD_SNAPSHOT` also contains a `mobs` array of
`[mob_id, position, health, max_health]` entries for the current zone. The
mobs and the NPCs of a zone are filtered to the interest radius of the
observer as well: a snapshot carries at most the `64` nearest mobs
(`MAX_MOBS_PER_SNAPSHOT`) and the `16` nearest NPCs (`MAX_NPCS_PER_SNAPSHOT`)
of `server/systems/zone_snapshot_builder.gd`. The mobs and the NPCs keep the
order of their identifiers inside the snapshot, so the client always reads
them in the same order.
Snapshots also contain `drops` entries in the form
`[drop_id, item_id, position]` and the observing player's `inventory` as
`[item_id, quantity]` slots. Drops are filtered to the observer's interest
radius, and a snapshot carries at most the `128` nearest drops
(`MAX_DROPS_PER_SNAPSHOT` in `server/systems/zone_snapshot_builder.gd`), so a
long session that piles up loot cannot grow the packet without bound.
Every item in a mob's `loot_item_ids` is a guaranteed drop; every item
in its `loot_chances` list only drops when the server rolls at or below its
configured `chance`, so a rare item is a rare drop. A chance of `1.0` always
drops and a chance of `0.0` never drops. Drops remain in the zone until picked
up.
`LOOT_PICKUP` is a reliable request containing `drop_id`; only authenticated
peers can request pickup. The server verifies that the drop exists in the
player's current zone, is within `loot_pickup_range`, and fits in the
session-only inventory before removing it. `LOOT_PICKUP_RESULT` reliably
contains `accepted`, `reason`, and `item_id`. A full inventory or failed
range check leaves the drop in the world.
Snapshots contain an `equipment` dictionary with all six slots (`weapon`,
`head`, `chest`, `hands`, `legs`, `feet`) mapped to an item ID or an empty
string. `EQUIP_ITEM` contains an `item_id`; `UNEQUIP_ITEM` contains a `slot_id`.
The server checks inventory ownership, item slot, level requirement, and
capacity before changing gear. `EQUIPMENT_RESULT` reliably reports the
operation, acceptance, reason, item ID, and slot ID. Equipped item stats are
applied server-side to attack, defense, maximum health, and maximum resource.
Mobs pursue the nearest living player inside their configured aggro range and
attack at their data-defined range and interval. Player health, defeat, and
respawn are server-authoritative; defeated players respawn at the current
zone's entry point after the configured delay.
`ABILITY_CAST` requests contain `ability_id` and `target_mob_id`. Only
authenticated peers can request a cast; the server checks the registered
ability, target, range, cooldown, and living target state before applying
configured damage. `ABILITY_CAST_RESULT` reliably contains `accepted`, `reason`,
`mob_id`, `health`, and `max_health`. Mob health and respawns are authoritative
and replicated through subsequent snapshots.

`USE_ITEM` requests contain an `item_id`. Only authenticated peers can request
item use. The server resolves the item in the item registry, requires it to be
a `consumable`, and requires the player to own a unit of it. The effect comes
from the item definition: `stats.health` heals the player and `stats.resource`
restores the player resource, capped by the current maximum values. The item is
consumed only when the effect applies, so a potion is never wasted while the
player is at full health. `ITEM_USE_RESULT` reliably contains `accepted`,
`reason`, `item_id`, `health`, `max_health`, `resource`, and `max_resource`.
Rejection reasons are `invalid_player`, `player_dead`, `unknown_item`,
`not_consumable`, `item_not_in_inventory`, `no_effect`, `no_effect_needed`,
`health_full`, `resource_full`, and `inventory_error`.

The client resolves the server address and port from `resources/data/simulation.json`.
`MMORPG3D_SERVER_ADDRESS` and `MMORPG3D_SERVER_PORT` override those values so a
client can join a server on another machine without a rebuild.

`NPC_INTERACT` requests contain `npc_id`, `action` and an optional `quest_id`.
Supported actions are `talk`, `accept` and `turn_in`. Only authenticated peers
can interact, and the server checks the NPC, the interaction distance from the
NPC definition, the level requirement, the quest state, and the free inventory
space before anything changes. `NPC_INTERACT_RESULT` reliably contains
`accepted`, `reason`, `action`, `npc_id`, `npc_name_key`, `dialogue_key`, the
`quests` list of the NPC, `quest_id`, `reward_experience`, `reward_gold`,
`reward_item_ids`, and `vendor_items`. Every quest entry of the list contains
`quest_id`, `name_key`, `status`, `progress`, `objective_count`, `objective_type`,
`objective_target`, `min_level`, `reward_experience`, `reward_gold`, and
`reward_item_ids`. The status is `active`, `completed`, or `turned_in`.
Rejection reasons are `invalid_player`, `invalid_action`,
`unknown_npc`, `out_of_range`, `unknown_quest`, `not_offered`,
`level_requirement`, `already_active`, `already_turned_in`, `not_active`,
`not_complete`, `inventory_full`, and `inventory_error`.

The world snapshot of protocol version 8 additionally contains the `npcs` list
with `[npc_id, position]` entries and the `quests` list of the observing
player with `[quest_id, status, progress, objective_count, name_key,
objective_type, objective_target]` entries. Quest progress is server
authoritative: mob defeats, item pickups, and NPC conversations are counted on
the server, and a quest can be handed in only once.

## The liveness of a session (v13)

Protocol version `13` shortens the detection of a lost connection. Before
this version the server released a character only when the transport of the
session timed out, so a client that lost its connection without a goodbye
kept its character for the whole timeout of the transport.

The version carries three opcodes and three levels of the detection:

- `39`: `LOGOUT` — the goodbye of a client, sent reliably before it closes
  the connection.
- `40`: `PING` — the question of the server whether a client is still there.
- `41`: `PONG` — the answer of a client to the question of the server.

### The three levels

1. **The heartbeat.** The client sends a `KEEPALIVE` every second, so the
   server knows that a client is gone after a missed keepalive.
2. **The question of the server.** A session that stays quiet for
   `1.5` seconds (`SILENCE_SECONDS` in `server/net/session_liveness.gd`) is
   asked with a `PING`. The server waits `1.2` seconds
   (`ANSWER_TIMEOUT_SECONDS`) for the `PONG`. Only a session that does not
   answer is released, so a character is never released while its client is
   alive: two sessions never hold the same character at the same time, and
   the refusal `character_in_use` stays correct.
3. **The goodbye.** A client that leaves on purpose sends a `LOGOUT` before
   it closes the connection, so the server stores the progress of the
   character and releases it at once.

The goodbye is a reliable packet, and ENet delivers a reliable packet to the
application only after the round trip of the confirmation. The client
therefore keeps the connection open for twelve frames after the goodbye, so
the packet reaches the server before the socket closes.

The server releases the session of a peer that is gone and waits for the
packets that are already in its queue, so a goodbye that arrives in the same
moment as the signal of the transport is not lost.

### The log of the release

Every release of a character is written into the log of the server:

```
Session release: character=<uuid> peer=<id> reason=<reason> at_unix=<seconds> silence_s=<seconds>
```

The reasons are `logout` (the client said goodbye), `no_answer` (the client
did not answer the question of the server), and `transport` (the transport of
the session reported the loss of the connection). The field `silence_s` holds
the time the session was quiet before the release.

## Currency and trading

Gold is the currency of the vertical slice. The balance is server-authoritative:
it starts at `starting_gold` from `resources/data/simulation.json`, is earned
from quest hand-ins (`reward_gold`) and from mob defeats (`gold_reward`), and is
spent at a vendor. The world snapshot carries the gold of the observing player
in the top-level `gold` field, so the client only renders a value it received.

`TRADE_REQUEST` requests contain `npc_id`, `action`, `item_id`, and `quantity`.
Supported actions are `buy` and `sell`. Only authenticated peers can trade. The
request never carries a price: the server reads the price from the vendor
registry, so a client cannot change what an item costs. The server also checks
that the NPC is a vendor, that the item is in the assortment of that vendor,
that the quantity is between `1` and `20`, that the level requirement of the
item is met for a purchase, that the balance covers the total price, and that
the inventory has room for the delivered items. Every check runs before the
balance or the inventory is touched, so a rejected trade leaves both of them
exactly as they were. `TRADE_RESULT` reliably contains `accepted`, `reason`,
`action`, `npc_id`, `item_id`, `quantity`, `price`, and the resulting `gold`.
Rejection reasons are `invalid_player`, `invalid_action`, `not_a_vendor`,
`invalid_quantity`, `item_not_traded`, `unknown_item`, `item_not_for_sale`,
`item_not_accepted`, `level_requirement`, `insufficient_gold`,
`inventory_full`, and `item_not_in_inventory`.

The `vendor_items` list of an `NPC_INTERACT_RESULT` carries the assortment of a
vendor as `item_id`, `buy_price`, and `sell_price` entries, and is empty for an
NPC that is not a vendor. The client renders those prices, but every trade is
priced by the server again.

## Character identity

The handshake of protocol version 10 carries the identity of the character
next to the `protocol` version and the optional `name`:

- `HELLO` contains `protocol`, `name`, `character_id`, and `character_token`.
- `HELLO_ACCEPTED` contains `protocol`, `player_id`, `character_id`, and
  `character_token`.

`character_id` is the identifier of the character in UUID form. `character_token`
is the secret that belongs to that character. A client without an identity
sends empty strings; the server then creates a character, generates the
identifier and the secret, and returns both in `HELLO_ACCEPTED`. The client
keeps the pair in its user directory (`user://character_identity.json`) and
sends it with every following handshake. The server stores only the SHA-256
digest of the secret, so the database never holds the value the client knows.

A known identifier is only accepted together with the secret that belongs to
it. The server answers `HELLO_REJECTED` with a `reason` of `invalid_identity`
for a malformed identifier, `unknown_character` for an identifier it does not
know, `identity_mismatch` for a foreign secret, and `character_in_use` while
another session holds the same character. The client reacts to
`unknown_character` by forgetting its identity and starting a new character.

The progress of a character lives in PostgreSQL. The server restores the level,
the experience, the gold, the inventory, the equipment, the quests, the zone,
and the position when the handshake succeeds, and it stores them again on a
regular interval and when the client leaves. The client never sends progress,
so a modified client cannot grant itself anything.

The secret is a bearer token of the session. Since protocol version 11 the
transport is protected, so the secret and the password of the character
travel inside the protected channel and cannot be read on the wire. The
identity protects a character against another client, and the channel
protects it against an attacker in the middle of the connection.

## Accounts and characters (v12)

Protocol version `12` adds the phase of the account: a player signs in with
a login and a password, picks a character of that login, and only then
walks into the world. Every message of the phase travels inside the
protected channel of version `11`, so the password of the player is not
readable on the wire.

### New opcodes

- `31`: `ACCOUNT_REGISTER` — client → server.
- `32`: `ACCOUNT_REGISTER_RESULT` — server → client.
- `33`: `ACCOUNT_LOGIN` — client → server.
- `34`: `ACCOUNT_LOGIN_RESULT` — server → client.
- `35`: `CHARACTER_SELECT` — client → server.
- `36`: `CHARACTER_SELECT_RESULT` — server → client.
- `37`: `CHARACTER_CREATE` — client → server.
- `38`: `CHARACTER_CREATE_RESULT` — server → client.

### The flow of the phase

```
C → S  ACCOUNT_REGISTER        { login, password }
S → C  ACCOUNT_REGISTER_RESULT { accepted, reason, login }
C → S  ACCOUNT_LOGIN           { login, password }
S → C  ACCOUNT_LOGIN_RESULT    { accepted, reason, login, characters }
C → S  CHARACTER_SELECT        { character_id, character_token }
S → C  CHARACTER_SELECT_RESULT { accepted, reason, character_id,
                                 character_token, character_name, player_id }
C → S  CHARACTER_CREATE        { character_name }
S → C  CHARACTER_CREATE_RESULT { accepted, reason, character_id,
                                 character_token, character_name, player_id }
```

Every entry of the list of `characters` carries `character_id`,
`character_name`, `level`, `zone_id`, and `class_id`, so the screen of the
client shows the characters of a login without asking the server again.

The server refuses a registration of a login that exists with `login_taken`,
a login it does not know with `unknown_login`, and a wrong password with
`password_mismatch`. The refusals of a character are `unknown_character`,
`not_your_character`, and `identity_mismatch`. The hash of a password costs
about two seconds of arithmetic, so the server runs it in a thread of its
pool and answers when the thread is done.

### The tables of the accounts

The logins live in the table `account_logins`: `login`, `password_hash`,
`password_salt`, `password_algo`, `created_at`, `rotated_at`, and
`revoked_at`. The table never holds the password itself. The table
`account_characters` links a login with the characters it owns: `login` and
`character_id`.

The table `accounts` of version `11` stays as it is: it holds the password
of a single character, and the characters that were created before the
accounts existed keep their row there.

### The return to the character

A client that came back keeps the identifier of the character, its secret,
and the login of the player in `user://character_identity.json`, so it can
come back to the character without the password of the account. It sends the
pair in `CHARACTER_SELECT`. The server checks that the login owns the
character when the client signed in with the password, and it checks the
secret of the character itself otherwise. The secret of a character is new
for every session, so a secret that was captured earlier is of no use.

### The timeout of the phase

The timeout of the handshake of a session counts the idle time of the
session as soon as the protected channel is open. A client that waits on
the screen of the login keeps its connection alive with the keepalives of
the channel, and the server answers every keepalive of such a session with
a `KEEPALIVE_ACK`.
## Chat and parties

The handshake of protocol version 11 carries an optional `name` next to the
`protocol` version. The name is only used for the chat and for the member list
of a party; the game itself never depends on it. A client without a name is
shown as `Player <peer id>`. A character that already exists keeps the name it
was created with.

`CHAT_SAY_REQUEST` requests contain `channel` and `text`. The supported
channels are `say` for the zone of the sender and `party` for the party of the
sender. Only authenticated peers can chat. The server trims the text, collapses
the inner whitespace, rejects an empty message and a message that is longer
than `chat_message_max_length`, and rejects a player that sends more than
`chat_messages_per_second` messages. The server also decides who receives a
message: a zone message reaches every player of the zone of the sender, and a
party message reaches only the members of the party of the sender. A party
message of a player without a party is rejected with `not_in_party`.

`CHAT_MESSAGE` is a reliable event and contains `channel`, `sender_peer_id`,
`sender_name`, `text`, `system_key`, and `reason`. A player message carries the
text, a system message carries a translation key in `system_key` and the name
of the subject in `sender_name`, and a rejected request carries the reason of
the rejection in `reason`. The rejection reasons are `invalid_player`,
`invalid_channel`, `rate_limited`, `empty_message`, `message_too_long`, and
`not_in_party`.

`PARTY_REQUEST` requests contain `action` and `target_peer_id`. The supported
actions are `invite`, `accept`, and `leave`. Only authenticated peers can send
a party request. A party belongs to the zone it was created in: an invitation
into another zone is rejected with `different_zone`. The first invitation of a
player creates the party and makes the inviter its leader. Only the leader may
invite, a party never grows beyond `party_max_size`, and a player belongs to
at most one party. When the leader leaves, the leadership passes to the
remaining member. An invitation is remembered until the target accepts it, and
the party is disbanded when its last member leaves.

`PARTY_RESULT` is a reliable event and contains `accepted`, `reason`, `action`,
`party_id`, `leader_peer_id`, `members`, `inviter_peer_id`, and `inviter_name`.
Every member entry of `members` contains `peer_id`, `name`, and `is_leader`.
The server sends the result of an invitation to the invited player as well, so
the invitation can be shown with an answer button. The rejection reasons are
`invalid_player`, `invalid_action`, `invalid_target`, `not_leader`,
`party_full`, `already_in_party`, `no_invite`, `different_zone`,
`not_in_party`, and `unknown_party`.

## Secure channel (v11)

`character_token` and the password of a character must not travel in clear
text over ENet. Protocol version `11` adds an application-layer protected
channel over the existing ENet transport. Every packet of a session travels
inside that channel, and the server refuses a session that did not open it.

### New opcodes

- `27`: `KEY_EXCHANGE` — client → server, sent unencrypted.
- `28`: `KEY_EXCHANGE_RESULT` — server → client, sent unencrypted.
- `29`: `PASSWORD_CHANGE` — client → server, sent under the protected channel.
- `30`: `PASSWORD_CHANGE_RESULT` — server → client, sent under the protected channel.

### Channel establishment

```
C → S  KEY_EXCHANGE           { client_public_key: 32 bytes (X25519) }
S → C  KEY_EXCHANGE_RESULT    { server_ephemeral_public_key: 32 bytes,
                                server_static_public_key:    32 bytes,
                                server_static_fingerprint:   32 bytes,
                                server_challenge:            32 bytes }
```

Both sides compute two shared secrets and mix them:

```
dh_ephemeral = X25519(client_private, server_ephemeral_public)
dh_static    = X25519(client_private, server_static_public)   # client side
dh_static    = X25519(server_static_private, client_public)   # server side

enc_key || mac_key = HKDF-SHA256(
    ikm  = dh_ephemeral || dh_static,
    salt = server_challenge,
    info = "mmorpg3d v11 channel",
    L    = 64 bytes
)
```

The ephemeral exchange gives forward secrecy: a long-term key that is
compromised later does not open the sessions of the past. The static exchange
binds the channel to the identity of the server: the client computes it with
the pinned public key, so an attacker in the middle cannot derive the keys of
the channel even when it replaces the ephemeral key of the server with its
own.

The client compares the fingerprint of the long-term key of the server with
the pin in `resources/data/server_identity.json` (the SHA-256 digest of the
public key). A mismatch ends the session with
`hello_rejected("server_identity_mismatch")` before any payload is sent, and
the server logs the mismatch for the audit.

The answer of the key exchange travels in clear text, because the client needs
it to derive the keys. It holds no secret of the channel itself.

### Per-packet wrapping (Encrypt-then-MAC)

Every packet after `KEY_EXCHANGE_RESULT` is wrapped as:

```
[ nonce (16) | iv (16) | ct (N·16) | mac (32) ]
```

Where:

- `nonce` — 16 random bytes per outgoing packet.
- `iv`    — 16 random bytes, AES-CBC initialization vector.
- `ct`    — `AES-256-CBC(plain_envelope, iv, enc_key)` (PKCS#7 padding, length multiple of 16).
- `mac`   — `HMAC-SHA256(mac_key, nonce || iv || ct)`, 32 bytes.

`plain_envelope` is the same `{protocol: 11, opcode, sequence, payload}`
dictionary that `PacketCodec` builds; the codec gains `build_envelope`,
`serialize_envelope`, and `decode_envelope` next to the existing `encode`
and `decode`.

The sequence and the opcode of a packet live inside the cipher text, so the
message authentication code of the packet covers them as well: they cannot be
changed without breaking the code. The code is checked before the cipher text
is read, so a changed packet is never decrypted (Encrypt-then-MAC, no padding
oracle). The design note of the plan asked for the code over
`nonce || iv || ct || seq || opcode`; the receiver cannot know the sequence
and the opcode before it reads the cipher text, so covering them there would
force the decryption before the check and open a padding oracle. The
implemented code covers the cipher text, and the sequence and the opcode are
inside it.

### Anti-replay

The server keeps a sliding window of the last 64 `sequence` values per
session. A packet with a sequence number that was already used, or one that
is more than 64 numbers behind the last one, is rejected without being read.
The `sequence` counter is part of the envelope, so the protected wrapper
only has to keep the window.

### HELLO under the protected channel

`HELLO` moves onto the protected channel. In addition to the existing fields
(`protocol`, `name`, `character_id`, `character_token`), v11 adds an
optional `password`:

| Account state | `password` in HELLO | Server response |
|---|---|---|
| No row in `accounts` | `password` (string) | `HELLO_ACCEPTED`; the server hashes and stores it |
| `accounts` row present | `password` (string) | the server verifies it; a mismatch → `HELLO_REJECTED { reason: "password_mismatch" }` |
| `accounts` row present and revoked | `password` (string) | `HELLO_REJECTED { reason: "account_revoked" }` |
| Row present, no password sent | _omitted_ | `HELLO_REJECTED { reason: "password_required" }` |

The password travels as clear text inside the already protected channel. The
server stores only the hash of it, the salt, and the algorithm, so the
database never holds the password itself.

A client without a password makes one before its first handshake, so every
character owns a password. A character that was created before the accounts
existed has no row in `accounts`, and the server accepts it with
`HELLO_ACCEPTED { password_setup_required: true }`; the client then sends the
handshake again with the password.

### Credential lifecycle

- `character_token` is a **session token**: the server issues a new one on
  every accepted handshake and invalidates the previous one. The client
  overwrites `user://character_identity.json` on the rotation.
- Two concurrent sessions for the same character stay rejected with the
  existing `character_in_use` reason. A client that authenticates a second
  time with the same identity owns the session already, so its second
  handshake is not a conflict.
- `OPCODE_PASSWORD_CHANGE { old_password, new_password }` runs under the
  protected channel; the server verifies the old password before it stores the
  new one. `PASSWORD_CHANGE_RESULT { accepted, reason }` reports the outcome
  without side effects on a failed verification.
- Manual revocation: `accounts.revoked_at = NOW()`; the next handshake is
  refused with `account_revoked`, and the client erases its identity. The
  progress in `characters` survives.

### The trust boundary

The channel protects the way to the server, it does not make the server
trustworthy. The server decides which character a session owns, whether the
password is right, and which packets it accepts. A client that breaks the
channel only talks to itself.

The X25519 of the project is a pure GDScript implementation
(`shared/protocol/x25519.gd`), and it is not constant time: the ladder
branches on the bits of the scalar. That is a known limitation of the scope
of the project, and the implementation is checked against the test vectors of
RFC 7748.
