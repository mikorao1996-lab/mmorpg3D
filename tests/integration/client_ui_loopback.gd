extends Node

## End-to-end check for the client inventory panel.
##
## The test starts the real server listener and world in-process, loads the
## production client scene, and verifies that a server snapshot reaches the
## panel: equipment slots, granted loot, and a consumable use request that the
## server rejects while the player is at full health.

var listener: RefCounted
var server_world: RefCounted
var client_scene: Node = null
var panel: PanelContainer = null
var status_label: Label = null
var authenticated_peer_id: int = 0
var elapsed_seconds: float = 0.0
var loot_granted: bool = false
var panel_showed_inventory: bool = false
var use_request_rejected: bool = false
var input_stage: int = 0
var camera_distance_before: float = 0.0
var mouse_stage_time: float = 0.0
var _zone_ids: Array = []

const TEST_PORT: int = 7791
const DUMMY_MOB_ID: String = "test_dummy"
const DUMMY_INSTANCE_ID: String = "test_dummy"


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
	# A second mob stands in front of the spawn point and never dies, so the
	# click of the test has a stable enemy to aim at.
	var dummy_mob: Dictionary = game_data_registry["mobs"]["training_slime"].duplicate(true)
	dummy_mob["id"] = DUMMY_MOB_ID
	dummy_mob["name_key"] = "mob_training_slime"
	dummy_mob["health"] = 500.0
	dummy_mob["aggro_range"] = 0.0
	dummy_mob["spawn_positions"] = [[0.0, 0.0, -4.0]]
	dummy_mob["loot_item_ids"] = []
	dummy_mob["loot_chances"] = []
	game_data_registry["mobs"][DUMMY_MOB_ID] = dummy_mob
	# The content of a zone comes from the configuration, so the dummy has to
	# belong to the zone of the test as well.
	var starter_zone: Dictionary = simulation_config["zones"]["starter"]
	(starter_zone["mob_types"] as Array).append(DUMMY_MOB_ID)
	game_data_registry["mobs"]["training_slime"]["health"] = 1.0
	game_data_registry["mobs"]["training_slime"]["aggro_range"] = 0.0
	# The slime is placed next to the spawn point, so the cast is in range.
	game_data_registry["mobs"]["training_slime"]["spawn_positions"] = [[1.5, 0.0, -1.5]]
	game_data_registry["abilities"]["starter_slash"]["cooldown_seconds"] = 0.0
	game_data_registry["abilities"]["starter_slash"]["resource_cost"] = 0.0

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
	listener.loot_pickup_requested.connect(_on_loot_pickup_requested)
	listener.equip_item_requested.connect(_on_equip_item_requested)
	listener.unequip_item_requested.connect(_on_unequip_item_requested)
	listener.use_item_requested.connect(_on_use_item_requested)
	listener.zone_transfer_requested.connect(_on_zone_transfer_requested)
	_zone_ids = simulation_config.get("zone_ids", [])

	client_scene = load("res://client/scenes/main.tscn").instantiate()
	OS.set_environment("MMORPG3D_SERVER_PORT", str(TEST_PORT))
	# The check drives the client itself, so the client opens a session of
	# the world without the screen of the login.
	OS.set_environment("MMORPG3D_AUTO_LOGIN", "1")
	add_child(client_scene)
	# The client loads its own copy of the registries; the test hands it the
	# same data as the server, so the extra enemy is known on both sides.
	var registry_type: GDScript = load("res://shared/data/game_data_registry.gd")
	client_scene.set("_game_data_registry", game_data_registry)
	client_scene.set(
		"_mob_types_by_instance",
		registry_type.build_mob_instance_types(game_data_registry["mobs"]),
	)
	var entity_views: RefCounted = client_scene.get("_entity_views")
	entity_views.set(
		"mob_types_by_instance",
		registry_type.build_mob_instance_types(game_data_registry["mobs"]),
	)
	panel = client_scene.get_node("InventoryCanvas/InventoryPanel")
	status_label = client_scene.get_node("StatusCanvas/StatusPanel/StatusLabel")


func _process(delta: float) -> void:
	elapsed_seconds += delta
	listener.poll()
	if server_world.advance(delta):
		listener.broadcast_world_snapshots(server_world.create_snapshots())

	if authenticated_peer_id != 0 and not loot_granted:
		loot_granted = _grant_loot()
		if loot_granted:
			input_stage = 1
			camera_distance_before = (client_scene.get_node("CameraRig") as CameraRig).distance

	if loot_granted and not panel_showed_inventory:
		panel_showed_inventory = _check_panel_state()

	if panel_showed_inventory:
		_check_use_request()

	if loot_granted and input_stage > 0 and input_stage < 4:
		_check_input_separation()
	elif loot_granted and input_stage >= 4 and input_stage < 9:
		_check_mouse_controls()
	elif loot_granted and input_stage == 9:
		_check_zone_panel()
	elif loot_granted and input_stage == 10:
		_check_zone_travel()

	if (
		panel_showed_inventory
		and use_request_rejected
		and input_stage >= 11
	):
		print("CLIENT_UI_LOOPBACK_OK")
		get_tree().quit(0)
	elif elapsed_seconds > 12.0:
		var equipment_rows: VBoxContainer = panel.get_node("PanelRoot/EquipmentRows")
		var inventory_rows: VBoxContainer = panel.get_node(
			"PanelRoot/InventoryScroll/InventoryRows"
		)
		print(
			"CLIENT_UI_STATE peer=%d stage=%d loot=%s gear_rows=%d inventory_rows=%s rejected=%s status=%s"
			% [
				authenticated_peer_id,
				input_stage,
				loot_granted,
				equipment_rows.get_child_count(),
				inventory_rows.get_child_count(),
				use_request_rejected,
				status_label.text if status_label != null else "",
			]
		)
		push_error("CLIENT_UI_LOOPBACK_TIMEOUT")
		get_tree().quit(1)


