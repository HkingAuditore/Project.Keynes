extends RefCounted
class_name MilitaryPeaceViewModel

## Read-only model for MilitaryPeaceWindow (design §12.3 / §14.3).
##
## The peace window is a second consumer of the same war data the military
## workspace already shows, so this class deliberately wraps a configured
## MilitaryViewModel instead of re-deriving the cession and ownership rules:
## every number is either a public MilitaryViewModel call or a facade read
## (price / willingness / gap). Nothing here writes back, and no node is created
## — the window only writes values into a static scene.
##
## Why `ceding_cells` is computed twice: `MilitaryViewModel.ceded_cells()`
## treats a missing checkbox entry as checked (the old inline editor shipped
## every occupied cell pre-ticked). A peace draft starts empty, so every
## candidate is first pinned to false and the draft then re-enables the picked
## ones. When `ceded_cells()` grows a `default_checked` parameter this shim goes
## away; until then it keeps the default in one place (here) instead of changing
## the meaning for the workspace.

const MilitaryViewModelScript = preload("res://scripts/ui/military_view_model.gd")

## The list is one self-drawn control; past this the map is the only practical
## way to pick a cell, so the list truncates and says how many are left.
const MAX_LIST_CELLS := 256
const MAX_LOG_ROWS := 3

var _model: Dictionary = {}
var _vm


func configure(model: Dictionary) -> void:
	_model = model if model != null else {}
	if _vm == null:
		_vm = MilitaryViewModelScript.new()
	_vm.configure(_model)


func view_model():
	return _vm


func available() -> bool:
	return _vm != null and _vm.available()


func reason() -> String:
	if _vm == null:
		return "军事数据暂不可用"
	var text := String(_vm.reason())
	return text if not text.is_empty() else "军事数据暂不可用"


## Even the initial white peace must wait for a published quote.
static func empty_draft() -> Dictionary:
	return {
		"white": true,
		"annex": false,
		"lump": false,
		"amount": 0.0,
		"install": false,
		"install_amount": 0.0,
		"install_count": 4,
		"ceding": {},
	}


## Seed once on open. The executor chooses a feasible term; later publications
## must not overwrite a player's counterproposal.
func opening_draft(war_id: int) -> Dictionary:
	var result := empty_draft()
	if not available():
		return result
	var term: Dictionary = _war_row(war_id).get("recommended_term", {})
	match term.get("kind", "white"):
		"cede":
			result.ceding[int(term.cell)] = true
		"annex":
			result.annex = true
		"lump_sum":
			result.lump = true
			result.amount = float(term.amount)
		_:
			return result
	result.white = false
	return result


static func selected_cells(draft: Dictionary) -> PackedInt32Array:
	var cells := PackedInt32Array()
	var ceding := {}
	var raw = draft.get("ceding", {})
	if raw is Dictionary:
		ceding = raw
	var keys: Array = ceding.keys()
	keys.sort()
	for key in keys:
		if bool(ceding[key]):
			cells.append(int(key))
	return cells


## Bridge term array for the current draft, in the same schema
## `encode_peace_terms()` accepts (`white` / `cede` / `annex` / `lump_sum` /
## `installments`). White peace is exclusive: it is the status quo, so nothing
## else is sent with it.
static func peace_terms(draft: Dictionary) -> Array:
	if bool(draft.get("white", false)):
		return [{"kind": "white"}]
	var terms: Array = []
	for cell in selected_cells(draft):
		terms.append({"kind": "cede", "cell": int(cell)})
	if bool(draft.get("annex", false)):
		terms.append({"kind": "annex"})
	if bool(draft.get("lump", false)) and float(draft.get("amount", 0.0)) > 0.0:
		terms.append({"kind": "lump_sum", "amount": float(draft.get("amount", 0.0))})
	if bool(draft.get("install", false)) \
			and float(draft.get("install_amount", 0.0)) > 0.0:
		terms.append({
			"kind": "installments",
			"amount": float(draft.get("install_amount", 0.0)),
			"n": clampi(int(draft.get("install_count", 4)), 2, 12),
		})
	return terms


## Everything the window draws, for one war and one draft.
func peace_model(war_id: int, draft: Dictionary) -> Dictionary:
	if not available():
		return {"ok": false, "reason": reason()}
	var war := _war_row(war_id)
	if war.is_empty():
		return {"ok": false, "reason": "该战争已经结束。", "war": {}}
	var card: Dictionary = _vm.war_card(war)
	var enemy_slot := _enemy_slot(war)
	var cession := _cession(war, draft)
	var enemy_owned := _enemy_owned(enemy_slot)
	var candidates := int(cession.get("total", 0))
	var fully_occupied := bool(card.get("fully_occupied", false))
	var can_annex := fully_occupied and candidates > 0 \
		and (enemy_owned < 0 or candidates >= enemy_owned)
	var terms := peace_terms(draft)
	return {
		"ok": true,
		"day": _vm.published_day(),
		"war": card,
		"enemy_slot": enemy_slot,
		"situation": _situation(card, cession, enemy_owned),
		"cession": cession,
		"annex": {
			"can": can_annex,
			"fully_occupied": fully_occupied,
			"enemy_owned": enemy_owned,
		},
		"incoming_offer": _incoming_offer(war, String(card.get("enemy_name", "敌国"))),
		"terms": _evaluate(war_id, float(card.get("score", 0.0)), terms),
	}


