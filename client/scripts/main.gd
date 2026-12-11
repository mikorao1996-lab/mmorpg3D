extends Node3D

const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const MovementSimulationType: GDScript = preload("res://shared/sim/movement_simulation.gd")
const ProtocolConstantsType: GDScript = preload("res://shared/protocol/protocol_constants.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")
const WorldSnapshotParserType: GDScript = preload("res://client/scripts/world_snapshot_parser.gd")
const WorldBuilderType: GDScript = preload("res://client/scripts/world_builder.gd")
const GraphicsQualityType: GDScript = preload("res://client/scripts/graphics_quality.gd")
const UiThemeFactoryType: GDScript = preload("res://client/scripts/ui_theme_factory.gd")
const EntityViewManagerType: GDScript = preload("res://client/scripts/entity_view_manager.gd")
const HudControllerType: GDScript = preload("res://client/scripts/hud_controller.gd")
const EntityVisualEffectsType: GDScript = preload("res://client/scripts/entity_visual_effects.gd")
const MouseNavigationType: GDScript = preload("res://client/scripts/mouse_navigation.gd")
const ConnectionOptionsType: GDScript = preload("res://shared/net/connection_options.gd")
const QuestProgressReporterType: GDScript = preload("res://client/scripts/quest_progress_reporter.gd")
const NpcGreetingTrackerType: GDScript = preload("res://client/scripts/npc_greeting_tracker.gd")
const AccountFlowType: GDScript = preload("res://client/scripts/account_flow.gd")
const CharacterIdentityType: GDScript = preload("res://client/scripts/character_identity.gd")

## The distance of the panels of the interface from the edge of the screen.
const PANEL_MARGIN: float = 24.0
## The width of the column of the panels on the right of the screen.
const RIGHT_COLUMN_WIDTH: float = 300.0
## The place of the topmost panel of the column on the right.
const RIGHT_COLUMN_TOP: float = 76.0
## The height of the tracker of the quests.
const TRACKER_HEIGHT: float = 224.0
## The width of the column of the panels on the left of the screen.
const LEFT_COLUMN_WIDTH: float = 436.0
## The place of the journal of the quests under the frame of the character.
const LEFT_COLUMN_TOP: float = 140.0
## The height of the journal of the quests.
const LOG_HEIGHT: float = 156.0
## The width and the height of the list of the zones.
const ZONE_PANEL_WIDTH: float = 276.0
const ZONE_PANEL_HEIGHT: float = 148.0

@onready var status_label: Label = $StatusCanvas/StatusPanel/StatusLabel
@onready var status_panel: PanelContainer = $StatusCanvas/StatusPanel
@onready var hint_label: Label = $StatusCanvas/HintLabel
@onready var hint_panels_label: Label = $StatusCanvas/HintPanelsLabel
@onready var camera_rig: CameraRig = $CameraRig
@onready var inventory_panel: PanelContainer = $InventoryCanvas/InventoryPanel
@onready var npc_dialog_panel: PanelContainer = $QuestCanvas/NpcDialogPanel
@onready var quest_tracker_panel: PanelContainer = $QuestCanvas/QuestTrackerPanel
@onready var quest_log_panel: PanelContainer = $QuestCanvas/QuestLogPanel
@onready var chat_panel: PanelContainer = $ChatCanvas/ChatPanel
@onready var zone_panel: PanelContainer = $ZoneCanvas/ZonePanel
@onready var hud: HudController = $HudCanvas/Hud
@onready var login_screen: Control = $AccountCanvas/LoginScreen
@onready var character_select_screen: Control = $AccountCanvas/CharacterSelectScreen

var _simulation_config: Dictionary = {}
var _game_data_registry: Dictionary = {}
var _server_address: String = ProtocolConstantsType.DEFAULT_SERVER_ADDRESS
var _server_port: int = ProtocolConstantsType.SERVER_PORT
var _client_net: ClientNet
var _account_flow = null
var _local_player_id: int = 0
var _predicted_position: Vector3 = Vector3.ZERO
var _has_authoritative_position: bool = false
var _input_send_accumulator: float = 0.0
var _snapshot_buffer: Array[Dictionary] = []
var _entity_views: RefCounted = null
var _player_views: Dictionary = {}
var _mob_views: Dictionary = {}
var _npc_views: Dictionary = {}
var _drop_views: Dictionary = {}
var _mob_types_by_instance: Dictionary = {}
var _player_health_states: Dictionary = {}
var _mob_states: Dictionary = {}
var _drop_states: Dictionary = {}
var _npc_states: Dictionary = {}
var _quest_states: Array = []
var _quest_reporter: RefCounted = null
var _greeting_tracker: RefCounted = null
var _local_position: Vector3 = Vector3.ZERO
var _inventory_state: Array[Dictionary] = []
var _equipment_state: Dictionary = {}
var _gold: int = 0
var _world_builder: RefCounted = null
var _target_mob_id: String = ""
var _inventory_key_down: bool = false
var _chat_key_down: bool = false
var _zone_key_down: bool = false
var _current_zone_id: String = ""
var _slash_key_down: bool = false
var _heavy_strike_key_down: bool = false
var _guard_break_key_down: bool = false
var _whirlwind_key_down: bool = false
var _second_wind_key_down: bool = false
var _loot_key_down: bool = false
var _interact_key_down: bool = false
var _combat_message_time_remaining: float = 0.0
var _target_blocked: bool = false
var _selected_mob_id: String = ""
var _attack_target_id: String = ""
var _attack_cooldown_remaining: float = 0.0
var _move_destination: Vector3 = Vector3.ZERO
var _has_move_destination: bool = false
var _move_arrival_radius: float = MOVE_ARRIVAL_RADIUS
var _move_action: String = ""
var _move_action_id: String = ""
var _move_marker: MeshInstance3D = null
var _camera: Camera3D = null
var _camera_follow_player_id: int = 0
var _pointer_button: int = 0
var _pointer_press_position: Vector2 = Vector2.ZERO
var _pointer_press_msec: int = 0
var _pointer_dragged: bool = false
var _last_click_kind: String = ""
var _last_click_id: String = ""
var _last_click_msec: int = 0
var _scripted_demo: bool = false
var _demo_step: String = ""
var _demo_elapsed: float = 0.0
var _demo_next_request_at: float = 0.0
var _demo_quest_id: String = ""
var _demo_kills: int = 0
var _demo_mob_id: String = ""
var _demo_killed_mob_ids: Array[String] = []
var _demo_next_heal_at: float = 0.0
var _demo_next_potion_at: float = 0.0
var _demo_player_was_dead: bool = false
var _demo_phase_started_at: float = 0.0
## The state of the quest of the demo that the last snapshot carried.
var _demo_quest_cache: Dictionary = {}

const ORBIT_DRAG_THRESHOLD_PIXELS: float = 6.0
const CLICK_MAX_PRESS_MSEC: int = 350
const DOUBLE_CLICK_MSEC: int = 320
const MOVE_ARRIVAL_RADIUS: float = 0.45
const ATTACK_APPROACH_FACTOR: float = 0.85
const MOVE_MARKER_RADIUS: float = 0.55
const INTERACTION_APPROACH_FACTOR: float = 0.8
const AUTO_ATTACK_ABILITY: String = "starter_slash"
## The argument that starts the scripted demo of the client.
const SCRIPTED_DEMO_ARGUMENT: String = "--scripted-demo"
## The argument that starts the client without the screen of the login.
##
## The client opens a session of the world on its own with it, so a check of
## the project can drive the client without the keys of a player.
const AUTO_LOGIN_ARGUMENT: String = "--auto-login"
## The environment variable that starts the client without the screen of the
## login.
const AUTO_LOGIN_ENVIRONMENT: String = "MMORPG3D_AUTO_LOGIN"
## The argument that starts the scripted capture of the screens of the login.
##
## The capture drives the real screens against a real server and saves a
## picture of the client at every step.
const LIVE_CAPTURE_ARGUMENT: String = "--scripted-login"
## The environment variable that names the file of the identity of the
## client.
const IDENTITY_PATH_ENVIRONMENT: String = "MMORPG3D_IDENTITY_PATH"
## The NPC of the scripted demo.
const DEMO_NPC_ID: String = "quest_giver_mira"
## The time the demo waits between two requests.
const DEMO_REQUEST_DELAY: float = 0.35
## The time the demo waits for the world before it starts.
const DEMO_WORLD_TIMEOUT: float = 30.0
## The time the demo waits for one step before it gives up.
const DEMO_PHASE_TIMEOUT: float = 20.0


func _ready() -> void:
	_simulation_config = SimulationConfigType.load_config()
	if _simulation_config.is_empty():
		status_label.text = tr("simulation_config_error")
		return
	_game_data_registry = GameDataRegistryType.load_all()
	if _game_data_registry.is_empty():
		status_label.text = tr("game_data_error")
		return
	_server_address = _resolve_server_address()
	_server_port = _resolve_server_port()
	_mob_types_by_instance = GameDataRegistryType.build_mob_instance_types(
		_game_data_registry["mobs"]
	)
	_setup_camera_defaults()
	_build_landscape()
	_build_interface()
	_layout_interface()
	get_viewport().size_changed.connect(_layout_interface)

	hint_label.text = tr("controls_hint")
	hint_panels_label.text = tr("controls_hint_panels")
	status_label.text = tr("connection_connecting") % [
		_server_address,
		_server_port,
	]
	inventory_panel.setup(_game_data_registry["items"])
	inventory_panel.equip_requested.connect(_on_equip_requested)
	inventory_panel.unequip_requested.connect(_on_unequip_requested)
	inventory_panel.use_item_requested.connect(_on_use_item_requested)
	npc_dialog_panel.setup(_game_data_registry["items"], _game_data_registry["mobs"])
	npc_dialog_panel.accept_quest_requested.connect(_on_accept_quest_requested)
	npc_dialog_panel.turn_in_quest_requested.connect(_on_turn_in_quest_requested)
	npc_dialog_panel.trade_requested.connect(_on_trade_requested)
	quest_tracker_panel.setup(
		_game_data_registry["items"],
		_game_data_registry["mobs"],
		_game_data_registry["quests"],
	)
	_quest_reporter = QuestProgressReporterType.new()
	_greeting_tracker = NpcGreetingTrackerType.new()
	_scripted_demo = _has_user_argument(SCRIPTED_DEMO_ARGUMENT)
	chat_panel.setup(_simulation_config)
	zone_panel.setup(_simulation_config)
	zone_panel.zone_selected.connect(_on_zone_selected)
	chat_panel.chat_message_requested.connect(_on_chat_message_requested)
	chat_panel.party_invite_requested.connect(_on_party_invite_requested)
	chat_panel.party_invite_responded.connect(_on_party_invite_responded)
	chat_panel.party_leave_requested.connect(_on_party_leave_requested)
	_client_net = ClientNet.new()
	add_child(_client_net)
	_client_net.hello_accepted.connect(_on_hello_accepted)
	_client_net.hello_rejected.connect(_on_hello_rejected)
	_client_net.disconnected.connect(_on_disconnected)
	_client_net.world_snapshot.connect(_on_world_snapshot)
	_client_net.ability_cast_completed.connect(_on_ability_cast_completed)
	_client_net.loot_pickup_completed.connect(_on_loot_pickup_completed)
	_client_net.equipment_action_completed.connect(_on_equipment_action_completed)
	_client_net.item_use_completed.connect(_on_item_use_completed)
	_client_net.npc_interaction_completed.connect(_on_npc_interaction_completed)
	_client_net.trade_completed.connect(_on_trade_completed)
	_client_net.chat_message_received.connect(_on_chat_message_received)
	_client_net.party_result_received.connect(_on_party_result_received)
	_client_net.zone_transfer_completed.connect(_on_zone_transfer_completed)

	if _auto_login_enabled():
		# The demo and the checks of the project play the game without the
		# screen of the login, so the client opens a session on its own and
		# the screens of the account stay closed.
		login_screen.visible = false
		character_select_screen.visible = false
		call_deferred("_connect_to_server")
		return
	_setup_account_flow()


