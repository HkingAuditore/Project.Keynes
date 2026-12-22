extends RefCounted

## Display helpers borrow the host per call; state and signal receivers stay there.


const FIELD_REASONS := {
	"front_command_required": "战时由战线统一调度。",
	"corps_busy": "请先停止任务，等交战或人员交接结束。",
	"corps_scattered": "请先行军到同一格集结。",
	"corps_keep_one": "原军团至少保留 1 人。",
	"corps_capacity_full": "军团名册已满。",
}


const Situation := preload("res://scripts/ui/military_situation_projection.gd")


static func corps_dossier(vm, id: int, cell: int) -> Dictionary:
	var groups: Array = vm.snapshot().get("corps", [])
	var row := {}
	var others := []
	for group in groups:
		if group.closing or not group.has("anchor_cell"):
			continue
		if group.id == id:
			row = group
		elif group.actual_heads > 0:
			others.append(group)
	if row.is_empty():
		return {}
	var focus := int(row.anchor_cell)
	if cell >= 0 and cell == row.scout_cell:
		focus = cell
	var heads := int(row.actual_heads)
	var scouts := int(row.scouting_heads)
	var status: String = Situation.ACTIVITY[row.activity]
	if scouts > 0:
		status = "整团侦查中 · %d 人" % heads
	elif row.marching_heads > 0 and not row.front_id:
		status = "行军中 · %d 人" % row.marching_heads
	var segments := []
	for i in range(0, row.actual_pairs.size(), 2):
		var unit := int(row.actual_pairs[i])
		var count := int(row.actual_pairs[i + 1])
		segments.append({"label": vm.unit_name(unit), "text": str(count), "color": vm.class_color(unit),
			"value": float(count) / maxi(heads, 1)})
	var targets := {}
	var neighbors := []
	for other in others:
		if other.anchor_cell != row.anchor_cell:
			continue
		var name := String(other.name) if other.name else "军团 #%d" % other.id
		targets[other.id] = "%s · %d 人" % [name, other.actual_heads]
		neighbors.append({"id": other.id, "cells": {"name": {"text": name, "icon": "military.banner"},
			"heads": {"text": str(other.actual_heads)}, "owner": {"text": "本国"}}})
	var enabled: bool = row.field_error == ""
	var at_war_field: bool = row.explore_error == "front_command_required" or not vm.snapshot().get("wars", []).is_empty()
	var reason := "" if at_war_field else String(FIELD_REASONS.get(row.explore_error, ""))
	if scouts > 0 and not at_war_field:
		reason = "军团完成侦查后返回出发点。下达整团行军或驻防指令会中止侦查。"
	var notes := PackedStringArray()
	if at_war_field:
		notes.append("战时由战线统一调度：可以派往战线，空闲时可以开辟新战线。")
	elif not enabled and not String(FIELD_REASONS.get(row.field_error, "")).is_empty():
		notes.append(String(FIELD_REASONS.get(row.field_error, "")))
	elif not reason.is_empty():
		notes.append(reason)
	if row.get("incoming_heads", 0) > 0 or row.get("unassigned_heads", 0) > 0:
		notes.append("补员在途 %d 人　·　待补 %d 人" % [row.incoming_heads, row.unassigned_heads])
	var actions := [{"id": "locate", "enabled": focus >= 0}]
	if not at_war_field: actions += [{"id": "move", "enabled": enabled}, {"id": "area", "enabled": enabled},
		{"id": "explore", "enabled": row.explore_error == "", "reason": reason},
		{"id": "stop", "enabled": enabled and (scouts > 0 or row.marching_heads > 0)}]
	return {"ok": true, "kind": "army", "identity": "field:%d" % id, "corps_id": id,
		"selected": id, "focus_cell": focus, "kicker": "军团指挥", "icon": &"military.banner",
		"title": row.name if row.name else "军团 #%d" % id,
		"subtitle": "%s · 实到 %d / %d 人" % [vm.cell_name(focus), heads, row.target_heads],
		"heads": heads, "targets": {} if at_war_field else targets, "at_war": at_war_field,
		"deploy_label": "调整战线" if row.front_id else ("开辟新战线" if id in Situation.idle_corps(vm.snapshot())
			and Situation.open_front_block(vm.snapshot()).is_empty() else "派往战线"),
		"merge_disabled": not enabled or at_war_field,
		"split_error": String(FIELD_REASONS.get(row.split_error, row.split_error)),
		"kpis": [
			{"title": "组织度", "kind": "percent", "value": vm._ratio(row.organization_q16), "icon": &"military.unit.line"},
			{"title": "士气", "kind": "percent", "value": vm._ratio(row.morale_q16), "icon": &"military.army.morale"},
			{"title": "补给", "kind": "percent", "value": vm._ratio(row.supply_q16), "icon": &"military.army.supply",
				"caption": "口粮 %s" % vm._percent(vm._ratio(row.ration_q16))},
			{"title": "军饷", "kind": "percent", "value": vm._ratio(row.pay_ratio_q16), "icon": &"military.army.pay"}],
		"army": {"own": true, "mission_text": status, "actions": actions, "note": "\n".join(notes),
			"composition": {"total": "%d / %d 人" % [heads, row.target_heads], "segments": segments},
			"same_cell_rows": neighbors}}


