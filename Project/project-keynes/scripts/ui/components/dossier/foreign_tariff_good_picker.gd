extends Button

## 对外税率专用的物资选择器按钮。
## 点击后弹出带搜索、大类药丸筛选与紧凑多列网格的羊皮纸弹窗，替代过长的 OptionButton 下拉条。
## 对外保留 item_count / selected / select() / get_selected_id() / get_item_text() 兼容接口。

signal item_selected(index: int)

const PopupScene := preload("res://scenes/ui/economy_dossier/foreign_tariff_good_picker.tscn")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")

const ALL_CATEGORY := ""
const TRADED_GROUP_ID := "__traded__"

## 全量可选项：[{id: int, stable_id: String, name: String, category_id: String, category_name: String,
##              unlocked: bool, traded: bool, has_tariff: bool}]
var _items: Array[Dictionary] = []
var _category_order: Array[Dictionary] = []
var _selected_index := -1
var _selected_category := ALL_CATEGORY
var _show_locked := false
var _has_unlock_filter := false
var _search_query := ""

var _overlay: CanvasLayer = null
var _backdrop: ColorRect = null
var _paper: PanelContainer = null
var _count_label: Label = null
var _search_input: LineEdit = null
var _show_locked_toggle: CheckBox = null
var _category_bar: HFlowContainer = null
var _scroll: ScrollContainer = null
var _group_list: VBoxContainer = null
var _empty_label: Label = null
var _chip_template: Button = null
var _group_template: VBoxContainer = null
var _item_template: Button = null

var item_count: int:
	get:
		return _items.size()

var selected: int:
	get:
		return _selected_index
	set(value):
		select(value)


func _ready() -> void:
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	clip_text = true
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	expand_icon = false
	_apply_dropdown_arrow()
	pressed.connect(open_picker)
	UIAnimation.bind_tactile_button(self)
	_update_button_text()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_apply_dropdown_arrow()


func _exit_tree() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
		_overlay = null


func _input(event: InputEvent) -> void:
	if not is_picker_open():
		return
	if event.is_action_pressed("ui_cancel"):
		close_picker()
		get_viewport().set_input_as_handled()


func _apply_dropdown_arrow() -> void:
	if has_theme_icon("arrow", "OptionButton"):
		icon = get_theme_icon("arrow", "OptionButton")


## 批量设置物资列表。保留原选中物资 id（若仍存在），否则选中首个当前可用物资。
func set_goods(entries: Array[Dictionary], category_order: Array[Dictionary],
		has_unlock_filter: bool = false) -> void:
	var prev_id := get_selected_id()
	_items = entries
	_category_order = category_order
	_has_unlock_filter = has_unlock_filter
	if _items.is_empty():
		_selected_index = -1
	else:
		var found := _find_index_by_id(prev_id)
		if found >= 0:
			_selected_index = found
		else:
			_selected_index = _first_preferred_index()
	_update_button_text()
	if is_picker_open():
		_rebuild_popup_contents()


## 仅更新「已对当前国家单独定税」标记，不打断当前选择。
func set_tariffed_good_ids(tariffed_ids: Dictionary) -> void:
	for item in _items:
		item["has_tariff"] = tariffed_ids.has(int(item.get("id", -1)))
	if is_picker_open():
		_rebuild_popup_contents()


func clear() -> void:
	_items.clear()
	_selected_index = -1
	_update_button_text()


func add_item(label: String, id: int = -1) -> void:
	var item_id := id if id >= 0 else _items.size()
	_items.append({
		"id": item_id,
		"stable_id": "",
		"name": label,
		"category_id": "consumer",
		"category_name": "其他",
		"unlocked": true,
		"traded": false,
		"has_tariff": false,
	})
	if _selected_index < 0:
		_selected_index = 0
		_update_button_text()


func select(index: int) -> void:
	if index < 0 or index >= _items.size():
		_selected_index = -1
	else:
		_selected_index = index
	_update_button_text()