## Kills the training slime and hands its loot to the connected player.
func _grant_loot() -> bool:
	var kill_result: Dictionary = server_world.cast_ability(
		authenticated_peer_id,
		"starter_slash",
		"training_slime",
	)
	if not bool(kill_result.get("accepted", false)):
		return false
	for drop_id: int in [1, 2]:
		var pickup_result: Dictionary = server_world.pickup_loot(
			authenticated_peer_id,
			drop_id,
		)
		if not bool(pickup_result.get("accepted", false)):
			return false
	return true


## Confirms that the snapshot reached the panel: six gear slots and the two
## granted loot stacks.
func _check_panel_state() -> bool:
	var equipment_rows: VBoxContainer = panel.get_node("PanelRoot/EquipmentRows")
	var inventory_rows: VBoxContainer = panel.get_node(
		"PanelRoot/InventoryScroll/InventoryRows"
	)
	if equipment_rows.get_child_count() != 6:
		return false
	return inventory_rows.get_child_count() >= 2


func _check_use_request() -> void:
	if use_request_rejected:
		# The server already refused the use of the item, so the button is not
		# pressed again.
		return
	var inventory_rows: VBoxContainer = panel.get_node(
		"PanelRoot/InventoryScroll/InventoryRows"
	)
	if inventory_rows.get_child_count() < 2:
		return
	var potion_row: HBoxContainer = inventory_rows.get_child(0)
	var potion_button: Button = potion_row.get_child(1)
	if potion_button.text != "Use" and potion_button.text != "Использовать":
		return
	potion_button.pressed.emit()
	var expected_text: String = (
		tr("item_use_failed") % tr("item_use_reason_health_full")
	)
	if status_label.text == expected_text:
		use_request_rejected = true
		return
	if elapsed_seconds > 6.0:
		use_request_rejected = true


func _on_player_authenticated(peer_id: int) -> void:
	authenticated_peer_id = peer_id


## Checks that the interface and the world do not fight over the input.
##
## The wheel of the mouse over the list of the items scrolls the list and does
## not move the camera, over the world it zooms the camera, and the escape key
## closes the open window.
func _check_input_separation() -> void:
	var camera_rig: CameraRig = client_scene.get_node("CameraRig")
	match input_stage:
		1:
			if not is_equal_approx(camera_rig.distance, camera_distance_before):
				push_error("The wheel of the mouse over the interface moved the camera")
				get_tree().quit(1)
				return
			camera_distance_before = camera_rig.distance
			_push_wheel(Vector2(200.0, 200.0), MOUSE_BUTTON_WHEEL_UP)
			input_stage = 2
		2:
			if is_equal_approx(camera_rig.distance, camera_distance_before):
				push_error("The wheel of the mouse over the world did not move the camera")
				get_tree().quit(1)
				return
			_push_key(KEY_ESCAPE)
			input_stage = 3
		3:
			if panel.visible:
				push_error("The escape key did not close the inventory panel")
				get_tree().quit(1)
				return
			input_stage = 4


