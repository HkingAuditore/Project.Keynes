extends MilitaryFramePanel

signal open_front(war: int, front: int)

const CommandPanel := preload("res://scripts/ui/components/military/military_front_command.gd")
const CapacityRows := preload("res://scripts/ui/components/military/military_capacity_rows.gd")
const SupplyPipeline := preload("res://scripts/ui/components/military/military_supply_pipeline.gd")
const PAGE_SIZE := 8
const CLASSES := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]

var submit: Callable
var _coverage_rows := CapacityRows.new()
var _coverage := UIControlParts.label()
var _network_rows := CapacityRows.new()
var _facilities := UIControlParts.label()
var _network := UIControlParts.label()
var _inventory_toggle := UIControlParts.button()
var _ledger := UIControlParts.v_box_container()
var _inventory_table := DossierLedgerTable.new()
var _batches_caption := UIControlParts.label()
var _batches_table := DossierLedgerTable.new()
var _pager := UIControlParts.h_flow_container()
var _prev := UIControlParts.button()
var _next := UIControlParts.button()
var _page := 0
var _rows: Array = []
var _front_strip := UIControlParts.h_flow_container()
var _fronts := UIControlParts.option_button()
var _go := UIControlParts.button()
var _front_summary := UIControlParts.label()
var _front_pipeline := SupplyPipeline.new()
var _lines := {}
var _vm
var _country := 0


func _ready() -> void:
	content_margin = Vector4(16, 14, 16, 14)
	var body := UIControlParts.v_box_container()
	body.add_theme_constant_override("separation", 10)
	add_child(body)

	# 1. 今日供给
	var header := UIControlParts.h_box_container()
	header.add_theme_constant_override("separation", 8)
	body.add_child(header)
	header.add_child(MilitaryPaperStyle.sticker("military.supply.ration", 34))
	var caption := UIControlParts.label()
	MilitaryPaperStyle.title(caption, 22)
	caption.text = "今日供给"
	caption.tooltip_text = "实供量 / 日需求量与各处最低余量天数（不含在途）。"
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(caption)
	body.add_child(_coverage_rows)
	_coverage.theme_type_variation = &"PKDossierCaption"
	_coverage.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_coverage)

	body.add_child(MilitaryPaperRule.new())

	# 2. 仓储与运输
	var title_strip := UIControlParts.h_box_container()
	title_strip.add_theme_constant_override("separation", 8)
	body.add_child(title_strip)
	title_strip.add_child(MilitaryPaperStyle.sticker("military.plan.barracks", 34))
	var title := UIControlParts.label()
	MilitaryPaperStyle.title(title, 22)
	title.text = "仓储与运输"
	title_strip.add_child(title)
	_facilities.theme_type_variation = &"PKDossierCaption"
	_facilities.size_flags_horizontal = SIZE_EXPAND_FILL
	_facilities.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_facilities.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_facilities.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_strip.add_child(_facilities)
	body.add_child(_network_rows)
	_network.theme_type_variation = &"PKDossierCaption"
	_network.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_network)

	_inventory_toggle.toggle_mode = true
	_inventory_toggle.size_flags_horizontal = SIZE_EXPAND_FILL
	_inventory_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_inventory_toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	MilitaryPaperStyle.ink_link(_inventory_toggle)
	_inventory_toggle.toggled.connect(_toggle_ledger)
	body.add_child(_inventory_toggle)

	_ledger.add_theme_constant_override("separation", 8)
	_ledger.visible = false
	body.add_child(_ledger)
	_inventory_table.empty_text = ""
	_inventory_table.set_columns([
		{"id": "good", "label": "物资", "kind": "text", "expand": true, "min_width": 96.0},
		{"id": "local", "label": "部队现存", "kind": "number", "width": 74.0, "optional": true},
		{"id": "warehouse", "label": "仓库", "kind": "number", "width": 68.0},
		{"id": "transit", "label": "在途", "kind": "number", "width": 68.0},
		{"id": "ordered", "label": "待购", "kind": "number", "width": 68.0, "optional": true},
		{"id": "status", "label": "状态", "kind": "text", "width": 116.0},
	], "warehouse")
	_ledger.add_child(_inventory_table)

	_batches_caption.theme_type_variation = &"PKDossierCaption"
	_ledger.add_child(_batches_caption)
	_batches_table.empty_text = ""
	_batches_table.set_columns([
		{"id": "good", "label": "在途物资", "kind": "text", "width": 96.0},
		{"id": "route", "label": "发运路线", "kind": "text", "expand": true, "min_width": 140.0},
		{"id": "qty", "label": "数量", "kind": "number", "width": 64.0},
		{"id": "status", "label": "状态", "kind": "text", "width": 124.0},
	], "qty")
	_ledger.add_child(_batches_table)
	_prev.text = "上一页"
	_next.text = "下一页"
	MilitaryPaperStyle.ink_link(_prev)
	MilitaryPaperStyle.ink_link(_next)
	_prev.pressed.connect(func(): _show_page(_page - 1))
	_next.pressed.connect(func(): _show_page(_page + 1))
	_pager.add_child(_prev)
	_pager.add_child(_next)
	_ledger.add_child(_pager)

	# 3. 战线保障
	_front_strip.add_theme_constant_override("h_separation", 8)
	body.add_child(_front_strip)
	_front_strip.add_child(MilitaryPaperStyle.sticker("military.plan.quality", 34))
	var front_title := UIControlParts.label()
	MilitaryPaperStyle.title(front_title, 22)
	front_title.text = "战线保障"
	front_title.custom_minimum_size.x = 104
	front_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_front_strip.add_child(front_title)
	_fronts.fit_to_longest_item = false
	_fronts.clip_text = true
	_fronts.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_fronts.custom_minimum_size.x = 180
	_fronts.size_flags_horizontal = SIZE_EXPAND_FILL
	_fronts.item_selected.connect(func(_idx): _show_front())
	_front_strip.add_child(_fronts)
	_go.text = "前往指挥"
	MilitaryPaperStyle.ink_link(_go)
	_go.pressed.connect(_open_selected)
	_front_strip.add_child(_go)
	_front_summary.theme_type_variation = &"PKDossierCaption"
	_front_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_front_summary)
	body.add_child(_front_pipeline)


