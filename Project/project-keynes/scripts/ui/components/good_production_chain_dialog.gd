class_name GoodProductionChainDialog
extends Control

## 物资产业链图谱弹窗（全局复用，挂在 UIRoot/ModalLayer）。
## 支持默认聚焦单层 + 点击任意上下游物资节点逐层漫游（带面包屑回退），
## 只展示当前已解锁的产出建筑与物资，
## 并支持从产出建筑卡片直接跳转到营造目录或经济卷宗产业页。

signal closed()
signal building_jump_requested(action: String, type_id: int, stable_id: String, sector_id: String, building_name: String)

const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")

const MAX_HISTORY := 8

@onready var _backdrop_close: Button = %BackdropClose
@onready var _dialog: PanelContainer = %Dialog
@onready var _header_icon: IconBadge = %HeaderIcon
@onready var _title_label: Label = %Title
@onready var _subtitle_label: Label = %Subtitle
@onready var _toggle_locked: Button = %ToggleLockedButton
@onready var _close_button: Button = %CloseButton
@onready var _back_button: Button = %BackButton
@onready var _breadcrumb_scroll: ScrollContainer = %BreadcrumbScroll
@onready var _breadcrumbs: HBoxContainer = %Breadcrumbs
@onready var _scroll: ScrollContainer = %Scroll
@onready var _canvas: GoodChainCanvas = %ChainCanvas

var _vm: GoodProductionChainViewModel = null
var _current_good_id := ""
var _initial_context: Dictionary = {}
var _history: Array[String] = []
var _include_locked := false
var _closing := false


func _ready() -> void:
	visible = false
	if _dialog == null or _canvas == null:
		push_error("GoodProductionChainDialog 必须通过 good_production_chain_dialog.tscn 实例化。")
		return
	IconButton.apply(_close_button, &"action.close", IconButton.SMALL, "关闭")
	IconButton.apply_with_text(_back_button, &"action.back", "返回", IconButton.SMALL, "返回上一查看的物资")
	_close_button.pressed.connect(close_dialog)
	_backdrop_close.pressed.connect(close_dialog)
	_back_button.pressed.connect(_on_back_pressed)
	_toggle_locked.toggled.connect(_on_toggle_locked)
	UIAnimation.bind_tactile_button(_close_button)
	UIAnimation.bind_tactile_button(_back_button)
	UIAnimation.bind_tactile_button(_toggle_locked)

	_canvas.good_selected.connect(_on_good_selected)
	_canvas.building_jump_requested.connect(func(action: String, type_id: int, stable_id: String, sector_id: String, building_name: String) -> void:
		building_jump_requested.emit(action, type_id, stable_id, sector_id, building_name))
	_canvas.show_locked_requested.connect(func() -> void:
		_set_include_locked(true))
	resized.connect(_fit_dialog_size)


func is_open() -> bool:
	return visible and not _closing


func current_good_id() -> String:
	return _current_good_id


func history_ids() -> Array[String]:
	return _history.duplicate()


func include_locked() -> bool:
	return _include_locked


func open_for_good(
		vm: GoodProductionChainViewModel,
		good_id: String,
		good_context: Dictionary = {}
) -> void:
	if _dialog == null:
		_ready()
	_vm = vm
	_closing = false
	_include_locked = false
	_initial_context = good_context.duplicate(true)
	_history.clear()
	_current_good_id = ""
	if _toggle_locked != null:
		_toggle_locked.set_pressed_no_signal(false)

	var was_hidden := not visible
	visible = true
	move_to_front()
	_fit_dialog_size()
	_focus_good(good_id, true)
	if was_hidden and is_inside_tree():
		if UIAnimation.reduced_motion():
			_dialog.modulate = Color.WHITE
		else:
			UIAnimation.fade_slide_in(_dialog, Vector2(0.0, 12.0), UITokens.ANIM_MED)
	call_deferred("_grab_initial_focus")


func close_dialog() -> void:
	if not visible or _closing:
		return
	_closing = true
	var finish := func() -> void:
		visible = false
		if _dialog != null:
			_dialog.visible = true
			_dialog.modulate = Color.WHITE
		_closing = false
		closed.emit()
	if not is_inside_tree() or UIAnimation.reduced_motion():
		finish.call()
		return
	UIAnimation.fade_slide_out(_dialog, Vector2(0.0, 10.0), UITokens.ANIM_FAST)
	var tw = _dialog.get_meta("_ui_active_tween", null)
	if tw is Tween and (tw as Tween).is_valid():
		(tw as Tween).finished.connect(finish, CONNECT_ONE_SHOT)
	else:
		finish.call()


func _focus_good(good_id: String, reset_history: bool = false) -> void:
	var normalized := good_id.strip_edges()
	if normalized.is_empty() or _vm == null:
		return
	_current_good_id = normalized
	if reset_history:
		_history = [normalized]
	else:
		var existing := _history.find(normalized)
		if existing >= 0:
			_history = _history.slice(0, existing + 1)
		else:
			_history.append(normalized)
			if _history.size() > MAX_HISTORY:
				_history = _history.slice(_history.size() - MAX_HISTORY)
	_render_current()
	if _scroll != null:
		_scroll.scroll_horizontal = 0
		_scroll.scroll_vertical = 0


