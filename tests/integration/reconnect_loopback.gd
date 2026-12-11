extends Node

## Loopback check of the reconnect of a character.
##
## The scenario plays the life of a character that loses its connection: the
## client makes progress, a second client tries to open the same character
## while the first one still holds it, the first one leaves, and a new client
## comes back with the same identity.
##
## The checks of the scenario are the ones of a real reconnect:
##
## - a client that opens a character of another session is refused, and the
##   refusal does not change the secret of the character, so the client that
##   owns it can come back;
## - the progress of the character survives the round trip: the gold, the
##   experience, the inventory, the equipment, and the quests;
## - the character stays the same one: the identifier does not change, the
##   repository holds one row for it, and the secret of the session is the one
##   the server issued.

const ServerListenerType: GDScript = preload("res://server/net/server_listener.gd")
const ServerWorldType: GDScript = preload("res://server/world/server_world.gd")
const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")
const CharacterSessionServiceType: GDScript = preload("res://server/systems/character_session_service.gd")
const InMemoryRepositoryType: GDScript = preload("res://tests/support/in_memory_character_repository.gd")
const ClientNetType: GDScript = preload("res://client/scripts/client_net.gd")
const CharacterIdentityType: GDScript = preload("res://client/scripts/character_identity.gd")

const PORT: int = 7796
const IDENTITY_PATH: String = "user://reconnect_loopback_identity.json"
const FOREIGN_IDENTITY_PATH: String = "user://reconnect_loopback_foreign_identity.json"
const GONE_IDENTITY_PATH: String = "user://reconnect_loopback_gone_identity.json"
const TIMEOUT_SECONDS: float = 30.0
const TARGET_MOB_ID: String = "training_slime"
const QUEST_ID: String = "slime_problem"
const QUEST_NPC_ID: String = "quest_giver_mira"
const ABILITY_ID: String = "starter_slash"
## The item the character wears, so the equipment of the character is not
## empty when it comes back.
const EQUIP_ITEM_ID: String = "leather_hood"
const STARTING_GOLD: int = 100
## The distance the position of the character may drift between the last
## snapshot of the client and the moment of the disconnect.
const POSITION_TOLERANCE: float = 2.0
const SLIME_GOLD: int = 4
const SLIME_EXPERIENCE: int = 25

## A client that can hold back its keepalives.
##
## The server asks a client that stopped talking whether it is still there,
## and the client answers the question at once. The check of the session
## needs a client that misses a keepalive and still answers, so the server
## sees that the session of the client is alive.
class QuietClient extends "res://client/scripts/client_net.gd":
	## Reports whether the client holds back its keepalives.
	var quiet: bool = false

	func send_keepalive() -> Error:
		if quiet:
			return OK
		return super.send_keepalive()


var _listener: RefCounted
var _world: RefCounted
var _repository: RefCounted
var _service: RefCounted
var _client: QuietClient = null
var _character_ids: Dictionary = {}
var _snapshots: Array = []
var _peer_id: int = 0
var _hello_accepted: bool = false
var _failure_reason: String = ""


func _ready() -> void:
	_run()


## Drives the server while the scenario waits for the network.
func _process(delta: float) -> void:
	if _listener != null:
		_listener.poll()
	if _world != null and _world.advance(delta):
		_listener.broadcast_world_snapshots(_world.create_snapshots())


