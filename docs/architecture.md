# Architecture

The server is authoritative. Clients send intent and receive snapshots/events.
Movement simulation is shared by client and server and must not depend on UI or rendering.

This document describes the layers as they exist in the repository, the boundaries
between them, and the path a player action takes from the keyboard to a snapshot
in the client. Every claim points at the file and the line that implements it.

## Layers

### shared/ — executed by the client and by the server

`shared/` holds the code both sides run. It must not reach into a client UI or a
server session.

- `shared/protocol/protocol_constants.gd` — the protocol version (13: the
  secure channel of v11, the accounts of v12, the fast liveness of v13), the two
  protocol channels (`SNAPSHOT_CHANNEL` 0 and `EVENT_CHANNEL` 1 at
  `shared/protocol/protocol_constants.gd:5` and
  `shared/protocol/protocol_constants.gd:6`), the size limit of a packet
  (`shared/protocol/protocol_constants.gd:13`), the rate limit of a peer
  (`shared/protocol/protocol_constants.gd:17`), and every opcode
  (`shared/protocol/protocol_constants.gd:26`). `to_transport_channel()`
  (`shared/protocol/protocol_constants.gd:54`) maps a protocol channel to the
  transport channel, because Godot reserves two ENet channels.
- `shared/protocol/packet_codec.gd` — the envelope. `encode()`
  (`shared/protocol/packet_codec.gd:22`) serializes the envelope with
  `var_to_bytes` and rejects a packet above the size limit; `decode()`
  (`shared/protocol/packet_codec.gd:39`) parses it and rejects a wrong
  protocol version, a wrong type, or a missing field.
- `shared/sim/movement_simulation.gd` — the deterministic movement
  (`shared/sim/movement_simulation.gd:5`). It clamps the input magnitude and
  the position to the world extent, and it is called by the client prediction
  and by the server simulation alike.
- `shared/data/game_data_registry.gd` — the loader and the validator of the
  JSON registries (`shared/data/game_data_registry.gd:32`).
- `shared/data/simulation_config.gd` — the loader and the validator of
  `resources/data/simulation.json` (`shared/data/simulation_config.gd:97`).
- `shared/data/zone_content.gd` — the content of a zone: its mob types, its
  NPCs, and the positions of its mobs (`shared/data/zone_content.gd:16`,
  `shared/data/zone_content.gd:37`, `shared/data/zone_content.gd:68`).
- `shared/net/connection_options.gd` — the address and the port of the
  server, from the command line, the environment, or the fallback of the caller
  (`shared/net/connection_options.gd:25`, `shared/net/connection_options.gd:39`).
- `shared/logging/project_logger.gd` — the levels of the logger used by the
  server bootstrap (`shared/logging/project_logger.gd:8`).

### client/ — the windowed client

- `client/scripts/client_net.gd` — the net layer of the client: the ENet peer
  (`client/scripts/client_net.gd:97`), the packet loop
  (`client/scripts/client_net.gd:126`), the dispatcher
  (`client/scripts/client_net.gd:151`), and the sender
  (`client/scripts/client_net.gd:652`).
- `client/scripts/main.gd` — the scene controller: it owns the input, the
  prediction, the snapshot buffer, and the panels
  (`client/scripts/main.gd:96`, `client/scripts/main.gd:304`,
  `client/scripts/main.gd:591`).
- `client/scripts/world_snapshot_parser.gd` — the parser of the snapshot. It
  never trusts the payload and checks every entry against the registries
  (`client/scripts/world_snapshot_parser.gd:18`).
- `client/scripts/entity_view_manager.gd` — the views of the entities, the
  interpolation of the remote players, and the nameplates
  (`client/scripts/entity_view_manager.gd:66`,
  `client/scripts/entity_view_manager.gd:129`).
- `client/scripts/hud_controller.gd`, `client/scripts/chat_panel.gd`,
  `client/scripts/inventory_panel.gd`, `client/scripts/npc_dialog_panel.gd`,
  `client/scripts/quest_tracker_panel.gd`, `client/scripts/zone_panel.gd` —
  the interface, built in code.
- `client/scripts/npc_greeting_tracker.gd` — the moment when an NPC greets
  the player: the tracker watches the distance between the player and the
  NPCs of the zone and returns the NPCs that greet the player now
  (`client/scripts/npc_greeting_tracker.gd:24`).
