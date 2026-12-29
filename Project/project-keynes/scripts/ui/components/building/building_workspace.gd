extends Control
class_name BuildingWorkspace

## 外挂在地块档案上的「建造目录」窗口。
##
## DossierChapterNav 部门索引签、搜索、排序签、分组卡片、纸笺提示。
##
## 页面只读 view model 的输出（CellInspectorViewModel.build_construction_model）：
## 每张卡片对应一个建筑选项，按钮的可用性表达「现在能不能建」，细节走 hover 提示。
## 刷新契约：查询身份（地块 + 部门 + 搜索 + 偏移）不变时只写值，不重建行节点。

signal closed()
signal page_requested(sector: String, search: String, sort: String, offset: int)
signal build_requested(request: Dictionary)
signal macro_build_requested(building_id: String, count: int, building_name: String)
## 折叠卡被展开/收起：由宿主切换视图模型的展开状态并重算本页。
signal fold_action_requested(action: Dictionary)

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const RowScene := preload("res://scenes/ui/building_option_row.tscn")
const HoverCardScene := preload("res://scenes/ui/building_hover_card.tscn")
## 未收到提交回执时的兜底解锁时间。
const PENDING_SECONDS := 1.2
const BUILD_COUNTS = preload("res://scripts/game/player_command_validation.gd").CONSTRUCTION_COUNTS
const SCOPES := [
	"overview",
	"owned",
	"buildable",
	"pending",
	"loss",
	"short_staff",
	"upgradeable",
]
const CARD_WIDTH := 118.0
const NARROW_FILTER_STACK_WIDTH := 560.0
const SEARCH_SHOW_THRESHOLD := 12

@onready var _header_icon: IconBadge = %HeaderIcon
@onready var _title: Label = %Title
@onready var _close_button: Button = %CloseButton
@onready var _sector_nav: DossierChapterNav = %SectorNav
@onready var _sort_buttons: Dictionary = {
	"recommended": %SortRecommended,
	"cost": %SortCost,
	"newest": %SortNewest,
}
@onready var _filter_row: Control = %FilterRow
@onready var _search: LineEdit = %Search
@onready var _count_label: Label = %Count
@onready var _scroll: ScrollContainer = %Scroll
@onready var _groups: VBoxContainer = %Groups
@onready var _rows: GridContainer = %Rows
@onready var _quantity: OptionButton = %BuildCount
@onready var _scope: OptionButton = %Scope
@onready var _empty_note: Control = %EmptyNote
@onready var _empty_label: Label = %EmptyLabel
@onready var _footer: Control = %Footer
@onready var _prev_button: Button = %PrevButton
@onready var _page_label: Label = %PageLabel
@onready var _next_button: Button = %NextButton
@onready var _status_note: Control = %StatusNote
@onready var _status_label: Label = %StatusLabel

var _model: Dictionary = {}
var _identity := ""
var _rows_by_id: Dictionary = {}
var _chapters: Array = []
var _sector_signature := ""
var _pending_ids: Dictionary = {}
var _request_serial := 0
var _unpublished_orders := {}
var query_serial := 0
var build_count := 1
var _feedback := ""
var _hover_card: BuildingHoverCard
var _hovered_row_id := ""
var _macro_mode := false
var _macro_toggle: Button