static func army_dossier(host, handle: int, same_cell: Array = []) -> Dictionary:
	if handle == 0:
		return {"ok": false, "reason": "military_army_unknown"}
	var detail: Dictionary = host._dossier_army(handle)
	if detail.is_empty():
		return {"ok": false, "reason": "military_army_unknown"}
	var info = host.army_detail(detail, detail)
	var owner_slot = int(detail.get("owner_slot", -1))
	var player_slot = int(host._snapshot.get("country_slot", -1))
	var heads = maxi(0, int(detail.get("headcount", 0)))
	var morale = host._ratio(detail.get("morale_q16", host.Q16))
	var organization = host._ratio(detail.get("organization_q16", host.Q16))
	var pay = host._ratio(detail.get("pay_ratio_q16", host.Q16))
	var supply = host._ratio(detail.get("supply_ratio_q16", host.Q16))
	var ration = host._ratio(detail.get("ration_ratio_q16", host.Q16))
	var supply_radius = int(detail.get("supply_radius", 3))
	var nearby_markets = int(detail.get("supply_nearby_markets", -1))
	var attack = host._raw_q16(detail.get("attack_q16", 0))
	var defense = host._raw_q16(detail.get("defense_q16", 0))
	var speed = host._raw_q16(detail.get("speed_q16", host.Q16))
	# 编成条按「兵种 + 品阶」分段（最多 6 段，其余归入"其他"）：
	# 一条比例带 + 一份图例就够读出编成，不再另开一张重复的名录表。
	var lots: Array = []
	for raw in host._as_array(detail.get("composition", null)):
		var lot = host._as_dict(raw)
		var unit = int(lot.get("unit", -1))
		var quality = clampi(int(round(float(lot.get("quality_q8", 256)) / host.Q8)), 1, 5)
		var count = maxi(0, int(lot.get("count", 0)))
		if count <= 0:
			continue
		lots.append({
			"label": "%s %s" % [host.unit_name(unit), String(host.QUALITY_NAMES[quality])],
			"count": count,
			"color": host.class_color(unit),
		})
	lots.sort_custom(func(a, b) -> bool: return int(a.count) > int(b.count))
	var segments: Array = []
	var divisor = maxf(1.0, float(heads))
	var rest = 0
	for i in lots.size():
		var lot: Dictionary = lots[i]
		if i >= 5:
			rest += int(lot.count)
			continue
		segments.append({
			"label": String(lot.label),
			"text": host._count(lot.count),
			"value": float(lot.count) / divisor,
			"color": lot.color,
		})
	if rest > 0:
		segments.append({
			"label": "其他",
			"text": host._count(rest),
			"value": float(rest) / divisor,
			"color": UITokens.DOSSIER_UMBER,
		})
	var badges: Array = []
	for warning in info.get("warnings", []):
		var entry = host._as_dict(warning)
		badges.append({
			"text": String(entry.get("label", "")),
			"accent": UITokens.DOSSIER_OXBLOOD if String(entry.get("tone", "")) == "risk" \
				else UITokens.DOSSIER_BRASS,
		})
	var same_rows: Array = []
	for raw in same_cell:
		var other = host._as_dict(raw)
		var other_handle = int(other.get("handle", 0))
		if other_handle == 0 or other_handle == handle or not host.same_frame(other):
			continue
		same_rows.append({
			"id": other_handle,
			"cells": {
				"name": {"text": host.army_name(other), "icon": "military.banner",
					"sub": host.cell_name(int(other.get("cell", -1)))},
				"heads": {"text": host._count(other.get("headcount", 0)),
					"sort": float(other.get("headcount", 0))},
				"owner": {"text": host.country_name(int(other.get("owner_slot", -1)))},
			},
		})
	var own = owner_slot >= 0 and owner_slot == player_slot
	var exploration = host._exploration_state(detail)
	var explore_live = host._exploration_has_live_order(detail)
	var engaged = int(detail.get("engagement", -1)) >= 0
	var explore_reason = ""
	if engaged:
		explore_reason = "交战中无法开始探路。"
	var actions = [{"id": "locate", "label": "定位", "enabled": true}]
	if own and detail.get("scout_actions", false):
		actions.append_array([
			{"id": "explore", "label": "探路", "enabled": not engaged, "reason": explore_reason},
			{"id": "stop", "label": "停止任务", "enabled": explore_live},
			{"id": "station", "label": "驻防回营", "enabled": not engaged},
		])
	var remaining = 0
	var path = detail.get("path", null)
	if path is PackedInt32Array or path is Array:
		remaining = path.size()
	var note_parts := PackedStringArray()
	if remaining > 0 and int(detail.get("mission", 0)) != 3:
		note_parts.append("%s · 剩 %d 格" % [
			String(host.MISSION_LABELS.get(int(detail.get("mission", 0)), "行军")), remaining])
	if nearby_markets == 0:
		note_parts.append("%d 格内无本国市场" % supply_radius)
	elif nearby_markets > 0 and supply < 0.8:
		note_parts.append("补给缺口（%d 格内 %d 市场）" % [
			supply_radius, nearby_markets])
	if engaged:
		note_parts.append("交战中")
	var note = " · ".join(note_parts)
	var supply_caption = "口粮 %s" % host._percent(ration)
	if nearby_markets == 0:
		supply_caption = "无近邻市场（半径%d格）" % supply_radius
	elif nearby_markets > 0:
		supply_caption = "口粮 %s · %d 市场" % [host._percent(ration), nearby_markets]
	var dominant_unit = -1
	if not host._as_array(detail.get("composition", null)).is_empty():
		dominant_unit = int(host._as_dict(host._as_array(detail.get("composition", null))[0]).get("unit", -1))
	return {
		"ok": true, "kind": "army", "identity": "army:%d" % handle,
		"kicker": "部队档案", "title": String(info.get("name", "部队")),
		"subtitle": "%s · %s · %s" % [
			host.cell_name(int(detail.get("cell", -1))), host.country_name(owner_slot),
			String(host.STANCE_LABELS.get(int(detail.get("stance", 0)), "固守"))],
		"icon": host.unit_icon(dominant_unit) if dominant_unit >= 0 else &"military.banner",
		"accent": CountryBorderLayer.country_color(owner_slot, player_slot,
			UITokens.DOSSIER_OXBLOOD),
		"kpis": [
			{"id": "heads", "title": "兵力", "value": float(heads), "kind": "count",
				"icon": &"military.unit.line", "caption": "%d 类兵种" % segments.size()},
			{"id": "morale", "title": "士气", "value": morale, "kind": "percent",
				"icon": &"military.army.morale", "caption": "组织度 %s" % host._percent(organization),
				"tone": "risk" if (morale < 0.4 or organization < 0.3) else ("warn" if morale < 0.6 else "")},
			{"id": "supply", "title": "补给", "value": supply, "kind": "percent",
				"icon": &"military.army.supply", "caption": supply_caption,
				"tone": "risk" if supply < 0.5 else ("warn" if supply < 0.8 else "")},
			{"id": "pay", "title": "军饷", "value": pay, "kind": "percent",
				"icon": &"military.army.pay", "caption": "组织度 %s" % host._percent(organization) if pay >= 0.85 else "欠饷影响凝聚力",
				"tone": "risk" if pay < 0.6 else ("warn" if pay < 0.85 else "")},
		],
		"focus_cell": int(detail.get("cell", -1)),
		"selected": handle,
		"army": {
			"own": own,
			"stance": int(detail.get("stance", 0)),
			"mission_text": host._mission_text(detail),
			# 攻 / 防 / 速 是平级战力数据：同一行、同一字号、同一墨色。
			"peer_stats": [
				{"label": "攻击", "text": "%.1f" % attack, "color": UITokens.DOSSIER_INK},
				{"label": "防御", "text": "%.1f" % defense, "color": UITokens.DOSSIER_INK},
				{"label": "速度", "text": "%.1f" % speed, "color": UITokens.DOSSIER_INK},
			],
			"composition": {"title": "", "total": "%s 人" % host._count(heads),
				"segments": segments},
			"supply_rows": info.get("supply", []),
			"badges": badges,
			"note": note,
			"actions": actions,
			"exploration": exploration.duplicate(),
			"same_cell_rows": same_rows,
		},
	}


