# Game data registries

The server loads all registries through `GameDataRegistry.load_all()` before
opening its ENet listener. Item, ability, mob, quest, NPC, vendor, and progression
files use a versioned root object:

```json
{
  "schema_version": 3,
  "entries": []
}
```

Each registry must contain at least one entry. IDs are non-empty, unique strings.
If a file, entry, enum, numeric value, or cross-registry reference is invalid,
loading fails and the headless server does not start.

## Server identity

File: `resources/data/server_identity.json`

- `schema_version`: `1`.
- `server_public_key`: the long term public key of the server, 32 bytes as
  a hex string. It is the key of the second Diffie-Hellman exchange of the
  handshake, so the client computes the keys of the channel with it and
  not with the key that arrived over the wire.
- `server_public_key_fingerprint_sha256`: the SHA-256 digest of the public
  key, 32 bytes as a hex string. The client compares the fingerprint of
  the key that the server sends during the key exchange with this pin, and
  it refuses the connection when the two differ. The file is read by
  `shared/protocol/server_identity.gd`, which also checks that the
  fingerprint belongs to the key.
- `note`: a free text for the reader of the file.

The file is not a game data registry: `GameDataRegistry.load_all()` does
not read it, and the schema version of the registries stays `3`.

The private key of the server is not in the file. It comes from the
environment variable `MMORPG3D_SERVER_X25519_PRIVATE_KEY` (32 bytes as a
hex string), and the development key of the repository is the fallback of
the server (`server/net/server_key_provider.gd`). The development key is
public, so it protects nothing but the local play; a production server
sets the variable and writes the fingerprint of its own key into this
file. A server whose key is not the pinned one logs the mismatch at the
start, because no client that checks the pin can reach it.

## Items

File: `resources/data/items.json`

- `id`, `name_key`: non-empty strings.
- `item_type`: `weapon`, `armor`, `consumable`, or `quest`.
- Weapons require `equipment_slot: "weapon"`; armor requires one of `head`,
  `chest`, `hands`, `legs`, or `feet`. Consumables and quest items do not have
  an equipment slot. Weapons and armor have `stack_limit: 1`.
- `stack_limit`: integer >= 1.
- `level_requirement`: integer between `1` and the character level cap (`10`).
  The server rejects an equip request below that level.
- Prices are not stored in the item registry: the vendor registry is the only
  source of prices (see the `Vendors` section below).
- `stats`: object with optional `attack`, `defense`, `health`, or `resource`
  numeric values >= 0. For equipment these are passive bonuses; for
  consumables they are the use effect (`health` heals, `resource` restores
  the player resource) and at least one of them must be greater than zero.

## Abilities

File: `resources/data/abilities.json`

- `id`, `name_key`, `class_id`: non-empty strings.
- `target_type`: `self`, `ally`, or `enemy`.
- `effect_type`: `damage`, `heal`, or `buff`.
- `cooldown_seconds`, `resource_cost`, `range`: finite numbers >= 0.
- `magnitude`: finite number > 0.

## Mobs

File: `resources/data/mobs.json`

- `id`, `name_key`: non-empty strings.
- `is_boss`: boolean that marks a mini-boss for client presentation.
- `level`: integer >= 1; `experience_reward` and `gold_reward` are integers >= 0;
  `health` > 0.
- `attack`, `defense`, `move_speed`, `aggro_range`, `attack_range`: finite numbers >= 0.
- `attack_interval_seconds` and `respawn_seconds`: finite numbers > 0.
- `spawn_positions`: a non-empty list of spawn points, each of them three finite
  numeric coordinates. Every point holds one instance of the mob, so a type with
  three points stands in the world three times. The points of a type have to be
  distinct; the instances of different types may stand close to each other, the
  layout check of the hub keeps the distance between them.
  `visual_radius` and `visual_height` are finite numbers > 0.
- `loot_item_ids`: unique item IDs; each must exist in the item registry.
  Every listed item is a guaranteed drop on defeat.
- `loot_chances`: list of `{item_id, chance}` entries; each item must exist and
  each chance is a number between `0` and `1`. The item only drops when the
  server rolls at or below the chance, so `1.0` always drops and `0.0` never
  drops.
- The combat slice uses spawn/visual fields to initialize and render zone-local
  mobs, and the aggro/attack fields to drive server-authoritative mob AI.
  Configured loot items drop on defeat; bosses use the same server-authoritative
  combat and loot rules with their own data-defined stats. The current catalog
  spreads the six equipment slots over the mob loot tables and the quest
  rewards so every slot has an obtainable item.
- `body_color` (optional): the color of the body of the kind of the mob as a
  hex string like `"#4b7d3a"`. The client uses it to tell the kinds apart by
  the color as well as by the shape of the model. The field is optional, so a
  registry without it stays valid, and the client falls back to its default
  color. The field only changes the look of a mob, so the schema version of the
  registries stays `3`.

