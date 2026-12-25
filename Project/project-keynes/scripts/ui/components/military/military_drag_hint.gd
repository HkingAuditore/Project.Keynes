extends Control

## The line and label that follow a dragged corps flag.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _ready_drop := false
var text := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func display(from: Vector2, to: Vector2, words: String, ready_drop: bool) -> void:
	_from = from
	_to = to
	text = words
	_ready_drop = ready_drop
	visible = true
	move_to_front()
	queue_redraw()


func _draw() -> void:
	var tone := Kit.OURS if _ready_drop else Kit.MUTED
	draw_dashed_line(_from, _to, tone, 3.0, 9.0)
	draw_circle(_to, 8.0, tone, false, 3.0, true)
	var font := UITokens.UI_FONT_BOLD
	var extent := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.BODY)
	var box := Rect2(_to + Vector2(18, -44), extent + Vector2(20, 12))
	box.position = box.position.clamp(Vector2(8, 8), (size - box.size - Vector2(8, 8)).max(Vector2(8, 8)))
	draw_rect(box, Kit.PAPER)
	draw_rect(box, tone, false, 2.0)
	draw_string(font, box.position + Vector2(10, 6 + font.get_ascent(Kit.BODY)), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.BODY, Kit.INK)
