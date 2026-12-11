extends Node

## End-to-end check for the behavior of the mobs and for the quest giver.
##
## The test starts the real server listener and world in-process and loads the
## production client scene. It walks through the whole loop of the game: the
## quest giver hands out a quest, the mob of the zone patrols its route, it
## notices the player, it chases and hits the player, the player defeats it,
## and it comes back after the time of the respawn.
##
## Every step is read from the snapshots of the client, so the check covers
## the path of the world: the server decides, and the client shows it.

var listener: RefCounted
var server_world: RefCounted
var client_scene: Node = null
var dialog_panel: PanelContainer = null
var tracker_panel: PanelContainer = null
var authenticated_peer_id: int = 0
var elapsed_seconds: float = 0.0
var phase: String = "start"
var phase_started_at: float = 0.0
var mob_home: Vector3 = Vector3(5.0, 0.0, 0.0)
var patrol_moved: bool = false
var player_was_hit: bool = false
var mob_defeated: bool = false
var mob_respawned: bool = false
var quest_taken: bool = false
var quest_progress_seen: bool = false
var first_player_health: float = 0.0
var next_talk_request_at: float = 0.0

const TEST_PORT: int = 7797
const MIRA_ID: String = "quest_giver_mira"
const SLIME_ID: String = "training_slime"
const SLIME_HEALTH: float = 30.0
const TIMEOUT_SECONDS: float = 45.0


func _ready() -> void:
	var simulation_config: Dictionary = load(
		"res://shared/data/simulation_config.gd"
	).load_config()
	var game_data_registry: Dictionary = load(
		"res://shared/data/game_data_registry.gd"
	).load_all()
	if simulation_config.is_empty() or game_data_registry.is_empty():
		get_tree().quit(1)
		return
	# The slime stands near the player, so the check sees the patrol, the
	# chase, and the hit of the mob.
	var slime: Dictionary = game_data_registry["mobs"]["training_slime"]
	slime["spawn_positions"] = [[5.0, 0.0, 0.0], [7.0, 0.0, 2.0]]
	slime["aggro_range"] = 4.0
	slime["attack_range"] = 1.25
	slime["attack"] = 5.0
	slime["attack_interval_seconds"] = 0.4
	slime["health"] = SLIME_HEALTH
	slime["respawn_seconds"] = 1.0
	slime["move_speed"] = 1.5
	# The strike of the player defeats the slime in one hit.
	var slash: Dictionary = game_data_registry["abilities"]["starter_slash"]
	slash["cooldown_seconds"] = 0.0
	slash["resource_cost"] = 0.0
	slash["range"] = 3.0
	slash["magnitude"] = 40.0
	game_data_registry["npcs"][MIRA_ID]["spawn_position"] = [0.0, 0.0, 2.0]

	listener = load("res://server/net/server_listener.gd").new()
	if not listener.start(TEST_PORT):
		get_tree().quit(1)
		return
	server_world = load("res://server/world/server_world.gd").new(
		simulation_config,
		game_data_registry,
	)
	listener.player_authenticated.connect(server_world.add_player)
	listener.player_authenticated.connect(_on_player_authenticated)
	listener.player_disconnected.connect(server_world.remove_player)
	listener.movement_intent.connect(_on_movement_intent)
	listener.ability_cast_requested.connect(_on_ability_cast_requested)
	listener.npc_interact_requested.connect(_on_npc_interact_requested)

	client_scene = load("res://client/scenes/main.tscn").instantiate()
	OS.set_environment("MMORPG3D_SERVER_PORT", str(TEST_PORT))
	# The check drives the client itself, so the client opens a session of
	# the world without the screen of the login.
	OS.set_environment("MMORPG3D_AUTO_LOGIN", "1")
	add_child(client_scene)
	dialog_panel = client_scene.get_node("QuestCanvas/NpcDialogPanel")
	tracker_panel = client_scene.get_node("QuestCanvas/QuestTrackerPanel")


func _process(delta: float) -> void:
	elapsed_seconds += delta
	listener.poll()
	if server_world.advance(delta):
		listener.broadcast_world_snapshots(server_world.create_snapshots())
	if authenticated_peer_id == 0:
		_finish_if_timeout()
		return
	match phase:
		"start":
			_phase("quest")
		"quest":
			_run_quest_phase()
		"patrol":
			_run_patrol_phase()
		"aggro":
			_run_aggro_phase()
		"kill":
			_run_kill_phase()
		"respawn":
			_run_respawn_phase()
	_finish_if_timeout()


## Starts a phase of the check.
func _phase(name: String) -> void:
	phase = name
	phase_started_at = elapsed_seconds
	print("NPC_BEHAVIOR_PHASE %s" % name)


## Takes a quest from the quest giver.
func _run_quest_phase() -> void:
	if not quest_taken:
		# The talk is asked every quarter of a second, so the requests of the
		# check stay under the rate limit of the server.
		if elapsed_seconds >= next_talk_request_at:
			next_talk_request_at = elapsed_seconds + 0.25
			client_scene.call("_request_nearest_npc")
		if elapsed_seconds - phase_started_at < 0.3:
			return
		if not _press_quest_button():
			return
		quest_taken = true
		print("NPC_BEHAVIOR quest_taken=%s" % str(quest_taken))
		_phase("patrol")
		return
	if not _tracker_has_quest():
		return
	print("NPC_BEHAVIOR tracker_shows_quest=%s" % str(_tracker_text()))
	# The player walks towards the slime, so the mob notices it.
	phase = "aggro"
	phase_started_at = elapsed_seconds


