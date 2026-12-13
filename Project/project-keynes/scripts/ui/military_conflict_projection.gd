extends RefCounted

## Builds war, front, and peace views from published reports.


static func war_cards(owner: MilitaryViewModel) -> Array:
	var cards: Array = []
	for raw in MilitaryViewModel._as_array(owner._snapshot.get("wars", null)):
		cards.append(owner.war_card(MilitaryViewModel._as_dict(raw)))
	return cards


## 战争章节只放索引：在打谁、打了多久、战争分怎么来的、周边有哪些邻国可以开战。
## 条款草稿与占领格勾选在议和面板自己的模型里（MilitaryPeaceViewModel），
## 会战记录在军务档案里，所以这里不再预取 ceded / log。
static func war_model(owner: MilitaryViewModel, selected: int) -> Dictionary:
	var wars := owner.war_cards()
	var current: Dictionary = {}
	for war in wars:
		if int(war.id) == selected:
			current = war
	if current.is_empty() and not wars.is_empty():
		current = wars[0]
	return {
		"ok": true,
		"wars": wars,
		"selected": int(current.get("id", 0)),
		"declare": owner.declare_candidates(),
		"fronts": owner.front_rows(int(current.get("id", -1))),
		"front_source": owner._front_queried,
	}



static func war_card(owner: MilitaryViewModel, war: Dictionary) -> Dictionary:
	var my_slot := int(owner._snapshot.get("country_slot", -1))
	# A card without the country slot (older fixture shapes) is the player's own
	# war as the attacker; anything else is compared against the slot only, so a
	# missing slot never silently flips which side is "us".
	var attacker := int(war.get("attacker_slot", -1)) == my_slot
	if my_slot < 0 and not war.has("attacker_slot"):
		attacker = bool(war.get("attacker", true))
	var enemy_slot := int(war.get("defender_slot" if attacker else "attacker_slot",
		war.get("enemy_slot", -1)))
	# `score_q16` from C++ is already points * 65536 (e.g. +6 pts = 6 * 65536),
	# NOT a 0..1 ratio; do not multiply by 100 again.
	var score := float(war.get("score_q16", 0)) / MilitaryViewModel.Q16
	var parts: Array = []
	var raw_parts := MilitaryViewModel._as_dict(war.get("score_parts", null))
	if not raw_parts.is_empty():
		for spec in [["battle", "会战", &"military.war.battle"],
				["occupation", "占领", &"military.plan.target"],
				["annihilation", "歼灭", &"military.army.attack"],
				["attrition", "损耗", &"military.army.defense"]]:
			var raw_v := float(raw_parts.get(String(spec[0]), 0.0))
			var value := raw_v / MilitaryViewModel.Q16
			parts.append({"id": String(spec[0]), "label": String(spec[1]), "icon": spec[2],
				"value": clampf(value / 40.0, -1.0, 1.0), "text": "%+.0f" % value})
	var days := maxi(0, owner._day - int(war.get("start_day", owner._day)))
	var our_losses := int(war.get("attacker_losses" if attacker else "defender_losses", 0))
	var enemy_losses := int(war.get("defender_losses" if attacker else "attacker_losses", 0))
	var our_slot := int(war.get("attacker_slot" if attacker else "defender_slot", -1))
	var engagement := owner.engagement_between(our_slot, int(enemy_slot), int(war.get("war_id", -1)))
	return {
		"id": int(war.get("war_id", 0)),
		"enemy_name": owner.country_name(enemy_slot),
		"role": "进攻方" if attacker else "防守方",
		"days": days,
		"score": score,
		"score_text": "%+.0f" % score,
		"score_parts": parts,
		"our_losses": our_losses,
		"enemy_losses": enemy_losses,
		"losses_text": "我方伤亡 %s · 敌方伤亡 %s" % [MilitaryViewModel._count(our_losses), MilitaryViewModel._count(enemy_losses)],
		"fully_occupied": bool(war.get("fully_occupied", false)),
		"engagement": engagement,
		"battle": not engagement.is_empty() and bool(engagement.get("battle", false)),
	}


## ── fronts & battles (military_core engagements / front_edges) ───────────

