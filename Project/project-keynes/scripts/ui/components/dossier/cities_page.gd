extends DossierPage

## 行政区划与定居点：
## 一级表格按行政区划（含未归区独立散地分组）汇总人口、人均收入、满意度、产值与短缺；
## 点击任意行政区划行在下方展开二级子表，列出下属全部地块并支持一键定位或切入单格视角。
## 若当前快照不含区划信息，则自动回退到原城市逐行对照视图。

signal open_district_tax_requested(district_id: int)
signal district_scope_requested(district_id: int, center_cell: int)
signal district_hover_focus_changed(district_id: int)

const DISTRICT_COLUMNS := [
	{"id": "name", "label": "行政区划", "kind": "text", "expand": true, "min_width": 140.0},
	{"id": "population", "label": "人口", "kind": "number", "width": 70.0},
	{"id": "income", "label": "人均收入", "kind": "money", "width": 90.0},
	{"id": "satisfaction", "label": "满意度", "kind": "bar", "width": 106.0},
	{"id": "fill", "label": "岗位填充", "kind": "bar", "width": 100.0, "optional": true},
	{"id": "unemployment", "label": "失业率", "kind": "number", "width": 64.0, "optional": true},
	{"id": "buildings", "label": "建筑", "kind": "number", "width": 66.0, "optional": true,
		"tooltip": "建筑数（停业数）"},
	{"id": "shortage", "label": "主要短缺", "kind": "text", "width": 110.0, "optional": true},
	{"id": "tax", "label": "区划税", "kind": "text", "width": 70.0, "optional": true},
	{"id": "actions", "label": "", "kind": "actions", "width": 78.0, "sortable": false},
]
const DISTRICT_ACTIONS := [
	{"id": "expand", "icon": &"action.chevron_right", "tooltip": "展开 / 收起下属地块"},
	{"id": "tax", "icon": &"tax.section", "tooltip": "在税收页精细编辑该区划税率"},
	{"id": "locate", "icon": &"action.pin", "tooltip": "在地图定位该区划治所"},
]
const UNCOVERED_ACTIONS := [
	{"id": "expand", "icon": &"action.chevron_right", "tooltip": "展开 / 收起独立散地列表"},
]
const CITY_COLUMNS := [
	{"id": "name", "label": "城市", "kind": "text", "expand": true, "min_width": 120.0},
	{"id": "population", "label": "人口", "kind": "number", "width": 70.0},
	{"id": "income", "label": "人均收入", "kind": "money", "width": 90.0},
	{"id": "satisfaction", "label": "满意度", "kind": "bar", "width": 108.0},
	{"id": "fill", "label": "岗位填充", "kind": "bar", "width": 102.0, "optional": true},
	{"id": "unemployment", "label": "失业率", "kind": "number", "width": 66.0, "optional": true},
	{"id": "buildings", "label": "建筑", "kind": "number", "width": 66.0, "optional": true,
		"tooltip": "建筑数（停业数）"},
	{"id": "shortage", "label": "最缺物资", "kind": "text", "width": 118.0, "optional": true},
	{"id": "actions", "label": "", "kind": "actions", "width": 60.0, "sortable": false},
]
const CITY_ACTIONS := [
	{"id": "scope", "icon": &"action.chevron_right", "tooltip": "切换到此城市范围"},
	{"id": "locate", "icon": &"action.pin", "tooltip": "在左侧地图定位此聚落"},
]

const MemberRowScene := preload("res://scenes/ui/admin_district_member_row.tscn")

@onready var _summary: Label = %SummaryLabel
@onready var _table: DossierLedgerTable = %CityTable
@onready var _empty: Label = %EmptyLabel
@onready var _drill_wrapper: Control = %DistrictMembersWrapper
@onready var _drill_panel: PanelContainer = %DistrictMembersDrilldown
@onready var _drill_icon: IconBadge = %DrillIcon
@onready var _drill_header: Label = %DrillHeader
@onready var _drill_tax_btn: Button = %DrillTaxBtn
@onready var _drill_scope_btn: Button = %DrillScopeBtn
@onready var _drill_list: VBoxContainer = %DrillList