## Builds the flow of the login and opens the screen of the login.
##
## The screen of the login is the way into the game for an ordinary client:
## the player signs in with the login and the password of the account and
## picks a character of it.
func _setup_account_flow() -> void:
	_account_flow = AccountFlowType.new()
	add_child(_account_flow)
	_account_flow.setup(
		_client_net,
		login_screen,
		character_select_screen,
		_build_identity(),
		_zone_name_keys(),
	)
	_account_flow.world_entry_ready.connect(_on_world_entry_ready)
	_account_flow.locale_changed.connect(_on_locale_changed)
	call_deferred("_start_account_flow")


## Starts the flow of the login.
##
## The flow starts on the next frame of the game, so the multiplayer of the
## tree is ready and the peer of the connection can be polled.
func _start_account_flow() -> void:
	_account_flow.start(_server_address, _server_port)
	if _has_user_argument(LIVE_CAPTURE_ARGUMENT):
		var capture: Node = load("res://tools/live_login_capture.gd").new()
		add_child(capture)
		capture.call(
			"setup",
			_account_flow,
			login_screen,
			character_select_screen,
		)


## The player changed the language of the interface.
##
## The client reads the texts of every panel again in the new language, so the
## world speaks the same language as the screen of the login.
func _on_locale_changed(_locale: String) -> void:
	_refresh_interface_texts()


## Reads the texts of the interface in the language of the player.
##
## The panels of the interface are built once, so their texts are read again
## when the language of the interface changes.
func _refresh_interface_texts() -> void:
	hint_label.text = tr("controls_hint")
	hint_panels_label.text = tr("controls_hint_panels")
	for panel: Control in _interface_panels():
		if panel.has_method("refresh_texts"):
			panel.call("refresh_texts")
	if hud != null and hud.has_method("refresh_texts"):
		hud.call("refresh_texts")
	if quest_log_panel != null and quest_log_panel.has_method("refresh_texts"):
		quest_log_panel.call("refresh_texts")
	if _entity_views != null and _entity_views.has_method("refresh_texts"):
		_entity_views.call("refresh_texts")


## Connects the client to the server.
##
## The connection starts on the next frame of the game, so the multiplayer of
## the tree is ready and the peer of the connection can be polled.
func _connect_to_server() -> void:
	var error: Error = _client_net.connect_to_server(_server_address, _server_port)
	if error != OK:
		status_label.text = tr("connection_failed")
		push_error("Could not start ENet client: %s" % error)


## Reports whether the client opens a session of the world on its own.
##
## The demo plays the game without a player at the keys, and the checks of
## the project drive the client themselves, so both of them skip the screen
## of the login.
func _auto_login_enabled() -> bool:
	if _scripted_demo:
		return true
	if _has_user_argument(AUTO_LOGIN_ARGUMENT):
		return true
	var environment_value: String = (
		OS.get_environment(AUTO_LOGIN_ENVIRONMENT).strip_edges().to_lower()
	)
	return environment_value == "1" or environment_value == "true"


## Builds the identity of the client on this machine.
##
## The file of the identity lives in the user directory of the machine. The
## path comes from the environment, so a check of the project can use its
## own file instead of the one of the player.
func _build_identity() -> RefCounted:
	var identity_path: String = (
		OS.get_environment(IDENTITY_PATH_ENVIRONMENT).strip_edges()
	)
	if identity_path.is_empty():
		return CharacterIdentityType.new()
	return CharacterIdentityType.new(identity_path)


## Returns the name of every zone of the world, by its identifier.
##
## The screen of the choice of a character shows the zone of a character, so
## it needs the key of the translation of it.
func _zone_name_keys() -> Dictionary:
	var name_keys: Dictionary = {}
	var zones: Dictionary = _simulation_config.get("zones", {})
	for zone_id: Variant in zones:
		if not zones[zone_id] is Dictionary:
			continue
		name_keys[str(zone_id)] = str((zones[zone_id] as Dictionary).get("name_key", ""))
	return name_keys


## The player is in the world with the character he picked.
func _on_world_entry_ready(character_id: String, character_name: String) -> void:
	if not character_name.is_empty():
		_client_net.player_name = character_name


## Builds the landscape of the zone.
##
## The terrain and the props are generated from a fixed seed, so every client
## shows the same map. The flat ground of the scene is replaced by the
## generated terrain, and the atmosphere is built next to it.
func _build_landscape() -> void:
	var ground: Node3D = get_node_or_null("Ground")
	if ground != null:
		ground.queue_free()
	_world_builder = WorldBuilderType.new(_simulation_config)
	var quality: int = GraphicsQualityType.detect()
	add_child(_world_builder.build_terrain())
	add_child(_world_builder.build_props(_collect_occupied_positions()))
	_world_builder.build_water(self)
	_world_builder.build_foliage_layer(
		self,
		GraphicsQualityType.foliage_count(
			int(_simulation_config["foliage_count"]),
			quality,
		),
	)
	_world_builder.setup_atmosphere(self, quality)


## Builds the interface of the client.
##
## Every panel shares one theme, so the interface looks like a single piece.
## The views of the entities are built by their own manager, and the heads-up
## display has its own controller.
func _build_interface() -> void:
	var theme: Theme = UiThemeFactoryType.create_mmorpg_theme()
	inventory_panel.theme = theme
	npc_dialog_panel.theme = theme
	quest_tracker_panel.theme = theme
	quest_log_panel.theme = theme
	chat_panel.theme = theme
	zone_panel.theme = theme
	hud.theme = theme
	login_screen.theme = theme
	character_select_screen.theme = theme

	_entity_views = EntityViewManagerType.new()
	_entity_views.setup(self, _simulation_config, _game_data_registry)
	# The instances of the mobs are built from the same registry as on the
	# server, so the manager finds the type of every mob of the zone.
	_entity_views.set("mob_types_by_instance", _mob_types_by_instance)
	_entity_views.set("_camera", _camera)
	_player_views = _entity_views.get("player_views")
	_mob_views = _entity_views.get("mob_views")
	_npc_views = _entity_views.get("npc_views")
	_drop_views = _entity_views.get("drop_views")

	hud.setup(_simulation_config, _game_data_registry)
	hud.ability_requested.connect(_on_hud_ability_requested)
	hud.item_use_requested.connect(_on_hud_item_use_requested)
	hud.quick_action_requested.connect(_on_hud_quick_action_requested)

	# The ring on the ground shows where the character walks to when the
	# player clicks the world.
	_move_marker = EntityVisualEffectsType.create_target_ring(
		MOVE_MARKER_RADIUS,
		Color(0.46, 0.95, 0.62),
	)
	_move_marker.name = "MoveMarker"
	add_child(_move_marker)


## Lays the panels of the interface out on the screen.
##
## Every panel has a place of its own, so no panel covers another one and the
## frame of the character stays clear. The places are counted from the size of
## the window, so the interface keeps its shape when the window is resized.
func _layout_interface() -> void:
	var screen: Vector2 = get_viewport().get_visible_rect().size
	if screen.x <= 0.0 or screen.y <= 0.0:
		return
	var right_column: float = screen.x - RIGHT_COLUMN_WIDTH - PANEL_MARGIN
	# The tracker of the quests and the window of the items stand in one
	# column on the right, one under the other.
	_set_panel_rect(
		quest_tracker_panel,
		right_column,
		RIGHT_COLUMN_TOP,
		RIGHT_COLUMN_WIDTH,
		TRACKER_HEIGHT,
	)
	var inventory_top: float = RIGHT_COLUMN_TOP + TRACKER_HEIGHT + 8.0
	_set_panel_rect(
		inventory_panel,
		right_column,
		inventory_top,
		RIGHT_COLUMN_WIDTH,
		screen.y - inventory_top - 100.0,
	)
	# The journal of the quests stands under the frame of the character, so it
	# does not cover it.
	_set_panel_rect(
		quest_log_panel,
		PANEL_MARGIN,
		LEFT_COLUMN_TOP,
		LEFT_COLUMN_WIDTH,
		LOG_HEIGHT,
	)
	# The list of the zones shares the column with the journal, and it only
	# takes its place when it is open.
	var chat_top: float = LEFT_COLUMN_TOP + LOG_HEIGHT + 8.0
	if zone_panel.visible:
		_set_panel_rect(
			zone_panel,
			PANEL_MARGIN,
			chat_top,
			ZONE_PANEL_WIDTH,
			ZONE_PANEL_HEIGHT,
		)
		chat_top += ZONE_PANEL_HEIGHT + 8.0
	_set_panel_rect(
		chat_panel,
		PANEL_MARGIN,
		chat_top,
		LEFT_COLUMN_WIDTH,
		screen.y - chat_top - 120.0,
	)
	# The line of the last action stands in the middle of the top of the
	# screen, so the window of the dialogue does not cover it.
	var status_left: float = 600.0
	var status_right: float = screen.x - 440.0
	if status_right - status_left < 280.0:
		status_left = screen.x * 0.5 - 140.0
		status_right = status_left + 280.0
	_set_panel_rect(
		status_panel,
		status_left,
		66.0,
		status_right - status_left,
		36.0,
	)
	# The window of the dialogue stands over the world and leaves the action
	# bar free.
	_set_panel_rect(
		npc_dialog_panel,
		screen.x * 0.5 - 260.0,
		screen.y - 430.0,
		520.0,
		290.0,
	)


## Places one panel of the interface on the screen.
##
## The panel keeps the place it is given, so the panels of the interface never
## cover each other.
func _set_panel_rect(
	panel: Control,
	left: float,
	top: float,
	width: float,
	height: float,
) -> void:
	if panel == null:
		return
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = left
	panel.offset_top = top
	panel.offset_right = left + width
	panel.offset_bottom = top + height


## Collects the positions of the NPCs and the mobs, so that no prop is placed
## on top of them.
func _collect_occupied_positions() -> Array:
	var occupied: Array = []
	for npc_definition: Dictionary in _game_data_registry["npcs"].values():
		var spawn_position: Array = npc_definition["spawn_position"]
		occupied.append(Vector3(
			float(spawn_position[0]),
			0.0,
			float(spawn_position[2]),
		))
	for instance: Dictionary in GameDataRegistryType.build_mob_instances(
		_game_data_registry["mobs"]
	):
		var position: Vector3 = instance["position"]
		occupied.append(Vector3(position.x, 0.0, position.z))
	return occupied


## Returns the definition of a mob.
##
## A mob type can have several instances in the zone, so the definition is
## looked up by the type of the instance.
func _mob_definition(mob_id: String) -> Dictionary:
	if _entity_views == null:
		return {}
	return _entity_views.call("mob_definition", mob_id)


## Places the camera at the angle and the distance of the simulation config.
##
## The rig keeps the same point of view that the config asks for until the
## player turns the camera, so the first frame already looks at the character.
func _setup_camera_defaults() -> void:
	camera_rig.configure(
		float(_simulation_config.get("camera_height", 8.0)),
		float(_simulation_config.get("camera_distance", 12.0)),
		float(_simulation_config.get("camera_look_height", 1.4)),
	)
	camera_rig.set_ground_height(Callable(self, "_ground_height"))
	_camera = camera_rig.get_camera()


