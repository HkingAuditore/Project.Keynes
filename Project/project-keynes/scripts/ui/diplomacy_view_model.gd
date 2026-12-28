extends RefCounted
class_name DiplomacyViewModel

## 外交章的只读视图模型：已发现国家的名录与单国档案。
##
## 国家壳、军事快照、领土镜像都是 CountryViewModel 已经装好的那几份；国名、地名和战争
## 卡走 `MilitaryViewModel`。能否签约、宣战由后台判定，这里只读结论。
## 各区的排版见 `DiplomacyProjection`，中文对照见 `DiplomacyText`。
##
## 迷雾规则（与 `VisionSolver.fog_state` 同一条降级规则）：任一格已探索即视为
## 「已发现」；`fog_solved == false`（视野未解算 / 测试挂载）时按全通处理。
## 已发现但当前无通视的国家标「已探明」，只此一个区别——不另造第二套迷雾模型。

const MilitaryViewModelScript = preload("res://scripts/ui/military_view_model.gd")
const CountryMapQueryScript = preload("res://scripts/ui/country_map_query.gd")
const WarPresentation = preload("res://scripts/ui/diplomacy_war_presentation.gd")
const BorderLayer = preload("res://scripts/rendering/country_border_layer.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")
const EconomyIntel = preload("res://scripts/ui/diplomacy_economy_intel.gd")

const MONEY_SCALE := 10000.0
const ERA_LABELS: Array[String] = ["石器", "农耕", "王国", "帝国", "探索", "启蒙",
	"蒸汽", "电气", "原子", "信息", "智能"]
var _model: Dictionary = {}
var _vm = null
var _generator = null
## 会话地图（`MapData`）：领土镜像 / 视野 / 邻接都从它读，优先级见 `_map()`。
var _map_obj = null
var _country_facade = null
var _military_facade = null
var _economy_facade = null
var _player_controller = null
var _country_handle := 0
var _player_slot := -1
var _day := -1
var _available := false
var _reason := ""
var _military_available := false
var _military_reason := ""

## 名单按「日 / 国家代际 / 视野修订 / 本国槽位」缓存：一次刷新只扫一遍地图，
## 之后同一帧里多处取名单都是免费读。
var _session_signature := ""
var _roster_signature := ""
var _roster: Array = []
var _row_by_id: Dictionary = {}
var _row_by_handle: Dictionary = {}
var _owners := PackedInt32Array()
var _settlement_names_cache: Dictionary = {}
var _settlement_names_day := -2
var _handle_by_slot: Dictionary = {}
var _war_entries: Array = []
var _war_entries_signature := ""
var _sheet_cache: Dictionary = {}
var _economy_summary_cache: Dictionary = {}
var _player_prices_cache: Dictionary = {}
var _player_prices_loaded := false
var _partner_trade_cache: Dictionary = {}
var _partner_trade_loaded := false
var _market_cache: Dictionary = {}


func configure(model: Dictionary) -> void:
	_model = model if model != null else {}
	var section := _as_dict(_model.get("diplomacy", null))
	_generator = section.get("generator", _model.get("generator", null))
	_map_obj = section.get("map", _model.get("map", null))
	_country_facade = section.get("country_facade", _model.get("country_facade", null))
	_military_facade = section.get("military_facade", null)
	_economy_facade = section.get("economy_facade", _model.get("economy_facade", null))
	if _economy_facade == null and _generator != null and _generator.has_method("get_economy_facade"):
		_economy_facade = _generator.get_economy_facade()
	_country_handle = int(section.get("country_handle", _model.get("country_handle", 0)))
	_day = int(section.get("day", _model.get("current_day", -1)))
	_available = bool(section.get("available", false))
	_reason = String(section.get("reason", ""))
	_military_available = bool(section.get("military_available", false))
	_military_reason = String(section.get("military_reason", ""))
	if _vm == null:
		_vm = MilitaryViewModelScript.new()
	_vm.configure(_model)
	_vm.set_player_controller(_player_controller)
	_player_slot = _resolve_player_slot()
	_session_signature = _signature_now()


func set_player_controller(controller) -> void:
	_player_controller = controller
	if _vm != null:
		_vm.set_player_controller(controller)


func available() -> bool:
	return _available


func reason() -> String:
	return _reason if not _reason.is_empty() else "外交档案暂不可用"

func military_available() -> bool:
	return _military_available and _vm != null and _vm.available()