var _district_mode := false
var _expanded_row_id: int = -999
var _district_rows_by_id: Dictionary = {}
var _drill_row_pool: Array[HBoxContainer] = []
var _drill_was_visible := false


func _ready() -> void:
	_table.set_columns(DISTRICT_COLUMNS, "population")
	_table.row_selected.connect(_on_row_selected)
	_table.row_action.connect(_on_row_action)
	if _drill_icon != null:
		_drill_icon.set_semantic(&"metric.territory", UITokens.ARCHIVE_INK)
	if _drill_scope_btn != null:
		_drill_scope_btn.pressed.connect(_on_drill_scope_pressed)
		UIAnimation.bind_tactile_button(_drill_scope_btn)
	if _drill_tax_btn != null:
		_drill_tax_btn.pressed.connect(_on_drill_tax_pressed)
		UIAnimation.bind_tactile_button(_drill_tax_btn)


func _ensure_drill_panel() -> void:
	pass


func refresh(vm: EconomyDossierViewModel, _filter = null) -> void:
	_ensure_drill_panel()
	var dmodel := vm.districts_model()
	if bool(dmodel.get("ok", false)):
		_refresh_districts(vm, dmodel)
		return
	_refresh_cities_fallback(vm)


func _refresh_districts(vm: EconomyDossierViewModel, model: Dictionary) -> void:
	if not _district_mode:
		_district_mode = true
		_table.set_columns(DISTRICT_COLUMNS, "population")
	_show_empty(_empty, _table, "")
	_district_rows_by_id.clear()
	var rows: Array = []
	for raw in model.get("rows", []):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var row_id := int(row.get("id", -1))
		_district_rows_by_id[row_id] = row
		rows.append(_district_ledger_row(row, vm.scope_district))
	if _expanded_row_id == -999 and not rows.is_empty():
		_expanded_row_id = int(rows[0].get("id", -1))
	elif _expanded_row_id != -998 and not _district_rows_by_id.has(_expanded_row_id):
		_expanded_row_id = int(rows[0].get("id", -1)) if not rows.is_empty() else -999

	var dcount := int(model.get("district_count", 0))
	var dlimit := int(model.get("district_limit", 1))
	var radius := int(model.get("district_radius_cost", 45))
	var uncovered := int(model.get("uncovered_cells", 0))
	_summary.text = "%d / %d 个行政区划 · 辐射约 %.1f 平原格%s" % [
		dcount, dlimit, float(radius) / 10.0,
		" · 散地 %d 格" % uncovered if uncovered > 0 else "",
	]
	_table.selected_id = _expanded_row_id if _district_rows_by_id.has(_expanded_row_id) else null
	_table.set_rows(rows)
	_rebuild_drilldown()