## Returns the height of the terrain at the given position.
func _ground_height(x: float, z: float) -> float:
	if _world_builder == null:
		return 0.0
	return _world_builder.get_height(x, z)


## Returns the given position raised onto the terrain.
func _terrain_position(position: Vector3) -> Vector3:
	return Vector3(position.x, _ground_height(position.x, position.z), position.z)


## Resolves the server address, so a client can join a server on another
## machine.
##
## The command line wins over the environment, and the environment wins over
## the address of the simulation config. The default is the loopback address,
## so a client without any setting talks to the server of the same machine.
func _resolve_server_address() -> String:
	var configured_address: String = str(
		_simulation_config.get(
			"server_address",
			ProtocolConstantsType.DEFAULT_SERVER_ADDRESS,
		)
	)
	return ConnectionOptionsType.resolve_address(configured_address)


## Resolves the server port, so a client can join a server that listens
## somewhere else.
##
## The order of the sources is the same as the address: the command line, the
## environment, and the port of the simulation config.
func _resolve_server_port() -> int:
	var configured_port: int = int(
		_simulation_config.get("server_port", ProtocolConstantsType.SERVER_PORT)
	)
	return ConnectionOptionsType.resolve_port(configured_port)


func _physics_process(delta: float) -> void:
	if _client_net == null or not _client_net.is_connected or _local_player_id == 0:
		return

	var local_health_state: Dictionary = _player_health_states.get(_local_player_id, {})
	var player_is_defeated: bool = (
		not local_health_state.is_empty() and float(local_health_state["health"]) <= 0.0
	)
	_attack_cooldown_remaining = maxf(0.0, _attack_cooldown_remaining - delta)
	var input_direction: Vector2 = Vector2.ZERO
	var chat_input_focused: bool = chat_panel.is_input_focused()
	if not player_is_defeated and not chat_input_focused:
		input_direction = _resolve_movement_input()
	var max_input_magnitude: float = float(_simulation_config["max_input_magnitude"])
	if input_direction.length() > max_input_magnitude:
		input_direction = input_direction.normalized() * max_input_magnitude
	if input_direction.length_squared() > 0.0:
		# The character moves again, so the target is chosen again.
		_target_blocked = false

	_predicted_position = MovementSimulationType.advance(
		_predicted_position,
		input_direction,
		delta,
		float(_simulation_config["movement_speed"]),
		max_input_magnitude,
		float(_simulation_config["world_half_extent"]),
	)
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view != null:
		local_view.move_to_simulated_position(_terrain_position(_predicted_position), delta)
		_predicted_position = local_view.global_position
		local_view.face_direction(
			Vector3(input_direction.x, 0.0, input_direction.y),
			delta,
		)

	_input_send_accumulator += delta
	if _input_send_accumulator >= float(_simulation_config["input_send_interval_seconds"]):
		_input_send_accumulator = 0.0
		var send_error: Error = _client_net.send_movement_intent(input_direction)
		if send_error != OK:
			push_warning("Could not send movement intent: %s" % send_error)

	var slash_key_pressed: bool = Input.is_key_pressed(KEY_SPACE)
	if not player_is_defeated and slash_key_pressed and not _slash_key_down:
		_target_blocked = false
		_request_attack("starter_slash")
	_slash_key_down = slash_key_pressed
	var heavy_strike_key_pressed: bool = Input.is_key_pressed(KEY_E)
	if not player_is_defeated and heavy_strike_key_pressed and not _heavy_strike_key_down:
		_target_blocked = false
		_request_attack("heavy_strike")
	_heavy_strike_key_down = heavy_strike_key_pressed
	var guard_break_key_pressed: bool = Input.is_key_pressed(KEY_Q)
	if not player_is_defeated and guard_break_key_pressed and not _guard_break_key_down:
		_request_attack("guard_break")
	_guard_break_key_down = guard_break_key_pressed
	var whirlwind_key_pressed: bool = Input.is_key_pressed(KEY_R)
	if not player_is_defeated and whirlwind_key_pressed and not _whirlwind_key_down:
		_request_attack("whirlwind")
	_whirlwind_key_down = whirlwind_key_pressed
	var second_wind_key_pressed: bool = Input.is_key_pressed(KEY_T)
	if not player_is_defeated and second_wind_key_pressed and not _second_wind_key_down:
		_request_attack("second_wind")
	_second_wind_key_down = second_wind_key_pressed
	var loot_key_pressed: bool = Input.is_key_pressed(KEY_F)
	if not player_is_defeated and loot_key_pressed and not _loot_key_down:
		_request_nearest_loot()
	_loot_key_down = loot_key_pressed
	var interact_key_pressed: bool = Input.is_key_pressed(KEY_V)
	if not player_is_defeated and interact_key_pressed and not _interact_key_down:
		_request_nearest_npc()
	_interact_key_down = interact_key_pressed
	var inventory_key_pressed: bool = Input.is_key_pressed(KEY_I)
	if inventory_key_pressed and not _inventory_key_down:
		_toggle_inventory_panel()
	_inventory_key_down = inventory_key_pressed
	var chat_key_pressed: bool = Input.is_key_pressed(KEY_C)
	if chat_key_pressed and not _chat_key_down:
		_toggle_chat_panel()
	_chat_key_down = chat_key_pressed
	var zone_key_pressed: bool = Input.is_key_pressed(KEY_Z)
	if zone_key_pressed and not _zone_key_down:
		_toggle_zone_panel()
	_zone_key_down = zone_key_pressed


## Handles the input that the interface did not take.
##
## The wheel of the mouse zooms the camera only when the pointer is over the
## world, so it scrolls the list under the pointer instead of moving the view.
## The escape key closes the open windows first, and only then it drops the
## target. A click over the world takes the focus away from the chat, so the
## movement keys work right away.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if not key_event.pressed or key_event.echo:
			return
		if key_event.keycode == KEY_ESCAPE:
			_handle_escape()
			return
		if key_event.keycode == KEY_F11:
			_toggle_fullscreen()
		return
	if event is InputEventMouseMotion:
		_handle_pointer_motion(event)
		return
	if not (event is InputEventMouseButton):
		return
	var mouse_event: InputEventMouseButton = event
	if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
		if mouse_event.pressed:
			_zoom_camera(-1.0, mouse_event.position)
		return
	if mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		if mouse_event.pressed:
			_zoom_camera(1.0, mouse_event.position)
		return
	if (
		mouse_event.button_index != MOUSE_BUTTON_LEFT
		and mouse_event.button_index != MOUSE_BUTTON_RIGHT
	):
		return
	if _is_position_over_interface(mouse_event.position):
		return
	if not mouse_event.pressed:
		_release_pointer(mouse_event)
		return
	chat_panel.release_input_focus()
	_press_pointer(mouse_event)


## Reports whether the pointer is over a part of the interface.
##
## The wheel of the mouse zooms the camera only over the world, so the wheel
## over the list of the items scrolls the list instead of moving the view.
func _is_pointer_over_interface() -> bool:
	return get_viewport().gui_get_hovered_control() != null


## Reports whether a position of the pointer is over a part of the interface.
##
## The position of the event is checked as well, because the position of the
## mouse is not always known, for example in an automated test.
func _is_position_over_interface(position: Vector2) -> bool:
	if _is_pointer_over_interface():
		return true
	for panel: Control in _interface_panels():
		if not panel.visible:
			continue
		if panel.get_global_rect().has_point(position):
			return true
	return false


## Returns the panels of the interface that take the pointer.
func _interface_panels() -> Array[Control]:
	var panels: Array[Control] = []
	panels.append(inventory_panel)
	panels.append(chat_panel)
	panels.append(npc_dialog_panel)
	panels.append(quest_tracker_panel)
	panels.append(zone_panel)
	panels.append(login_screen)
	panels.append(character_select_screen)
	return panels


## Moves the camera closer or farther by a number of steps of the wheel.
func _zoom_camera(steps: float, position: Vector2) -> void:
	if _is_position_over_interface(position):
		return
	camera_rig.zoom(steps)


## Closes the open windows, and drops the target when nothing was open.
func _handle_escape() -> void:
	if inventory_panel.visible:
		inventory_panel.visible = false
		return
	if npc_dialog_panel.visible:
		npc_dialog_panel.hide_panel()
		return
	_cancel_navigation()
	_target_blocked = true
	_update_target()


## Switches the window between the fullscreen and the windowed mode.
func _toggle_fullscreen() -> void:
	var is_fullscreen: bool = (
		DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	)
	if is_fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _process(_delta: float) -> void:
	_render_snapshot_buffer()
	if _combat_message_time_remaining > 0.0:
		_combat_message_time_remaining = maxf(
			0.0,
			_combat_message_time_remaining - _delta,
		)
		if _combat_message_time_remaining == 0.0:
			status_label.text = ""
	if _entity_views != null:
		_entity_views.call("update_target_position")
		_entity_views.call("interpolate_entities", _delta)
		_entity_views.call("update_character_animations", _delta)
	_update_camera(_delta)
	_update_move_marker()
	_update_pointer_hover()
	_update_npc_greetings()
	_advance_scripted_demo(_delta)


func _on_hello_accepted(protocol: int, player_id: int) -> void:
	if protocol != ProtocolConstantsType.PROTOCOL_VERSION:
		_on_hello_rejected("protocol_mismatch")
		return
	_local_player_id = player_id
	_ensure_player_view(player_id)
	_set_player_color(player_id, Color(0.95, 0.72, 0.25))
	chat_panel.set_local_peer(player_id)
	status_label.text = tr("connection_connected") % player_id


func _on_hello_rejected(reason: String) -> void:
	status_label.text = tr("connection_rejected") % reason


func _on_disconnected() -> void:
	status_label.text = tr("connection_disconnected")


func _on_ability_cast_completed(
	accepted: bool,
	reason: String,
	mob_id: String,
	health: float,
	max_health: float,
) -> void:
	var mob_definition: Dictionary = _mob_definition(mob_id)
	var mob_name: String = tr(mob_definition.get("name_key", "combat_unknown_target"))
	if accepted:
		_entity_views.call("play_player_animation", _local_player_id, "attack")
		_set_status_message(tr("combat_cast_success") % [
			mob_name,
			int(health),
			int(max_health),
		])
	else:
		_set_status_message(tr("combat_cast_failed") % tr("combat_reason_" + reason))


func _on_loot_pickup_completed(accepted: bool, reason: String, item_id: String) -> void:
	if accepted:
		var item_definition: Dictionary = _game_data_registry["items"].get(item_id, {})
		if item_definition.is_empty():
			push_error("Loot pickup result referenced unknown item %s" % item_id)
			return
		_set_status_message(tr("loot_pickup_success") % tr(item_definition["name_key"]))
	else:
		_set_status_message(tr("loot_pickup_failed") % tr("loot_reason_" + reason))


func _on_equipment_action_completed(
	operation: String,
	accepted: bool,
	reason: String,
	item_id: String,
	slot_id: String,
) -> void:
	if accepted:
		var item_definition: Dictionary = _game_data_registry["items"].get(item_id, {})
		if item_definition.is_empty():
			push_error("Equipment result referenced unknown item %s" % item_id)
			return
		_set_status_message(tr("equipment_action_success") % [
			tr(item_definition["name_key"]),
			tr("equipment_slot_" + slot_id),
		])
	else:
		_set_status_message(tr("equipment_action_failed") % tr("equipment_reason_" + reason))