static func front_dossier(host, sector: Dictionary) -> Dictionary:
	if not bool(sector.get("ok", false)) or not host.same_frame(sector):
		return {}
	var player_slot = int(sector.get("player_slot", -1))
	var edge_key = int(sector.get("edge_key", -1))
	var side_rows: Array = host._as_array(sector.get("sides", null))
	var owners = sector.get("owners", PackedInt32Array())
	# 两个交战方：使用扇区发布的双方。一侧此刻没有部队时也要能写出国名。
	var belligerents: Array = []
	if owners is PackedInt32Array:
		for slot in owners:
			if int(slot) >= 0 and not belligerents.has(int(slot)):
				belligerents.append(int(slot))
	belligerents.sort()
	var own_slot = -1
	var enemy_slot = -1
	if belligerents.has(player_slot):
		own_slot = player_slot
		for slot in belligerents:
			if int(slot) != player_slot:
				enemy_slot = int(slot)
				break
	elif not belligerents.is_empty():
		own_slot = int(belligerents[0])
		if belligerents.size() > 1:
			enemy_slot = int(belligerents[1])
	host._dossier_army_cache.clear()
	var own = host._side_totals(side_rows, own_slot)
	var enemy = host._side_totals(side_rows, enemy_slot)
	var active_count = int(sector.get("active_count", 0))
	var edge_count = int(sector.get("edge_count", 0))
	var focused = int(sector.get("focus_cell", -1))
	var versus_rows = [
		host._versus_row("兵力", float(own.heads), float(enemy.heads),
			host._count(own.heads), host._count(enemy.heads)),
		host._versus_row("攻击", float(own.attack), float(enemy.attack),
			"%.1f" % float(own.attack), "%.1f" % float(enemy.attack)),
		host._versus_row("防御", float(own.defense), float(enemy.defense),
			"%.1f" % float(own.defense), "%.1f" % float(enemy.defense)),
		host._versus_row("士气", float(own.morale), float(enemy.morale),
			host._percent(own.morale), host._percent(enemy.morale)),
		host._versus_row("补给", float(own.supply), float(enemy.supply),
			host._percent(own.supply), host._percent(enemy.supply)),
	]
	var footnote_parts = PackedStringArray()
	footnote_parts.append("交战 %d 段" % active_count)
	footnote_parts.append("接触 %d 边" % edge_count)
	var army_rows: Array = []
	host._append_side_army_rows(army_rows, side_rows, own_slot)
	host._append_side_army_rows(army_rows, side_rows, enemy_slot)
	army_rows.sort_custom(func(a, b) -> bool:
		return float(a.cells.heads.sort) > float(b.cells.heads.sort))
	var engagements: Array = host._as_array(sector.get("engagements", null))
	var rows: Array = []
	for raw in engagements:
		var engagement = host._as_dict(raw)
		var progress = clampf(float(engagement.get("progress", 0.0)), 0.0, 1.0)
		var attacker = int(engagement.get("attacker", -1))
		rows.append({
			"id": int(host._pair_key_for(
				int(engagement.get("cell_a", -1)), int(engagement.get("cell_b", -1)))),
			"tooltip": "%s ↔ %s" % [
				host.cell_name(int(engagement.get("cell_a", -1))),
				host.cell_name(int(engagement.get("cell_b", -1)))],
			"cells": {
				"zone": {"text": host.zone_name(int(engagement.get("cell_a", -1)))},
				"progress": {"text": host._percent(progress), "value": progress,
					"bar_color": UITokens.DOSSIER_VERDIGRIS \
						if attacker == player_slot else UITokens.DOSSIER_OXBLOOD},
				"attacker": {"text": host.country_name(attacker)},
			},
		})
	rows.sort_custom(func(a, b) -> bool:
		return float(a.cells.progress.value) > float(b.cells.progress.value))
	var left_name = "—" if own_slot < 0 else host.country_name(own_slot)
	var right_name = "—" if enemy_slot < 0 else host.country_name(enemy_slot)
	return {
		"ok": true, "kind": "front", "identity": "front:%d" % (int(sector.front_id) if int(sector.get("front_id", 0)) > 0 else edge_key),
		"kicker": "战线档案",
		"title": host.zone_name(focused) if focused >= 0 else "战线",
		"subtitle": "%s ↔ %s" % [left_name, right_name],
		"icon": &"military.war.front",
		"accent": CountryBorderLayer.country_color(
			own_slot if own_slot >= 0 else player_slot, player_slot,
			UITokens.DOSSIER_BRASS),
		"focus_cell": focused,
		"selected": edge_key,
		"front": {
			"versus": {
				"rows": versus_rows,
				"own_color": CountryBorderLayer.country_color(own_slot, player_slot,
					UITokens.DOSSIER_VERDIGRIS),
				"enemy_color": CountryBorderLayer.country_color(enemy_slot, player_slot,
					UITokens.DOSSIER_OXBLOOD),
				"own_label": "我方" if own_slot == player_slot else left_name,
				"enemy_label": "敌方" if enemy_slot != player_slot else right_name,
			},
			"footnote": " · ".join(footnote_parts),
			"army_rows": army_rows.slice(0, 8),
			"army_visible": not army_rows.is_empty(),
			"engagement_rows": rows.slice(0, 8),
			"engagement_visible": not rows.is_empty(),
		},
	}


