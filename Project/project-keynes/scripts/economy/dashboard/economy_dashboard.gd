extends Control
## 经济仪表盘：把各玩法模块的关键数据用游戏原生图表直观呈现。
##
## 设计约束（和国债面板一致）：
## - 只用 UITokens 色板 + ChartAdapter 图表工厂，不引入第三方库、不改既有界面。
## - 自包含：删掉本文件与挂载点，主线行为完全不变。
## - 数据是"被喂进来"的：接线方（player_game）在 day_changed 采样各模块 status()
##   并调用 push_sample()；本层不认识任何模块的内部结构。
##
##   dashboard.set_title("国家经济仪表盘")
##   dashboard.set_series([
##     {"id": "debt", "title": "未偿本金", "values": [...], "accent": UITokens.CHRONICLE_RED,
##      "value_text": "12.4 万", "unit": "万"},
##     ...
##   ])

const ChartAdapter = preload("res://scripts/ui/chart_adapter.gd")
const WINDOW_SIZE := Vector2(1160.0, 840.0)

var _toggle: Button = null
var _backdrop: ColorRect = null
var _window: PanelContainer = null
var _grid: GridContainer = null
var _title_label: Label = null
var _subtitle: Label = null
var _verdict: Label = null
var _charts: Dictionary = {}
var _open := false

# 与 dashboard_service 的等级保持一致：0 正常 / 1 注意 / 2 危险
const LEVEL_OK := 0
const LEVEL_WARN := 1
const LEVEL_DANGER := 2


func configure_layout() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_toggle()
	_build_window()
	visible = true
	_window.visible = false
	_backdrop.visible = false


func _build_toggle() -> void:
	_toggle = Button.new()
	_toggle.text = "经济总览"
	_toggle.tooltip_text = "国家经济仪表盘：国债/平准仓/凭证/生态的逐日走势"
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.custom_minimum_size = Vector2(104.0, 30.0)
	_toggle.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_toggle.offset_left = 100.0
	_toggle.offset_top = -56.0
	_toggle.offset_right = 204.0
	_toggle.offset_bottom = -26.0
	_toggle.pressed.connect(_toggle_open)
	add_child(_toggle)


func _build_window() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.016, 0.012, 0.62)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_window = PanelContainer.new()
	_window.custom_minimum_size = WINDOW_SIZE
	_window.add_theme_stylebox_override("panel", _paper_box())
	center.add_child(_window)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 22)
	_window.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	# 标题栏
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	column.add_child(header)
	_title_label = _label("国家经济仪表盘", UITokens.UI_FONT_BOLD, 24, UITokens.CHRONICLE_INK)
	header.add_child(_title_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var badge := _label("逐日走势", UITokens.UI_FONT_BOLD, 14, UITokens.CHRONICLE_BRASS)
	header.add_child(badge)
	var close := Button.new()
	close.text = "×"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(30.0, 30.0)
	close.pressed.connect(_close_window)
	header.add_child(close)

	_subtitle = _label("每张图都标好了：现在是正常、注意还是危险，以及该怎么改。",
		UITokens.UI_FONT, 13, UITokens.CHRONICLE_MUTED)
	column.add_child(_subtitle)

	# 总判断条：把全部曲线里最严重的问题提到最前面，没玩过也能先看到结论。
	_verdict = _label("正在汇总各模块状态……", UITokens.UI_FONT_BOLD, 15, UITokens.CHRONICLE_MUTED)
	_verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_verdict)
	column.add_child(_rule())

	# 图表区：两列网格
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(_grid)

	# 页脚读图指引：告诉新手三秒读懂这张图。
	var legend := _label("读图：彩色徽章 = 当前状态　虚线 = 出问题前的警戒线　箭头 → = 现在该怎么做",
		UITokens.UI_FONT, 12, UITokens.CHRONICLE_MUTED)
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(legend)


func set_title(text_value: String) -> void:
	if _title_label != null:
		_title_label.text = text_value


func set_subtitle(text_value: String) -> void:
	if _subtitle != null:
		_subtitle.text = text_value


## 顶部总判断：只说最要紧的问题，让人不用逐张图找。
func set_verdict(level: int, alerts: Array) -> void:
	if _verdict == null:
		return
	var color := UITokens.CHRONICLE_PENCIL_GREEN
	if level == LEVEL_DANGER:
		color = UITokens.CHRONICLE_RED
	elif level == LEVEL_WARN:
		color = UITokens.CHRONICLE_PENCIL_GOLD
	_verdict.add_theme_color_override("font_color", color)
	if level == LEVEL_OK:
		_verdict.text = "● 当前各项正常：没有需要立刻处理的规划问题。"
		return
	var top: Array = alerts.duplicate()
	if top.size() > 2:
		top = [top[0], top[1]]
	var badge := "危险" if level == LEVEL_DANGER else "注意"
	_verdict.text = "● %s：%s" % [badge, "；".join(PackedStringArray(top))]