func _on_world_snapshot(snapshot: Dictionary) -> void:
	var parsed: Dictionary = WorldSnapshotParserType.parse(
		snapshot,
		_game_data_registry,
		int(_simulation_config["inventory_slot_count"]),
	)
	if not bool(parsed["ok"]):
		push_warning("Rejected world snapshot: %s" % str(parsed["error"]))
		return
	var zone_id: String = str(snapshot.get("zone_id", ""))
	if not zone_id.is_empty() and zone_id != _current_zone_id:
		_current_zone_id = zone_id
		zone_panel.set_current_zone(zone_id)
	var positions: Dictionary = parsed["positions"]
	var player_health_states: Dictionary = parsed["player_health_states"]
	var new_mob_states: Dictionary = parsed["mob_states"]
	var new_drop_states: Dictionary = parsed["drop_states"]
	var new_npc_states: Dictionary = parsed["npc_states"]
	var new_quest_states: Array = parsed["quest_states"]
	var inventory_state: Array = parsed["inventory_state"]
	var equipment_state: Dictionary = parsed["equipment_state"]
	for player_id: int in positions:
		_ensure_player_view(player_id)
		if player_id == _local_player_id and not _has_authoritative_position:
			_predicted_position = positions[player_id]
			var local_player_view: PlayerBodyAdapter = _player_views[player_id]
			local_player_view.set_simulated_position(_terrain_position(positions[player_id]))
			_has_authoritative_position = true
	for mob_id: String in new_mob_states:
		_ensure_mob_view(mob_id)

	var snapshot_record: Dictionary = {
		"received_at_ms": Time.get_ticks_msec(),
		"positions": positions,
	}
	_player_health_states = player_health_states
	_local_position = positions.get(_local_player_id, _local_position)
	_mob_states = new_mob_states
	_drop_states = new_drop_states
	_npc_states = new_npc_states
	_quest_states = new_quest_states
	_inventory_state = inventory_state
	_equipment_state = equipment_state
	_gold = int(parsed["gold"])
	var zone_player_ids: Array[int] = []
	for player_id: int in positions:
		zone_player_ids.append(player_id)
	chat_panel.set_zone_players(zone_player_ids)
	var existing_npc_ids: Array = _npc_views.keys()
	for npc_id: String in existing_npc_ids:
		if not _npc_states.has(npc_id):
			_entity_views.call("remove_npc_view", npc_id)
		else:
			_set_npc_pose(npc_id)
	for npc_id: String in _npc_states:
		_ensure_npc_view(npc_id)
		_set_npc_pose(npc_id)
	var existing_mob_ids: Array = _mob_views.keys()
	for mob_id: String in existing_mob_ids:
		if not _mob_states.has(mob_id):
			_entity_views.call("remove_mob_view", mob_id)
		else:
			# The body of a dead mob stays in the world, so the clip of the
			# death is shown before the mob comes back.
			_set_mob_pose(mob_id)
	var existing_drop_ids: Array = _drop_views.keys()
	for drop_id: int in existing_drop_ids:
		if not _drop_states.has(drop_id):
			_entity_views.call("remove_drop_view", drop_id)
	for drop_id: int in _drop_states:
		_ensure_loot_view(drop_id)
		var drop_view: MeshInstance3D = _drop_views[drop_id]
		drop_view.position = (
			_terrain_position(_drop_states[drop_id]["position"])
			+ Vector3(0.0, float(_simulation_config["loot_visual_radius"]), 0.0)
		)
	_entity_views.call(
		"flash_damaged_entities",
		_mob_states,
		_player_health_states,
		_local_player_id,
		_local_position,
	)
	_report_quest_changes()
	_update_unit_frame()
	_update_inventory_panel()
	_update_quest_tracker()
	_update_nameplates()
	_update_hud()
	_update_target()
	_snapshot_buffer.append(snapshot_record)
	var capacity: int = int(_simulation_config["snapshot_buffer_capacity"])
	while _snapshot_buffer.size() > capacity:
		_snapshot_buffer.pop_front()

	var existing_player_ids: Array = _player_views.keys()
	for player_id: int in existing_player_ids:
		if not positions.has(player_id):
			_entity_views.call("remove_player_view", player_id)


func _render_snapshot_buffer() -> void:
	if _snapshot_buffer.is_empty():
		return

	var render_time_ms: float = (
		float(Time.get_ticks_msec())
		- float(_simulation_config["interpolation_buffer_seconds"]) * 1000.0
	)
	var older_snapshot: Dictionary = _snapshot_buffer[0]
	var newer_snapshot: Dictionary = _snapshot_buffer[_snapshot_buffer.size() - 1]
	for index: int in range(_snapshot_buffer.size() - 1):
		var candidate_older: Dictionary = _snapshot_buffer[index]
		var candidate_newer: Dictionary = _snapshot_buffer[index + 1]
		if (
			float(candidate_older["received_at_ms"]) <= render_time_ms
			and float(candidate_newer["received_at_ms"]) >= render_time_ms
		):
			older_snapshot = candidate_older
			newer_snapshot = candidate_newer
			break

	var older_time_ms: float = float(older_snapshot["received_at_ms"])
	var newer_time_ms: float = float(newer_snapshot["received_at_ms"])
	var interpolation_alpha: float = 1.0
	if newer_time_ms > older_time_ms:
		interpolation_alpha = clampf(
			(render_time_ms - older_time_ms) / (newer_time_ms - older_time_ms),
			0.0,
			1.0,
		)
	var older_positions: Dictionary = older_snapshot["positions"]
	var newer_positions: Dictionary = newer_snapshot["positions"]
	var latest_positions: Dictionary = _snapshot_buffer[_snapshot_buffer.size() - 1]["positions"]

	for player_id: int in _player_views:
		var player_view: PlayerBodyAdapter = _player_views[player_id]
		if not newer_positions.has(player_id):
			continue
		var newer_position: Vector3 = newer_positions[player_id]
		if player_id == _local_player_id:
			var correction_factor: float = float(_simulation_config["local_reconciliation_factor"])
			_predicted_position = _predicted_position.lerp(latest_positions[player_id], correction_factor)
			player_view.set_simulated_position(_terrain_position(_predicted_position))
			continue
		var older_position: Vector3 = older_positions.get(player_id, newer_position)
		_entity_views.call(
			"set_entity_target",
			"player_%d" % player_id,
			player_view,
			_terrain_position(older_position.lerp(newer_position, interpolation_alpha)),
		)


func _ensure_player_view(player_id: int) -> void:
	if _entity_views != null:
		_entity_views.call("ensure_player_view", player_id)


func _ensure_mob_view(mob_id: String) -> void:
	if _entity_views != null:
		_entity_views.call("ensure_mob_view", mob_id)


func _ensure_npc_view(npc_id: String) -> void:
	if _entity_views != null:
		_entity_views.call("ensure_npc_view", npc_id)


func _ensure_loot_view(drop_id: int) -> void:
	if _entity_views != null:
		_entity_views.call("ensure_loot_view", drop_id)


## Sends the pose of an NPC of the snapshot to its view.
func _set_npc_pose(npc_id: String) -> void:
	var npc_view: Node3D = _npc_views.get(npc_id)
	var npc_state: Dictionary = _npc_states.get(npc_id, {})
	if npc_view == null or npc_state.is_empty():
		return
	_entity_views.call(
		"set_entity_target",
		"npc_%s" % npc_id,
		npc_view,
		_terrain_position(npc_state["position"]),
	)


## Sends the pose of a mob of the snapshot to its view.
func _set_mob_pose(mob_id: String) -> void:
	var mob_view: Node3D = _mob_views.get(mob_id)
	var mob_state: Dictionary = _mob_states.get(mob_id, {})
	if mob_view == null or mob_state.is_empty():
		return
	_entity_views.call(
		"set_entity_target",
		"mob_%s" % mob_id,
		mob_view,
		_terrain_position(mob_state["position"]),
	)


## Updates the nameplates above the players.
##
## The plate of a player shows the level, the health, and the resource that the
## server reported for it.
func _update_nameplates() -> void:
	if _entity_views != null:
		_entity_views.call("update_nameplates", _player_health_states, _local_player_id)


## Toggles the inventory panel.
func _toggle_inventory_panel() -> void:
	inventory_panel.visible = not inventory_panel.visible


## Toggles the chat panel.
func _toggle_chat_panel() -> void:
	chat_panel.visible = not chat_panel.visible


## Toggles the zone panel.
func _toggle_zone_panel() -> void:
	zone_panel.visible = not zone_panel.visible
	# The list of the zones takes a place of its own, so the panels around it
	# move away from it.
	_layout_interface()


## Asks the server to move the player to another zone.
##
## The server decides whether the transfer is allowed, so the panel only
## sends the request and waits for the answer.
func _on_zone_selected(zone_id: String) -> void:
	var error: Error = _client_net.request_zone_transfer(zone_id)
	if error != OK:
		push_warning("Could not request zone transfer: %s" % error)
		zone_panel.set_status(tr("zone_transfer_failed") % tr("zone_reason_not_connected"))


## Shows the answer of the server to a transfer request.
func _on_zone_transfer_completed(zone_id: String, accepted: bool, reason: String) -> void:
	if not accepted:
		zone_panel.set_status(tr("zone_transfer_failed") % tr("zone_reason_" + reason))
		return
	_current_zone_id = zone_id
	zone_panel.set_current_zone(zone_id)
	zone_panel.set_status(tr("zone_transfer_success") % zone_panel.get_zone_name(zone_id))


func _update_inventory_panel() -> void:
	var local_state: Dictionary = _player_health_states.get(_local_player_id, {})
	var local_level: int = int(local_state.get("level", 1))
	inventory_panel.update_view(_inventory_state, _equipment_state, local_level)


func _update_quest_tracker() -> void:
	quest_tracker_panel.update_view(_quest_states)


## Updates the frame of the character with the state the server reported.
##
## The summary of the character lives in the frame of the unit, so the status
## line only carries the messages of the last action.
func _update_unit_frame() -> void:
	if not _player_health_states.has(_local_player_id):
		return
	var player_state: Dictionary = _player_health_states[_local_player_id]
	hud.update_unit_frame(
		int(player_state.get("level", 1)),
		float(player_state.get("health", 0.0)),
		float(player_state.get("max_health", 1.0)),
		float(player_state.get("resource", 0.0)),
		float(player_state.get("max_resource", 1.0)),
		_gold,
	)


## Updates the heads-up display of the client.
##
## The bars of the character, the progress of the level, and the quick items
## of the action bar all follow the snapshot of the server.
func _update_hud() -> void:
	if not _player_health_states.has(_local_player_id):
		return
	var player_state: Dictionary = _player_health_states[_local_player_id]
	hud.update_experience(
		int(player_state.get("experience", 0)),
		int(player_state.get("level", 1)),
	)
	var consumables: Array = []
	for slot: Dictionary in _inventory_state:
		var item_id: String = str(slot.get("item_id", ""))
		var item_definition: Dictionary = _game_data_registry["items"].get(item_id, {})
		if str(item_definition.get("item_type", "")) != "consumable":
			continue
		consumables.append(item_id)
	hud.update_quick_items(consumables)


