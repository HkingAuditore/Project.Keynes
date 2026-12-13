extends MilitaryFramePanel

signal open_front(war: int, front: int)

const CommandPanel := preload("res://scripts/ui/components/military/military_front_command.gd")
const PAGE_SIZE := 8
const TRANSPORT_HINT := "按就地采购后剩余的可用军需资金计算。暂停采购不会撤销在途运输，也不会停用已有载运物资。"
var _front_strip := HFlowContainer.new()
var _fronts := OptionButton.new()
var _detail := Label.new()
var _go := Button.new()
var _lines := {}
var _batches := Label.new()
var _pager := HFlowContainer.new()
var _prev := Button.new()
var _next := Button.new()
var _page := 0
var _rows: Array = []
var _vm

const TIERS := ["节约", "标准", "充足", "战备储存"]
const CLASSES := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
var submit: Callable
const CapacityRows := preload("res://scripts/ui/components/military/military_capacity_rows.gd")
var _coverage_rows := CapacityRows.new()
var _network_rows := CapacityRows.new()
var _options := OptionButton.new()
var _published_reserve := -1
var _published_transport := -1
const TRANSPORT := ["暂停采购", "节约 · 5%", "标准 · 10%", "优先 · 20%"]
var _transport := OptionButton.new()
var _facilities := Label.new()
var _network := Label.new()
var _inventory_toggle := Button.new()
var _inventory := Label.new()
var _ledger := VBoxContainer.new()
var _transport_feedback := Label.new()
var _transport_pending := -1
var _transport_due := -1
var _coverage := Label.new()
var _feedback := Label.new()
var _country := 0
var _pending := -1
var _due := -1