- `client/scripts/quest_progress_reporter.gd` — the changes of the quests of
  the player: the reporter compares the quest states of the last snapshot with
  the states of the new one and returns the messages of the changes
  (`client/scripts/quest_progress_reporter.gd:30`).
- `client/scripts/quest_log_panel.gd` — the log of the quests: the panel shows
  the last events of the quests and only what the server reported
  (`client/scripts/quest_log_panel.gd:25`).
- `client/scenes/main.tscn` — the main scene of the project
  (`project.godot:18`).
- `client/shaders/` — the shaders of the terrain, the water, the foliage, and
  the characters.
- `client/scripts/character_mesh_builder.gd` — the body of a character. It
  builds the procedural body and it loads the models of `assets/characters/`,
  with the procedural body as the fallback
  (`client/scripts/character_mesh_builder.gd:109`).
- `assets/characters/` — the models of the characters: `base_character.glb`
  for the players and `boss_character.glb` for the mini-boss. The files are
  built by the project itself, they are not downloaded.

### server/ — the headless server

- `server/main/server_main.gd` — the entry point. It loads the config, the
  registries, and the storage, wires the listener to the world, and pumps both
  of them (`server/main/server_main.gd:21`, `server/main/server_main.gd:100`).
  The scene is `server/main/server_main.tscn`.
- `server/main/server_bootstrap.gd` — a bare `SceneTree` bootstrap without
  the world (`server/main/server_bootstrap.gd:7`).
- `server/net/server_listener.gd` — the ENet listener, the rate limit, and the
  packet router (`server/net/server_listener.gd:44`,
  `server/net/server_listener.gd:79`).
- `server/net/server_session.gd` — the per-peer session: the handshake
  timeout, the request counter, and the sender
  (`server/net/server_session.gd:21`, `server/net/server_session.gd:27`,
  `server/net/server_session.gd:35`).
- `server/net/crypto_worker_pool.gd` — the pool of the threads that do the
  heavy arithmetic of the handshake: `Thread` + `Mutex` + `Semaphore`,
  a job in and a finished job out.
- `server/crypto/crypto_jobs.gd` — the arithmetic of the handshake as data:
  the check and the hash of a password, the change of a password, and the
  derivation of the keys of the channel.
- `server/crypto/crypto_backend.gd` — the choice of the backend of the
  arithmetic. `prepare()` (`server/crypto/crypto_backend.gd:76`) reads the
  mode once and loads the native module if it is asked for,
  `resolve_mode_from()` (`server/crypto/crypto_backend.gd:125`) takes the mode
  from the arguments of the command line first, from the environment variable
  `MMORPG3D_CRYPTO_MODE` after them, and falls back to `auto`, and
  `effective_mode()` (`server/crypto/crypto_backend.gd:184`) names the backend
  that the arithmetic actually uses.
- `server/world/server_world.gd` — the map from a peer to its zone, the chat,
  the party, and the router of every player request
  (`server/world/server_world.gd:18`, `server/world/server_world.gd:357`).
- `server/world/server_zone.gd` — one zone: its players, its mobs, its NPCs,
  its drops, and its simulation step (`server/world/server_zone.gd:47`,
  `server/world/server_zone.gd:547`).
- `server/systems/` — the rules: `loot_system.gd`, `quest_system.gd`,
  `npc_system.gd`, `trade_system.gd`, `equipment_system.gd`,
  `consumable_system.gd`, `chat_system.gd`, `party_system.gd`, and the
  components `inventory_component.gd` and `equipment_component.gd`.
- `server/systems/character_state_system.gd` — the conversion between the
  stored character and the live player state
  (`server/systems/character_state_system.gd:25`,
  `server/systems/character_state_system.gd:92`).
- `server/systems/mob_behavior_system.gd` — the behavior of the mobs of a
  zone. `build_patrol_route()`
  (`server/systems/mob_behavior_system.gd:48`) builds the route of the patrol
  from the positions of the registry, `measure_route_radius()`
  (`server/systems/mob_behavior_system.gd:63`) measures the radius of that
  route, and `advance_mob()`
  (`server/systems/mob_behavior_system.gd:75`) decides what the mob does on
  one step of the simulation: the patrol, the aggro, the chase, the attack,
  the death, and the leash that brings the mob home. The module reports the
  attack and never changes the health of a player itself.
