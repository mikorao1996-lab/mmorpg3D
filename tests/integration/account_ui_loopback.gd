extends Node

## Loopback check of the screens of the login and of the choice of a
## character.
##
## The scenario drives the real client scene: the screen of the login
## appears when the client starts, a wrong password shows a message the
## player can read, the registration opens the screen of the characters, and
## the new character brings the player into the world. The client that comes
## back after the world offers the character of the last session and enters
## the world with it without the password.

const ServerListenerType: GDScript = preload("res://server/net/server_listener.gd")
const ServerWorldType: GDScript = preload("res://server/world/server_world.gd")
const SimulationConfigType: GDScript = preload("res://shared/data/simulation_config.gd")
const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")
const CharacterSessionServiceType: GDScript = preload(
	"res://server/systems/character_session_service.gd"
)
const AccountSessionServiceType: GDScript = preload(
	"res://server/systems/account_session_service.gd"
)
const InMemoryRepositoryType: GDScript = preload(
	"res://tests/support/in_memory_character_repository.gd"
)
const MemoryAccountRepositoryType: GDScript = preload(
	"res://server/db/memory_account_repository.gd"
)
const MemoryLoginAccountRepositoryType: GDScript = preload(
	"res://server/db/memory_login_account_repository.gd"
)
const LocaleServiceType: GDScript = preload("res://client/scripts/locale_service.gd")

const PORT: int = 7803
const LOGIN: String = "the_player"
const PASSWORD: String = "the-password-of-the-player"
const WRONG_PASSWORD: String = "another-password"
const CHARACTER_NAME: String = "Hero"
const TIMEOUT_SECONDS: float = 60.0
const IDENTITY_PATH: String = "user://account_ui_loopback_identity.json"

var _listener: RefCounted
var _world: RefCounted
var _character_ids: Dictionary = {}
var _client_scene: Node = null
var _snapshot_count: int = 0


func _ready() -> void:
	_run()


## Drives the server while the scenario waits for the network.
func _process(_delta: float) -> void:
	if _listener != null:
		_listener.poll()
	if _world != null and _world.advance(_delta):
		_listener.broadcast_world_snapshots(_world.create_snapshots())


func _run() -> void:
	_cleanup_identity_file()
	var config: Dictionary = SimulationConfigType.load_config()
	var game_data_registry: Dictionary = GameDataRegistryType.load_all()
	if config.is_empty() or game_data_registry.is_empty():
		_fail("The registries of the game are missing")
		return

	_world = ServerWorldType.new(config, game_data_registry)
	var service: RefCounted = CharacterSessionServiceType.new(
		InMemoryRepositoryType.new(),
		str((config["zone_ids"] as Array)[0]),
		str(config.get("player_class_id", "warrior")),
		Vector3.ZERO,
		int(config.get("starting_gold", 100)),
		MemoryAccountRepositoryType.new(),
	)
	var account_service: RefCounted = AccountSessionServiceType.new(
		MemoryLoginAccountRepositoryType.new(),
		service,
	)
	_listener = ServerListenerType.new()
	_listener.set_character_service(service)
	_listener.set_account_service(account_service)
	_listener.player_authorized.connect(_on_player_authorized)
	_listener.player_disconnected.connect(_on_player_disconnected)
	if not _listener.start(PORT):
		_fail("The server of the accounts did not start")
		return

	# The client of the scenario uses its own file of the identity, so the
	# check never touches the identity of the player of the machine.
	OS.set_environment("MMORPG3D_SERVER_PORT", str(PORT))
	OS.set_environment("MMORPG3D_IDENTITY_PATH", IDENTITY_PATH)

	_client_scene = _build_client()
	add_child(_client_scene)
	_watch_snapshots(_client_scene)
	var login_screen: Control = _client_scene.get_node("AccountCanvas/LoginScreen")
	var select_screen: Control = _client_scene.get_node(
		"AccountCanvas/CharacterSelectScreen"
	)

	if not login_screen.visible:
		_fail("The screen of the login did not open")
		return
	if select_screen.visible:
		_fail("The screen of the characters opened before the login")
		return
	if not await _wait_for(
		func() -> bool: return bool(login_screen.call("is_ready_for_request"))
	):
		_fail("The client did not reach the server")
		return

	# The list of the languages shows the language of the interface, and the
	# choice of another language reads the texts of the screen again.
	if not await _check_language_switch(login_screen):
		return

	# The registration opens the screen of the characters.
	login_screen.call("fill_credentials", LOGIN, PASSWORD)
	login_screen.call("submit_register")
	if not await _wait_for(func() -> bool: return select_screen.visible):
		_fail("The screen of the characters did not open")
		return
	if int(select_screen.call("character_count")) != 0:
		_fail("A new account must not have characters yet")
		return

	# The player leaves the account and comes back to the screen of the
	# login.
	select_screen.call("submit_logout")
	if not await _wait_for(func() -> bool: return login_screen.visible):
		_fail("The screen of the login did not open again")
		return

	# A wrong password shows a message the player can read.
	login_screen.call("fill_credentials", LOGIN, WRONG_PASSWORD)
	login_screen.call("submit_login")
	if not await _wait_for(
		func() -> bool: return not str(login_screen.call("error_text")).is_empty()
	):
		_fail("The screen of the login did not show the refusal")
		return
	var error_text: String = str(login_screen.call("error_text"))
	if error_text != tr("account_error_password_mismatch"):
		_fail("The screen showed the wrong message: %s" % error_text)
		return

	# The right password opens the account again.
	login_screen.call("fill_credentials", LOGIN, PASSWORD)
	login_screen.call("submit_login")
	if not await _wait_for(func() -> bool: return select_screen.visible):
		_fail("The screen of the characters did not open after the login")
		return

	# The new character brings the player into the world.
	select_screen.call("submit_create", CHARACTER_NAME)
	if not await _wait_for(func() -> bool: return _snapshot_count > 0):
		_fail("The player did not enter the world")
		return
	if login_screen.visible or select_screen.visible:
		_fail("The screens of the account stayed open in the world")
		return
	if _character_ids.is_empty():
		_fail("The server did not put the player into the world")
		return

	# The client leaves, and a new client comes back with the character of
	# the last session.
	_client_scene.get("_client_net").call("disconnect_from_server")
	_client_scene.queue_free()
	await _wait_seconds(0.5)

	var returning_scene: Node = _build_client()
	add_child(returning_scene)
	_watch_snapshots(returning_scene)
	var returning_login: Control = returning_scene.get_node("AccountCanvas/LoginScreen")
	if not returning_login.visible:
		_fail("The screen of the login did not open again")
		return
	if not await _wait_for(
		func() -> bool: return bool(returning_login.call("is_ready_for_request"))
	):
		_fail("The returning client did not reach the server")
		return
	var resume_button: Button = returning_login.get_node(
		"LoginRoot/LoginPanel/PanelRoot/ResumeButton"
	)
	if not resume_button.visible:
		_fail("The client does not offer the character of the last session")
		return

	_snapshot_count = 0
	returning_login.call("submit_resume")
	if not await _wait_for(func() -> bool: return _snapshot_count > 0):
		_fail("The returning player did not enter the world")
		return
	var returning_select: Control = returning_scene.get_node(
		"AccountCanvas/CharacterSelectScreen"
	)
	if returning_login.visible or returning_select.visible:
		_fail("The screens of the account stayed open in the world")
		return

	returning_scene.get("_client_net").call("disconnect_from_server")
	_cleanup_identity_file()
	print("ACCOUNT_UI_LOOPBACK_OK")
	get_tree().quit(0)


