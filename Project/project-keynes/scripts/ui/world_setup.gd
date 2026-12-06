extends Control

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const ViewportProfile := preload("res://scripts/ui/viewport_profile.gd")
const MAIN_MENU_SCENE_PATH := "res://scenes/main_menu.tscn"
const SectionTitleScene := preload("res://scenes/ui/setup_section_title.tscn")
const SetupOptionScene := preload("res://scenes/ui/setup_option.tscn")
const SetupBoolScene := preload("res://scenes/ui/setup_bool.tscn")
const SetupSpinScene := preload("res://scenes/ui/setup_spin.tscn")
const SetupSliderSpinScene := preload("res://scenes/ui/setup_slider_spin.tscn")
const SetupFoldoutScene := preload("res://scenes/ui/setup_foldout.tscn")
const SetupSeedActionsScene := preload("res://scenes/ui/setup_seed_actions.tscn")
const SetupCellCountScene := preload("res://scenes/ui/setup_cell_count.tscn")

const MAIN_SCENE_PATH := "res://scenes/player_game.tscn"
const SETTINGS_PATH := "user://world_setup_settings.json"
const WORLD_SETUP_META := &"world_setup_config"
const SetupFieldRowScene := preload("res://scenes/ui/setup_field_row.tscn")
const MOBILE_LAYOUT_MAX_WIDTH := 900.0
## 双栏并排时，每栏至少要放下「标签列 + 间隔 + 控件最宽最小宽」。
## 标签 320 + 间隔 14 + 滑杆组 220 = 554；两栏再各加一次这就是整页的最小宽度。
const INLINE_ROW_MIN_WIDTH := SetupFieldRow.LABEL_COLUMN_WIDTH \
	+ SetupFieldRow.INLINE_SEPARATION + 220.0
const TOUCH_CONTROL_HEIGHT := 56.0
const TOUCH_BUTTON_HEIGHT := 60.0
const DESKTOP_CONTROL_HEIGHT := 34.0

const PRESETS := [
	{"label": "小 40x28", "width": 40, "height": 28},
	{"label": "标准 60x40", "width": 60, "height": 40},
	{"label": "大 100x64", "width": 100, "height": 64},
	{"label": "自定义", "width": 60, "height": 40},
]

const BASE_FIELDS := [
	{"name": "map_width", "label": "地图宽度", "hint": "调大：地块更多、生成更慢", "type": "int", "default": 60, "min": 10, "max": 500, "step": 1},
	{"name": "map_height", "label": "地图高度", "hint": "调大：南北更宽、地块更多", "type": "int", "default": 40, "min": 8, "max": 400, "step": 1},
	{"name": "initial_seed", "label": "随机种子", "hint": "0=每次随机；同一个数字生成同一张图", "type": "int", "default": 0, "min": 0, "max": 2147483647, "step": 1},
	{"name": "sea_level", "label": "海洋多少", "hint": "调大：海洋更多、陆地更少", "type": "float", "default": 0.42, "min": 0.1, "max": 0.8, "step": 0.01},
	{"name": "num_continents", "label": "大陆块数", "hint": "调大：大陆核心更多、更分散", "type": "int", "default": 2, "min": 1, "max": 8, "step": 1},
	{"name": "continent_size", "label": "大陆整体大小", "hint": "调大：每块大陆更大、更容易连成片", "type": "float", "default": 0.9, "min": 0.2, "max": 0.9, "step": 0.01},
	{"name": "generate_test_economy_data", "label": "预置起步聚落", "hint": "开局按石器时代科技与可见资源生成初始人口和建筑，市场库存从零开始。", "type": "bool", "default": false},
	{"name": "test_economy_population_scale",
		"label": "起步聚落规模",
		"hint": "混合模式按当地资源承载力，让同一世界同时出现十人、百人、千人、万人级聚落。",
		"type": "option",
		"default": 0,
		"options": [
			{"label": "资源分层混合（推荐）", "value": 0},
			{"label": "产能基线（约数十人）", "value": 1},
			{"label": "百人级", "value": 10},
			{"label": "千人级", "value": 100},
			{"label": "万人级", "value": 1000},
		],
	},
	{"name": "pkmap_path", "label": "地图文件", "hint": "填地图文件路径。留空则程序生成。加载失败将中止开局。", "type": "string", "default": ""},
	{"name": "difficulty", "label": "世界难度",
		"hint": "同时决定居民需求倍数与对手 AI 强度；开局选定后不能更改。",
		"type": "option", "default": WorldDifficulty.DEFAULT,
		"options": []},
]

