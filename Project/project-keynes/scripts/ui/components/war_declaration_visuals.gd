extends RefCounted

## 宣战长卷的轻量自绘剪纸子组件（国徽圆章、手绘交锋笔触、同标尺领土/兵力对比条）。


class PapercutCrest extends Control:
	var _glyph := "国"
	var _color := Color(0.62, 0.22, 0.16)
	var _is_attacker := false

	func configure(country_name: String, tint: Color, is_attacker: bool) -> void:
		var trimmed := country_name.strip_edges()
		_glyph = trimmed.substr(0, 1) if not trimmed.is_empty() else "国"
		_color = tint if tint.a > 0.05 else Color(0.62, 0.22, 0.16)
		_is_attacker = is_attacker
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.45
		draw_circle(c + Vector2(1.5, 2.5), r + 1.5, Color(0.16, 0.11, 0.07, 0.22))
		draw_circle(c, r + 2.5, Color(0.97, 0.94, 0.87, 1.0))
		draw_circle(c, r - 1.0, _color)
		draw_arc(c, r - 3.5, 0.0, TAU, 36, Color(0.97, 0.94, 0.87, 0.72), 1.4, true)
		var font := UITokens.dossier_font("hand")
		var fsize := mini(24, int(r * 1.35))
		var text_sz := font.get_string_size(_glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
		draw_string(font, c + Vector2(-text_sz.x * 0.5, fsize * 0.34), _glyph,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.98, 0.95, 0.89))


class ClashStroke extends Control:
	var _is_defender := true

	func configure(is_defender: bool) -> void:
		_is_defender = is_defender
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var cy := h * 0.5
		var ink := Color(0.68, 0.19, 0.14, 0.72) if _is_defender else Color(0.58, 0.28, 0.13, 0.68)
		if _is_defender:
			var pts := PackedVector2Array([
				Vector2(6.0, cy),
				Vector2(w * 0.22, cy - 4.0),
				Vector2(w * 0.34, cy + 5.0),
				Vector2(w * 0.50, cy - 2.0),
				Vector2(w * 0.66, cy + 5.0),
				Vector2(w * 0.78, cy - 4.0),
				Vector2(w - 6.0, cy),
			])
			draw_polyline(pts, ink, 2.2, true)
		else:
			draw_line(Vector2(8.0, cy), Vector2(w - 10.0, cy), ink, 2.2, true)
			var tip := PackedVector2Array([
				Vector2(w - 18.0, cy - 6.0),
				Vector2(w - 8.0, cy),
				Vector2(w - 18.0, cy + 6.0),
			])
			draw_polyline(tip, ink, 2.4, true)


class StrengthCompareBar extends Control:
	var _title := ""
	var _left_label := ""
	var _left_text := ""
	var _left_val := 0.0
	var _left_color := Color(0.32, 0.52, 0.42)
	var _right_label := ""
	var _right_text := ""
	var _right_val := 0.0
	var _right_color := Color(0.68, 0.22, 0.18)

	func _init() -> void:
		custom_minimum_size = Vector2(260.0, 42.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func configure(data: Dictionary) -> void:
		var segs: Array = data.get("segments", [])
		if data.is_empty() or segs.size() < 2:
			visible = false
			return
		var s0: Dictionary = segs[0]
		var s1: Dictionary = segs[1]
		_title = String(data.get("title", ""))
		_left_label = String(s0.get("label", ""))
		_left_text = String(s0.get("text", ""))
		_left_val = maxf(0.0, float(s0.get("value", 0.0)))
		_left_color = s0.get("color", UITokens.DOSSIER_VERDIGRIS)
		_right_label = String(s1.get("label", ""))
		_right_text = String(s1.get("text", ""))
		_right_val = maxf(0.0, float(s1.get("value", 0.0)))
		_right_color = s1.get("color", UITokens.DOSSIER_OXBLOOD)
		visible = (_left_val + _right_val) > 0.001
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		if w < 100.0:
			return
		var font := UITokens.dossier_font("sans_strong")
		var num_font := UITokens.dossier_font("numeral")
		draw_string(num_font, Vector2(0.0, 14.0), "%s %s" % [_left_label, _left_text],
			HORIZONTAL_ALIGNMENT_LEFT, w * 0.42, 12, _left_color)
		draw_string(font, Vector2(0.0, 14.0), _title,
			HORIZONTAL_ALIGNMENT_CENTER, w, 12, UITokens.DOSSIER_INK_MUTED)
		draw_string(num_font, Vector2(w * 0.58, 14.0), "%s %s" % [_right_label, _right_text],
			HORIZONTAL_ALIGNMENT_RIGHT, w * 0.42, 12, _right_color)

		var track := Rect2(Vector2(0.0, 22.0), Vector2(w, 10.0))
		draw_rect(track, Color(0.84, 0.78, 0.67, 0.85), true)
		var total := _left_val + _right_val
		if total > 0.001:
			var split := clampf(_left_val / total, 0.04, 0.96)
			var lw := maxf(2.0, w * split - 1.5)
			var rw := maxf(2.0, w - lw - 3.0)
			draw_rect(Rect2(Vector2(0.0, 22.0), Vector2(lw, 10.0)), _left_color, true)
			draw_rect(Rect2(Vector2(lw + 3.0, 22.0), Vector2(rw, 10.0)), _right_color, true)
		draw_line(Vector2(w * 0.5, 20.0), Vector2(w * 0.5, 34.0), Color(0.32, 0.24, 0.18, 0.45), 1.2)