## Chooses the entity the player aims at.
##
## The nearest living mob wins; an NPC that the player talks to keeps the
## target until the conversation ends. The ring of the target and the frame of
## the target follow the same choice.
func _update_target() -> void:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view == null:
		hud.hide_target()
		_target_mob_id = ""
		_entity_views.call("set_target", "", null, 0.0, 0.0)
		_update_entity_nameplates()
		return
	var target_mob_id: String = _preferred_target_mob_id(local_view)
	if _target_blocked:
		# The player dropped the target with the escape key, so nothing is
		# chosen until the character moves or fights again.
		target_mob_id = ""
	_target_mob_id = target_mob_id
	if target_mob_id.is_empty():
		hud.hide_target()
		_entity_views.call("set_target", "", null, 0.0, 0.0)
		_update_entity_nameplates()
		return
	var mob_definition: Dictionary = _mob_definition(target_mob_id)
	var mob_state: Dictionary = _mob_states[target_mob_id]
	hud.update_target(
		"enemy",
		tr(str(mob_definition.get("name_key", "combat_unknown_target"))),
		int(mob_definition.get("level", 1)),
		float(mob_state["health"]),
		float(mob_state["max_health"]),
	)
	var mob_view: Node3D = _mob_views.get(target_mob_id)
	if mob_view == null:
		_update_entity_nameplates()
		return
	_entity_views.call(
		"set_target",
		"enemy",
		mob_view,
		float(mob_definition.get("visual_radius", 0.5)) * 1.4,
		_ground_height(mob_view.global_position.x, mob_view.global_position.z),
	)
	_update_entity_nameplates()


## Updates the nameplates of the mobs and of the NPCs.
##
## The bar of a mob shows only when it lost health or when it is the target.
func _update_entity_nameplates() -> void:
	if _entity_views == null:
		return
	_entity_views.call(
		"update_entity_nameplates",
		_mob_states,
		_npc_states,
		_quest_states,
		_target_mob_id,
		_local_position,
		_camera,
	)


## Shows a message of the last action in the status line.
func _set_status_message(message: String) -> void:
	status_label.text = message
	_combat_message_time_remaining = 2.0


## Sends the request of an ability of the action bar.
func _on_hud_ability_requested(ability_id: String) -> void:
	_request_attack(ability_id)
	hud.start_cooldown(ability_id)


## Sends the request of a quick item of the action bar.
func _on_hud_item_use_requested(item_id: String) -> void:
	var error: Error = _client_net.request_use_item(item_id)
	if error != OK:
		push_warning("Could not request item use: %s" % error)


## Runs a quick action of the interface.
##
## The inventory and the party exist already; the skills and the journal are
## not part of the slice yet, so they say so instead of doing nothing.
func _on_hud_quick_action_requested(action: String) -> void:
	match action:
		"inventory":
			_toggle_inventory_panel()
			return
		"party":
			chat_panel.visible = true
			return
	_set_status_message(tr("hud_quick_unavailable") % tr("hud_quick_%s" % action))


func _on_equip_requested(item_id: String) -> void:
	var error: Error = _client_net.request_equip_item(item_id)
	if error != OK:
		push_warning("Could not request item equip: %s" % error)


func _on_unequip_requested(slot_id: String) -> void:
	var error: Error = _client_net.request_unequip_item(slot_id)
	if error != OK:
		push_warning("Could not request item unequip: %s" % error)


func _on_use_item_requested(item_id: String) -> void:
	var error: Error = _client_net.request_use_item(item_id)
	if error != OK:
		push_warning("Could not request item use: %s" % error)


func _on_item_use_completed(
	accepted: bool,
	reason: String,
	item_id: String,
	health: float,
	max_health: float,
	resource: float,
	max_resource: float,
) -> void:
	if accepted:
		var item_definition: Dictionary = _game_data_registry["items"].get(item_id, {})
		_set_status_message(tr("item_use_success") % [
			tr(item_definition.get("name_key", item_id)),
			int(health),
			int(max_health),
			int(resource),
			int(max_resource),
		])
	else:
		_set_status_message(tr("item_use_failed") % tr("item_use_reason_" + reason))


## Finds the closest NPC the player can reach and starts a conversation.
func _request_nearest_npc() -> void:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view == null or _npc_states.is_empty():
		return
	var nearest_npc_id: String = ""
	var nearest_distance_squared: float = INF
	for npc_id: String in _npc_states:
		var npc_definition: Dictionary = _game_data_registry["npcs"].get(npc_id, {})
		var interaction_range: float = float(npc_definition.get("interaction_range", 0.0))
		var npc_position: Vector3 = _npc_states[npc_id]["position"]
		var distance_squared: float = local_view.global_position.distance_squared_to(
			npc_position
		)
		if distance_squared > interaction_range * interaction_range:
			continue
		if distance_squared < nearest_distance_squared:
			nearest_distance_squared = distance_squared
			nearest_npc_id = npc_id
	if nearest_npc_id.is_empty():
		_set_status_message(tr("interact_no_npc"))
		return
	var error: Error = _client_net.request_npc_interact(nearest_npc_id, "talk")
	if error != OK:
		push_warning("Could not request NPC interaction: %s" % error)


func _on_accept_quest_requested(npc_id: String, quest_id: String) -> void:
	var error: Error = _client_net.request_npc_interact(npc_id, "accept", quest_id)
	if error != OK:
		push_warning("Could not request quest acceptance: %s" % error)


func _on_turn_in_quest_requested(npc_id: String, quest_id: String) -> void:
	var error: Error = _client_net.request_npc_interact(npc_id, "turn_in", quest_id)
	if error != OK:
		push_warning("Could not request quest turn-in: %s" % error)


func _on_npc_interaction_completed(
	accepted: bool,
	reason: String,
	action: String,
	npc_id: String,
	npc_name_key: String,
	dialogue_key: String,
	quests: Array,
	quest_id: String,
	reward_experience: int,
	reward_gold: int,
	reward_item_ids: Array,
	vendor_items: Array,
) -> void:
	if not accepted:
		_set_status_message(tr("interact_failed") % tr("interact_reason_" + reason))
		return
	if action == "turn_in":
		var reward_names: PackedStringArray = []
		for item_id: String in reward_item_ids:
			var item_definition: Dictionary = _game_data_registry["items"].get(item_id, {})
			reward_names.append(tr(str(item_definition.get("name_key", item_id))))
		_set_status_message(tr("quest_turn_in_success") % [
			reward_experience,
			reward_gold,
			", ".join(reward_names),
		])
	var local_state: Dictionary = _player_health_states.get(_local_player_id, {})
	npc_dialog_panel.show_npc(
		npc_id,
		npc_name_key,
		dialogue_key,
		quests,
		vendor_items,
		_inventory_state,
		_gold,
		int(local_state.get("level", 1)),
	)


## Sends a trade request to the server.
##
## The request only names the action, the item, and the quantity; the price is
## decided by the server.
func _on_trade_requested(
	npc_id: String,
	action: String,
	item_id: String,
	quantity: int,
) -> void:
	var error: Error = _client_net.request_trade(npc_id, action, item_id, quantity)
	if error != OK:
		push_warning("Could not request trade: %s" % error)


func _on_trade_completed(
	accepted: bool,
	reason: String,
	action: String,
	npc_id: String,
	item_id: String,
	quantity: int,
	price: int,
	gold: int,
) -> void:
	if not accepted:
		_set_status_message(tr("trade_failed") % tr("trade_reason_" + reason))
		return
	var item_definition: Dictionary = _game_data_registry["items"].get(item_id, {})
	var item_name: String = tr(str(item_definition.get("name_key", item_id)))
	if action == "buy":
		_set_status_message(tr("trade_buy_success") % [item_name, quantity, price * quantity])
	else:
		_set_status_message(tr("trade_sell_success") % [item_name, quantity, price * quantity])


## Sends a chat message to the server.
##
## The request names the channel and the text; the server decides who receives
## the message.
func _on_chat_message_requested(channel: String, text: String) -> void:
	var error: Error = _client_net.request_chat(channel, text)
	if error != OK:
		push_warning("Could not request chat message: %s" % error)


## Renders a chat message of the server.
func _on_chat_message_received(
	channel: String,
	sender_peer_id: int,
	sender_name: String,
	text: String,
	system_key: String,
	reason: String,
) -> void:
	chat_panel.add_message({
		"channel": channel,
		"sender_peer_id": sender_peer_id,
		"sender_name": sender_name,
		"text": text,
		"system_key": system_key,
		"reason": reason,
	})
	# The name of a player reaches the client with the messages of the chat,
	# so the nameplate of the player can carry it.
	if sender_peer_id > 0 and not sender_name.is_empty():
		_entity_views.call("set_player_name", sender_peer_id, sender_name)


## Requests an invitation into a party.
func _on_party_invite_requested(target_peer_id: int) -> void:
	var error: Error = _client_net.request_party_action("invite", target_peer_id)
	if error != OK:
		push_warning("Could not request party invitation: %s" % error)


## Answers an invitation into a party.
##
## A declined invitation leaves the party, because the player was not a member
## of it yet.
func _on_party_invite_responded(accepted: bool) -> void:
	var action: String = "accept" if accepted else "leave"
	var error: Error = _client_net.request_party_action(action)
	if error != OK:
		push_warning("Could not answer party invitation: %s" % error)


## Requests to leave the party of the player.
func _on_party_leave_requested() -> void:
	var error: Error = _client_net.request_party_action("leave")
	if error != OK:
		push_warning("Could not request party departure: %s" % error)


## Renders the result of a party request.
func _on_party_result_received(
	accepted: bool,
	reason: String,
	action: String,
	party_id: int,
	leader_peer_id: int,
	members: Array,
	inviter_peer_id: int,
	inviter_name: String,
) -> void:
	if action == "invite" and accepted and inviter_peer_id != 0:
		chat_panel.show_invitation(inviter_peer_id, inviter_name)
		return
	if accepted:
		chat_panel.set_party_state(party_id, leader_peer_id, members)
		_entity_views.call("set_party_members", members)
		return
	if reason == "not_in_party":
		chat_panel.clear_party_state()
		_entity_views.call("set_party_members", [])
		return
	chat_panel.add_message({
		"channel": "system",
		"sender_peer_id": 0,
		"sender_name": "",
		"text": "",
		"system_key": "",
		"reason": "party_" + reason,
	})


func _request_nearest_loot() -> void:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view == null:
		return
	var pickup_range_squared: float = (
		float(_simulation_config["loot_pickup_range"])
		* float(_simulation_config["loot_pickup_range"])
	)
	var nearest_drop_id: int = 0
	var nearest_distance_squared: float = pickup_range_squared
	for drop_id: int in _drop_states:
		var drop_position: Vector3 = _drop_states[drop_id]["position"]
		var distance_squared: float = local_view.global_position.distance_squared_to(drop_position)
		if distance_squared <= nearest_distance_squared:
			nearest_drop_id = drop_id
			nearest_distance_squared = distance_squared
	if nearest_drop_id == 0:
		_set_status_message(tr("loot_no_nearby"))
		return
	var error: Error = _client_net.request_loot_pickup(nearest_drop_id)
	if error != OK:
		push_warning("Could not request loot pickup: %s" % error)


func _request_attack(ability_id: String) -> void:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view == null or _mob_states.is_empty():
		return
	var target_mob_id: String = _preferred_target_mob_id(local_view)
	if target_mob_id.is_empty():
		return
	var error: Error = _client_net.request_ability_cast(ability_id, target_mob_id)
	if error != OK:
		push_warning("Could not send ability cast: %s" % error)


