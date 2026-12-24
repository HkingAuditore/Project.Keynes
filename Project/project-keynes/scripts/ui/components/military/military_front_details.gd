extends VBoxContainer

## What happened on this front lately, what it lacks, and where the war score
## comes from. Plain numbers with units; nothing here takes an order.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
var _recent_title := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _recent := Kit.vbox(4)
var _short_title := Kit.new_label("物资缺口", Kit.BODY, Kit.INK, "strong")
var _short := Kit.vbox(4)
var _score_title := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _score := Kit.vbox(4)
var _log_title := Kit.new_label("本场战争", Kit.BODY, Kit.INK, "strong")
var _log := Kit.vbox(4)


func _init() -> void:
	add_theme_constant_override("separation", 6)
	for block in [[_recent_title, _recent], [_short_title, _short], [_score_title, _score], [_log_title, _log]]:
		if get_child_count() > 0:
			var rule := Kit.Rule.new()
			block[1].set_meta("rule", rule)
			add_child(rule)
		add_child(block[0])
		add_child(block[1])


static func _fill(box: Container, title: Label, pairs: Array) -> void:
	title.visible = not pairs.is_empty()
	box.visible = title.visible
	if box.has_meta("rule"):
		box.get_meta("rule").visible = title.visible
	Kit.rows(box, range(pairs.size()), func(_key): return Kit.pair(),
		func(row, index: int): row.show_pair(pairs[index][0], pairs[index][1], pairs[index][2]))


func refresh(vm: MilitaryViewModel, line: Dictionary) -> void:
	var periods: Array = line.get("periods", [])
	var now: Dictionary = periods[0] if not periods.is_empty() and int(periods[0].get("samples", 0)) > 0 else {}
	var recent := []
	if not now.is_empty():
		_recent_title.text = "近 %d 天" % int(line.get("period_days", 14))
		var ground := int(now.get("control", 0))
		recent.append(["占领地块", "%+d" % ground if ground else "没有变化", Kit.OURS if ground > 0 else (Kit.FOE if ground < 0 else Kit.INK)])
		recent.append(["我方伤亡", "%s 人" % Kit.heads(now.get("losses", 0)), Kit.FOE if int(now.get("losses", 0)) else Kit.INK])
		recent.append(["补员到达", "%s 人" % Kit.heads(now.get("arrivals", 0)), Kit.INK])
		if int(now.get("short_days", 0)) > 0:
			recent.append(["缺粮", "%d / %d 天" % [now.short_days, now.ration_days], Kit.WARN])
	_fill(_recent, _recent_title, recent)
	var short := []
	for row in Read.shortages(line):
		short.append([row[0], "只到 %s" % row[1] + (" · " + row[2] if not row[2].is_empty() else ""), Kit.WARN])
	_fill(_short, _short_title, short)
	var score := []
	var f_total := float(line.get("front_score_total_q16", 0)) / 65536.0
	var f_bat := float(line.get("front_score_battle_q16", 0)) / 65536.0
	var f_occ := float(line.get("front_score_occupation_q16", 0)) / 65536.0
	var f_cas := float(line.get("front_score_casualties_q16", 0)) / 65536.0
	_score_title.text = "本线战果贡献 " + Read.signed_score(f_total)
	score.append(["本线会战分", Read.signed_score(f_bat), Kit.OURS if f_bat > 0.05 else (Kit.FOE if f_bat < -0.05 else Kit.INK)])
	score.append(["本线占领分", Read.signed_score(f_occ), Kit.OURS if f_occ > 0.05 else (Kit.FOE if f_occ < -0.05 else Kit.INK)])
	score.append(["本线伤亡分", Read.signed_score(f_cas), Kit.OURS if f_cas > 0.05 else (Kit.FOE if f_cas < -0.05 else Kit.INK)])
	score.append(["本线占领格", "我 %d · 敌 %d" % [int(line.get("front_our_captures", 0)), int(line.get("front_enemy_captures", 0))], Kit.INK])
	score.append(["本线累计伤亡", "我 %s · 敌 %s" % [Kit.heads(line.get("front_our_losses", 0)), Kit.heads(line.get("front_enemy_losses", 0))], Kit.INK])
	_fill(_score, _score_title, score)
	var events := vm.war_log(int(line.war_id))
	_log_title.text = "本场战争战报"
	_log_title.visible = not events.is_empty()
	_log.visible = _log_title.visible
	_log.get_meta("rule").visible = _log_title.visible
	Kit.rows(_log, range(events.size()), func(_key): return Kit.wrapped("", Kit.NOTE, Kit.MUTED),
		func(label: Label, index: int): label.text = "%s　%s" % [WorldClock.date_text_for_day(int(events[index].day)), events[index].text])
