extends VBoxContainer

## 单条战线的核心推进控件：
## 1) 双边 50/50 推进轴（我方/敌方比值、当日摩擦净变化方向、争夺目标格、满 100 推格提示）
## 2) 可见会战蓄能条（蓄满爆发大会战后，原地高亮展示最近会战战果 2–3 天）
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")

var _top := Kit.hbox(6)
var _left_lbl := Kit.new_label("我方 50%", Kit.NOTE, Kit.OURS, "strong")
var _mid_lbl := Kit.new_label("僵持对峙", Kit.NOTE, Kit.MUTED, "strong")
var _right_lbl := Kit.new_label("敌方 50%", Kit.NOTE, Kit.FOE, "strong")
var _axis_bar := _PushBar.new()
var _battle_row := Kit.hbox(6)
var _battle_lbl := Kit.new_label("会战蓄能 0%", Kit.NOTE, Kit.MUTED)
var _battle_bar := _MeterBar.new()
var _replay_lbl := Kit.wrapped("", Kit.NOTE, Kit.WARN, "strong")


class _PushBar extends Control:
	var share := 0.5
	var delta := 0.0
	var left_color := Kit.OURS
	var right_color := Kit.FOE

	func _init() -> void:
		custom_minimum_size.y = 16
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func display(p_share: float, p_delta: float, p_left: Color = Kit.OURS, p_right: Color = Kit.FOE) -> void:
		if is_equal_approx(share, p_share) and is_equal_approx(delta, p_delta) \
				and left_color == p_left and right_color == p_right:
			return
		share = clampf(p_share, 0.0, 1.0)
		delta = p_delta
		left_color = p_left
		right_color = p_right
		queue_redraw()

	func _draw() -> void:
		var cut := floorf(size.x * share)
		var bar_rect := Rect2(0, 3, size.x, 10)
		draw_rect(bar_rect, Color(Kit.INK, 0.10), true)
		if cut > 1.0:
			draw_rect(Rect2(0, 3, maxf(0.0, cut - 0.75), 10), Color(left_color.r, left_color.g, left_color.b, 0.90), true)
		if size.x - cut > 1.0:
			draw_rect(Rect2(cut + 0.75, 3, maxf(0.0, size.x - cut - 0.75), 10),
				Color(right_color.r, right_color.g, right_color.b, 0.90), true)
		draw_rect(bar_rect, Color(Kit.INK, 0.25), false, 1.0)
		# 中线 50/50 刻度
		draw_line(Vector2(size.x * 0.5, 0), Vector2(size.x * 0.5, 16), Color(Kit.INK, 0.45), 1.2)
		# 当前推进点标记
		draw_line(Vector2(cut, 1), Vector2(cut, 15), Kit.INK, 2.2)


class _MeterBar extends Control:
	var ratio := 0.0
	var hot := false

	func _init() -> void:
		custom_minimum_size = Vector2(120, 10)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func display(p_ratio: float, p_hot: bool) -> void:
		if is_equal_approx(ratio, p_ratio) and hot == p_hot:
			return
		ratio = clampf(p_ratio, 0.0, 1.0)
		hot = p_hot
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(0, 2, size.x, 6), Color(Kit.INK, 0.14), true)
		var fill := size.x * ratio
		if fill > 1.0:
			draw_rect(Rect2(0, 2, fill, 6), Kit.FOE if hot else Kit.WARN, true)


func _init() -> void:
	add_theme_constant_override("separation", 2)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top.add_child(_left_lbl)
	_top.add_child(Kit.gap())
	_top.add_child(_mid_lbl)
	_top.add_child(Kit.gap())
	_top.add_child(_right_lbl)
	add_child(_top)
	add_child(_axis_bar)
	_battle_row.add_child(_battle_lbl)
	_battle_row.add_child(_battle_bar)
	add_child(_battle_row)
	_replay_lbl.visible = false
	add_child(_replay_lbl)