## Reports whether an enemy is alive and known to the client.
func _is_mob_targetable(mob_id: String) -> bool:
	if mob_id.is_empty():
		return false
	var mob_state: Dictionary = _mob_states.get(mob_id, {})
	if mob_state.is_empty():
		return false
	return float(mob_state.get("health", 0.0)) > 0.0


## Chooses the enemy the interface shows as the target.
##
## The enemy of the auto attack wins, then the enemy that the player chose
## with a click, and only then the nearest living enemy of the zone.
func _preferred_target_mob_id(local_view: PlayerBodyAdapter) -> String:
	if _is_mob_targetable(_attack_target_id):
		return _attack_target_id
	if _is_mob_targetable(_selected_mob_id):
		return _selected_mob_id
	var nearest_mob_id: String = ""
	var nearest_distance_squared: float = INF
	for mob_id: String in _mob_states:
		if not _is_mob_targetable(mob_id):
			continue
		var distance_squared: float = local_view.global_position.distance_squared_to(
			_mob_states[mob_id]["position"]
		)
		if distance_squared < nearest_distance_squared:
			nearest_distance_squared = distance_squared
			nearest_mob_id = mob_id
	return nearest_mob_id


## Returns the distance between two positions along the ground.
func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x - to.x, from.z - to.z).length()


## Returns the movement direction of the frame.
##
## The keys win over the pointer, so the player always keeps the direct control
## of the character: pressing a movement key drops the destination and the auto
## attack of the mouse.
func _resolve_movement_input() -> Vector2:
	var keyboard_direction: Vector2 = Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)),
	)
	if keyboard_direction.length_squared() > 0.0:
		_cancel_navigation()
		_target_blocked = false
		return _camera_relative_direction(keyboard_direction)
	return _advance_navigation()


## Turns the input of the keys into a direction of the world.
##
## The keys follow the camera, so the character walks away from the view when
## the player holds the forward key, whatever the angle of the camera is.
func _camera_relative_direction(input_direction: Vector2) -> Vector2:
	var yaw: float = camera_rig.yaw
	var forward: Vector3 = Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))
	var world_direction: Vector3 = right * input_direction.x - forward * input_direction.y
	return Vector2(world_direction.x, world_direction.z)


## Walks to the destination of the player and keeps the auto attack running.
func _advance_navigation() -> Vector2:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view == null:
		return Vector2.ZERO
	if not _attack_target_id.is_empty():
		var attack_state: Dictionary = _advance_auto_attack(local_view)
		if bool(attack_state.get("handled", false)):
			return attack_state.get("direction", Vector2.ZERO)
	if not _has_move_destination:
		return Vector2.ZERO
	if _horizontal_distance(local_view.global_position, _move_destination) <= _move_arrival_radius:
		_finish_navigation()
		return Vector2.ZERO
	return MouseNavigationType.steering_direction(
		local_view.global_position,
		_move_destination,
	)


## Approaches the enemy of the auto attack and strikes it in range.
##
## A distant enemy costs a walk, not a refused cast: the character first goes
## into the range of the ability and only then the client sends the strike.
func _advance_auto_attack(local_view: PlayerBodyAdapter) -> Dictionary:
	if not _is_mob_targetable(_attack_target_id):
		_stop_auto_attack()
		return {"handled": true, "direction": Vector2.ZERO}
	var mob_position: Vector3 = _terrain_position(_mob_states[_attack_target_id]["position"])
	var reach: float = _attack_reach()
	if _horizontal_distance(local_view.global_position, mob_position) <= reach:
		_has_move_destination = false
		_update_move_marker()
		if _attack_cooldown_remaining <= 0.0:
			_cast_auto_attack()
		return {"handled": true, "direction": Vector2.ZERO}
	_move_destination = MouseNavigationType.clamp_to_bounds(
		mob_position,
		float(_simulation_config["world_half_extent"]),
	)
	_move_arrival_radius = reach
	_has_move_destination = true
	return {"handled": false, "direction": Vector2.ZERO}


## Returns the distance at which the character strikes without walking closer.
func _attack_reach() -> float:
	var ability: Dictionary = _game_data_registry["abilities"].get(AUTO_ATTACK_ABILITY, {})
	return maxf(float(ability.get("range", 2.5)) * ATTACK_APPROACH_FACTOR, 0.9)


## Sends the basic attack to the enemy of the auto attack.
func _cast_auto_attack() -> void:
	var ability: Dictionary = _game_data_registry["abilities"].get(AUTO_ATTACK_ABILITY, {})
	_attack_cooldown_remaining = maxf(float(ability.get("cooldown_seconds", 1.2)), 0.35)
	if hud != null:
		hud.start_cooldown(AUTO_ATTACK_ABILITY)
	var error: Error = _client_net.request_ability_cast(AUTO_ATTACK_ABILITY, _attack_target_id)
	if error != OK:
		push_warning("Could not send the auto attack: %s" % error)


## Starts the auto attack against an enemy.
func _begin_auto_attack(mob_id: String) -> void:
	if not _is_mob_targetable(mob_id):
		return
	_attack_target_id = mob_id
	_selected_mob_id = mob_id
	_attack_cooldown_remaining = 0.0
	_target_blocked = false
	_move_action = ""
	_move_action_id = ""
	_update_target()


## Stops the auto attack and the walk towards the enemy.
func _stop_auto_attack() -> void:
	_attack_target_id = ""
	_has_move_destination = false
	_update_move_marker()


## Chooses the enemy the player clicked.
func _select_target(mob_id: String) -> void:
	if not _is_mob_targetable(mob_id):
		return
	_selected_mob_id = mob_id
	_target_blocked = false
	_update_target()


## Drops the destination and the auto attack.
func _cancel_navigation() -> void:
	_has_move_destination = false
	_move_action = ""
	_move_action_id = ""
	_attack_target_id = ""
	_update_move_marker()


## Walks the character to a point of the terrain.
func _walk_to(point: Vector3) -> void:
	_move_destination = MouseNavigationType.clamp_to_bounds(
		point,
		float(_simulation_config["world_half_extent"]),
	)
	_move_action = ""
	_move_action_id = ""
	_move_arrival_radius = MOVE_ARRIVAL_RADIUS
	_has_move_destination = true
	_attack_target_id = ""
	_update_move_marker()
	EntityVisualEffectsType.spawn_move_target_marker(
		self,
		_terrain_position(_move_destination),
	)


## Walks to an entity and uses it when the character is close enough.
func _travel_to_entity(
	action: String,
	entity_id: String,
	position: Vector3,
	reach: float,
) -> void:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	_move_action = action
	_move_action_id = entity_id
	_move_arrival_radius = maxf(reach, MOVE_ARRIVAL_RADIUS)
	_attack_target_id = ""
	if (
		local_view != null
		and _horizontal_distance(local_view.global_position, position) <= _move_arrival_radius
	):
		_finish_navigation()
		return
	_move_destination = MouseNavigationType.clamp_to_bounds(
		position,
		float(_simulation_config["world_half_extent"]),
	)
	_has_move_destination = true
	_update_move_marker()


## Uses the entity the character walked to.
func _finish_navigation() -> void:
	var action: String = _move_action
	var action_id: String = _move_action_id
	_has_move_destination = false
	_move_action = ""
	_move_action_id = ""
	_update_move_marker()
	if action.is_empty():
		return
	match action:
		"talk":
			var talk_error: Error = _client_net.request_npc_interact(action_id, "talk")
			if talk_error != OK:
				push_warning("Could not request NPC interaction: %s" % talk_error)
		"loot":
			var drop_id: int = int(action_id)
			if drop_id == 0:
				return
			var loot_error: Error = _client_net.request_loot_pickup(drop_id)
			if loot_error != OK:
				push_warning("Could not request loot pickup: %s" % loot_error)


## Shows the ring of the destination on the ground.
func _update_move_marker() -> void:
	if _move_marker == null:
		return
	_move_marker.visible = _has_move_destination
	if not _has_move_destination:
		return
	_move_marker.global_position = Vector3(
		_move_destination.x,
		_ground_height(_move_destination.x, _move_destination.z) + 0.06,
		_move_destination.z,
	)


## Remembers where the player pressed a button of the mouse.
func _press_pointer(event: InputEventMouseButton) -> void:
	_pointer_button = event.button_index
	_pointer_press_position = event.position
	_pointer_press_msec = Time.get_ticks_msec()
	_pointer_dragged = false


## Turns the drag of the mouse into a turn of the camera.
func _handle_pointer_motion(event: InputEventMouseMotion) -> void:
	if _pointer_button == 0:
		return
	if not _pointer_dragged:
		if event.position.distance_to(_pointer_press_position) < ORBIT_DRAG_THRESHOLD_PIXELS:
			return
		_pointer_dragged = true
	camera_rig.orbit(event.relative)


## Uses the click when the player did not drag the camera.
func _release_pointer(event: InputEventMouseButton) -> void:
	var button: int = _pointer_button
	var dragged: bool = _pointer_dragged
	_pointer_button = 0
	_pointer_dragged = false
	if dragged or button == 0 or button != event.button_index:
		return
	if Time.get_ticks_msec() - _pointer_press_msec > CLICK_MAX_PRESS_MSEC:
		return
	_handle_world_click(event.position, button)


## Uses a click of the player on the world.
##
## A click of the left button walks the character, talks to an NPC, or picks up
## the loot. A click of the right button, or a double click, starts the auto
## attack of an enemy; the character walks into the range of the ability first.
func _handle_world_click(position: Vector2, button: int) -> void:
	var pick: Dictionary = _pick_at(position)
	if pick.is_empty():
		return
	var kind: String = str(pick.get("kind", ""))
	var picked_id: String = str(pick.get("id", ""))
	var double_click: bool = _register_click(kind, picked_id)
	match kind:
		"mob":
			_select_target(picked_id)
			if button == MOUSE_BUTTON_RIGHT or double_click:
				_begin_auto_attack(picked_id)
		"npc":
			_travel_to_entity(
				"talk",
				picked_id,
				_npc_world_position(picked_id),
				_npc_interaction_reach(picked_id),
			)
		"drop":
			_travel_to_entity(
				"loot",
				picked_id,
				_drop_world_position(int(picked_id)),
				_loot_pickup_reach(),
			)
		"player":
			if button == MOUSE_BUTTON_RIGHT and int(picked_id) != _local_player_id:
				_on_party_invite_requested(int(picked_id))
		"ground":
			if button == MOUSE_BUTTON_LEFT:
				_walk_to(pick.get("point", Vector3.ZERO))


## Reports whether the click repeats the previous one on the same entity.
func _register_click(kind: String, picked_id: String) -> bool:
	var now: int = Time.get_ticks_msec()
	var repeated: bool = (
		kind == _last_click_kind
		and picked_id == _last_click_id
		and now - _last_click_msec <= DOUBLE_CLICK_MSEC
	)
	_last_click_kind = kind
	_last_click_id = picked_id
	_last_click_msec = now
	return repeated


## Returns the entity or the point of the terrain under the pointer.
func _pick_at(position: Vector2) -> Dictionary:
	if _entity_views == null:
		return {}
	var origin: Vector3 = _camera.project_ray_origin(position)
	var direction: Vector3 = _camera.project_ray_normal(position)
	var entity_hit: Dictionary = MouseNavigationType.pick_entity(
		origin,
		direction,
		_pick_candidates(),
	)
	var ground_hit: Dictionary = MouseNavigationType.ray_ground_point(
		origin,
		direction,
		Callable(self, "_ground_height"),
	)
	var ground_distance: float = INF
	if bool(ground_hit.get("hit", false)):
		ground_distance = origin.distance_to(ground_hit["point"])
	if not entity_hit.is_empty() and float(entity_hit["distance"]) <= ground_distance:
		return entity_hit
	if bool(ground_hit.get("hit", false)):
		return {
			"kind": "ground",
			"id": "",
			"point": ground_hit["point"],
			"distance": ground_distance,
		}
	return {}


