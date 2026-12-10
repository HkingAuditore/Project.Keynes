class_name GoodChainLegend
extends Control

## 产业链图谱紧凑图例条：用与画布一致的线型与色相绘制 4 项图例，
## 替代纯文字说明，也不使用 Unicode 箭头占位。

const ITEM_GAP := 14.0
const SWATCH_W := 22.0
const LABEL_GAP := 5.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(280.0, 22.0)


func _get_minimum_size() -> Vector2:
	var font := get_theme_default_font()
	var font_size := 12
	var total := 4.0
	for item in _legend_items():
		total += SWATCH_W + LABEL_GAP + font.get_string_size(String(item.label),
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + ITEM_GAP
	return Vector2(total, 22.0)


func _legend_items() -> Array[Dictionary]:
	return [
		{"label": "必需原料", "color": UITokens.DOSSIER_INK, "dashed": false},
		{"label": "增产辅料", "color": UITokens.DOSSIER_SLATE, "dashed": true},
		{"label": "产出流向", "color": UITokens.DOSSIER_VERDIGRIS, "dashed": false},
		{"label": "工艺升级", "color": UITokens.DOSSIER_BRASS, "dashed": true},
	]


func _draw() -> void:
	var font := get_theme_default_font()
	var font_size := 12
	var x := 2.0
	var cy := size.y * 0.5
	var text_y := cy + font.get_ascent(font_size) * 0.36
	for item in _legend_items():
		var col: Color = item.color
		if bool(item.dashed):
			draw_dashed_line(Vector2(x, cy), Vector2(x + SWATCH_W - 4.0, cy), col, 1.8, 4.0)
		else:
			draw_line(Vector2(x, cy), Vector2(x + SWATCH_W - 4.0, cy), col, 2.0, true)
		var tip := Vector2(x + SWATCH_W, cy)
		draw_colored_polygon(PackedVector2Array([
			tip, tip + Vector2(-5.0, -3.2), tip + Vector2(-5.0, 3.2),
		]), col)
		x += SWATCH_W + LABEL_GAP
		var label := String(item.label)
		draw_string(font, Vector2(x, text_y), label, HORIZONTAL_ALIGNMENT_LEFT,
			-1, font_size, UITokens.DOSSIER_INK_MUTED)
		x += font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + ITEM_GAP