## Live engagements as rows. `zone_a`/`zone_b` come from the probe in the
## controller (the native table is not exported), region names from Country.
static func engagement_rows(owner: MilitaryViewModel) -> Array:
	var rows: Array = []
	for raw in MilitaryViewModel._as_array(owner._snapshot.get("engagements", null)):
		var row := MilitaryViewModel._as_dict(raw)
		var progress := MilitaryViewModel._ratio(row.get("progress_q16", 0))
		var days := maxi(0, owner._day - int(row.get("start_day", owner._day)))
		var attacker := int(row.get("attacker_slot", -1))
		var player := int(owner._snapshot.get("country_slot", -1))
		var side := "进攻方"
		if player >= 0 and attacker >= 0:
			if player == attacker:
				side = "我方进攻"
			elif player == int(row.get("defender_slot", -1)):
				side = "敌方进攻"
		var label := String(row.get("battle_label", ""))
		rows.append({
			"war_id": int(row.get("war_id", -1)),
			"cell_a": int(row.get("cell_a", -1)),
			"cell_b": int(row.get("cell_b", -1)),
			"attacker_slot": attacker,
			"defender_slot": int(row.get("defender_slot", -1)),
			"progress": progress,
			"progress_text": "%s %d%%" % [side, int(round(progress * 100.0))] if row.has("progress_q16") else "交战中",
			"days": days,
			"days_text": "已接战 %d 日" % days if days > 0 else "今日接战",
			"battle": bool(row.get("battle", false)),
			"label": label if not label.is_empty() else "%s ↔ %s" % [
				String(row.get("zone_a", owner.cell_name(int(row.get("cell_a", -1))))),
				String(row.get("zone_b", owner.cell_name(int(row.get("cell_b", -1)))))],
			"attacker_name": owner.country_name(attacker),
			"zone_a": String(row.get("zone_a", owner.cell_name(int(row.get("cell_a", -1))))),
			"zone_b": String(row.get("zone_b", owner.cell_name(int(row.get("cell_b", -1))))),
		})
	return rows



static func engagement_between(owner: MilitaryViewModel, slot_a: int, slot_b: int, war_id: int = -1) -> Dictionary:
	for row in owner.engagement_rows():
		if war_id >= 0 and row.war_id != war_id:
			# Older single-war fixtures have no identity column. Never guess in a multi-war frame.
			if row.war_id >= 0 or MilitaryViewModel._as_array(owner._snapshot.get("wars")).size() != 1:
				continue
		var attacker := int(row.attacker_slot)
		var defender := int(row.defender_slot)
		if (attacker == slot_a and defender == slot_b) \
				or (attacker == slot_b and defender == slot_a):
			return row
	return {}