func military_reason() -> String:
	return _military_reason if not _military_reason.is_empty() else "暂无军情"

## 内层军事视图模型。战事与割地候选都从它来，面板不另建一份。
func view_military():
	return _vm

func country_handle() -> int:
	return _country_handle

func day() -> int:
	return _day

# ── 国家 ─────────────────────────────────────────────────────────────────

## 名录与选中国家。选中的国家还没进名录时退到第一行。
func directory(selected: int) -> Dictionary:
	var rows := roster()
	if rows.is_empty():
		return {"rows": [], "selected": 0, "sheet": {}, "empty": roster_empty_text()}
	var current := selected if not _row(selected).is_empty() else int(rows[0].id)
	return {"rows": rows, "selected": current, "sheet": country_sheet(current), "empty": ""}

## 名录行。已发现国家、排除本国。
func roster() -> Array:
	if not _available:
		return []
	if _session_signature == _roster_signature:
		return _roster
	_rebuild_roster(_session_signature)
	return _roster

func roster_empty_text() -> String:
	if _generator == null:
		return "暂无外交记录"
	if _owners.is_empty():
		return "尚未读到领土归属"
	return "尚未接触任何国家"

func _signature_now() -> String:
	var generation := 0
	if _country_facade != null and _country_facade.has_method("report"):
		var report = _country_facade.call("report")
		if report is Dictionary:
			generation = int((report as Dictionary).get("generation", 0))
	var vision := 0
	var map = _map()
	if map != null:
		vision = int(map.get("vision_revision"))
	# 同一天内也会有新的发布（命令生效、来使到达），日期相同不代表内容相同。
	var published := hash([_vm.snapshot().get("publication_id"), _vm.snapshot().get("diplomacy"),
		_vm.snapshot().get("truces")]) if _vm != null and _vm.available() else 0
	return "%d|%d|%d|%d|%d" % [_day, generation, vision, _player_slot, published]

func _rebuild_roster(signature: String) -> void:
	_roster_signature = signature
	_roster = []
	_row_by_id.clear()
	_row_by_handle.clear()
	_handle_by_slot.clear()
	_sheet_cache.clear()
	_economy_summary_cache.clear()
	_player_prices_cache.clear()
	_player_prices_loaded = false
	_partner_trade_cache.clear()
	_partner_trade_loaded = false
	_market_cache.clear()
	_war_entries_signature = ""
	_owners = CountryMapQueryScript.owner_map(_generator, _model, _map())
	if _owners.is_empty():
		return
	var map = _map()
	var fog_solved := map != null and bool(map.get("fog_solved"))
	var visible := PackedByteArray()
	var explored := PackedByteArray()
	if map != null:
		var visible_value = map.get("visible_arr")
		if visible_value is PackedByteArray:
			visible = visible_value
		var explored_value = map.get("explored_arr")
		if explored_value is PackedByteArray:
			explored = explored_value
	# 单遍统计每个槽位的格数 / 通视 / 已探明 / 代表格。O(格数)，且只在签名变化时发生。
	var stats := {}
	for cell in range(_owners.size()):
		var slot := int(_owners[cell])
		if slot < 0:
			continue
		var entry: Dictionary = {}
		if stats.has(slot):
			entry = stats[slot]
		else:
			entry = {"cells": 0, "visible": 0, "explored": 0, "first": cell}
			stats[slot] = entry
		entry.cells = int(entry.cells) + 1
		if cell < visible.size() and int(visible[cell]) != 0:
			entry.visible = int(entry.visible) + 1
		if cell < explored.size() and int(explored[cell]) != 0:
			entry.explored = int(entry.explored) + 1
	var borders := {}
	if _player_slot >= 0:
		borders = CountryMapQueryScript.border_edge_counts(_owners,
			CountryMapQueryScript.neighbors_of(_generator, _map()), _player_slot)
	var slots: Array = stats.keys()
	slots.sort()
	for slot_value in slots:
		var slot := int(slot_value)
		if slot == _player_slot:
			continue
		var entry: Dictionary = stats[slot]
		# 已探索才算「已发现」。视野未解算（fog_solved == false）时全员列入。
		if fog_solved and int(entry.explored) <= 0:
			continue
		_roster.append(_roster_row_for(slot, entry, borders))
	_roster.sort_custom(_compare_rows)
	for row in _roster:
		_row_by_id[int(row.id)] = row
		if int(row.handle) != 0:
			_row_by_handle[int(row.handle)] = row

