extends VBoxContainer

## One number for the whole corps, what it would be at establishment, and where
## the difference went. Every figure comes from the published corps row.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const GAPS := [["缺员", "power_short_heads", Kit.FOE], ["缺装备", "power_short_gear", Kit.WARN],
	["状态", "power_short_condition", Kit.MUTED]]
var _value := Kit.new_label("", Kit.TITLE, Kit.INK, "title")
var _full := Kit.new_label("", Kit.BODY, Kit.MUTED)
var _bar := Control.new()
var _gaps := Kit.flow(18)
var _parts := []


func _init() -> void:
	add_theme_constant_override("separation", 4)
	var head := Kit.hbox(10)
	head.add_child(Kit.new_label("当前战力", Kit.BODY, Kit.INK, "strong"))
	head.add_child(_value)
	head.add_child(_full)
	add_child(head)
	_bar.custom_minimum_size.y = 16
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
	add_child(_gaps)
	tooltip_text = "战力是整团进攻与防守能力的平均值，含士气、补给、组织度和装备；不含地形、城防和正面宽度。"


func display(row: Dictionary) -> void:
	var full := int(row.get("power_full", 0))
	visible = full > 0 and not row.get("closing", false)
	if not visible:
		return
	var now := int(row.get("power", 0))
	Kit.say(_value, Kit.heads(now), Kit.FOE if now * 2 < full else Kit.INK)
	_full.text = "满编 %s（%d%%）" % [Kit.heads(full), int(now * 100.0 / full)]
	_parts = [[now, Kit.OURS]]
	var gaps := []
	for gap in GAPS:
		var lost := int(row.get(gap[1], 0))
		_parts.append([lost, gap[2]])
		if lost > 0:
			gaps.append(["%s －%s" % [gap[0], Kit.heads(lost)], gap[2]])
	Kit.rows(_gaps, range(gaps.size()), func(_key): return Kit.new_label("", Kit.BODY, Kit.INK),
		func(label: Label, index: int): Kit.say(label, gaps[index][0], gaps[index][1]))
	_gaps.visible = not gaps.is_empty()
	_bar.queue_redraw()


func _draw_bar() -> void:
	var total := 0
	for part in _parts:
		total += int(part[0])
	if total <= 0:
		return
	var at := 0.0
	for index in _parts.size():
		var width: float = _bar.size.x * float(_parts[index][0]) / float(total)
		# Gaps are pale so the strength in hand reads first.
		var color: Color = _parts[index][1]
		MilitaryPaperStyle.paper_bar(_bar, Rect2(at, 2, width - 2.0, 12),
			color if index == 0 else Color(color, 0.4), 11 + index, 2)
		at += width