## Country snapshots carry one canonical edge per contact. Only legacy
## snapshots missing the field may use the render probe; an empty array is valid.
static func front_rows(owner: MilitaryViewModel, war_id: int = -1) -> Array:
	owner._front_queried = false
	var keys = owner._snapshot.get("front_edge_keys")
	var progress = owner._snapshot.get("front_edge_progress", PackedByteArray())
	var wars = owner._snapshot.get("front_edge_wars", PackedInt32Array())
	if not owner._snapshot.has("front_edge_keys") and owner._player_controller != null \
			and owner._player_controller.has_method("military_front_probe"):
		var probe = owner._player_controller.call("military_front_probe")
		if not probe is Dictionary or probe.get("ok") != true or not owner.same_frame(probe):
			return []
		keys = probe.get("keys")
		progress = probe.get("progress", PackedByteArray())
	if not (keys is PackedInt32Array and progress is PackedByteArray and wars is PackedInt32Array):
		return []
	if (owner._snapshot.has("front_edge_wars") and wars.size() != keys.size()) \
			or (not progress.is_empty() and progress.size() != keys.size()):
		return []
	var ids = owner._snapshot.get("front_edge_ids", PackedInt64Array())
	if owner._snapshot.has("front_edge_ids"):
		if not ids is PackedInt64Array or ids.size() != keys.size() or wars.size() != keys.size():
			return []
		var linked := {}
		for index in ids.size():
			if ids[index] <= 0 or linked.get(ids[index], wars[index]) != wars[index]:
				return []
			linked[ids[index]] = wars[index]
	var legacy_wars := MilitaryViewModel._as_array(owner._snapshot.get("wars"))
	var inferred := -1
	if legacy_wars.size() == 1:
		inferred = int(MilitaryViewModel._as_dict(legacy_wars[0]).get("war_id", -1))
	owner._front_queried = true
	var by_front := {}
	for i in keys.size():
		var war := int(wars[i]) if not wars.is_empty() else inferred
		if war_id >= 0 and war_id != war:
			continue
		var key := int(keys[i])
		var cell := key / 6
		var zone := owner.zone_name(cell)
		var id := str(ids[i]) if not ids.is_empty() else "%d:%s" % [war, zone]
		if not by_front.has(id):
			by_front[id] = {"id": id, "front_id": int(ids[i]) if not ids.is_empty() else 0,
				"war_id": war, "zone": zone, "cell": cell,
				"edge_key": key, "edges": 0, "engaged_edges": 0, "engaged_share": 0.0, "text": "对峙"}
		var row: Dictionary = by_front[id]
		row.edges += 1
		if i < progress.size() and progress[i] != 255:
			# The byte is relative to that edge's attacker. It must never become
			# an aggregate measure of our territorial advance.
			if row.engaged_edges == 0:
				row.edge_key = key
				row.cell = cell
			row.engaged_edges += 1
	var out: Array = by_front.values()
	for row in out:
		if row.engaged_edges > 0:
			row.engaged_share = float(row.engaged_edges) / row.edges
			row.text = "交战 %d / %d 处" % [row.engaged_edges, row.edges]
	out.sort_custom(func(a, b): return int(a.edges) > int(b.edges) if a.edges != b.edges else a.id < b.id)
	return out if war_id >= 0 else out.slice(0, MilitaryViewModel.MAX_FRONT_ROWS)


## ── battle log (native event ring 40–47) ─────────────────────────────────
static func war_log(owner: MilitaryViewModel, war_id: int = -1) -> Array:
	# The native country frame is newest first and already excludes other countries.
	# Select the war before truncation; do not poll a later world or mutate the snapshot.
	var rows: Array = []
	for raw in MilitaryViewModel._as_array(owner._snapshot.get("war_events")):
		var event := MilitaryViewModel._as_dict(raw)
		if war_id >= 0 and int(event.get("war_id", -1)) != war_id:
			continue
		if event.get("type") not in [MilitaryViewModel.EVENT_BATTLE_RESOLVED, MilitaryViewModel.EVENT_ARMY_DESTROYED,
				MilitaryViewModel.EVENT_CELL_CONTROL_CHANGED, MilitaryViewModel.EVENT_CONVOY_INTERCEPTED]:
			continue
		rows.append(owner._event_row(event))
		if rows.size() >= MilitaryViewModel.MAX_LOG_ROWS:
			break
	return rows


static func _event_row(owner: MilitaryViewModel, event: Dictionary) -> Dictionary:
	var event_type := int(event.type)
	var cell := int(event.cell)
	var team := ""
	var text := ""
	match event_type:
		MilitaryViewModel.EVENT_WAR_DECLARED:
			text = "%s 向 %s 宣战" % [owner.country_name(int(event.i0)), owner.country_name(int(event.i1))]
		MilitaryViewModel.EVENT_WAR_ENDED:
			text = "战争结束：%s" % ("吞并" if int(event.i0) == 2 else "和约")
			if int(event.i1) > 0:
				text += "，割地 %d 格" % int(event.i1)
		MilitaryViewModel.EVENT_BATTLE_RESOLVED:
			var winner := int(event.i0)
			var loser := int(event.i1)
			team = "我方" if winner == int(owner._snapshot.get("country_slot", -1)) else "敌方"
			text = "%s 于 %s 击退 %s，败方损失 %s 人" % [owner.country_name(winner), owner.zone_name(cell),
				owner.country_name(loser), MilitaryViewModel._count(event.value)]
		MilitaryViewModel.EVENT_CELL_CONTROL_CHANGED:
			text = "%s 被 %s 占领" % [owner.zone_name(cell), owner.country_name(int(event.i0))]
		MilitaryViewModel.EVENT_ARMY_DESTROYED:
			text = "%s 的部队在 %s 被歼灭（%s 人）" % [owner.country_name(int(event.i1)),
				owner.zone_name(cell), MilitaryViewModel._count(event.value)]
		MilitaryViewModel.EVENT_CONVOY_INTERCEPTED:
			text = "%s 的车队在 %s 被截（货值 %s）" % [owner.country_name(int(event.i1)),
				owner.zone_name(cell), MilitaryViewModel._money_text(event.value)]
		_:
			text = String(event.get("text", ""))
	return {
		"id": int(event.get("id", 0)),
		"day": int(event.get("day", 0)),
		"type": event_type,
		"text": text,
		"detail": "已计分" if event.get("scored_battle", false) else "",
		"war_id": int(event.get("war_id", -1)),
		"team": team,
		"kind": {"42": "会战", "43": "占领", "44": "歼灭", "46": "截击"}.get(str(event_type), "战事"),
		"cell": cell,
	}