func select_by_id(good_id: int) -> bool:
	var idx := _find_index_by_id(good_id)
	if idx < 0:
		return false
	select(idx)
	return true


func get_selected_id() -> int:
	if _selected_index < 0 or _selected_index >= _items.size():
		return -1
	return int(_items[_selected_index].get("id", -1))


func get_item_text(index: int) -> String:
	if index < 0 or index >= _items.size():
		return ""
	return String(_items[index].get("name", ""))


func get_item_id(index: int) -> int:
	if index < 0 or index >= _items.size():
		return -1
	return int(_items[index].get("id", -1))


func is_picker_open() -> bool:
	return _overlay != null and is_instance_valid(_overlay) and _overlay.visible


func get_popup_panel() -> PanelContainer:
	return _paper


func open_picker() -> void:
	if _items.is_empty():
		return
	_ensure_popup()
	_search_query = ""
	if _search_input != null:
		_search_input.text = ""
	if _show_locked_toggle != null:
		_show_locked_toggle.visible = _has_unlock_filter and _has_any_locked_item()
		_show_locked_toggle.set_pressed_no_signal(_show_locked)
	_rebuild_popup_contents()
	var rect := _compute_popup_rect()
	_paper.position = Vector2(rect.position)
	_paper.size = Vector2(rect.size)
	_overlay.visible = true
	if _scroll != null:
		_scroll.scroll_vertical = 0
	if _search_input != null and not TouchUI.is_touch():
		_search_input.grab_focus()


func close_picker() -> void:
	if _overlay != null and is_instance_valid(_overlay) and _overlay.visible:
		_overlay.visible = false


func _ensure_popup() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		return
	_overlay = PopupScene.instantiate() as CanvasLayer
	add_child(_overlay)
	_backdrop = _overlay.get_node("%Backdrop") as ColorRect
	_paper = _overlay.get_node("%Paper") as PanelContainer
	_count_label = _overlay.get_node("%CountLabel") as Label
	_search_input = _overlay.get_node("%SearchInput") as LineEdit
	_show_locked_toggle = _overlay.get_node("%ShowLockedToggle") as CheckBox
	_category_bar = _overlay.get_node("%CategoryBar") as HFlowContainer
	_scroll = _overlay.get_node("%Scroll") as ScrollContainer
	_group_list = _overlay.get_node("%GroupList") as VBoxContainer
	_empty_label = _overlay.get_node("%EmptyLabel") as Label
	_chip_template = _overlay.get_node("%ChipTemplate") as Button
	_group_template = _overlay.get_node("%GroupTemplate") as VBoxContainer
	_item_template = _overlay.get_node("%ItemTemplate") as Button
	var close_btn := _overlay.get_node("%CloseButton") as Button
	close_btn.pressed.connect(close_picker)
	_backdrop.gui_input.connect(_on_backdrop_input)
	_search_input.text_changed.connect(_on_search_changed)
	_show_locked_toggle.toggled.connect(_on_show_locked_toggled)
	if TouchUI.is_touch():
		TouchUI.widen_scrollbars(_scroll)


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		close_picker()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		close_picker()
		get_viewport().set_input_as_handled()


func _compute_popup_rect() -> Rect2i:
	return compute_popup_rect_for(get_viewport_rect().size, get_global_rect())


