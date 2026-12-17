extends MilitaryFramePanel

## 只摘录观察国发布的异常，不按兵力差或本地阈值推断军团状态。
signal corps_requested(id: int)

const Front := preload("res://scripts/ui/components/military/military_front_command.gd")
const Corps := preload("res://scripts/ui/components/military/military_corps_page.gd")
const LIMIT := 3
const PAUSED := 4
const CONTACT_LOST := 5
const NO_ROUTE := 6
const NO_HOME := 11

var _lines := UIControlParts.v_box_container()
var _country := 0
var _ids: Array[int] = []


func _init() -> void:
	visible = false
	edge = "cinnabar"
	frame_scale = 0.33
	var body := UIControlParts.v_box_container()
	add_child(body)
	var header := UIControlParts.h_box_container()
	body.add_child(header)
	header.add_child(MilitaryPaperStyle.sticker("military.banner", 34))
	var title := UIControlParts.label()
	title.text = "军团异常"
	MilitaryPaperStyle.title(title, 22)
	header.add_child(title)
	body.add_child(_lines)
	_lines.add_theme_constant_override("separation", 2)


# 展示顺序：行军与接触中断、推进受阻、缺编、会合路线未定。同级沿用发布顺序。
static func _rank(row: Dictionary) -> int:
	var activity := int(row.get("activity", 0))
	if activity in [NO_HOME, NO_ROUTE, CONTACT_LOST]:
		return 0
	if activity == PAUSED or not row.get("order_blockers", []).is_empty():
		return 1
	match row.get("fill_status", ""):
		"short": return 2
		"unplanned": return 3
	return -1


func refresh(snapshot: Dictionary) -> void:
	var country := int(snapshot.get("country", 0))
	# 只在本次刷新内借用最多三条发布行；不复制名册、调动预估或历史。
	var picks: Array[Dictionary] = []
	var ids: Array[int] = []
	var ranks: Array[int] = []
	for row in snapshot.get("corps", []):
		var id := int(row.get("id", 0))
		if id <= 0 or row.get("closing", false) or row.get("country", country) != country or id in ids:
			continue
		var rank := _rank(row)
		if rank < 0:
			continue
		var at := ranks.bsearch(rank, false)
		if at >= LIMIT:
			continue
		if ids.size() == LIMIT:
			ids.pop_back()
			ranks.pop_back()
			picks.pop_back()
		ids.insert(at, id)
		ranks.insert(at, rank)
		picks.insert(at, row)
		if ranks.size() == LIMIT and ranks.back() == 0:
			break
	if country != _country or ids != _ids:
		_country = country
		_ids = ids
		for old in _lines.get_children():
			_lines.remove_child(old)
			old.queue_free()
		for id in ids:
			var link := UIControlParts.button()
			MilitaryPaperStyle.ink_link(link)
			link.alignment = HORIZONTAL_ALIGNMENT_LEFT
			link.clip_text = true
			link.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			link.custom_minimum_size.y = 38
			link.mouse_default_cursor_shape = CURSOR_POINTING_HAND
			link.pressed.connect(_open.bind(link, id))
			_lines.add_child(link)
	for i in picks.size():
		_display(_lines.get_child(i) as Button, picks[i], ranks[i])
	visible = not picks.is_empty()


func _open(link: Button, id: int) -> void:
	if link.get_parent() == _lines and link.is_visible_in_tree():
		corps_requested.emit(id)


static func _display(link: Button, row: Dictionary, rank: int) -> void:
	var title := str(row.get("name", "")).strip_edges()
	if title.is_empty():
		title = "军团 #%d" % row.id
	var reason := ""
	var details := PackedStringArray()
	match rank:
		0:
			reason = Front.ACTIVITY[row.activity]
			if row.activity == NO_HOME:
				details.append(reason)
				reason = "无驻地可撤回"
		1:
			reason = Front.ACTIVITY[PAUSED]
			for item in row.get("order_blockers", []):
				var factor: String = Front.FACTORS.get(item.reason, "")
				if factor.is_empty():
					continue
				if details.is_empty():
					reason += " · %s不足" % factor
				details.append("%s %d%%，需达 %d%%" % [factor,
					floori(float(item.actual_q16) * 100 / 65536), ceili(float(item.required_q16) * 100 / 65536)])
		2:
			var gap := int(row.get("unassigned_heads", 0))
			reason = "待补 %s 人" % MilitaryViewModel._count(gap) if gap > 0 else "尚缺合格兵员"
			details.append(Corps.FILL.short)
		3:
			reason = Corps.FILL.unplanned
	link.text = "%s　·　%s" % [reason, title]
	details.insert(0, link.text)
	link.tooltip_text = "\n".join(details)