- `server/systems/character_session_service.gd` — the identity of a
  character: the handshake, the session claim, and the save
  (`server/systems/character_session_service.gd:96`,
  `server/systems/character_session_service.gd:150`).

### tools/ — the launch scripts

`tools/run_server.ps1` starts the headless server with a port and a database
mode, and `tools/run_client.ps1` starts the client against a running server,
with or without a window. Both scripts resolve the Godot executable and pass
the values through the environment, so the two sides agree without a rebuild.

`tools/export_character.ps1` builds the models of the characters. It runs
`tools/character_export/export_character.gd` in the headless mode of Godot:
the script builds the body with the same builder as the client
(`client/scripts/character_mesh_builder.gd`), adds the details and the
animation clips, and writes the glTF binary files into `assets/characters/`.
After the export the script refreshes the import cache of Godot, because the
client loads the models as imported resources.

`tools/capture_client_window.ps1` saves a picture of the window of the client.
It is the visual check of the art pipeline: the picture shows the character of
the model of the project.

### native/crypto — the module of the cryptography

`native/crypto/` is a GDExtension of C++ with the arithmetic of the handshake:
the scalar multiplication of X25519 and the PBKDF2-HMAC-SHA256 of the hash of
the password. The class `NativeCrypto` is registered in
`native/crypto/src/register_types.cpp`, the implementation is in
`native/crypto/src/x25519.cpp` and in `native/crypto/src/sha256.cpp`, and the
build is described by `native/crypto/SConstruct` and driven by
`native/crypto/build_all.ps1`. The library is loaded by
`server/crypto/crypto_backend.gd:152`. The module gives the same bytes as the
GDScript of the project, so the protocol of version 11 and the hashes in the
database do not change.

### native/postgres — the database driver

`native/postgres/` is a GDExtension: a synchronous `libpq` adapter. The class
`PostgresConnection` is registered in
`native/postgres/src/register_types.cpp:13`, the implementation is in
`native/postgres/src/postgres_connection.cpp`, and the build is described by
`native/postgres/SConstruct`. The extension is loaded by the script
`server/db/database_bootstrap.gd:3`. `native/godot-cpp/` is the submodule
with the bindings; it is not part of the game code.

## Who reads and who writes

- The registries and the simulation config are read only. They are loaded at
  the start of the server (`server/main/server_main.gd:28`,
  `server/main/server_main.gd:33`) and at the start of the client
  (`client/scripts/main.gd:97`, `client/scripts/main.gd:101`). Nothing in the
  runtime writes them; a balance change is a change of the JSON.
- The server writes the characters of the live sessions into the repository
  (`server/main/server_main.gd:218`) and into the database row.
- The client writes only the identity of its character into
  `user://character_identity.json` (`client/scripts/character_identity.gd:15`),
  never progress.
- The client writes nothing into the world state. It sends intent only.

## The heavy computation of the handshake

A login costs about two seconds of arithmetic: the hash of the password with
PBKDF2-HMAC-SHA256 (600 000 iterations) and three scalar multiplications of
X25519. That arithmetic is pure: it reads nothing from the world of the
server and writes nothing to it, so it runs in the threads of the worker
pool while the main thread of the server keeps reading the packets of the
clients.

- `server/crypto/crypto_jobs.gd` — the arithmetic as data. A job carries
  the numbers of the work and returns the numbers of the result. It never
  reads the repository and never touches the scene. The random numbers of a
  job (the salt of a hash, the ephemeral key and the challenge of an
  exchange) are made by the caller in the main thread, so the random source
  of the engine stays in that thread.
- `server/net/crypto_worker_pool.gd` — the pool itself: `Thread` +
  `Mutex` + `Semaphore`. The main thread gives a job with `submit()` and
  takes the finished jobs with `poll_results()`. The pool serves the job of
  the password before the job of the key exchange, because the password is
  the last step of a handshake and the client waits for it inside the
  handshake timeout. The number of the threads is 6 by default, and the
  environment variable `MMORPG3D_CRYPTO_WORKERS` sets another number.
