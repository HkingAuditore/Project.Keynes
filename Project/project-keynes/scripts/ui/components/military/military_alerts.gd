extends MilitaryFramePanel

## A bounded list, not a stream of toasts. Only the publication chooses the
## severity, affected commodities and whether a warning is still active.
signal inspect(country: int, war: int, front: int, code: String)
const Goods := preload("res://scripts/ui/components/military/military_front_command.gd").SUPPLY_CLASSES
const PAGE := 3
var _rows: Array = []
var _zones := {}
var _country := 0
var _page := 0
var _title := UIControlParts.label()
var _back := UIControlParts.button()
var _next := UIControlParts.button()
var _badges: Array[Label] = []
var _labels: Array[Label] = []
var _actions: Array[Button] = []


func _ready() -> void:
	visible = false
	content_margin = Vector4(14, 10, 14, 10)
	var body := UIControlParts.v_box_container()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var header := UIControlParts.h_box_container()
	header.add_theme_constant_override("separation", 8)
	body.add_child(header)
	edge = "cinnabar"
	header.add_child(MilitaryPaperStyle.sticker("military.banner", 32))
	MilitaryPaperStyle.title(_title, 20)
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	_back.text = "上一页"
	_next.text = "下一页"
	MilitaryPaperStyle.ink_link(_back)
	MilitaryPaperStyle.ink_link(_next)
	header.add_child(_back)
	header.add_child(_next)
	_back.pressed.connect(func(): _show_page(_page - 1))
	_next.pressed.connect(func(): _show_page(_page + 1))
	for i in PAGE:
		var row := UIControlParts.h_box_container()
		row.add_theme_constant_override("separation", 8)
		body.add_child(row)
		var badge := UIControlParts.label()
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.custom_minimum_size = Vector2(44, 22)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.add_theme_font_size_override("font_size", 11)
		row.add_child(badge)
		_badges.append(badge)
		var label := UIControlParts.label()
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		_labels.append(label)
		var action := UIControlParts.button()
		MilitaryPaperStyle.ink_link(action)
		action.pressed.connect(_inspect.bind(i))
		row.add_child(action)
		_actions.append(action)


func refresh(snapshot: Dictionary, front_rows: Array = []) -> void:
	var rows: Array = snapshot.get("front_alerts", [])
	var country := int(snapshot.get("country", 0))
	var next_zones := {}
	for f in front_rows:
		var fid := int(f.get("front_id", 0))
		if fid > 0:
			next_zones[fid] = String(f.get("zone", ""))
	if country == _country and rows == _rows and next_zones == _zones:
		return
	if country != _country or rows.is_empty() or _rows.is_empty() or rows[0].level > _rows[0].level:
		_page = 0
	_country = country
	_rows = rows
	_zones = next_zones
	visible = not rows.is_empty()
	_show_page(_page)


func _style_badge(badge: Label, severe: bool) -> void:
	var accent := UITokens.DOSSIER_OXBLOOD if severe else UITokens.DOSSIER_BRASS
	badge.text = "告急" if severe else "预警"
	badge.add_theme_color_override("font_color", accent)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(accent, 0.14)
	style.border_color = Color(accent, 0.42)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 6
	style.content_margin_right = 6
	badge.add_theme_stylebox_override("normal", style)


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
		_style_badge(_badges[i], severe)
		var zone := String(_zones.get(item.front_id, ""))
		var where := "%s 战线" % zone if not zone.is_empty() else "战线 #%d" % item.front_id
		var detail := ""
		match item.code:
			"uncovered":
				detail = "无人驻守"
			"understrength":
				detail = "兵力不足（%s / %s 人）" % [
					UITokens.format_compact_number_cn(float(item.heads), 0),
					UITokens.format_compact_number_cn(float(item.target), 0)]
			"supply":
				var need := int(item.daily_need)
				var pct := roundi(100.0 * float(item.fulfilled) / float(maxi(1, need))) if need > 0 else 0
				detail = "%s满足 %d%%" % [Goods[item.class_id], pct]
				if item.short_classes > 1:
					detail += "（共 %d 类军需紧张）" % item.short_classes
		label.text = "%s · %s" % [where, detail]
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
