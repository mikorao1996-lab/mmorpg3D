extends Control

## The screen of the login of a player.
##
## The screen asks for the name of the login and the password of it, and it
## offers the two ways into the game: a new account and an account that
## exists already. The language of the interface is chosen here as well, so
## a player can read the texts in the language he prefers.
##
## The screen never decides the outcome of a login: it asks the flow of the
## client, and the flow asks the server. The password travels inside the
## protected channel of the connection, so it is not readable on the wire.

signal login_requested(login: String, password: String)
signal register_requested(login: String, password: String)
signal resume_requested()
signal language_changed(locale: String)

const PANEL_WIDTH: float = 420.0
const LocaleServiceType: GDScript = preload("res://client/scripts/locale_service.gd")

var _title_label: Label = null
var _login_caption: Label = null
var _login_edit: LineEdit = null
var _password_caption: Label = null
var _password_edit: LineEdit = null
var _login_button: Button = null
var _register_button: Button = null
var _resume_button: Button = null
var _language_caption: Label = null
var _language_option: OptionButton = null
var _status_label: Label = null
var _error_label: Label = null
## The name of the character the client can come back to.
##
## The name is kept, so the text of the button can be read again in the
## language of the player after the language of the interface changed.
var _resume_character_name: String = ""
var _busy: bool = false
## Reports whether the client reached the server.
##
## The password of the player may only travel inside the protected channel
## of the connection, so the screen asks the server only when the channel
## is open.
var _online: bool = false


func _ready() -> void:
	_build_layout()


## Builds the widget tree of the screen.
##
## The screen builds its own tree, so it also works outside the scene tree,
## for example in a headless test.
func _build_layout() -> void:
	if _title_label != null:
		return
	var center: CenterContainer = CenterContainer.new()
	center.name = "LoginRoot"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "LoginPanel"
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	center.add_child(panel)

	var root: VBoxContainer = VBoxContainer.new()
	root.name = "PanelRoot"
	root.add_theme_constant_override("separation", 6)
	panel.add_child(root)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	_title_label.add_theme_font_size_override("font_size", 18)
	root.add_child(_title_label)

	_login_caption = Label.new()
	_login_caption.name = "LoginCaption"
	root.add_child(_login_caption)

	_login_edit = LineEdit.new()
	_login_edit.name = "LoginEdit"
	_login_edit.max_length = 32
	root.add_child(_login_edit)

	_password_caption = Label.new()
	_password_caption.name = "PasswordCaption"
	root.add_child(_password_caption)

	_password_edit = LineEdit.new()
	_password_edit.name = "PasswordEdit"
	_password_edit.secret = true
	_password_edit.max_length = 128
	root.add_child(_password_edit)

	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.name = "ButtonRow"
	button_row.add_theme_constant_override("separation", 6)
	root.add_child(button_row)

	_login_button = Button.new()
	_login_button.name = "LoginButton"
	_login_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_login_button.pressed.connect(_on_login_pressed)
	button_row.add_child(_login_button)

	_register_button = Button.new()
	_register_button.name = "RegisterButton"
	_register_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_register_button.pressed.connect(_on_register_pressed)
	button_row.add_child(_register_button)

	_resume_button = Button.new()
	_resume_button.name = "ResumeButton"
	_resume_button.visible = false
	_resume_button.pressed.connect(_on_resume_pressed)
	root.add_child(_resume_button)

	var language_row: HBoxContainer = HBoxContainer.new()
	language_row.name = "LanguageRow"
	language_row.add_theme_constant_override("separation", 6)
	root.add_child(language_row)

	_language_caption = Label.new()
	_language_caption.name = "LanguageCaption"
	language_row.add_child(_language_caption)

	_language_option = OptionButton.new()
	_language_option.name = "LanguageOption"
	for language: Dictionary in LocaleServiceType.LANGUAGES:
		_language_option.add_item(str(language["title"]))
	_language_option.item_selected.connect(_on_language_selected)
	language_row.add_child(_language_option)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	root.add_child(_status_label)

	_error_label = Label.new()
	_error_label.name = "ErrorLabel"
	_error_label.add_theme_color_override("font_color", Color(0.92, 0.42, 0.36))
	root.add_child(_error_label)

	refresh_texts()


## Shows the name of the character the client can come back to.
##
## The button is hidden when the client does not know a character, so the
## screen only offers what the machine of the player really has.
func set_resume_character(character_name: String) -> void:
	if _resume_button == null:
		return
	_resume_character_name = character_name
	_resume_button.visible = not character_name.strip_edges().is_empty()
	_refresh_resume_text()