- `server/systems/character_session_service.gd` — the service splits the
  authentication into three stages: `_prepare_authentication()` reads the
  character and the account and checks the secret of the character in the
  main thread, the pool does the arithmetic, and `_finish_authentication()`
  writes the account and the character in the main thread. The synchronous
  `authenticate()` keeps its old behaviour and returns the same dictionary,
  so the callers that know nothing about the pool are unaffected.
- `server/net/server_listener.gd` — the listener submits the jobs of the key
  exchange, of the handshake, and of the password change, and applies their
  results in `_poll_crypto_jobs()` in the main thread.
- `server/main/server_main.gd` — the pool belongs to the server: it is
  created at the start and shut down in `_exit_tree()`.

The rule of the split: the repository and the scene stay in the main thread,
the arithmetic goes to the pool. A thread of the pool never sees a
repository, a node, or a session.

### The backend of the arithmetic

The pool of the threads does not change the arithmetic itself: it only decides
where the arithmetic runs. The backend is chosen by
`server/crypto/crypto_backend.gd` and it has three modes:

| Mode | What it does |
|---|---|
| `auto` (the default) | takes the native module when it is on the disk, and the GDScript otherwise |
| `native` | asks for the native module and falls back to the GDScript with an error in the log |
| `gdscript` | always takes the GDScript of the project |

The priority of the settings is: the argument of the command line first, then
the variable of the environment `MMORPG3D_CRYPTO_MODE`, then the mode `auto`.
The argument of the project (`-- --crypto-mode=...`) wins over the argument of
the engine (`--crypto-mode=...`), because the arguments of the project belong
to the program itself.

The GDScript and the native module give the same bytes, so the mode changes
the speed of the handshake and nothing else: the protocol of version 11, the
cryptographic parameters, and the hashes in the database stay the same.

The measured cost of one login on the machine of the project (28 logical
processors, `tools/bench_login_scaling.gd`):

| Backend | 1 thread | 6 threads | 12 threads |
|---|---|---|---|
| GDScript | 2210 ms per login, 0.45 logins/s | 548 ms per login, 1.83 logins/s | 1198 ms per login, 0.84 logins/s |
| Native module | **564 ms per login, 1.77 logins/s** | **102 ms per login, 9.79 logins/s** | **53 ms per login, 18.99 logins/s** |

The burst of 50 bots without a pause between the starts
(`tools/run_load_test.ps1 -BotCount 50 -StaggerMilliseconds 0`) is the check
that matters: the GDScript logged in 16 bots of 50 and lost 34 of them with a
handshake timeout, the native module logged in 50 bots of 50 in 6.8 s without a
lost bot. The pool of the threads stays in the code even with the native
module: the pool is what keeps the main thread of the server free.

The live PostgreSQL 18.1 costs about the same as the memory: the median of the
login is 2635 ms in the mode `postgres` and 2619 ms in the mode `memory`, both
modes logged in 50 bots of 50, and the CPU of the load was 17.6 % against
16.3 %. The storage is not the bottleneck of the login.

## The behavior of the mobs

The mobs of a zone are not decoration. The zone advances them on every step of
the simulation (`server/world/server_zone.gd:591`) and asks the behavior module
what every mob does (`server/world/server_zone.gd:631`). The module is
`server/systems/mob_behavior_system.gd`, and it is a pure function of the state
of the mob, of its definition from the registry, and of the players of the
zone:

- **patrol** — the mob walks the route of its home. The route is built from
  the positions of the registry of the kind of the mob
  (`server/systems/mob_behavior_system.gd:48`), it holds up to three points,
  and the patrol runs at 45 % of the speed of the mob and rests 2 seconds on a
  point of the route;
- **aggro** — the mob notices the nearest living player inside of the
  `aggro_range` of its definition and keeps the player it already chases as
  long as that player stays alive
  (`server/systems/mob_behavior_system.gd:130`);
- **chase** — the mob runs to the player;
- **attack** — the mob hits the player when the player is in range. The module
  reports the attack (`server/systems/mob_behavior_system.gd:173`) and the zone
  applies the damage with the rules of the combat of the zone, so the behavior
  does not replace the combat, it builds on it;
- **death** — a mob without health is `dead` and does nothing until the zone
  respawns it;
- **respawn** — the zone returns the dead mob to its home after the
  `respawn_seconds` of its kind (`server/world/server_zone.gd:602`) and the
  behavior goes back to `idle`;