static func compute_popup_rect_for(vp_size: Vector2, btn_rect: Rect2) -> Rect2i:
	if vp_size.x <= 64.0 or vp_size.y <= 64.0:
		vp_size = Vector2(1280.0, 720.0)
	var margin := 12.0
	var is_narrow := vp_size.x < 640.0 or TouchUI.is_phone_portrait(vp_size.y, vp_size.x)
	var popup_w := clampf(vp_size.x - margin * 2.0, 260.0, 440.0) if is_narrow \
		else clampf(430.0, 320.0, vp_size.x - margin * 2.0)
	var max_h := clampf(vp_size.y * (0.58 if is_narrow else 0.62), 260.0, 480.0)
	var popup_h := minf(max_h, vp_size.y - margin * 2.0)
	var pos_x := clampf(btn_rect.position.x, margin, maxf(margin, vp_size.x - popup_w - margin))
	if is_narrow:
		pos_x = clampf((vp_size.x - popup_w) * 0.5, margin, maxf(margin, vp_size.x - popup_w - margin))
	var below_y := btn_rect.end.y + 4.0
	var above_y := btn_rect.position.y - popup_h - 4.0
	var pos_y := below_y
	if below_y + popup_h > vp_size.y - margin:
		if above_y >= margin:
			pos_y = above_y
		else:
			pos_y = clampf((vp_size.y - popup_h) * 0.5, margin, maxf(margin, vp_size.y - popup_h - margin))
	return Rect2i(int(round(pos_x)), int(round(pos_y)), int(round(popup_w)), int(round(popup_h)))


func _on_search_changed(new_text: String) -> void:
	_search_query = new_text.strip_edges().to_lower()
	_rebuild_popup_contents()
	if _scroll != null:
		_scroll.scroll_vertical = 0


func _on_show_locked_toggled(pressed_state: bool) -> void:
	_show_locked = pressed_state
	_rebuild_popup_contents()
	if _scroll != null:
		_scroll.scroll_vertical = 0


func _on_category_pressed(cat_id: String) -> void:
	_selected_category = cat_id
	_rebuild_popup_contents()
	if _scroll != null:
		_scroll.scroll_vertical = 0


func _on_item_chosen(index: int) -> void:
	select(index)
	close_picker()
	item_selected.emit(index)


func _rebuild_popup_contents() -> void:
	if _overlay == null:
		return
	var searching := not _search_query.is_empty()
	var pool_indices: Array[int] = _base_pool_indices(searching)
	var counts_by_cat := {}
	for idx in pool_indices:
		var cat := String(_items[idx].get("category_id", ""))
		counts_by_cat[cat] = int(counts_by_cat.get(cat, 0)) + 1
	if not _selected_category.is_empty() and int(counts_by_cat.get(_selected_category, 0)) == 0:
		_selected_category = ALL_CATEGORY
	_rebuild_category_chips(pool_indices.size(), counts_by_cat)
	var visible_indices: Array[int] = []
	for idx in pool_indices:
		if _selected_category.is_empty() or String(_items[idx].get("category_id", "")) == _selected_category:
			visible_indices.append(idx)
	_rebuild_groups(visible_indices, searching)
	if _count_label != null:
		_count_label.text = "%d / %d 种" % [visible_indices.size(), _items.size()] \
			if visible_indices.size() != _items.size() else "共 %d 种" % _items.size()
	if _empty_label != null:
		_empty_label.visible = visible_indices.is_empty()
	if _scroll != null:
		_scroll.visible = not visible_indices.is_empty()


func _base_pool_indices(searching: bool) -> Array[int]:
	var include_locked := searching or _show_locked or not _has_unlock_filter
	var out: Array[int] = []
	for i in range(_items.size()):
		var item := _items[i]
		if not include_locked and not bool(item.get("unlocked", true)):
			continue
		if searching and not _matches_query(item, _search_query):
			continue
		out.append(i)
	if out.is_empty() and not searching and not include_locked:
		for i in range(_items.size()):
			out.append(i)
	return out


static func _matches_query(item: Dictionary, query: String) -> bool:
	var display_name := String(item.get("name", "")).to_lower()
	if display_name.find(query) >= 0:
		return true
	var stable_id := String(item.get("stable_id", "")).to_lower()
	return stable_id.find(query) >= 0


func _rebuild_category_chips(total_count: int, counts_by_cat: Dictionary) -> void:
	for child in _category_bar.get_children():
		child.queue_free()
	_add_chip(ALL_CATEGORY, "全部 %d" % total_count)
	for cat in _category_order:
		var cid := String(cat.get("id", ""))
		var count := int(counts_by_cat.get(cid, 0))
		if count <= 0:
			continue
		_add_chip(cid, "%s %d" % [String(cat.get("name", cid)), count])