static func _side_totals(host, sides: Array, slot: int) -> Dictionary:
	var out = {"heads": 0, "attack": 0.0, "defense": 0.0, "morale": 0.0, "supply": 0.0}
	if slot < 0:
		return out
	var weight = 0.0
	for raw in sides:
		var side = host._as_dict(raw)
		if int(side.get("slot", -1)) != slot:
			continue
		out["heads"] = int(out["heads"]) + int(side.get("heads", 0))
		var handles = side.get("handles", null)
		if not (handles is Array or handles is PackedInt64Array):
			continue
		var limit = mini(handles.size(), host.DOSSIER_SIDE_ARMY_CAP)
		for i in limit:
			var detail = host._dossier_army(int(handles[i]))
			if detail.is_empty():
				continue
			out["attack"] = float(out["attack"]) + host._raw_q16(detail.get("attack_q16", 0))
			out["defense"] = float(out["defense"]) + host._raw_q16(detail.get("defense_q16", 0))
			var heads = float(maxi(1, int(detail.get("headcount", 0))))
			out["morale"] = float(out["morale"]) \
				+ host._ratio(detail.get("morale_q16", host.Q16)) * heads
			out["supply"] = float(out["supply"]) \
				+ host._ratio(detail.get("supply_ratio_q16", host.Q16)) * heads
			weight += heads
	if weight > 0.0:
		out["morale"] = float(out["morale"]) / weight
		out["supply"] = float(out["supply"]) / weight
	return out