func _ready() -> void:
	content_margin = Vector4(14, 12, 14, 12)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(MilitaryPaperStyle.sticker("military.supply.ration", 38))
	var caption := Label.new()
	MilitaryPaperStyle.title(caption)
	caption.text = "今日供给"
	caption.tooltip_text = "满足量 / 需求量。余量按消耗后、就地征用前的库存折算，不含在途物资。"
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(caption)
	_options.custom_minimum_size.x = 300
	header.add_child(_options)
	for tier in TIERS: _options.add_item(tier)
	_options.item_selected.connect(_choose)
	_options.tooltip_text = "任一消耗品低于目标的一半时申请补足。实际入库取决于成交和运输，不会直接增加库存。"
	body.add_child(_coverage_rows)
	_coverage.theme_type_variation = &"PKDossierCaption"
	for label in [_coverage, _feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_feedback.visible = false
	var title := Label.new()
	MilitaryPaperStyle.title(title)
	title.text = "仓储与运输"
	var title_strip := HBoxContainer.new()
	body.add_child(title_strip)
	title_strip.add_child(MilitaryPaperStyle.sticker("military.plan.barracks", 38))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title_strip.add_child(title)
	_transport.custom_minimum_size.x = 300
	title_strip.add_child(_transport)
	for tier in TRANSPORT: _transport.add_item("载运采购上限 · " + tier)
	_transport.tooltip_text = TRANSPORT_HINT
	_transport.item_selected.connect(_choose_transport)
	body.add_child(_network_rows)
	_network.theme_type_variation = &"PKDossierCaption"
	_facilities.theme_type_variation = &"PKDossierCaption"
	for label in [_facilities, _network, _transport_feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_transport_feedback.visible = false
	_inventory_toggle.toggle_mode = true
	_inventory_toggle.size_flags_horizontal = SIZE_EXPAND_FILL
	_inventory_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_inventory_toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	MilitaryPaperStyle.ink_link(_inventory_toggle)
	_inventory_toggle.toggled.connect(_toggle_ledger)
	body.add_child(_inventory_toggle)
	body.add_child(_ledger)
	_ledger.visible = false
	_inventory.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ledger.add_child(_inventory)
	_ledger.add_child(_pager)
	_prev.pressed.connect(func(): _show_page(_page - 1))
	_next.pressed.connect(func(): _show_page(_page + 1))
	_pager.add_child(_prev)
	_pager.add_child(_next)
	_batches.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ledger.add_child(_batches)
	var front_title := Label.new()
	MilitaryPaperStyle.title(front_title)
	front_title.text = "战线保障"
	body.add_child(_front_strip)
	_front_strip.add_child(MilitaryPaperStyle.sticker("military.plan.quality", 38))
	front_title.custom_minimum_size.x = 106
	front_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_front_strip.add_child(front_title)
	_fronts.fit_to_longest_item = false
	_fronts.custom_minimum_size.x = 280
	_fronts.item_selected.connect(func(_idx): _show_front())
	_front_strip.add_child(_fronts)
	_go.text = "调配战线"
	_go.pressed.connect(_open_selected)
	_front_strip.add_child(_go)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_detail)


func refresh(vm) -> void:
	var snapshot: Dictionary = vm.snapshot()
	var horizons: PackedInt32Array = snapshot.get("reserve_options", PackedInt32Array())
	visible = horizons.size() == TIERS.size()
	if not visible:
		return
	if snapshot.country != _country:
		_country = snapshot.country
		_pending = -1
		_feedback.visible = false
		_transport_pending = -1
		_transport_feedback.visible = false
		_inventory_toggle.button_pressed = false
		_fronts.clear()
		_page = 0
	_vm = vm
	_refresh_fronts(snapshot)
	_rows = snapshot.get("supply_network", {}).get("batches", [])
	_show_page(_page)
	_refresh_transport(snapshot)
	_refresh_inventory(vm, snapshot.get("supply_network", {}).get("inventory", []))
	if _pending >= 0 and int(snapshot.published_day) >= _due:
		_feedback.text = "" if snapshot.reserve_policy == _pending else "储备目标未生效"
		_feedback.visible = not _feedback.text.is_empty()
		_pending = -1
	_published_reserve = snapshot.reserve_policy
	_options.select(_published_reserve)
	_options.disabled = _pending >= 0
	for tier in TIERS.size():
		_options.set_item_text(tier, "储备目标 · %s %d 天" % [TIERS[tier], horizons[tier]])
		_options.set_item_disabled(tier, tier == _published_reserve)
	var rows := []
	for row in snapshot.get("reserve_coverage", []):
		rows.append([CLASSES[row.class_id], row.fulfilled, row.daily_need,
			"最低 %s · %d 天" % [vm.cell_name(row.weakest_cell), row.least_days], UITokens.DOSSIER_VERDIGRIS])
	_coverage_rows.display(rows)
	_coverage.visible = rows.is_empty()
	_coverage.text = "今日暂无消耗" if rows.is_empty() else ""


func _choose(tier: int) -> void:
	_options.select(_published_reserve)
	if tier == _published_reserve or tier < 0 or tier >= TIERS.size() or _pending >= 0 or not submit.is_valid():
		return
	var ticket: Dictionary = submit.call(&"military.policy.set_reserve", {"tier": tier})
	_feedback.visible = true
	_feedback.text = ticket.get("message", "储备目标未受理。")
	if ticket.get("ok", false) and ticket.has("effective_day"):
		_pending = tier
		_due = ticket.effective_day
		_options.disabled = true


func _refresh_transport(snapshot: Dictionary) -> void:
	var current := int(snapshot.get("transport_policy", -1))
	if _transport_pending >= 0 and int(snapshot.published_day) >= _transport_due:
		_transport_feedback.text = "" if current == _transport_pending else "运输预算未生效"
		_transport_feedback.visible = not _transport_feedback.text.is_empty()
		_transport_pending = -1
	_published_transport = current
	_transport.select(current)
	_transport.disabled = current < 0 or _transport_pending >= 0
	for tier in TRANSPORT.size(): _transport.set_item_disabled(tier, current == tier)
	var net: Dictionary = snapshot.get("supply_network", {})
	_facilities.visible = not net.is_empty()
	_network.visible = true
	if net.is_empty():
		_network_rows.display([])
		_network.remove_theme_color_override("font_color")
		_network.text = "尚无运输报告。"
		return
	var capacity := []
	if net.storage or net.used or net.committed:
		capacity.append(["已用仓容", net.used, net.storage, "预占 %d" % net.committed if net.committed else "", UITokens.DOSSIER_SLATE])
	if net.capacity or net.occupied or net.dispatched:
		capacity.append(["在途运力", net.occupied, net.capacity, "今日发运 %d" % net.dispatched if net.dispatched else "", UITokens.DOSSIER_BRASS])
	_network_rows.display(capacity)
	var sites := PackedStringArray()
	if net.warehouses: sites.append("仓库 %d" % net.warehouses)
	if net.hubs: sites.append("枢纽 %d" % net.hubs)
	if net.stations: sites.append("补给站 %d" % net.stations)
	_facilities.text = "　".join(sites)
	_facilities.visible = not sites.is_empty()
	var lines := PackedStringArray()
	if not net.warehouses:
		lines.append("暂无可用仓库，仍可就地采购。")
	var reasons := {"disconnected": "陆路不通", "short_supply": "仓库周边货源不足", "short_funds": "采购资金不足",
			"short_storage": "仓容不足", "short_lift": "运力不足", "short_carriers": "载运物资不足"}
	var shortage := false
	for reason in reasons:
		if net.get(reason, 0) > 0:
			shortage = true
			lines.append("%s · %d 项" % [reasons[reason], net[reason]])
	_network.visible = not lines.is_empty()
	_network.text = "\n".join(lines)
	_network.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD if shortage else UITokens.DOSSIER_INK_SOFT)