func refresh(vm: MilitaryViewModel, line: Dictionary, own_name: String = "我方",
		enemy_name: String = "敌方", own_color: Color = Color(0, 0, 0, 0),
		enemy_color: Color = Color(0, 0, 0, 0)) -> void:
	var target := int(line.get("target_cell", -1))
	var lb: Dictionary = line.get("last_battle", {})
	var replay := ""
	var replay_won := false
	if not lb.is_empty():
		var place := vm.cell_name(int(lb.get("cell", -1)))
		replay_won = bool(lb.get("won", false))
		var swing := float(lb.get("delta_q16", 0)) * 100.0 / 65536.0
		var days_ago := int(lb.get("days_ago", 0))
		var when := "今日" if days_ago == 0 else "%d 天前" % days_ago
		replay = "%s 会战%s（%s）：推进 %+.1f%% · 伤亡 %s %s / %s %s" % [
			when, "获胜" if replay_won else "失利", place, swing,
			own_name, Kit.heads(lb.get("our_losses", 0)),
			enemy_name, Kit.heads(lb.get("enemy_losses", 0)),
		]
	display_data({
		"push_q16": int(line.get("push_q16", 32768)),
		"daily_push_delta_q16": int(line.get("daily_push_delta_q16", 0)),
		"battle_meter_q16": int(line.get("battle_meter_q16", 0)),
		"own_name": own_name,
		"enemy_name": enemy_name,
		"own_color": Kit.OURS if own_color.a <= 0.0 else own_color,
		"enemy_color": Kit.FOE if enemy_color.a <= 0.0 else enemy_color,
		"target_name": vm.cell_name(target) if target >= 0 else "",
		"last_battle_text": replay,
		"last_battle_won": replay_won,
		"has_battle_meter": line.has("battle_meter_q16"),
	})


func display_data(data: Dictionary) -> void:
	var own_name := String(data.get("own_name", "我方"))
	var enemy_name := String(data.get("enemy_name", "敌方"))
	var own_color: Color = data.get("own_color", Kit.OURS)
	var enemy_color: Color = data.get("enemy_color", Kit.FOE)
	var push := clampf(float(data.get("push_q16", 32768)) / 65536.0, 0.0, 1.0)
	var delta_pct := float(data.get("daily_push_delta_q16", 0)) * 100.0 / 65536.0
	var our_pct := roundi(push * 100.0)
	Kit.say(_left_lbl, "%s %d%%" % [own_name, our_pct], own_color)
	Kit.say(_right_lbl, "%s %d%%" % [enemy_name, 100 - our_pct], enemy_color)
	var goal_name := String(data.get("target_name", ""))
	if delta_pct >= 0.1:
		var trend := "▶ %s 推进 +%.1f%%/天" % [own_name, delta_pct]
		Kit.say(_mid_lbl, trend + (" · 逼近 %s" % goal_name if not goal_name.is_empty() else ""), own_color)
	elif delta_pct <= -0.1:
		var trend := "◀ %s 压近 %.1f%%/天" % [enemy_name, -delta_pct]
		Kit.say(_mid_lbl, trend + (" · 争夺 %s" % goal_name if not goal_name.is_empty() else ""), enemy_color)
	else:
		Kit.say(_mid_lbl, "对峙僵持" + (" · 争夺 %s" % goal_name if not goal_name.is_empty() else ""), Kit.MUTED)
	_axis_bar.display(push, delta_pct, own_color, enemy_color)

	var has_meter := bool(data.get("has_battle_meter", false))
	_battle_row.visible = has_meter
	if has_meter:
		var meter := clampf(float(data.get("battle_meter_q16", 0)) / 65536.0, 0.0, 1.0)
		var meter_pct := roundi(meter * 100.0)
		_battle_lbl.text = "会战蓄能 %d%%" % meter_pct + ("（即将爆发会战）" if meter_pct >= 80 else "")
		_battle_bar.display(meter, meter_pct >= 80)

	var replay := String(data.get("last_battle_text", ""))
	_replay_lbl.visible = not replay.is_empty()
	if _replay_lbl.visible:
		Kit.say(_replay_lbl, replay, own_color if bool(data.get("last_battle_won", false)) else enemy_color)
