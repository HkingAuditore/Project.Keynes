extends MilitaryFramePanel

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
	_inventory_toggle.toggle_mode = true
	_inventory_toggle.toggled.connect(func(open: bool): _inventory.visible = open)
	body.add_child(_inventory_toggle)
	_inventory.visible = false
	_inventory.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_inventory)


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
		var good := int(row.good)
		var title: String = vm._good_label(good) if good >= 0 else vm._category_label(-1 - good)
		if title.is_empty() or title == "未知物资":
			title = "物资 #%d" % good if good >= 0 else "装备类别 #%d" % (-1 - good)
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