func _add_chip(cat_id: String, label_text: String) -> void:
	var chip := _chip_template.duplicate() as Button
	chip.visible = true
	chip.text = label_text
	chip.set_pressed_no_signal(_selected_category == cat_id)
	chip.pressed.connect(_on_category_pressed.bind(cat_id))
	_category_bar.add_child(chip)


func _rebuild_groups(visible_indices: Array[int], searching: bool) -> void:
	for child in _group_list.get_children():
		child.queue_free()
	var vp_w := get_viewport_rect().size.x
	var cols := 2 if (vp_w > 0.0 and vp_w < 640.0) or TouchUI.is_phone_portrait() else 3
	if _selected_category.is_empty() and not searching:
		var traded_indices: Array[int] = []
		for idx in visible_indices:
			if bool(_items[idx].get("traded", false)):
				traded_indices.append(idx)
		if not traded_indices.is_empty():
			_add_group("当前外贸", traded_indices, cols)
	var by_cat := {}
	for idx in visible_indices:
		var cid := String(_items[idx].get("category_id", ""))
		if not by_cat.has(cid):
			by_cat[cid] = []
		(by_cat[cid] as Array).append(idx)
	var rendered_cats := {}
	for cat in _category_order:
		var cid := String(cat.get("id", ""))
		var members: Array = by_cat.get(cid, [])
		if members.is_empty():
			continue
		rendered_cats[cid] = true
		var header := String(cat.get("name", cid)) if _selected_category.is_empty() else ""
		_add_group(header, members, cols)
	for cid in by_cat:
		if rendered_cats.has(cid):
			continue
		var members: Array = by_cat[cid]
		if members.is_empty():
			continue
		_add_group("其他" if _selected_category.is_empty() else "", members, cols)


func _add_group(title: String, indices: Array, cols: int) -> void:
	var group := _group_template.duplicate() as VBoxContainer
	group.visible = true
	var header := group.get_node("GroupHeader") as Label
	header.visible = not title.is_empty()
	header.text = title
	var grid := group.get_node("GroupGrid") as GridContainer
	grid.columns = cols
	for raw_idx in indices:
		var idx := int(raw_idx)
		var item := _items[idx]
		var btn := _item_template.duplicate() as Button
		btn.visible = true
		var label_text := String(item.get("name", ""))
		var tags: PackedStringArray = PackedStringArray()
		if bool(item.get("has_tariff", false)):
			tags.append("已定税")
		if _has_unlock_filter and not bool(item.get("unlocked", true)):
			tags.append("未解锁")
		if not tags.is_empty():
			btn.text = "%s · %s" % [label_text, "/".join(tags)]
		else:
			btn.text = label_text
		btn.tooltip_text = btn.text
		if idx == _selected_index:
			btn.theme_type_variation = &"PKPrimaryButton"
		else:
			btn.theme_type_variation = &"PKSlipButton"
		btn.pressed.connect(_on_item_chosen.bind(idx))
		grid.add_child(btn)
	_group_list.add_child(group)


func _find_index_by_id(good_id: int) -> int:
	if good_id < 0:
		return -1
	for i in range(_items.size()):
		if int(_items[i].get("id", -1)) == good_id:
			return i
	return -1


func _first_preferred_index() -> int:
	for i in range(_items.size()):
		if bool(_items[i].get("traded", false)):
			return i
	for i in range(_items.size()):
		if bool(_items[i].get("unlocked", true)):
			return i
	return 0 if not _items.is_empty() else -1


func _has_any_locked_item() -> bool:
	for item in _items:
		if not bool(item.get("unlocked", true)):
			return true
	return false


func _update_button_text() -> void:
	if _selected_index >= 0 and _selected_index < _items.size():
		text = String(_items[_selected_index].get("name", ""))
		tooltip_text = "哪种物资：%s（点击搜索或按类别选择）" % text
	else:
		text = "选择物资"
		tooltip_text = "哪种物资"