func _run() -> void:
	_cleanup_identity_files()
	var config: Dictionary = SimulationConfigType.load_config()
	if config.is_empty():
		_fail("The simulation configuration is missing")
		return
	var game_data_registry: Dictionary = GameDataRegistryType.load_all()
	if game_data_registry.is_empty():
		_fail("The game data registries are missing")
		return
	# The slime stands next to the spawn point with a single hit of health,
	# so the first player reaches it with a slash. The quest giver stands
	# next to the spawn point too, so the player can take a quest.
	game_data_registry["mobs"][TARGET_MOB_ID]["health"] = 1.0
	game_data_registry["mobs"][TARGET_MOB_ID]["respawn_seconds"] = 0.3
	game_data_registry["mobs"][TARGET_MOB_ID]["aggro_range"] = 0.0
	game_data_registry["mobs"][TARGET_MOB_ID]["spawn_positions"] = [[0.0, 0.0, -2.0]]
	# The drop of the kill is always the same item, so the check of the
	# equipment does not depend on the luck of the drop.
	game_data_registry["mobs"][TARGET_MOB_ID]["loot_chances"] = [
		{"item_id": EQUIP_ITEM_ID, "chance": 1.0},
	]
	game_data_registry["npcs"][QUEST_NPC_ID]["spawn_position"] = [0.0, 0.0, 2.0]
	game_data_registry["abilities"][ABILITY_ID]["cooldown_seconds"] = 0.0
	game_data_registry["abilities"][ABILITY_ID]["resource_cost"] = 0.0

	_world = ServerWorldType.new(config, game_data_registry)
	_repository = InMemoryRepositoryType.new()
	_service = CharacterSessionServiceType.new(
		_repository,
		str((config["zone_ids"] as Array)[0]),
		str(config.get("player_class_id", "warrior")),
		Vector3.ZERO,
		int(config.get("starting_gold", STARTING_GOLD)),
	)

	_listener = ServerListenerType.new()
	_listener.set_character_service(_service)
	_listener.player_authorized.connect(_on_player_authorized)
	_listener.player_disconnected.connect(_on_player_disconnected)
	_listener.movement_intent.connect(_on_movement_intent)
	_listener.ability_cast_requested.connect(_on_ability_cast_requested)
	_listener.loot_pickup_requested.connect(_on_loot_pickup_requested)
	_listener.equip_item_requested.connect(_on_equip_item_requested)
	_listener.npc_interact_requested.connect(_on_npc_interact_requested)
	if not _listener.start(PORT):
		_fail("The server did not start")
		return

	# The first client enters the world and receives an identity.
	_client = QuietClient.new()
	add_child(_client)
	_client.identity_path = IDENTITY_PATH
	_client.world_snapshot.connect(_on_world_snapshot)
	_client.hello_accepted.connect(_on_hello_accepted)
	_client.hello_rejected.connect(_on_hello_rejected)
	_client.loot_pickup_completed.connect(_on_loot_pickup_completed)
	var connect_error: Error = _client.connect_to_server("127.0.0.1", PORT)
	if connect_error != OK:
		_fail("The client did not connect: %s" % connect_error)
		return
	if not await _wait_for(func() -> bool: return _hello_accepted):
		_fail("The client did not receive the accepted handshake")
		return
	await _wait_seconds(0.3)
	var identity: RefCounted = _client.character_identity
	var character_id: String = str(identity.call("get", "character_id"))
	var character_token: String = str(identity.call("get", "character_token"))
	if character_id.is_empty() or character_token.is_empty():
		_fail("The issued identity of the character is incomplete")
		return

	# The character takes a quest, so the state of the quests is not empty.
	var quest_result: Dictionary = _world.interact_npc(
		_peer_id,
		QUEST_NPC_ID,
		"accept",
		QUEST_ID,
	)
	if not bool(quest_result.get("accepted", false)):
		_fail("The character did not take the quest: %s" % str(quest_result.get("reason", "")))
		return

	# The character makes progress: the slime dies next to the spawn point.
	var cast_result: Dictionary = _world.cast_ability(_peer_id, ABILITY_ID, TARGET_MOB_ID)
	if not bool(cast_result.get("accepted", false)):
		_fail("The slash of the character failed: %s" % str(cast_result.get("reason", "")))
		return
	await _wait_seconds(0.5)
	if _latest_gold() != STARTING_GOLD + SLIME_GOLD:
		_fail("The character did not receive the gold of the kill: %d" % _latest_gold())
		return
	var drop_id: int = _latest_drop_id()
	if drop_id < 0:
		_fail("The kill did not leave a drop")
		return
	# The character picks up the loot of the kill. The kill can leave more
	# than one drop, so the bot picks them up one after the other.
	var loot_deadline_ms: int = Time.get_ticks_msec() + 5000
	var last_pickup_ms: int = 0
	while (
		Time.get_ticks_msec() < loot_deadline_ms
		and not _carried_item_ids().has(EQUIP_ITEM_ID)
	):
		var current_drop_id: int = _latest_drop_id()
		# The client asks for the loot at the pace of a player and not once
		# per frame, so the server does not drop the requests of the client
		# as a flood of requests.
		if current_drop_id > 0 and Time.get_ticks_msec() - last_pickup_ms >= 100:
			last_pickup_ms = Time.get_ticks_msec()
			_client.request_loot_pickup(current_drop_id)
		await get_tree().process_frame
	if not _carried_item_ids().has(EQUIP_ITEM_ID):
		_fail("The character did not pick up the loot")
		return
	_client.request_equip_item(EQUIP_ITEM_ID)
	if not await _wait_for(func() -> bool: return not _equipped_item_ids().is_empty()):
		_fail("The character did not equip the item")
		return
	await _wait_seconds(0.3)
	var state_before: Dictionary = _capture_state(_latest_snapshot(), _peer_id)
	if int(state_before.get("gold", 0)) != STARTING_GOLD + SLIME_GOLD:
		_fail("The state of the character was not captured")
		return
	if (state_before.get("inventory", []) as Array).is_empty():
		_fail("The state of the character holds no loot")
		return
	if (state_before.get("quests", []) as Array).is_empty():
		_fail("The state of the character holds no quest")
		return

	# A second client tries to open the same character while the first one
	# holds it. The server has to refuse it.
	var busy_reason: String = await _open_again(character_id, character_token)
	if busy_reason != "character_in_use":
		_fail("The second client was refused for the wrong reason: %s" % busy_reason)
		return

	# The server asks a client that stopped talking whether it is still
	# there. The first client holds back its keepalives, so the server asks
	# it, and the client answers the question. The session of the client is
	# alive, so it keeps the character and a second client does not get in.
	_client.quiet = true
	if not await _wait_for(func() -> bool: return int(_listener.call("get_questions_asked")) > 0):
		_fail("The server did not ask the client whether it is still there")
		return
	var answered_reason: String = await _open_again(character_id, character_token)
	if answered_reason != "character_in_use":
		_fail(
			"A client that answered the question of the server lost its character: %s"
			% answered_reason
		)
		return
	_client.quiet = false

	# The refusal has to leave the secret of the character as it is, or the
	# client that owns it could never come back to its character.
	var stored: Dictionary = _repository.characters.get(character_id, {})
	if str(stored.get("character_token_hash", "")) != CharacterSessionServiceType.hash_token(character_token):
		_fail("The refused handshake changed the secret of the character")
		return

	# A client with a foreign secret stays outside.
	var foreign_reason: String = await _open_again(
		character_id,
		"a-secret-of-another-client",
		FOREIGN_IDENTITY_PATH,
	)
	if foreign_reason != "identity_mismatch":
		_fail("The foreign client was refused for the wrong reason: %s" % foreign_reason)
		return

	# The first client leaves, so the server stores the progress.
	_client.disconnect_from_server()
	if not await _wait_for(func() -> bool: return _character_ids.is_empty()):
		_fail("The server did not store the character of the client")
		return

	# The client says goodbye before it closes the connection, so the server
	# releases the character at once instead of waiting for the timeout of
	# the transport.
	if not await _wait_for(func() -> bool: return _release_reason(character_id) == "logout"):
		_fail("The server did not release the character of a client that said goodbye")
		return
	var stored_after_exit: Dictionary = _repository.characters.get(character_id, {})
	if int(stored_after_exit.get("gold", 0)) != STARTING_GOLD + SLIME_GOLD:
		_fail("The stored character does not hold the progress")
		return

	# The client comes back with the same identity.
	var returning_state: Dictionary = {"hello": false, "snapshots": [], "player_id": 0}
	var returning_client: Node = ClientNetType.new()
	add_child(returning_client)
	returning_client.identity_path = IDENTITY_PATH
	returning_client.hello_accepted.connect(
		func(_protocol: int, player_id: int) -> void:
			returning_state["hello"] = true
			returning_state["player_id"] = player_id
	)
	returning_client.world_snapshot.connect(
		func(snapshot: Dictionary) -> void: (returning_state["snapshots"] as Array).append(snapshot)
	)
	var returning_error: Error = returning_client.connect_to_server("127.0.0.1", PORT)
	if returning_error != OK:
		_fail("The returning client did not connect: %s" % returning_error)
		return
	if not await _wait_for(func() -> bool: return bool(returning_state["hello"])):
		_fail("The returning client did not receive the accepted handshake")
		return
	await _wait_seconds(0.5)
	var returning_snapshots: Array = returning_state["snapshots"]
	if returning_snapshots.is_empty():
		_fail("The returning client did not receive a snapshot")
		return
	var state_after: Dictionary = _capture_state(
		returning_snapshots[0],
		int(returning_state["player_id"]),
	)
	for field: String in ["gold", "experience", "level", "inventory", "equipment", "quests", "zone_id"]:
		if str(state_after.get(field, "")) != str(state_before.get(field, "")):
			_fail(
				"The restored character did not keep the field %s: %s instead of %s"
				% [field, str(state_after.get(field, "")), str(state_before.get(field, ""))]
			)
			return
	# The position moves a little after the last snapshot of the client, so
	# the check of the position allows the length of the last step.
	var position_before: Vector3 = state_before.get("position", Vector3.ZERO)
	var position_after: Vector3 = state_after.get("position", Vector3.ZERO)
	if position_before.distance_to(position_after) > POSITION_TOLERANCE:
		_fail(
			"The restored character did not keep the position: %s instead of %s"
			% [position_after, position_before]
		)
		return

	# The character is the same one: the identifier does not change and the
	# repository holds one row for it.
	var returning_identity: RefCounted = returning_client.character_identity
	if str(returning_identity.call("get", "character_id")) != character_id:
		_fail("The returning client opened another character")
		return
	var rows_for_character: int = 0
	for stored_id: Variant in _repository.characters:
		if str(stored_id) == character_id:
			rows_for_character += 1
	if rows_for_character != 1:
		_fail("The repository holds %d rows for the character" % rows_for_character)
		return

	# The secret of the session is new, and it opens the character again.
	var new_token: String = str(returning_identity.call("get", "character_token"))
	if new_token.is_empty() or new_token == character_token:
		_fail("The server did not issue a new secret for the new session")
		return
	returning_client.disconnect_from_server()
	if not await _wait_for(func() -> bool: return _character_ids.is_empty()):
		_fail("The server did not release the character of the returning client")
		return

	# A client that stops talking without saying goodbye is gone: the server
	# asks it whether it is still there, and it releases the character when
	# the answer does not come.
	var gone_client: QuietClient = await _open_and_hold(character_id, new_token)
	if gone_client == null:
		return
	gone_client.set_process(false)
	if not await _wait_for(func() -> bool: return _release_reason(character_id) == "no_answer"):
		_fail("The server did not release the character of a client that does not answer")
		return

	# The server issues a new secret for every session, so the secret of
	# the client that held the character is the secret of the character now.
	var gone_identity: RefCounted = gone_client.character_identity
	var gone_token: String = str(gone_identity.call("get", "character_token"))
	if gone_token.is_empty() or gone_token == new_token:
		_fail("The server did not issue a new secret for the session")
		return
	var last_reason: String = await _open_again(character_id, gone_token)
	if last_reason != "":
		_fail("The new secret of the character did not open it: %s" % last_reason)
		return

	_cleanup_identity_files()
	print("RECONNECT_LOOPBACK_OK")
	get_tree().quit(0)


