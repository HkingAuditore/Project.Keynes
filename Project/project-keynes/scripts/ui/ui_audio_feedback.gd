extends Node
## GameAudio owns this signal adapter. No per-frame scan or simulation reads.
## Controls may override metadata/ui_sound; "none" opts out of automatic feedback.

const TouchUI := preload("res://scripts/ui/touch_ui.gd")

const SWEEP_WINDOW_MS := 180
const SWEEP_MAX_STREAK := 6
const MANUAL_DEDUP_MS := 25
const HOVER_MOTION_WINDOW_MS := 150

var audio: Node
var _last_hover_ms := 0
var _last_motion_ms := -1000
var _sweep_streak := 0
var _last_hover_target := ""
var _last_itemlist_hover: Dictionary = {}
var _last_tree_hover: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_bind_node)
	_bind_branch(get_tree().root)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_last_motion_ms = Time.get_ticks_msec()


func _bind_branch(node: Node) -> void:
	_bind_node(node)
	for child in node.get_children():
		_bind_branch(child)


func _bind_node(node: Node) -> void:
	if node is BaseButton:
		var button := node as BaseButton
		_connect_once(button.button_down, _on_button_down.bind(button))
		_connect_once(button.button_up, _on_button_up.bind(button))
		_connect_once(button.pressed, _on_button_pressed.bind(button))
		_connect_once(button.mouse_entered, _on_control_hovered.bind(button))
		if button is OptionButton:
			var option := button as OptionButton
			# Selection emits only on user activation, unlike ordinary state synchronization.
			_connect_once(option.item_selected, _on_option_selected.bind(option))
			_bind_popup(option.get_popup(), true)
		elif button is MenuButton:
			_bind_popup((button as MenuButton).get_popup(), false)
	elif node is PopupMenu:
		_bind_popup(node as PopupMenu, node.get_parent() is OptionButton)
	elif node is TabBar:
		var tabs := node as TabBar
		_connect_once(tabs.tab_clicked, _on_tab_clicked.bind(tabs))
		_connect_once(tabs.tab_hovered, _on_tab_hovered.bind(tabs))
	elif node is Slider:
		var slider := node as Slider
		_connect_once(slider.drag_ended, _on_slider_released.bind(slider))
		_connect_once(slider.mouse_entered, _on_control_hovered.bind(slider))
	elif node is ItemList:
		var list := node as ItemList
		_connect_once(list.item_clicked, _on_item_list_clicked.bind(list))
		_connect_once(list.gui_input, _on_item_list_gui_input.bind(list))
		_connect_once(list.mouse_exited, _on_item_list_exited.bind(list))
	elif node is Tree:
		var tree := node as Tree
		_connect_once(tree.item_mouse_selected, _on_tree_clicked.bind(tree))
		_connect_once(tree.button_clicked, _on_tree_button_clicked.bind(tree))
		_connect_once(tree.gui_input, _on_tree_gui_input.bind(tree))
		_connect_once(tree.mouse_exited, _on_tree_exited.bind(tree))
	elif node is Control:
		if node is ScrollBar or node is LineEdit or node is TextEdit or node is RichTextLabel:
			return
		var control := node as Control
		_connect_once(control.mouse_entered, _on_custom_control_hovered.bind(control))
		_connect_once(control.gui_input, _on_custom_control_gui_input.bind(control))


func _bind_popup(popup: PopupMenu, owned_by_option: bool) -> void:
	if popup == null:
		return
	_connect_once(popup.id_focused, _on_popup_focused.bind(popup))
	if not owned_by_option:
		_connect_once(popup.id_pressed, _on_popup_pressed.bind(popup))


func _connect_once(source: Signal, callback: Callable) -> void:
	if not source.is_connected(callback):
		source.connect(callback)


func _enabled(control: Control) -> bool:
	if not is_instance_valid(control) or not control.is_inside_tree() or not control.is_visible_in_tree():
		return false
	if control is BaseButton and (control as BaseButton).disabled:
		return false
	if control is Slider and not (control as Slider).editable:
		return false
	var node: Node = control
	while node != null:
		if StringName(node.get_meta(&"ui_sound", &"")) == &"none":
			return false
		node = node.get_parent()
	return true


func _popup_enabled(popup: PopupMenu) -> bool:
	if not is_instance_valid(popup) or not popup.is_inside_tree():
		return false
	var node: Node = popup
	while node != null:
		if StringName(node.get_meta(&"ui_sound", &"")) == &"none":
			return false
		node = node.get_parent()
	return true


func _is_interactive_custom_control(control: Control) -> bool:
	if control.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return false
	if control.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND:
		return true
	var cue := StringName(control.get_meta(&"ui_sound", &""))
	return cue != &"" and cue != &"none"


func _resolve_semantic_cue(control: Control) -> StringName:
	var cue := StringName(control.get_meta(&"ui_sound", &""))
	if cue != &"":
		return cue
	if control is OptionButton:
		return &"open"
	if control is BaseButton:
		var button := control as BaseButton
		if button is CheckBox or button is CheckButton or button.toggle_mode:
			return &"toggle"
		return &"click"
	if control is TabBar:
		return &"page"
	if control is Slider:
		return &"tick"
	return &"click"