func refresh(vm) -> void:
	var snapshot: Dictionary = vm.snapshot()
	var has_logistics: bool = not snapshot.get("reserve_options", PackedInt32Array()).is_empty() \
		or not snapshot.get("reserve_coverage", []).is_empty() \
		or not snapshot.get("supply_network", {}).is_empty()
	visible = has_logistics
	if not visible:
		return
	if int(snapshot.get("country", 0)) != _country:
		_country = int(snapshot.get("country", 0))
		_inventory_toggle.button_pressed = false
		_fronts.clear()
		_page = 0
	_vm = vm
	_refresh_coverage(vm, snapshot)
	_refresh_network(snapshot)
	_rows = snapshot.get("supply_network", {}).get("batches", [])
	_refresh_inventory(vm, snapshot.get("supply_network", {}).get("inventory", []))
	_show_page(_page)
	_refresh_fronts(snapshot)


func _refresh_coverage(vm, snapshot: Dictionary) -> void:
	var rows := []
	for row in snapshot.get("reserve_coverage", []):
		var need := int(row.daily_need)
		var met := int(row.fulfilled)
		var ratio := clampf(float(met) / float(maxi(1, need)), 0.0, 1.0) if need > 0 else 1.0
		var pct := roundi(ratio * 100.0)
		var num_text := "%s / %s · %d%%" % [
			MilitaryPaperStyle.format_goods(met),
			MilitaryPaperStyle.format_goods(need), pct]
		var least := int(row.least_days)
		var note := "最低 %s · 余 %d 天" % [vm.cell_name(row.weakest_cell), least]
		var note_color := UITokens.DOSSIER_OXBLOOD if least <= 3 else (
			UITokens.DOSSIER_BRASS if least <= 7 else UITokens.DOSSIER_INK_MUTED)
		rows.append([CLASSES[row.class_id], met, need, note,
			MilitaryPaperStyle.ratio_ink(ratio), num_text, note_color])
	_coverage_rows.display(rows)
	_coverage.visible = rows.is_empty()
	_coverage.text = "今日暂无军需消耗" if rows.is_empty() else ""


