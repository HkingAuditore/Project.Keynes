extends Control
class_name MilitaryDossier

## 右栏军务档案页：部队档案 / 战线档案共用的一套页骨。
##
## 材料：一整张撕纸（PKPaperNote）承载内容，分隔线是手绘的（MilitaryPaperRule），
## 段标题是剪纸标签（PKPaperTag）。地块档案的黄铜框留给主面板，这里是"贴上去的纸"。
##
## 数据层级（不要在别处重排）：
##   部队 = 页头 → 固定指挥区 → 滚动的攻/防/速、战备、编成与后勤
##   战线 = 页头 → 对阵表（双方同指标并排）→ 交战段 → 动作
##
## 节点全部来自 military_dossier.tscn；本脚本只切卡片组、写值、播入场动画。

signal closed()
signal action_requested(action: StringName, payload: Dictionary)
signal army_selected(handle: int)

const TABLE_ROW_HEIGHT := 24.0
const UIAudioFeedback = preload("res://scripts/ui/ui_audio_feedback.gd")
const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")
const ENTER_SECONDS := 0.26
const ENTER_STAGGER := 0.05
const ENTER_ROTATION := -0.012
const ENTER_SCALE := 0.94

const SAME_CELL_COLUMNS := [
	{"id": "name", "label": "番号", "expand": true, "min_width": 92.0},
	{"id": "heads", "label": "兵力", "width": 58.0, "kind": "number"},
	{"id": "owner", "label": "归属", "width": 72.0, "optional": true},
]
const ENGAGEMENT_COLUMNS := [
	{"id": "zone", "label": "区域", "expand": true, "min_width": 84.0},
	{"id": "progress", "label": "攻方进度", "width": 112.0, "kind": "bar"},
	{"id": "attacker", "label": "攻方", "width": 58.0, "optional": true},
]
const FRONT_ARMY_COLUMNS := [
	{"id": "name", "label": "番号", "expand": true, "min_width": 92.0},
	{"id": "heads", "label": "兵力", "width": 58.0, "kind": "number"},
	{"id": "attack", "label": "攻击", "width": 54.0, "optional": true},
	{"id": "owner", "label": "归属", "width": 66.0, "optional": true},
]

@onready var _sheet: PanelContainer = %Sheet
@onready var _header_icon: IconBadge = %HeaderIcon
@onready var _kicker: Label = %Kicker
@onready var _title: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _close_button: Button = %CloseButton
@onready var _peer_stats: MilitaryPeerStats = %PeerStats
@onready var _kpi_cards: Array = [%Kpi0, %Kpi1, %Kpi2, %Kpi3]
@onready var _versus: MilitaryVersusChart = %Versus
@onready var _scroll: ScrollContainer = %Scroll
@onready var _army_group: VBoxContainer = %ArmyGroup
@onready var _composition_bar: DossierStackedBar = %CompositionBar
@onready var _supply_bars: DossierBarList = %SupplyBars
@onready var _badges: BadgeRow = %Badges
@onready var _note: Label = %Note
@onready var _locate_button: Button = %LocateButton
@onready var _move_button: Button = %MoveButton
@onready var _area_button: Button = %AreaButton
@onready var _explore_button: Button = %ExploreButton
@onready var _stop_button: Button = %StopButton
@onready var _station_button: Button = %StationButton
@onready var _disband_button: Button = %DisbandButton
@onready var _stance: OptionButton = %Stance
@onready var _radius: SpinBox = %Radius
@onready var _radius_label: Label = %Label
@onready var _radius_cells_hint: Label = %RadiusCellsHint
@onready var _radius_buttons: Array = [%Radius1, %Radius2, %Radius3, %Radius4, %Radius5, %Radius6]
@onready var _command_card: PanelContainer = %CommandCard
@onready var _order_draft: PanelContainer = %OrderDraft
@onready var _same_cell_block: Control = %SameCellBlock
@onready var _same_cell_table: DossierLedgerTable = %SameCellTable
@onready var _front_footnote: Label = %FrontFootnote
@onready var _front_armies_block: Control = %FrontArmiesBlock
@onready var _front_armies_table: DossierLedgerTable = %FrontArmiesTable
@onready var _engagement_block: Control = %EngagementBlock
@onready var _engagement_table: DossierLedgerTable = %EngagementTable
@onready var _front_locate_button: Button = %FrontLocateButton

var _identity := ""
var _kind := ""
var _model: Dictionary = {}
var _kpi_signatures: Array = ["", "", "", ""]
var _badge_signature := ""
var _entered := false
var _order_state: Dictionary = {}
var _own := false
var _disband_armed_until_ms := 0
var _command_in_scroll := false
var _order_pill: Control
var _more_menu: MenuButton


var _field := preload("res://scripts/ui/components/military/military_field_controls.gd").new()