## Opens the character with another client and keeps the client alive.
##
## The result is the client, so the check can stop the client and let the
## server notice the loss of the connection by itself.
func _open_and_hold(
	character_id: String,
	character_token: String,
) -> QuietClient:
	var state: Dictionary = {"hello": false, "reason": ""}
	var client: QuietClient = QuietClient.new()
	add_child(client)
	client.identity_path = GONE_IDENTITY_PATH
	client.hello_accepted.connect(
		func(_protocol: int, _player_id: int) -> void: state["hello"] = true
	)
	client.hello_rejected.connect(
		func(refusal: String) -> void: state["reason"] = refusal
	)
	var identity: RefCounted = CharacterIdentityType.new(GONE_IDENTITY_PATH)
	identity.call("store", character_id, character_token)
	client.character_identity = identity
	var error: Error = client.connect_to_server("127.0.0.1", PORT)
	if error != OK:
		_fail("The client did not connect: %s" % error)
		return null
	if not await _wait_for(
		func() -> bool: return bool(state["hello"]) or not str(state["reason"]).is_empty()
	):
		_fail("The server did not answer the handshake of the client")
		return null
	if not bool(state["hello"]):
		_fail("The server refused the character: %s" % str(state["reason"]))
		return null
	return client


## Returns the reason of the last release of a character.
##
## The server keeps the releases of the sessions, so the check can see
## whether a character was released because the client said goodbye, because
## the client did not answer the question of the server, or because the
## transport noticed the loss of the connection.
func _release_reason(character_id: String) -> String:
	var reason: String = ""
	var releases: Array = _listener.call("get_session_releases")
	for release: Dictionary in releases:
		if str(release.get("character_id", "")) == character_id:
			reason = str(release.get("reason", ""))
	return reason