- **leash** — the mob may leave its home by `aggro_range` times 1.75 plus the
  radius of its route (`server/systems/mob_behavior_system.gd:118`), so a mob
  that was pulled away comes home when the player escapes.

The quest givers are the NPCs of the zone, and the client side of the work with
them is three modules: `client/scripts/npc_greeting_tracker.gd` decides when an
NPC greets the player, `client/scripts/quest_progress_reporter.gd` turns the
difference of the quest states of two snapshots into the messages of the
changes, and `client/scripts/quest_log_panel.gd` shows those messages. The
tracker of the quests (`client/scripts/quest_tracker_panel.gd`) shows the state
of the accepted quests, and the dialogue panel
(`client/scripts/npc_dialog_panel.gd`) holds the quests of the NPC. The client
never decides the state of a quest: it reports what the server sent.

### 1. Input

The client reads the input in `_physics_process()`
(`client/scripts/main.gd:304`). The movement direction comes from
`_resolve_movement_input()` (`client/scripts/main.gd:1299`) and the mouse
navigation from `_advance_navigation()` (`client/scripts/main.gd:1324`). The
client predicts its own movement with the shared simulation
(`client/scripts/main.gd:324`), and it never decides damage, loot, or a
position of another player.

### 2. The client net layer

The intent goes to `ClientNet.send_movement_intent()`
(`client/scripts/client_net.gd:486`) and every request leaves the client
through `ClientNet.send_packet()` (`client/scripts/client_net.gd:652`). The
other requests follow the same path: `request_zone_transfer()`
(`client/scripts/client_net.gd:494`), `request_ability_cast()`
(`client/scripts/client_net.gd:504`), `request_loot_pickup()`
(`client/scripts/client_net.gd:515`), `request_trade()`
(`client/scripts/client_net.gd:577`), `request_chat()`
(`client/scripts/client_net.gd:605`).

### 3. The encoding of the packet

`send_packet()` takes the next number of the sequence
(`shared/protocol/packet_codec.gd:15`) and calls `PacketCodec.encode()`
(`client/scripts/client_net.gd:656`). The envelope holds the protocol
version, the opcode, the sequence, and the payload; it is serialized with
`var_to_bytes` and rejected when it is larger than the limit
(`shared/protocol/packet_codec.gd:22`).

### 4. ENet

The packet goes to the server peer on the transport channel of the event
channel and with the reliable flag (`client/scripts/client_net.gd:662`). On the
server the ENet listener polls in `poll()` (`server/net/server_listener.gd:56`)
and reads the packets of the ready peers. The listener was started by
`start()` (`server/net/server_listener.gd:44`).

### 5. The server listener

`handle_packet()` (`server/net/server_listener.gd:79`) creates the session of
an unknown peer, rejects a packet on a wrong channel, applies the rate limit of
the session (`server/net/server_session.gd:27`), decodes the envelope, and
routes the opcode. A request is validated before it is routed: the payload of a
movement intent has to be a `Vector2`
(`server/net/server_listener.gd:232`), the zone of a transfer has to be a
non-empty string (`server/net/server_listener.gd:243`), the item of an equip
request has to be a non-empty string
(`server/net/server_listener.gd:285`). The listener does not change the world
itself; it emits a signal, and `server/main/server_main.gd` is the subscriber.

### 6. The systems

`server/main/server_main.gd:111` receives the movement intent and calls
`ServerWorld.set_input_direction()` (`server/world/server_world.gd:349`),
which forwards it to the zone of the peer
(`server/world/server_zone.gd:534`). The zone advances its own simulation in
`advance()` (`server/world/server_zone.gd:547`): the fixed step of
`simulation_step_seconds` moves the players with the shared simulation, and it
advances the respawns and the AI of the mobs
(`server/world/server_zone.gd:575`, `server/world/server_zone.gd:591`).