## 交战 → 来使等候 → 接壤 → 好感偏离大。同分按槽位稳定排序，刷新时行的顺序不会跳。
static func _compare_rows(a: Dictionary, b: Dictionary) -> bool:
	for key in [func(r): return String(_as_dict(r.relation).get("state", "")) == "war",
			func(r): return int(_as_dict(r.diplomacy).get("envoys", 0)) > 0, func(r): return bool(r.adjacent)]:
		if key.call(a) != key.call(b):
			return key.call(a)
	var left := absi(int(_as_dict(a.diplomacy).get("opinion", 0)))
	var right := absi(int(_as_dict(b.diplomacy).get("opinion", 0)))
	return left > right if left != right else int(a.slot) < int(b.slot)

func _roster_row_for(slot: int, entry: Dictionary, borders: Dictionary) -> Dictionary:
	var first_cell := int(entry.first)
	var handle := _handle_for_slot(slot, first_cell)
	var summary := _cell_summary(first_cell)
	var display_name := String(summary.get("country_name", "")).strip_edges()
	if display_name.is_empty():
		display_name = CountryMapQueryScript.country_name(_country_facade, handle)
	if display_name.is_empty():
		display_name = "第 %d 国" % (slot + 1)
	var era := -1
	if handle != 0 and _country_facade != null \
			and _country_facade.has_method("current_era_index"):
		era = int(_country_facade.call("current_era_index", handle))
	var econ := _economy_summary(handle)
	var row := {
		"id": handle if handle != 0 else -1 - slot,
		"slot": slot,
		"handle": handle,
		"name": display_name,
		"cells": int(entry.cells),
		"explored_cells": int(entry.explored),
		"visible_cells": int(entry.visible),
		"contact": "visible" if int(entry.visible) > 0 else "explored",
		"adjacent": borders.has(slot),
		"border_edges": int(borders.get(slot, 0)),
		"era": era,
		"era_label": era_label(era),
		"has_economy": bool(econ.get("available", false)),
		"population": int(econ.get("population", 0)),
		"gdp_annual": int(econ.get("gdp_annual", 0)),
		"technology_count": int(summary.get("technology_count", 0)),
		"territory_count": int(summary.get("territory_count", int(entry.cells))),
		"capital_cell": first_cell,
		"relation": _relation_for_slot(slot),
		"diplomacy": _diplomacy_for_slot(slot),
	}
	# 门控在行上先算好，名录与档案读同一个结论（不重复问运行期）。
	var gate := _declare_gate_for_row(row)
	row["can_declare"] = bool(gate.get("enabled", false))
	row["declare_reason"] = String(gate.get("reason", ""))
	row["color"] = BorderLayer.country_color(slot, _player_slot, UITokens.DOSSIER_BRASS)
	row["badges"] = DiplomacyProjection.badges(row.diplomacy, row.relation, _day)
	return row

func _row(row_id: int) -> Dictionary:
	if row_id == 0:
		return {}
	if _row_by_id.is_empty():
		for row in roster():
			_row_by_id[int(row.id)] = row
	return _as_dict(_row_by_id.get(row_id, null))

func _row_for_handle(handle: int) -> Dictionary:
	if handle == 0:
		return {}
	if _row_by_handle.is_empty():
		for row in roster():
			if int(row.handle) != 0:
				_row_by_handle[int(row.handle)] = row
	return _as_dict(_row_by_handle.get(handle, null))

## 单国档案。军事读数只在这里取——名录行不带，避免四十国 × 全局扫描。
func country_sheet(row_id: int) -> Dictionary:
	if not _available:
		return {"ok": false, "reason": reason()}
	var row := _row(row_id)
	if row.is_empty():
		return {"ok": false, "reason": "该国不在外交名录中。"}
	var key := "sheet_%d_%d" % [row_id, _day]
	if _sheet_cache.has(key):
		return _sheet_cache[key]
	var sheet := _build_sheet(row)
	_sheet_cache[key] = sheet
	return sheet