const CLIMATE_GROUPS := [
	{
		"title": "陆地形状",
		"fields": [
			{"name": "continent_spacing", "label": "大陆分散度", "hint": "调大：大陆之间更分开；调小：更容易连成一片", "type": "int", "default": 55, "min": 0, "max": 100, "step": 1},
			{"name": "island_amount", "label": "岛屿数量", "hint": "调大：岛屿和群岛更多；调小：海面更干净", "type": "int", "default": 50, "min": 0, "max": 100, "step": 1},
			{"name": "coast_roughness", "label": "海岸曲折度", "hint": "调大：海岸线更碎、更曲折；调小：大陆边缘更圆滑", "type": "int", "default": 50, "min": 0, "max": 100, "step": 1},
		],
	},
	{
		"title": "山脉与地形",
		"fields": [
			{"name": "terrain_ruggedness", "label": "地形崎岖度", "hint": "调高会加强山脊与高低起伏。程序生成时生效。", "type": "int", "default": MapConfig.DEFAULT_GENERATION_LEVEL, "min": 0, "max": 100, "step": 1},
			{"name": "terrain_diversity", "label": "地貌与生态多样性", "hint": "调高会拉大局部干湿差异，让台地、裂谷和干旱荒地更易形成。程序生成时生效。", "type": "int", "default": MapConfig.DEFAULT_GENERATION_LEVEL, "min": 0, "max": 100, "step": 1},
			{"name": "relief_amount", "label": "地形起伏", "hint": "调大：高地/盆地更明显，河流流域更大；调小：更平坦", "type": "int", "default": 55, "min": 0, "max": 100, "step": 1},
			{"name": "mountain_amount", "label": "山脉强度", "hint": "调大：山更高更连片；调小：山脉更弱", "type": "int", "default": 60, "min": 0, "max": 100, "step": 1},
			{"name": "valley_amount", "label": "河谷切割", "hint": "调大：河谷更深、河道更清晰；调小：侵蚀更弱", "type": "int", "default": 45, "min": 0, "max": 100, "step": 1},
		],
	},
	{
		"title": "湿润程度",
		"fields": [
			{"name": "wetness", "label": "整体湿润", "hint": "调大：森林/沼泽/湿润地更多；调小：草原/荒漠更多", "type": "int", "default": 55, "min": 0, "max": 100, "step": 1},
			{"name": "coastal_wetness", "label": "沿海湿润带", "hint": "调大：海边更湿、湿润带更宽；调小：海岸影响更弱", "type": "int", "default": 55, "min": 0, "max": 100, "step": 1},
			{"name": "rain_shadow", "label": "山脉挡雨", "hint": "调大：背风侧更容易变干；调小：雨影更弱", "type": "int", "default": 50, "min": 0, "max": 100, "step": 1},
		],
	},
	{
		"title": "湖泊",
		"fields": [
			{"name": "lake_density", "label": "湖泊密度", "hint": "", "type": "int", "default": 45, "min": 0, "max": 100, "step": 1},
			{"name": "lake_size", "label": "湖泊大小", "hint": "同时影响单湖尺寸与深度", "type": "int", "default": 55, "min": 0, "max": 100, "step": 1},
		],
	},
	{
		"title": "河流",
		"fields": [
			{"name": "river_density", "label": "河流密度", "hint": "调大：支流更多、水网更密；调小：只保留大河", "type": "int", "default": 55, "min": 0, "max": 100, "step": 1},
			{"name": "short_rivers", "label": "短河保留", "hint": "调大：中短河也会显示；调小：只显示长河", "type": "int", "default": 50, "min": 0, "max": 100, "step": 1},
		],
	},
	{
		"title": "特殊地貌",
		"fields": [
			{"name": "volcano_amount", "label": "火山数量", "hint": "调大：火山更多、间距更近；调小：火山更少", "type": "int", "default": 40, "min": 0, "max": 100, "step": 1},
		],
	},
	{
		"title": "资源与物种",
		"fields": [
			{"name": "mineral_abundance", "label": "矿产与物种密度", "hint": "调高会让矿点更密，野生动植物在适生地分布更广。程序生成时生效。", "type": "int", "default": MapConfig.DEFAULT_GENERATION_LEVEL, "min": 0, "max": 100, "step": 1},
		],
	},
]