func _ready() -> void:
	_field.build(self)
	_guard_scene()
	_apply_deck_styles()
	_build_header_menu()
	for card in _kpi_cards:
		if card is Control:
			(card as Control).custom_minimum_size = Vector2(72.0, DossierKpiCard.HEIGHT)
	IconButton.apply(_close_button, &"action.close", IconButton.SMALL, "关闭军务档案")
	# Command deck: the icon carries the action meaning at a glance while the
	# short caption stays visible for keyboard/touch users.  Full explanations
	# remain in the tooltip, so the map is not covered by paragraphs of copy.
	IconButton.apply_with_text(_locate_button, &"action.pin", "定位", IconButton.SMALL,
		"把镜头移到部队所在格")
	IconButton.apply_with_text(_move_button, &"military.plan.target", "行军", IconButton.SMALL,
		"在地图上点选目的地并预览路线", true)
	IconButton.apply_with_text(_area_button, &"military.plan.share", "控区", IconButton.SMALL,
		"在地图上点选控制中心", true)
	IconButton.apply_with_text(_explore_button, &"map.expedition", "探路", IconButton.SMALL,
		"选择探查范围，部队自动探索后返回出发点", true)
	IconButton.apply_with_text(_stop_button, &"action.pause", "停止", IconButton.SMALL,
		"停止行军、区域控制或探路")
	IconButton.apply_with_text(_station_button, &"military.plan.barracks", "驻防回营", IconButton.SMALL,
		"将部队整编回所在格本国驻军（交战中不可用）")
	IconButton.apply_with_text(_disband_button, &"action.close", "解散部队", IconButton.SMALL,
		"解散部队并复员士兵（连续点两次确认）")
	IconButton.apply_with_text(%ConfirmOrder, &"action.confirm", "执行", IconButton.SMALL,
		"提交当前地图指令")
	IconButton.apply_with_text(%CancelOrder, &"action.back", "返回", IconButton.SMALL,
		"退出地图选点")
	IconButton.apply_with_text(_front_locate_button, &"action.pin", "定位战线", IconButton.SMALL,
		"把镜头移到这段战线")
	for button in [_close_button, _locate_button, _move_button, _area_button,
			_explore_button, _stop_button, _station_button, _disband_button,
			%ConfirmOrder, %CancelOrder, _front_locate_button]:
		button.focus_mode = Control.FOCUS_ALL
		if button != _close_button:
			_apply_command_button_style(button, button == %ConfirmOrder)
		var min_h := 36.0 if button in [_station_button, _disband_button] else (
			38.0 if button in [_locate_button, _stop_button] else 44.0)
		button.custom_minimum_size = Vector2(button.custom_minimum_size.x,
			maxf(button.custom_minimum_size.y, min_h))
		UIAnimation.bind_tactile_button(button)
	_apply_command_button_style(_stance, false)
	_close_button.pressed.connect(func() -> void: closed.emit())
	_locate_button.pressed.connect(func() -> void: _emit_action(&"locate", {}))
	_move_button.pressed.connect(func() -> void: _emit_action(&"move", {}))
	_area_button.pressed.connect(func() -> void: _emit_action(&"area", {}))
	_explore_button.pressed.connect(func() -> void: _emit_action(&"explore", {}))
	_stop_button.pressed.connect(func() -> void: _emit_action(&"stop", {}))
	_station_button.pressed.connect(func() -> void: _emit_action(&"station", {}))
	_disband_button.pressed.connect(_on_disband_pressed)
	for label in ["固守", "推进", "强攻", "撤退", "海运中"]:
		_stance.add_item(label)
	_stance.set_item_disabled(4, true)
	_stance.tooltip_text = "固守重防御，推进用于常规作战，强攻承担更高风险；撤退用于脱离战斗。"
	_stance.item_selected.connect(func(index: int) -> void:
		_emit_action(&"stance", {"stance": index}))
	_radius.value_changed.connect(func(value: float) -> void:
		_sync_radius_buttons(int(value))
		_emit_action(&"radius", {"radius": int(value)}))
	_radius.get_line_edit().focus_mode = Control.FOCUS_NONE
	for index in range(_radius_buttons.size()):
		var radius_value := index + 1
		var radius_button := _radius_buttons[index] as Button
		if radius_button == null:
			continue
		if radius_value in [3, 5]:
			radius_button.visible = false
		radius_button.focus_mode = Control.FOCUS_ALL
		radius_button.tooltip_text = "%d 格（约 %d 格）" % [
			radius_value, _hex_area_count(radius_value)]
		_apply_radius_chip_style(radius_button)
		UIAnimation.bind_tactile_button(radius_button)
		radius_button.pressed.connect(func() -> void:
			_radius.set_value_no_signal(radius_value)
			_sync_radius_buttons(radius_value)
			_emit_action(&"radius", {"radius": radius_value}))
	%ConfirmOrder.pressed.connect(func() -> void: _emit_action(&"confirm_order", {}))
	%CancelOrder.pressed.connect(func() -> void: _emit_action(&"cancel_order", {}))
	_move_button.toggle_mode = true
	_area_button.toggle_mode = true
	_explore_button.toggle_mode = true
	var command_chain: Array[Button] = [_locate_button, _move_button, _area_button,
		_explore_button, _stop_button]
	for index in command_chain.size():
		var button := command_chain[index]
		var previous := command_chain[(index + command_chain.size() - 1) % command_chain.size()]
		var following := command_chain[(index + 1) % command_chain.size()]
		button.focus_neighbor_left = button.get_path_to(previous)
		button.focus_neighbor_right = button.get_path_to(following)
	%ConfirmOrder.focus_neighbor_right = %ConfirmOrder.get_path_to(%CancelOrder)
	%CancelOrder.focus_neighbor_left = %CancelOrder.get_path_to(%ConfirmOrder)
	_front_locate_button.pressed.connect(func() -> void: _emit_action(&"locate", {}))
	_configure_tables()
	resized.connect(_sync_compact_scroll_layout)
	call_deferred("_sync_compact_scroll_layout")


