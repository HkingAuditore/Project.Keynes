extends MilitaryFramePanel

## 右侧「战争总览」详细卡：汇总本场战争下所有战线的实时态势、50/50 推进比与分数贡献，
## 加上已结战线归档与战争全局占领分，以及完整本场战争大事记。
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")

signal front_selected(front_id: int)

var _root := Kit.vbox(10)
var _title := Kit.new_label("战争总览", Kit.TITLE, Kit.INK, "title")
var _summary := Kit.wrapped("", Kit.BODY, Kit.MUTED)
var _fronts_title := Kit.new_label("各战线战果汇总", Kit.BODY, Kit.INK, "strong")
var _fronts_box := Kit.vbox(4)
var _ledger_title := Kit.new_label("战争分数构成", Kit.BODY, Kit.INK, "strong")
var _ledger_box := Kit.vbox(4)
var _log_title := Kit.new_label("本场战争大事记", Kit.BODY, Kit.INK, "strong")
var _log_box := Kit.vbox(4)
var _scroll: ScrollContainer


func _init() -> void:
	super()
	content_margin = Vector4(22, 16, 22, 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll = Kit.scroll(_root)
	add_child(_scroll)
	_root.add_child(_title)
	_root.add_child(_summary)
	_root.add_child(Kit.Rule.new())
	_root.add_child(_fronts_title)
	_root.add_child(_fronts_box)
	_root.add_child(Kit.Rule.new())
	_root.add_child(_ledger_title)
	_root.add_child(_ledger_box)
	_root.add_child(Kit.Rule.new())
	_root.add_child(_log_title)
	_root.add_child(_log_box)


func refresh(vm: MilitaryViewModel, war: Dictionary, lines: Dictionary, names: Dictionary) -> void:
	var war_id := int(war.get("id", 0))
	_title.text = "对%s　战争总览" % String(war.get("enemy_name", ""))
	var line_count := lines.size()
	_summary.text = "当前活跃战线 %d 条 · 战争分 %s · 双方伤亡 我 %s / 敌 %s" % [
		line_count,
		String(war.get("score_text", "0")),
		Kit.heads(war.get("our_losses", 0)),
		Kit.heads(war.get("enemy_losses", 0)),
	]

	var keys := lines.keys()
	keys.sort()
	_fronts_title.text = "各战线战果汇总（%d 条）" % keys.size()
	if keys.is_empty():
		Kit.rows(_fronts_box, [0], func(_k): return Kit.wrapped("", Kit.NOTE, Kit.MUTED),
			func(lbl: Label, _k): lbl.text = "当前没有活跃接触战线；可通过左侧「＋ 开辟新战线」向敌境发起接触。")
	else:
		Kit.rows(_fronts_box, keys, func(fid: int):
				var row := Kit.row()
				row.pressed.connect(func(): front_selected.emit(fid))
				return row,
			func(row, fid: int):
				var line: Dictionary = lines[fid]
				var head := Read.headline(line)
				var push_pct := clampi(roundi(float(line.get("push_q16", 32768)) * 100.0 / 65536.0), 0, 100)
				var score_pts := float(line.get("front_score_total_q16", 0)) / 65536.0
				var right := "%s · %d/%d · %s" % [head[0], push_pct, 100 - push_pct, Read.signed_score(score_pts)]
				row.show_row(String(names.get(fid, "战线")), right, head[1], false))

	var raw_war := {}
	for item in vm.snapshot().get("wars", []):
		if int(item.get("war_id", 0)) == war_id:
			raw_war = item
			break
	var ledger := []
	for part in war.get("score_parts", []):
		var val := float(part.text)
		ledger.append([part.label, part.text, Kit.OURS if val > 0 else (Kit.FOE if val < 0 else Kit.INK)])
	var arch_bat := float(raw_war.get("archived_battle_q16", 0)) / 65536.0
	var arch_occ := float(raw_war.get("archived_occupation_q16", 0)) / 65536.0
	var glob_occ := float(raw_war.get("global_occupation_q16", 0)) / 65536.0
	if absf(arch_bat) >= 0.05 or absf(arch_occ) >= 0.05:
		ledger.append(["已结战线归档", "会战 %s · 占领 %s" % [Read.signed_score(arch_bat), Read.signed_score(arch_occ)], Kit.MUTED])
	if absf(glob_occ) >= 0.05:
		ledger.append(["全局领土占领项", Read.signed_score(glob_occ), Kit.OURS if glob_occ > 0 else Kit.FOE])
	Kit.rows(_ledger_box, range(ledger.size()), func(_k): return Kit.pair(),
		func(row, idx: int): row.show_pair(ledger[idx][0], ledger[idx][1], ledger[idx][2]))

	var events := vm.war_log(war_id)
	_log_title.visible = not events.is_empty()
	_log_box.visible = _log_title.visible
	Kit.rows(_log_box, range(events.size()), func(_k): return Kit.wrapped("", Kit.NOTE, Kit.MUTED),
		func(lbl: Label, idx: int):
			lbl.text = "%s　%s" % [WorldClock.date_text_for_day(int(events[idx].day)), events[idx].text])