## 喂入图表数据。series 每项：{id, title, values, accent, value_text, level, badge, finding, action}
func set_series(series: Array) -> void:
	if _grid == null:
		return
	for child in _grid.get_children():
		child.queue_free()
	_charts.clear()
	for raw in series:
		var s: Dictionary = raw
		var card := _chart_card(s)
		_grid.add_child(card)
	_charts.clear()


func _chart_card(s: Dictionary) -> Control:
	var level := int(s.get("level", LEVEL_OK))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _card_box(level))
	panel.custom_minimum_size = Vector2(500.0, 232.0)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	# 第一行：状态徽章 + 指标名 + 当前值。徽章本身就是"一眼看出问题"的入口。
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	vbox.add_child(head)
	var badge := _badge(String(s.get("badge", "正常")), level)
	head.add_child(badge)
	var name_label := _label(String(s.get("title", "")), UITokens.UI_FONT_BOLD,
		14, UITokens.CHRONICLE_INK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	var value_label := _label(String(s.get("value_text", "")), UITokens.UI_FONT_BOLD,
		16, _level_color(level))
	head.add_child(value_label)

	var values: Array = s.get("values", [])
	var accent: Color = s.get("accent", UITokens.ACCENT)
	var spark = ChartAdapter.make_sparkline(
		String(s.get("title", "")),
		values,
		accent,
		float(s.get("min_value", NAN)),
		float(s.get("max_value", NAN)),
		int(s.get("window_size", 0)),
		""
	)
	# 纸感模式：与羊皮纸窗口同色系，曲线用模块色。
	spark.paper_mode = true
	# 警戒线（虚线）：越过它就会出问题，不玩过游戏也能看到"红线在哪"。
	spark.warning_value = float(s.get("warning_value", NAN))
	spark.warning_below = bool(s.get("warning_below", true))
	spark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spark.custom_minimum_size = Vector2(480.0, 96.0)
	vbox.add_child(spark)

	# 天时参照行：把当期温度/湿度读数与曲线放在同一张卡片上对照。
	var climate_ref := String(s.get("climate_ref", ""))
	if not climate_ref.is_empty():
		var ref_label := _label(climate_ref, UITokens.UI_FONT, 11,
			UITokens.CHRONICLE_MUTED)
		ref_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(ref_label)

	# 白话诊断：问题是什么，一眼看懂。
	var finding := _label(String(s.get("finding", "")), UITokens.UI_FONT_BOLD,
		12, _level_color(level))
	finding.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(finding)

	# 改法：现在具体该做什么。
	var action_text := String(s.get("action", ""))
	if not action_text.is_empty():
		var action := _label("→ " + action_text, UITokens.UI_FONT, 11,
			UITokens.CHRONICLE_MUTED)
		action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(action)

	_charts[String(s.get("id", "chart"))] = spark
	return panel


func _level_color(level: int) -> Color:
	match level:
		LEVEL_DANGER: return UITokens.CHRONICLE_RED
		LEVEL_WARN: return UITokens.CHRONICLE_PENCIL_GOLD
	return UITokens.CHRONICLE_PENCIL_GREEN


func _badge(text_value: String, level: int) -> Control:
	var bg := Color(0.31, 0.47, 0.25, 0.18)
	var fg := UITokens.CHRONICLE_PENCIL_GREEN
	if level == LEVEL_DANGER:
		bg = Color(0.72, 0.19, 0.16, 0.18)
		fg = UITokens.CHRONICLE_RED
	elif level == LEVEL_WARN:
		bg = Color(0.78, 0.55, 0.16, 0.20)
		fg = UITokens.CHRONICLE_BRASS
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(3)
	box.set_content_margin_all(4)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", box)
	var label := _label("● " + text_value, UITokens.UI_FONT_BOLD, 12, fg)
	panel.add_child(label)
	return panel


func _paper_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.CHRONICLE_SHEET_LIGHT
	box.border_color = UITokens.CHRONICLE_SHEET_EDGE
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.shadow_color = Color(0.05, 0.04, 0.03, 0.5)
	box.shadow_size = 18
	box.set_content_margin_all(2)
	return box


func _card_box(level: int = LEVEL_OK) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.CHRONICLE_PAPER
	box.border_color = _level_color(level) if level > LEVEL_OK else UITokens.CHRONICLE_RULE
	box.set_border_width_all(2 if level > LEVEL_OK else 1)
	box.set_corner_radius_all(3)
	box.set_content_margin_all(10)
	return box


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = UITokens.CHRONICLE_RULE
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	return rule


func _label(text_value: String, font: Font, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func open_dashboard() -> void:
	_open = true
	_backdrop.visible = true
	_window.visible = true


func close_dashboard() -> void:
	_open = false
	_backdrop.visible = false
	_window.visible = false


func _toggle_open() -> void:
	if _open:
		close_dashboard()
	else:
		open_dashboard()


func _close_window() -> void:
	close_dashboard()


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		close_dashboard()


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_cancel"):
		close_dashboard()
		get_viewport().set_input_as_handled()