func _incoming_offer(war: Dictionary, enemy_name: String) -> Dictionary:
	var raw = war.get("incoming_offer", {})
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return {"present": false}
	var src := raw as Dictionary
	var proposal_id := int(src.get("proposal_id", 0))
	if proposal_id <= 0:
		return {"present": false}
	var terms: Array = src.get("terms", []) if src.get("terms", null) is Array else []
	var lines: PackedStringArray = PackedStringArray()
	var demanded_cells := PackedInt32Array()
	for term_value in terms:
		if not (term_value is Dictionary):
			continue
		var term := term_value as Dictionary
		var kind := String(term.get("kind", ""))
		match kind:
			"white":
				lines.append("双方停战，各守旧界")
			"cede":
				var cell := int(term.get("cell", -1))
				if cell >= 0:
					demanded_cells.append(cell)
				var place: String = String(_vm.cell_name(cell)) if cell >= 0 else "边地"
				lines.append("我方割让%s" % place)
			"annex":
				lines.append("我国并入%s" % enemy_name)
			"lump_sum":
				lines.append("我方赔款 %s 金币" % _compact_money(float(term.get("amount", 0.0))))
			"installments":
				var count := int(term.get("n", 1))
				var per := float(term.get("amount", 0.0))
				lines.append("我方分 %d 期赔款，每期 %s 金币" % [count, _compact_money(per)])
			"goods":
				lines.append("我方交付物资 %s 单位" % _compact_money(float(term.get("amount", 0.0))))
			"return":
				var rcell := int(term.get("cell", -1))
				var rplace: String = String(_vm.cell_name(rcell)) if rcell >= 0 else "占领地"
				lines.append("归还占领地%s" % rplace)
	if lines.is_empty():
		lines.append("双方停战，各守旧界")
	var created_day := int(src.get("created_day", -1))
	return {
		"present": true,
		"proposal_id": proposal_id,
		"from_handle": int(src.get("from_handle", 0)),
		"from_slot": int(src.get("from_slot", -1)),
		"from_name": enemy_name,
		"created_day": created_day,
		"meta_text": "%s递交 · 待答复" % WorldClock.date_text_for_day(created_day) if created_day >= 0 else "待我方答复",
		"terms": terms,
		"summary_lines": lines,
		"summary_text": "%s提出：%s。可直接接受或拒绝，也可在下方拟定还价条款并递交。" % [
			enemy_name, "、".join(lines)],
		"demanded_cells": demanded_cells,
	}


static func _compact_money(value: float) -> String:
	return UITokens.format_compact_number_cn(value, 0 if absf(value) >= 100.0 else 1)


# ── war row / cession ────────────────────────────────────────────────────

## Raw snapshot row for one war. `war_card()` and `ceded_cells()` both read the
## slot fields from it, so the mapped card alone is not enough to ask them.
func _war_row(war_id: int) -> Dictionary:
	var wars: Array = _vm.snapshot().get("wars", [])
	for index in range(wars.size()):
		var row = wars[index]
		if row is Dictionary and int((row as Dictionary).get("war_id", 0)) == war_id:
			return row as Dictionary
	return {}


func _enemy_slot(war: Dictionary) -> int:
	var mine := int(_vm.snapshot().get("country_slot", -1))
	if int(war.get("attacker_slot", -1)) == mine:
		return int(war.get("defender_slot", -1))
	return int(war.get("attacker_slot", -1))


func _cession(war: Dictionary, draft: Dictionary) -> Dictionary:
	var all: Dictionary = _vm.ceded_cells(war, {})
	var checked := {}
	for row in all.get("rows", []):
		checked[int((row as Dictionary).get("id", -1))] = false
	var picked := {}
	var raw = draft.get("ceding", {})
	if raw is Dictionary:
		picked = raw
	for key in picked.keys():
		if bool(picked[key]):
			checked[int(key)] = true
	var result: Dictionary = _vm.ceded_cells(war, checked)
	var rows: Array = result.get("rows", [])
	var total := int(result.get("total", 0))
	var capped := rows.size() > MAX_LIST_CELLS
	if capped:
		rows = rows.slice(0, MAX_LIST_CELLS)
	# Every candidate belongs to the same enemy, so the per-row "原属〈国〉" note
	# only repeats the window title and steals the label column.
	var cleaned: Array = []
	for row_value in rows:
		var row: Dictionary = (row_value as Dictionary).duplicate()
		row["note"] = ""
		cleaned.append(row)
	return {
		"rows": cleaned,
		"cells": result.get("cells", PackedInt32Array()),
		"total": total,
		"checked": int(result.get("checked", 0)),
		"capped": capped,
	}