The client draws a mob with the model of its kind, and the path of the model
follows the identifier of the kind: `res://assets/mobs/<mob_id>.glb`. The
models are built by the project itself with the art pipeline
(`tools/export_character.ps1` and `tools/character_export/export_mobs.gd`),
and the size of every model comes from the `visual_height` and the
`visual_radius` of the kind. The mini-boss is the exception: it keeps the
model of the character pipeline (`assets/characters/boss_character.glb`) and
the boss shader of the client.

A mob type is a definition, and every spawn point of it is an instance. The
instances are numbered in the order of their spawn points: the first instance
keeps the identifier of the type (`training_slime`), the next ones get a
numeric suffix (`training_slime_2`). The server spawns the instances and
counts the defeats of a type, and the client resolves the type of an instance
from the same registry, so the wire protocol carries only the identifier of
the instance.

## Progression

File: `resources/data/progression.json`

- Defines exactly ten contiguous levels, `level_1` through `level_10`.
- `experience_required` is the cumulative experience required to reach a level;
  level 1 starts at zero and later thresholds must strictly increase.
- `max_health`, `max_resource`, and `attack_multiplier` are finite numbers > 0;
  `defense` is a finite number >= 0.
- On level-up, maximum stats and combat multipliers change according to the
  table, while current health/resource percentages are preserved.
- Experience and level are persisted. The exported state of a character carries
  the level and the experience (`server/systems/character_state_system.gd:92`),
  the session service stores them
  (`server/systems/character_session_service.gd:150`), and the repository writes
  them into the row of the character (`server/db/character_repository.gd:26`).
  A restored character keeps them
  (`server/systems/character_state_system.gd:25`), and the loopback scenario
  checks the round trip: the stored character holds the experience
  (`tests/integration/persistence_loopback.gd:145`) and the returned snapshot
  reports it again (`tests/integration/persistence_loopback.gd:186`).

## Quests

File: `resources/data/quests.json`

- `id`, `name_key`, `objective_target`: non-empty strings.
- `min_level`, `objective_count`: integers >= 1.
- `objective_type`: `kill`, `collect`, or `talk`.
- `reward_experience`: integer >= 0.
- `reward_gold`: integer >= 0; the gold a handed-in quest pays out.
- `reward_item_ids`: unique item IDs; each must exist.
- `kill` objectives must reference a registered mob; `collect` objectives must
  reference a registered item; `talk` objectives must reference a registered NPC.
- The quest runtime reads this registry: the server tracks the accepted quests
  of every player, counts kills, pickups, and conversations, and grants the
  reward exactly once. The reward items are only granted when the inventory can
  hold all of them; otherwise the hand-in is rejected and no experience is
  awarded.

## NPCs

File: `resources/data/npcs.json`

- `id`, `name_key`, `dialogue_key`: non-empty strings. The dialogue key points
  to a localized line that is shown when the player talks to the NPC.
- `spawn_position`: three finite numbers; the world position of the NPC.
- `interaction_range`: number > 0; the distance in world units in which the
  player may interact with the NPC.
- `quest_ids`: unique quest IDs; each must exist in the quest registry. An NPC
  that is a vendor may have an empty list.

## Simulation config

File: `resources/data/simulation.json`

- `starting_gold`: integer >= 0; the gold balance a player starts with. The
  balance is earned from quests and mob defeats and is spent at a vendor.
- `chat_message_max_length`: integer > 0; the longest message the server
  accepts. A longer message is rejected with `message_too_long`.
- `chat_messages_per_second`: integer > 0; the number of messages a player may
  send within one second. A player above the limit is rejected with
  `rate_limited`.
- `chat_history_size`: integer > 0; the number of messages the client keeps in
  the chat panel.
- `chat_player_name_max_length`: integer > 0; the longest display name the
  server accepts in the handshake.
- `party_max_size`: integer > 0; the number of members a party may have.
- `world_half_extent`: the half size of the playable area; the movement
  simulation clamps the player to it.
- `interest_radius`: the radius around a player in which the server sends the
  mobs, the NPCs, and the drops.
- `zone_ids`: the identifiers of the zones of the world. Every zone has a
  description in `zones`.
- The number of the spawn points of a kind of the mob in a zone may not be
  bigger than the number of its spawn points in the registry of the mobs: the
  client resolves the kind of an instance from the registry alone, so an
  instance without a place in the registry would have no model and no name.
