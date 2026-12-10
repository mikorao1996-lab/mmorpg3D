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


## Builds the layout of the log.
func _ensure_layout() -> void:
	if _rows != null:
		return
	# The log floats over the world without a frame of its own, so it never
	# hides the play area.
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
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