func _sync_compact_scroll_layout() -> void:
	if _scroll == null or not is_inside_tree():
		return
	var body := _scroll.get_parent() as VBoxContainer
	var content := _scroll.get_node_or_null("Content") as VBoxContainer
	var deck := get_node_or_null("%CommandDeck") as Control
	var top_rule := get_node_or_null("%TopRule") as Control
	if body == null or content == null or deck == null:
		return
	# 矮屏（如 1024×600 / 800×480）下固定指挥区会裁掉确认键并把正文压成 0px，
	# 此时自动迁入滚动区；常规高度（>= 480px）保持顶部固定以利快速下令。
	var want_in_scroll := size.y > 1.0 and size.y < 480.0
	if want_in_scroll == _command_in_scroll:
		return
	_command_in_scroll = want_in_scroll
	if want_in_scroll:
		body.remove_child(deck)
		content.add_child(deck)
		content.move_child(deck, 0)
		if top_rule != null and top_rule.get_parent() == body:
			body.remove_child(top_rule)
			content.add_child(top_rule)
			content.move_child(top_rule, 1)
	else:
		content.remove_child(deck)
		body.add_child(deck)
		body.move_child(deck, 1)
		if top_rule != null and top_rule.get_parent() == content:
			content.remove_child(top_rule)
			body.add_child(top_rule)
			body.move_child(top_rule, 2)


func _guard_scene() -> void:
	if _sheet == null or _peer_stats == null or _versus == null or _scroll == null \
			or _kpi_cards.is_empty() or (_kpi_cards[0] as DossierKpiCard) == null:
		push_error("MilitaryDossier 必须通过 military_dossier.tscn 实例化。")


func _configure_tables() -> void:
	_same_cell_table.set_columns(SAME_CELL_COLUMNS, "", true)
	_same_cell_table.row_height = TABLE_ROW_HEIGHT
	_same_cell_table.selected_id = null
	_same_cell_table.row_selected.connect(func(row_id: Variant) -> void:
		if _model.has("corps_id"):
			_emit_action(&"switch", {"other": int(row_id)})
		else:
			army_selected.emit(int(row_id)))
	_front_armies_table.set_columns(FRONT_ARMY_COLUMNS, "", true)
	_front_armies_table.row_height = TABLE_ROW_HEIGHT
	_front_armies_table.row_selected.connect(func(row_id: Variant) -> void:
		army_selected.emit(int(row_id)))
	_engagement_table.set_columns(ENGAGEMENT_COLUMNS, "", true)
	_engagement_table.row_height = TABLE_ROW_HEIGHT
	_engagement_table.row_selected.connect(func(row_id: Variant) -> void:
		# 行 id 是 min*131072+max 的边标识：定位到较小的一侧。
		var cell := int(int(row_id) / 131072)
		if cell > 0:
			action_requested.emit(&"locate_cell", {"cell": cell}))


## 档案模型（MilitaryViewModel.army_dossier / front_dossier 的输出）。
func set_model(payload: Dictionary) -> void:
	if payload.is_empty():
		clear()
		return
	var identity := String(payload.get("identity", ""))
	var identity_changed := identity != _identity
	if identity_changed:
		_field.reset()
		_order_state.clear()
		_identity = identity
		_kind = String(payload.get("kind", ""))
		_kpi_signatures = ["", "", "", ""]
		_badge_signature = ""
		_same_cell_table.selected_id = null
		if _scroll != null:
			_scroll.scroll_vertical = 0
		_switch_kind(_kind)
	_model = payload
	_apply_header(payload)
	if _kind == "army":
		_apply_army(payload)
	elif _kind == "front":
		_apply_front(payload)
	if identity_changed:
		set_order_state({})
		_play_enter()
		if _kind == "army":
			# Always land on an actionable control.  A disabled move button used to
			# leave the dossier with no focus, which stranded gamepad users.
			(_explore_button if _explore_button.visible and not _explore_button.disabled else _locate_button).grab_focus()


