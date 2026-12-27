extends VBoxContainer

## What happened on this front lately, what it lacks, and where the war score
## comes from. Plain numbers with units; nothing here takes an order.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const EFFECTS := {
	"fort": ["城防", "military.building.fortification"], "terrain": ["地形", "military.war.front"],
	"river": ["河防", "military.war.front"], "first_month": ["首月", "military.plan.training"],
	"condition": ["状态", "military.army.morale"], "crowded": ["拥挤", "military.army.organization"],
	"shelter": ["掩护", "military.army.defense"],
}
var _power_title := Kit.new_label("当前战力", Kit.BODY, Kit.INK, "strong")
var _power := Kit.vbox(3)
var _losses := preload("res://scripts/ui/components/military/military_force_versus.gd").new()
var _battle_title := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _battle := Kit.vbox(4)
var _recent_title := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _recent := Kit.vbox(4)
var _short_title := Kit.new_label("物资缺口", Kit.BODY, Kit.INK, "strong")
var _short := Kit.vbox(4)
var _score_title := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _score := Kit.vbox(4)


func _init() -> void:
	add_theme_constant_override("separation", 6)
	for block in [[_power_title, _power], [_recent_title, _recent], [_battle_title, _battle], [_short_title, _short], [_score_title, _score]]:
		if get_child_count() > 0:
			var rule := Kit.Rule.new()
			block[1].set_meta("rule", rule)
			add_child(rule)
		add_child(block[0])
		add_child(block[1])
		if block[1] == _battle: add_child(_losses)


static func _fill(box: Container, title: Label, pairs: Array) -> void:
	title.visible = not pairs.is_empty()
	box.visible = title.visible
	if box.has_meta("rule"):
		box.get_meta("rule").visible = title.visible
	Kit.rows(box, range(pairs.size()), func(_key): return Kit.pair(),
		func(row, index: int): row.show_pair(pairs[index][0], pairs[index][1], pairs[index][2]))


static func modifiers(view: Dictionary) -> Array:
	var result := []
	for factor in view.get("factors", []):
		var bp := int(factor.effect_bp)
		if not bp or not EFFECTS.has(factor.code): continue
		var spec: Array = EFFECTS[factor.code]
		var side := "我" if bool(factor.ours) else "敌"
		var text := "%s%s %+.1f%%" % [side, spec[0], bp / 100.0]
		if factor.code == "crowded": text = "%s预备 %.1f%%" % [side, absf(bp / 100.0)]
		result.append([spec[1], text, text, Kit.OURS if (bp > 0) == bool(factor.ours) else Kit.FOE])
	return result


func refresh(vm: MilitaryViewModel, line: Dictionary) -> void:
	var view: Dictionary = line.get("assessment", {})
	var power := []
	if view.has("own_power"):
		power.append(["我方", "%s 人　战力 %s" % [Kit.heads(view.own_heads), Kit.heads(view.own_power)], Kit.OURS])
		if view.get("enemy_known", "none") in ["partial", "full"]:
			power.append(["敌方", Read.enemy_text(view) if view.enemy_known == "partial" else "%s 人　战力 %s" % [Kit.heads(view.enemy_heads_min), Kit.heads(view.enemy_power_min)], Kit.FOE])
		if view.get("enemy_known") == "full" and view.has("front_width"):
			power.append(["接触 %d 处" % view.contacts, "宽度 %s" % Kit.heads(view.front_width), Kit.INK])
			if int(view.get("win_bp", -1)) < 0:
				power.append(["展开 / 预备", "%s / %s" % [Kit.heads(view.deployed), Kit.heads(view.reserves)], Kit.INK])
	_fill(_power, _power_title, power)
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
	var last: Dictionary = line.get("last_battle", {})
	var combat := []
	_losses.visible = not last.is_empty()
	if not last.is_empty():
		var day := vm.published_day() - int(last.days_ago)
		_battle_title.text = "%s会战　%s" % [vm.cell_name(last.cell), WorldClock.date_text_for_day(day)]
		_losses.display(int(last.our_losses), int(last.enemy_losses), "full")
		var delta := float(last.delta_q16) * 100.0 / 65536.0
		combat.append(["获胜" if last.won else "失利", "推进 %+.1f 个百分点" % delta, Kit.OURS if last.won else Kit.FOE])
		combat.append(["伤亡", "我 %s　敌 %s" % [Kit.heads(last.our_losses), Kit.heads(last.enemy_losses)], Kit.INK])
	_fill(_battle, _battle_title, combat)
	var short := []
	for row in Read.shortages(line):
		short.append([row[0], "%s" % row[1] + (" · " + row[2] if not row[2].is_empty() else ""), Kit.WARN])
	_fill(_short, _short_title, short)
	var score := []
	var f_total := float(line.get("front_score_total_q16", 0)) / 65536.0
	var f_bat := float(line.get("front_score_battle_q16", 0)) / 65536.0
	var f_occ := float(line.get("front_score_occupation_q16", 0)) / 65536.0
	var f_cas := float(line.get("front_score_casualties_q16", 0)) / 65536.0
	_score_title.text = "本线战果 " + Read.signed_score(f_total)
	score.append(["会战分", Read.signed_score(f_bat), Kit.OURS if f_bat > 0.05 else (Kit.FOE if f_bat < -0.05 else Kit.INK)])
	score.append(["占领分", Read.signed_score(f_occ), Kit.OURS if f_occ > 0.05 else (Kit.FOE if f_occ < -0.05 else Kit.INK)])
	score.append(["伤亡分", Read.signed_score(f_cas), Kit.OURS if f_cas > 0.05 else (Kit.FOE if f_cas < -0.05 else Kit.INK)])
	score.append(["占领格", "我 %d · 敌 %d" % [int(line.get("front_our_captures", 0)), int(line.get("front_enemy_captures", 0))], Kit.INK])
	score.append(["累计伤亡", "我 %s · 敌 %s" % [Kit.heads(line.get("front_our_losses", 0)), Kit.heads(line.get("front_enemy_losses", 0))], Kit.INK])
	_fill(_score, _score_title, score if line.has("front_score_total_q16") else [])
