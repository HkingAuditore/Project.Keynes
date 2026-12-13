extends VBoxContainer

## A front's two windows are consumption and personnel observations. The
## event list below them is explicitly war-wide and may be truncated.
var _caption := Label.new()
var _totals := Label.new()
var _trend := Label.new()
var _events := Label.new()
var _toggle := Button.new()
var _supply := Button.new()
var _roster := Button.new()
var _country := 0
var _war := 0
var _front := 0
var _corps := 0
var _log := ""


func _ready() -> void:
	var header := HFlowContainer.new()
	add_child(header)
	_caption.theme_type_variation = &"PKDossierKicker"
	header.add_child(_caption)
	_supply.text = "查看后勤"
	_roster.text = "查看军团"
	_toggle.text = "本场战争纪要"
	_toggle.toggle_mode = true
	_toggle.toggled.connect(func(on): _events.visible = on and not _log.is_empty())
	for button in [_supply, _roster, _toggle]:
		header.add_child(button)
	for label in [_totals, _trend, _events]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	_trend.theme_type_variation = &"PKDossierCaption"
	_events.visible = false
	_totals.tooltip_text = "仅统计这条战线编号的记录。补员按实际归队日、损失按在编部队伤亡登记；调防和撤回也会改变期末人数。控制变化仅计交战导致的控制权转移。"
	_trend.tooltip_text = "实员和组织度取各期最后一次记录；组织度按实员加权。口粮为有需求日的满足率算术平均。无记录不等于零。"


func bind_workspace(workspace) -> void:
	_supply.pressed.connect(_navigate.bind(workspace, false))
	_roster.pressed.connect(_navigate.bind(workspace, true))


func _navigate(workspace, roster: bool) -> void:
	var snap: Dictionary = workspace._vm.snapshot()
	if workspace.current_chapter() != "war" or not workspace._vm.available() or snap.get("country") != _country:
		return
	for line in snap.get("fronts", []):
		if line.war_id != _war or line.front_id != _front:
			continue
		if not roster:
			workspace.open_logistics(_front)
			return
		for group in snap.get("corps", []):
			if group.id == _corps and group.front_id == _front and not group.closing:
				workspace.open_corps(_corps)
				return


func set_war(vm, war: int) -> void:
	var country := int(vm.snapshot().get("country", 0))
	if _war != war or _country != country:
		_toggle.button_pressed = false
	_country = country
	_war = war
	var rows := PackedStringArray()
	for event in vm.war_log(war):
		rows.append("第 %d 日 · %s　%s" % [event.day, event.kind, event.text])
	_log = "\n".join(rows)
	_events.text = _log
	_toggle.visible = not rows.is_empty()
	_events.visible = _toggle.button_pressed and not rows.is_empty()


func _percent(q: int) -> String:
	if q < 0:
		return "—"
	return "%d%%" % (100 if q == 65536 else mini(99, roundi(q * 100.0 / 65536)))


func _metrics(period: Dictionary) -> String:
	return "实员 %d　组织度 %s　日均口粮满足 %s" % [period.heads,
		_percent(period.organization_q16), _percent(period.ration_q16)]


func show_line(line: Dictionary, selected: Dictionary) -> void:
	_front = line.front_id
	_corps = int(selected.get("id", 0)) if selected.get("front_id", 0) == _front else 0
	_roster.visible = _corps != 0
	_roster.tooltip_text = "查看所选军团：" + String(selected.get("name", ""))
	var periods: Array = line.get("periods", [])
	visible = periods.size() == 2 or not _log.is_empty()
	var recorded: bool = periods.size() == 2 and periods[0].samples > 0
	_caption.visible = recorded
	_totals.visible = recorded
	_caption.text = "近 %d 日" % line.get("period_days", 14)
	_trend.text = ""
	_trend.visible = false
	if not recorded:
		_totals.text = ""
		return
	var now: Dictionary = periods[0]
	var prior: Dictionary = periods[1]
	_totals.text = "控制变化 %+d 格　归队 %d 人　伤亡 %d 人" % [now.control, now.arrivals, now.losses]
	if now.samples != line.get("period_days", 14):
		_totals.text = "记录 %d 日　" % now.samples + _totals.text
	if now.ration_days:
		_totals.text += "　口粮不足 %d / %d 日" % [now.short_days, now.ration_days]
	_trend.visible = true
	_trend.text = "本期截至第 %d 日　%s" % [now.last, _metrics(now)]
	if prior.samples:
		_trend.text += "\n上期截至第 %d 日　%s（记录 %d 日）" % [prior.last, _metrics(prior), prior.samples]
