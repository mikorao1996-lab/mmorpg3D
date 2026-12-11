extends Control

## The screen of the choice of a character.
##
## The screen shows the characters of the account of the player: the name,
## the level, and the zone of every one of them. The player picks a
## character and enters the world, or he creates a new character when the
## account has none.
##
## The list comes from the server, so the client never decides which
## characters belong to the player.

signal character_selected(character_id: String)
signal character_create_requested(character_name: String)
signal logout_requested()

const PANEL_WIDTH: float = 520.0
const ROW_HEIGHT: float = 34.0

var _title_label: Label = null
var _rows: VBoxContainer = null
var _empty_label: Label = null
var _name_caption: Label = null
var _name_edit: LineEdit = null
var _create_button: Button = null
var _logout_button: Button = null
var _error_label: Label = null
## The name of every zone of the world, by its identifier.
var _zone_names: Dictionary = {}
var _characters: Array = []


func _ready() -> void:
	_build_layout()


## Builds the widget tree of the screen.
func _build_layout() -> void:
	if _title_label != null:
		return
	var center: CenterContainer = CenterContainer.new()
	center.name = "SelectRoot"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "SelectPanel"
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

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "CharacterScroll"
	scroll.custom_minimum_size = Vector2(0.0, 220.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	_rows = VBoxContainer.new()
	_rows.name = "CharacterRows"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	scroll.add_child(_rows)

	_empty_label = Label.new()
	_empty_label.name = "EmptyLabel"
	root.add_child(_empty_label)

	_name_caption = Label.new()
	_name_caption.name = "NameCaption"
	root.add_child(_name_caption)

	var create_row: HBoxContainer = HBoxContainer.new()
	create_row.name = "CreateRow"
	create_row.add_theme_constant_override("separation", 6)
	root.add_child(create_row)

	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.max_length = 32
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_row.add_child(_name_edit)

	_create_button = Button.new()
	_create_button.name = "CreateButton"
	_create_button.pressed.connect(_on_create_pressed)
	create_row.add_child(_create_button)

	_logout_button = Button.new()
	_logout_button.name = "LogoutButton"
	_logout_button.pressed.connect(_on_logout_pressed)
	root.add_child(_logout_button)

	_error_label = Label.new()
	_error_label.name = "ErrorLabel"
	_error_label.add_theme_color_override("font_color", Color(0.92, 0.42, 0.36))
	root.add_child(_error_label)

	refresh_texts()


## Provides the names of the zones of the world.
##
## The client reads them from the configuration of the simulation, so the
## screen shows the name of the zone and not its identifier.
func setup(zone_names: Dictionary) -> void:
	_zone_names = zone_names.duplicate(true)
	refresh_texts()


## Shows the characters of the account of the player.
func set_characters(characters: Array) -> void:
	_characters = characters.duplicate(true)
	_render_rows()


## Shows the reason of a refusal in the error line.
func set_error(text: String) -> void:
	if _error_label == null:
		return
	_error_label.text = text


## Presses the button of the creation of a character.
func submit_create(character_name: String) -> void:
	if _name_edit == null:
		return
	_name_edit.text = character_name
	_on_create_pressed()


## Presses the button of the choice of the first character.
func submit_first_character() -> void:
	if _rows == null or _rows.get_child_count() == 0:
		return
	var row: Node = _rows.get_child(0)
	if not row is HBoxContainer:
		return
	var button: Button = (row as HBoxContainer).get_child(
		(row as HBoxContainer).get_child_count() - 1
	) as Button
	if button == null:
		return
	button.pressed.emit()


## Presses the button that leaves the account.
func submit_logout() -> void:
	_on_logout_pressed()


## Returns the number of the characters of the account.
func character_count() -> int:
	return _characters.size()


## Returns the message of the last refusal of the server.
func error_text() -> String:
	if _error_label == null:
		return ""
	return _error_label.text


## Reads the texts of the screen in the language of the player.
func refresh_texts() -> void:
	if _title_label == null:
		return
	_title_label.text = tr("account_select_title")
	_empty_label.text = tr("account_select_empty")
	_name_caption.text = tr("account_select_name_caption")
	_create_button.text = tr("account_select_create_button")
	_logout_button.text = tr("account_select_logout_button")
	_name_edit.placeholder_text = tr("account_select_name_placeholder")
	_render_rows()


## Builds the row of every character of the account.
func _render_rows() -> void:
	if _rows == null:
		return
	for child: Node in _rows.get_children():
		child.queue_free()
	_empty_label.visible = _characters.is_empty()
	for character: Variant in _characters:
		if not character is Dictionary:
			continue
		_rows.add_child(_build_row(character as Dictionary))


## Builds the row of one character.
##
## The row shows the name, the level, and the zone of the character, and
## the button asks the flow to open it.
func _build_row(character: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "CharacterRow"
	row.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	row.add_theme_constant_override("separation", 8)

	var name_label: Label = Label.new()
	name_label.name = "NameLabel"
	name_label.text = str(character.get("character_name", ""))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	row.add_child(name_label)

	var level_label: Label = Label.new()
	level_label.name = "LevelLabel"
	level_label.text = tr("nameplate_level") % int(character.get("level", 1))
	row.add_child(level_label)

	var zone_label: Label = Label.new()
	zone_label.name = "ZoneLabel"
	zone_label.text = tr("account_select_zone") % _zone_name(
		str(character.get("zone_id", ""))
	)
	row.add_child(zone_label)

	var enter_button: Button = Button.new()
	enter_button.name = "EnterButton"
	enter_button.text = tr("account_select_enter_button")
	var character_id: String = str(character.get("character_id", ""))
	enter_button.pressed.connect(
		func() -> void: character_selected.emit(character_id)
	)
	row.add_child(enter_button)
	return row


## Returns the name of a zone in the language of the player.
func _zone_name(zone_id: String) -> String:
	if zone_id.is_empty():
		return "-"
	var name_key: String = str(_zone_names.get(zone_id, ""))
	if name_key.is_empty():
		return zone_id
	return tr(name_key)


func _on_create_pressed() -> void:
	if _name_edit == null:
		return
	character_create_requested.emit(_name_edit.text.strip_edges())


func _on_logout_pressed() -> void:
	logout_requested.emit()