var _preset_option: OptionButton
var _cell_count_label: Label
var _base_controls: Dictionary = {}
var _render_controls: Dictionary = {}
var _climate_controls: Dictionary = {}
var _syncing := false
var _mobile_layout := false
## 标签与控件上下排（视口放不下并排时），与 _mobile_layout 是两件事：
## 1366×768@125% 这类「桌面但窄」的视口要上下排，却不需要触屏那套大字号/高按钮。
var _rows_stacked := false
var _mobile_tab := "base"
var _reset_armed := false
var _foldout_headers: Array[Button] = []
var _section_titles: Array[Label] = []

const RENDER_FIELDS := [
	{
		"name": "render_quality_mode",
		"label": "渲染质量",
		"hint": "自动按设备性能选择画质；也可手动指定低、中、高三档画面精度。",
		"type": "option",
		"default": -1,
		"options": [
			{"label": "自动", "value": -1},
			{"label": "低", "value": 0},
			{"label": "中", "value": 1},
			{"label": "高", "value": 2},
		],
	},
	{
		"name": "mobile_terrain_horizon_enabled",
		"label": "移动端地形阴影",
		"hint": "移动端默认关闭；开启后增强山川起伏与地形投影细节，但会增加耗电与发热。",
		"type": "bool",
		"default": false,
	},
]


func _ready() -> void:
	TouchUI.watch(self)
	_build_ui()
	_apply_default_values()
	_load_settings()
	_update_cell_count()
	resized.connect(_apply_responsive_layout)
	_apply_responsive_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_return_to_main_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_return_to_main_menu()
		get_viewport().set_input_as_handled()


func _return_to_main_menu() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


func _is_mobile_layout() -> bool:
	return TouchUI.is_touch() or get_viewport_rect().size.x <= MOBILE_LAYOUT_MAX_WIDTH


## 双栏并排是否还放得下。宽度不够时必须把每行的「标签列 + 控件」改成上下排，
## 而不是让 LabelBox 的 320 最小宽度去撑父级：MarginContainer 的 grow 是双向的，
## 一旦整页最小宽度超过视口，它会往左右两侧一起长，左边缘落到负坐标 ——
## 表现就是每行参数名的最前面几个字被切在屏幕外（1366×768 @125% 即复现）。
func _rows_need_stacking() -> bool:
	if _is_mobile_layout():
		return true
	# 视口宽度减去左右外边距与两栏间隔后，每栏还能分到多少。
	var per_column := (get_viewport_rect().size.x - _outer_margin() * 2.0 - 12.0) * 0.5
	return per_column < INLINE_ROW_MIN_WIDTH


func _outer_margin() -> float:
	return 10.0 if _mobile_layout else 18.0


func _button_min_size(base_width: float) -> Vector2:
	if _mobile_layout:
		return Vector2(base_width, TOUCH_BUTTON_HEIGHT)
	return Vector2(base_width, DESKTOP_CONTROL_HEIGHT)


func _button_h_size_flags() -> int:
	if _mobile_layout:
		return Control.SIZE_EXPAND_FILL
	return Control.SIZE_SHRINK_CENTER


func _control_min_size(base_width: float, desktop_height: float) -> Vector2:
	if _mobile_layout:
		return Vector2(base_width, TOUCH_CONTROL_HEIGHT)
	return Vector2(base_width, desktop_height)


