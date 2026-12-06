extends DossierChart

## Compact 5-step family prestige progression strip (Ⅰ → Ⅱ → Ⅲ → Ⅳ → Ⅴ)
## showing current rank, promotion target, and consecutive review progress.

const ROMAN := ["Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ"]

var _level := 0
var _target := 1
var _score_pct := 0.0
var _review_streak := 0
var _review_required := 2


func _init() -> void:
	super()
	custom_minimum_size = Vector2(200.0, 56.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_progress(level: int, score_pct: float, target: int = -1,
		review_streak: int = 0, review_required: int = 2) -> void:
	_level = clampi(level, 0, 5)
	_score_pct = clampf(score_pct, 0.0, 100.0)
	_target = clampi(target if target > 0 else mini(5, _level + 1), 1, 5)
	_review_streak = maxi(0, review_streak)
	_review_required = maxi(1, review_required)
	tooltip_text = "当前威望：%s（综合得分 %.1f%%）\n下一晋级目标：威望 %s · 连续复核 %d/%d" % [
		"未定" if _level <= 0 else ROMAN[_level - 1],
		_score_pct,
		ROMAN[_target - 1],
		_review_streak,
		_review_required,
	]
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 100.0 or h < 36.0:
		return
	var pad_x := 22.0
	var cy := 20.0
	var r := 13.0
	var span := maxf(1.0, w - pad_x * 2.0)
	var step := span / 4.0

	# Track line behind the five prestige nodes.
	var track_start := Vector2(pad_x, cy)
	var track_end := Vector2(pad_x + span, cy)
	draw_line(track_start, track_end, UITokens.DOSSIER_TRACK, 3.0, true)
	if _level > 0:
		var filled_x := pad_x + step * float(clampi(_level - 1, 0, 4))
		draw_line(track_start, Vector2(filled_x, cy), UITokens.DOSSIER_BRASS, 3.0, true)
	# Partial progress toward the next tier.
	if _level < 5:
		var seg_start_x := pad_x + step * float(maxi(0, _level - 1))
		var seg_end_x := pad_x + step * float(mini(4, _level))
		var frac := clampf(float(_review_streak) / float(_review_required), 0.0, 1.0)
		if frac > 0.01:
			draw_line(Vector2(seg_start_x, cy),
				Vector2(lerpf(seg_start_x, seg_end_x, frac), cy),
				Color(UITokens.DOSSIER_OXBLOOD, 0.72), 3.0, true)

	for i in range(5):
		var tier := i + 1
		var cx := pad_x + step * float(i)
		var center := Vector2(cx, cy)
		var is_current := tier == _level
		var is_reached := tier < _level
		var is_next := tier == _target and _level < 5
		var fill := UITokens.DOSSIER_OXBLOOD if is_current \
			else (UITokens.DOSSIER_BRASS if is_reached else UITokens.DOSSIER_PAPER)
		var ring_col := UITokens.DOSSIER_OXBLOOD if (is_current or is_next) \
			else (UITokens.DOSSIER_BRASS if is_reached else UITokens.DOSSIER_RULE)
		if is_current:
			draw_circle(center, r + 3.0, Color(UITokens.DOSSIER_OXBLOOD, 0.18))
		draw_circle(center, r, fill)
		draw_arc(center, r, 0.0, TAU, 32, ring_col, 2.0 if (is_current or is_next) else 1.2, true)
		var txt_col := UITokens.DOSSIER_PAPER if (is_current or is_reached) else UITokens.DOSSIER_INK_MUTED
		var label := String(ROMAN[i])
		var tw := _text_width(label, 12, "sans_strong")
		_text(Vector2(cx - tw * 0.5, cy + 4.5), label, 12, txt_col, "sans_strong")

	# Caption row below nodes: concise promotion status.
	var status_y := h - 5.0
	var left_text := "当前：威望 %s（%.0f%%）" % [
		"未定" if _level <= 0 else ROMAN[_level - 1], _score_pct]
	var left_budget := maxf(48.0, w * 0.46 - 6.0)
	_text(Vector2(4.0, status_y), _fit_text(left_text, 12, left_budget, "sans_strong"),
		12, UITokens.DOSSIER_INK_SOFT, "sans_strong")
	var right_text := "已达最高威望" if _level >= 5 else \
		"晋级 %s · 复核 %d/%d" % [ROMAN[_target - 1], _review_streak, _review_required]
	var right_col := UITokens.DOSSIER_VERDIGRIS if _level >= 5 else UITokens.DOSSIER_OXBLOOD
	_text(Vector2(w * 0.47, status_y), _fit_text(right_text, 12, w * 0.53 - 4.0, "sans_strong"),
		12, right_col, "sans_strong", HORIZONTAL_ALIGNMENT_RIGHT, w * 0.53 - 4.0)