func _ready() -> void:
	if _rows == null:
		push_error("BuildingWorkspace 必须通过 building_workspace.tscn 实例化。")
		return
	_hover_card = HoverCardScene.instantiate() as BuildingHoverCard
	_hover_card.top_level = true
	add_child(_hover_card)
	_hover_card.z_index = 40
	_hover_card.hide_card()
	IconButton.apply(_close_button, &"action.close", IconButton.SMALL, "关闭")
	_header_icon.set_semantic(&"economy.building", UITokens.DOSSIER_BRASS)
	_close_button.pressed.connect(func() -> void: closed.emit())
	_sector_nav.chapter_selected.connect(_on_sector_selected)
	for sort_id in _sort_buttons.keys():
		(_sort_buttons[sort_id] as Button).pressed.connect(
			_on_sort_selected.bind(String(sort_id)))
	for count in BUILD_COUNTS:
		_quantity.add_item("×%d" % count, count)
	_quantity.item_selected.connect(_on_quantity_selected)
	if TouchUI.is_touch():
		_quantity.custom_minimum_size.y = 44.0
	_install_macro_toggle()
	resized.connect(_sync_narrow_header_layout)
	_sync_narrow_header_layout()
	for label in ["全部", "已建造", "可建造", "在建中", "亏损中", "缺岗/停工", "可升级/已过时"]:
		_scope.add_item(label)
	_scope.item_selected.connect(func(index: int) -> void:
		page_requested.emit(SCOPES[index], _search.text, _current_sort(), 0))
	_groups.resized.connect(_layout_grids)
	_scroll.resized.connect(_layout_grids)
	_scroll.get_v_scroll_bar().visibility_changed.connect(_layout_grids)
	_search.text_submitted.connect(_on_search_submitted)
	_search.text_changed.connect(func(text: String) -> void:
		if text.is_empty() and not String(_model.get("search", "")).is_empty():
			_on_search_submitted(text))
	_prev_button.pressed.connect(_on_prev_pressed)
	_next_button.pressed.connect(_on_next_pressed)
	if _scroll != null and _scroll.get_v_scroll_bar() != null:
		_scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void:
			_on_row_hover_ended())
	if not _model.is_empty():
		_apply_model()


func _on_quantity_selected(index: int) -> void:
	build_count = _quantity.get_item_id(index)
	_on_row_hover_ended()
	_apply_rows(_model.get("items", []), false)
	request_refresh()


func reset_quantity() -> void:
	set_macro_pick_mode(false)
	query_serial += 1
	build_count = 1
	_quantity.select(0)


func record_order(sequence: int, cell: int, id: String, count: int) -> void:
	if sequence <= 0 or _unpublished_orders.has(sequence):
		return
	_unpublished_orders[sequence] = {"cell": cell, "id": id, "count": count}
	if visible and int(_model.get("cell", -1)) == cell:
		_apply_rows(_model.get("items", []), false)
		request_refresh()


func settle_order(sequence: int) -> void:
	_unpublished_orders.erase(sequence)


func needs_order_refresh(model: Dictionary) -> bool:
	if not model.has("order_sequences") or not model.get("available", false):
		return false
	for sequence in model.order_sequences:
		_unpublished_orders.erase(sequence)
	for order in _unpublished_orders.values():
		if order.cell == int(model.get("cell", -1)):
			return true
	return false


func set_model(model: Dictionary) -> void:
	_model = model
	if _rows == null:
		return
	if _apply_model():
		call_deferred("_focus_first_buildable")


## 同一个查询身份重发一次请求（次日结算 / 打开窗口时由外层调用）。
func request_refresh() -> void:
	if not visible or not is_inside_tree() or _model.is_empty():
		return
	var query: Dictionary = _model.get("query", {})
	page_requested.emit(String(query.get("sector", "")),
		String(query.get("search", "")), String(query.get("sort", "recommended")),
		int(query.get("offset", 0)))


func set_feedback(message: String, ok: bool, building_id: String = "") -> void:
	_feedback = "" if ok else message.strip_edges()
	if _pending_ids.has(building_id):
		_release_pending(building_id)
	elif building_id.is_empty() and not ok:
		_clear_pending()
	if not ok and not _feedback.is_empty() and is_inside_tree():
		UIAnimation.reject_shake(_status_note)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"close")
	_apply_status()


func clear() -> void:
	_model = {}
	_identity = ""
	_sector_signature = ""
	_feedback = ""
	_pending_ids.clear()
	_hovered_row_id = ""
	if _hover_card != null:
		_hover_card.hide_card()
	_chapters = []
	if _rows == null:
		return
	_clear_rows()
	_status_note.visible = false
	_empty_note.visible = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not visible and _hover_card != null:
		_on_row_hover_ended()


## 查询身份：地块 + 部门 + 搜索词 + 排序档 + 偏移。身份不变 = 同一张目录页。
static func model_identity(model: Dictionary) -> String:
	return "%d|%s|%s|%s|%d" % [int(model.get("cell", -1)),
		String(model.get("sector", "")), String(model.get("search", "")),
		String(model.get("sort", "")), int(model.get("offset", 0))]