## Builds the spheres of the entities that the pointer can hit.
##
## The views carry no collision body, so the client aims with the same numbers
## that the server uses for the ranges instead of asking the physics engine.
func _pick_candidates() -> Array:
	var candidates: Array = []
	var body_radius: float = float(_simulation_config["player_visual_radius"])
	var body_height: float = float(_simulation_config["player_visual_height"])
	for peer_id: int in _player_views:
		if peer_id == _local_player_id:
			continue
		candidates.append(_pick_candidate(
			"player",
			str(peer_id),
			_player_views[peer_id],
			body_radius,
			body_height,
		))
	for mob_id: String in _mob_states:
		if not _is_mob_targetable(mob_id):
			continue
		var mob_view: Node3D = _mob_views.get(mob_id)
		if mob_view == null:
			continue
		var mob_definition: Dictionary = _mob_definition(mob_id)
		candidates.append(_pick_candidate(
			"mob",
			mob_id,
			mob_view,
			float(mob_definition.get("visual_radius", 0.5)),
			float(mob_definition.get("visual_height", 1.0)),
		))
	for npc_id: String in _npc_views:
		candidates.append(_pick_candidate(
			"npc",
			npc_id,
			_npc_views[npc_id],
			body_radius,
			body_height,
		))
	var loot_radius: float = float(_simulation_config["loot_visual_radius"])
	for drop_id: int in _drop_views:
		candidates.append(_pick_candidate(
			"drop",
			str(drop_id),
			_drop_views[drop_id],
			loot_radius,
			loot_radius * 2.0,
		))
	return candidates


## Builds the sphere of one entity, so the pointer can hit it.
func _pick_candidate(
	kind: String,
	entity_id: String,
	view: Node3D,
	radius: float,
	height: float,
) -> Dictionary:
	return {
		"kind": kind,
		"id": entity_id,
		"view": view,
		"center": view.global_position + Vector3(0.0, maxf(height, 0.5) * 0.5, 0.0),
		"radius": maxf(radius * 1.6, 0.6),
	}


## Returns the position of an NPC in the world.
func _npc_world_position(npc_id: String) -> Vector3:
	var npc_view: Node3D = _npc_views.get(npc_id)
	if npc_view == null:
		return Vector3.ZERO
	return npc_view.global_position


## Returns the distance at which the character talks to an NPC.
func _npc_interaction_reach(npc_id: String) -> float:
	var npc_definition: Dictionary = _game_data_registry["npcs"].get(npc_id, {})
	return maxf(
		float(npc_definition.get("interaction_range", 3.0)) * INTERACTION_APPROACH_FACTOR,
		1.0,
	)


## Returns the position of a drop in the world.
func _drop_world_position(drop_id: int) -> Vector3:
	var drop_view: Node3D = _drop_views.get(drop_id)
	if drop_view == null:
		return Vector3.ZERO
	return drop_view.global_position


## Returns the distance at which the character picks up the loot.
func _loot_pickup_reach() -> float:
	return maxf(
		float(_simulation_config["loot_pickup_range"]) * INTERACTION_APPROACH_FACTOR,
		0.8,
	)


## Keeps the camera behind the character at the angle of the player.
func _update_camera(delta: float) -> void:
	var local_view: PlayerBodyAdapter = _player_views.get(_local_player_id)
	if local_view == null:
		return
	var focus: Vector3 = _terrain_position(local_view.global_position)
	if _camera_follow_player_id != _local_player_id:
		_camera_follow_player_id = _local_player_id
		camera_rig.snap_to(focus)
		return
	camera_rig.follow_target(focus, delta)


## Highlights the entity under the pointer and shows the cursor of the action.
func _update_pointer_hover() -> void:
	if _entity_views == null or DisplayServer.get_name() == "headless":
		return
	if _pointer_button != 0:
		return
	if _is_pointer_over_interface() or chat_panel.is_input_focused():
		_entity_views.call("set_hover", null, 0.0)
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		return
	var pick: Dictionary = _pick_at(get_viewport().get_mouse_position())
	var hovered_kind: String = str(pick.get("kind", ""))
	var candidate: Dictionary = pick.get("candidate", {})
	_entity_views.call(
		"set_hover",
		candidate.get("view"),
		float(candidate.get("radius", 0.0)),
	)
	Input.set_default_cursor_shape(_cursor_shape(hovered_kind))


## Returns the cursor of the action that a kind of entity offers.
func _cursor_shape(kind: String) -> int:
	match kind:
		"mob":
			return Input.CURSOR_CROSS
		"npc", "drop", "player":
			return Input.CURSOR_POINTING_HAND
	return Input.CURSOR_ARROW


func _set_player_color(player_id: int, color: Color) -> void:
	if _entity_views != null:
		_entity_views.call("set_player_color", player_id, color)


func _is_finite_number(value: Variant) -> bool:
	var value_type: int = typeof(value)
	return (
		(value_type == TYPE_INT or value_type == TYPE_FLOAT)
		and is_finite(float(value))
	)

## Reports the changes of the quests to the player.
##
## The reporter compares the quest states of the last snapshot with the states
## of the new one, so the player hears about a new quest, about the progress
## of a quest, and about a quest that is ready to be handed in.
func _report_quest_changes() -> void:
	if _quest_reporter == null:
		return
	for message: Dictionary in _quest_reporter.update(_quest_states):
		var key: String = str(message.get("key", ""))
		var params: Array = message.get("params", [])
		var text: String = ""
		match key:
			"quest_accepted":
				text = tr("quest_accepted") % tr(str(params[0]))
			"quest_progress":
				text = tr("quest_progress") % [
					tr(str(params[0])),
					int(params[1]),
					int(params[2]),
				]
			"quest_ready":
				text = tr("quest_ready") % [
					tr(str(params[0])),
					int(params[1]),
					int(params[2]),
				]
			"quest_done":
				text = tr("quest_done") % tr(str(params[0]))
		if text.is_empty():
			continue
		_push_quest_log(text)


## Shows a line of the log of the quests and in the status line.
func _push_quest_log(text: String) -> void:
	if quest_log_panel != null:
		quest_log_panel.call("push_message", text)
	_set_status_message(text)


## Greets the NPCs the player walked into.
##
## An NPC greets the player once when the player comes into its reach, and
## the NPC turns towards the player, so the quest giver answers the approach
## of the player.
func _update_npc_greetings() -> void:
	if _greeting_tracker == null or _local_player_id == 0:
		return
	var greetings: Array = _greeting_tracker.update(
		_local_position,
		_npc_states,
		_game_data_registry.get("npcs", {}),
	)
	for npc_id: String in greetings:
		_greet_npc(npc_id)


## Greets the player with one NPC.
func _greet_npc(npc_id: String) -> void:
	var npc_definition: Dictionary = _game_data_registry.get("npcs", {}).get(npc_id, {})
	var name_key: String = str(npc_definition.get("name_key", npc_id))
	_set_status_message(tr("npc_greeting") % tr(name_key))
	if _entity_views != null:
		_entity_views.call("face_entity_towards", "npc_%s" % npc_id, _local_position)


## Reports whether the command line holds an argument of the project.
func _has_user_argument(argument: String) -> bool:
	for value: String in OS.get_cmdline_user_args():
		if value == argument:
			return true
	return false


## Plays the scripted demo of the client.
##
## The demo plays the game with the same requests that the mouse and the keys
## of the player send: it walks to the quest giver, takes a quest, defeats
## the mobs of the objective, and hands the quest in. Every step is written
## into the log of the client, so the run of the demo shows what happened.
func _advance_scripted_demo(delta: float) -> void:
	if not _scripted_demo:
		return
	_demo_elapsed += delta
	if _demo_elapsed > 180.0 and _demo_step != "done":
		_demo_log_line("FAILED the demo did not finish in time")
		_demo_goto("done")
		return
	# The demo never acts for a dead character: the player waits for the
	# respawn of the server and the demo continues afterwards.
	if _demo_wait_for_respawn():
		return
	match _demo_step:
		"":
			_demo_goto("wait_world")
		"wait_world":
			if _npc_states.is_empty() or _mob_states.is_empty():
				return
			_demo_log_line(
				"WORLD npcs=%d mobs=%d" % [_npc_states.size(), _mob_states.size()]
			)
			_demo_goto("goto_npc")
		"goto_npc":
			if not _npc_states.has(DEMO_NPC_ID):
				_demo_log_line("FAILED the quest giver is not in the zone")
				_demo_goto("done")
				return
			var npc_position: Vector3 = _npc_states[DEMO_NPC_ID]["position"]
			if _horizontal_distance(_local_position, npc_position) > _npc_interaction_reach(DEMO_NPC_ID):
				_travel_to_entity(
					"talk",
					DEMO_NPC_ID,
					npc_position,
					_npc_interaction_reach(DEMO_NPC_ID),
				)
				return
			_demo_log_line("AT_NPC distance=%.2f" % _horizontal_distance(
				_local_position,
				npc_position,
			))
			_demo_goto("accept")
		"accept":
			if _demo_elapsed < _demo_next_request_at:
				return
			_demo_next_request_at = _demo_elapsed + DEMO_REQUEST_DELAY
			var quest_id: String = _demo_available_quest_id()
			if quest_id.is_empty():
				# The dialogue of the NPC is not ready yet, so the demo asks
				# again and waits for the answer of the server.
				_request_nearest_npc()
				if _demo_elapsed - _demo_phase_started_at > DEMO_PHASE_TIMEOUT:
					_demo_log_line("FAILED the quest giver offers no quest")
					_demo_goto("done")
				return
			if not _demo_press_quest_button(quest_id):
				return
			_demo_quest_id = quest_id
			_demo_quest_cache = _demo_quest_state_from_dialogue(quest_id)
			_demo_log_line("QUEST_ACCEPTED quest=%s" % quest_id)
			_demo_goto("goto_mob")
		"goto_mob":
			if _demo_kills >= _demo_objective_count():
				# The demo has defeated enough mobs, and it waits for the count of
				# the server before it hands the quest in.
				if _demo_objective_progress() >= _demo_objective_count():
					_demo_log_line("OBJECTIVE_DONE progress=%d" % _demo_objective_progress())
					_demo_goto("goto_npc_turnin")
				return
			var target_mob_id: String = _demo_target_mob_id()
			if target_mob_id.is_empty():
				# The quest of the snapshot or the mob of the objective is
				# not known yet, so the demo waits for the next snapshot.
				if _demo_objective_progress() >= _demo_objective_count():
					_demo_log_line("OBJECTIVE_DONE progress=%d" % _demo_objective_progress())
					_demo_goto("goto_npc_turnin")
					return
				if _demo_elapsed - _demo_phase_started_at > DEMO_PHASE_TIMEOUT:
					_demo_log_line("FAILED no mob of the objective is left")
					_demo_goto("done")
				return
			_demo_mob_id = target_mob_id
			_demo_log_line("ATTACK mob=%s" % target_mob_id)
			# The window of the dialogue is closed before the fight, so the fight
			# is seen without a window over it.
			npc_dialog_panel.hide_panel()
			_begin_auto_attack(target_mob_id)
			_demo_goto("fight")
		"fight":
			_demo_heal_if_needed()
			_demo_drink_if_needed()
			var mob_state: Dictionary = _mob_states.get(_demo_mob_id, {})
			if mob_state.is_empty():
				_demo_goto("goto_mob")
				return
			if float(mob_state.get("health", 0.0)) > 0.0:
				return
			if not _demo_killed_mob_ids.has(_demo_mob_id):
				_demo_killed_mob_ids.append(_demo_mob_id)
				_demo_kills += 1
				# The mob leaves its loot on the ground, so the demo picks it up
				# and can drink a potion later.
				_request_nearest_loot()
				_demo_log_line("MOB_DEAD mob=%s kills=%d" % [_demo_mob_id, _demo_kills])
			_demo_goto("wait_respawn")
		"wait_respawn":
			_demo_heal_if_needed()
			_demo_drink_if_needed()
			# The progress of the quest comes from the server, so the demo knows
			# how many defeats the quest counts even when the player died in the
			# middle of the fight and the demo missed the moment of the defeat.
			if _demo_objective_progress() >= _demo_objective_count():
				_demo_log_line("OBJECTIVE_DONE progress=%d" % _demo_objective_progress())
				_demo_goto("goto_npc_turnin")
				return
			if _demo_kills >= _demo_objective_count():
				# The server counts the defeats a little later than the demo does,
				# so the demo waits for the count of the server.
				_demo_log_line("WAITING the count of the server")
				return
			var mob_state: Dictionary = _mob_states.get(_demo_mob_id, {})
			if not mob_state.is_empty():
				if float(mob_state.get("health", 0.0)) > 0.0:
					_demo_log_line("MOB_RESPAWNED mob=%s" % _demo_mob_id)
				_demo_goto("goto_mob")
		"goto_npc_turnin":
			if not _npc_states.has(DEMO_NPC_ID):
				_demo_goto("done")
				return
			var npc_position: Vector3 = _npc_states[DEMO_NPC_ID]["position"]
			if _horizontal_distance(_local_position, npc_position) > _npc_interaction_reach(DEMO_NPC_ID):
				_travel_to_entity(
					"talk",
					DEMO_NPC_ID,
					npc_position,
					_npc_interaction_reach(DEMO_NPC_ID),
				)
				return
			if _demo_elapsed < _demo_next_request_at:
				return
			var talk_error: Error = _client_net.request_npc_interact(DEMO_NPC_ID, "talk", "")
			if talk_error != OK:
				_demo_log_line("FAILED the talk request failed")
				_demo_goto("done")
				return
			_demo_next_request_at = _demo_elapsed + DEMO_REQUEST_DELAY
			_demo_log_line("AT_NPC for the hand in")
			_demo_goto("turn_in")
		"turn_in":
			if _demo_elapsed < _demo_next_request_at:
				return
			if not _demo_press_quest_button(_demo_quest_id):
				# The dialogue still shows the old state of the quest, so the
				# demo talks to the NPC again.
				if _demo_elapsed - _demo_phase_started_at > DEMO_PHASE_TIMEOUT:
					_demo_log_line("FAILED the quest cannot be handed in")
					_demo_goto("done")
					return
				_demo_goto("goto_npc_turnin")
				return
			_demo_next_request_at = _demo_elapsed + DEMO_REQUEST_DELAY
			_demo_log_line("QUEST_TURNED_IN quest=%s" % _demo_quest_id)
			_demo_goto("done")
		"done":
			return