func _build_ui() -> void:
	_mobile_layout = _is_mobile_layout()
	_rows_stacked = _rows_need_stacking()
	var margin := %Margin as MarginContainer
	var outer_margin: int = int(_outer_margin())
	margin.add_theme_constant_override("margin_left", outer_margin)
	margin.add_theme_constant_override("margin_top", outer_margin)
	margin.add_theme_constant_override("margin_right", outer_margin)
	margin.add_theme_constant_override("margin_bottom", outer_margin)
	var root := %Root as VBoxContainer
	root.add_theme_constant_override("separation", 12 if _mobile_layout else 10)
	var header := %Header as BoxContainer
	header.vertical = _mobile_layout
	header.add_theme_constant_override("separation", 12)
	var title := %Title as Label
	title.add_theme_font_size_override("font_size", 30 if _mobile_layout else 28)
	var actions := %Actions as HBoxContainer
	actions.add_theme_constant_override("separation", 10)
	%HeaderSpacer.visible = not _mobile_layout
	var back_btn := get_node_or_null("%BackButton") as Button
	if back_btn != null:
		back_btn.custom_minimum_size = _button_min_size(96.0)
		back_btn.size_flags_horizontal = _button_h_size_flags()
		back_btn.pressed.connect(_return_to_main_menu)
	var reset_btn := %ResetButton as Button
	reset_btn.custom_minimum_size = _button_min_size(96.0)
	reset_btn.size_flags_horizontal = _button_h_size_flags()
	reset_btn.pressed.connect(_on_reset_pressed)
	var start_btn := %StartButton as Button
	start_btn.custom_minimum_size = _button_min_size(120.0)
	start_btn.size_flags_horizontal = _button_h_size_flags()
	start_btn.pressed.connect(_on_start_pressed)
	var base_tab := get_node_or_null("%BaseTabButton") as Button
	var style_tab := get_node_or_null("%StyleTabButton") as Button
	if base_tab != null:
		base_tab.pressed.connect(func() -> void: _set_mobile_tab("base"))
	if style_tab != null:
		style_tab.pressed.connect(func() -> void: _set_mobile_tab("style"))
	var body := %ResponsiveBody as BoxContainer
	body.vertical = _mobile_layout
	_build_base_panel(%BaseSettings)
	_build_render_panel(%BaseSettings)
	_build_climate_panel(%ClimateSettings)
	TouchUI.widen_scrollbars(self)


func _set_mobile_tab(tab: String) -> void:
	_mobile_tab = "style" if tab == "style" else "base"
	_sync_mobile_tabs()


func _sync_mobile_tabs() -> void:
	var tab_bar := get_node_or_null("%MobileTabBar") as Control
	var base_scroll := get_node_or_null("%BaseSettingsScroll") as Control
	var climate_scroll := get_node_or_null("%ClimateSettingsScroll") as Control
	var use_tabs := _mobile_layout and size.y < 600.0
	if tab_bar != null:
		tab_bar.visible = use_tabs
	if base_scroll != null:
		base_scroll.visible = (not use_tabs) or (_mobile_tab == "base")
	if climate_scroll != null:
		climate_scroll.visible = (not use_tabs) or (_mobile_tab == "style")
	var base_tab := get_node_or_null("%BaseTabButton") as Button
	var style_tab := get_node_or_null("%StyleTabButton") as Button
	if base_tab != null:
		base_tab.set_pressed_no_signal(_mobile_tab == "base")
	if style_tab != null:
		style_tab.set_pressed_no_signal(_mobile_tab == "style")