func _district_ledger_row(row: Dictionary, active_district: int) -> Dictionary:
	var did := int(row.get("district_id", -1))
	var is_uncovered := bool(row.get("is_uncovered", false))
	var is_cap := bool(row.get("is_capital", false))
	var shortage := float(row.get("shortage", 0.0))
	var shortage_text := "无"
	if shortage > 0.02 and not String(row.get("shortage_good", "")).is_empty():
		shortage_text = "%s %s" % [row.shortage_good, percent(shortage)]
	var tax_text := "国家默认" if is_uncovered else ("特化税制" if bool(row.get("has_custom_tax", false)) else "国家默认")
	var sub_text := "%d 格 · %d 聚落%s" % [
		int(row.get("cell_count", 0)),
		int(row.get("populated_count", 0)),
		" · 首都" if is_cap else "",
	]
	return {
		"id": int(row.get("id", -1)),
		"muted": is_uncovered,
		"tooltip": "%s\n下辖 %d 格（%d 处有居民聚落）\n人口 %s · 每日收入 %s · 建筑 %d 座（停业 %d），每日利润 %s" % [
			String(row.get("name", "")), int(row.get("cell_count", 0)),
			int(row.get("populated_count", 0)),
			count(float(row.get("population", 0.0))), money(float(row.get("income", 0.0))),
			int(row.get("units", 0)), int(row.get("suspended", 0)), money(float(row.get("profit", 0.0))),
		],
		"actions": UNCOVERED_ACTIONS if is_uncovered else DISTRICT_ACTIONS,
		"cells": {
			"name": {"text": String(row.get("name", "")), "sub": sub_text,
				"strong": did > 0 and did == active_district},
			"population": {"text": count(float(row.get("population", 0.0))),
				"value": float(row.get("population", 0.0))},
			"income": {"text": money(float(row.get("income_per_capita", 0.0))),
				"value": float(row.get("income_per_capita", 0.0))},
			"satisfaction": {"value": float(row.get("satisfaction", 0.0)),
				"text": percent(float(row.get("satisfaction", 0.0))),
				"bar_color": satisfaction_color(float(row.get("satisfaction", 0.0)))},
			"fill": {"value": float(row.get("fill_rate", 1.0)),
				"text": percent(float(row.get("fill_rate", 1.0))),
				"bar_color": satisfaction_color(float(row.get("fill_rate", 1.0)))},
			"unemployment": {"text": percent(float(row.get("unemployment", 0.0))),
				"value": float(row.get("unemployment", 0.0)),
				"color": UITokens.DOSSIER_OXBLOOD if float(row.get("unemployment", 0.0)) > 0.1 else UITokens.DOSSIER_INK},
			"buildings": {"text": "%d%s" % [int(row.get("units", 0)),
				"（%d）" % int(row.get("suspended", 0)) if float(row.get("suspended", 0.0)) > 0.0 else ""],
				"value": float(row.get("units", 0.0))},
			"shortage": {"text": shortage_text, "value": shortage,
				"color": UITokens.DOSSIER_OXBLOOD if shortage >= EconomyDossierViewModel.SHORTAGE_ALERT
					else UITokens.DOSSIER_INK_SOFT},
			"tax": {"text": tax_text,
				"color": UITokens.DOSSIER_INK if bool(row.get("has_custom_tax", false))
					else UITokens.DOSSIER_INK_SOFT},
		},
	}