static func _dossier_army(host, handle: int) -> Dictionary:
	if host._dossier_army_cache.has(handle):
		return host._dossier_army_cache[handle]
	var detail: Dictionary = {}
	if host._facade != null and host._facade.has_method("army"):
		var fetched = host._facade.call("army", handle)
		if fetched is Dictionary and bool(fetched.get("ok", false)) and host.same_frame(fetched):
			detail = fetched
	if host._dossier_army_cache.size() < 64:
		host._dossier_army_cache[handle] = detail
	return detail


static func _append_side_army_rows(host, out: Array, sides: Array, slot: int) -> void:
	if slot < 0:
		return
	for raw in sides:
		var side = host._as_dict(raw)
		if int(side.get("slot", -1)) != slot:
			continue
		var handles = side.get("handles", null)
		if not (handles is Array or handles is PackedInt64Array):
			continue
		for i in mini(handles.size(), host.DOSSIER_SIDE_ARMY_CAP):
			var detail = host._dossier_army(int(handles[i]))
			if detail.is_empty():
				continue
			out.append({
				"id": int(handles[i]),
				"cells": {
					"name": {"text": host.army_name(detail)},
					"heads": {"text": host._count(detail.get("headcount", 0)),
						"sort": float(detail.get("headcount", 0))},
					"attack": {"text": "%.1f" % host._raw_q16(detail.get("attack_q16", 0))},
					"owner": {"text": host.country_name(slot)},
				},
			})
