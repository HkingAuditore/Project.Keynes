extends MilitaryFramePanel

## A bounded list, not a stream of toasts. Only the publication chooses the
## severity, affected commodities and whether a warning is still active.
signal inspect(country: int, war: int, front: int, code: String)
const Goods := preload("res://scripts/ui/components/military/military_front_command.gd").SUPPLY_CLASSES
const PAGE := 3
var _rows: Array = []
var _country := 0
var _page := 0
var _title := Label.new()
var _back := Button.new()
var _next := Button.new()
var _labels: Array[Label] = []
var _actions: Array[Button] = []


func _ready() -> void:
	visible = false
	content_margin = Vector4(12, 8, 12, 8)
	var body := VBoxContainer.new()
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	edge = "cinnabar"
	header.add_child(MilitaryPaperStyle.sticker("military.banner", 38))
	MilitaryPaperStyle.title(_title)
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	_back.text = "上一页"
	_next.text = "下一页"
	header.add_child(_back)
	header.add_child(_next)
	_back.pressed.connect(func(): _show_page(_page - 1))
	_next.pressed.connect(func(): _show_page(_page + 1))
	for i in PAGE:
		var row := HBoxContainer.new()
		body.add_child(row)
		var label := Label.new()
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		_labels.append(label)
		var action := Button.new()
		MilitaryPaperStyle.ink_link(action)
		action.pressed.connect(_inspect.bind(i))
		row.add_child(action)
		_actions.append(action)


func refresh(snapshot: Dictionary) -> void:
	var rows: Array = snapshot.get("front_alerts", [])
	var country := int(snapshot.get("country", 0))
	if country == _country and rows == _rows:
		return
	if country != _country or rows.is_empty() or _rows.is_empty() or rows[0].level > _rows[0].level:
		_page = 0
	_country = country
	_rows = rows
	visible = not rows.is_empty()
	_show_page(_page)


func _show_page(page: int) -> void:
	var last := maxi(0, (_rows.size() - 1) / PAGE)
	_page = clampi(page, 0, last)
	_title.text = "战线告警 · %d 项" % _rows.size()
	if last:
		_title.text += "　%d/%d" % [_page + 1, last + 1]
	_back.visible = last > 0
	_next.visible = last > 0
	_back.disabled = _page == 0
	_next.disabled = _page == last
	for i in PAGE:
		var index := _page * PAGE + i
		var label := _labels[i]
		label.get_parent().visible = index < _rows.size()
		if index >= _rows.size():
			continue
		var item: Dictionary = _rows[index]
		var severe: bool = item.level == 2
		var text := "%s　#%d · " % ["严重" if severe else "警告", item.front_id]
		match item.code:
			"uncovered": text += "无人驻守"
			"understrength": text += "实到 %d / %d 人" % [item.heads, item.target]
			"supply":
				text += "%s %d/%d" % [Goods[item.class_id], item.fulfilled, item.daily_need]
				if item.short_classes > 1:
					text += "，共 %d 类军需不足" % item.short_classes
		label.text = text
		label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD if severe else UITokens.DOSSIER_INK_SOFT)
		_actions[i].text = "查看后勤" if item.code == "supply" else "调配军团"


func _inspect(offset: int) -> void:
	var index := _page * PAGE + offset
	if index < _rows.size():
		var item: Dictionary = _rows[index]
		inspect.emit(_country, item.war_id, item.front_id, item.code)


func route(host, country: int, war: int, front: int, code: String) -> void:
	# A coalesced model refresh may already contain a newer publication than
	# the button. Do not redirect a stale alert to a different line or player.
	var snap: Dictionary = host._vm.snapshot()
	if not host._vm.available() or snap.get("country") != country or host._chapter != "overview":
		return
	for item in snap.get("front_alerts", []):
		if item.war_id != war or item.front_id != front or item.code != code:
			continue
		if code == "supply":
			for line in snap.get("fronts", []):
				if line.war_id == war and line.front_id == front and line.active:
					host.open_logistics(front)
					return
		else:
			host.open_front_command(war, front)
		return