## Opens the character with another client and returns the reason of the
## refusal of the server.
##
## An empty reason means the server opened the character.
func _open_again(
	character_id: String,
	character_token: String,
	identity_path: String = IDENTITY_PATH,
) -> String:
	# The state of the handshake lives in a dictionary, because a
	# function of GDScript keeps its own copy of the variables it takes.
	var state: Dictionary = {"hello": false, "reason": ""}
	var client: Node = ClientNetType.new()
	add_child(client)
	client.identity_path = identity_path
	client.hello_accepted.connect(
		func(_protocol: int, _player_id: int) -> void: state["hello"] = true
	)
	client.hello_rejected.connect(
		func(refusal: String) -> void: state["reason"] = refusal
	)
	var identity: RefCounted = CharacterIdentityType.new(identity_path)
	identity.call("store", character_id, character_token)
	client.character_identity = identity
	var error: Error = client.connect_to_server("127.0.0.1", PORT)
	if error != OK:
		_fail("The client did not connect: %s" % error)
		return "connect_failed"
	if not await _wait_for(
		func() -> bool: return bool(state["hello"]) or not str(state["reason"]).is_empty()
	):
		_fail("The server did not answer the handshake of the client")
		return "timeout"
	# The client leaves, so it stops repeating the handshake that the
	# server refused.
	client.disconnect_from_server()
	if bool(state["hello"]):
		return ""
	return str(state["reason"])