## Shows the state of the connection in the status line.
func set_status(text: String) -> void:
	if _status_label == null:
		return
	_status_label.text = text


## Shows the reason of a refusal in the error line.
func set_error(text: String) -> void:
	if _error_label == null:
		return
	_error_label.text = text


## Turns the buttons of the screen off while the server works.
func set_busy(busy: bool) -> void:
	_busy = busy
	if _login_button == null:
		return
	_login_button.disabled = busy or not _online
	_register_button.disabled = busy or not _online
	_resume_button.disabled = busy or not _online


## Returns the name of the login that the player typed.
func login_name() -> String:
	if _login_edit == null:
		return ""
	return _login_edit.text.strip_edges()


## Returns the password that the player typed.
func account_password() -> String:
	if _password_edit == null:
		return ""
	return _password_edit.text


## Fills the fields of the screen.
##
## The helper keeps a check of the project from reaching into the widgets of
## the screen, and it is the way a test of the interface types a login.
func fill_credentials(login: String, password: String) -> void:
	if _login_edit == null or _password_edit == null:
		return
	_login_edit.text = login
	_password_edit.text = password


## Presses the button of the login.
func submit_login() -> void:
	_on_login_pressed()


## Presses the button of the registration.
func submit_register() -> void:
	_on_register_pressed()


## Presses the button of the return to the last character.
func submit_resume() -> void:
	_on_resume_pressed()


## Returns the message of the last refusal of the server.
func error_text() -> String:
	if _error_label == null:
		return ""
	return _error_label.text


## Returns the state of the connection in the status line.
func status_text() -> String:
	if _status_label == null:
		return ""
	return _status_label.text


## Reports whether the screen can ask the server right now.
func is_ready_for_request() -> bool:
	return _online and not _busy and _login_button != null and not _login_button.disabled


## Shows whether the client reached the server.
func set_online(online: bool) -> void:
	_online = online
	if _login_button == null:
		return
	_login_button.disabled = not online or _busy
	_register_button.disabled = not online or _busy
	_resume_button.disabled = not online or _busy


## Puts the cursor into the field of the login.
func focus_login() -> void:
	if _login_edit == null:
		return
	_login_edit.grab_focus()


## Reads the texts of the screen in the language of the player.
func refresh_texts() -> void:
	if _title_label == null:
		return
	_title_label.text = tr("account_login_title")
	_login_caption.text = tr("account_login_caption")
	_password_caption.text = tr("account_password_caption")
	_login_button.text = tr("account_login_button")
	_register_button.text = tr("account_register_button")
	_language_caption.text = tr("account_language_caption")
	_login_edit.placeholder_text = tr("account_login_placeholder")
	_refresh_resume_text()
	_sync_language_selection()


func _on_login_pressed() -> void:
	if _busy:
		return
	login_requested.emit(login_name(), account_password())


func _on_register_pressed() -> void:
	if _busy:
		return
	register_requested.emit(login_name(), account_password())


func _on_resume_pressed() -> void:
	if _busy:
		return
	resume_requested.emit()


## Selects the language at the given position of the list.
##
## The helper lets a check of the project choose a language the same way a
## player does, so the list of the languages and the text of the screen always
## agree with each other.
func select_language(index: int) -> void:
	if _language_option == null:
		return
	if index < 0 or index >= LocaleServiceType.LANGUAGES.size():
		return
	_language_option.select(index)
	_on_language_selected(index)


## Shows the language of the interface in the list of the languages.
##
## The list follows the language of the screen, so a player never reads a list
## that names one language while the text of the screen is in another one.
func _sync_language_selection() -> void:
	if _language_option == null:
		return
	_language_option.select(LocaleServiceType.current_language_index())


## Reads the text of the button of the return to the last character.
##
## The name of the character comes from the disk of the client, so the text
## is built again in the language of the player.
func _refresh_resume_text() -> void:
	if _resume_button == null:
		return
	if _resume_character_name.strip_edges().is_empty():
		_resume_button.text = ""
		return
	var template: String = tr("account_resume_button")
	if template.contains("%s"):
		_resume_button.text = template % _resume_character_name
		return
	_resume_button.text = "%s %s" % [template, _resume_character_name]


func _on_language_selected(index: int) -> void:
	language_changed.emit(LocaleServiceType.language_code(index))