func _set_include_locked(enabled: bool) -> void:
	# 未解锁工艺不进入图谱，开关不再把它们展开。
	if enabled or _include_locked == enabled:
		return
	_include_locked = enabled
	if _toggle_locked != null:
		_toggle_locked.set_pressed_no_signal(enabled)
	_render_current()


func _render_current() -> void:
	if _vm == null or _current_good_id.is_empty():
		return
	var ctx := _initial_context if (_history.size() == 1 and _current_good_id == _history[0]) else {}
	var model := _vm.build_chain_model(_current_good_id, _include_locked, ctx)

	var good_info: Dictionary = model.get("good", {})
	var good_name := String(good_info.get("name", _current_good_id))
	var group_name := String(good_info.get("group", ""))
	_header_icon.set_semantic(StringName(good_info.get("icon", &"metric.goods")), UITokens.DOSSIER_BRASS)
	_title_label.text = "%s · 产业链图谱" % good_name
	var unlocked_n := int(model.get("unlocked_producer_count", 0))
	var parts := PackedStringArray()
	if not group_name.is_empty():
		parts.append(group_name)
	parts.append("当前已解锁产出建筑 %d 座" % unlocked_n)
	_subtitle_label.text = " · ".join(parts)

	if _toggle_locked != null:
		_toggle_locked.visible = false

	_rebuild_breadcrumbs()
	_canvas.set_model(model)


func _rebuild_breadcrumbs() -> void:
	if _breadcrumbs == null:
		return
	for child in _breadcrumbs.get_children():
		_breadcrumbs.remove_child(child)
		child.queue_free()
	if _back_button != null:
		_back_button.visible = _history.size() > 1

	for i in range(_history.size()):
		if i > 0:
			var sep := IconBadgeScene.instantiate() as IconBadge
			sep.custom_minimum_size = Vector2(12.0, 12.0)
			sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sep.set_semantic(&"action.chevron_right", UITokens.DOSSIER_INK_MUTED)
			_breadcrumbs.add_child(sep)
		var gid := _history[i]
		var is_last := i == _history.size() - 1
		if is_last:
			var cur_lbl := UIControlParts.label()
			cur_lbl.theme_type_variation = &"PKDossierSectionTitle"
			cur_lbl.text = _vm.good_display_name(gid) if _vm != null else gid
			_breadcrumbs.add_child(cur_lbl)
		else:
			var btn := UIControlParts.button()
			btn.theme_type_variation = &"PKDossierChip"
			btn.focus_mode = Control.FOCUS_ALL
			btn.custom_minimum_size = Vector2(0.0, 28.0)
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			btn.text = _vm.good_display_name(gid) if _vm != null else gid
			btn.pressed.connect(_focus_good.bind(gid, false))
			UIAnimation.bind_tactile_button(btn)
			_breadcrumbs.add_child(btn)
	call_deferred("_scroll_breadcrumbs_to_end")


func _scroll_breadcrumbs_to_end() -> void:
	if _breadcrumb_scroll == null or not is_inside_tree():
		return
	var hbar := _breadcrumb_scroll.get_h_scroll_bar()
	if hbar != null:
		_breadcrumb_scroll.scroll_horizontal = int(hbar.max_value)


func _on_good_selected(good_id: String) -> void:
	_focus_good(good_id, false)


func _on_back_pressed() -> void:
	if _history.size() <= 1:
		return
	var prev_id := _history[_history.size() - 2]
	_focus_good(prev_id, false)


func _on_toggle_locked(pressed_state: bool) -> void:
	_set_include_locked(pressed_state)


func _grab_initial_focus() -> void:
	if not visible or not is_inside_tree():
		return
	var target := _canvas.first_focusable() if _canvas != null else null
	if target != null and target.is_visible_in_tree() and target.focus_mode != Control.FOCUS_NONE:
		target.grab_focus()
	elif _close_button != null and _close_button.is_visible_in_tree():
		_close_button.grab_focus()


func _fit_dialog_size() -> void:
	if _dialog == null:
		return
	var vp := size
	if vp.x <= 1.0 or vp.y <= 1.0:
		vp = ViewportProfile.safe_size_for(self)
	var portrait := vp.y > vp.x
	var pad_x := 12.0 if portrait else (28.0 if TouchUI.is_phone() else 56.0)
	var pad_y := 20.0 if (portrait or TouchUI.is_short_viewport()) else 56.0
	var max_h := roundf(vp.y * 0.50) if portrait else 660.0
	var w := clampf(vp.x - pad_x * 2.0, minf(vp.x - 16.0, 320.0 if portrait else 620.0), 1060.0)
	var h := clampf(vp.y - pad_y * 2.0, minf(vp.y - 16.0, 320.0 if portrait else 420.0), max_h)
	_dialog.custom_minimum_size = Vector2(w, h)
