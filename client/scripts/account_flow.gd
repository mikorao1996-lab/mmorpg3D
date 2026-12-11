class_name AccountFlow
extends Node

## The flow of the login of a player.
##
## The flow connects the screen of the login, the screen of the choice of a
## character, and the connection to the server. The screens ask the flow, the
## flow asks the server, and the answer of the server goes back to the
## screen.
##
## The flow never decides the outcome of a login: the server owns the
## password, the characters, and the progress of the game. The client only
## shows what the server answered and keeps the secret of the character of
## the player, so he can come back to it without typing the password again.

signal world_entry_ready(character_id: String, character_name: String)
## The player changed the language of the interface.
##
## The signal tells the client that the texts of the world must be read again
## in the new language, so every part of the interface speaks the same
## language as the screen of the login.
signal locale_changed(locale: String)

var _client_net = null
var _login_screen = null
var _select_screen = null
var _identity: RefCounted = null
## The name of every zone of the world, by its identifier.
var _zone_names: Dictionary = {}
var _online: bool = false
var _world_entered: bool = false
var _pending_login: String = ""
var _pending_password: String = ""
var _pending_register: bool = false


## Connects the flow with the screens and with the connection.
func setup(
	client_net,
	login_screen,
	select_screen,
	identity: RefCounted,
	zone_names: Dictionary = {},
) -> void:
	_client_net = client_net
	_login_screen = login_screen
	_select_screen = select_screen
	_identity = identity
	_zone_names = zone_names.duplicate(true)
	if _select_screen != null and _select_screen.has_method("setup"):
		_select_screen.call("setup", _zone_names)
	if _client_net == null:
		return
	_client_net.channel_ready.connect(_on_channel_ready)
	_client_net.account_register_result.connect(_on_account_register_result)
	_client_net.account_login_result.connect(_on_account_login_result)
	_client_net.character_select_result.connect(_on_character_select_result)
	_client_net.character_create_result.connect(_on_character_create_result)
	_client_net.disconnected.connect(_on_disconnected)
	if _login_screen != null:
		_login_screen.login_requested.connect(_on_login_requested)
		_login_screen.register_requested.connect(_on_register_requested)
		_login_screen.resume_requested.connect(_on_resume_requested)
		_login_screen.language_changed.connect(_on_language_changed)
	if _select_screen != null:
		_select_screen.character_selected.connect(_on_character_selected)
		_select_screen.character_create_requested.connect(
			_on_character_create_requested
		)
		_select_screen.logout_requested.connect(_on_logout_requested)


## Starts the flow and connects to the server.
##
## The client opens the protected channel of the connection itself, so the
## password of the player travels inside it.
func start(address: String, port: int) -> void:
	if _client_net == null:
		return
	_client_net.set("auto_hello", false)
	_show_login_screen()
	_set_online(false)
	_refresh_resume_character()
	if _login_screen != null and _login_screen.has_method("focus_login"):
		_login_screen.call("focus_login")
	var connect_error: Error = _client_net.call(
		"connect_to_server",
		address,
		port,
	)
	if connect_error != OK:
		_online = false
		_set_status(tr("account_status_offline"))
		_set_error(tr("account_error_server_unavailable"))


## Shows the character the client can come back to.
##
## The client keeps the secret of the last character on the disk, so the
## screen of the login can offer the player to come back to it without the
## password of the account.
func _refresh_resume_character() -> void:
	if _login_screen == null or not _login_screen.has_method("set_resume_character"):
		return
	var character_name: String = ""
	if _identity != null and bool(_identity.call("has_saved_character")):
		character_name = str(_identity.get("character_name"))
	_login_screen.call("set_resume_character", character_name)


## Shows the screen of the login and hides the screen of the characters.
func _show_login_screen() -> void:
	if _login_screen != null:
		_login_screen.visible = true
	if _select_screen != null:
		_select_screen.visible = false


## Shows the screen of the choice of a character.
func _show_select_screen(characters: Array) -> void:
	if _login_screen != null:
		_login_screen.visible = false
	if _select_screen != null:
		_select_screen.visible = true
		_select_screen.call("set_characters", characters)


## Hides the screens of the account.
func _hide_account_screens() -> void:
	if _login_screen != null:
		_login_screen.visible = false
	if _select_screen != null:
		_select_screen.visible = false


## The protected channel of the connection is open.
func _on_channel_ready() -> void:
	_online = true
	_set_status(tr("account_status_connected"))
	_set_error("")
	_set_online(true)


## The player asked to log in.
func _on_login_requested(login: String, password: String) -> void:
	if not _online:
		_set_error(tr("account_error_server_unavailable"))
		return
	var validation_error: String = _validate_login(login, password)
	if not validation_error.is_empty():
		_set_error(validation_error)
		return
	_pending_login = login.strip_edges()
	_pending_password = password
	_pending_register = false
	_set_busy(true)
	_set_error("")
	_client_net.call("request_account_login", _pending_login, _pending_password)


## The player asked to register an account.
func _on_register_requested(login: String, password: String) -> void:
	if not _online:
		_set_error(tr("account_error_server_unavailable"))
		return
	var validation_error: String = _validate_login(login, password)
	if not validation_error.is_empty():
		_set_error(validation_error)
		return
	if password.length() < 4:
		_set_error(tr("account_error_password_too_short"))
		return
	_pending_login = login.strip_edges()
	_pending_password = password
	_pending_register = true
	_set_busy(true)
	_set_error("")
	_client_net.call("request_account_register", _pending_login, _pending_password)


