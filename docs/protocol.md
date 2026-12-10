# Protocol

## Bootstrap protocol constants

- Protocol version: `10`
- Snapshot channel: `0`, unreliable.
- Event channel: `1`, reliable.
- Maximum packet size: `65536` bytes.
- Default server port: `7788`.
- Maximum requests: `20` per peer in a one-second rate window.
- Unauthenticated handshake timeout: `10` seconds.
- Client keepalive interval: `2` seconds.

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

Channel `0` is for unreliable snapshots. Channel `1` is reliable events.

The client sends a `KEEPALIVE` on a fixed interval of `2` seconds
(`KEEPALIVE_INTERVAL_SECONDS` in `shared/protocol/protocol_constants.gd`), as
long as the connection is up. The server answers every keepalive of an
authenticated peer with a `KEEPALIVE_ACK` and counts it, so a live connection
can be told apart from a connection that died. The interval stays inside the
timeout of the transport and far below the limit of `20` requests per second,
so a keepalive is never dropped.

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

The secret is a bearer token and the transport is still plain ENet, so the
secret travels in clear text and can be read by anyone on the wire. A
credential login with a protected transport is a separate step; until it
exists, the identity protects a character against another client, and not
against an attacker in the middle of the connection.

## Chat and parties

The handshake of protocol version 10 carries an optional `name` next to the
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

## Secure channel (planned for v11)

`character_token` and any future credentials must not travel in cleartext over
ENet. The planned protocol version `11` introduces an application-layer
secure channel over the existing ENet transport. This section describes the
wire contract; the on-disk `PROTOCOL_VERSION` stays `10` until the matching
code lands.

### New opcodes (planned v11)

- `27`: `KEY_EXCHANGE` — client → server, sent unencrypted.
- `28`: `KEY_EXCHANGE_RESULT` — server → client, sent unencrypted.
- `29`: `PASSWORD_CHANGE` — client → server, sent under the secure channel.
- `30`: `PASSWORD_CHANGE_RESULT` — server → client, sent under the secure channel.

### Channel establishment

```
C → S  KEY_EXCHANGE           { client_ephemeral_pub: 32 bytes (X25519) }
S → C  KEY_EXCHANGE_RESULT    { server_ephemeral_pub:        32 bytes,
                                server_static_pub_fingerprint: 32 bytes,
                                server_challenge:            32 bytes }
```

Both sides compute:

```
shared_secret = X25519(client_eph_pub, server_eph_pub)
enc_key || mac_key = HKDF-SHA256(
    ikm  = shared_secret,
    salt = server_challenge,
    info = "mmorpg3d v11 channel",
    L    = 64 bytes
)
```

The client compares `server_static_pub_fingerprint` against the pin baked into
`resources/data/server_identity.json` (SHA-256 of the server's long-term
public key). A mismatch replies with `HELLO_REJECTED { reason:
"server_identity_mismatch" }` and abandons the session before any payload is
sent.

### Per-packet wrapping (Encrypt-then-MAC)

Every packet after `KEY_EXCHANGE_RESULT` is wrapped as:

```
[ nonce (16) | iv (16) | ct (N·16) | mac (32) ]
```

Where:

- `nonce` — 16 random bytes per outgoing packet.
- `iv`    — 16 random bytes, AES-CBC initialization vector.
- `ct`    — `AES-256-CBC(plain_envelope, iv, enc_key)` (PKCS#7 padding, length multiple of 16).
- `mac`   — `HMAC-SHA256(mac_key, nonce || iv || ct || seq || opcode)`, 32 bytes.

`plain_envelope` is the same `{protocol: 11, opcode, sequence, payload}`
dictionary that today's `PacketCodec` builds; the codec simply gains a
`wrap_secure`/`unwrap_secure` mode alongside the existing `encode`/`decode`.

### Anti-replay

The server keeps a sliding window of the last 64 `sequence` values per
authenticated session. Any packet with `seq ≤ last_seen - 64` is rejected
without further processing. The `sequence` counter is already part of the
envelope; the secure-channel wrapper only needs to increment and check it.

### HELLO under the secure channel

`HELLO` moves onto the secure channel. In addition to the existing fields
(`protocol`, `name`, `character_id`, `character_token`), v11 adds an optional
`password`:

| Account state | `password` in HELLO | Server response |
|---|---|---|
| No row in `accounts` | `password` (string) | `HELLO_ACCEPTED`; server hashes and stores |
| `accounts` row present | `password` (string) | server verifies; mismatch → `HELLO_REJECTED { reason: "password_mismatch" }` |
| Existing record with `password_set = false` (legacy migration) | _omitted_ | `HELLO_ACCEPTED { password_setup_required: true }`; client resends HELLO with `password` |

The password travels as plaintext inside the already-encrypted channel. The
server stores only the Argon2id or PBKDF2-SHA256 hash; the plaintext leaves
the client exactly once per HELLO and never leaves the server.

### Credential lifecycle

- `character_token` becomes a **session token**: the server issues a new one
  on every successful HELLO and invalidates the previous one. The client
  overwrites `user://character_identity.json` on rotation.
- Two concurrent sessions for the same character remain rejected with the
  existing `character_in_use` reason.
- `OPCODE_PASSWORD_CHANGE { old_password, new_password }` runs under the
  secure channel; the server verifies the old password before storing the
  new one. `PASSWORD_CHANGE_RESULT { accepted, reason }` reports the outcome
  without side effects on a failed verification.
- Manual revocation: `accounts.revoked_at = NOW()`; the next HELLO responds
  with `account_revoked`, and the client erases its identity. The progress
  in `characters` survives.

### Server long-term key

- The private key is loaded from the environment variable
  `MMORPG3D_SERVER_X25519_PRIVATE_KEY` (32 bytes, hex). On first start without
  the variable, the server generates a keypair, prints the export command,
  and continues with the in-memory key until the operator persists it.
- The client ships with `resources/data/server_identity.json` containing
  `"server_public_key_fingerprint_sha256"`; the value is the hex SHA-256 of
  the server's static public key and is checked against
  `server_static_pub_fingerprint` on every connection.

### Compatibility

Clients and servers speaking `PROTOCOL_VERSION = 10` keep working unchanged.
A deployment can require v11 by setting `MMORPG3D_REQUIRE_SECURE_CHANNEL=1`
on the server; legacy clients then fail with `protocol_mismatch` and the
existing integration tests opt in (or out) per environment without code
changes to assertions.