func _apply_responsive_layout() -> void:
	var mobile := _is_mobile_layout()
	_mobile_layout = mobile
	_rows_stacked = _rows_need_stacking()
	(%Header as BoxContainer).vertical = mobile and size.x < 680.0
	(%ResponsiveBody as BoxContainer).vertical = mobile and size.y >= 600.0
	%HeaderSpacer.visible = not (mobile and size.x < 680.0)
	var outer_margin := int(_outer_margin())
	var insets := TouchUI.safe_insets()
	var safe_l := int(round(float(insets.get("left", 0.0))))
	var safe_r := int(round(float(insets.get("right", 0.0))))
	var safe_t := int(round(float(insets.get("top", 0.0))))
	var safe_b := int(round(float(insets.get("bottom", 0.0))))
	var inner_w := maxf(280.0, size.x - float(safe_l + safe_r))
	var extra_ultra := maxi(0, int(floor((inner_w - ViewportProfile.ULTRAWIDE_CONTENT_MAX) * 0.5)) - outer_margin) \
		if inner_w > ViewportProfile.ULTRAWIDE_CONTENT_MAX + float(outer_margin * 2) else 0
	var margin := %Margin as MarginContainer
	margin.add_theme_constant_override("margin_left", outer_margin + extra_ultra + safe_l)
	margin.add_theme_constant_override("margin_right", outer_margin + extra_ultra + safe_r)
	margin.add_theme_constant_override("margin_top", outer_margin + safe_t)
	margin.add_theme_constant_override("margin_bottom", outer_margin + safe_b)
	var btn_h := maxf(TouchUI.min_units(), 42.0) if mobile else DESKTOP_CONTROL_HEIGHT
	for btn_name in ["%BackButton", "%ResetButton", "%StartButton"]:
		var button := get_node_or_null(btn_name) as Button
		if button == null:
			continue
		button.custom_minimum_size.y = btn_h
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if (mobile and size.x < 680.0) else Control.SIZE_SHRINK_CENTER
	var tab_h := maxf(TouchUI.min_units(), 40.0)
	for tab_name in ["%BaseTabButton", "%StyleTabButton"]:
		var tb := get_node_or_null(tab_name) as Button
		if tb != null:
			tb.custom_minimum_size.y = tab_h
	for header_btn in _foldout_headers:
		if is_instance_valid(header_btn):
			header_btn.custom_minimum_size.y = btn_h
	for title_lbl in _section_titles:
		if is_instance_valid(title_lbl):
			title_lbl.add_theme_font_size_override("font_size", 22 if mobile else 20)
	for row in get_tree().get_nodes_in_group("world_setup_field_rows"):
		if row is SetupFieldRow and is_ancestor_of(row):
			row.set_mobile_layout(mobile, _rows_stacked)
	_sync_mobile_tabs()
	TouchUI.widen_scrollbars(self)


func _build_base_panel(parent: VBoxContainer) -> void:
	var base_title := SectionTitleScene.instantiate() as Label
	base_title.text = "基础参数"
	base_title.add_theme_font_size_override("font_size", 24 if _mobile_layout else 20)
	_section_titles.append(base_title)
	parent.add_child(base_title)

	_preset_option = SetupOptionScene.instantiate() as OptionButton
	_preset_option.custom_minimum_size = _control_min_size(0.0, DESKTOP_CONTROL_HEIGHT)
	for preset in PRESETS:
		_preset_option.add_item(String(preset["label"]))
	_preset_option.item_selected.connect(_on_preset_selected)
	parent.add_child(_row_with_label("地图预设", _preset_option))

	for field in BASE_FIELDS:
		var control := _create_field_control(field)
		_base_controls[String(field["name"])] = control
		parent.add_child(_row_with_label(String(field["label"]), control, String(field.get("hint", ""))))

	var seed_row := SetupSeedActionsScene.instantiate() as HBoxContainer
	var random_seed_btn := seed_row.get_node("RandomSeedButton") as Button
	random_seed_btn.custom_minimum_size = _button_min_size(96.0)
	random_seed_btn.size_flags_horizontal = _button_h_size_flags()
	random_seed_btn.pressed.connect(_on_random_seed_pressed)
	parent.add_child(seed_row)

	_cell_count_label = SetupCellCountScene.instantiate() as Label
	parent.add_child(_cell_count_label)


func _build_render_panel(parent: VBoxContainer) -> void:
	var render_title := SectionTitleScene.instantiate() as Label
	render_title.text = "渲染选项"
	render_title.add_theme_font_size_override("font_size", 24 if _mobile_layout else 20)
	_section_titles.append(render_title)
	parent.add_child(render_title)

	for field in RENDER_FIELDS:
		var control := _create_field_control(field)
		_render_controls[String(field["name"])] = control
		parent.add_child(_row_with_label(String(field["label"]), control, String(field.get("hint", ""))))


func _build_climate_panel(parent: VBoxContainer) -> void:
	var advanced_title := SectionTitleScene.instantiate() as Label
	advanced_title.text = "世界风格"
	advanced_title.add_theme_font_size_override("font_size", 24 if _mobile_layout else 20)
	_section_titles.append(advanced_title)
	parent.add_child(advanced_title)

	for group in CLIMATE_GROUPS:
		var section := _create_foldout(String(group["title"]))
		parent.add_child(section["root"])
		var body := section["body"] as VBoxContainer
		for field in group["fields"]:
			var control := _create_field_control(field)
			_climate_controls[String(field["name"])] = control
			body.add_child(_row_with_label(String(field["label"]), control, String(field.get("hint", ""))))