The other requests reach their rule through `ServerWorld`: a cast
(`server/world/server_world.gd:373`), a loot pickup
(`server/world/server_world.gd:499`), an equip
(`server/world/server_world.gd:510`), an NPC interaction
(`server/world/server_world.gd:550`), a trade
(`server/world/server_world.gd:576`), a chat message
(`server/world/server_world.gd:50`), and a party request
(`server/world/server_world.gd:133`). The zone delegates the rules to the
systems of `server/systems/`: the loot to `loot_system.gd`
(`server/systems/loot_system.gd:32`), the quests to `quest_system.gd`
(`server/systems/quest_system.gd:98`), the NPC rules to `npc_system.gd`
(`server/systems/npc_system.gd:20`), the prices to `trade_system.gd`
(`server/systems/trade_system.gd:52`).

### 7. The assembly of the snapshot

The zone builds a snapshot per observer in `create_snapshots()`
(`server/world/server_zone.gd:658`) and hands its own state to
`ZoneSnapshotBuilder.build()` (`server/systems/zone_snapshot_builder.gd:51`).
The builder only formats: it keeps the players, the mobs, the NPCs, and the
drops inside the interest radius, and it caps every kind, so the packet keeps
its size (`server/systems/zone_snapshot_builder.gd:17`,
`server/systems/zone_snapshot_builder.gd:23`,
`server/systems/zone_snapshot_builder.gd:28`). The world merges the snapshots
of all zones (`server/world/server_world.gd:605`), and the server sends them
in `_process()` (`server/main/server_main.gd:104`) through
`broadcast_world_snapshots()` (`server/net/server_listener.gd:376`) on the
snapshot channel, which is unreliable.

### 8. The parsing on the client

The client reads the packets in `ClientNet._process()`
(`client/scripts/client_net.gd:126`) and routes them in `handle_packet()`
(`client/scripts/client_net.gd:151`). A packet of the snapshot channel is
emitted as `world_snapshot` (`client/scripts/client_net.gd:166`).
`main.gd` receives it in `_on_world_snapshot()`
(`client/scripts/main.gd:591`), parses it with
`WorldSnapshotParser.parse()` (`client/scripts/world_snapshot_parser.gd:18`),
and rejects the whole snapshot when an entry does not fit the registries. The
parsed positions go into the snapshot buffer
(`client/scripts/main.gd:673`), and `_render_snapshot_buffer()`
(`client/scripts/main.gd:684`) interpolates the remote players between the two
snapshots around the render time, while the local player is corrected towards
the authoritative position by `local_reconciliation_factor`
(`client/scripts/main.gd:724`).

## The registries of the data and their consumers

The JSON registries live in `resources/data/`: `items.json`,
`abilities.json`, `mobs.json`, `progression.json`, `quests.json`,
`npcs.json`, and `vendors.json`. The paths are listed in
`shared/data/game_data_registry.gd:4`. The world configuration lives next to
them in `resources/data/simulation.json`.

The loader is `GameDataRegistry.load_all()`
(`shared/data/game_data_registry.gd:32`). It reads every file, checks the
schema version and the fields of every entry
(`shared/data/game_data_registry.gd:151`), and then checks the references
between the registries (`shared/data/game_data_registry.gd:297`). A broken
file, a broken entry, or a broken reference fails the load, and the headless
server does not start (`server/main/server_main.gd:35`).

The consumers:

- The server resolves the definitions of the mobs, the items, the progression,
  the quests, the NPCs, and the vendors of its zones
  (`server/world/server_zone.gd:63`).
- The server resolves the abilities of a cast
  (`server/world/server_world.gd:384`).
- The client resolves the type of a mob instance from the same registry, so
  the wire carries only the identifier of the instance
  (`client/scripts/main.gd:107`).
- The client validates every snapshot entry against the registries
  (`client/scripts/world_snapshot_parser.gd:18`).
- The client builds the panels from the registries
  (`client/scripts/main.gd:120`, `client/scripts/main.gd:124`).

The vendor registry is the only source of the prices. A trade request names
the item and the quantity, and the server resolves the price again for every
trade (`server/systems/trade_system.gd:52`).

## Zones and the transition between them

The zones of the world are configured in `resources/data/simulation.json`:
`zone_ids` lists the zones, and `zones` describes every one of them. The
config is validated at the load: the identifiers have to be unique and
non-empty, and every zone of `zone_ids` needs a description
(`shared/data/simulation_config.gd:97`,
`shared/data/simulation_config.gd:34`). A zone names its `name_key`, its
`mob_types`, its `npc_ids`, and optionally its `mob_positions`
(`shared/data/simulation_config.gd:50`).