func _build_sheet(row: Dictionary) -> Dictionary:
	var handle := int(row.handle)
	var summary := _cell_summary(int(row.capital_cell))
	var territory := int(summary.get("territory_count", int(row.cells)))
	var technology := int(summary.get("technology_count", int(row.technology_count)))
	var cash := int(summary.get("cash", 0))
	var soldiers := -1
	var posts := 0
	var barracks := 0
	var armies := 0
	if military_available() and handle != 0 and _military_facade != null \
			and _military_facade.has_method("country_snapshot"):
		var snapshot = _military_facade.call("country_snapshot", handle)
		if snapshot is Dictionary and bool((snapshot as Dictionary).get("ok", false)):
			soldiers = int((snapshot as Dictionary).get("soldiers_total", 0))
			posts = int((snapshot as Dictionary).get("post_count", 0))
			barracks = _as_array((snapshot as Dictionary).get("barracks", [])).size()
			if _military_facade.has_method("armies"):
				armies = _as_array(_military_facade.call("armies", handle)).size()
	var facts: Array = [
		{"id": "territory", "title": "领土", "value": "%d 格" % territory,
			"subtitle": "已探明 %d" % int(row.explored_cells),
			"icon": "metric.territory", "accent": UITokens.ACCENT},
		{"id": "technology", "title": "科技", "value": "%d 项" % technology,
			"icon": "country.technology", "accent": UITokens.CLIMATE},
		{"id": "era", "title": "纪元", "value": String(row.era_label),
			"icon": "system.calendar", "accent": UITokens.ACCENT},
	]
	if soldiers >= 0:
		facts.append({"id": "soldiers", "title": "兵力",
			"value": _count(soldiers),
			"subtitle": ("%d 支野战军" % armies) if armies > 0 else "",
			"icon": "military.army.attack",
			"accent": UITokens.RISK if soldiers > _player_soldiers() else UITokens.ACCENT})
		facts.append({"id": "barracks", "title": "兵营", "value": "%d 座" % barracks,
			"subtitle": ("兵额 %s" % _count(posts)) if posts > 0 else "",
			"icon": "military.plan.barracks", "accent": UITokens.ACCENT})
	else:
		facts.append({"id": "soldiers", "title": "兵力", "value": "未见其境",
			"icon": "military.army.attack", "accent": UITokens.ACCENT})
	facts.append({"id": "cash", "title": "国库", "value": _money_text(cash),
		"money": true, "icon": "metric.treasury", "accent": UITokens.RESOURCE})
	var econ := _economy_summary(handle)
	return {
		"ok": true,
		"id": int(row.id),
		"handle": handle,
		"slot": int(row.slot),
		"name": String(row.name),
		"contact": String(row.contact),
		"contact_text": "通视" if String(row.contact) == "visible" else "已探明",
		"era_label": String(row.era_label),
		"economy": econ,
		"kpis": EconomyIntel.build_kpis(String(row.era_label), econ, soldiers, technology, cash),
		"facts": facts,
		"compare": EconomyIntel.compare_bars(row, int(_model.get("territory_count", 0)),
			maxi(_player_soldiers(), 0), soldiers, _economy_summary(_country_handle), econ),
		"relation": row.relation,
		"color": row.color,
		"badges": row.badges,
		"diplomacy": row.diplomacy,
		"available": bool(_as_dict(row.diplomacy).get("available", false)),
		"import_bp": _import_rate_bp(),
		"export_bp": _export_rate_bp(),
		"locate_cell": int(row.capital_cell),
		"declare": _declare_gate_for_row(row),
		"peace_war_id": int(_as_dict(row.relation).get("war_id", 0)),
		"note": _sheet_note(row),
	}


func market_intel(row_id: int) -> Dictionary:
	if not _available:
		return {"ok": false, "reason": reason()}
	var row := _row(row_id)
	if row.is_empty():
		return {"ok": false, "reason": "该国不在外交名录中。"}
	var handle := int(row.handle)
	if handle == 0:
		return {"ok": false, "reason": "暂无该国市场物价记录"}
	var key := "market_%d_%d" % [handle, _day]
	if _market_cache.has(key):
		return _market_cache[key]
	if not _player_prices_loaded:
		_player_prices_cache = EconomyIntel.player_price_map(_economy_facade, _country_handle)
		_player_prices_loaded = true
	if not _partner_trade_loaded:
		_partner_trade_cache = EconomyIntel.partner_trade_map(_economy_facade, _country_handle)
		_partner_trade_loaded = true
	var partner_trade: Dictionary = _partner_trade_cache.get(handle,
		_partner_trade_cache.get(-1 - int(row.slot), {}))
	var intel := EconomyIntel.market_intel(_economy_facade, handle, _player_prices_cache,
		_economy_summary(handle), partner_trade)
	_market_cache[key] = intel
	return intel