## 返回「是否换了查询身份」（决定要不要重建行节点并恢复焦点）。
func _apply_model() -> bool:
	if _model.is_empty():
		clear()
		return false
	var identity := model_identity(_model)
	var rebuild := identity != _identity
	if rebuild:
		_identity = identity
		_pending_ids.clear()
		_feedback = ""
	_apply_header(_model.get("header", {}))
	var sector := String(_model.get("sector", ""))
	_scope.visible = _model.get("overview", false)
	var scope_idx := SCOPES.find(sector)
	if scope_idx >= 0:
		_scope.select(scope_idx)
	_apply_sectors(_model.get("sectors", []), "overview" if _scope.visible else sector)
	_apply_sorts(_model.get("sorts", []), String(_model.get("sort", "recommended")))
	var items: Array = _model.get("items", [])
	_apply_filters()
	_apply_rows(items, rebuild)
	_apply_paging()
	if rebuild and _scroll != null:
		_scroll.scroll_vertical = 0
	_apply_status()
	return rebuild


func _apply_header(header: Dictionary) -> void:
	_title.text = String(header.get("title", "新建建筑"))
	_title.tooltip_text = String(header.get("subtitle", ""))


func _apply_sectors(sectors: Array, current: String) -> void:
	var signature := PackedStringArray()
	for raw in sectors:
		var sector: Dictionary = raw
		signature.append("%s:%d" % [String(sector.get("id", "")),
			int(sector.get("count", 0))])
	var joined := "|".join(signature)
	if joined != _sector_signature:
		_sector_signature = joined
		_chapters = []
		for raw in sectors:
			var sector: Dictionary = raw
			_chapters.append({
				"id": String(sector.get("id", "")),
				"label": String(sector.get("label", "")),
				"icon": IconBadge.normalize_icon(sector.get("icon", "")),
				"question": String(sector.get("question", "")),
			})
		_sector_nav.set_chapters(_chapters, current)
	else:
		_sector_nav.select(current, false)
	_sector_nav.visible = _chapters.size() > 1


## 排序签：模型给出 id/label/tooltip/selected，这里只写文字与按下态。
func _apply_sorts(sorts: Array, selected: String) -> void:
	for raw in sorts:
		var sort: Dictionary = raw
		var sort_id := String(sort.get("id", ""))
		var button := _sort_buttons.get(sort_id) as Button
		if button == null:
			continue
		button.text = String(sort.get("label", sort_id))
		button.tooltip_text = String(sort.get("tooltip", ""))
		button.set_pressed_no_signal(sort_id == selected)


## 搜索框在总览、条目较多或已在筛选时出现：目录短时保持单屏干净。
func _apply_filters() -> void:
	var total := int(_model.get("total", 0))
	var search := String(_model.get("search", ""))
	var needed := _scope.visible or total > SEARCH_SHOW_THRESHOLD or not search.strip_edges().is_empty()
	_filter_row.visible = needed
	if not needed:
		_count_label.text = ""
		return
	if _search.text != search and not _search.has_focus():
		_search.text = search
	_count_label.text = "%d 项" % total


func _apply_rows(items: Array, rebuild: bool) -> void:
	var quote_stale := int(_model.get("build_count", 1)) != build_count
	for order in _unpublished_orders.values():
		if order.cell == int(_model.get("cell", -1)):
			quote_stale = true
			break
	if rebuild or _rows_by_id.size() != items.size() or not _rows_match(items):
		_build_rows(items)
	for raw in items:
		var item: Dictionary = raw
		var row := _rows_by_id.get(_row_key_of(item)) as BuildingOptionRow
		if row == null:
			continue
		var id := String(item.get("building_id", ""))
		var displayed := item.duplicate()
		displayed["quote_stale"] = quote_stale
		var action: Dictionary = item.get("fold_action", {})
		if action.is_empty() or action.get("single_variant", false):
			for order in _unpublished_orders.values():
				if order.cell == _model.cell and order.id == id:
					displayed["ordered_count"] = int(displayed.get("ordered_count", 0)) + order.count
		else:
			var member_ids: PackedStringArray = item.get("fold_member_ids", PackedStringArray())
			if not member_ids.is_empty():
				for order in _unpublished_orders.values():
					if order.cell == _model.cell and member_ids.has(String(order.id)):
						displayed["ordered_count"] = int(displayed.get("ordered_count", 0)) + order.count
		row.set_row(displayed, _pending_ids.has(id))
		if _row_key_of(item) == _hovered_row_id \
				and _hover_card != null and _hover_card.visible:
			_hover_card.refresh(displayed)
	var empty := items.is_empty()
	# 空态整节不渲染：无真实反馈时不再留无用提示句；model.message 属后果提示，保留。
	var empty_text := _empty_text() if empty else ""
	_empty_note.visible = not empty_text.is_empty()
	_scroll.visible = not empty
	_empty_label.text = empty_text