The world builds one `ServerZone` per configured zone
(`server/world/server_world.gd:23`), and a zone takes only its own content:
the mob instances come from `ZoneContent.build_mob_instances()`
(`server/world/server_zone.gd:75`, `shared/data/zone_content.gd:37`) and the
NPCs from `NpcSystem.build_states()` (`server/world/server_zone.gd:71`,
`server/systems/npc_system.gd:20`). The zones of the world therefore differ
in their mobs and in their NPCs, and each of them has its own snapshot.

The transition is a request of the client and a decision of the server:

- The zone panel lists the zones of the config
  (`client/scripts/zone_panel.gd:90`) and emits the chosen one.
- `main.gd` sends the request (`client/scripts/main.gd:813`).
- The listener validates it and emits the signal
  (`server/net/server_listener.gd:243`).
- The server moves the player: the state is taken out of the current zone and
  put into the target one (`server/world/server_world.gd:357`).
- The server answers with the result
  (`server/net/server_listener.gd:479`), and the client shows it
  (`client/scripts/main.gd:821`). An unknown zone is rejected with the reason
  `unknown_zone` (`server/main/server_main.gd:118`).

## The persistence

The characters live in a repository. `server/db/character_storage.gd` decides
where they live: the mode comes from the command line
(`--db-mode=`), from the environment (`MMORPG3D_DB_MODE`), or from the
default `auto` (`server/db/character_storage.gd:33`). The mode `auto` asks
for PostgreSQL and falls back to the in-memory repository when the driver or
the database is not there (`server/db/character_storage.gd:75`); the mode
`postgres` stops the server instead.

With PostgreSQL the server connects and applies the migrations before it opens
its listener (`server/db/database_bootstrap.gd:14`). The migrations are the
files `server/db/migrations/0001_create_characters.sql` and
`server/db/migrations/0002_character_progress.sql`
(`server/db/database_migrations.gd:3`). The rows are written by
`server/db/character_repository.gd`: the insert is
`server/db/character_repository.gd:13`, the update of an existing character is
`server/db/character_repository.gd:26`, and the load is
`server/db/character_repository.gd:47`.

What is stored: the level, the experience, the gold, the zone, the position,
the health, the resource, the inventory, the equipment, and the quests
(`server/systems/character_state_system.gd:92`,
`server/systems/character_session_service.gd:150`).

When it is stored: when the player disconnects
(`server/main/server_main.gd:202`) and on a regular interval, every
`character_autosave_interval_seconds` (`server/main/server_main.gd:106`).

The cluster of the machine is PostgreSQL 18.1 (the service
`postgresql-X64-18` on `127.0.0.1:5432`, the database `mmorpg3d`, and the
role `mmorpg3d_app`); the keys live in the file `.env.local` next to the
project, and `tools/run_server.ps1` reads that file into the environment of
the server.

What it needs: a PostgreSQL server, the environment variables
`MMORPG3D_DB_HOST`, `MMORPG3D_DB_PORT`, `MMORPG3D_DB_NAME`, and
`MMORPG3D_DB_USER` (`server/db/database_bootstrap.gd:6`), and the built
native extension. The extension has to be compiled with SCons, because the
bindings of `native/godot-cpp/` are needed; the build command is described in
the README.

The identity of a character is a bearer token. The client keeps the identifier
and the secret in `user://`, sends them in the handshake, and receives the
stored progress back (`server/net/server_listener.gd:140`,
`server/systems/character_session_service.gd:96`). A client without the secret
of a character is rejected (`server/systems/character_session_service.gd:135`).

## The tests

### Unit tests

The unit tests are the scripts of `tests/unit/`. Every one of them exposes a
`run()` that returns `true`, and `tests/unit/run_unit_tests.gd` calls them
one after another and stops at the first failure
(`tests/unit/run_unit_tests.gd:43`). The run ends with the line
`UNIT_TESTS_OK` (`tests/unit/run_unit_tests.gd:226`).