func partner_trade_goods(row_id: int) -> Dictionary:
	if not _available:
		return {"ok": false, "exports": [], "imports": []}
	var row := _row(row_id)
	if row.is_empty():
		return {"ok": false, "exports": [], "imports": []}
	return EconomyIntel.partner_trade_goods(_economy_facade, _country_handle, int(row.slot))


func _economy_summary(handle: int) -> Dictionary:
	if handle == 0:
		return {"available": false}
	if _economy_summary_cache.has(handle):
		return _economy_summary_cache[handle]
	var result := EconomyIntel.summary(_economy_facade, handle)
	_economy_summary_cache[handle] = result
	return result

static func _ratio_text(mine: int, theirs: int) -> String:
	if mine <= 0 or theirs <= 0:
		return ""
	return "本国为其 %.1f 倍" % (float(mine) / float(theirs))


## 本国默认进口税率；按件计税时没有百分比可写，返回 -1。
func _import_rate_bp() -> int:
	return _tax_rate_bp(3)


## 本国默认出口税率；按件计税时返回 -1。
func _export_rate_bp() -> int:
	return _tax_rate_bp(4)


func _tax_rate_bp(tax_kind: int) -> int:
	if _country_facade == null or not _country_facade.has_method("tax_policy_snapshot"):
		return -1
	var policy := _as_dict(_country_facade.call("tax_policy_snapshot", _country_handle))
	var rates: PackedInt32Array = policy.get("default_rates_basis_points", PackedInt32Array())
	var modes: PackedInt32Array = policy.get("default_assessment_modes", PackedInt32Array())
	if rates.size() <= tax_kind or (modes.size() > tax_kind and modes[tax_kind] != 0):
		return -1
	return rates[tax_kind]


func _sheet_note(row: Dictionary) -> String:
	var relation := _as_dict(row.relation)
	if String(relation.get("state", "")) == "war":
		return "正在交战 · 已战 %d 日 · 战争分 %s" % [int(relation.get("days", 0)),
			String(relation.get("score_text", "0"))]
	if bool(row.adjacent):
		return "接壤"
	return "不接壤"

## 宣战门控。原生只校验「有兵、未交战、无停战」（`MilitaryCore::apply_war_command`），
## 接壤不是前置——海军科技下远洋同样可及，所以这里也只按原生规则给结论。
func declare_gate(handle: int) -> Dictionary:
	if not _available:
		return {"enabled": false, "reason": reason()}
	if handle == 0:
		return {"enabled": false, "reason": "未建立往来"}
	var row := _row_for_handle(handle)
	if row.is_empty():
		return {"enabled": false, "reason": "未建立往来"}
	return _declare_gate_for_row(row)

func _declare_gate_for_row(row: Dictionary) -> Dictionary:
	var relation := _as_dict(row.relation)
	if String(relation.get("state", "")) == "war":
		return {"enabled": false, "reason": "正在交战",
			"peace_war_id": int(relation.get("war_id", 0))}
	if not military_available():
		return {"enabled": false, "reason": "暂无军情"}
	var dip := _as_dict(row.get("diplomacy", null))
	var code := String(dip.get("war_reason", ""))
	if not code.is_empty():
		var until := int(dip.get("war_blocked_until", -1))
		var text := DiplomacyText.reason(code)
		return {"enabled": false, "reason": "%s，至 %s" % [text, DiplomacyText.date(until)] if until >= 0 else text}
	if not _can_declare_with_force():
		return {"enabled": false, "reason": "无兵可战，先在军事中募兵"}
	return {"enabled": true, "reason": ""}

# ── 战事 ─────────────────────────────────────────────────────────────────

func war_rows() -> Array:
	return WarPresentation.build_rows(_entries())

func war_sheet(war_id: int) -> Dictionary:
	if not _available:
		return {"ok": false, "reason": reason()}
	var entry: Dictionary = {}
	for candidate in _entries():
		if int(_as_dict(candidate.card).get("id", 0)) == war_id:
			entry = candidate
			break
	if entry.is_empty():
		return {"ok": false, "reason": "该战争已经结束。"}
	return WarPresentation.build_sheet(entry, _vm.front_rows(war_id), _vm.war_log(war_id))