func _rows_match(items: Array) -> bool:
	for raw in items:
		if not _rows_by_id.has(_row_key_of(raw as Dictionary)):
			return false
	return true


func _build_rows(items: Array) -> void:
	_clear_rows()
	if _hover_card != null:
		_hover_card.hide_card()
	_hovered_row_id = ""
	# 先复制空网格，再填充卡片，避免复制已绑定数据的子树。
	var grids := {}
	for item in items:
		var sector := String(item.get("sector", ""))
		if grids.has(sector):
			continue
		var grid := _rows if grids.is_empty() else _rows.duplicate() as GridContainer
		if _scope.visible:
			_add_section(sector, grid)
		if grid != _rows:
			grid.unique_name_in_owner = false
			_groups.add_child(grid)
		grids[sector] = grid
	for item in items:
		var sector := String(item.get("sector", ""))
		var row := RowScene.instantiate() as BuildingOptionRow
		grids[sector].add_child(row)
		row.demolition_requested.connect(_on_demolition_requested)
		row.build_requested.connect(_on_row_build_requested)
		row.macro_pick_requested.connect(func(bid: StringName, bname: String) -> void:
			macro_build_requested.emit(String(bid), build_count, bname))
		row.set_macro_pick_mode(_macro_mode)
		row.hover_started.connect(_on_row_hover_started)
		row.hover_ended.connect(_on_row_hover_ended)
		row.fold_toggled.connect(_on_row_fold_toggled)
		_rows_by_id[_row_key_of(item)] = row
	_layout_grids()


func _add_section(sector: String, grid: GridContainer) -> void:
	var heading := $SectionHeading.duplicate() as Button
	heading.show()
	var label := sector
	for chapter in _chapters:
		if chapter.id == sector:
			label = chapter.label
			heading.icon = IconCatalog.texture_for_key(chapter.icon)
			break
	heading.text = label
	heading.toggled.connect(func(collapsed: bool) -> void:
		grid.visible = not collapsed
		heading.text = label + ("  +" if collapsed else "")
		_on_row_hover_ended())
	_groups.add_child(heading)
	if grid == _rows:
		_groups.move_child(heading, 0)


func _layout_grids() -> void:
	_sync_narrow_header_layout()
	var width := _scroll.size.x
	if width < CARD_WIDTH:
		return
	var bar := _scroll.get_v_scroll_bar()
	if bar.visible:
		width -= bar.size.x
	width = minf(width, 961.0)
	var minimum := 148.0 if (TouchUI.is_touch() or ViewportProfile.is_portrait(self)) else CARD_WIDTH
	var gap := _rows.get_theme_constant("h_separation")
	var columns := clampi(floori((width + gap) / (minimum + gap)), 1, 6)
	for child in _groups.get_children():
		if child is GridContainer:
			child.columns = columns
			for card in child.get_children():
				card.custom_minimum_size.x = floorf((width + gap) / columns) - gap
				card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _sync_narrow_header_layout() -> void:
	if _filter_row == null:
		return
	var body := get_node_or_null("Margin/Body") as VBoxContainer
	var title_row := get_node_or_null("Margin/Body/TitleRow") as HBoxContainer
	if body == null or title_row == null:
		return
	var narrow := size.x > 1.0 and size.x < NARROW_FILTER_STACK_WIDTH
	if narrow and _filter_row.get_parent() == title_row:
		title_row.remove_child(_filter_row)
		body.add_child(_filter_row)
		body.move_child(_filter_row, title_row.get_index() + 1)
	elif not narrow and _filter_row.get_parent() == body:
		body.remove_child(_filter_row)
		title_row.add_child(_filter_row)
		title_row.move_child(_filter_row, _quantity.get_index())