## Checks the list of the languages of the screen of the login.
##
## The list must show the language of the interface, and the choice of another
## language must read the texts of the screen in that language. The language of
## the interface is restored before the scenario goes on.
func _check_language_switch(login_screen: Control) -> bool:
	var option: OptionButton = login_screen.get_node_or_null(
		"LoginRoot/LoginPanel/PanelRoot/LanguageRow/LanguageOption"
	)
	if option == null:
		_fail("The screen of the login has no list of languages")
		return false
	var current_index: int = LocaleServiceType.current_language_index()
	if option.selected != current_index:
		_fail("The list of languages does not show the language of the interface")
		return false
	var title_label: Label = login_screen.get_node_or_null(
		"LoginRoot/LoginPanel/PanelRoot/TitleLabel"
	)
	if title_label == null:
		_fail("The screen of the login has no title")
		return false
	var first_title: String = title_label.text
	if first_title != tr("account_login_title"):
		_fail("The title of the screen is not in the language of the interface")
		return false

	var other_index: int = 0 if current_index != 0 else 1
	login_screen.call("select_language", other_index)
	await get_tree().process_frame
	await get_tree().process_frame
	var other_title: String = title_label.text
	if other_title == first_title:
		_fail("The screen did not change its language")
		return false
	if other_title != tr("account_login_title"):
		_fail("The screen was not read in the chosen language")
		return false
	if option.selected != other_index:
		_fail("The list of languages did not keep the chosen language")
		return false

	login_screen.call("select_language", current_index)
	await get_tree().process_frame
	await get_tree().process_frame
	if title_label.text != first_title:
		_fail("The screen did not come back to the language of the interface")
		return false
	return true


## Builds the client scene of the scenario.
##
## The connection to the network of the client lives in the scene, so the
## scenario watches the snapshots of the world after the scene is in the
## tree.
func _build_client() -> Node:
	return load("res://client/scenes/main.tscn").instantiate()


## Watches the snapshots of the world of a client.
func _watch_snapshots(client_scene: Node) -> void:
	var client_net: Node = client_scene.get("_client_net")
	if client_net == null:
		return
	client_net.world_snapshot.connect(
		func(_snapshot: Dictionary) -> void: _snapshot_count += 1
	)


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
	if _character_ids.has(peer_id):
		_character_ids.erase(peer_id)
	_world.remove_player(peer_id)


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


## Removes the file of the identity of the scenario.
func _cleanup_identity_file() -> void:
	var directory: DirAccess = DirAccess.open("user://")
	if directory != null:
		directory.remove(IDENTITY_PATH.get_file())


func _fail(message: String) -> void:
	push_error("ACCOUNT_UI_LOOPBACK_FAILED: %s" % message)
	get_tree().quit(1)