## Cells the enemy still owns. -1 = the owner map is not readable on this mount
## (no generator, no fixture stand-in); the annex gate then falls back to the
## full-occupation flag alone instead of inventing a count.
func _enemy_owned(enemy_slot: int) -> int:
	if enemy_slot < 0:
		return -1
	var owners := _owner_array()
	if owners.is_empty():
		return -1
	var count := 0
	for index in range(owners.size()):
		if int(owners[index]) == enemy_slot:
			count += 1
	return count


func _owner_array() -> PackedInt32Array:
	return CountryMapQuery.owner_map(_generator_of(), _model, _map_of())


## 会话 generator：模型顶层优先，其次军事段（军务档案上下文把 generator 放在段里）。
func _generator_of():
	var generator = _model.get("generator", null)
	if generator != null:
		return generator
	var military = _model.get("military", null)
	if military is Dictionary:
		return (military as Dictionary).get("generator", null)
	return null


## 会话地图：模型顶层优先，其次军事段，最后退回 fixture 的 `current_map()`。
func _map_of():
	var map = _model.get("map", null)
	if map != null:
		return map
	var military = _model.get("military", null)
	if military is Dictionary:
		var section_map = (military as Dictionary).get("map", null)
		if section_map != null:
			return section_map
	return CountryMapQuery.map_of(_generator_of())


# ── situation / evaluation ───────────────────────────────────────────────

func _situation(card: Dictionary, cession: Dictionary, enemy_owned: int) -> Dictionary:
	var fronts: Array = _vm.front_rows(int(card.id))
	var engagement = card.get("engagement", {})
	var engaged := engagement is Dictionary and not (engagement as Dictionary).is_empty()
	var log: Array = []
	for row_value in _vm.war_log(int(card.id)).slice(0, MAX_LOG_ROWS):
		var row: Dictionary = row_value
		log.append({
			"day": int(row.get("day", 0)),
			"kind": String(row.get("kind", "战事")),
			"text": String(row.get("text", "")),
		})
	return {
		"kpis": _kpis(card, cession, enemy_owned, fronts.size(), engaged, engagement),
		"parts": card.get("score_parts", []),
		"log": log,
		"days": int(card.get("days", 0)),
		"losses_text": String(card.get("losses_text", "")),
		"fully_occupied": bool(card.get("fully_occupied", false)),
		"enemy_owned": enemy_owned,
		"front_count": fronts.size(),
		"engaged": engaged,
	}


func _kpis(card: Dictionary, cession: Dictionary, enemy_owned: int, front_count: int,
		engaged: bool, engagement) -> Array:
	var score := float(card.get("score", 0.0))
	var occupied := int(cession.get("total", 0))
	var enemy_caption := ""
	if enemy_owned >= 0:
		enemy_caption = "敌国共 %d 格" % enemy_owned
	var engagement_caption := "对峙"
	if engaged:
		var row: Dictionary = engagement
		engagement_caption = "局部交战 · %s" % String(row.get("progress_text", "—"))
	return [
		{"id": "score", "title": "战争分", "kind": "text",
			"text": String(card.get("score_text", "0")),
			"caption": String(card.get("role", "")),
			"icon": "military.war.front",
			"tone": "risk" if score < 0.0 else ""},
		{"id": "occupied", "title": "我方占领", "kind": "count",
			"value": float(occupied), "caption": enemy_caption,
			"icon": "military.plan.target"},
		{"id": "enemy", "title": "敌方残土", "kind": "count",
			"value": float(maxi(enemy_owned, 0)), "caption": enemy_caption,
			"icon": "metric.territory"},
		{"id": "front", "title": "战线", "kind": "count",
			"value": float(front_count), "caption": engagement_caption,
			"icon": "military.war.battle"},
	]


## Poll only the draft; war cards and cession rows do not change while waiting.
func poll_quote(war_id: int, draft: Dictionary) -> Dictionary:
	return _evaluate(war_id, 0.0, peace_terms(draft))


func quote_matches(quote: Dictionary, war_id: int, draft: Dictionary) -> bool:
	return (available() and _vm.facade() != null and not _war_row(war_id).is_empty()
		and quote.get("war_id") == war_id and quote.get("country_handle") == _vm.country_handle()
		and _vm.peace_frame_matches(quote) and quote.get("terms") == peace_terms(draft))


func _evaluate(war_id: int, war_score: float, terms: Array) -> Dictionary:
	if terms.is_empty():
		return {"ok": false, "band": -1, "reason": "请先选择条款。"}
	return _vm.evaluate_peace(war_id, war_score, terms)