func clear() -> void:
	_dismiss_order_pill()
	_order_state.clear()
	_identity = ""
	_kind = ""
	_model.clear()
	_kpi_signatures = ["", "", "", ""]
	_badge_signature = ""
	_same_cell_table.selected_id = null
	_entered = false


func identity() -> String:
	return _identity


func kind() -> String:
	return _kind


func model() -> Dictionary:
	return _model


func _switch_kind(kind: String) -> void:
	var army := kind == "army"
	_army_group.visible = army
	_peer_stats.visible = army
	%KpiRow.visible = army
	%StateRule.visible = army
	%Versus.visible = not army
	%FrontGroup.visible = not army
	%CommandDeck.visible = army
	%DetailRule.visible = not army


func _emit_action(action: StringName, extra: Dictionary) -> void:
	var payload := extra.duplicate()
	if _model.has("corps_id"):
		payload["corps_id"] = _model.corps_id
		if action == &"split":
			payload["count"] = int(_field.heads.value)
	payload["identity"] = _identity
	payload["focus_cell"] = int(_model.get("focus_cell", -1))
	payload["handle"] = int(_model.get("selected", 0)) if _kind == "army" else 0
	action_requested.emit(action, payload)


func _apply_header(payload: Dictionary) -> void:
	_kicker.text = String(payload.get("kicker", ""))
	_title.text = String(payload.get("title", ""))
	_title.tooltip_text = _title.text
	_subtitle.text = String(payload.get("subtitle", ""))
	_subtitle.tooltip_text = _subtitle.text
	_header_icon.set_semantic(StringName(payload.get("icon", &"military.banner")),
		payload.get("accent", UITokens.DOSSIER_OXBLOOD))


func _apply_kpis(kpis: Array) -> void:
	var visible_count := mini(kpis.size(), _kpi_cards.size())
	for i in range(_kpi_cards.size()):
		var card := _kpi_cards[i] as DossierKpiCard
		if card == null:
			continue
		card.visible = i < visible_count
		card.show_divider = i < visible_count - 1
		if i >= visible_count:
			continue
		var data: Dictionary = kpis[i]
		var signature := "%s|%s|%s|%s|%s|%s" % [
			String(data.get("title", "")), String(data.get("kind", "")),
			str(data.get("value", "")), String(data.get("text", "")),
			String(data.get("caption", "")), String(data.get("tone", ""))]
		if _kpi_signatures[i] == signature:
			continue
		_kpi_signatures[i] = signature
		card.set_metric(data)


func _apply_army(payload: Dictionary) -> void:
	var army: Dictionary = payload.get("army", {})
	_own = bool(army.get("own", false))
	%Mission.text = String(army.get("mission_text", "待命"))
	%Mission.tooltip_text = %Mission.text
	_stance.select(clampi(int(army.get("stance", 0)), 0, 4))
	_stance.disabled = not _own or int(army.get("stance", 0)) == 4
	%StanceRow.visible = false
	var peers: Array = army.get("peer_stats", [])
	_peer_stats.visible = not peers.is_empty()
	if not peers.is_empty():
		_peer_stats.set_stats(peers)
	_apply_kpis(payload.get("kpis", []))
	var composition: Dictionary = army.get("composition", {})
	_composition_bar.set_segments(String(composition.get("title", "")),
		composition.get("segments", []), String(composition.get("total", "")), false)
	var supply_rows: Array = army.get("supply_rows", [])
	%SupplyBlock.visible = not supply_rows.is_empty()
	_supply_bars.visible = not supply_rows.is_empty()
	if not supply_rows.is_empty():
		_supply_bars.set_rows(supply_rows)
	_apply_badges(army.get("badges", []))
	var note := String(army.get("note", ""))
	_note.text = note
	_note.visible = not note.is_empty()
	%StatusBlock.visible = _badges.visible or _note.visible
	_apply_actions(army.get("actions", []), int(payload.get("selected", 0)))
	_field.refresh(self, payload)
	_sync_more_menu(payload)
	var same_rows: Array = army.get("same_cell_rows", [])
	_same_cell_block.visible = not same_rows.is_empty()
	if not same_rows.is_empty():
		_same_cell_table.set_rows(same_rows)