func _refresh_network(snapshot: Dictionary) -> void:
	var net: Dictionary = snapshot.get("supply_network", {})
	if net.is_empty():
		_network_rows.display([])
		_facilities.visible = false
		_network.visible = true
		_network.remove_theme_color_override("font_color")
		_network.text = "尚无仓储与运输记录。"
		return
	var capacity := []
	var storage := int(net.get("storage", 0))
	var used := int(net.get("used", 0))
	var committed := int(net.get("committed", 0))
	if storage or used or committed:
		var s_ratio := clampf(float(used) / float(maxi(1, storage)), 0.0, 1.0)
		var s_text := "%s / %s" % [
			UITokens.format_compact_number_cn(float(used), 1),
			UITokens.format_compact_number_cn(float(storage), 1)]
		capacity.append(["已用仓容", used, storage,
			"预占 %s" % UITokens.format_compact_number_cn(float(committed), 1) if committed else "",
			MilitaryPaperStyle.load_ink(s_ratio, UITokens.DOSSIER_SLATE), s_text])
	var cap := int(net.get("capacity", 0))
	var occ := int(net.get("occupied", 0))
	var disp := int(net.get("dispatched", 0))
	if cap or occ or disp:
		var t_ratio := clampf(float(occ) / float(maxi(1, cap)), 0.0, 1.0)
		var t_text := "%s / %s" % [
			UITokens.format_compact_number_cn(float(occ), 1),
			UITokens.format_compact_number_cn(float(cap), 1)]
		capacity.append(["在途运力", occ, cap,
			"今日发运 %s" % UITokens.format_compact_number_cn(float(disp), 1) if disp else "",
			MilitaryPaperStyle.load_ink(t_ratio, UITokens.DOSSIER_VERDIGRIS), t_text])
	_network_rows.display(capacity)
	var sites := PackedStringArray()
	if int(net.get("warehouses", 0)): sites.append("仓库 %d" % int(net.warehouses))
	if int(net.get("hubs", 0)): sites.append("枢纽 %d" % int(net.hubs))
	if int(net.get("stations", 0)): sites.append("补给站 %d" % int(net.stations))
	_facilities.text = " · ".join(sites)
	_facilities.visible = not sites.is_empty()
	var notes := PackedStringArray()
	if not int(net.get("warehouses", 0)):
		notes.append("尚无后勤仓库 · 当前由部队就地采购")
	var reasons := {"disconnected": "陆路不通", "short_supply": "周边货源不足",
		"short_funds": "采购军费不足", "short_storage": "仓容不足",
		"short_lift": "运力不足", "short_carriers": "缺载运工具"}
	var shortage := false
	for reason in reasons:
		if int(net.get(reason, 0)) > 0:
			shortage = true
			notes.append("%s（%d 项）" % [reasons[reason], int(net[reason])])
	_network.visible = not notes.is_empty()
	_network.text = "　·　".join(notes)
	_network.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if shortage else UITokens.DOSSIER_INK_MUTED)


# Keep the route table selectable inside the same inventory disclosure.
func place_convoys(grid: Control, fallback: Control) -> void:
	var parent: Control = _ledger if visible else fallback
	if grid.get_parent() != parent:
		grid.reparent(parent, false)


func _toggle_ledger(open: bool) -> void:
	_ledger.visible = open
	_update_toggle_prefix()


func _update_toggle_prefix() -> void:
	var body := _inventory_toggle.text.trim_prefix("▾  ").trim_prefix("▸  ")
	if not body.is_empty():
		_inventory_toggle.text = ("▾  " if _inventory_toggle.button_pressed else "▸  ") + body


