extends PanelContainer
class_name MilitaryFramePanel

## Shared field sheets: alpha-cut paper, a second edge in shade and ink rules.
## Keep the content inset independent from the texture's transparent margins.
var _paper := MilitaryPaperStyle.leaf()
var _shade := MilitaryPaperStyle.leaf(Color(0.27, 0.15, 0.06, 0.32))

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
	var ink := UITokens.DOSSIER_OXBLOOD if edge == "cinnabar" else UITokens.DOSSIER_UMBER
	var sheet := Rect2(Vector2(-3, -4), size + Vector2(6, 7))
	draw_style_box(_shade, Rect2(sheet.position + Vector2(2, 3), sheet.size))
	draw_style_box(_paper, sheet)
	if size.x < 70 or size.y < 42: return
	# Double pencil stroke; irregular edges must never change with frame time.
	var end := minf(118, size.x * 0.42)
	MilitaryPaperStyle.wobble_line(self, Vector2(18, 13), Vector2(end, 12), Color(ink, 0.72), 1.6, 57)
	MilitaryPaperStyle.wobble_line(self, Vector2(23, 15), Vector2(end + 17, 11), Color(ink, 0.40), 1.0, 19)