func _rebuild_drilldown(animate: bool = false) -> void:
	if _drill_panel == null or _drill_wrapper == null:
		return
	if not _district_mode or not _district_rows_by_id.has(_expanded_row_id):
		if _drill_was_visible:
			_drill_was_visible = false
			UIAnimation.reveal_vertical(_drill_wrapper, _drill_panel, false)
		else:
			_drill_wrapper.visible = false
		return
	var row: Dictionary = _district_rows_by_id[_expanded_row_id]
	var members: Array = row.get("members", [])
	var is_uncovered := bool(row.get("is_uncovered", false))
	var center := int(row.get("center_cell", -1))
	_drill_header.text = "%s · 下属聚落（%d 处）" % [
		String(row.get("name", "")), members.size()]
	_drill_tax_btn.visible = not is_uncovered and int(row.get("district_id", -1)) > 0
	_drill_scope_btn.visible = not is_uncovered and center >= 0

	var used := 0
	for raw in members:
		if not (raw is Dictionary):
			continue
		var m: Dictionary = raw
		var cell_idx := int(m.get("cell", -1))
		var line := _acquire_drill_row(used)
		used += 1
		var icon := line.get_node("Icon") as IconBadge
		var is_center := bool(m.get("is_center", false))
		icon.set_semantic(&"action.pin" if is_center else &"family.workspace.people",
			UITokens.ACCENT if is_center else UITokens.ARCHIVE_INK_MUTED)
		var name_lbl := line.get_node("Title") as Label
		var role_txt := " · 治所" if is_center else ""
		name_lbl.text = "%s%s" % [String(m.get("name", "聚落")), role_txt]
		var stat_lbl := line.get_node("Metrics") as Label
		var shortage := float(m.get("shortage", 0.0))
		var sh_txt := " · 缺%s" % String(m.get("shortage_good", "")) \
			if shortage > 0.02 and not String(m.get("shortage_good", "")).is_empty() else ""
		stat_lbl.text = "人口 %s · 满意 %s · %d 座建筑%s" % [
			count(float(m.get("population", 0.0))),
			percent(float(m.get("satisfaction", 0.0))),
			int(m.get("units", 0)),
			sh_txt,
		]
		var scope_btn := line.get_node("BtnEco") as Button
		var loc_btn := line.get_node("BtnLoc") as Button
		scope_btn.set_meta("cell_idx", cell_idx)
		loc_btn.set_meta("cell_idx", cell_idx)
		line.visible = true

	for i in range(used, _drill_row_pool.size()):
		_drill_row_pool[i].visible = false

	_drill_list.visible = used > 0
	var need_reveal := animate or not _drill_was_visible
	_drill_was_visible = true
	if need_reveal:
		UIAnimation.reveal_vertical(_drill_wrapper, _drill_panel, true)
	else:
		_drill_wrapper.visible = true
		_drill_wrapper.custom_minimum_size.y = _drill_panel.get_combined_minimum_size().y


func _acquire_drill_row(index: int) -> HBoxContainer:
	if index < _drill_row_pool.size():
		return _drill_row_pool[index]
	var line := MemberRowScene.instantiate() as HBoxContainer
	var scope_btn := line.get_node("BtnEco") as Button
	scope_btn.text = "查看单格"
	scope_btn.pressed.connect(func() -> void:
		var c := int(scope_btn.get_meta("cell_idx", -1))
		if c >= 0:
			scope_requested.emit(c))
	var loc_btn := line.get_node("BtnLoc") as Button
	loc_btn.pressed.connect(func() -> void:
		var c := int(loc_btn.get_meta("cell_idx", -1))
		if c >= 0:
			locate_requested.emit(c))
	_drill_list.add_child(line)
	_drill_row_pool.append(line)
	return line


func _refresh_cities_fallback(vm: EconomyDossierViewModel) -> void:
	if _district_mode:
		_district_mode = false
		_table.set_columns(CITY_COLUMNS, "population")
	if _drill_wrapper != null:
		_drill_wrapper.visible = false
		_drill_was_visible = false
	var model := vm.cities_model()
	if not bool(model.get("ok", false)):
		_show_empty(_empty, _table, String(model.get("reason", "")))
		return
	_show_empty(_empty, _table, "")
	var rows: Array = []
	var city_count := 0
	var village_count := 0
	for row in model.rows:
		var village := bool(row.village)
		if village:
			village_count = int(row.count)
		else:
			city_count += 1
		rows.append(_city_ledger_row(row, vm.scope_cell))
	_summary.text = "%d 座城市%s" % [city_count,
		" · 另有 %d 处未命名村落" % village_count if village_count > 0 else ""]
	_table.selected_id = vm.scope_cell if vm.scope_cell >= 0 else null
	_table.set_rows(rows)