## Restores a character into the world and remembers which peer owns it.
func _on_player_authorized(
	peer_id: int,
	character_id: String,
	restored_state: Dictionary,
) -> void:
	if not _world.add_player_with_restored_state(peer_id, restored_state):
		_fail("The world did not restore the character")
		return
	_character_ids[peer_id] = character_id


## Stores the progress of a character that leaves the session.
func _on_player_disconnected(peer_id: int) -> void:
	if not _character_ids.has(peer_id):
		return
	var state: Dictionary = _world.export_player_state(peer_id)
	if not state.is_empty():
		_service.call("save_state", str(_character_ids[peer_id]), state)
	_character_ids.erase(peer_id)
	_world.remove_player(peer_id)


func _on_world_snapshot(snapshot: Dictionary) -> void:
	_snapshots.append(snapshot)


func _on_hello_accepted(_protocol: int, player_id: int) -> void:
	_hello_accepted = true
	_peer_id = player_id


func _on_loot_pickup_completed(_accepted: bool, _reason: String, _item_id: String) -> void:
	pass


func _on_hello_rejected(reason: String) -> void:
	if not _hello_accepted:
		_fail("The server rejected the handshake of the client: %s" % reason)


func _on_movement_intent(peer_id: int, input_direction: Vector2) -> void:
	_world.set_input_direction(peer_id, input_direction)