func _on_row_hover_started(row_data: Dictionary, source: Control) -> void:
	if _hover_card == null or not visible:
		return
	var key := _row_key_of(row_data)
	if TouchUI.is_touch() and _hover_card.visible and _hovered_row_id == key:
		_on_row_hover_ended()
		return
	_hovered_row_id = key
	var beside := TouchUI.is_touch() or get_parent() is PanelContainer
	_hover_card.show_for(row_data, source, self, beside)


## 折叠卡与它的变体可能共用 building_id，所以列表索引用 row_key 优先。
static func _row_key_of(item: Dictionary) -> String:
	var key := String(item.get("row_key", ""))
	return key if not key.is_empty() else String(item.get("building_id", ""))


## 折叠卡的展开/收起交给上层：这里是纯呈现组件，不改视图模型状态。
func _on_row_fold_toggled(action: Dictionary) -> void:
	fold_action_requested.emit(action)


func _on_row_hover_ended() -> void:
	_hovered_row_id = ""
	if _hover_card != null:
		_hover_card.hide_card()


func _empty_text() -> String:
	# 报价读取中的短暂空档由上层自动重试，不把执行器边界暴露成玩家状态。
	if bool(_model.get("data_pending", false)):
		return ""
	return String(_model.get("message", "")).strip_edges()


## 建造目录统一使用 ScrollContainer 纵向滚动浏览全部条目，不再分页截断。
func _apply_paging() -> void:
	_footer.visible = false


func _apply_status() -> void:
	if _status_label == null:
		return
	_status_note.visible = not _feedback.is_empty()
	_status_label.text = _feedback
	_status_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)


func _clear_rows() -> void:
	for child in _groups.get_children():
		if child != _rows:
			_groups.remove_child(child)
			child.queue_free()
	_rows.show()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_rows_by_id.clear()


func _focus_first_buildable() -> void:
	if not visible or _rows == null:
		return
	for raw in _model.get("items", []):
		var item: Dictionary = raw
		if not bool(item.get("eligible", false)):
			continue
		var row := _rows_by_id.get(_row_key_of(item)) as BuildingOptionRow
		if row == null:
			continue
		var button := row.get_node_or_null("%BuildButton") as Button
		if button != null and button.is_visible_in_tree() and not button.disabled:
			button.grab_focus()
			return
		var handle := row.get_node_or_null("%FoldHandle") as Button
		if handle != null and handle.is_visible_in_tree() and not handle.disabled:
			handle.grab_focus()
			return
	var current_sort := _sort_buttons.get(String(_model.get("sort", "recommended"))) as Button
	if current_sort != null and current_sort.is_visible_in_tree():
		current_sort.grab_focus()


func _current_sort() -> String:
	return String(_model.get("sort", "recommended"))


func _on_sector_selected(sector_id: String) -> void:
	if sector_id == String(_model.get("sector", "")):
		return
	page_requested.emit(sector_id, String(_model.get("search", "")),
		_current_sort(), 0)


func _on_sort_selected(sort_id: String) -> void:
	_apply_sorts(_model.get("sorts", []), sort_id)
	if sort_id == _current_sort():
		return
	page_requested.emit(String(_model.get("sector", "")),
		String(_model.get("search", "")), sort_id, 0)


func _on_search_submitted(text: String) -> void:
	page_requested.emit(String(_model.get("sector", "")), text,
		_current_sort(), 0)


func _on_prev_pressed() -> void:
	var offset := maxi(0, int(_model.get("offset", 0)) - int(_model.get("limit", 1)))
	page_requested.emit(String(_model.get("sector", "")),
		String(_model.get("search", "")), _current_sort(), offset)


func _on_next_pressed() -> void:
	var offset := int(_model.get("offset", 0)) + maxi(1, int(_model.get("limit", 1)))
	page_requested.emit(String(_model.get("sector", "")),
		String(_model.get("search", "")), _current_sort(), offset)


func _on_demolition_requested(building_id: StringName, owner: int) -> void:
	if building_id.is_empty():
		return
	var key := String(building_id)
	if int(_model.get("build_count", 1)) != build_count:
		_release_pending(key)
		return
	var military_index := -1
	var can_demolish := false
	var found_military := false
	for raw in _model.get("items", []):
		var item: Dictionary = raw
		if String(item.get("building_id", "")) != key:
			continue
		if item.has("military_index"):
			found_military = true
			military_index = int(item.get("military_index", -1))
			can_demolish = bool(item.get("can_demolish", false))
		break
	if found_military:
		if not can_demolish or military_index < 0:
			_release_pending(key)
			return
		_request_serial += 1
		_pending_ids[key] = _request_serial
		build_requested.emit({"op": "state.demolish", "cell_idx": _model.cell,
			"building_id": building_id, "military_index": military_index, "count": build_count})
		_schedule_release(key)
		return
	if owner < 0:
		return
	_request_serial += 1
	_pending_ids[key] = _request_serial
	build_requested.emit({"op": "construction.demolish", "cell_idx": _model.cell,
		"building_id": building_id, "owner_signature": owner, "count": build_count})
	_schedule_release(key)