## Checks that the mob patrols its route while nobody comes close.
func _run_patrol_phase() -> bool:
	var mob_state: Dictionary = _mob_state()
	if mob_state.is_empty():
		return false
	if _horizontal_distance(mob_state["position"], mob_home) > 0.5:
		patrol_moved = true
		print(
			"NPC_BEHAVIOR patrol_moved=true position=%s"
			% str(mob_state["position"])
		)
		_phase("aggro")
		return true
	return false


## Walks the player towards the mob and waits for the hit of the mob.
func _run_aggro_phase() -> bool:
	# The player walks to the east, towards the slime.
	server_world.set_input_direction(authenticated_peer_id, Vector2(1.0, 0.0))
	var health: float = _local_player_health()
	if first_player_health <= 0.0:
		first_player_health = health
	if health <= 0.0:
		return false
	if health < first_player_health:
		player_was_hit = true
		print("NPC_BEHAVIOR player_was_hit=true health=%.1f" % health)
		_phase("kill")
		return true
	return false


## Defeats the mob with the ability of the player.
func _run_kill_phase() -> bool:
	var mob_state: Dictionary = _mob_state()
	if mob_state.is_empty():
		return false
	if float(mob_state.get("health", 0.0)) <= 0.0:
		mob_defeated = true
		print("NPC_BEHAVIOR mob_defeated=true")
		_phase("respawn")
		return true
	var kill_result: Dictionary = server_world.cast_ability(
		authenticated_peer_id,
		"starter_slash",
		SLIME_ID,
	)
	return bool(kill_result.get("accepted", false))


## Waits for the mob to come back.
func _run_respawn_phase() -> bool:
	var mob_state: Dictionary = _mob_state()
	if mob_state.is_empty():
		return false
	if float(mob_state.get("health", 0.0)) < SLIME_HEALTH:
		return false
	mob_respawned = true
	print("NPC_BEHAVIOR mob_respawned=true health=%.1f" % float(mob_state["health"]))
	quest_progress_seen = _tracker_has_progress()
	print(
		"NPC_BEHAVIOR quest_progress_seen=%s tracker=%s"
		% [str(quest_progress_seen), _tracker_text()]
	)
	if not (
		patrol_moved
		and player_was_hit
		and mob_defeated
		and mob_respawned
		and quest_taken
		and quest_progress_seen
	):
		push_error("NPC_BEHAVIOR_LOOPBACK_INCOMPLETE %s" % str({
			"patrol": patrol_moved,
			"hit": player_was_hit,
			"defeated": mob_defeated,
			"respawned": mob_respawned,
			"quest": quest_taken,
			"progress": quest_progress_seen,
		}))
		get_tree().quit(1)
		return true
	print("NPC_BEHAVIOR_LOOPBACK_OK")
	get_tree().quit(0)
	return true


## Presses the button of the first quest of the dialogue.
func _press_quest_button() -> bool:
	var quest_rows: VBoxContainer = dialog_panel.get_node("DialogRoot/QuestRows")
	if quest_rows.get_child_count() == 0:
		return false
	for row: Node in quest_rows.get_children():
		if not row is HBoxContainer:
			continue
		var action_button: Button = (row as HBoxContainer).get_child(1)
		if action_button.disabled:
			continue
		action_button.pressed.emit()
		return true
	return false


## Reports whether the tracker shows a quest of the player.
func _tracker_has_quest() -> bool:
	return _tracker_text().contains("(")


## Reports whether the tracker shows the progress of the quest.
func _tracker_has_progress() -> bool:
	return _tracker_text().contains("(1/3)")


## Returns the text of the tracker of the quests.
func _tracker_text() -> String:
	var quest_rows: VBoxContainer = tracker_panel.get_node("TrackerRoot/QuestRows")
	var text: String = ""
	for row: Node in quest_rows.get_children():
		if row is Label:
			text += (row as Label).text + "\n"
	return text


## Returns the state of the slime of the zone.
func _mob_state() -> Dictionary:
	var mob_states: Dictionary = client_scene.get("_mob_states")
	return mob_states.get(SLIME_ID, {})


## Returns the health of the local player of the client.
func _local_player_health() -> float:
	var player_states: Dictionary = client_scene.get("_player_health_states")
	var local_player_id: int = int(client_scene.get("_local_player_id"))
	var state: Dictionary = player_states.get(local_player_id, {})
	return float(state.get("health", 0.0))


## Returns the distance between two places along the ground.
func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x - to.x, from.z - to.z).length()


## Ends the check when it takes too long.
func _finish_if_timeout() -> void:
	if elapsed_seconds <= TIMEOUT_SECONDS:
		return
	print(
		"NPC_BEHAVIOR_TIMEOUT phase=%s patrol=%s hit=%s defeated=%s respawned=%s quest=%s"
		% [
			phase,
			str(patrol_moved),
			str(player_was_hit),
			str(mob_defeated),
			str(mob_respawned),
			str(quest_taken),
		]
	)
	push_error("NPC_BEHAVIOR_LOOPBACK_TIMEOUT")
	get_tree().quit(1)


func _on_player_authenticated(peer_id: int) -> void:
	authenticated_peer_id = peer_id


func _on_movement_intent(peer_id: int, input_direction: Vector2) -> void:
	server_world.set_input_direction(peer_id, input_direction)


func _on_ability_cast_requested(
	peer_id: int,
	ability_id: String,
	target_mob_id: String,
) -> void:
	listener.send_ability_cast_result(
		peer_id,
		server_world.cast_ability(peer_id, ability_id, target_mob_id),
	)


func _on_npc_interact_requested(
	peer_id: int,
	npc_id: String,
	action: String,
	quest_id: String,
) -> void:
	listener.send_npc_interact_result(
		peer_id,
		server_world.interact_npc(peer_id, npc_id, action, quest_id),
	)