func _create_foldout(title: String) -> Dictionary:
	var root := SetupFoldoutScene.instantiate() as VBoxContainer
	var header := root.get_node("Header") as Button
	var body := root.get_node("Body") as VBoxContainer
	header.text = ("▾ " if body.visible else "▸ ") + title
	header.custom_minimum_size = _button_min_size(0.0)
	_foldout_headers.append(header)
	header.toggled.connect(func(pressed: bool) -> void:
		body.visible = pressed
		header.text = ("▾ " if pressed else "▸ ") + title
	)
	return {"root": root, "body": body}


func _row_with_label(label_text: String, control: Control, hint_text: String = "") -> BoxContainer:
	var row := SetupFieldRowScene.instantiate() as SetupFieldRow
	row.configure(label_text, hint_text, control, _mobile_layout, _rows_stacked)
	return row


func _create_field_control(field: Dictionary) -> Control:
	var field_type := String(field["type"])
	if field_type == "option":
		var option := SetupOptionScene.instantiate() as OptionButton
		option.custom_minimum_size = _control_min_size(0.0, DESKTOP_CONTROL_HEIGHT)
		var selected_id := int(field.get("default", 0))
		var selected_index := 0
		var opts: Array = field.get("options", [])
		# 难度档位由 WorldDifficulty 单一维护，这里不重复写文案。
		if opts.is_empty() and String(field.get("name", "")) == "difficulty":
			opts = WorldDifficulty.option_items()
		for i in range(opts.size()):
			var opt := opts[i] as Dictionary
			var id := int(opt.get("value", i))
			option.add_item(String(opt.get("label", str(id))), id)
			if id == selected_id:
				selected_index = i
		option.select(selected_index)
		option.item_selected.connect(func(_index: int) -> void: _on_field_changed())
		return option
	if field_type == "bool":
		var check := SetupBoolScene.instantiate() as CheckBox
		check.button_pressed = bool(field.get("default", false))
		check.custom_minimum_size = _control_min_size(0.0, DESKTOP_CONTROL_HEIGHT)
		check.toggled.connect(func(_pressed: bool) -> void: _on_field_changed())
		return check
	if field_type == "string":
		var edit := LineEdit.new()
		edit.text = str(field.get("default", ""))
		edit.placeholder_text = "可选：地图文件绝对路径"
		edit.custom_minimum_size = _control_min_size(220.0, DESKTOP_CONTROL_HEIGHT)
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit.text_changed.connect(func(_text: String) -> void: _on_field_changed())
		return edit

	var min_value := float(field.get("min", 0.0))
	var max_value := _field_max_value(field)
	if field_type == "int" and is_equal_approx(min_value, 0.0) and is_equal_approx(max_value, 100.0):
		return _create_slider_spin_control(field)

	var spin := SetupSpinScene.instantiate() as SpinBox
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = float(field.get("step", 0.01))
	spin.value = float(field.get("default", 0.0))
	spin.rounded = field_type == "int"
	spin.custom_minimum_size = _control_min_size(120.0, 32.0)
	spin.size_flags_horizontal = Control.SIZE_SHRINK_END
	spin.value_changed.connect(func(_value: float) -> void: _on_number_field_changed())
	return spin


## BASE_FIELDS 是 const，装不下随平台变化的上限。地图尺寸在 web 上比桌面收得多
## （见 DCFeatureFlags.max_map_*），这里在建控件时把声明值再压一道，避免面板允许
## 玩家选到 NewGameConfig.validate 会直接拒绝的尺寸。
func _field_max_value(field: Dictionary) -> float:
	var declared := float(field.get("max", 1.0))
	match String(field.get("name", "")):
		"map_width":
			return minf(declared, float(DCFeatureFlags.max_map_width()))
		"map_height":
			return minf(declared, float(DCFeatureFlags.max_map_height()))
	return declared