# Keep the route table selectable inside the same inventory disclosure. A
# publication without reserve options still exposes its convoy diagnostics.
func place_convoys(grid: Control, fallback: Control) -> void:
	var parent: Control = _ledger if visible else fallback
	if grid.get_parent() != parent:
		grid.reparent(parent, false)


func _toggle_ledger(open: bool) -> void:
	_ledger.visible = open
	_inventory.visible = open and not _inventory.text.is_empty()


func _refresh_inventory(vm, rows: Array) -> void:
	var parts := PackedStringArray()
	if not rows.is_empty(): parts.append("库存与订单 %d 类" % rows.size())
	if not _rows.is_empty(): parts.append("在途 %d 批" % _rows.size())
	var blocked := 0
	var delayed := 0
	for batch in _rows:
		if batch.status == "blocked": blocked += 1
		elif batch.status == "delayed": delayed += 1
	var convoys: Array = vm.snapshot().get("convoys", [])
	var risk := convoys.filter(func(c): return c.get("risk_q16", 0) >= 16384).size()
	if risk: parts.append("高风险车队 %d 支" % risk)
	elif not convoys.is_empty() and _rows.is_empty(): parts.append("车队 %d 支" % convoys.size())
	if blocked: parts.append("断路 %d 批" % blocked)
	if delayed: parts.append("延误 %d 批" % delayed)
	# A budget split is not cargo. Keep it accessible without an empty disclosure.
	_transport.tooltip_text = TRANSPORT_HINT
	if parts.is_empty() and vm.snapshot().has("procurement_share_bp"):
		_transport.tooltip_text += "\n" + vm._procurement_share_text()
	_inventory_toggle.text = " · ".join(parts)
	_inventory_toggle.visible = not parts.is_empty()
	_inventory_toggle.disabled = parts.is_empty()
	if parts.is_empty(): _inventory_toggle.button_pressed = false
	_inventory.visible = _ledger.visible and not rows.is_empty()
	if rows.is_empty():
		_inventory.tooltip_text = ""
		_inventory.text = ""
		return
	_inventory.tooltip_text = "待结算不计入库存；受阻与延误已计入在途。"
	var lines := PackedStringArray(["单位：千分之一件"])
	for row in rows:
		var title := _good_name(vm, row.good)
		lines.append("%s　驻地及部队等 %d　仓库 %d　载运专用 %d　待结算 %d　运输中 %d" % [
			title, row.local, row.warehouse, row.carriers, row.ordered, row.transit])
		var timing := PackedStringArray()
		if row.earliest >= 0:
			timing.append("最早第 %d 日抵达" % row.earliest)
		if row.blocked > 0:
			timing.append("断路受阻 %d" % row.blocked)
		if row.delayed > 0:
			timing.append("超过预计日期 %d" % row.delayed)
		if not timing.is_empty():
			lines.append("　" + "，".join(timing))
	_inventory.text = "\n".join(lines)