func _play_click_with_intensity(cue: StringName) -> void:
	var volume := 0.90
	var pitch := 1.0
	match cue:
		&"confirm", &"open":
			volume = 1.0
			pitch = 1.0
		&"close", &"page":
			volume = 0.95
			pitch = 1.0
		&"toggle_on":
			volume = 0.92
			pitch = 1.04
		&"toggle_off":
			volume = 0.85
			pitch = 0.96
		&"tick":
			volume = 0.78
			pitch = 1.0
		&"click":
			volume = 0.90
			pitch = 1.0
	audio.play_ui(cue, volume, pitch)


func _emit_hover(semantic: StringName, target_key: String) -> void:
	if audio == null or TouchUI.is_touch():
		return
	if Input.get_mouse_button_mask() != 0:
		return
	var now := Time.get_ticks_msec()
	if now - _last_motion_ms > HOVER_MOTION_WINDOW_MS:
		return
	if target_key == _last_hover_target and now - _last_hover_ms < SWEEP_WINDOW_MS:
		return
	var base_volume := 0.38
	var base_pitch := 1.06
	match semantic:
		&"confirm", &"open", &"close", &"fold":
			base_volume = 0.54
			base_pitch = 0.95
		&"page":
			base_volume = 0.46
			base_pitch = 1.02
		&"tick":
			base_volume = 0.28
			base_pitch = 1.12
	var is_sweep := not _last_hover_target.is_empty() and target_key != _last_hover_target \
		and now - _last_hover_ms <= SWEEP_WINDOW_MS
	var cue := &"hover"
	var volume := base_volume
	var pitch := base_pitch
	if is_sweep:
		_sweep_streak = mini(_sweep_streak + 1, SWEEP_MAX_STREAK)
		cue = &"sweep"
		var t := float(_sweep_streak) / float(SWEEP_MAX_STREAK)
		volume = base_volume * lerpf(0.88, 0.68, t)
		pitch = base_pitch + float(_sweep_streak) * 0.025
	else:
		_sweep_streak = 0
	if audio.play_ui(cue, volume, pitch):
		_last_hover_ms = now
		_last_hover_target = target_key


func _on_control_hovered(control: Control) -> void:
	_emit_control_hover_deferred.call_deferred(weakref(control), false)


func _on_custom_control_hovered(control: Control) -> void:
	_emit_control_hover_deferred.call_deferred(weakref(control), true)


func _emit_control_hover_deferred(reference: WeakRef, require_custom: bool) -> void:
	var control := reference.get_ref() as Control
	if control == null or not _enabled(control):
		return
	if require_custom and not _is_interactive_custom_control(control):
		return
	_emit_hover(_resolve_semantic_cue(control), "ctrl:%d" % control.get_instance_id())


func _on_custom_control_gui_input(event: InputEvent, control: Control) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if not _enabled(control) or not _is_interactive_custom_control(control):
		return
	var manual_ms := int(control.get_meta(&"_ui_audio_manual_ms", -1000))
	if Time.get_ticks_msec() - manual_ms <= MANUAL_DEDUP_MS:
		return
	var cue := _resolve_semantic_cue(control)
	if cue == &"toggle":
		cue = &"click"
	elif cue == &"fold":
		cue = &"open"
	_play_click_with_intensity(cue)


func _on_button_pressed(button: BaseButton) -> void:
	# A pre-existing activation callback may hide the panel before this callback runs.
	if not bool(button.get_meta(&"_ui_audio_armed", false)) and not _enabled(button):
		return
	button.set_meta(&"_ui_audio_armed", false)
	var cue := _resolve_semantic_cue(button)
	if cue == &"toggle":
		cue = &"toggle_on" if button.button_pressed else &"toggle_off"
	elif cue == &"fold":
		cue = &"open" if button.button_pressed else &"close"
	_play_click_with_intensity(cue)


func _on_button_down(button: BaseButton) -> void:
	button.set_meta(&"_ui_audio_armed", _enabled(button))


func _on_button_up(button: BaseButton) -> void:
	_clear_armed.call_deferred(weakref(button))


func _clear_armed(reference: WeakRef) -> void:
	var button = reference.get_ref()
	if button != null:
		button.set_meta(&"_ui_audio_armed", false)


func _on_option_selected(_index: int, button: OptionButton) -> void:
	if _enabled(button):
		_play_click_with_intensity(&"click")


func _on_popup_focused(id: int, popup: PopupMenu) -> void:
	if not _popup_enabled(popup):
		return
	var idx := popup.get_item_index(id)
	if idx >= 0 and (popup.is_item_disabled(idx) or popup.is_item_separator(idx)):
		return
	_emit_hover(&"click", "popup:%d:%d" % [popup.get_instance_id(), id])


func _on_popup_pressed(id: int, popup: PopupMenu) -> void:
	if not _popup_enabled(popup):
		return
	var idx := popup.get_item_index(id)
	if idx >= 0 and (popup.is_item_disabled(idx) or popup.is_item_separator(idx)):
		return
	_play_click_with_intensity(&"click")