func _refresh_inventory(vm, rows: Array) -> void:
	var parts := PackedStringArray()
	if not rows.is_empty(): parts.append("库存与在途 %d 类" % rows.size())
	var blocked := 0
	var delayed := 0
	for batch in _rows:
		if batch.status == "blocked": blocked += 1
		elif batch.status == "delayed": delayed += 1
	var convoys: Array = vm.snapshot().get("convoys", [])
	var risk := convoys.filter(func(c): return c.get("risk_q16", 0) >= 16384).size()
	if risk: parts.append("高风险车队 %d 支" % risk)
	elif not convoys.is_empty(): parts.append("在途车队 %d 支" % convoys.size())
	elif not _rows.is_empty(): parts.append("发运 %d 批" % _rows.size())
	if blocked: parts.append("断路 %d 批" % blocked)
	if delayed: parts.append("延误 %d 批" % delayed)
	_inventory_toggle.text = ("▾  " if _inventory_toggle.button_pressed else "▸  ") + " · ".join(parts) \
		if not parts.is_empty() else ""
	_inventory_toggle.visible = not parts.is_empty()
	_inventory_toggle.disabled = parts.is_empty()
	if parts.is_empty():
		_inventory_toggle.button_pressed = false
		_ledger.visible = false
	_inventory_table.visible = not rows.is_empty()
	if rows.is_empty():
		_inventory_table.set_rows([])
		return
	var table_rows: Array = []
	for row in rows:
		var title := _good_name(vm, row.good)
		var status_text := "正常"
		var status_color := UITokens.DOSSIER_VERDIGRIS
		if int(row.blocked) > 0:
			status_text = "断路 %s" % MilitaryPaperStyle.format_goods(int(row.blocked))
			status_color = UITokens.DOSSIER_OXBLOOD
		elif int(row.delayed) > 0:
			status_text = "延误 %s" % MilitaryPaperStyle.format_goods(int(row.delayed))
			status_color = UITokens.DOSSIER_BRASS
		elif int(row.earliest) >= 0:
			status_text = "%s 到" % WorldClock.date_text_for_day(int(row.earliest))
			status_color = UITokens.DOSSIER_INK_MUTED
		table_rows.append({
			"id": int(row.good),
			"tooltip": "%s\n部队现存 %s · 仓库 %s · 在途 %s · 待购 %s" % [
				title,
				MilitaryPaperStyle.format_goods(int(row.local)),
				MilitaryPaperStyle.format_goods(int(row.warehouse)),
				MilitaryPaperStyle.format_goods(int(row.transit)),
				MilitaryPaperStyle.format_goods(int(row.ordered))],
			"cells": {
				"good": {"text": title},
				"local": {"text": MilitaryPaperStyle.format_goods(int(row.local)), "sort": float(row.local)},
				"warehouse": {"text": MilitaryPaperStyle.format_goods(int(row.warehouse)), "sort": float(row.warehouse)},
				"transit": {"text": MilitaryPaperStyle.format_goods(int(row.transit)), "sort": float(row.transit)},
				"ordered": {"text": MilitaryPaperStyle.format_goods(int(row.ordered)), "sort": float(row.ordered)},
				"status": {"text": status_text, "color": status_color},
			},
		})
	_inventory_table.set_rows(table_rows)


func _good_name(vm, good: int) -> String:
	var title: String = vm._good_label(good) if good >= 0 else vm._category_label(-1 - good)
	if title.is_empty() or title == "未知物资":
		return "物资" if good >= 0 else "装备"
	return title


func _selected() -> int:
	return int(_fronts.get_item_metadata(_fronts.selected)) if _fronts.selected >= 0 else 0


func _refresh_fronts(snapshot: Dictionary) -> void:
	var previous := _selected()
	_lines.clear()
	_fronts.clear()
	var places := {}
	for row in _vm.front_rows():
		places[row.front_id] = row.zone
	var zone_counts := {}
	for line in snapshot.get("fronts", []):
		var z := String(places.get(line.front_id, ""))
		if not z.is_empty():
			zone_counts[z] = int(zone_counts.get(z, 0)) + 1
	for line in snapshot.get("fronts", []):
		_lines[line.front_id] = line
		var z := String(places.get(line.front_id, "接触中断"))
		var label := "%s #%d" % [z, line.front_id] if int(zone_counts.get(z, 0)) > 1 else z
		_fronts.add_item("%s · %s优先级" % [label, CommandPanel.PRIORITIES[line.supply_priority]])
		_fronts.set_item_metadata(_fronts.item_count - 1, line.front_id)
		if previous == line.front_id:
			_fronts.select(_fronts.item_count - 1)
	_show_front()


