extends PanelContainer
class_name MilitaryFramePanel

## Unified military cartographic dossier card: warm archival parchment surface
## with a crisp engraved brass ("jade") or war-crimson ("cinnabar") rule and
## subtle corner ticks, replacing the heavy borrowed ideology nine-slice border
## that previously consumed ~24px of space on every edge.

@export_enum("jade", "cinnabar") var edge := "jade":
	set(value):
		edge = value
		queue_redraw()
@export var frame_scale := 0.42:
	set(value):
		frame_scale = maxf(0.1, value)
		_apply_content_margin()
		queue_redraw()
@export var content_margin := Vector4(0, 0, 0, 0):
	set(value):
		content_margin = value
		_apply_content_margin()


func _init() -> void:
	_apply_content_margin()


func _default_content_margin() -> Vector4:
	return Vector4(14.0, 12.0, 14.0, 12.0)


func _apply_content_margin() -> void:
	var margins: Vector4 = content_margin
	if margins == Vector4(0, 0, 0, 0):
		margins = _default_content_margin()
	# Reserve the same safe area at every scale for both the static scene
	# and dynamically added command cards. Explicit padding may enlarge it.
	var inset := ceilf(48.0 * frame_scale)
	margins = Vector4(maxf(inset, margins.x), maxf(inset, margins.y),
		maxf(inset, margins.z), maxf(inset, margins.w))
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = margins.x
	empty.content_margin_top = margins.y
	empty.content_margin_right = margins.z
	empty.content_margin_bottom = margins.w
	add_theme_stylebox_override("panel", empty)


func _draw() -> void:
	if size.x < 8.0 or size.y < 8.0:
		return
	var is_war := edge == "cinnabar"
	var rect := Rect2(Vector2(1.0, 1.0), size - Vector2(2.0, 2.0))
	var bg := Color(0.968, 0.946, 0.896, 0.96) if not is_war else Color(0.975, 0.944, 0.892, 0.97)
	var border := Color(0.54, 0.44, 0.28, 0.82) if not is_war else Color(0.64, 0.24, 0.17, 0.88)
	var inner_rule := Color(border.r, border.g, border.b, 0.26)
	var accent_top := Color(0.66, 0.52, 0.26, 0.90) if not is_war else Color(0.72, 0.22, 0.15, 0.92)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0.10, 0.08, 0.05, 0.10)
	sb.shadow_size = 2
	sb.shadow_offset = Vector2(0.0, 1.5)
	draw_style_box(sb, rect)
	# Top engraved accent stripe + crisp inner cartographic hairline
	draw_line(Vector2(rect.position.x + 4.0, rect.position.y + 1.0),
		Vector2(rect.end.x - 4.0, rect.position.y + 1.0), accent_top, 2.0, true)
	draw_rect(rect.grow(-4.0), inner_rule, false, 1.0)
	# Subtle military map corner ticks
	var tick := 6.0
	var corners := [
		[Vector2(rect.position.x + 3.0, rect.position.y + 3.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0)],
		[Vector2(rect.end.x - 3.0, rect.position.y + 3.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0)],
		[Vector2(rect.position.x + 3.0, rect.end.y - 3.0), Vector2(1.0, 0.0), Vector2(0.0, -1.0)],
		[Vector2(rect.end.x - 3.0, rect.end.y - 3.0), Vector2(-1.0, 0.0), Vector2(0.0, -1.0)],
	]
	for c in corners:
		var p: Vector2 = c[0]
		draw_line(p, p + (c[1] as Vector2) * tick, border, 1.5, true)
		draw_line(p, p + (c[2] as Vector2) * tick, border, 1.5, true)