func _on_row_build_requested(building_id: StringName) -> void:
	var key := String(building_id)
	if key.is_empty():
		return
	_request_serial += 1
	_pending_ids[key] = _request_serial
	if int(_model.get("build_count", 1)) != build_count:
		_release_pending(key)
		return
	var request := {"building_id": building_id, "cell_idx": int(_model.cell), "count": build_count}
	# 军事部门的条目带原生 dense 序（`state.build` 的 `building` 参数），必须一起
	# 送到守卫层，否则它会被当成经济建筑的稳定 id。
	for raw in _model.get("items", []):
		var item: Dictionary = raw
		if String(item.get("building_id", "")) != key:
			continue
		if item.has("military_index"):
			request["military_index"] = int(item.get("military_index", -1))
			request["op"] = "state.build"
			request["stackable"] = bool(item.get("stackable", false))
		break
	if is_inside_tree():
		var row := _rows_by_id.get(building_id) as Control
		if row != null:
			UIAnimation.stamp_confirm(row)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"confirm")
	build_requested.emit(request)
	_schedule_release(key)


func _schedule_release(key: String) -> void:
	if _pending_ids.has(key) and is_inside_tree():
		var serial := int(_pending_ids[key])
		get_tree().create_timer(PENDING_SECONDS).timeout.connect(func() -> void:
			if _pending_ids.get(key) == serial:
				_release_pending(key), CONNECT_ONE_SHOT)


func _release_pending(building_id: String) -> void:
	_pending_ids.erase(building_id)
	var direct := _rows_by_id.get(building_id) as BuildingOptionRow
	if direct != null:
		direct.set_pending(false)
		return
	for raw in _model.get("items", []):
		var item: Dictionary = raw
		if String(item.get("building_id", "")) == building_id:
			var row := _rows_by_id.get(_row_key_of(item)) as BuildingOptionRow
			if row != null:
				row.set_pending(false)


func _clear_pending() -> void:
	_pending_ids.clear()
	for key in _rows_by_id.keys():
		var row := _rows_by_id[key] as BuildingOptionRow
		if row != null:
			row.set_pending(false)


func _install_macro_toggle() -> void:
	if _quantity == null or _macro_toggle != null:
		return
	var host := _quantity.get_parent()
	if host == null:
		return
	_macro_toggle = Button.new()
	_macro_toggle.name = "MacroBuildToggle"
	_macro_toggle.focus_mode = Control.FOCUS_NONE
	_macro_toggle.custom_minimum_size = Vector2(32.0, 30.0)
	IconButton.apply(_macro_toggle, &"map.construction", IconButton.SMALL,
		"全领土连续建造：开启后点击下方任意建筑，即可在地图高亮可建格并连续点建", true, false)
	if TouchUI.is_touch():
		_macro_toggle.custom_minimum_size = Vector2(44.0, 44.0)
	_macro_toggle.toggled.connect(func(on: bool) -> void:
		set_macro_pick_mode(on))
	host.add_child(_macro_toggle)
	host.move_child(_macro_toggle, _quantity.get_index() + 1)


func set_macro_pick_mode(enabled: bool) -> void:
	_macro_mode = enabled
	if _macro_toggle != null and _macro_toggle.button_pressed != enabled:
		_macro_toggle.set_pressed_no_signal(enabled)
	for key in _rows_by_id.keys():
		var row := _rows_by_id[key] as BuildingOptionRow
		if row != null:
			row.set_macro_pick_mode(enabled)
	if _status_note != null and _status_label != null:
		if enabled:
			_status_label.text = "点选下方任意建筑，在地图上高亮可建地块连续建造。"
			_status_note.visible = true
		elif _feedback.is_empty():
			_status_note.visible = false
