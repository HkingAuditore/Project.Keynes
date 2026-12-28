extends DossierChart
class_name MilitaryVersusChart

## 战线对阵表：
## - 累加型实力指标（兵力 / 攻击 / 防御）用一条共享比例条（左国占多少、右国占多少，一眼读出强弱倍差）。
## - 百分比状态指标（士气 / 补给）用同一起点（0% → 100%）的上下双轨横条，避免中分对向造成的比较困难。
## 两国使用压暗去荧光的纸本颜料色，图例始终显示真实国名。

const LABEL_WIDTH := 46.0
const VALUE_WIDTH := 64.0
const ROW_HEIGHT := 34.0
const HEADER_HEIGHT := 26.0
const SHARE_BAR_HEIGHT := 14.0
const METER_BAR_HEIGHT := 5.0
const METER_GAP := 3.0

var _rows: Array = []
var _own_color := UITokens.DOSSIER_VERDIGRIS
var _enemy_color := UITokens.DOSSIER_OXBLOOD
var _own_label := ""
var _enemy_label := ""


func _init() -> void:
	super()
	custom_minimum_size = Vector2(240.0, 140.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func set_rows(rows: Array, own_color: Color, enemy_color: Color,
		own_label: String = "我方", enemy_label: String = "敌方") -> void:
	_rows = rows
	_own_color = _soften_pigment(own_color)
	_enemy_color = _soften_pigment(enemy_color)
	_own_label = own_label
	_enemy_label = enemy_label
	custom_minimum_size.y = HEADER_HEIGHT + ROW_HEIGHT * float(maxi(rows.size(), 1)) + 4.0
	_start_animation()


func row_count() -> int:
	return _rows.size()


static func _soften_pigment(color: Color) -> Color:
	# 把高亮/荧光国色收束到羊皮纸上耐看、彼此区分清晰的墨水颜料区间。
	var s := minf(color.s, 0.56)
	var v := clampf(color.v, 0.34, 0.62)
	return Color.from_hsv(color.h, s, v, 1.0)


func _row_mode(row: Dictionary) -> String:
	if row.has("mode"):
		return String(row.get("mode", "share"))
	var own_text := String(row.get("own_text", ""))
	var enemy_text := String(row.get("enemy_text", ""))
	if own_text.ends_with("%") or enemy_text.ends_with("%"):
		return "meter"
	return "share"


func _draw() -> void:
	if size.x <= 1.0:
		return
	var label_w := LABEL_WIDTH
	var value_w := clampf(size.x * 0.16, 48.0, VALUE_WIDTH)
	var bar_left := label_w + value_w
	var bar_right := maxf(bar_left + 32.0, size.x - value_w)
	var bar_w := bar_right - bar_left
	var border_col := Color(UITokens.DOSSIER_RULE, 0.28)
	var track_col := Color(UITokens.DOSSIER_TRACK, 0.42)
	var cream_ink := Color(0.98, 0.96, 0.91, 0.96)

	# 顶部图例：色块 + 完整国名，左右留足宽度避免截断。
	var swatch_y := 5.0
	var header_base := 16.0
	var name_room := maxf(64.0, (size.x - label_w) * 0.46)
	var name_text_room := maxf(24.0, name_room - 18.0)
	draw_rect(Rect2(bar_left - value_w + 6.0, swatch_y, 10.0, 10.0), _own_color, true)
	_text(Vector2(bar_left - value_w + 21.0, header_base),
		_fit_text(_own_label, 12, name_text_room, "sans_strong"),
		12, _own_color, "sans_strong", HORIZONTAL_ALIGNMENT_LEFT, name_text_room)

	var enemy_name_fit := _fit_text(_enemy_label, 12, name_text_room, "sans_strong")
	draw_rect(Rect2(size.x - 10.0, swatch_y, 10.0, 10.0), _enemy_color, true)
	_text(Vector2(size.x - 15.0 - name_text_room, header_base),
		enemy_name_fit, 12, _enemy_color, "sans_strong",
		HORIZONTAL_ALIGNMENT_RIGHT, name_text_room)

	draw_line(Vector2(0.0, HEADER_HEIGHT - 2.0), Vector2(size.x, HEADER_HEIGHT - 2.0),
		Color(UITokens.DOSSIER_RULE, 0.35), 1.0)

	for i in _rows.size():
		var row: Dictionary = _rows[i]
		var top := HEADER_HEIGHT + ROW_HEIGHT * float(i)
		var center_y := top + ROW_HEIGHT * 0.5
		var baseline := center_y + 5.0
		var local := clampf((_grow - float(i) * 0.08) / 0.65, 0.0, 1.0)
		var mode := _row_mode(row)

		_text(Vector2(0.0, baseline), String(row.get("label", "")), 13,
			UITokens.DOSSIER_INK_MUTED)

		var own_text := String(row.get("own_text", "—"))
		var enemy_text := String(row.get("enemy_text", "—"))
		_text(Vector2(label_w, baseline), _fit_text(own_text, 14, value_w - 8.0, "numeral"),
			14, _own_color, "numeral", HORIZONTAL_ALIGNMENT_RIGHT, value_w - 8.0)
		_text(Vector2(bar_right + 8.0, baseline), _fit_text(enemy_text, 14, value_w - 8.0, "numeral"),
			14, _enemy_color, "numeral")

		var own := maxf(0.0, float(row.get("own_value", 0.0)))
		var enemy := maxf(0.0, float(row.get("enemy_value", 0.0)))

		if mode == "meter":
			var top_y := center_y - METER_BAR_HEIGHT - METER_GAP * 0.5
			var bot_y := center_y + METER_GAP * 0.5
			draw_rect(Rect2(bar_left, top_y, bar_w, METER_BAR_HEIGHT), track_col, true)
			draw_rect(Rect2(bar_left, bot_y, bar_w, METER_BAR_HEIGHT), track_col, true)
			var own_ratio := clampf(own, 0.0, 1.0) * local
			var enemy_ratio := clampf(enemy, 0.0, 1.0) * local
			if own_ratio > 0.002:
				draw_rect(Rect2(bar_left, top_y, bar_w * own_ratio, METER_BAR_HEIGHT),
					Color(_own_color.r, _own_color.g, _own_color.b, 0.90), true)
			if enemy_ratio > 0.002:
				draw_rect(Rect2(bar_left, bot_y, bar_w * enemy_ratio, METER_BAR_HEIGHT),
					Color(_enemy_color.r, _enemy_color.g, _enemy_color.b, 0.90), true)
			# 0% / 50% / 100% 标尺刻度
			for tick in [0.0, 0.5, 1.0]:
				var tx := bar_left + bar_w * float(tick)
				draw_line(Vector2(tx, top_y - 1.5), Vector2(tx, bot_y + METER_BAR_HEIGHT + 1.5),
					Color(UITokens.DOSSIER_RULE, 0.25), 1.0)
		else:
			var bar_y := center_y - SHARE_BAR_HEIGHT * 0.5
			var track := Rect2(bar_left, bar_y, bar_w, SHARE_BAR_HEIGHT)
			draw_rect(track, track_col, true)
			var total := own + enemy
			if total > 1e-9:
				var share := own / total
				var target_cut := bar_w * share
				var own_w := target_cut * local
				var enemy_w := (bar_w - target_cut) * local
				var gap := 1.5 if own_w > 3.0 and enemy_w > 3.0 else 0.0
				if own_w > 0.5:
					draw_rect(Rect2(bar_left, bar_y, maxf(0.0, own_w - gap * 0.5), SHARE_BAR_HEIGHT),
						Color(_own_color.r, _own_color.g, _own_color.b, 0.90), true)
				if enemy_w > 0.5:
					draw_rect(Rect2(bar_right - maxf(0.0, enemy_w - gap * 0.5), bar_y,
						maxf(0.0, enemy_w - gap * 0.5), SHARE_BAR_HEIGHT),
						Color(_enemy_color.r, _enemy_color.g, _enemy_color.b, 0.90), true)
				if local > 0.75:
					var own_pct := roundi(share * 100.0)
					var enemy_pct := 100 - own_pct
					if own_w >= 34.0:
						_text(Vector2(bar_left + 4.0, bar_y + SHARE_BAR_HEIGHT - 3.0),
							"%d%%" % own_pct, 10, cream_ink, "sans_strong",
							HORIZONTAL_ALIGNMENT_LEFT, own_w - 8.0)
					if enemy_w >= 34.0:
						_text(Vector2(bar_right - enemy_w + 4.0, bar_y + SHARE_BAR_HEIGHT - 3.0),
							"%d%%" % enemy_pct, 10, cream_ink, "sans_strong",
							HORIZONTAL_ALIGNMENT_RIGHT, enemy_w - 8.0)
			draw_rect(track, border_col, false, 1.0)
			# 中线 50% 刻度
			var mid_x := bar_left + bar_w * 0.5
			draw_line(Vector2(mid_x, bar_y - 2.5), Vector2(mid_x, bar_y + SHARE_BAR_HEIGHT + 2.5),
				Color(UITokens.DOSSIER_INK, 0.42), 1.2)

		if i < _rows.size() - 1:
			draw_line(Vector2(0.0, top + ROW_HEIGHT - 0.5),
				Vector2(size.x, top + ROW_HEIGHT - 0.5),
				Color(UITokens.DOSSIER_RULE, 0.16), 1.0)
