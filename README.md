# mmorpg3D

Godot 4 MMORPG vertical-slice project.

## Requirements

- Godot 4.7 or newer
- Windows for the editor/client
- Linux for the server target; Docker is optional
- PostgreSQL 18.1 for the live storage of the characters (optional: without
  it the server keeps the characters in the memory of the process)

The server and the client run without anything else: the server falls back to
the in-memory repository when PostgreSQL is not there. The full stack asks for
more, and the list of it is at the end of
[Running the server and the client](#running-the-server-and-the-client).

## Project documents

- [docs/plan.md](./docs/plan.md) — roadmap, current state, and the handoff for the next session
- [docs/protocol.md](./docs/protocol.md) — network protocol, opcodes, and snapshot format
- [docs/data_registries.md](./docs/data_registries.md) — schemas of the JSON game data registries
- [docs/architecture.md](./docs/architecture.md) — module overview

## Client

```powershell
godot --path D:\Dev\mmorpg3D --editor
```

The main client scene is `client/scenes/main.tscn`.

The client draws the characters with the models of the project and keeps
a procedural character as the fallback. It also selects LOW, MEDIUM, or HIGH
graphics quality automatically, based on the graphics adapter. Set
`mmorpg3d/graphics/quality` in `project.godot` to `"low"`, `"medium"`,
`"high"`, or `"auto"` to override the automatic selection, or force it for
one run with the argument `--graphics-quality=` or the environment variable
`MMORPG3D_GRAPHICS_QUALITY`.

![The client of the project with the character model](./docs/images/character-model-client.png)

![The client with the new mobs and the new quest](./docs/images/content-expansion-client.png)

The second picture is a live client against a live server: the new kinds of
the mobs stand in the world (`Cave Rat`, `Venom Spider`), the new quest
giver `Varn` offers the new quests, and the tracker of the quests shows the
new quest `Venom Ledger` with its progress.

### The sign-in of the player

An ordinary start of the client opens the screen of the sign-in: the player
writes the name of the account and its password, signs in, or makes an
account, and the language of the interface is chosen there as well, so the
texts are read in Russian or in English.

The list of the languages always shows the language the interface is written
in, so the player never reads a list that names one language while the texts
are in another one. The choice switches the whole client: the screen of the
sign-in, the screen of the characters, the HUD, the chat, the panels of the
items and of the quests, and the names above the heads are read again in the
new language. The list is built by `client/scripts/locale_service.gd`, which
also tells the language of the interface from the locale of the machine, so a
machine without a translation of its own language gets the default English.

The server owns the accounts: it checks the password, it keeps the hash of
it in PostgreSQL, and it answers with the characters of the account. The
screen of the choice of a character shows that list with the level and the
zone of every character, creates a new character, and opens the world with
the character that the player picked.

A client that comes back keeps the identifier of the character, its secret,
and the login of the player in `user://character_identity.json`, so the
player comes back to the character without typing the password again. The
path of that file is set with the environment variable
`MMORPG3D_IDENTITY_PATH`, so a check of the project never touches the
identity of the player of the machine.

The demo and the checks of the project skip the screen of the sign-in: the
client opens a session of the world on its own with the argument
`--auto-login` or with the environment variable `MMORPG3D_AUTO_LOGIN=1`.

The tool `tools/live_login_capture.gd` drives the real screens against a
live server and saves the pictures of the steps: the screen of the sign-in,
the refusal of a wrong password, the screen of the characters, the world,
and the return to the character with the saved secret. The client starts it
with the argument `--scripted-login`, and the account and the character come
from `MMORPG3D_LIVE_LOGIN`, `MMORPG3D_LIVE_PASSWORD`, and
`MMORPG3D_LIVE_CHARACTER`; the pictures land in `MMORPG3D_CAPTURE_DIR`.
### The art pipeline

The models of the characters are the work of the project itself: nothing is
downloaded, and no external model is used, so the files carry no license
questions.

- `assets/characters/base_character.glb` — the model of the players;
- `assets/characters/boss_character.glb` — the model of the mini-boss, which
  the client draws with the boss shader;
- `assets/mobs/<mob_id>.glb` — the model of every kind of the mob: the slime,
  the wolf, the rat, the lurker, the spider, and the sentinel. The client
  draws a mob with the model of its kind and falls back to the procedural body
  when the file is not there.

The models are built by a tool, so they can be rebuilt at any time:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/export_character.ps1
```

The script builds the models in the headless mode of Godot
(`tools/character_export/export_character.gd`), writes the glTF binary files
into `assets/characters`, and refreshes the import cache of Godot, because
the client loads the models as imported resources. The body of the model comes
from the same builder that draws the procedural character
(`client/scripts/character_mesh_builder.gd`), and the exporter adds the
details and the animation clips `Idle`, `Walk`, `Run`, and `Attack`,
which the client plays through `client/scripts/character_animator.gd`.

The models of the mobs come from the same pipeline: the exporter
(`tools/character_export/export_mobs.gd`) builds one model per kind of the
mob, with the height and the radius of the kind taken from the registry of
the mobs (`resources/data/mobs.json`), so the model matches the nameplate and
the collision shape of the client. The mini-boss is not built there: its model
belongs to the pipeline of the character models, and that pipeline stays as it
is.

The client uses the models from the quality `MEDIUM` up: on `LOW` it draws
the procedural body, because the model is heavier than the plain cylinders.
When a model file is not there, the client writes a warning and falls back to
the procedural character, so the game still runs without the models.

A fresh copy of the project has no import cache of Godot yet. The editor
imports the models on the first start, and the script above does the same for
a headless run, so the client finds the models as imported resources.

## Running the server and the client

Two scripts start the two sides of the game. They take the port and the address
as parameters, so a server can run next to another one and a client can join a
server on another machine:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_server.ps1 -Port 7788 -DatabaseMode auto
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_client.ps1 -Address 127.0.0.1 -Port 7788
```

The scripts find Godot themselves: they take the executable of `GODOT_BIN`,
then the `godot` command of the `PATH`, then the first Godot 4.7 executable
of `D:\Dev`. The `-GodotPath` parameter names the executable directly. The
server writes its log to `server.log`, the client to `client.log`, next to
the project.

The same values are readable without the scripts, so a deployment can start
the processes itself:

| Value | Command line | Environment | Default |
|---|---|---|---|
| Port of the server | `--server-port=7788` | `MMORPG3D_SERVER_PORT` | `7788` |
| Address of the server (client only) | `--server-address=127.0.0.1` | `MMORPG3D_SERVER_ADDRESS` | `127.0.0.1` |
| Storage of the characters (server only) | `--db-mode=auto` | `MMORPG3D_DB_MODE` | `auto` |

The command line wins over the environment, and the environment wins over the
values of `resources/data/simulation.json`. The arguments of Godot after the
separator belong to the project, so they are written after `--`:

```powershell
godot --headless --path D:\Dev\mmorpg3D --scene res://server/main/server_main.tscn -- --server-port=7799 --db-mode=memory
```

### Database modes

The server keeps the characters in PostgreSQL or in the memory of the process.
The mode `--db-mode=` decides which one is used:

- `auto` (the default) asks for PostgreSQL and falls back to the in-memory
  repository when the native driver or the database is not there. The server
  writes a warning with the reason of the fallback into the log and starts
  anyway, so a machine without a database can still run the game.
- `postgres` asks for PostgreSQL and stops the server with the code `2` when
  it is not there. Use it for a deployment that must not lose a character.
- `memory` keeps the characters in the memory of the server process. The
  progress of a character is gone when the server stops, and every client
  starts a new character.

The in-memory repository follows the same contract as the PostgreSQL one
(`server/db/memory_character_repository.gd` against
`server/db/character_repository.gd`), so the gameplay does not change with
the mode.

### PostgreSQL

The PostgreSQL path needs four environment variables: `MMORPG3D_DB_HOST`,
`MMORPG3D_DB_PORT`, `MMORPG3D_DB_NAME`, and `MMORPG3D_DB_USER`. The
password `MMORPG3D_DB_PASSWORD` is optional for a local cluster that trusts
the connection. The server connects and applies the migrations before ENet
starts, and a missing configuration, an unavailable database, or a migration
error exits the server with the code `2`.

### Typical errors

- **`Server database initialization failed: Required environment variable
  MMORPG3D_DB_HOST is not set.`** — the mode `postgres` asks for a database
  that is not configured. Set the four variables, or use the mode `auto` or
  `memory`.
- **`PostgreSQL is not available (...); the server uses the in-memory
  repository`** — a warning, not an error: the server fell back to the memory.
  The characters of this run are gone when the server stops.
- **`PostgreSQL GDExtension is not loaded.`** — the native library is
  missing. The server falls back to the memory in the mode `auto`; see
  [PostgreSQL driver spike](#postgresql-driver-spike) for the build of the
  library.
- **`Failed to start ENet server: 5`** — the port is taken. Another server
  listens on it: choose another port with `-Port`.
- **`Rejected protocol mismatch`** — the client and the server run a
  different build of the project. Start both from the same directory.
- **`The character already exists` / `character_in_use`** — two clients use
  the same character. The client of the second one has to start a new
  character, or the file `user://character_identity.json` of the client has to
  be removed.

### The check of a live server

The scenario `tests/integration/live_server_client_probe.gd` connects to a
server that runs in another process. It uses the production `ClientNet`, so
the client side of the check is the code that the windowed client runs. The
scenario connects, reads the handshake, waits for a world snapshot, asks the
server for another zone, and waits for the snapshot of that zone:

```powershell
godot --headless --path D:\Dev\mmorpg3D --script res://tests/integration/live_server_client_probe.gd -- --server-address=127.0.0.1 --server-port=7788
```

The run ends with `LIVE_PROBE_OK` and the code `0` when the handshake, the
snapshot, and the zone transfer worked; otherwise it ends with
`LIVE_PROBE_FAILED` and the code `1`.

A client with a window joins the same server and shows the world of the zone
and the state of the character:

![The client of the project against a running server](./docs/images/client-live-server.png)

### The full stack

The server and the client run with Godot alone. The full stack asks for more,
and every part of it is a separate tool:

| Part | What for | What to install |
|---|---|---|
| Godot 4.7 | the editor, the client, and the server | the official build of Godot 4.7 or newer |
| PostgreSQL | the characters of a deployment | a PostgreSQL server (the client needs the development files of the same version) |
| The native driver | the connection to PostgreSQL | the `template_release` libraries of `native/postgres`, the `libpq` of the PostgreSQL installation, and the toolchain below |
| The native module of the cryptography | the arithmetic of the handshake in C++ | the `template_release` library of `native/crypto` (the script of the build makes it) and the toolchain below |
| The toolchain | the build of the native driver | Visual Studio C++ Build Tools on Windows, a C++ compiler, Python with SCons, and `pkg-config` with `libpq-dev` on Linux |
| Git | the history and the submodules | Git, and `git submodule update --init --recursive` for `native/godot-cpp` |

The build of the native driver is described in
[PostgreSQL driver spike](#postgresql-driver-spike). The driver is optional:
without it the server keeps the characters in the memory and writes that into
the log.

## Multiplayer sandbox

Start the headless server in one terminal:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_server.ps1 -Port 7788 -DatabaseMode auto
```

Then launch the project twice (for example, in two terminals):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_client.ps1 -Address 127.0.0.1 -Port 7788
```

Both clients connect to `127.0.0.1:7788`. The address and the port come
from the command line, then from the environment, then from
`resources/data/simulation.json`; see
[Running the server and the client](#running-the-server-and-the-client).
The character is driven by the mouse: **left click** walks to a point of the
terrain, talks to an NPC, or picks up the loot; **double click** or **right
click** an enemy starts the auto attack and the character walks into range by
itself; **drag** turns the camera and the **wheel** zooms it. **WASD** still
moves the character relative to the camera and drops the destination of the
mouse, and **Escape** stops the walk and the attack.
Each client shows both players, predicts its own movement, and interpolates
server snapshots.
The server filters snapshots by the configured `interest_radius` (16 world units
by default) and always includes the observing player. Close the server with
`Ctrl+C` when finished. Client player bodies use `CharacterBody3D` as a platform
adapter: the shared movement simulation still determines target positions, while
remote players are interpolated from snapshots. Player collision layers are
disabled until collision rules are authoritative on the server.

The world is a generated landscape: a heightmap terrain with rolling hills
around a flat hub, a forest of trees, and rocks. The terrain and the props are
built from a fixed seed, so every client shows the same map, and they are
decoration only — they never touch the server state. The playable area is
`world_half_extent` units around the spawn point, and the server sends the
mobs, the NPCs, and the drops of the `interest_radius` around a player.

The ground is alive. The grass is one MultiMesh of 24 000 tufts
(`foliage_count`), so the whole field costs a single draw call, and a shader
(`client/shaders/foliage_wind.gdshader`) bends the tips in waves of wind and
lets the sun through the blades. The tufts keep away from the plaza of the hub
and never grow in the lake, and the trees and the rocks do not grow in the
water either. The lake north-west of the hub uses a stylized shader
(`client/shaders/stylized_water.gdshader`): the depth of the ground under
every vertex of the surface is baked into the mesh, so the water runs from
light turquoise at the shore to deep blue in the middle, with a white foam
along the line of the shore.

The hub itself is laid out by hand in the registries. The quest givers and the
vendor stand next to the spawn point, the training slimes hold the glade to
the west, the wolves patrol the woods to the east, the rats run around the
plaza, the venom spiders crawl at its edge, and the mini-boss waits on
its own spot to the north. A mob type owns a list of spawn points, and the
server creates one instance per point, so the hub holds fifteen mobs of five
kinds. The dungeon holds seven mobs of four kinds: the wolves, the mini-boss,
the bog lurker, and the ruin sentinel, and it lays them out on its own. The instances of a type share its statistics, and a quest counts the
defeats of the type, not of a single instance. The layout is checked
automatically: no two entities of the hub stand too close, everything stays
inside the world and within a walk of the spawn point, and every equipment
slot has an item the player can actually obtain.

Every player carries a nameplate above the head with the level of the
character, a bar for the health, and a bar for the resource. The mobs and the
NPCs carry nameplates of their own: the name in the color of the kind of the
entity, the level in brackets, a marker of the quests above the NPC (`!` when
the quest is ready to be handed in, `?` when it is available), and a compact
bar of the health that shows up only when the entity was hit or when it is
the target. The damage and the healing float up over the entity as numbers.
The panels of the interface can be hidden: **I** toggles the inventory panel,
**C** toggles the chat panel. The window opens at 1600×900 and can be resized:
the interface scales with it and never gets cut. **Esc** closes the open
windows one by one and drops the target when nothing is open, **F11** switches
between the windowed and the fullscreen mode, the wheel of the mouse zooms the
camera over the world and scrolls the list under the pointer over the
interface, and a click over the world takes the focus away from the chat, so
the movement keys work right away.

The interface of the client is a heads-up display of the usual MMO kind, and it
is built in code so it can be checked without the editor:

- the frame of the character in the top left corner holds the level, the
  health, the resource, and the gold;
- the frame of the target next to it appears when the player aims at a mob,
  and the ring under the entity marks the target in the world;
- the action bar in the bottom center holds the five abilities on the keys
  **1** to **5** and the quick consumables on the keys **6** to **8**, and the
  thin bar under it shows the progress of the level;
- the quick access in the bottom right corner opens the inventory (**I**) and
  the party (**P**);
- the chat in the bottom left corner is almost transparent until the pointer
  or the input line is on it, and it can filter the history to the messages of
  the system;
- the tracker of the quests floats over the right edge without a frame.

`client/scripts/ui_theme_factory.gd` builds the theme of all of it: a dark
surface with a bronze frame, rounded corners, and a warm text. The terrain
uses a procedural shader (`client/shaders/terrain_pbr.gdshader`) that mixes the
grass of the flat ground with the rock of the steep slopes, and the zone has a
sky with a sun, volumetric fog, glow, and ambient occlusion.

![The interface of the client](./docs/images/client-interface.png)

![The lake west of the hub](./docs/images/lake.png)

Each zone holds the mobs of the registries. **SPACE** uses `starter_slash`and **E** uses `heavy_strike` on the nearest living mob. **Q** uses
`guard_break`, **R** uses `whirlwind`, and **T** uses `second_wind`. The server
enforces target, range, damage/heal, resource cost, and separate cooldowns. Mob health is
shown in the status panel, and a defeated mob respawns after its configured
8 seconds. The slime pursues nearby players and attacks according to its mob
data; players have 100 health and respawn at their zone spawn after 3 seconds
if defeated. After a zone transfer, the entry position becomes that zone's
respawn point.

### The behavior of the mobs

The mobs of a zone do not stand still. The rules of the behavior live in
`server/systems/mob_behavior_system.gd`, and the zone asks that module what
every mob does on every step of the simulation:

- **patrol** — the mob walks the route of its home: the route starts at the
  place of the spawn and goes through the other places of the kind of the
  mob, up to three points. The patrol uses 45 % of the speed of the mob and
  rests 2 seconds on a point of the route, so the difference between a walk
  and a run stays visible;
- **aggro** — the mob notices the nearest living player inside of its
  `aggro_range` of the registry and keeps the player it already chases as
  long as that player stays alive;
- **chase** — the mob runs to the player, and the leash holds it near the area
  of its route: the leash is `aggro_range` times 1.75 plus the radius of the
  route, so a mob that was pulled away comes home when the player escapes;
- **attack** — the mob hits the player when it is in range, and the zone
  applies the damage with the rules of the combat of the zone. The behavior
  module reports the attack and never changes the health of a player itself;
- **death** — a mob without health lies dead and stops everything;
- **respawn** — the dead mob returns to its home after the `respawn_seconds`
  of its kind (8 seconds by default) and starts again from the behavior
  `idle`.

The quest givers are the NPCs of the hub, and they work with the player in
real time: the client greets an NPC once when the player walks into its reach
(`client/scripts/npc_greeting_tracker.gd`), the NPC turns towards the player,
and the greeting happens again after the player leaves the reach and comes
back. The panel of the dialogue holds the quests of the NPC, the tracker of
the quests in the top-left corner shows the progress of the accepted quests,
and the log of the quests (`client/scripts/quest_log_panel.gd`) reports what
changed: a quest was taken, the progress of a quest grew, a quest is ready to
be handed in, and the reward of a quest. The log shows only what the server
reported, so it never changes the state of a quest.

The inventory panel on the right shows the six equipment slots, the carried
items, their level requirements, and their stat bonuses. The list of the
carried items scrolls, so a full inventory is always reachable with the wheel
of the mouse. Clicking an item selects it: the item is shown in the status
line under the list together with its bonuses, and the panel offers its
action; a double click acts on the item right away. **Equip** sends an
`EQUIP_ITEM` request, clicking a filled gear slot sends `UNEQUIP_ITEM`, and
**Use** on a consumable sends `USE_ITEM`. The server decides whether the
request is accepted; the panel only renders the authoritative snapshot, so an
item above the character level stays locked and a potion is never wasted while
health is full.

**V** talks to the closest NPC in interaction range. The dialogue panel at the
bottom shows the localized dialogue and the quests of that NPC: **Accept**
sends `NPC_INTERACT` with the action `accept`, **Turn in** sends it with
`turn_in`. The quest tracker in the top-left corner lists the accepted quests
with their progress. The server counts kills, item pickups, and conversations,
and hands out the reward of a quest only once. A hand-in is rejected when the
reward does not fit into the inventory, so no experience is lost.

Gold is the currency of the slice. The server pays it for quest hand-ins and
mob defeats, it survives a zone transfer, and the status panel shows the
balance the server reported. Talking to the vendor opens a trade section in
the dialogue panel: **Buy** sends `TRADE_REQUEST` with the action `buy`,
**Sell** sends it with `sell`. A request only names the item and the quantity;
the price always comes from the vendor registry on the server, and the server
checks the vendor, the assortment, the level requirement, the balance, and the
inventory space before anything changes. A rejected trade leaves the balance
and the inventory untouched.

Mob loot is no longer a fixed list. Every item in a mob's `loot_item_ids`
still drops on defeat, while the items in its `loot_chances` list only drop
when the server rolls at or below their chance, so the rare equipment of the
training guardian is a rare drop.

The chat panel on the left holds the chat history, a field to write a message,
and a switch between the **Zone** and the **Party** channel. A zone message
reaches every player of the zone, a party message only the members of the
party. The server checks the length of a message and the number of messages a
player sends per second, and it decides who receives a message. The party
section of the panel lists the members of the party, invites the other players
of the zone, and leaves the party again. A group holds up to
`party_max_size` players, only the leader invites, and the leadership passes
to another member when the leader leaves.

The simulation config defines in-memory zones `starter` and `dungeon`; clients
start in the first configured zone. `ClientNet.request_zone_transfer(zone_id)`
is available for server-validated transfers, but there is not yet a portal or
zone-selection UI.

The character survives a reconnect. On the first connection the server issues
the character an identifier and a secret, and the client keeps both in
`user://character_identity.json`. Every following handshake carries that pair,
so the server restores the level, the experience, the gold, the inventory, the
equipment, the quests, the zone, and the position of the character. The
progress is written back to PostgreSQL when the player leaves and on a regular
interval. The client never sends progress, only the identity, so a modified
client cannot grant itself anything; a client that does not own the secret of a
character is rejected. The secret is a bearer token and the transport is still
plain ENet, so a full login with a protected transport is a separate step.

The server loads the versioned item, ability, mob, quest, NPC, vendor, and
progression JSON registries before listening. Their initial schema and
cross-reference rules are described in
[docs/data_registries.md](./docs/data_registries.md). The item
catalog holds 30 items: six weapons, armor for all six slots, five
consumables, and six quest items. Every equipment slot has at least one item
that can be obtained from mob loot or a quest reward. The mob catalog holds
seven kinds of the mob with seven different roles: the training slime, the
training wolf, the training guardian, the cave rat, the bog lurker, the venom
spider, and the ruin sentinel. The quest catalog holds nine quests with kill,
collect, and talk objectives, and three quest givers hand them out. The NPC
catalog holds four NPCs, and the vendor catalog holds one trader with an
explicit assortment of 24 items and explicit prices, which is the only place a
trade price comes from.

## Unit checks

```powershell
godot --headless --path D:\Dev\mmorpg3D --script tests/unit/run_unit_tests.gd
```

The suite holds the check of the service of the accounts
(`tests/unit/account_session_service_test.gd`): a registration, a sign-in,
the refusal of a wrong password, the characters of a login, a foreign
account, a foreign secret, and the rotation of the secret of a character.

It holds the check of the language of the interface as well
(`tests/unit/locale_service_test.gd`): the languages the client offers, the
language the interface shows, and the list of the languages on the screen of
the sign-in.

It holds the check of the algorithm of the hashes of the passwords
(`tests/unit/password_algorithm_test.gd`): the choice of Argon2id for a new
hash, the two formats of the row, the old hash of PBKDF2 with its 600 000
iterations, and the fallback to PBKDF2 without the native module.

It holds the check of the liveness of a session
(`tests/unit/session_liveness_test.gd`): a live session, the threshold of the
silence, the wait of the answer, a session that is gone without an answer, an
answered session that keeps its character, and the forgetting of a peer.

## Network integration check

```powershell
$env:GODOT_BIN = "D:\Dev\Godot_v4.7.2-stable_win64.exe"
powershell -NoProfile -ExecutionPolicy Bypass -File tests/integration/run_integration_tests.ps1
```

The loopback check starts one headless ENet server, two production `ClientNet`
clients, and one incompatible raw client in-process. It checks both successful
handshakes, rejection of the unsupported protocol version, presence of both
players in world snapshots, server-side movement, a successful transfer between
zones with isolated snapshots, and an explicit rejection for an unknown zone.
It also verifies a server-authoritative hit, cooldown enforcement, and range
rejection, plus independent execution of the heavy strike while slash is on
cooldown, an equipment request for an item the player does not own, and two
item-use rejections (a non-consumable and an item that is not carried).

The integration scene of the client interface loads the production client scene against an
in-process server and verifies that a snapshot reaches the inventory panel:
six gear slots, the granted loot stacks, and a consumable use request that the
server rejects while the player is at full health. It also checks that the
interface and the world do not fight over the input: the wheel of the mouse
over the panel scrolls the list and does not move the camera, over the world
it zooms the camera, and the escape key closes the open window.

The integration scene of the quest walks the full quest cycle against the production
client scene: talk to the NPC, accept the quest, defeat the target mob, and
hand the quest in. It checks that the dialogue panel lists the NPC quests, that
the quest tracker reports the progress, and that the hand-in grants the reward
exactly once.

The integration scene of the trade walks the full trade cycle against the production
client scene: talk to the vendor, buy an item with the gold of the player,
equip it, and see the stat bonus. It then forges a trade request against an
NPC that does not trade and checks that the server rejects it and leaves the
balance untouched.

The integration scene of the chat starts two production client scenes against one
in-process server and walks the social loop: a zone message reaches the other
player, an invitation creates a party, a party message reaches the members,
and a party message no longer reaches the player that left the party.

The integration scene of the landscape checks the landscape and the interface against the
production client scene: the terrain and the props are built, the flat ground
of the scene is replaced, the nameplate of a player shows the level and the
bars, and the inventory and the chat panel can be hidden and shown again.

The integration scene of the hub walks the content of the hub with two real
clients against an in-process server. The positions of the NPCs and of the
mobs are taken from the registries as they are: the first client walks to the
quest giver, accepts a quest, completes it, hands it in, defeats a slime of
the glade, picks up its loot, and buys a potion from the vendor, while the
second client writes into the zone chat and joins the party.

The integration scene of the persistence plays the life of a persisted character: the
client receives its identity, defeats a slime, picks up the loot, and leaves.
The server stores the progress. The client then comes back with the same
identity and finds its level, experience, gold, and inventory where it left
them, while a client with a foreign secret is rejected.

The integration scene of the mobs walks the behavior of the mobs: a mob patrols its
route, notices a player inside of its aggro range, chases and attacks that
player, comes back when the player escapes, and dies and respawns after the
configured time. The scene checks the leash of the mob as well: a mob that was
pulled far from its home returns to its route.

The integration scene of the zone checks the content of a zone against the
registries: the mobs and the NPCs of the zone stand where the registries say,
and a player can walk into the dungeon of the zone.

The integration scene of the keepalive checks the keepalive of the connection: the
client sends the keepalive packets of the protocol and the server keeps the
session open.

The integration scene of the authentication checks the authentication against the live
database of the machine: the handshake of a registered account, the rejection
of a wrong password, the rejection of a foreign identity, and the rejection
of an unprotected or replayed packet.

The integration scene of the account walks the account of a player against the
production client scene: the registration of a login, the refusal of a wrong
password, the characters of the account, and the return to the character with
the saved secret.

The integration scene of the account screens checks the screens of the account themselves:
the screen of the sign-in opens before the characters, the registration opens
the screen of the characters, the player signs out and comes back, and the
screens close when the player walks into the world. It checks the list of the
languages of the sign-in screen as well: the list shows the language of the
interface, the choice of another language reads the texts of the screen again
in that language, and the language of the interface comes back afterwards.

The integration scene of the reconnect checks the disconnect and the reconnect of a
character: the client takes a quest, defeats a mob, picks up the loot and
equips it, then a second client with the same secret is refused with
`character_in_use` and the secret of the character in the database stays the
same. A client with a foreign secret is refused with `identity_mismatch`,
and the client that comes back finds the state of its character character by
character the same as before the disconnect. The scene also checks the three
levels of the detection of the loss of the connection: a live session answers
the question of the server and keeps its character, a client that says
goodbye releases its character at once, and a client that does not answer is
released after the timeout of the question.

The runner starts every scene of the list and stops at the first failure. A
finished run of the fifteen scenes of the project prints fifteen tokens
`COMBAT_LOOPBACK_OK`, `CLIENT_UI_LOOPBACK_OK`, `QUEST_LOOPBACK_OK`,
`NPC_BEHAVIOR_LOOPBACK_OK`, `TRADE_LOOPBACK_OK`, `CHAT_LOOPBACK_OK`,
`LANDSCAPE_LOOPBACK_OK`, `HUB_CONTENT_LOOPBACK_OK`,
`PERSISTENCE_LOOPBACK_OK`, `RECONNECT_LOOPBACK_OK`,
`ZONE_CONTENT_LOOPBACK_OK`, `KEEPALIVE_LOOPBACK_OK`, `AUTH_LOOPBACK_OK`,
`ACCOUNT_LOGIN_LOOPBACK_OK`, and `ACCOUNT_UI_LOOPBACK_OK`.

## Load test

The load test measures the server with bots that speak the protocol of the
real client. Every bot is a headless Godot process with the production
`ClientNet` inside, so a bot does the key exchange of X25519, sends the
password of its character, receives the world snapshots of the zone, walks,
attacks a mob, and works with the inventory. Every bot keeps its identity in
its own directory of `user://`, so the bots of a run never overwrite the
identity of each other.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_load_test.ps1 -BotCount 50
```

The script starts the server through `tools/run_server.ps1` in the mode
`memory`, starts the bots with a pause between them, waits until every bot
is in the world, and then lets all of them play at the same time. The run of
50 bots takes about four minutes on a machine of 2026: about two and a half
minutes of logins and half a minute of load. The numbers of the run go into
`logs/load_test/<date and time>/`:

| File | What is in it |
|---|---|
| `summary.md` | the table of the numbers of the run |
| `summary.json` | the same numbers for a tool |
| `server.log` | the log of the server, with the refusals and the errors |
| `server_metrics.csv` | the CPU and the memory of the server, every second |
| `ccu_timeline.csv` | the number of the bots in the world, every second |
| `reports/bot_*.json` | the report of every bot |
| `bots/bot_*.log` | the log of every bot |

The parameters are `-BotCount` (50 by default), `-Port`, `-Address`,
`-DurationSeconds` (30), `-ConnectTimeoutSeconds` (300),
`-StaggerMilliseconds` (3000), `-DatabaseMode` (`memory`), and
`-GodotPath`.

### The measured run

The numbers below come from a run of 50 bots on Godot 4.7.2 on Windows
(28 logical processors, 16 GB of memory), with the server in the mode
`memory`:

| Metric | Value |
|---|---|
| Bots requested | 50 |
| Bots logged in | 50 |
| Peak CCU in the load | 50 |
| Login phase | 152 s |
| Handshake, median / p95 / max | 3230 / 3881 / 3899 ms |
| Key exchange, median | 578 ms |
| Hello, median | 2138 ms |
| Snapshots per bot | 9.73 Hz |
| Snapshot size, mean / max | 1949 / 6144 bytes |
| Snapshot traffic of the run | 948 KB/s |
| Events per bot | 0.74 Hz |
| Movement intents of the run | 7298 |
| Attacks, accepted / rejected | 3 / 385 |
| Snapshot rate, first 5 s / last 5 s | 10.2 / 10.02 Hz |
| Server CPU, login phase | 86.4 % |
| Server CPU, load phase, mean / peak | 17.4 % / 29.2 % |
| Server memory, peak | 103 MB |
| Rate limit events | 0 |
| Handshake timeouts | 0 |

Two numbers of the table are limits of the scenario and not of the load: the
equipment requests were 0, because a fresh character carries no item, and the
attacks were almost all refused, because the mobs stand outside the radius of
interest of the spawn point.

The load itself is cheap: 50 clients in the world cost the server about a
sixth of a core and about 100 MB, and the rate of the snapshots does not fall
over the time of the run. The expensive part is the login. The server hashes
the password of the character with Argon2id (19 MiB of memory, three passes,
about 60 ms) and runs three scalar multiplications of X25519 for the
key exchange (about 146 ms each, about 440 ms for the handshake). The rows of
the accounts that were written before Argon2id are still checked with
PBKDF2-HMAC-SHA256 (600 000 iterations, about 1.8 seconds).

That arithmetic runs in the worker pool of the server
(`server/net/crypto_worker_pool.gd`), not in the main thread: the main
thread reads the packets of the clients, gives the arithmetic to the threads
of the pool, and applies the result when it comes back. The repository and
the scene stay in the main thread, and a thread of the pool never sees
either of them. The cryptographic parameters, the protocol of version 13, and
the limits of the server are the same as before.

### The burst without the pause

The run above starts the bots with a pause of 3 seconds, because a login
costs about two seconds of CPU. The same scenario without the pause is the
burst: all 50 bots connect at once. The numbers of the two runs, on the same
machine, with the same scenario:

| Metric | Before (HEAD `449789e`) | After (the worker pool) | After (the native module) |
|---|---|---|---|
| Bots logged in | 3 of 50 | 12 of 50 | **50 of 50** |
| Bots lost with a handshake timeout | 47 | 38 | 0 |
| Login phase | 60.4 s | 60.4 s | **6.8 s** |
| Handshake, median / p95 | 11725 / 11780 ms | 4902 / 7341 ms | 3125 / 4323 ms |
| Key exchange, median | 1550 ms | 1382 ms | 1561 ms |
| Hello (password and character), median | 9438 ms | 2946 ms | 1052 ms |
| Server CPU, login phase | 53.4 % | 163.5 % | 420.7 % |
| Server memory, peak | 99.4 MB | 100.9 MB | 104.4 MB |

The burst is four times better and still does not pass: the main thread is
no longer the bottleneck, but the work of a login is about 2.3 seconds of
CPU, and 50 logins are about 115 core-seconds. The parallel efficiency of
GDScript measured on this machine is at most four times (1.84 logins per
second on six threads against 0.45 on one), so inside the handshake timeout
of 10 seconds the server serves 12 to 18 logins. Twelve threads are worse
than six: the 50 bot processes take the same cores, and a run with 12 threads
logged in 0 of 50 bots.

The cryptography has left GDScript: the native module of `native/crypto`
runs X25519 and PBKDF2-HMAC-SHA256 in C++, and the same burst now logs in
50 bots of 50 in 6.8 seconds, without a lost bot and without a handshake
timeout. The measurement of one login of the arithmetic
(`tools/bench_login_scaling.gd`, 28 logical processors) tells the same:

| Backend | 1 thread | 6 threads | 12 threads |
|---|---|---|---|
| GDScript | 2210 ms per login, 0.45 logins/s | 548 ms per login, 1.83 logins/s | 1198 ms per login, 0.84 logins/s |
| Native module | **564 ms per login, 1.77 logins/s** | **102 ms per login, 9.79 logins/s** | **53 ms per login, 18.99 logins/s** |

The control run of the same scenario on the GDScript of the same machine
logged in 16 bots of 50 and lost 34 of them with a handshake timeout, so
the gap is the backend and not the scenario. The pause between the starts
of the bots stays a good way to fill 50 clients without the burst.


### The disconnect and the reconnect under the load

The scenario above keeps every bot connected. The scenario of the reconnect
adds the case of a broken connection. In the middle of the load phase the
runner writes the signal file `RECONNECT`, and every second bot of the run
loses its connection without saying goodbye: the socket stays open and
silent, so the server has to notice the loss of the connection by itself.
Half a second later the bot opens a new connection with the same identity
and the same character, and it plays on.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_load_test.ps1 `
    -BotCount 50 -DatabaseMode postgres -ReconnectBotCount 25
```

The new parameters are `-ReconnectBotCount` (the number of the bots that
lose their connection, 0 by default, so a run has no reconnect at all),
`-ReconnectAtSeconds` (the moment of the signal inside the load phase, the
middle of the phase by default), `-ReconnectTimeoutSeconds` (60), and
`-ReconnectDelaySeconds` (0.5). The parameter `-RecomputeOnly` rebuilds the
summary of a run that is already on disk, without a new load, so the numbers
of a run can be recalculated after the logs of the run are read again.

Every bot compares the state of its character before the disconnect and after
the reconnect: the gold, the level, the experience, the inventory, the
equipment, the quests, the zone, and the position. The numbers of the
reconnect go into the same summary of the run, and the report of every bot
holds the times of its own reconnect.

#### The measured run

The run below is against the live PostgreSQL 18.1 of the machine: 50 bots,
25 of them lost their connection in the middle of the load, on Windows with
28 logical processors and 16 GB of memory. The first column is the run of
the same scenario before the fix of the detection of the loss of the
connection, measured in the same worktree, against the same database, on
the same machine. The second and the third columns are the runs of the two
branches, each against its own base, and the last column is the run of the
merged `main`, where Argon2id and the fast detection of the loss of the
connection are together.

| Metric | Baseline (PBKDF2) | Argon2id branch | reconnect-speed branch | Merged main |
|---|---|---|---|---|
| Bots | 50 | 50 | 50 | 50 |
| Bots that dropped the connection | 25 | 25 | 25 | 25 |
| Bots that came back | 25 (100 %) | 25 (100 %) | 25 (100 %) | **25 (100 %)** |
| Reconnect, median | 10280 ms | 9136 ms | 3998 ms | **3110 ms** |
| Reconnect, p95 | 10765 ms | 9269 ms | 4785 ms | **3294 ms** |
| Reconnect, worst | 11155 ms | 9284 ms | 4904 ms | **3295 ms** |
| Release of the character by the server, median | 6262 ms | — | 2601 ms | **2588 ms** |
| New connection of the client, median | 510 ms | 501 ms | 514 ms | **512 ms** |
| Exchange of the keys, median | 8456 ms | — | 948 ms | **920 ms** |
| Handshake of the world, median | 10280 ms | — | 3998 ms | **3110 ms** |
| First snapshot of the world, median | 10341 ms | — | 4043 ms | **3200 ms** |
| Refusals of the server (`character_in_use`) | 0 | 0 | 71 | 70 |
| State kept | 25 of 25 | 25 of 25 | 25 of 25 | **25 of 25** |
| Identity kept | 25 of 25 | 25 of 25 | 25 of 25 | **25 of 25** |
| Handshake of the login, median | 934 ms | 559 ms | 928 ms | **572 ms** |
| Hello, median | 451 ms | 84 ms | 450 ms | **85 ms** |
| Server CPU, load phase, mean / peak | 39.6 % / 620.2 % | 31.4 % / 213.3 % | 42.7 % / 623.9 % | **34.2 % / 153.6 %** |
| Server memory, peak | 118.1 MB | 206.7 MB | 112 MB | 204.5 MB |
| Snapshots per bot | 9.54 Hz | 9.58 Hz | 9.79 Hz | 9.84 Hz |

The baseline column is the run of the same scenario before both fixes, taken
in the worktree of the `reconnect-speed` branch with the same
instrumentation, against the same database, on the same machine. The Argon2id
branch compared itself with its own PBKDF2 run (reconnect 10222 ms, hello
451 ms, CPU 39.7 % in average and 616.6 % at the peak, memory 117.5 MB), so
its numbers and the baseline column differ by the run, not by the scenario.

The four numbers of the check:

- **The return works.** Every bot that lost its connection came back, and
  every one of them came back as the same character: the identifier of the
  character did not change, the secret of the client matches the digest in
  the database, and the database holds exactly one row for every character.
- **The state is not lost.** The gold, the level, the experience, the
  inventory, the equipment, and the quests of the character are the same
  before the disconnect and after the reconnect. The only difference is the
  position: the server saves the position of the character at the moment it
  releases the stale session, and the character does not stop at once while
  the loss of the connection is still unnoticed (the median is 5.8 units,
  the maximum is 6.2). The character now stops after 1.5 seconds without
  input, and before that fix the divergence was 25 units.
- **The bottleneck was the password.** The reconnect took about nine
  seconds, and it was not the transport: the bot opens the new socket in half
  a second. The time went into the hash of the password of the account in
  the worker pool of the server: 25 bots come back at the same moment, and
  the pool serves them one after the other. With Argon2id the hash of the
  password costs about 60 milliseconds instead of about 1.8 seconds, and the
  median of the reconnect fell from 10222 ms to 9136 ms. The timeout of the
  transport of the server (5 to 10 seconds) and the release of the stale
  session added the rest.
- **The bottleneck is gone.** Before the fix the reconnect took about ten
  seconds, and most of it was the wait of the server for the timeout of the
  transport: the character was released only after 6.3 seconds of silence,
  and the new connection of the bot then waited in vain for the old session,
  so the exchange of the keys took 8.5 seconds. Now the server releases the
  character after 2.6 seconds of silence, and the whole reconnect takes four.
- **Both bottlenecks are gone in the merged `main`.** The run of the merged
  `main` has Argon2id and the fast detection together, and the reconnect
  takes 3.11 seconds: the hello of the login stays at 85 ms, the character
  is released after 2.59 seconds, and the reconnect of the merged `main` is
  faster than the run of either branch alone (9136 ms for Argon2id, 3998 ms
  for the fast detection).
- **The refusals are expected.** The server refused 71 handshakes with
  `character_in_use` in the run of the branch and 70 in the run of the merged
  `main`: the bot retries its handshake every half a second
  until the old session is released, and the server refuses the character
  that is still in use. The refusal is the correct answer, it is cheap (it
  happens before the check of the password), and it does not rotate the
  secret of the character.

#### The breakdown of the delay

Every stage of the reconnect carries a mark, so the delay is not one number
but a sum of the parts. The marks are in the report of every bot
(`reconnect_key_exchange_ms`, `reconnect_handshake_ms`,
`reconnect_world_entry_ms`) and in the log of the server, which writes the
moment of the release of every character:

```
Session release: character=<uuid> peer=<id> reason=<reason> at_unix=<seconds> silence_s=<seconds>
```

The stages of the run against the live PostgreSQL, measured from the moment
the bot lost its connection:

| Stage | Before | After | Merged main |
|---|---|---|---|
| The client opens the new connection | 510 ms | 514 ms | 512 ms |
| The server releases the character | 6262 ms | 2601 ms | 2588 ms |
| The exchange of the keys ends | 8456 ms | 948 ms | 920 ms |
| The handshake of the world is accepted | 10280 ms | 3998 ms | 3110 ms |
| The first snapshot of the world arrives | 10341 ms | 4043 ms | 3200 ms |

The server released every character with the reason `no_answer`: the client
did not answer the question of the server, so its socket was dead. The
release happened 2.60 to 2.73 seconds after the loss of the connection, which
is the threshold of the silence of 1.5 seconds plus the wait of 1.2 seconds
for the answer. The run of the merged `main` released all 25 characters the
same way, in 2.59 to 2.74 seconds, and asked the clients 72 questions.

#### The detection of the loss of the connection

The mechanism has three levels, and all three are needed:

1. **The heartbeat.** The client sends a keepalive every second instead of
   every two seconds, so the server knows that a client is gone after a
   missed keepalive.
2. **The question of the server.** A session that stays quiet for 1.5
   seconds is asked with a `PING`, and the server waits 1.2 seconds for the
   `PONG`. Only a session that does not answer is released, so a character
   is never released while its client is alive: two sessions never hold the
   same character at the same time, and the refusal `character_in_use`
   stays correct.
3. **The goodbye.** A client that leaves on purpose sends a `LOGOUT` before
   it closes the connection, so the server stores the progress of the
   character and releases it at once. The goodbye is reliable, and ENet
   delivers a reliable packet to the application only after the round trip
   of the confirmation, so the client keeps the connection open for twelve
   frames after the goodbye.

The limit of the peers of ENet grew from 50 to 128. With 50 bots and 25
reconnects the server refused the new connections while the old peers were
still held, and the refusal of ENet cost about 7.5 seconds of every
reconnect.

The limit lives in the code and not in the game data: `MAX_CLIENTS` in
`server/net/server_listener.gd:41` is the second argument of
`peer.create_server(port, MAX_CLIENTS, 2, 0, 0)`. The registries of
`resources/data/*.json` hold the game world and were not touched by the
change, so nothing in the data of the game depends on the number of the
peers of the server.

Why 50 was not enough: the scenario holds 50 bots in the world, and every
second one of them opens a second connection before the server has noticed
the loss of the old one. At the peak the server carries 50 old peers and 25
new ones at the same time, that is 75 connections, and the limit of 50 cut
them off. The limit of 128 leaves room for that moment with a margin: 50
bots that all reconnect at once need 100 peers, and the limit of 128 takes
them. The refusal was not a defect of the protocol but a refusal of the
transport, so the fix is a capacity and not a change of the rules of the
game.

The same scenario before the fix of this branch (6 bots, the same script)
shows what was broken: none of the bots came back, every one of them was
refused with `character_in_use`, and the refusal rotated the secret of the
character in the database, so the client lost the only secret it had and
could never come back to its character. The details are in `docs/plan.md`,
in the section "Актуализация 2026-12-11: disconnect/reconnect под нагрузкой".

## The release build of the server

The server of the project runs from the source with
`tools/run_server.ps1`. The release build is a separate executable that
runs without the editor:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_server.ps1
```

The script builds the native driver of PostgreSQL for the release template,
builds the native module of the cryptography for the release template, exports
the project with the preset `Headless Server`, and writes the file `override.cfg`
next to the executable. The file names the scene of the server, so the
exported server starts the server and not the client.

The build lands in `build/server`, and the server runs from there:

```powershell
cd build\server
.\mmorpg3d-server.exe --headless
```

The server and the client are two processes in two directories: the server
runs from `build/server`, and the client runs from the project with
`tools/run_client.ps1`. The client reaches the server over ENet, so the
port of the server is the port of the client:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_client.ps1 -Address 127.0.0.1 -Port 7788
```

The exported server needs the same environment as the server of the source:
the keys of the database and the port of the listener. The file
`.env.local` next to the project holds the keys of the database, and the
server reads it into the environment before it starts:

```powershell
$env:MMORPG3D_SERVER_PORT = "7788"
$env:MMORPG3D_DB_MODE = "postgres"
.\build\server\mmorpg3d-server.exe --headless
```

Without the native driver the exported server keeps the characters in the
memory, and it says so in the log of the start.

The release build was checked live against the PostgreSQL 18.1 of the machine:
the exported executable applied the migrations, opened the listener, and
reported the backend of the cryptography it used:

```
[INFO] Crypto backend: native (asked for: auto)
[INFO] Character storage: PostgreSQL (connection and migrations are ready)
[INFO] Server bootstrap initialized
[INFO] ENet server listening on port 7803
```

The build of the module is part of the build of the server: the script
`tools/build_server.ps1` calls `native/crypto/build_all.ps1` for the target
`template_release` itself, so the module is always the same build as the
export. Nothing has to be built by hand before the export.

#### What is not checked yet

- The Linux build of the native module (`linux.debug` and `linux.release` of
  `native/crypto/crypto.gdextension`) is not made on this machine, and the
  deployment of the server on Linux was not checked. The measurements of this
  document are the measurements of Windows.
- The live PostgreSQL was measured with the load test of the bots in the mode
  `postgres` and in the mode `memory`, but the deployment of the exported
  server under the full load was not measured.
- The game HUD is not finished: the ping and the jitter are not shown to the
  player.
- The X25519 of the GDScript of the project is not constant in time. The
  native module is, and the server uses it.
- The 67 test accounts of the live database are not cleaned up. They belong
  to the earlier runs and to other work, so they were left alone; the accounts
  of the runs of this project were deleted after the run.

### The native cryptography of the server

The handshake of the server costs about half a second of arithmetic: the hash
of the password with Argon2id (19 MiB of memory, three passes) or with
PBKDF2-HMAC-SHA256 (600 000 iterations) for the rows of the accounts that were
written before Argon2id, and three scalar multiplications of X25519. The
project carries two implementations of that arithmetic: the GDScript of the
project (`shared/protocol/x25519.gd` and `server/crypto/crypto_backend.gd`) and
a native module of C++ in `native/crypto`, which is constant time and much
faster. Both give the same bytes of PBKDF2, so the choice of the backend does
not change the protocol of version 13 and does not change the hashes in the
database. Argon2id needs the native module, so a server without the build of
the module falls back to PBKDF2 and writes the algorithm of the row.

`tools/build_server.ps1` builds the module before the export, with the same
call it uses for the driver of PostgreSQL:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File native/crypto/build_all.ps1 -Target template_release
```

The build of the module needs Visual Studio C++ Build Tools, Python with
SCons, and the submodule `native/godot-cpp`. The script of the module finds
the developer prompt of Visual Studio and the Python of the machine by
itself, and it fails when the library is not on the disk. The exported
server loads the library from the file
`native/crypto/bin/windows/mmorpg3d_crypto.windows.template_release.x86_64.dll`,
and the build puts that file next to the executable, in `build/server`.

The preset `Headless Server` excludes the sources of the module
(`native/crypto/src/*`), so the C++ files and the object files of the build
do not go into the pack, while the file `crypto.gdextension` and the library
itself do.

#### The modes of the backend

The mode comes from the argument `--crypto-mode=` or from the environment
variable `MMORPG3D_CRYPTO_MODE`:

| Mode | What it does |
|---|---|
| `auto` (the default) | takes the native module when it is there and the GDScript otherwise |
| `native` | asks for the native module and falls back to the GDScript with an error in the log, so a missing build never keeps the server from starting |
| `gdscript` | always takes the GDScript of the project |

The priority of the settings is: the argument of the command line, then the
variable of the environment, then the mode `auto`. The arguments of the engine
and the arguments of the project work the same way: `godot --crypto-mode=gdscript`
and `godot -- --crypto-mode=gdscript` say the same thing, and the arguments of
the project win over the arguments of the engine. The script
`tools/run_server.ps1` has the parameter `-CryptoMode` for the same setting.

The log of the start of the server names the backend:

```
[INFO] Crypto backend: native (asked for: auto)
```

Without the module the server starts on the GDScript and says so, and it
does not fall down:

```
[INFO] Crypto backend: gdscript (asked for: native)
[ERROR] The native crypto module is not there; the server uses the GDScript implementation
```

### The algorithm of the hashes of the passwords

The server never stores a password. It stores the hash of it, the salt that
was used for the hash, and the name of the algorithm in the column
`accounts.password_algo`, so a row is always checked with the algorithm it
was written with.

| Algorithm | What it is | When it is used |
|---|---|---|
| `argon2id` | Argon2id of RFC 9106: 19 MiB of memory, three passes, one lane, a salt of 16 bytes and a tag of 32 bytes | for every new hash of a password |
| `pbkdf2_sha256` | PBKDF2-HMAC-SHA256 with 600 000 iterations and a salt of 32 bytes | for the rows that were written before Argon2id, and for every new hash when the native module of the project is not there |

The hash carries its own parameters, so a row does not depend on the settings
of the server to be read:

```
argon2id$v=19$m=19456,t=3,p=1$<salt>$<hash>
pbkdf2_sha256$600000$<hash>
```

The Argon2id of the project lives in the native module of the cryptography
(`native/crypto/src/argon2.cpp` and `native/crypto/src/blake2b.cpp`), because
the `pgcrypto` 1.4 of PostgreSQL 18 knows the old functions of the hashing
(`des`, `xdes`, `md5`, `bf`, `sha256crypt`, `sha512crypt`) and not Argon2id:
`gen_salt('argon2id')` answers `Unknown salt algorithm`, and the salt
`$argon2id$...` of that extension is taken for the salt of `des` and gives a
hash of thirteen characters. The extension itself belongs to the database of
the project and is installed by the migration
`server/db/migrations/0005_pgcrypto.sql`; it is enabled in the live database
of the machine, but it does not compute Argon2id.

A server without the build of the native module does not fall down: it writes
the hashes of PBKDF2 and the algorithm of the row says so. The rows of
Argon2id cannot be checked without the module, so the module belongs to the
build of the server.

The checks of the algorithm are in `tests/unit/password_algorithm_test.gd`
(the choice of the algorithm, the two formats, the old hash of PBKDF2, and
the fallback) and in `tests/unit/password_hash_test.gd` (the format of the
hash of PBKDF2).

#### The measurement of the login and of the reconnect

The same run as the baseline (`tools/run_load_test.ps1`, 50 bots, 25 of them
lose the connection, 120 seconds of the load, PostgreSQL of the machine):

| Metric | PBKDF2 (the baseline) | Argon2id | Merged main |
|---|---|---|---|
| Hello (the password and the character), median | 451 ms | **84 ms** | **85 ms** |
| Handshake, median | 931 ms | **559 ms** | **572 ms** |
| Handshake, p95 | 979 ms | **606 ms** | **605 ms** |
| Reconnect, median | 10222 ms | **9136 ms** | **3110 ms** |
| Reconnect, p95 | 10769 ms | **9269 ms** | **3294 ms** |
| Reconnect, worst | 11125 ms | **9284 ms** | **3295 ms** |
| Reconnect, state and identity kept | 25 of 25 | 25 of 25 | 25 of 25 |
| Server CPU, load phase, mean | 39.7 % | **31.4 %** | **34.2 %** |
| Server CPU, load phase, peak | 616.6 % | **213.3 %** | **153.6 %** |
| Server memory, peak | 117.5 MB | 206.7 MB | 204.5 MB |

The price of the memory hard function is the memory: every hash of Argon2id
takes 19 MiB of the memory of the server while it runs, and the pool of the
threads of the handshake hashes up to six passwords at the same time. The
peak of the memory of the server grew from 117.5 MB to 206.7 MB, and the
peak of the CPU of the login phase fell from 616.6 % to 213.3 %, because the
arithmetic of the hash is much shorter.

The two fixes do not fight each other, and the merged `main` is better than
either of them alone: the hash of the password stays cheap (hello 85 ms),
and the reconnect falls to 3110 ms, because the server releases the character
in 2588 ms instead of waiting for the timeout of the transport. The memory
of the merged run stays at the level of the Argon2id run (204.5 MB against
206.7 MB), because the fast detection of the loss of the connection does not
cost the memory that the hash of the password costs.

### The check of the persistence of a character

The scenario `tests/integration/postgres_persistence_probe.gd` is the check
of a deployment: it uses the production `ClientNet`, so it speaks the
protocol of version 13 to the server exactly like the windowed client does.
The scenario has two phases, and the phase comes from the command line:

- the phase `register` starts without an identity, so the server creates a
  character and writes the account of the character to the database;
- the phase `login` reads the stored identity, so the server has to find the
  same character in the database and to check the password of the account.

```powershell
godot --headless --path D:\Dev\mmorpg3D --script res://tests/integration/postgres_persistence_probe.gd -- --server-address=127.0.0.1 --server-port=7788 --phase=register --identity=user://postgres_persistence_probe.json
godot --headless --path D:\Dev\mmorpg3D --script res://tests/integration/postgres_persistence_probe.gd -- --server-address=127.0.0.1 --server-port=7788 --phase=login --identity=user://postgres_persistence_probe.json
```

The run ends with `PROBE_OK` and the code `0` when the handshake worked, and
with `PROBE_FAILED` and the code `1` otherwise. The line of the result holds
the identifier of the character, the gold, the level, and the time of the
login in milliseconds.

### The measurements of PostgreSQL and of the memory

The script `tools/bench_postgres.ps1` runs the same measurement twice: once
with the mode `postgres` and once with the mode `memory`. The script measures
the login of a character in a new process, and it runs the load test of the
project with the bots of the production client net layer:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/bench_postgres.ps1
```

The summary of the run goes into `logs/benchmarks/<date and time>`, and the
file `benchmarks.json` holds the numbers of both modes.

The measured run of the project (Windows, 28 logical processors, 16 GB of
memory, Godot 4.7.2, the native module of the cryptography, 50 bots, 30 s of
load) gives the same numbers in both modes, and the storage is not the
bottleneck of the login:

| Metric | `postgres` | `memory` |
|---|---|---|
| Bots logged in | 50 of 50 | 50 of 50 |
| Login of a character, median | 2635 ms | 2619 ms |
| Login of a character, p95 | 2793 ms | 2679 ms |
| Server CPU, mean under load | 17.6 % | 16.3 % |
| Server working set, peak | 110.9 MB | 129.4 MB |
| Snapshot rate, mean | 9.69 Hz | 9.69 Hz |
| Handshake timeouts | 0 | 0 |

The live PostgreSQL 18.1 of the machine costs about the same as the memory:
the difference of the median of the login is 16 ms, and the CPU of the load
grows by 1.3 points. The mode `postgres` is therefore the right mode for a
deployment, because the progress of the characters survives the restart of
the server.

## PostgreSQL driver spike

The native extension in `native/postgres` is a synchronous `libpq` adapter.
The server initializes the database and applies migrations before opening its
listener. The character repository is wired to the live sessions: the level,
the experience, the gold, the inventory, the equipment, the quests, the zone,
and the position of a character are stored in PostgreSQL and restored on the
next connection.

Initialize the `godot-cpp` submodule:

```powershell
git submodule update --init --recursive
```

Windows builds require Visual Studio C++ Build Tools, Python with SCons, and
PostgreSQL development files. From an x64 Native Tools Command Prompt for
Visual Studio:

```cmd
set POSTGRESQL_PATH=C:\Program Files\PostgreSQL\18
python -m SCons -C native/postgres platform=windows target=template_debug arch=x86_64
```

Linux builds require a C++ toolchain, SCons, `pkg-config`, and `libpq-dev`:

```sh
python3 -m SCons -C native/postgres platform=linux target=template_debug arch=x86_64
```

A machine without a Linux toolchain can get both modules from the GitHub
Actions workflow `Build Linux native modules`. Run it manually with
`workflow_dispatch`, download the artifact `linux-native-x86_64`, and copy its
files into `native/crypto/bin/linux/` and `native/postgres/bin/linux/` of the
deployment. The workflow builds both `template_debug` and `template_release`
and checks that every library declared in the `.gdextension` files exists.

The PostgreSQL tests use the local cluster of the machine: PostgreSQL 18.1 in
`C:\Program Files\PostgreSQL\18`, the service `postgresql-X64-18` on the port
`5432`, and the database `mmorpg3d`. The role `mmorpg3d_app` owns the
database, and the server connects with the keys of the file `.env.local` next
to the project:

```powershell
$env:MMORPG3D_DB_HOST = "127.0.0.1"
$env:MMORPG3D_DB_PORT = "5432"
$env:MMORPG3D_DB_NAME = "mmorpg3d"
$env:MMORPG3D_DB_USER = "mmorpg3d_app"
$env:MMORPG3D_DB_PASSWORD = "<the password of the role>"
```

The file `.env.local` holds the same keys, and `tools/run_server.ps1` reads
the file into the environment of the server, so the mode `postgres` finds
the database without a manual setup. The file is outside git, so the
password of the machine never reaches the history.

The character repository test applies migrations and writes a fixture, so it
writes into the database of the machine:
```powershell
$env:PATH = "$env:POSTGRESQL_PATH\bin;$env:PATH"
& 'D:\Dev\Godot_v4.7.2-stable_win64.exe' --headless --path . --script tests/integration/postgres_driver_spike.gd
& 'D:\Dev\Godot_v4.7.2-stable_win64.exe' --headless --path . --script tests/integration/postgres_character_repository_test.gd
```

On Linux, with the temporary cluster listening on the same address and port:

```sh
godot --headless --path /path/to/mmorpg3D --script res://tests/integration/postgres_character_repository_test.gd
```

`tests/integration/sql/repository_statements.sql` holds the same statements as
the character repository, so the SQL can be checked against a live PostgreSQL
with `psql -f` even when the GDExtension cannot be loaded:

```sh
psql -h 127.0.0.1 -p 5432 -U mmorpg3d_app -d mmorpg3d \
  -v ON_ERROR_STOP=1 \
  -f server/db/migrations/0001_create_characters.sql \
  -f server/db/migrations/0002_character_progress.sql \
  -f server/db/migrations/0003_accounts.sql \
  -f tests/integration/sql/repository_statements.sql
```

To check that the extension loads and reports an unavailable database without
starting PostgreSQL:

```powershell
$env:PATH = "D:\Dev\mmorpg3D\native\postgres\bin\windows;$env:PATH"
& 'D:\Dev\Godot_v4.7.2-stable_win64.exe' --headless --path . --script tests/integration/postgres_driver_load_test.gd
```
