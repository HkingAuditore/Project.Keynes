extends MilitaryFramePanel

signal open_front(war: int, front: int)

const CommandPanel := preload("res://scripts/ui/components/military/military_front_command.gd")
const PAGE_SIZE := 8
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
var _options: Array[Button] = []
const TRANSPORT := ["暂停采购", "节约 · 5%", "标准 · 10%", "优先 · 20%"]
var _transport: Array[Button] = []
var _network := Label.new()
var _inventory_toggle := Button.new()
var _inventory := Label.new()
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
	var header := Label.new()
	header.theme_type_variation = &"PKDossierKicker"
	header.text = "全国储备目标"
	body.add_child(header)
	var choices := HFlowContainer.new()
	body.add_child(choices)
	for tier in TIERS.size():
		var button := Button.new()
		button.pressed.connect(_choose.bind(tier))
		button.tooltip_text = "任一消耗品低于目标的一半时申请补足。实际入库取决于成交和运输，不会直接增加库存。"
		choices.add_child(button)
		_options.append(button)
	for label in [_coverage, _feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_feedback.visible = false
	var title := Label.new()
	title.theme_type_variation = &"PKDossierKicker"
	title.text = "仓储与运输 · 载运物资采购上限"
	body.add_child(title)
	var transport_choices := HFlowContainer.new()
	body.add_child(transport_choices)
	for tier in TRANSPORT.size():
		var button := Button.new()
		button.pressed.connect(_choose_transport.bind(tier))
		button.tooltip_text = "按就地采购后剩余的可用军需资金计算。暂停采购不会撤销在途运输，也不会停用已有载运物资。"
		transport_choices.add_child(button)
		_transport.append(button)
	for label in [_network, _transport_feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_transport_feedback.visible = false
	var front_title := Label.new()
	front_title.theme_type_variation = &"PKDossierKicker"
	front_title.text = "各战线保障"
	body.add_child(front_title)
	var bar := HFlowContainer.new()
	body.add_child(bar)
	_fronts.fit_to_longest_item = false
	_fronts.custom_minimum_size.x = 280
	_fronts.item_selected.connect(func(_idx): _show_front())
	bar.add_child(_fronts)
	_go.text = "调整战线指令与优先级"
	_go.pressed.connect(_open_selected)
	bar.add_child(_go)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_detail)
	_inventory_toggle.toggle_mode = true
	_inventory_toggle.toggled.connect(func(open: bool): _inventory.visible = open)
	body.add_child(_inventory_toggle)
	_inventory.visible = false
	_inventory.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_inventory)
	body.add_child(_pager)
	_prev.pressed.connect(func(): _show_page(_page - 1))
	_next.pressed.connect(func(): _show_page(_page + 1))
	_pager.add_child(_prev)
	_pager.add_child(_next)
	_batches.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_batches)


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
		_feedback.text = "储备目标已调整。" if snapshot.reserve_policy == _pending else "本次调整未生效，请核对最新储备目标。"
		_pending = -1
	for tier in TIERS.size():
		var current: bool = tier == snapshot.reserve_policy
		_options[tier].text = ("当前 · " if current else "") + "%s %d 天" % [TIERS[tier], horizons[tier]]
		_options[tier].disabled = current or _pending >= 0
	var lines := PackedStringArray()
	for row in snapshot.get("reserve_coverage", []):
		lines.append("%s　今日满足 %d / %d　·　%s 余量最少，可用 %d 整天" % [
			CLASSES[row.class_id], row.fulfilled, row.daily_need, vm.cell_name(row.weakest_cell), row.least_days])
	if lines.is_empty():
		_coverage.text = "尚无当日消耗记录。储备目标不会直接生成物资。"
	else:
		lines.append("按各驻地和部队当日需求折算，统计消耗后、就地征用前的库存，不含在途物资。")
		_coverage.text = "\n".join(lines)


