extends PanelContainer

## The log of the quests of the player.
##
## The panel shows the last events of the quests: a quest was taken, the
## progress of a quest grew, a quest is ready to be handed in, and the reward
## of a quest. The log only shows what the server reported, so it never
## changes the state of a quest.

## The most lines the log holds.
const MAX_LINES: int = 6

var _title_label: Label = null
var _rows: VBoxContainer = null


func _ready() -> void:
	_ensure_layout()


## Adds a line to the log.
##
## The oldest line falls off the log when the log is full, so the panel keeps
## its size whatever happened in the world.
func push_message(message: String) -> void:
	_ensure_layout()
	if message.strip_edges().is_empty():
		return
	var label: Label = Label.new()
	label.name = "LogLine"
	label.text = message
	# The text of a line stays inside the panel, so it does not run over the
	# frame of the character.
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size = Vector2(0.0, 0.0)
	label.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0))
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(label)
	while _rows.get_child_count() > MAX_LINES:
		var oldest: Node = _rows.get_child(0)
		_rows.remove_child(oldest)
		oldest.queue_free()


## Reads the texts of the log in the language of the player.
##
## The log is built once, so its title is read again when the language of the
## interface changes. The lines of the log stay as they were written, because
## they report what happened in the world.
func refresh_texts() -> void:
	_ensure_layout()
	_title_label.text = tr("quest_log_title")


## Builds the background of the log.
##
## The background is dark and see-through, so the log keeps its own place over
## the world and the world is still seen through it.
func _build_backdrop() -> StyleBoxFlat:
	var backdrop: StyleBoxFlat = StyleBoxFlat.new()
	backdrop.bg_color = Color(0.05, 0.06, 0.09, 0.68)
	backdrop.border_color = Color(0.55, 0.66, 0.85, 0.45)
	backdrop.set_border_width_all(1)
	backdrop.set_corner_radius_all(6)
	backdrop.content_margin_left = 10.0
	backdrop.content_margin_right = 10.0
	backdrop.content_margin_top = 8.0
	backdrop.content_margin_bottom = 8.0
	return backdrop


## Builds the layout of the log.
func _ensure_layout() -> void:
	if _rows != null:
		return
	# The log stands in a place of its own, so it has a frame of its own: the
	# lines of the log stay readable over the world.
	add_theme_stylebox_override("panel", _build_backdrop())
	clip_contents = true
	var root: VBoxContainer = VBoxContainer.new()
	root.name = "LogRoot"
	root.add_theme_constant_override("separation", 2)
	# The log is a display, so the pointer passes through it and the wheel of
	# the mouse still moves the camera over the log.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.text = tr("quest_log_title")
	_title_label.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	_title_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_title_label.add_theme_constant_override("shadow_offset_x", 1)
	_title_label.add_theme_constant_override("shadow_offset_y", 1)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_title_label)

	_rows = VBoxContainer.new()
	_rows.name = "LogRows"
	_rows.add_theme_constant_override("separation", 2)
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_rows)