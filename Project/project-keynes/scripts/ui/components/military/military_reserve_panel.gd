extends MilitaryFramePanel

const TIERS := ["节约", "标准", "充足", "战备储存"]
const CLASSES := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
var submit: Callable
var _options: Array[Button] = []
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