## Eligibility and target identities travel together. Never rebuild a missing
## action list from the territory mirror, local counts or a second query.
static func declare_candidates(owner: MilitaryViewModel) -> Array:
	var snap := owner._snapshot
	var pub := MilitaryViewModel._as_dict(snap.get("declarations"))
	if not pub.get("rows") is Array or owner._country_handle == 0 \
			or snap.get("country") != owner._country_handle:
		return []
	for key in ["country", "published_day", "published_revision"]:
		if not pub.get(key) is int or pub[key] != snap.get(key):
			return []
	var rows: Array = []
	var slots := {}
	var handles := {}
	for raw in pub.rows:
		var row := MilitaryViewModel._as_dict(raw)
		if not row.get("can_declare") is bool or not row.get("reason") is String \
				or not row.get("war") is bool or not row.get("truce_until") is int \
				or not row.get("handle") is int or not row.get("slot") is int \
				or not row.get("cells") is int or not row.get("capital_cell") is int:
			return []
		var slot: int = row.slot
		var handle: int = row.handle
		var code: String = row.reason
		if slot < 0 or slots.has(slot) or handle == owner._country_handle \
				or (handle != 0 and (handles.has(handle) or (handle & 0xffffffff) != slot)) \
				or (row.can_declare and (handle == 0 or not code.is_empty())) \
				or (not row.can_declare and code.is_empty()):
			return []
		slots[slot] = true
		handles[handle] = true
		var label := String(owner._country_names.get(slot, ""))
		if label.is_empty():
			label = CountryMapQuery.country_name(owner._country_facade(), handle)
		var display := row.duplicate()
		display.id = handle if handle != 0 else -1 - slot
		display.name = label if not label.is_empty() else "未命名国家"
		display.capital = owner.cell_name(row.capital_cell) if row.capital_cell >= 0 else ""
		display.reason_code = code
		match code:
			"war_already_active": display.reason = "正在交战"
			"war_truce_active": display.reason = "停战至%s" % WorldClock.date_text_for_day(row.truce_until)
			"war_no_soldiers": display.reason = "尚无常备兵力"
			"war_bad_opponent": display.reason = "暂时无法对这个国家宣战"
		rows.append(display)
	rows.sort_custom(func(a, b):
		if a.can_declare != b.can_declare:
			return a.can_declare
		return a.cells > b.cells if a.cells != b.cells else a.slot < b.slot)
	return rows


static func _region_map(owner: MilitaryViewModel) -> Dictionary:
	return _scan_regions(owner)


## 会话地图：模型显式给的优先，其次 fixture 的 `current_map()`。
static func _map(owner: MilitaryViewModel):
	if owner._map_obj != null:
		return owner._map_obj
	return CountryMapQuery.map_of(owner._generator)


## Legacy view-model accessors read the same publication, not a second map.
static func _scan_regions(owner: MilitaryViewModel) -> Dictionary:
	var regions := {}
	for row in declare_candidates(owner):
		regions[row.slot] = {"cells": row.cells, "adjoining": row.get("adjoining", false)}
	return regions


