class_name GameHud
extends CanvasLayer
## Compact GTA-style overlay: cash, health, wanted stars, speed, objective.

var _cash: Label
var _health: Label
var _wanted: Label
var _speed: Label
var _objective: Label
var _prompt: Label
var _banner: Label
var _banner_time: float = 0.0


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_cash = _label(root, Vector2(24, 18), 28, Color("f4d35e"))
	_health = _label(root, Vector2(24, 52), 20, Color("f1f5f9"))
	_wanted = _label(root, Vector2(24, 78), 26, Color("f8fafc"))
	_wanted.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_wanted.offset_left = -280
	_wanted.offset_right = -24
	_wanted.offset_top = 18
	_wanted.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_speed = _label(root, Vector2(24, 0), 22, Color("e2e8f0"))
	_speed.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_speed.offset_top = -86
	_speed.offset_bottom = -58

	_objective = _label(root, Vector2(24, 0), 20, Color("dbeafe"))
	_objective.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_objective.offset_top = -54
	_objective.offset_bottom = -28
	_objective.offset_right = 720

	_prompt = _label(root, Vector2(0, 0), 20, Color("f8fafc"))
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.offset_left = -220
	_prompt.offset_right = 220
	_prompt.offset_top = -120
	_prompt.offset_bottom = -92
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_banner = _label(root, Vector2(0, 0), 30, Color("fff7ed"))
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -280
	_banner.offset_right = 280
	_banner.offset_top = 28
	_banner.offset_bottom = 68
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func flash(text: String) -> void:
	_banner.text = text
	_banner_time = 2.4


func refresh(cash: int, health: float, wanted: int, speed_kmh: float, driving: bool, objective: String, prompt: String) -> void:
	_cash.text = "$%d" % cash
	_health.text = "HEALTH  %d" % int(round(health))
	var stars := ""
	for i: int in 5:
		stars += "★" if i < wanted else "☆"
	_wanted.text = stars
	_wanted.modulate = Color("f87171") if wanted > 0 else Color("94a3b8")
	_speed.text = ("%d km/h" % int(round(speed_kmh))) if driving else ""
	_objective.text = objective
	_prompt.text = prompt


func _process(delta: float) -> void:
	if _banner_time > 0.0:
		_banner_time -= delta
		_banner.modulate.a = clampf(_banner_time, 0.0, 1.0)
	else:
		_banner.text = ""


func _label(parent: Control, pos: Vector2, size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 6)
	parent.add_child(label)
	return label