- `zones`: the content of every zone of the world. The key belongs to the
  configuration of the world rather than to a registry, and the zone content
  is shared: the server builds a zone from its own description
  (`server/world/server_world.gd:23`), and the client reads the same
  description to list the zones (`client/scripts/zone_panel.gd:44`). A zone
  describes:
  - `name_key`: the translation key of the name of the zone.
  - `mob_types`: the mob types the zone holds.
  - `npc_ids`: the NPCs the zone holds. A zone with an empty list is a zone
    without anyone to talk to.
  - `mob_positions`: optional; the positions of the mobs of the zone, by mob
    type. A mob type without its own positions keeps the positions of the mob
    registry, so the hub shares the layout of the registry and another zone
    lays its own mobs out.
- The rule of the zones: every zone of `zone_ids` needs a description in
  `zones`, and the description has to be usable.
  - The zone has to be an object that lists its `mob_types` and its `npc_ids`;
    both lists hold non-empty strings.
  - `mob_positions` is optional. When it is there, every key of it has to be a
    mob type the zone holds, and every position is three numbers.
  - The content has to refer to known content: a `mob_types` entry has to exist
    in the mob registry, and an `npc_ids` entry has to exist in the NPC
    registry.
  - The config is checked at the load, and a broken zone stops the load of the
    config (`shared/data/simulation_config.gd:34`,
    `shared/data/simulation_config.gd:50`). The references to the registries
    are checked by `ZoneContent.validate()`
    (`shared/data/zone_content.gd:76`), and the server reports an unknown mob
    type or an unknown NPC while it builds a zone
    (`shared/data/zone_content.gd:46`, `server/systems/npc_system.gd:24`).
- `terrain_seed` and `prop_seed`: the seeds of the generated landscape; every
  client shows the same terrain and the same props.
- `terrain_extent`: the half size of the generated terrain mesh.
- `terrain_height`: the highest hill of the terrain.
- `terrain_hub_radius`: the radius around the spawn point that stays flat, so
  the player, the NPCs, and the first mobs stand on level ground.
- `terrain_resolution`: the number of quads per side of the terrain mesh.
- `prop_radius`: the radius around the hub in which the trees and the rocks
  are placed.
- `tree_count` and `rock_count`: the number of trees and rocks of the map.
- The remaining keys configure the simulation step, the movement, the snapshot
  rate, and the inventory size.

## Vendors

File: `resources/data/vendors.json`

- `id`: non-empty string.
- `npc_id`: the NPC that serves the vendor; it must exist in the NPC registry
  and only one vendor may serve an NPC.
- `items`: a non-empty list of `{item_id, buy_price, sell_price}` entries. Each
  item must exist in the item registry, and each price is an integer >= 0.
  `buy_price` is what the player pays, `sell_price` is what the vendor pays.
  An item with a `buy_price` of zero is not sold, and an item with a
  `sell_price` of zero is not bought back.

The vendor registry is the only source of prices: a trade request never carries
a price, and the server resolves the price of the traded item from this
registry again for every trade.

`GameDataRegistry.load_all()` returns dictionaries keyed by entry ID under
`items`, `abilities`, `mobs`, `progression`, `quests`, `npcs`, and `vendors`.
These are the schema contracts of the registries.

Both the database persistence and the chat are implemented:

- The persistence lives in `server/db/`. The repositories are
  `server/db/character_repository.gd` for PostgreSQL and
  `server/db/memory_character_repository.gd` for the in-memory fallback, the
  storage picks between them (`server/db/character_storage.gd:48`), and the
  migrations of the table are `server/db/migrations/0001_create_characters.sql`
  and `server/db/migrations/0002_character_progress.sql`
  (`server/db/database_migrations.gd:3`).
- The accounts of the characters live in the table `accounts`, which the
  migration `server/db/migrations/0003_accounts.sql` creates. The row of an
  account holds the hash of the password, the salt of the hash, and the
  algorithm, so the database never holds a password itself. The migration
  adds the flag `characters.password_set` as well, which tells that the
  character owns a password. The repositories are
  `server/db/account_repository.gd` for PostgreSQL and
  `server/db/memory_account_repository.gd` for the in-memory fallback, and
  the storage hands both of them to the session service
  (`server/db/character_storage.gd:60`). The hash itself is built by
  `server/db/password_hasher.gd`: Argon2id of RFC 9106 (19 MiB of memory,
  three passes) for every new hash, built in the native module of the
  project, and PBKDF2-HMAC-SHA256 with 600000 iterations, built from the HMAC
  of Godot, for the rows that were written before and for the fallback.
  The hash carries its parameters, so a row that was written with another
  number of iterations is still checked the way it was written, and the
  column `password_algo` names the algorithm, so both formats can live next
  to each other.
- The chat lives in `server/systems/chat_system.gd` and
  `server/systems/party_system.gd`. The server decides who receives a message
  (`server/world/server_world.gd:50`), and the loopback scenario
  `tests/integration/chat_loopback.tscn` walks the zone and the party channel.