They cover the protocol and the codec (`protocol_constants_test.gd`,
`packet_codec_test.gd`), the movement (`movement_simulation_test.gd`), the
world and the zones (`server_world_test.gd`, `zone_content_test.gd`), the
registries (`game_data_registry_test.gd`, `item_catalog_test.gd`,
`npc_registry_test.gd`, `hub_layout_test.gd`), the rules
(`combat_system_test.gd`, `player_combat_test.gd`,
`character_progression_test.gd`, `loot_inventory_test.gd`,
`loot_chance_test.gd`, `equipment_test.gd`, `consumable_test.gd`,
`quest_system_test.gd`, `trade_system_test.gd`, `currency_test.gd`,
`chat_system_test.gd`, `party_system_test.gd`, `keepalive_test.gd`), the
persistence (`character_session_service_test.gd`,
`character_state_system_test.gd`), and the client side
(`inventory_panel_test.gd`, `hud_controller_test.gd`,
`world_builder_test.gd`, `world_liveness_test.gd`,
`mouse_navigation_test.gd`, `character_mesh_builder_test.gd`,
`character_animator_test.gd`), the behavior of the mobs and the quests of the
client (`mob_behavior_test.gd`, `npc_greeting_tracker_test.gd`,
`quest_progress_reporter_test.gd`), and the cryptography and the storage
(`secure_channel_test.gd`, `password_hash_test.gd`,
`crypto_worker_pool_test.gd`, `crypto_backend_test.gd`,
`native_crypto_test.gd`, `account_repository_test.gd`).

The command is:

```
godot --headless --path <project> --script tests/unit/run_unit_tests.gd
```

### The loopback scenarios

The loopback scenarios live in `tests/integration/`. Every scenario is a scene
with a script: `network_loopback.tscn`, `client_ui_loopback.tscn`,
`quest_loopback.tscn`, `npc_behavior_loopback.tscn`, `trade_loopback.tscn`,
`chat_loopback.tscn`, `landscape_loopback.tscn`, `hub_content_loopback.tscn`,
`persistence_loopback.tscn`, `zone_content_loopback.tscn`,
`keepalive_loopback.tscn`, and `auth_loopback.tscn`. The runner
`tests/integration/run_integration_tests.ps1` starts every scene headless and
stops at the first failure. The project has twelve of them, and a green run
prints twelve tokens `*_LOOPBACK_OK`.

A scenario starts the production listener and the production `ClientNet` in
one process, so the proof covers the real transport, the real handshake, and
the real snapshot. `network_loopback.gd` walks the handshake of two clients,
the rejection of a wrong protocol version, the movement, the transfer between
the zones, and the rejection of an unknown zone. `persistence_loopback.gd`
plays the life of a character: the client receives its identity, it makes
progress, it leaves, the server stores the progress, the client comes back
with the same identity and finds the progress, and a client with a foreign
secret is rejected (`tests/integration/persistence_loopback.gd:194`).

The scenarios that need a live PostgreSQL are not part of the runner:
`postgres_driver_spike.gd`, `postgres_character_repository_test.gd`, and
`postgres_driver_load_test.gd` are started by hand against a disposable
cluster.

## The points of extension

- A new opcode: the constant in `shared/protocol/protocol_constants.gd:26`,
  the router of the listener in `server/net/server_listener.gd:79`, the
  dispatcher of the client in `client/scripts/client_net.gd:151`, and the
  request method of the client next to
  `client/scripts/client_net.gd:486`.
- A new behavior of a mob: the rules in
  `server/systems/mob_behavior_system.gd` and the call of the zone in
  `server/world/server_zone.gd:631`. The state of the mob travels to the
  client in the snapshot, so a new field of the behavior needs the parser of
  the client as well.
- A new registry: the path in `shared/data/game_data_registry.gd:4`, the
  fields in `validate_entry()` (`shared/data/game_data_registry.gd:151`),
  and the references in `validate_references()`
  (`shared/data/game_data_registry.gd:297`).
- A new zone: a description of the zone in `resources/data/simulation.json`
  and the identifier in `zone_ids`. The world builds it without a change of
  the code (`server/world/server_world.gd:23`).
- A new rule of the gameplay: a script in `server/systems/` that validates
  and decides, called by `server/world/server_zone.gd` or by
  `server/world/server_world.gd`. The rule never sends anything itself.
- A new column of the character: the export in
  `server/systems/character_state_system.gd:92`, the save in
  `server/systems/character_session_service.gd:150`, the SQL in
  `server/db/character_repository.gd:13`, and a migration in
  `server/db/migrations/`.