func _apply_actions(actions: Array, selected: int) -> void:
	var by_id := {}
	var by_row := {}
	for raw in actions:
		var action := raw as Dictionary
		by_id[String(action.get("id", ""))] = bool(action.get("enabled", true))
		by_row[String(action.get("id", ""))] = action
	_locate_button.visible = by_id.has("locate")
	_locate_button.disabled = not bool(by_id.get("locate", true))
	_move_button.visible = _own and by_id.has("move")
	_move_button.disabled = selected <= 0 or not bool(by_id.get("move", false))
	_area_button.visible = _own and by_id.has("area")
	_area_button.disabled = selected <= 0 or not bool(by_id.get("area", false))
	_explore_button.visible = _own and by_id.has("explore")
	_explore_button.disabled = selected <= 0 or not bool(by_id.get("explore", false))
	if _explore_button.disabled and by_row.has("explore"):
		var reason := String((by_row["explore"] as Dictionary).get("reason", ""))
		if not reason.is_empty():
			_explore_button.tooltip_text = reason
	else:
		_explore_button.tooltip_text = "选择侦查范围，完成后自动返回出发点（E）"
	_stop_button.visible = _own and by_id.has("stop")
	_stop_button.disabled = not bool(by_id.get("stop", false))
	_station_button.visible = _own and by_id.has("station")
	_station_button.disabled = selected <= 0 or not bool(by_id.get("station", false))
	_disband_button.visible = _own and by_id.has("disband")
	_disband_button.disabled = selected <= 0 or not bool(by_id.get("disband", false))
	if Time.get_ticks_msec() > _disband_armed_until_ms:
		_disband_button.text = "解散部队"
	var is_field := _model.has("corps_id")
	# 低频整编与生命周期按钮收进页头 ⋯ 菜单；点击页头直接定位镜头。
	%LifecycleRow.visible = false
	_locate_button.visible = false
	_stop_button.visible = _own and not is_field and by_id.has("stop") and bool(by_id.get("stop", false))
	%ArmyActions.visible = _move_button.visible or _area_button.visible \
		or _explore_button.visible
	%UtilityRow.visible = _stop_button.visible or %StanceRow.visible


func _build_header_menu() -> void:
	var header_row := _close_button.get_parent() as HBoxContainer
	if header_row == null:
		return
	var titles := _title.get_parent() as Control
	if titles != null:
		titles.mouse_filter = Control.MOUSE_FILTER_STOP
		titles.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		titles.tooltip_text = "点击定位镜头"
		titles.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_emit_action(&"locate", {}))
	_more_menu = MenuButton.new()
	_more_menu.name = "MoreActions"
	_more_menu.text = "⋯"
	_more_menu.tooltip_text = "整编与更多"
	_more_menu.custom_minimum_size = Vector2(34, 34)
	_more_menu.focus_mode = Control.FOCUS_ALL
	_more_menu.visible = false
	_apply_command_button_style(_more_menu, false)
	_more_menu.get_popup().id_pressed.connect(_on_more_menu_selected)
	header_row.add_child(_more_menu)
	header_row.move_child(_more_menu, _close_button.get_index())


func _sync_more_menu(payload: Dictionary) -> void:
	if _more_menu == null:
		return
	var popup := _more_menu.get_popup()
	popup.clear()
	if not _own:
		_more_menu.visible = false
		return
	var is_field := payload.has("corps_id")
	if is_field:
		if bool(payload.get("has_fronts", false)):
			popup.add_item("部署战线", 1)
		if int(payload.get("heads", 0)) > 1 or not (payload.get("targets", {}) as Dictionary).is_empty():
			popup.add_item("收起整编" if _field.is_reorg_open() else "拆分 / 合并", 2)
		popup.add_item("编制与纪要", 3)
	else:
		if not _station_button.disabled:
			popup.add_item("驻防回营", 4)
		if not _disband_button.disabled:
			popup.add_item("解散部队", 5)
	_more_menu.visible = popup.item_count > 0


func _on_more_menu_selected(id: int) -> void:
	match id:
		1:
			_emit_action(&"deploy", {"anchor": _more_menu})
		2:
			_field.set_reorg_open(not _field.is_reorg_open())
			_sync_more_menu(_model)
		3:
			_emit_action(&"manage", {})
		4:
			_emit_action(&"station", {})
		5:
			_on_disband_pressed()


func _on_disband_pressed() -> void:
	var now := Time.get_ticks_msec()
	if now > _disband_armed_until_ms:
		_disband_armed_until_ms = now + 5000
		_disband_button.text = "确认解散？"
		show_feedback("再点一次「确认解散」复员该部队。", false)
		return
	_disband_armed_until_ms = 0
	_disband_button.text = "解散部队"
	_emit_action(&"disband", {})