## 战争行的原始快照与映射卡配对。`war_cards()` 按快照顺序产出，所以按下标对齐。
func _entries() -> Array:
	if _vm == null:
		return []
	var signature := "%d|%d" % [_day, int(_as_dict(_vm.snapshot()).get("wars_active", -1))]
	if signature == _war_entries_signature and not _war_entries.is_empty():
		return _war_entries
	_war_entries_signature = signature
	_war_entries = []
	if not _vm.available():
		return _war_entries
	var raw_wars := _as_array(_vm.snapshot().get("wars", null))
	var cards: Array = _vm.war_cards()
	for index in range(raw_wars.size()):
		var raw := _as_dict(raw_wars[index])
		var card := _as_dict(cards[index]) if index < cards.size() else {}
		if card.is_empty():
			continue
		var enemy_slot := _enemy_slot_of(raw)
		_war_entries.append({
			"raw": raw,
			"card": card,
			"enemy_slot": enemy_slot,
			"enemy_handle": _handle_for_slot(enemy_slot) if enemy_slot >= 0 else 0,
		})
	return _war_entries

func _enemy_slot_of(war: Dictionary) -> int:
	if _player_slot < 0:
		return -1
	var attacker := int(war.get("attacker_slot", -1))
	var defender := int(war.get("defender_slot", -1))
	return defender if attacker == _player_slot else attacker

func _relation_for_slot(slot: int) -> Dictionary:
	for entry in _entries():
		if int(entry.enemy_slot) != slot:
			continue
		var card := _as_dict(entry.card)
		return {
			"state": "war",
			"war_id": int(card.get("id", 0)),
			"days": int(card.get("days", 0)),
			"score_text": String(card.get("score_text", "0")),
			"role": String(card.get("role", "")),
		}
	return {"state": "peace", "war_id": 0, "days": 0, "score_text": "", "role": ""}

func invalidate_diplomacy_cache() -> void:
	_roster_signature = ""
	_sheet_cache.clear()
	_economy_summary_cache.clear()
	_player_prices_cache.clear()
	_player_prices_loaded = false
	_partner_trade_cache.clear()
	_partner_trade_loaded = false
	_market_cache.clear()

func _diplomacy_for_slot(slot: int) -> Dictionary:
	if _vm == null or not _vm.available() or slot < 0:
		return {"available": false}
	var snapshot: Dictionary = _vm.snapshot()
	var raw := _as_dict(_as_dict(snapshot.get("diplomacy", null)).get(slot, null))
	var out := raw.duplicate(true)
	out["available"] = not raw.is_empty()
	out["truce_until"] = int(_as_dict(snapshot.get("truces", null)).get(slot, -1))
	out["ally_names"] = PackedStringArray(Array(raw.get("ally_slots", [])).map(func(ally): return country_name(int(ally))))
	out["attacking_ally_names"] = PackedStringArray(Array(raw.get("attacking_ally_slots", [])).map(func(ally): return country_name(int(ally))))
	if raw.has("treaty_partners"):
		out["partner_lines"] = _partner_lines(raw.treaty_partners)
	return out


