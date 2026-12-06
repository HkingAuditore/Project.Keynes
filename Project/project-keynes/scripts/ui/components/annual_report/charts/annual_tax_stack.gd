extends AnnualChartBase
class_name AnnualTaxStack

## 税种构成带：一条 26px 的连续色带，段间留 2px 纸缝。
## 这是数据标记，不是容器——所以没有圆角、没有描边、没有底色轨道。
## 占比小于 2% 的段不标字，避免标签互相压住。

var _parts: Array = []
var _total := 0.0

const SEGMENT_HEIGHT := 26.0


func set_data(parts: Array) -> bool:
	if parts.is_empty():
		return false
	_parts = parts
	_total = 0.0
	for part in parts:
		_total += float(part.get("value", 0.0))
	if _total <= 0.0:
		return false
	custom_minimum_size.y = 108.0
	_start_reveal()
	return true


func _draw() -> void:
	if _parts.is_empty() or _total <= 0.0:
		return
	var w: float = size.x
	var y: float = 34.0
	var ramp := [
		UITokens.CHRONICLE_PENCIL_RED,
		UITokens.CHRONICLE_PENCIL_GOLD,
		UITokens.CHRONICLE_PENCIL_BLUE,
		UITokens.CHRONICLE_PENCIL_GREEN,
		Color(0.47, 0.30, 0.52),
		Color(0.59, 0.43, 0.26),
	]
	var cursor: float = 0.0
	var label_index := 0
	var claimed_above: Array[Vector2] = []
	var claimed_below: Array[Vector2] = []
	for i in _parts.size():
		var part: Dictionary = _parts[i]
		var share: float = float(part.get("value", 0.0)) / _total
		var length: float = w * share
		var drawn: float = length * _grow
		if drawn > 0.4:
			var segment := Rect2(cursor, y, maxf(1.0, drawn - 2.0), SEGMENT_HEIGHT)
			draw_rect(segment, ramp[i % ramp.size()], true)
			var hatch_x := segment.position.x + 4.0
			while hatch_x < segment.end.x - 2.0:
				draw_line(Vector2(hatch_x, segment.position.y + 2.0),
					Vector2(maxf(segment.position.x, hatch_x - 9.0), segment.end.y - 2.0),
					Color(1.0, 0.96, 0.85, 0.22), 1.0, true)
				hatch_x += 10.0
			draw_rect(segment, Color(_ink.r, _ink.g, _ink.b, 0.68), false, 1.7)
		if share >= 0.02 and _grow > 0.75:
			var center: float = cursor + length * 0.5
			var name: String = String(part.get("label", ""))
			var percent := "%.0f%%" % (share * 100.0)
			var text := name + " " + percent
			var width: float = _text_width(text, 14, "label")
			var tx := clampf(center - width * 0.5, 0.0, maxf(0.0, w - width))
			var span := Vector2(tx - 4.0, tx + width + 4.0)
			var prefer_above: bool = label_index % 2 == 0
			var chosen := -1
			for candidate in ([0, 1] if prefer_above else [1, 0]):
				var list := claimed_above if candidate == 0 else claimed_below
				var collides := false
				for used in list:
					if span.y > used.x and span.x < used.y:
						collides = true
						break
				if not collides:
					chosen = candidate
					list.append(span)
					break
			if chosen >= 0:
				var above: bool = chosen == 0
				var label_y: float = y - 12.0 if above else y + SEGMENT_HEIGHT + 24.0
				draw_line(Vector2(center, y + (0.0 if above else SEGMENT_HEIGHT)), Vector2(center, label_y + (6.0 if above else -12.0)), Color(_ink.r, _ink.g, _ink.b, 0.22), 1.0, true)
				_text(Vector2(tx, label_y), text, 14, _muted, "label")
				label_index += 1
		cursor += length
	_caption(Vector2(0.0, 14.0), "税收合计 %s" % UITokens.format_compact_number_cn(_total))