## 选点草稿是会话输入状态，和每日军事快照分开写；刷新不会清掉路线或焦点。
func set_order_state(state: Dictionary) -> void:
	var was_ready := bool(_order_state.get("ready", false))
	var was_active := not String(_order_state.get("mode", "")).is_empty()
	_order_state = state.duplicate()
	var mode := String(state.get("mode", ""))
	var key := "corps_id" if _model.has("corps_id") else "army"
	var active := not mode.is_empty() and int(state.get(key, 0)) == int(_model.get("selected", 0))
	_field.heads.editable = not active
	%OrderDraft.visible = active and _kind == "army"
	_move_button.set_pressed_no_signal(active and mode == "move")
	_area_button.set_pressed_no_signal(active and mode == "area")
	_explore_button.set_pressed_no_signal(active and mode == "explore")
	%RadiusRow.visible = active and (mode == "area" or mode == "explore")
	var radius_value := clampi(int(state.get("radius", 1)), 1, 6)
	_radius_label.text = "探查半径（格）" if mode == "explore" else "控制半径（格）"
	_radius.set_value_no_signal(radius_value)
	_sync_radius_buttons(radius_value)
	if _radius_cells_hint != null:
		var actual_cells := int(state.get("cell_count", 0))
		_radius_cells_hint.text = "共 %d 格" % actual_cells if actual_cells > 0 \
			else "约 %d 格" % _hex_area_count(radius_value)
	%ConfirmOrder.disabled = not active or not bool(state.get("ready", false))
	%ConfirmOrder.text = "确认探查范围" if mode == "explore" else (
		"确认控制区域" if mode == "area" else "确认行军")
	%OrderSummary.text = "点选探查中心" if mode == "explore" else (
		"点选控制中心" if mode == "area" else "点选行军目的地")
	if active and bool(state.get("ready", false)):
		if mode == "explore":
			%OrderSummary.text = "半径 %d 格 · 范围 %d 格，返回出发点，不会主动进入他国控制格" % [
				radius_value, int(state.get("cell_count", 0))]
		elif mode == "area":
			%OrderSummary.text = "半径 %d 格 · 控制 %d 格 · 约 %d 日抵达" % [
				radius_value, int(state.get("cell_count", 0)), int(state.get("days", 0))]
		else:
			%OrderSummary.text = "整团前往选定地块"
	if active and mode == "explore" and _model.has("corps_id"):
		%OrderSummary.text = "整团侦查 · 半径 %d 格 · 完成后返回出发点" % radius_value
	%CommandHint.theme_type_variation = &"PKDossierCaption"
	var hint_text := String(state.get("message", "")) if active else ""
	%CommandHint.text = hint_text
	%CommandHint.visible = not hint_text.is_empty()
	if not active and was_active and _kind == "army" and is_visible_in_tree():
		(_move_button if _own else _locate_button).grab_focus()
	if active:
		if bool(state.get("ready", false)) and not was_ready:
			%ConfirmOrder.grab_focus()
		elif not bool(state.get("ready", false)):
			# 激活行军的按钮不能继续吃掉 Enter 并重新开始选点。
			var focus := get_viewport().gui_get_focus_owner()
			if focus != null and is_ancestor_of(focus):
				focus.release_focus()
	_sync_order_pill(active, mode, state)


func _exit_tree() -> void:
	if _order_pill != null and is_instance_valid(_order_pill):
		_order_pill.queue_free()
		_order_pill = null


func _dismiss_order_pill() -> void:
	if _order_pill != null and is_instance_valid(_order_pill):
		_order_pill.call("dismiss", &"military_arm_order")


func _sync_order_pill(active: bool, mode: String, state: Dictionary) -> void:
	if not active or not is_inside_tree() or not ViewportProfile.is_mobile_hierarchical(self):
		_dismiss_order_pill()
		return
	var pill := _order_pill
	if pill == null or not is_instance_valid(pill):
		var host: Node = ViewportProfile.modal_host_for(self)
		if host == null:
			return
		pill = MapWorkModePillScene.instantiate() as Control
		pill.name = "MilitaryOrderMapPill"
		host.add_child(pill)
		_order_pill = pill
	var ready := bool(state.get("ready", false))
	var prompt := "点击地图选择探查中心" if mode == "explore" else (
		"点击地图选择控制中心" if mode == "area" else "点击地图选择行军目的地")
	if ready:
		prompt = String(%OrderSummary.text)
	pill.call("present", {
		"id": &"military_arm_order",
		"icon_key": &"military.plan.target",
		"prompt": prompt,
		"return_label": "执行" if ready else "",
		"show_cancel": true,
		"on_return": func() -> void: _emit_action(&"confirm_order", {}),
		"on_cancel": func() -> void: _emit_action(&"cancel_order", {}),
	})