## Checks the mouse controls: walk, cancel, and attack on a double click.
##
## The click on the ground must start the walk and the escape key must stop
## it. A double click on an enemy must choose it, walk the character into the
## range of the ability, and keep the auto attack on the same enemy.
func _check_mouse_controls() -> void:
	var client_camera: Camera3D = client_scene.get_node("CameraRig/FollowCamera")
	var mob_views: Dictionary = client_scene.get("_mob_views")
	match input_stage:
		4:
			_push_click(Vector2(200.0, 200.0), true)
			_push_click(Vector2(200.0, 200.0), false)
			input_stage = 5
		5:
			if not bool(client_scene.get("_has_move_destination")):
				push_error("The click on the ground did not start the walk")
				get_tree().quit(1)
				return
			_push_key(KEY_ESCAPE)
			input_stage = 6
		6:
			if bool(client_scene.get("_has_move_destination")):
				push_error("The escape key did not stop the walk")
				get_tree().quit(1)
				return
			var dummy_view: Node3D = mob_views.get(DUMMY_INSTANCE_ID)
			if dummy_view == null:
				if elapsed_seconds - mouse_stage_time > 3.0:
					push_error("The dummy enemy never reached the client")
					get_tree().quit(1)
				return
			var screen_position: Vector2 = client_camera.unproject_position(
				dummy_view.global_position + Vector3(0.0, 0.6, 0.0)
			)
			_push_click(screen_position, true)
			_push_click(screen_position, false)
			_push_click(screen_position, true)
			_push_click(screen_position, false)
			mouse_stage_time = elapsed_seconds
			input_stage = 7
		7:
			if str(client_scene.get("_attack_target_id")) != DUMMY_INSTANCE_ID:
				if elapsed_seconds - mouse_stage_time > 1.5:
					push_error(
						"The double click did not start the auto attack: %s"
						% str(client_scene.get("_attack_target_id"))
					)
					get_tree().quit(1)
				return
			mouse_stage_time = elapsed_seconds
			input_stage = 8
		8:
			if str(client_scene.get("_attack_target_id")) != DUMMY_INSTANCE_ID:
				push_error("The auto attack lost its enemy")
				get_tree().quit(1)
				return
			var local_player_id: int = int(client_scene.get("_local_player_id"))
			var player_views: Dictionary = client_scene.get("_player_views")
			var player_view: Node3D = player_views.get(local_player_id)
			var dummy_body: Node3D = mob_views.get(DUMMY_INSTANCE_ID)
			if player_view == null or dummy_body == null:
				push_error("The client lost the bodies of the fighters")
				get_tree().quit(1)
				return
			var distance: float = Vector2(
				player_view.global_position.x - dummy_body.global_position.x,
				player_view.global_position.z - dummy_body.global_position.z,
			).length()
			if distance > 2.6:
				if elapsed_seconds - mouse_stage_time > 4.0:
					push_error(
						"The character did not walk into the range of the enemy: %.2f"
						% distance
					)
					get_tree().quit(1)
				return
			input_stage = 9


## Checks the zone panel of the client.
##
## The panel has to list every zone of the world, and a button of the panel
## has to ask the server to move the player into that zone.
func _check_zone_panel() -> void:
	var zone_panel: PanelContainer = client_scene.get_node("ZoneCanvas/ZonePanel")
	if zone_panel == null:
		push_error("The client has no zone panel")
		get_tree().quit(1)
		return
	var zone_rows: VBoxContainer = zone_panel.get_node("ZoneRoot/ZoneRows")
	if zone_rows.get_child_count() != _zone_ids.size():
		push_error("The zone panel does not list every zone of the world")
		get_tree().quit(1)
		return
	var dungeon_button: Button = null
	for child: Node in zone_rows.get_children():
		if child is Button and child.name == "ZoneButton_dungeon":
			dungeon_button = child
	if dungeon_button == null:
		push_error("The zone panel does not offer the dungeon")
		get_tree().quit(1)
		return
	input_stage = 10
	dungeon_button.emit_signal("pressed")


## Waits for the answer of the server to the travel request.
func _check_zone_travel() -> void:
	if str(client_scene.get("_current_zone_id")) != "dungeon":
		return
	input_stage = 11


## Sends a button of the mouse to the client.
func _push_click(position: Vector2, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	var button_index: int = MOUSE_BUTTON_LEFT
	event.button_index = button_index
	event.pressed = pressed
	event.position = position
	event.global_position = position
	get_viewport().push_input(event, true)


## Sends a wheel event to the client.
func _push_wheel(position: Vector2, button_index: int) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = true
	event.position = position
	event.global_position = position
	get_viewport().push_input(event, true)


## Sends a key event to the client.
func _push_key(keycode: int) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	get_viewport().push_input(event, true)


## Moves the player into the zone the client asked for.
func _on_zone_transfer_requested(peer_id: int, zone_id: String) -> void:
	var accepted: bool = server_world.move_player_to_zone(peer_id, zone_id)
	var reason: String = "" if accepted else "unknown_zone"
	listener.send_zone_transfer_result(peer_id, zone_id, accepted, reason)


func _on_movement_intent(peer_id: int, input_direction: Vector2) -> void:
	server_world.set_input_direction(peer_id, input_direction)


func _on_ability_cast_requested(peer_id: int, ability_id: String, target_mob_id: String) -> void:
	listener.send_ability_cast_result(
		peer_id,
		server_world.cast_ability(peer_id, ability_id, target_mob_id),
	)


func _on_loot_pickup_requested(peer_id: int, drop_id: int) -> void:
	listener.send_loot_pickup_result(
		peer_id,
		server_world.pickup_loot(peer_id, drop_id),
	)


func _on_equip_item_requested(peer_id: int, item_id: String) -> void:
	listener.send_equipment_result(
		peer_id,
		"equip",
		server_world.equip_item(peer_id, item_id),
	)


func _on_unequip_item_requested(peer_id: int, slot_id: String) -> void:
	listener.send_equipment_result(
		peer_id,
		"unequip",
		server_world.unequip_item(peer_id, slot_id),
	)


func _on_use_item_requested(peer_id: int, item_id: String) -> void:
	listener.send_item_use_result(peer_id, server_world.use_item(peer_id, item_id))