func _choose_transport(tier: int) -> void:
	_transport.select(_published_transport)
	if _published_transport < 0 or tier == _published_transport or tier < 0 or tier >= TRANSPORT.size(): return
	if _transport_pending >= 0 or not submit.is_valid():
		return
	var ticket: Dictionary = submit.call(&"military.policy.set_transport", {"tier": tier})
	_transport_feedback.visible = true
	_transport_feedback.text = ticket.get("message", "运输预算未受理。")
	if ticket.get("ok", false) and ticket.has("effective_day"):
		_transport_pending = tier
		_transport_due = ticket.effective_day
		_transport.disabled = true


func _good_name(vm, good: int) -> String:
	var title: String = vm._good_label(good) if good >= 0 else vm._category_label(-1 - good)
	if title.is_empty() or title == "未知物资":
		return "物资 #%d" % good if good >= 0 else "装备类别 #%d" % (-1 - good)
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
	for line in snapshot.get("fronts", []):
		_lines[line.front_id] = line
		_fronts.add_item("#%d · %s · %s优先级" % [line.front_id, places.get(line.front_id, "接触中断"),
			CommandPanel.PRIORITIES[line.supply_priority]])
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
	_go.visible = not line.is_empty()
	_fronts.visible = _go.visible
	_front_strip.visible = _go.visible
	_detail.visible = _go.visible
	if line.is_empty():
		_detail.text = ""
		return
	var flow := CommandPanel.supply_text(line)
	_detail.text = "%d 个军团" % line.assigned_corps
	if not line.active and not "接触中断" in _fronts.text: _detail.text += "　·　接触中断"
	_detail.text += flow if flow else "　·　今日没有净申请"


func _open_selected() -> void:
	var line: Dictionary = _lines.get(_selected(), {})
	if not line.is_empty():
		open_front.emit(line.war_id, line.front_id)


func _show_page(page: int) -> void:
	var pages := ceili(float(_rows.size()) / PAGE_SIZE)
	_page = clampi(page, 0, maxi(0, pages - 1))
	_batches.visible = pages > 0
	_pager.visible = pages > 1
	_prev.text = "上一页"
	_next.text = "下一页"
	_prev.disabled = _page == 0
	_next.disabled = _page + 1 >= pages
	if not pages:
		_batches.text = ""
		return
	var caption := "运单（千分之一件）"
	if pages > 1: caption += "　%d / %d 页" % [_page + 1, pages]
	var lines := PackedStringArray([caption])
	for index in range(_page * PAGE_SIZE, mini((_page + 1) * PAGE_SIZE, _rows.size())):
		var row: Dictionary = _rows[index]
		var destination: String = _vm.cell_name(row.destination) if row.destination >= 0 else "目的地已失效"
		var timing := "预计第 %d 日抵达" % row.eta
		if row.status == "blocked":
			timing = "断路 %d 天" % row.blocked_days
		elif row.status == "delayed":
			timing = "已延误，原定第 %d 日" % row.eta
		lines.append("#%d　%s × %d　%s → %s\n第 %d 日发出　现至 %s　·　%s" % [row.id,
			_good_name(_vm, row.good), row.qty, _vm.cell_name(row.origin), destination,
			row.departed, _vm.cell_name(row.current), timing])
	_batches.text = "\n".join(lines)