## The six neighbour indices of a cell (seam wrapped). MapData owns the layout;
## military_front_layer uses the same packed array (cell * 6 + direction).
static func _neighbor_offsets(owner: MilitaryViewModel, neighbors: PackedInt32Array, cell: int) -> Array:
	var offsets: Array = []
	var base := cell * 6
	if neighbors.size() < base + 6:
		return offsets
	for direction in range(6):
		var neighbor := int(neighbors[base + direction])
		if neighbor >= 0:
			offsets.append(neighbor - cell)
	return offsets


static func _war_status(owner: MilitaryViewModel, slot: int) -> Dictionary:
	for row in declare_candidates(owner):
		if row.slot == slot:
			return row
	return {"war": false, "truce_until": -1, "can_declare": false, "reason": "宣战资格暂不可用"}


static func _handle_for_slot(owner: MilitaryViewModel, slot: int) -> int:
	var key := "handle_%d" % slot
	if owner._neighbor_cache.has(key):
		return int(owner._neighbor_cache[key])
	var section := MilitaryViewModel._as_dict(owner._model.get("military", null))
	var handles: Dictionary = MilitaryViewModel._as_dict(section.get("country_handles", null))
	var handle := CountryMapQuery.handle_for_slot(owner._owner_map(), slot,
		owner._country_facade(), handles, owner._slot_first_cells())
	owner._neighbor_cache[key] = handle
	return handle


## 槽位 → 该国领土首格。句柄只能按「拿一个格去问 Country」解析，所以这张表必须
## 一次扫完并缓存：每个槽位重扫一遍归属镜像在十万格地图上是平方级开销。
static func _slot_first_cells(owner: MilitaryViewModel) -> Dictionary:
	if owner._neighbor_cache.has("__slot_cells__"):
		return owner._neighbor_cache["__slot_cells__"]
	var cells := CountryMapQuery.first_cell_by_slot(owner._owner_map())
	owner._neighbor_cache["__slot_cells__"] = cells
	return cells


## 玩家自己在这个会话里的槽位。军事快照最权威；军事机构未接通时退回句柄低 32 位
## 的编码（`make_handle = generation << 32 | slot`），这里只用于排除本国。
static func _player_slot(owner: MilitaryViewModel) -> int:
	var slot := int(owner._snapshot.get("country_slot", -1))
	if slot >= 0:
		return slot
	return CountryMapQuery.slot_of_handle(owner._country_handle)



static func _capital_name(owner: MilitaryViewModel, handle: int) -> String:
	if handle == 0:
		return ""
	var facade = owner._country_facade()
	if facade == null or not facade.has_method("snapshot"):
		return ""
	var snapshot = facade.call("snapshot", handle)
	if not (snapshot is Dictionary) or not bool((snapshot as Dictionary).get("ok", false)):
		return ""
	return owner.cell_name(int((snapshot as Dictionary).get("cell", -1)))


## ── occupied cells for the peace draft (design §12.3) ───────────────────