func show_feedback(message: String, ok: bool) -> void:
	%CommandHint.text = message
	%CommandHint.theme_type_variation = &"PKDossierCaption" if ok else &"PKDangerText"
	%CommandHint.visible = not message.is_empty()
	if not ok and not message.is_empty() and is_inside_tree():
		UIAnimation.reject_shake(_command_card)
		UIAudioFeedback.play_for(self, &"close")


func handle_order_key(event: InputEvent) -> bool:
	if not is_visible_in_tree() or _kind != "army" or not event is InputEventKey \
			or not event.is_pressed() or event.is_echo():
		return false
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return false
	var key := event as InputEventKey
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return false
	if not String(_order_state.get("mode", "")).is_empty():
		if key.keycode == KEY_ESCAPE:
			_emit_action(&"cancel_order", {})
			return true
		if key.keycode in [KEY_ENTER, KEY_KP_ENTER] and not %ConfirmOrder.disabled:
			_emit_action(&"confirm_order", {})
			return true
		var mode := String(_order_state.get("mode", ""))
		if mode == "area" or mode == "explore":
			var current_radius := clampi(int(_order_state.get("radius", 1)), 1, 6)
			if key.keycode in [KEY_BRACKETLEFT, KEY_MINUS]:
				var next_radius := maxi(1, current_radius - 1)
				if next_radius != current_radius:
					_radius.set_value_no_signal(next_radius)
					_sync_radius_buttons(next_radius)
					_emit_action(&"radius", {"radius": next_radius})
				return true
			if key.keycode in [KEY_BRACKETRIGHT, KEY_EQUAL]:
				var next_radius := mini(6, current_radius + 1)
				if next_radius != current_radius:
					_radius.set_value_no_signal(next_radius)
					_sync_radius_buttons(next_radius)
					_emit_action(&"radius", {"radius": next_radius})
				return true
	if not _own:
		return false
	var shortcuts := {KEY_M: _move_button, KEY_C: _area_button,
		KEY_E: _explore_button, KEY_X: _stop_button}
	if shortcuts.has(key.keycode) and not (shortcuts[key.keycode] as Button).disabled:
		(shortcuts[key.keycode] as Button).pressed.emit()
		return true
	return false


func _apply_badges(badges: Array) -> void:
	var labels := PackedStringArray()
	for raw in badges:
		labels.append(String((raw as Dictionary).get("text", "")))
	var signature := "%d:%s" % [badges.size(), "|".join(labels)]
	if signature == _badge_signature:
		return
	_badge_signature = signature
	_badges.visible = not badges.is_empty()
	if badges.is_empty():
		return
	_badges.set_badges(badges)


func _apply_front(payload: Dictionary) -> void:
	var front: Dictionary = payload.get("front", {})
	var versus: Dictionary = front.get("versus", {})
	_versus.set_rows(versus.get("rows", []),
		versus.get("own_color", UITokens.DOSSIER_VERDIGRIS),
		versus.get("enemy_color", UITokens.DOSSIER_OXBLOOD),
		String(versus.get("own_label", "我方")),
		String(versus.get("enemy_label", "敌方")))
	var footnote := String(front.get("footnote", ""))
	_front_footnote.text = footnote
	_front_footnote.visible = not footnote.is_empty()
	var army_rows: Array = front.get("army_rows", [])
	var armies_visible := bool(front.get("army_visible", false)) and not army_rows.is_empty()
	_front_armies_block.visible = armies_visible
	if armies_visible:
		_front_armies_table.set_rows(army_rows)
	var rows: Array = front.get("engagement_rows", [])
	var visible := bool(front.get("engagement_visible", false)) and not rows.is_empty()
	_engagement_block.visible = visible
	if visible:
		_engagement_table.set_rows(rows)


## 入场：纸片逐块落下。只动 alpha / 轻微旋转 / 极小缩放，
## 不碰 position（容器布局会覆盖它），也不在 reduced_motion 下播放。
## 缩放用 TRANS_BACK：落纸时有一点点过冲，读起来是"放上去"而不是"淡出来"。
func _play_enter() -> void:
	if UIAnimation.reduced_motion():
		return
	if not _entered:
		_entered = true
		_sheet.modulate.a = 0.0
		_sheet.scale = Vector2(0.985, 0.985)
		_sheet.pivot_offset = Vector2(_sheet.size.x * 0.5, _sheet.size.y * 0.5)
		var sheet_tween := create_tween().set_parallel(true)
		sheet_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		sheet_tween.tween_property(_sheet, "modulate:a", 1.0, 0.18)
		sheet_tween.tween_property(_sheet, "scale", Vector2.ONE, 0.22)
	var blocks := _visible_blocks()
	for i in blocks.size():
		var block := blocks[i] as Control
		if block == null:
			continue
		block.modulate.a = 0.0
		block.rotation = ENTER_ROTATION
		block.scale = Vector2(1.0, ENTER_SCALE)
		block.pivot_offset = Vector2(minf(block.size.x, 240.0) * 0.5, 0.0)
		var delay := ENTER_STAGGER * float(i)
		var tween := create_tween().set_parallel(true)
		tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(block, "scale", Vector2.ONE, ENTER_SECONDS).set_delay(delay)
		tween.tween_property(block, "rotation", 0.0, ENTER_SECONDS).set_delay(delay)
		var fade := create_tween()
		fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		fade.tween_property(block, "modulate:a", 1.0, ENTER_SECONDS * 0.7).set_delay(delay)


