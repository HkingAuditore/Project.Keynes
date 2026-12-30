extends DossierChart

## 阶层生活水平 7 档阶梯尺：直观展示「赤贫 → 奢华」当前所处档位与人均存款缓冲。

const TIER_NAMES: Array[String] = [
	"赤贫", "挣扎", "贫困", "温饱", "小康", "富裕", "奢华"
]
const HEIGHT := 52.0

var _level := -1
var _wealth_text := "—"
var _sat_text := "—"
var _reason_text := ""


func _init() -> void:
	super()
	custom_minimum_size = Vector2(200.0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func set_living_state(level: int, wealth_text: String, sat_text: String = "",
		reason_text: String = "") -> void:
	_level = clampi(level, -1, 6)
	_wealth_text = wealth_text
	_sat_text = sat_text
	_reason_text = reason_text
	var tier_label := TIER_NAMES[_level] if _level >= 0 and _level < TIER_NAMES.size() else "待评估"
	var tip_lines := PackedStringArray([
		"%s（第 %d / 7 档）" % [tier_label, maxi(0, _level + 1)],
	])
	if not _reason_text.is_empty():
		tip_lines.append(_reason_text)
	tip_lines.append("人均存款 %s（仅计入储蓄，不直接提升生活水平档位）" % _wealth_text)
	tooltip_text = "\n".join(tip_lines)
	_start_animation()


static func _tier_color(index: int) -> Color:
	if index <= 1:
		return UITokens.DOSSIER_OXBLOOD
	if index == 2:
		return UITokens.DOSSIER_BRASS
	if index <= 4:
		return UITokens.DOSSIER_VERDIGRIS
	return UITokens.DOSSIER_BRASS


func _draw() -> void:
	var w := size.x
	if w <= 1.0:
		return
	var tier_label := TIER_NAMES[_level] if _level >= 0 and _level < TIER_NAMES.size() else "待评估"
	var right_raw := "人均存款 %s" % _wealth_text
	var right_budget := maxf(48.0, w * 0.48)
	var right_text := _fit_text(right_raw, 12, right_budget, "sans_strong")
	var right_w := _text_width(right_text, 12, "sans_strong")
	var left_budget := maxf(40.0, w - right_w - 10.0)
	var left_text := _fit_text("生活水平阶梯 · %s" % tier_label, 12, left_budget, "sans_strong")
	_text(Vector2(0.0, 13.0), left_text, 12,
		UITokens.DOSSIER_INK_SOFT, "sans_strong")
	_text(Vector2(w - right_w, 13.0), right_text, 12,
		UITokens.DOSSIER_INK, "sans_strong", HORIZONTAL_ALIGNMENT_LEFT, -1.0)

	var count := TIER_NAMES.size()
	var gap := 3.0
	var seg_w := maxf(0.0, (w - gap * float(count - 1)) / float(count))
	var top := 20.0
	var seg_h := 26.0
	var label_size := 11 if seg_w >= 28.0 else 10
	for i in range(count):
		var x := float(i) * (seg_w + gap)
		var rect := Rect2(Vector2(x, top), Vector2(seg_w, seg_h))
		var is_active := i == _level
		var is_passed := _level >= 0 and i < _level
		var accent := _tier_color(i)
		if is_active:
			_rounded_bar(rect, accent, 3.0)
			draw_line(Vector2(rect.position.x + 2.0, rect.position.y + 1.0),
				Vector2(rect.end.x - 2.0, rect.position.y + 1.0),
				UITokens.DOSSIER_PAPER, 1.5)
		elif is_passed:
			_rounded_bar(rect, Color(accent, 0.20 * _grow), 3.0)
			draw_rect(rect, Color(accent, 0.45), false, 1.0)
		else:
			_rounded_bar(rect, UITokens.DOSSIER_TRACK, 3.0)
			draw_rect(rect, UITokens.DOSSIER_RULE, false, 1.0)
		var text_color := UITokens.DOSSIER_PAPER if is_active \
			else (UITokens.DOSSIER_INK if is_passed else UITokens.DOSSIER_INK_MUTED)
		var font_kind := "sans_strong" if is_active else "sans"
		var label := _fit_text(TIER_NAMES[i], label_size, maxf(0.0, seg_w - 2.0), font_kind)
		var tw := _text_width(label, label_size, font_kind)
		_text(Vector2(x + maxf(1.0, (seg_w - tw) * 0.5), top + 17.0),
			label, label_size, text_color, font_kind)