## Cells of the war's enemy that we currently control. Native
## `get_military_control_snapshot()` carries no owner column, so the owner comes
## from Country's territory map (same seam as declare_candidates).
static func ceded_cells(owner: MilitaryViewModel, war: Dictionary, checked: Dictionary = {}) -> Dictionary:
	if war.is_empty():
		return {"rows": [], "cells": [], "total": 0, "checked": 0}
	var my_slot := int(owner._snapshot.get("country_slot", -1))
	var attacker := int(war.get("attacker_slot", -1)) == my_slot
	var enemy_slot := int(war.get("defender_slot" if attacker else "attacker_slot", -1))
	var control := MilitaryViewModel._as_dict(owner._snapshot.get("control", null))
	# 原生国家快照不带 control 段（它只在自己的 country_snapshot 里），生产环境要
	# 问一次军事 facade：否则议和窗口的割地候选永远是空的。
	if control.is_empty() and owner._facade != null and owner._facade.has_method("control_snapshot"):
		control = MilitaryViewModel._as_dict(owner._facade.call("control_snapshot"))
		if not owner.same_frame(control):
			control = {}
	var cells = control.get("cells", PackedInt32Array())
	var slots = control.get("controller_slots", PackedInt32Array())
	if not (cells is PackedInt32Array) or not (slots is PackedInt32Array) \
			or cells.size() != slots.size():
		return {"rows": [], "cells": [], "total": 0, "checked": 0}
	var owners = owner._owner_map()
	var rows: Array = []
	var selected: Array = []
	for i in range(cells.size()):
		if int(slots[i]) != my_slot:
			continue
		var cell := int(cells[i])
		# No owner column in the control snapshot: keep the cell when Country
		# cannot say whose it is either, rather than silently dropping the term.
		if enemy_slot >= 0 and cell < owners.size() and int(owners[cell]) != enemy_slot:
			continue
		var is_checked := bool(checked.get(cell, true))
		if is_checked:
			selected.append(cell)
		var owner_label := owner._owner_label(cell, owners)
		rows.append({
			"id": cell,
			"cell": cell,
			"label": owner.cession_label(cell, owners),
			"note": ("原属%s" % owner_label) if not owner_label.is_empty() else "",
			"tooltip": "%s · 我方占领\n勾选后写进和议条款" % owner.zone_name(cell),
		})
	return {"rows": rows, "cells": selected, "total": rows.size(), "checked": selected.size()}



static func _owner_map(owner: MilitaryViewModel) -> PackedInt32Array:
	if owner._neighbor_cache.has("__owners__"):
		return owner._neighbor_cache["__owners__"]
	var owners := CountryMapQuery.owner_map(owner._generator, owner._model, owner._map())
	owner._neighbor_cache["__owners__"] = owners
	return owners


## One occupied cell of the peace draft. The region name alone repeats for every
## cell of a region, so the cell's own name is what tells them apart; the index
## only shows up when neither the generator nor Country can name it.
static func cession_label(owner: MilitaryViewModel, cell: int, owners: PackedInt32Array) -> String:
	var zone := owner.zone_name(cell)
	var settlement := owner.settlement_name(cell)
	if settlement.is_empty():
		return zone
	if zone.ends_with(settlement):
		return zone
	return "%s · %s" % [zone, settlement]



static func _owner_label(owner: MilitaryViewModel, cell: int, owners: PackedInt32Array) -> String:
	if owners.is_empty() or cell < 0 or cell >= owners.size() or int(owners[cell]) < 0:
		return ""
	return owner.country_name(int(owners[cell]))


## Preview of a peace draft. The native evaluator is authoritative; the local
## estimate is only used when the facade is absent (tests, old saves).
static func evaluate_peace(owner: MilitaryViewModel, war_id: int, war_score: float, terms: Array) -> Dictionary:
	if terms.is_empty():
		return {"ok": true, "price": 0.0, "band": -1}
	if owner._facade != null and owner._facade.has_method("evaluate_peace"):
		var result = owner._facade.call("evaluate_peace", war_id, owner._country_handle, terms)
		if owner.snapshot().has("published_day") and (not result is Dictionary or not owner.same_frame(result) or not result.has("price")):
			return {"ok": false, "reason": "战况已更新，请刷新议和条件。", "band": -1}
		if result is Dictionary and result.has("price"):
			var band := ["low", "mid", "high"].find(String(result.get("band", "low")))
			return {"ok": bool(result.get("ok", false)), "price": float(result.price),
				"band": maxi(band, 0), "reason": String(result.get("reason", ""))}
	var price := 0.0
	for term_value in terms:
		var term := MilitaryViewModel._as_dict(term_value)
		match String(term.get("kind", "")):
			"annex":
				price += 100.0
			"lump_sum":
				price += float(term.get("amount", 0.0)) / 2000.0
			"installments":
				price += float(term.get("amount", 0.0)) * float(term.get("n", 0)) / 2600.0
			"ceding":
				price += float(term.get("n", 0)) * 2.0
	var available := maxf(0.0, war_score)
	var band := 0
	if available > 0.0:
		band = 2 if price <= available * 0.6 else (1 if price <= available else 0)
	return {"ok": true, "price": price, "band": band}
