extends PanelContainer

## The zone panel.
##
## The panel lists the zones of the world and lets the player travel to one
## of them. The panel never moves the player itself: it asks the server to
## transfer the player, and the server decides whether the transfer is
## allowed.

signal zone_selected(zone_id: String)

var _config: Dictionary = {}
var _current_zone_id: String = ""
var _zone_rows: VBoxContainer = null
var _status_label: Label = null
var _title_label: Label = null


func _ready() -> void:
	_ensure_layout()


## Provides the zones of the world.
func setup(config: Dictionary) -> void:
	_config = config
	_rebuild()


## Shows the zone the player is in.
func set_current_zone(zone_id: String) -> void:
	if zone_id == _current_zone_id:
		return
	_current_zone_id = zone_id
	_rebuild()


## Shows the result of the last travel request.
func set_status(message: String) -> void:
	_ensure_layout()
	_status_label.text = message


## Returns the display name of a zone.
func get_zone_name(zone_id: String) -> String:
	var definition: Dictionary = ZoneContent.get_zone_definition(_config, zone_id)
	var name_key: String = ZoneContent.get_zone_name_key(definition)
	if name_key.is_empty():
		return zone_id
	return tr(name_key)


func _ensure_layout() -> void:
	if _zone_rows != null:
		return
	# The panel floats over the world without a frame of its own, so it never
	# hides the play area.
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var root: VBoxContainer = VBoxContainer.new()
	root.name = "ZoneRoot"
	root.add_theme_constant_override("separation", 2)
	add_child(root)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.text = tr("zone_panel_title")
	_title_label.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	_title_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_title_label.add_theme_constant_override("shadow_offset_x", 1)
	_title_label.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(_title_label)

	_zone_rows = VBoxContainer.new()
	_zone_rows.name = "ZoneRows"
	_zone_rows.add_theme_constant_override("separation", 2)
	root.add_child(_zone_rows)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_status_label.add_theme_constant_override("shadow_offset_x", 1)
	_status_label.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(_status_label)


## Reads the texts of the panel in the language of the player.
##
## The panel is built once, so its texts are read again when the language of
## the interface changes. The list of the zones is built again as well, so the
## names of the zones follow the new language.
func refresh_texts() -> void:
	_ensure_layout()
	_title_label.text = tr("zone_panel_title")
	_rebuild()


## Rebuilds the list of the zones.
func _rebuild() -> void:
	_ensure_layout()
	for child: Node in _zone_rows.get_children():
		_zone_rows.remove_child(child)
		child.queue_free()
	for zone_id: String in ZoneContent.list_zone_ids(_config):
		var zone_name: String = get_zone_name(zone_id)
		var button: Button = Button.new()
		button.name = "ZoneButton_" + zone_id
		button.text = zone_name
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.disabled = zone_id == _current_zone_id
		button.pressed.connect(_on_zone_pressed.bind(zone_id))
		_zone_rows.add_child(button)


func _on_zone_pressed(zone_id: String) -> void:
	zone_selected.emit(zone_id)