func _on_tab_hovered(index: int, tabs: TabBar) -> void:
	if index < 0 or not _enabled(tabs) or tabs.is_tab_disabled(index):
		return
	_emit_hover(&"page", "tab:%d:%d" % [tabs.get_instance_id(), index])


func _on_tab_clicked(index: int, tabs: TabBar) -> void:
	if _enabled(tabs) and not tabs.is_tab_disabled(index):
		_play_click_with_intensity(&"page")


func _on_slider_released(changed: bool, slider: Slider) -> void:
	if changed and slider.editable and _enabled(slider):
		_play_click_with_intensity(&"tick")


func _on_item_list_clicked(index: int, _pos: Vector2, mouse_button_index: int, list: ItemList) -> void:
	if mouse_button_index != MOUSE_BUTTON_LEFT or not _enabled(list):
		return
	if index >= 0 and not list.is_item_disabled(index):
		_play_click_with_intensity(&"click")


func _on_item_list_gui_input(event: InputEvent, list: ItemList) -> void:
	if not (event is InputEventMouseMotion) or not _enabled(list):
		return
	var idx := list.get_item_at_position((event as InputEventMouseMotion).position, true)
	var lid := list.get_instance_id()
	if idx == int(_last_itemlist_hover.get(lid, -1)):
		return
	_last_itemlist_hover[lid] = idx
	if idx >= 0 and not list.is_item_disabled(idx):
		_emit_hover(&"click", "list:%d:%d" % [lid, idx])


func _on_item_list_exited(list: ItemList) -> void:
	_last_itemlist_hover.erase(list.get_instance_id())


func _on_tree_clicked(_pos: Vector2, mouse_button_index: int, tree: Tree) -> void:
	if mouse_button_index == MOUSE_BUTTON_LEFT and _enabled(tree):
		_play_click_with_intensity(&"click")


func _on_tree_button_clicked(_item: TreeItem, _column: int, _id: int, mouse_button_index: int, tree: Tree) -> void:
	if mouse_button_index == MOUSE_BUTTON_LEFT and _enabled(tree):
		_play_click_with_intensity(&"click")


func _on_tree_gui_input(event: InputEvent, tree: Tree) -> void:
	if not (event is InputEventMouseMotion) or not _enabled(tree):
		return
	var item := tree.get_item_at_position((event as InputEventMouseMotion).position)
	var tid := tree.get_instance_id()
	var item_id := item.get_instance_id() if item != null else 0
	if item_id == int(_last_tree_hover.get(tid, 0)):
		return
	_last_tree_hover[tid] = item_id
	if item != null:
		_emit_hover(&"click", "tree:%d:%d" % [tid, item_id])


func _on_tree_exited(tree: Tree) -> void:
	_last_tree_hover.erase(tree.get_instance_id())


## Material/icon semantics supply cues without depending on localized button text.
static func tag_icon(button: BaseButton, semantic: StringName) -> void:
	if button.has_meta(&"ui_sound") or button.toggle_mode:
		return
	var key := String(semantic).get_slice(".", String(semantic).count("."))
	var cues := {"close": &"close", "back": &"close", "confirm": &"confirm",
		"check": &"confirm", "play": &"confirm", "save": &"confirm",
		"settings": &"open", "history": &"open", "chevron_right": &"page"}
	if cues.has(key):
		button.set_meta(&"ui_sound", cues[key])


## Custom paper controls call this only after accepting an intentional gesture.
static func play_for(control: Control, cue: StringName, volume_scale: float = 1.0, pitch_scale: float = 1.0) -> void:
	if control == null or not control.is_inside_tree() or not control.is_visible_in_tree():
		return
	control.set_meta(&"_ui_audio_manual_ms", Time.get_ticks_msec())
	var service := control.get_node_or_null("/root/GameAudio")
	if service != null:
		service.play_ui(cue, volume_scale, pitch_scale)


## Multi-item custom canvas controls call this when the hovered sub-item changes.
static func play_hover(control: Control, semantic: StringName = &"", target_key: StringName = &"") -> void:
	if control == null or not control.is_inside_tree() or not control.is_visible_in_tree():
		return
	var service := control.get_node_or_null("/root/GameAudio")
	if service == null:
		return
	var feedback := service.get_node_or_null("UIFeedback")
	if feedback == null or not feedback._enabled(control):
		return
	var cue: StringName = semantic if semantic != &"" else StringName(feedback._resolve_semantic_cue(control))
	var key := "sub:%d:%s" % [control.get_instance_id(), String(target_key)] \
		if target_key != &"" else "ctrl:%d" % control.get_instance_id()
	feedback._emit_hover(cue, key)


## Map tile click / paint feedback routed through the same GameAudio UI channel.
static func play_tile(node: Node, cue: StringName = &"tile_select",
		volume_scale: float = 0.85, pitch_scale: float = 1.0) -> void:
	if node == null or not node.is_inside_tree():
		return
	var service := node.get_node_or_null("/root/GameAudio")
	if service != null:
		service.play_ui(cue, volume_scale, pitch_scale)