## Waits while the character of the demo is dead.
##
## The mobs of the zone can reach the player, so the demo waits for the
## respawn of the server instead of playing for a dead character.
func _demo_wait_for_respawn() -> bool:
	var health: float = _local_player_health()
	if health <= 0.0:
		if not _demo_player_was_dead:
			_demo_player_was_dead = true
			_demo_log_line("PLAYER_DEAD")
		return true
	if _demo_player_was_dead:
		_demo_player_was_dead = false
		_demo_log_line("PLAYER_RESPAWNED")
		# The wait for the respawn is not a part of the step, so the step
		# starts again with the time it has left.
		_demo_phase_started_at = _demo_elapsed
	return false


## Drinks a potion when the health of the player runs low.
##
## The mobs of the zone leave potions on the ground, so the demo picks the
## loot up and drinks a potion when the mobs hurt it too much.
func _demo_drink_if_needed() -> void:
	if _demo_elapsed < _demo_next_potion_at:
		return
	var health: float = _local_player_health()
	if health <= 0.0 or health >= 60.0:
		return
	for slot: Dictionary in _inventory_state:
		if str(slot.get("item_id", "")) != "minor_potion":
			continue
		var use_error: Error = _client_net.request_use_item("minor_potion")
		if use_error != OK:
			return
		_demo_next_potion_at = _demo_elapsed + 2.0
		_demo_log_line("POTION")
		return


## Starts a step of the demo.
##
## The moment of the step is remembered, so a step that waits for the server
## gives up after a while instead of waiting forever.
func _demo_goto(step: String) -> void:
	_demo_step = step
	_demo_phase_started_at = _demo_elapsed
	if step == "done":
		_demo_log_line("DONE")


## Heals the player when the mobs of the zone hurt it too much.
##
## The demo fights the mobs of the zone, and several of them reach the player
## at the same time, so the demo uses the heal of the class when the health
## of the player runs low.
func _demo_heal_if_needed() -> void:
	if _demo_elapsed < _demo_next_heal_at:
		return
	var health: float = _local_player_health()
	if health <= 0.0 or health >= 70.0:
		return
	var target: String = _demo_mob_id
	if target.is_empty():
		for mob_id: String in _mob_states:
			target = mob_id
			break
	if target.is_empty():
		return
	var heal_error: Error = _client_net.request_ability_cast("second_wind", target)
	if heal_error != OK:
		return
	_demo_next_heal_at = _demo_elapsed + 10.0
	_demo_log_line("HEAL")


## Returns the health of the local player of the client.
func _local_player_health() -> float:
	var player_states: Dictionary = _player_health_states
	var state: Dictionary = player_states.get(_local_player_id, {})
	return float(state.get("health", 0.0))


## Returns the quest of the dialogue that the player can take right now.
##
## The demo fights the mobs of the zone, so it takes a quest that asks for
## the defeat of a kind of mob that is in the zone. A quest of another kind
## is only taken when there is no other quest.
func _demo_available_quest_id() -> String:
	var entries: Array = npc_dialog_panel.call("quest_entries")
	var fallback: String = ""
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		var quest_entry: Dictionary = entry
		if str(quest_entry.get("status", "")) != "available":
			continue
		var quest_id: String = str(quest_entry.get("quest_id", ""))
		# The demo fights the mobs of the zone, so it takes a quest that asks
		# for the defeat of a kind of mob.
		if str(quest_entry.get("objective_type", "")) != "kill":
			continue
		if fallback.is_empty():
			fallback = quest_id
		var target_type: String = str(quest_entry.get("objective_target", ""))
		if _demo_mob_type_in_zone(target_type):
			return quest_id
	return fallback


## Reports whether a kind of mob is in the zone of the demo.
##
## The mobs of the last snapshot are the mobs of the zone, so the demo takes
## a quest about one of them.
func _demo_mob_type_in_zone(mob_type: String) -> bool:
	for mob_id: String in _mob_states:
		if str(_mob_types_by_instance.get(mob_id, "")) == mob_type:
			return true
	return false


## Presses the button of a quest of the dialogue.
func _demo_press_quest_button(quest_id: String) -> bool:
	var entries: Array = npc_dialog_panel.call("quest_entries")
	var quest_rows: VBoxContainer = npc_dialog_panel.get_node_or_null("DialogRoot/QuestRows")
	if quest_rows == null:
		return false
	var row_count: int = mini(entries.size(), quest_rows.get_child_count())
	for index: int in range(row_count):
		var entry: Variant = entries[index]
		if not entry is Dictionary:
			continue
		if str((entry as Dictionary).get("quest_id", "")) != quest_id:
			continue
		var row: Node = quest_rows.get_child(index)
		if not row is HBoxContainer:
			return false
		var action_button: Button = (row as HBoxContainer).get_child(1)
		if action_button.disabled:
			return false
		action_button.pressed.emit()
		return true
	return false


## Returns the state of the quest of the demo from the last snapshot.
##
## The state is kept, so the demo knows the objective of the quest even when
## a snapshot does not carry the quest yet.
func _demo_quest_entry() -> Dictionary:
	for entry: Variant in _quest_states:
		if not entry is Array or (entry as Array).size() < 7:
			continue
		if str((entry as Array)[0]) != _demo_quest_id:
			continue
		var state: Dictionary = {
			"status": str((entry as Array)[1]),
			"progress": int((entry as Array)[2]),
			"count": int((entry as Array)[3]),
			"objective_type": str((entry as Array)[5]),
			"objective_target": str((entry as Array)[6]),
		}
		_demo_quest_cache = state
		return state
	if _demo_quest_cache.is_empty():
		return {}
	return _demo_quest_cache.duplicate()


## Returns the state of a quest of the dialogue of the NPC.
##
## The state comes from the dialogue, so the demo knows the objective of the
## quest before the next snapshot carries it.
func _demo_quest_state_from_dialogue(quest_id: String) -> Dictionary:
	var entries: Array = npc_dialog_panel.call("quest_entries")
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		var quest_entry: Dictionary = entry
		if str(quest_entry.get("quest_id", "")) != quest_id:
			continue
		return {
			"status": str(quest_entry.get("status", "")),
			"progress": int(quest_entry.get("progress", 0)),
			"count": maxi(int(quest_entry.get("objective_count", 1)), 1),
			"objective_type": str(quest_entry.get("objective_type", "")),
			"objective_target": str(quest_entry.get("objective_target", "")),
		}
	return {}


## Returns how many mobs the quest of the demo asks for.
func _demo_objective_count() -> int:
	var entry: Dictionary = _demo_quest_entry()
	return maxi(int(entry.get("count", 1)), 1)


## Returns how many mobs of the objective the quest of the demo counts.
##
## The number comes from the server, so the demo keeps the right count even
## when the player dies in the middle of a fight and the demo misses the
## moment of the defeat of a mob.
func _demo_objective_progress() -> int:
	var entry: Dictionary = _demo_quest_entry()
	return maxi(int(entry.get("progress", 0)), 0)


## Returns the mob the demo has to defeat next.
##
## A mob that was defeated comes back after the respawn, so the demo does
## not keep a list of the defeated mobs: the progress of the quest tells
## the demo how many defeats are still needed, and the mob that is alive is
## the next target.
func _demo_target_mob_id() -> String:
	var entry: Dictionary = _demo_quest_entry()
	if entry.is_empty():
		return ""
	if str(entry.get("objective_type", "")) != "kill":
		return ""
	var target_type: String = str(entry.get("objective_target", ""))
	var fallback: String = ""
	for mob_id: String in _mob_states:
		if str(_mob_types_by_instance.get(mob_id, "")) != target_type:
			continue
		if float(_mob_states[mob_id].get("health", 0.0)) <= 0.0:
			continue
		if _demo_killed_mob_ids.has(mob_id):
			# The mob came back after the respawn, so it is a target again.
			fallback = mob_id
			continue
		return mob_id
	return fallback


## Writes a line of the demo into the log of the client.
func _demo_log_line(text: String) -> void:
	print("DEMO %s" % text)
	_set_status_message(text)