func _partner_lines(partners: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var slots := partners.keys()
	slots.sort()
	for spec in DiplomacyProjection.TREATIES:
		var names := PackedStringArray()
		for partner in slots:
			if spec.kind in partners[partner]:
				var suffix := "（我国）" if int(partner) == _player_slot else ""
				names.append(country_name(int(partner)) + suffix)
		if not names.is_empty():
			lines.append("%s：%s" % [spec.label, "、".join(names)])
	return lines


func evaluate_trade(target_handle: int, items: Array) -> Dictionary:
	if _military_facade == null or _country_handle == 0 or target_handle == 0:
		return {"ok": false, "valid": false, "accepted": false, "reason": "diplomacy_trade_api_unavailable"}
	if not _military_facade.has_method("evaluate_diplomacy_trade"):
		return {"ok": false, "valid": false, "accepted": false, "reason": "diplomacy_trade_api_unavailable"}
	return _military_facade.call("evaluate_diplomacy_trade", _country_handle, target_handle, items)


func tradeable_cells(owner_handle: int, other_handle: int) -> Array:
	if _military_facade == null or owner_handle == 0 or other_handle == 0:
		return []
	if not _military_facade.has_method("diplomacy_tradeable_cells"):
		return []
	var res = _military_facade.call("diplomacy_tradeable_cells", owner_handle, other_handle)
	if not (res is Dictionary) or not bool((res as Dictionary).get("ok", false)):
		return []
	var settlement_names := _settlement_name_lookup(true)
	var district_names := _district_name_lookup(owner_handle, settlement_names)
	var out: Array = []
	for raw in _as_array((res as Dictionary).get("cells", [])):
		if not (raw is Dictionary):
			continue
		var cell := int((raw as Dictionary).get("cell", -1))
		if cell < 0:
			continue
		var resolved_name := _resolve_cell_display_name(cell, settlement_names)
		var district := String(district_names.get(cell, "")).strip_edges()
		if district.is_empty():
			district = "未划区" if not district_names.is_empty() else zone_name(cell)
		out.append({
			"cell": cell,
			"name": resolved_name,
			"district": district if not district.is_empty() else "未划区",
			"owner_value": int((raw as Dictionary).get("owner_value", 0)),
			"buyer_value": int((raw as Dictionary).get("buyer_value", 0)),
		})
	out.sort_custom(func(a, b):
		if a.district != b.district:
			return a.district < b.district
		if int(a.owner_value) != int(b.owner_value):
			return int(a.owner_value) > int(b.owner_value)
		return int(a.cell) < int(b.cell))
	return out


func _settlement_name_lookup(refresh: bool = false) -> Dictionary:
	if not refresh and _settlement_names_day == _day and not _settlement_names_cache.is_empty():
		return _settlement_names_cache
	var names: Dictionary = {}
	if _vm != null:
		var cached_names = _vm.get("_cell_names")
		if cached_names is Dictionary:
			for k in (cached_names as Dictionary).keys():
				var s := String((cached_names as Dictionary)[k]).strip_edges()
				if not s.is_empty():
					names[int(k)] = s
	if _generator != null and _generator.has_method("get_economy_facade"):
		var economy = _generator.get_economy_facade()
		if economy != null and economy.has_method("named_settlement_snapshot"):
			var snap = economy.call("named_settlement_snapshot")
			if snap is Dictionary and bool((snap as Dictionary).get("ok", false)):
				var cells: PackedInt32Array = (snap as Dictionary).get("cell_indices", PackedInt32Array())
				var labels: PackedStringArray = (snap as Dictionary).get("settlement_names", PackedStringArray())
				var active: PackedByteArray = (snap as Dictionary).get("name_active", PackedByteArray())
				for i in range(mini(cells.size(), labels.size())):
					var is_active := active.is_empty() or (i < active.size() and int(active[i]) != 0)
					if not is_active:
						continue
					var label := String(labels[i]).strip_edges()
					if not label.is_empty():
						names[int(cells[i])] = label
	_settlement_names_cache = names
	_settlement_names_day = _day
	return names


func _district_name_lookup(owner_handle: int, settlement_names: Dictionary) -> Dictionary:
	var by_cell: Dictionary = {}
	if _country_facade == null or owner_handle == 0 \
			or not _country_facade.has_method("admin_districts_snapshot"):
		return by_cell
	var snap = _country_facade.call("admin_districts_snapshot", owner_handle)
	if not (snap is Dictionary) or not bool((snap as Dictionary).get("ok", false)):
		return by_cell
	var districts: Array = _as_array((snap as Dictionary).get("districts", []))
	var name_map := DistrictNaming.resolve_country_map(districts, settlement_names)
	for raw in districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		var dname := String(name_map.get(did, "")).strip_edges()
		if dname.is_empty():
			continue
		for c in _as_array(d.get("cells", [])):
			by_cell[int(c)] = dname
	return by_cell


func _resolve_cell_display_name(cell: int, settlement_names: Dictionary) -> String:
	if cell < 0:
		return "—"
	var sname := String(settlement_names.get(cell, "")).strip_edges()
	if not sname.is_empty():
		return sname
	if _generator != null and _generator.has_method("get_economy_facade"):
		var economy = _generator.get_economy_facade()
		if economy != null and economy.has_method("population_cell_summary"):
			var pop = economy.call("population_cell_summary", cell)
			if pop is Dictionary and bool((pop as Dictionary).get("settlement_name_active", false)):
				var popped := String((pop as Dictionary).get("settlement_name", "")).strip_edges()
				if not popped.is_empty():
					settlement_names[cell] = popped
					return popped
	var geo := _geographical_cell_name(cell)
	if not geo.is_empty():
		return geo
	if _vm != null:
		return _vm.cell_name(cell)
	return "地块 #%d" % cell


func _geographical_cell_name(cell: int) -> String:
	var map = _map()
	if map == null or cell < 0:
		return ""
	var landform_arr = map.get("landform_arr")
	var terrain_arr = map.get("terrain_arr")
	var hex_cell = map.cell_at(cell) if map.has_method("cell_at") else null
	var geo := PackedStringArray()
	if landform_arr is PackedByteArray and cell < (landform_arr as PackedByteArray).size():
		var lf := LandformType.name_cn(int((landform_arr as PackedByteArray)[cell]))
		if not lf.is_empty():
			geo.append(lf)
	elif hex_cell != null:
		var lf := LandformType.name_cn(int(hex_cell.landform))
		if not lf.is_empty():
			geo.append(lf)
	if terrain_arr is PackedByteArray and cell < (terrain_arr as PackedByteArray).size():
		var tn := TerrainType.terrain_name_cn(int((terrain_arr as PackedByteArray)[cell]))
		if not tn.is_empty() and not geo.has(tn):
			geo.append(tn)
	elif hex_cell != null:
		var tn := TerrainType.terrain_name_cn(int(hex_cell.terrain))
		if not tn.is_empty() and not geo.has(tn):
			geo.append(tn)
	if geo.is_empty():
		return ""
	var map_w := maxi(1, int(map.get("width")))
	var off := HexUtils.cube_to_offset(int(hex_cell.q), int(hex_cell.r)) if hex_cell != null \
		else Vector2i(cell % map_w, cell / map_w)
	return "%s (%d, %d)" % ["·".join(geo), off.x + 1, off.y + 1]

# ── 会话读取 ─────────────────────────────────────────────────────────────

## 会话地图：模型显式给的优先，其次 fixture 的 `current_map()`。
func _map():
	if _map_obj != null:
		return _map_obj
	return CountryMapQueryScript.map_of(_generator)

func _resolve_player_slot() -> int:
	if _vm != null and _vm.available():
		var slot := int(_as_dict(_vm.snapshot()).get("country_slot", -1))
		if slot >= 0:
			return slot
	return CountryMapQueryScript.slot_of_handle(_country_handle)

func _handle_for_slot(slot: int, first_cell: int = -1) -> int:
	if slot < 0:
		return 0
	if _handle_by_slot.has(slot):
		return int(_handle_by_slot[slot])
	var handles := _as_dict(_as_dict(_model.get("military", null)).get(
		"country_handles", null))
	var first_cells := {}
	if first_cell >= 0:
		first_cells[slot] = first_cell
	var handle := CountryMapQueryScript.handle_for_slot(_owners, slot,
		_country_facade, handles, first_cells)
	_handle_by_slot[slot] = handle
	return handle

func _cell_summary(cell: int) -> Dictionary:
	if cell < 0 or _country_facade == null \
			or not _country_facade.has_method("cell_summary"):
		return {}
	var summary = _country_facade.call("cell_summary", cell)
	if not (summary is Dictionary) or not bool((summary as Dictionary).get("ok", false)):
		return {}
	return summary

func _player_soldiers() -> int:
	if not military_available():
		return 0
	return int(_as_dict(_vm.snapshot()).get("soldiers_total", 0))

func _can_declare_with_force() -> bool:
	if not military_available():
		return false
	var snap := _as_dict(_vm.snapshot())
	if snap.has("can_declare_force"):
		return bool(snap.get("can_declare_force", false))
	return int(snap.get("soldiers_total", 0)) > 0

# ── 命名与格式化 ─────────────────────────────────────────────────────────

func country_name(slot: int) -> String:
	if _vm != null:
		return _vm.country_name(slot)
	return "第 %d 国" % (slot + 1)

func cell_name(cell: int) -> String:
	return _resolve_cell_display_name(cell, _settlement_name_lookup(false))

func zone_name(cell: int) -> String:
	if _vm != null:
		return _vm.zone_name(cell)
	return cell_name(cell)

static func era_label(era: int) -> String:
	if era < 0:
		return "—"
	return String(ERA_LABELS[clampi(era, 0, ERA_LABELS.size() - 1)])

static func _count(raw) -> String:
	return UITokens.format_compact_number_cn(float(raw), 1)

static func _money_text(raw) -> String:
	return UITokens.format_compact_number_cn(float(raw) / MONEY_SCALE, 2)

static func _as_dict(value) -> Dictionary:
	return value if value is Dictionary else {}

static func _as_array(value) -> Array:
	return value if value is Array else []