func _city_ledger_row(row: Dictionary, scope: int) -> Dictionary:
	var village := bool(row.village)
	var shortage := float(row.get("shortage", 0.0))
	var shortage_text := "无"
	if shortage > 0.02 and not String(row.get("shortage_good", "")).is_empty():
		shortage_text = "%s %s" % [row.shortage_good, percent(shortage)]
	return {"id": int(row.id), "muted": village,
		"tooltip": "%s\n人口 %s · 每日收入 %s\n建筑 %d 座（停业 %d），每日利润 %s" % [
			row.name, count(float(row.population)), money(float(row.income)),
			int(row.units), int(row.suspended), money(float(row.profit))],
		"actions": [] if village else CITY_ACTIONS,
		"cells": {
			"name": {"text": String(row.name), "sub": String(row.get("tier", "")),
				"strong": int(row.id) == scope},
			"population": {"text": count(float(row.population)), "value": float(row.population)},
			"income": {"text": money(float(row.income_per_capita)),
				"value": float(row.income_per_capita)},
			"satisfaction": {"value": float(row.satisfaction), "text": percent(float(row.satisfaction)),
				"bar_color": satisfaction_color(float(row.satisfaction))},
			"fill": {"value": float(row.fill_rate), "text": percent(float(row.fill_rate)),
				"bar_color": satisfaction_color(float(row.fill_rate))},
			"unemployment": {"text": percent(float(row.unemployment)), "value": float(row.unemployment),
				"color": UITokens.DOSSIER_OXBLOOD if float(row.unemployment) > 0.1 else UITokens.DOSSIER_INK},
			"buildings": {"text": "%d%s" % [int(row.units),
				"（%d）" % int(row.suspended) if float(row.suspended) > 0.0 else ""],
				"value": float(row.units)},
			"shortage": {"text": shortage_text, "value": shortage,
				"color": UITokens.DOSSIER_OXBLOOD if shortage >= EconomyDossierViewModel.SHORTAGE_ALERT
					else UITokens.DOSSIER_INK_SOFT},
		}}


func _on_row_selected(id) -> void:
	if _district_mode:
		var row_id := int(id)
		_expanded_row_id = -998 if _expanded_row_id == row_id else row_id
		_table.selected_id = _expanded_row_id if _expanded_row_id >= -1 else null
		_rebuild_drilldown(true)
		_emit_expanded_district_focus()
		return
	if int(id) >= 0:
		scope_requested.emit(int(id))


func _emit_expanded_district_focus() -> void:
	district_hover_focus_changed.emit(expanded_district_id())


func expanded_district_id() -> int:
	if _district_rows_by_id.has(_expanded_row_id):
		var row: Dictionary = _district_rows_by_id[_expanded_row_id]
		if not bool(row.get("is_uncovered", false)):
			return maxi(0, int(row.get("district_id", 0)))
	return 0


func _on_row_action(id, action_id: String) -> void:
	if _district_mode:
		var row_id := int(id)
		if not _district_rows_by_id.has(row_id):
			return
		var row: Dictionary = _district_rows_by_id[row_id]
		match action_id:
			"expand":
				_expanded_row_id = -998 if _expanded_row_id == row_id else row_id
				_table.selected_id = _expanded_row_id if _expanded_row_id >= -1 else null
				_rebuild_drilldown(true)
				_emit_expanded_district_focus()
			"tax":
				var did := int(row.get("district_id", 0))
				if did > 0:
					open_district_tax_requested.emit(did)
			"locate":
				var center := int(row.get("center_cell", -1))
				if center >= 0:
					locate_requested.emit(center)
		return
	if int(id) < 0:
		return
	match action_id:
		"scope":
			scope_requested.emit(int(id))
		"locate":
			locate_requested.emit(int(id))


func _on_drill_tax_pressed() -> void:
	if not _district_rows_by_id.has(_expanded_row_id):
		return
	var did := int((_district_rows_by_id[_expanded_row_id] as Dictionary).get("district_id", 0))
	if did > 0:
		open_district_tax_requested.emit(did)


func _on_drill_scope_pressed() -> void:
	if not _district_rows_by_id.has(_expanded_row_id):
		return
	var row: Dictionary = _district_rows_by_id[_expanded_row_id]
	var did := int(row.get("district_id", -1))
	var center := int(row.get("center_cell", -1))
	if did > 0 and center >= 0:
		district_scope_requested.emit(did, center)
