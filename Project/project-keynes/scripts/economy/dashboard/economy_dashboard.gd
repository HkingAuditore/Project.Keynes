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
const WINDOW_SIZE := Vector2(1120.0, 760.0)

var _toggle: Button = null
var _backdrop: ColorRect = null
var _window: PanelContainer = null
var _grid: GridContainer = null
var _title_label: Label = null
var _subtitle: Label = null
var _charts: Dictionary = {}
var _open := false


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

	_subtitle = _label("把国债、物价、凭证与生态的变化画成曲线，一眼看清国家走向。",
		UITokens.UI_FONT, 13, UITokens.CHRONICLE_MUTED)
	column.add_child(_subtitle)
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

	# 页脚图例
	var legend := _label("红线 = 债务/成本　绿线 = 资产/储备　蓝线 = 价格/指标　金线 = 生态/存量",
		UITokens.UI_FONT, 12, UITokens.CHRONICLE_MUTED)
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(legend)


func set_title(text_value: String) -> void:
	if _title_label != null:
		_title_label.text = text_value


func set_subtitle(text_value: String) -> void:
	if _subtitle != null:
		_subtitle.text = text_value


## 喂入图表数据。series 每项：{id, title, values, accent, value_text, min_value, max_value}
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
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _card_box())
	panel.custom_minimum_size = Vector2(500.0, 190.0)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var values: Array = s.get("values", [])
	var accent: Color = s.get("accent", UITokens.ACCENT)
	var spark = ChartAdapter.make_sparkline(
		String(s.get("title", "")),
		values,
		accent,
		float(s.get("min_value", NAN)),
		float(s.get("max_value", NAN)),
		int(s.get("window_size", 0)),
		String(s.get("value_text", ""))
	)
	# 纸感模式：与羊皮纸窗口同色系，曲线用模块色。
	spark.paper_mode = true
	spark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spark.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spark.custom_minimum_size = Vector2(480.0, 150.0)
	vbox.add_child(spark)

	var note_text := String(s.get("note", ""))
	if not note_text.is_empty():
		var note := _label(note_text, UITokens.UI_FONT, 11, UITokens.CHRONICLE_MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(note)

	_charts[String(s.get("id", "chart"))] = spark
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


func _card_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.CHRONICLE_PAPER
	box.border_color = UITokens.CHRONICLE_RULE
	box.set_border_width_all(1)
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