## The player asked to come back to the character of the last session.
func _on_resume_requested() -> void:
	if not _online:
		_set_error(tr("account_error_server_unavailable"))
		return
	if _identity == null or not bool(_identity.call("has_saved_character")):
		_set_error(tr("account_error_no_saved_character"))
		return
	var character_id: String = str(_identity.get("character_id"))
	var character_token: String = str(_identity.get("character_token"))
	_set_busy(true)
	_set_error("")
	_client_net.call("request_character_select", character_id, character_token)


## The server answered a registration.
func _on_account_register_result(
	accepted: bool,
	reason: String,
	login: String,
) -> void:
	if not accepted:
		_set_busy(false)
		_set_error(_reason_text(reason))
		return
	_set_status(tr("account_status_registered"))
	# The account exists now, so the client logs in with it right away.
	_client_net.call("request_account_login", _pending_login, _pending_password)


## The server answered a login.
func _on_account_login_result(
	accepted: bool,
	reason: String,
	login: String,
	characters: Array,
) -> void:
	_set_busy(false)
	if not accepted:
		_show_login_screen()
		_set_error(_reason_text(reason))
		return
	if _identity != null:
		_identity.call("set_account_login", login)
	_show_select_screen(characters)


## The player picked a character.
func _on_character_selected(character_id: String) -> void:
	if not _online:
		return
	var character_token: String = ""
	if _identity != null:
		character_token = str(_identity.call("token_for", character_id))
	_set_busy(true)
	_set_error("")
	_client_net.call("request_character_select", character_id, character_token)


## The player asked to create a character.
func _on_character_create_requested(character_name: String) -> void:
	if not _online:
		return
	if character_name.strip_edges().is_empty():
		_set_error(tr("account_error_invalid_character_name"))
		return
	_set_busy(true)
	_set_error("")
	_client_net.call("request_character_create", character_name)


## The server answered the choice of a character.
func _on_character_select_result(
	accepted: bool,
	reason: String,
	character_id: String,
	character_token: String,
	character_name: String,
) -> void:
	_set_busy(false)
	if not accepted:
		_set_error(_reason_text(reason))
		return
	_enter_world(character_id, character_token, character_name)


## The server answered the creation of a character.
func _on_character_create_result(
	accepted: bool,
	reason: String,
	character_id: String,
	character_token: String,
	character_name: String,
) -> void:
	_set_busy(false)
	if not accepted:
		_set_error(_reason_text(reason))
		return
	_enter_world(character_id, character_token, character_name)


## The player left the account.
func _on_logout_requested() -> void:
	_pending_login = ""
	_pending_password = ""
	_show_login_screen()
	_set_status(tr("account_status_connected"))
	_set_error("")


## The connection to the server is gone.
func _on_disconnected() -> void:
	_online = false
	if _world_entered:
		return
	_show_login_screen()
	_set_busy(false)
	_set_online(false)
	_set_status(tr("account_status_offline"))
	_set_error(tr("account_error_server_unavailable"))


## The player changed the language of the interface.
##
## The flow sets the language of the client and reads the texts of the screens
## of the account again. The rest of the interface is told about the change
## with the signal, so the world follows the language of the screen of the
## login as well.
func _on_language_changed(locale: String) -> void:
	TranslationServer.set_locale(locale)
	if _login_screen != null and _login_screen.has_method("refresh_texts"):
		_login_screen.call("refresh_texts")
	if _select_screen != null and _select_screen.has_method("refresh_texts"):
		_select_screen.call("refresh_texts")
	locale_changed.emit(locale)


## Keeps the character of the player and opens the world with it.
func _enter_world(
	character_id: String,
	character_token: String,
	character_name: String,
) -> void:
	if _identity != null:
		_identity.call(
			"store_character",
			character_id,
			character_token,
			character_name,
		)
	_hide_account_screens()
	_world_entered = true
	world_entry_ready.emit(character_id, character_name)


## Checks the name of the login and the password that the player typed.
func _validate_login(login: String, password: String) -> String:
	if login.strip_edges().is_empty():
		return tr("account_error_login_empty")
	if password.is_empty():
		return tr("account_error_password_empty")
	return ""


## Returns the text of a reason of a refusal of the server.
##
## A reason the client does not know becomes a general message, so the
## player never reads the name of a reason of the protocol.
func _reason_text(reason: String) -> String:
	if reason.is_empty():
		return ""
	var key: String = "account_error_" + reason
	var text: String = tr(key)
	if text == key:
		return tr("account_error_unknown")
	return text


## Shows the state of the connection in the status line of the screen.
func _set_status(text: String) -> void:
	if _login_screen != null and _login_screen.has_method("set_status"):
		_login_screen.call("set_status", text)


## Shows the reason of a refusal in the error line of the screen.
func _set_error(text: String) -> void:
	if _select_screen != null and _select_screen.visible:
		if _select_screen.has_method("set_error"):
			_select_screen.call("set_error", text)
		return
	if _login_screen != null and _login_screen.has_method("set_error"):
		_login_screen.call("set_error", text)


## Shows the state of the connection to the screen of the login.
func _set_online(online: bool) -> void:
	if _login_screen != null and _login_screen.has_method("set_online"):
		_login_screen.call("set_online", online)


## Turns the buttons of the screens off while the server works.
func _set_busy(busy: bool) -> void:
	if _login_screen != null and _login_screen.has_method("set_busy"):
		_login_screen.call("set_busy", busy)