func focus_front(front: int) -> bool:
	for index in _fronts.item_count:
		if _fronts.get_item_metadata(index) == front:
			_fronts.select(index)
			_show_front()
			return true
	return false


func _show_front() -> void:
	var line: Dictionary = _lines.get(_selected(), {})
	var shown := not line.is_empty()
	_go.visible = shown
	_fronts.visible = shown
	_front_strip.visible = shown
	_front_summary.visible = shown
	if not shown:
		_front_pipeline.set_flows([], true)
		_front_summary.text = ""
		return
	var flows: Array = line.get("supply_flow", [])
	_front_pipeline.set_flows(flows, true)
	var parts := PackedStringArray(["驻守 %d 个军团" % int(line.assigned_corps)])
	if not bool(line.get("active", true)):
		parts.append("接触中断")
	if not _front_pipeline.visible:
		parts.append("今日暂无新增补给申请")
	_front_summary.text = "　·　".join(parts)


func _open_selected() -> void:
	var line: Dictionary = _lines.get(_selected(), {})
	if not line.is_empty():
		open_front.emit(line.war_id, line.front_id)


func _show_page(page: int) -> void:
	var pages := ceili(float(_rows.size()) / PAGE_SIZE)
	_page = clampi(page, 0, maxi(0, pages - 1))
	# Only show the separate batch table when there are abnormal batches or no convoy rows to display.
	var convoys: Array = _vm.snapshot().get("convoys", []) if _vm != null else []
	var has_alert := false
	for row in _rows:
		if row.status in ["blocked", "delayed"]:
			has_alert = true
			break
	var show_batches := pages > 0 and (has_alert or convoys.is_empty())
	_batches_table.visible = show_batches
	_batches_caption.visible = show_batches
	_pager.visible = show_batches and pages > 1
	_prev.disabled = _page == 0
	_next.disabled = _page + 1 >= pages
	if not show_batches:
		_batches_table.set_rows([])
		return
	_batches_caption.text = "异常与零散运单" + ("（%d / %d 页）" % [_page + 1, pages] if pages > 1 else "")
	var table_rows: Array = []
	for index in range(_page * PAGE_SIZE, mini((_page + 1) * PAGE_SIZE, _rows.size())):
		var row: Dictionary = _rows[index]
		var destination: String = _vm.cell_name(row.destination) if row.destination >= 0 else "目的地失效"
		var route := "%s → %s" % [_vm.cell_name(row.origin), destination]
		var status_text := "%s 到" % WorldClock.date_text_for_day(int(row.eta))
		var status_color := UITokens.DOSSIER_INK_MUTED
		if row.status == "blocked":
			status_text = "断路 %d 天" % int(row.blocked_days)
			status_color = UITokens.DOSSIER_OXBLOOD
		elif row.status == "delayed":
			status_text = "延误"
			status_color = UITokens.DOSSIER_BRASS
		table_rows.append({
			"id": int(row.id),
			"tooltip": "%s × %s\n%s（现至 %s）· %s" % [
				_good_name(_vm, row.good), MilitaryPaperStyle.format_goods(int(row.qty)),
				route, _vm.cell_name(row.current), status_text],
			"cells": {
				"good": {"text": _good_name(_vm, row.good)},
				"route": {"text": route, "sub": "现至 " + _vm.cell_name(row.current)},
				"qty": {"text": MilitaryPaperStyle.format_goods(int(row.qty)), "sort": float(row.qty)},
				"status": {"text": status_text, "color": status_color},
			},
		})
	_batches_table.set_rows(table_rows)