func _create_slider_spin_control(field: Dictionary) -> Control:
	var wrap := SetupSliderSpinScene.instantiate() as HBoxContainer
	wrap.custom_minimum_size = _control_min_size(220.0, 32.0)

	var slider := wrap.get_node("Slider") as HSlider
	slider.min_value = float(field.get("min", 0.0))
	slider.max_value = float(field.get("max", 100.0))
	slider.step = float(field.get("step", 1.0))
	slider.value = float(field.get("default", 0.0))

	var spin := wrap.get_node("Spin") as SpinBox
	spin.min_value = slider.min_value
	spin.max_value = slider.max_value
	spin.step = slider.step
	spin.value = slider.value
	spin.rounded = true
	spin.custom_minimum_size = _control_min_size(72.0, 32.0)

	slider.value_changed.connect(func(value: float) -> void:
		if not is_equal_approx(spin.value, value):
			spin.value = value
		_on_number_field_changed()
	)
	spin.value_changed.connect(func(value: float) -> void:
		if not is_equal_approx(slider.value, value):
			slider.value = value
		_on_number_field_changed()
	)
	return wrap


func _apply_default_values() -> void:
	_syncing = true
	_preset_option.select(1)
	for field in BASE_FIELDS:
		_set_control_value(_base_controls[String(field["name"])], field.get("default"))
	for field in RENDER_FIELDS:
		_set_control_value(_render_controls[String(field["name"])], field.get("default"))
	for group in CLIMATE_GROUPS:
		for field in group["fields"]:
			_set_control_value(_climate_controls[String(field["name"])], field.get("default"))
	_syncing = false
	_enforce_range_pairs()


func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		_apply_config(parsed as Dictionary)


func _apply_config(config: Dictionary) -> void:
	_syncing = true
	var base = config.get("base", {})
	if base is Dictionary:
		for field in BASE_FIELDS:
			var name := String(field["name"])
			if (base as Dictionary).has(name):
				_set_control_value(_base_controls[name], (base as Dictionary)[name])
	var render = config.get("render", {})
	if render is Dictionary:
		for field in RENDER_FIELDS:
			var name := String(field["name"])
			if (render as Dictionary).has(name):
				_set_control_value(_render_controls[name], (render as Dictionary)[name])
	var controls = config.get("controls", {})
	if not (controls is Dictionary):
		controls = {}
	if controls is Dictionary:
		for group in CLIMATE_GROUPS:
			for field in group["fields"]:
				var name := String(field["name"])
				if (controls as Dictionary).has(name):
					_set_control_value(_climate_controls[name], (controls as Dictionary)[name])
	_syncing = false
	_enforce_range_pairs()
	_update_preset_from_size()
	_update_cell_count()


func _set_control_value(control: Control, value) -> void:
	if control is SpinBox:
		(control as SpinBox).value = float(value)
	elif control is LineEdit:
		(control as LineEdit).text = str(value)
	elif control is CheckBox:
		(control as CheckBox).button_pressed = bool(value)
	elif control is OptionButton:
		var option := control as OptionButton
		var target_id := int(value)
		for i in range(option.get_item_count()):
			if option.get_item_id(i) == target_id:
				option.select(i)
				return
	elif control is HBoxContainer:
		for child in (control as HBoxContainer).get_children():
			if child is HSlider:
				(child as HSlider).value = float(value)
			elif child is SpinBox:
				(child as SpinBox).value = float(value)


func _control_value(control: Control, field_type: String):
	if control is SpinBox:
		var v := (control as SpinBox).value
		return int(round(v)) if field_type == "int" else float(v)
	if control is LineEdit:
		return (control as LineEdit).text
	if control is CheckBox:
		return (control as CheckBox).button_pressed
	if control is OptionButton:
		return (control as OptionButton).get_selected_id()
	if control is HBoxContainer:
		for child in (control as HBoxContainer).get_children():
			if child is SpinBox:
				var sv := (child as SpinBox).value
				return int(round(sv)) if field_type == "int" else float(sv)
		for child in (control as HBoxContainer).get_children():
			if child is HSlider:
				var hv := (child as HSlider).value
				return int(round(hv)) if field_type == "int" else float(hv)
	return null