func _on_ability_cast_requested(
	peer_id: int,
	ability_id: String,
	target_mob_id: String,
) -> void:
	_listener.send_ability_cast_result(
		peer_id,
		_world.cast_ability(peer_id, ability_id, target_mob_id),
	)


func _on_loot_pickup_requested(peer_id: int, drop_id: int) -> void:
	_listener.send_loot_pickup_result(peer_id, _world.pickup_loot(peer_id, drop_id))


func _on_equip_item_requested(peer_id: int, item_id: String) -> void:
	_listener.send_equipment_result(peer_id, "equip", _world.equip_item(peer_id, item_id))


func _on_npc_interact_requested(
	peer_id: int,
	npc_id: String,
	action: String,
	quest_id: String,
) -> void:
	_listener.send_npc_interact_result(
		peer_id,
		_world.interact_npc(peer_id, npc_id, action, quest_id),
	)


## Waits until the condition holds or the timeout passes.
func _wait_for(condition: Callable) -> bool:
	var deadline_ms: int = Time.get_ticks_msec() + int(TIMEOUT_SECONDS * 1000.0)
	while Time.get_ticks_msec() < deadline_ms:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


## Waits for the given time.
func _wait_seconds(seconds: float) -> void:
	var deadline_ms: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline_ms:
		await get_tree().process_frame


func _latest_snapshot() -> Dictionary:
	if _snapshots.is_empty():
		return {}
	return _snapshots[_snapshots.size() - 1]


func _latest_gold() -> int:
	return int(_latest_snapshot().get("gold", -1))


func _latest_inventory() -> Array:
	return _latest_snapshot().get("inventory", [])


## Returns the items the character carries.
func _carried_item_ids() -> Array:
	var carried: Array = []
	for slot: Variant in _latest_inventory():
		if not slot is Array:
			continue
		carried.append(str((slot as Array)[0]))
	return carried


func _latest_equipment() -> Dictionary:
	return _latest_snapshot().get("equipment", {})


## Returns the items the character wears.
##
## The snapshot of the equipment holds every slot of the character, and an
## empty slot holds an empty string, so the worn items are the slots with a
## value in them.
func _equipped_item_ids() -> Array:
	var worn: Array = []
	for slot_id: Variant in _latest_equipment():
		var item_id: String = str(_latest_equipment()[slot_id])
		if item_id.is_empty():
			continue
		worn.append(item_id)
	return worn


func _latest_drop_id() -> int:
	var drops: Array = _latest_snapshot().get("drops", [])
	if drops.is_empty():
		return -1
	return int((drops[0] as Array)[0])


## Reads the state of the character from a snapshot of the world.
##
## The snapshot is the state the server showed to the client, so the state
## before the disconnect and the state after the reconnect come from the same
## source and can be compared with each other.
func _capture_state(snapshot: Dictionary, peer_id: int) -> Dictionary:
	var level: int = 0
	var experience: int = 0
	var position: Vector3 = Vector3.ZERO
	var players: Array = snapshot.get("players", [])
	for entry: Variant in players:
		if not entry is Array:
			continue
		var player: Array = entry
		if player.size() < 6:
			continue
		if int(player[0]) != peer_id:
			continue
		position = player[1]
		level = int(player[4])
		experience = int(player[5])
		break
	return {
		"gold": int(snapshot.get("gold", 0)),
		"position": position,
		"level": level,
		"experience": experience,
		"inventory": snapshot.get("inventory", []),
		"equipment": snapshot.get("equipment", {}),
		"quests": snapshot.get("quests", []),
		"zone_id": str(snapshot.get("zone_id", "")),
	}


func _cleanup_identity_files() -> void:
	for path: String in [IDENTITY_PATH, FOREIGN_IDENTITY_PATH, GONE_IDENTITY_PATH]:
		var directory: DirAccess = DirAccess.open("user://")
		if directory != null:
			directory.remove(path.get_file())


func _fail(message: String) -> void:
	push_error(message)
	_cleanup_identity_files()
	get_tree().quit(1)
