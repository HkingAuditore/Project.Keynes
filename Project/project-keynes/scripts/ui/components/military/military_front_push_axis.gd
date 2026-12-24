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

	func _init() -> void:
		custom_minimum_size.y = 14
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func display(p_share: float, p_delta: float) -> void:
		if is_equal_approx(share, p_share) and is_equal_approx(delta, p_delta):
			return
		share = clampf(p_share, 0.0, 1.0)
		delta = p_delta
		queue_redraw()

	func _draw() -> void:
		var cut := floorf(size.x * share)
		if cut > 2.0:
			MilitaryPaperStyle.paper_bar(self, Rect2(0, 2, cut - 1.0, 10), Kit.OURS, 3, 2)
		if size.x - cut > 2.0:
			MilitaryPaperStyle.paper_bar(self, Rect2(cut + 1.0, 2, size.x - cut - 1.0, 10), Kit.FOE, 7, 2)
		# 中线 50/50 刻度
		draw_line(Vector2(size.x * 0.5, 0), Vector2(size.x * 0.5, 14), Color(Kit.INK, 0.45), 1.5)
		# 当前推进点标记
		draw_line(Vector2(cut, 1), Vector2(cut, 13), Kit.INK, 2.5)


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


func refresh(vm: MilitaryViewModel, line: Dictionary) -> void:
	var push := clampf(float(line.get("push_q16", 32768)) / 65536.0, 0.0, 1.0)
	var delta_pct := float(line.get("daily_push_delta_q16", 0)) * 100.0 / 65536.0
	var our_pct := roundi(push * 100.0)
	_left_lbl.text = "我方推进 %d%%" % our_pct
	_right_lbl.text = "敌方推进 %d%%" % (100 - our_pct)
	var target := int(line.get("target_cell", -1))
	var goal_name := vm.cell_name(target) if target >= 0 else ""
	var trend := ""
	if delta_pct >= 0.1:
		trend = "▶ 我方摩擦 +%.1f%%/天" % delta_pct
		Kit.say(_mid_lbl, trend + (" · 目标 %s" % goal_name if not goal_name.is_empty() else ""), Kit.OURS)
	elif delta_pct <= -0.1:
		trend = "◀ 敌方摩擦 %.1f%%/天" % delta_pct
		Kit.say(_mid_lbl, trend + (" · 争夺 %s" % goal_name if not goal_name.is_empty() else ""), Kit.FOE)
	else:
		Kit.say(_mid_lbl, "对峙僵持" + (" · 争夺 %s" % goal_name if not goal_name.is_empty() else ""), Kit.MUTED)
	_axis_bar.display(push, delta_pct)

	var meter := clampf(float(line.get("battle_meter_q16", 0)) / 65536.0, 0.0, 1.0)
	var meter_pct := roundi(meter * 100.0)
	_battle_lbl.text = "会战蓄能 %d%%" % meter_pct + ("（即将爆发会战）" if meter_pct >= 80 else "")
	_battle_bar.display(meter, meter_pct >= 80)

	var lb: Dictionary = line.get("last_battle", {})
	_replay_lbl.visible = not lb.is_empty()
	if _replay_lbl.visible:
		var place := vm.cell_name(int(lb.get("cell", -1)))
		var won := bool(lb.get("won", false))
		var swing := float(lb.get("delta_q16", 0)) * 100.0 / 65536.0
		var days_ago := int(lb.get("days_ago", 0))
		var when := "今日" if days_ago == 0 else "%d 天前" % days_ago
		var text := "%s 会战%s（%s）：推进 %+.1f%% · 伤亡 我 %s / 敌 %s" % [
			when,
			"获胜" if won else "失利",
			place,
			swing,
			Kit.heads(lb.get("our_losses", 0)),
			Kit.heads(lb.get("enemy_losses", 0)),
		]
		Kit.say(_replay_lbl, text, Kit.OURS if won else Kit.FOE)