func _build_climate_overrides(controls: Dictionary) -> Dictionary:
	return NewGameConfig.derive_climate(controls)


func _on_preset_selected(index: int) -> void:
	if _syncing or index < 0 or index >= PRESETS.size() - 1:
		return
	_syncing = true
	var preset := PRESETS[index] as Dictionary
	_set_control_value(_base_controls["map_width"], preset["width"])
	_set_control_value(_base_controls["map_height"], preset["height"])
	_syncing = false
	_update_cell_count()


func _on_number_field_changed() -> void:
	if _syncing:
		return
	_enforce_range_pairs()
	_update_preset_from_size()
	_update_cell_count()


func _on_field_changed() -> void:
	if _syncing:
		return
	_enforce_range_pairs()
	_update_cell_count()


func _on_random_seed_pressed() -> void:
	_set_control_value(_base_controls["initial_seed"], randi_range(1, 2147483647))


func _on_reset_pressed() -> void:
	var reset_btn := %ResetButton as Button
	if not _reset_armed:
		_reset_armed = true
		if reset_btn != null:
			reset_btn.text = "确认重置？"
		return
	_reset_armed = false
	if reset_btn != null:
		reset_btn.text = "恢复默认"
	_apply_default_values()
	_update_cell_count()
	_save_settings()


func _on_start_pressed() -> void:
	_sync_render_quality_setting()
	var config := _build_config()
	Engine.set_meta(WORLD_SETUP_META, config)
	_save_settings(config)
	get_tree().change_scene_to_file(MAIN_SCENE_PATH)


func _sync_render_quality_setting() -> void:
	var settings := get_node_or_null("/root/GameSettings")
	if settings == null:
		return
	var mode := int(_control_value(_render_controls["render_quality_mode"], "option"))
	var result: Dictionary = settings.apply_render_quality_mode(mode)
	if not bool(result.get("ok", false)):
		push_warning("[world-setup] render quality was not persisted: %s"
			% String(result.get("message", result.get("code", ""))))


func _build_config() -> Dictionary:
	var base := {}
	for field in BASE_FIELDS:
		var name := String(field["name"])
		base[name] = _control_value(_base_controls[name], String(field["type"]))

	var render := {}
	for field in RENDER_FIELDS:
		var name := String(field["name"])
		render[name] = _control_value(_render_controls[name], String(field["type"]))

	var controls := {}
	for group in CLIMATE_GROUPS:
		for field in group["fields"]:
			var name := String(field["name"])
			controls[name] = _control_value(_climate_controls[name], String(field["type"]))

	return {
		"version": 4,
		"source": "world_setup",
		"base": base,
		"render": render,
		"controls": controls,
		"climate": _build_climate_overrides(controls),
	}


func _save_settings(config: Dictionary = {}) -> void:
	var data: Dictionary = config
	if data.is_empty():
		data = _build_config()
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "\t"))


func _enforce_range_pairs() -> void:
	# 当前启动页只暴露玩家向单项控制；底层 min/max 配对由 _build_climate_overrides 派生。
	pass


func _enforce_pair(controls: Dictionary, min_name: String, max_name: String) -> void:
	var min_box := controls.get(min_name) as SpinBox
	var max_box := controls.get(max_name) as SpinBox
	if min_box == null or max_box == null:
		return
	if min_box.value > max_box.value:
		max_box.value = min_box.value


func _update_preset_from_size() -> void:
	if _syncing:
		return
	var w := int(round((_base_controls["map_width"] as SpinBox).value))
	var h := int(round((_base_controls["map_height"] as SpinBox).value))
	for i in range(PRESETS.size() - 1):
		var preset := PRESETS[i] as Dictionary
		if int(preset["width"]) == w and int(preset["height"]) == h:
			_preset_option.select(i)
			return
	_preset_option.select(PRESETS.size() - 1)


func _update_cell_count() -> void:
	if _cell_count_label == null:
		return
	var w := int(round((_base_controls["map_width"] as SpinBox).value))
	var h := int(round((_base_controls["map_height"] as SpinBox).value))
	_cell_count_label.text = "预计地块：%d x %d = %d。seed=0 表示每次随机。" % [w, h, w * h]