func _visible_blocks() -> Array:
	var blocks: Array = []
	if _kind == "army":
		blocks = [_peer_stats, %KpiRow, %CompositionBlock, %SupplyBlock,
			%StatusBlock, %SameCellBlock]
	else:
		blocks = [_versus, %FrontFootnote, %FrontArmiesBlock, %EngagementBlock,
			%FrontGroup.get_node("FrontActions")]
	var visible: Array = []
	for block in blocks:
		if block is Control and (block as Control).visible:
			visible.append(block)
	return visible


static func _hex_area_count(radius: int) -> int:
	var r := clampi(radius, 0, 6)
	return 1 + 3 * r * (r + 1)


func _sync_radius_buttons(radius: int) -> void:
	var clamped := clampi(radius, 1, 6)
	for index in range(_radius_buttons.size()):
		var button := _radius_buttons[index] as Button
		if button != null:
			button.set_pressed_no_signal(index + 1 == clamped)


func _apply_deck_styles() -> void:
	if _command_card != null:
		var card_style := StyleBoxFlat.new()
		card_style.bg_color = Color(0.955, 0.915, 0.825, 0.72)
		card_style.border_color = Color(UITokens.DOSSIER_RULE, 0.55)
		card_style.set_border_width_all(1)
		card_style.set_corner_radius_all(5)
		card_style.content_margin_left = 8
		card_style.content_margin_right = 8
		card_style.content_margin_top = 7
		card_style.content_margin_bottom = 7
		_command_card.add_theme_stylebox_override("panel", card_style)
	if _order_draft != null:
		var draft_style := StyleBoxFlat.new()
		draft_style.bg_color = Color(0.975, 0.935, 0.835, 0.94)
		draft_style.border_color = Color(UITokens.DOSSIER_BRASS, 0.85)
		draft_style.set_border_width_all(1)
		draft_style.border_width_left = 3
		draft_style.set_corner_radius_all(5)
		draft_style.content_margin_left = 10
		draft_style.content_margin_right = 9
		draft_style.content_margin_top = 8
		draft_style.content_margin_bottom = 8
		_order_draft.add_theme_stylebox_override("panel", draft_style)


func _apply_command_button_style(button: BaseButton, primary: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.91, 0.83, 0.67, 0.95) if primary else Color(0.965, 0.93, 0.855, 0.92)
	normal.border_color = Color(UITokens.DOSSIER_BRASS, 0.9) if primary else Color(UITokens.DOSSIER_RULE, 0.65)
	normal.set_border_width_all(1)
	normal.border_width_bottom = 2
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 9
	normal.content_margin_right = 9
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.94, 0.86, 0.70, 1.0) if primary else Color(0.985, 0.955, 0.885, 1.0)
	hover.border_color = UITokens.DOSSIER_BRASS
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.89, 0.78, 0.64, 1.0)
	pressed.border_color = UITokens.DOSSIER_OXBLOOD
	pressed.border_width_bottom = 2
	var focus := hover.duplicate() as StyleBoxFlat
	focus.border_color = UITokens.DOSSIER_BRASS
	focus.set_border_width_all(2)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.91, 0.88, 0.81, 0.55)
	disabled.border_color = Color(UITokens.DOSSIER_RULE, 0.35)
	disabled.border_width_bottom = 1
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	button.add_theme_color_override("font_focus_color", UITokens.DOSSIER_INK)
	button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_hover_pressed_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_disabled_color", Color(UITokens.DOSSIER_INK_MUTED, 0.58))


func _apply_radius_chip_style(button: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.96, 0.925, 0.85, 0.92)
	normal.border_color = Color(UITokens.DOSSIER_RULE, 0.65)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 4
	normal.content_margin_right = 4
	normal.content_margin_top = 3
	normal.content_margin_bottom = 3
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.985, 0.955, 0.885, 1.0)
	hover.border_color = UITokens.DOSSIER_BRASS
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = UITokens.DOSSIER_OXBLOOD
	pressed.border_color = UITokens.DOSSIER_OXBLOOD
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_PAPER)
	button.add_theme_color_override("font_hover_pressed_color", UITokens.DOSSIER_PAPER)