func _choose(tier: int) -> void:
	if _pending >= 0 or not submit.is_valid():
		return
	var ticket: Dictionary = submit.call(&"military.policy.set_reserve", {"tier": tier})
	_feedback.visible = true
	_feedback.text = ticket.get("message", "储备目标未受理。")
	if ticket.get("ok", false) and ticket.has("effective_day"):
		_pending = tier
		_due = ticket.effective_day
		for button in _options:
			button.disabled = true


func _refresh_transport(snapshot: Dictionary) -> void:
	var current := int(snapshot.get("transport_policy", -1))
	if _transport_pending >= 0 and int(snapshot.published_day) >= _transport_due:
		_transport_feedback.text = "运输预算已调整。" if current == _transport_pending else "调整未生效，请核对当前运输预算。"
		_transport_pending = -1
	for tier in TRANSPORT.size():
		_transport[tier].text = ("当前 · " if current == tier else "") + TRANSPORT[tier]
		_transport[tier].disabled = current < 0 or current == tier or _transport_pending >= 0
	var net: Dictionary = snapshot.get("supply_network", {})
	if net.is_empty():
		_network.text = "尚无运输报告。"
		return
	var lines := PackedStringArray(["仓库 %d　枢纽 %d　补给站 %d" % [net.warehouses, net.hubs, net.stations],
		"仓容 %d / %d 点　预占仓容 %d 点　·　在途占用 %d / %d 运力　今日发运 %d 运力" % [
			net.used, net.storage, net.committed, net.occupied, net.capacity, net.dispatched]])
	if not net.warehouses:
		lines.append("暂无可用仓库，仍可就地采购。")
	var reasons := {"disconnected": "陆路不通", "short_supply": "仓库周边货源不足", "short_funds": "采购资金不足",
			"short_storage": "仓容不足", "short_lift": "运力不足", "short_carriers": "载运物资不足"}
	for reason in reasons:
		if net.get(reason, 0) > 0:
			lines.append("%s · %d 项" % [reasons[reason], net[reason]])
	_network.text = "\n".join(lines)


func _refresh_inventory(vm, rows: Array) -> void:
	_inventory_toggle.text = "实物与订单明细 · %d 类" % rows.size()
	_inventory_toggle.disabled = rows.is_empty()
	if rows.is_empty():
		_inventory_toggle.button_pressed = false
		_inventory.text = ""
		return
	var lines := PackedStringArray(["单位：千分之一件。待结算不计入库存；受阻与延误已计入在途。"])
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
	if _transport_pending >= 0 or not submit.is_valid():
		return
	var ticket: Dictionary = submit.call(&"military.policy.set_transport", {"tier": tier})
	_transport_feedback.visible = true
	_transport_feedback.text = ticket.get("message", "运输预算未受理。")
	if ticket.get("ok", false) and ticket.has("effective_day"):
		_transport_pending = tier
		_transport_due = ticket.effective_day
		for button in _transport:
			button.disabled = true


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
	if line.is_empty():
		_detail.text = "暂无战线。可在和平时期准备储备与运力。"
		return
	var flow := CommandPanel.supply_text(line)
	_detail.text = "已派遣 %d 个军团　·　%s" % [line.assigned_corps, "接触中" if line.active else "接触中断"]
	_detail.text += flow if flow else "\n今日没有净申请记录。"


func _open_selected() -> void:
	var line: Dictionary = _lines.get(_selected(), {})
	if not line.is_empty():
		open_front.emit(line.war_id, line.front_id)


func _show_page(page: int) -> void:
	var pages := ceili(float(_rows.size()) / PAGE_SIZE)
	_page = clampi(page, 0, maxi(0, pages - 1))
	_pager.visible = pages > 1
	_prev.text = "上一页"
	_next.text = "下一页"
	_prev.disabled = _page == 0
	_next.disabled = _page + 1 >= pages
	if not pages:
		_batches.text = "当前没有在途批次。"
		return
	var lines := PackedStringArray(["运输中 · %d 批（千分之一件）　%d / %d 页" % [_rows.size(), _page + 1, pages]])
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
