extends Control

## 触摸端轻量揭示气泡：用于展示桌面端依赖 hover/tooltip 才能看到的禁用原因、指标解释与快捷跳转。

signal action_triggered()

@onready var _backdrop: Control = %Backdrop
@onready var _card: PanelContainer = %Card
@onready var _title: Label = %Title
@onready var _body_scroll: ScrollContainer = get_node_or_null("%BodyScroll") as ScrollContainer
@onready var _body: Label = %Body
@onready var _action: Button = %ActionButton

var _action_callback: Callable = Callable()


func _ready() -> void:
	_backdrop.gui_input.connect(_on_backdrop_input)
	_action.pressed.connect(_on_action_pressed)


func open_near(anchor_rect: Rect2, config: Dictionary) -> void:
	var title_text := String(config.get("title", "")).strip_edges()
	var body_text := String(config.get("body", "")).strip_edges()
	var action_text := String(config.get("action_text", "")).strip_edges()
	if title_text.is_empty() and body_text.is_empty():
		return
	_action_callback = config.get("action", Callable())
	_title.text = title_text
	_title.visible = not title_text.is_empty()
	_body.text = body_text
	_body.visible = not body_text.is_empty()
	_action.text = action_text
	_action.visible = not action_text.is_empty() and _action_callback.is_valid()
	visible = true
	move_to_front()
	if _body_scroll != null:
		_body_scroll.scroll_vertical = 0
	_card.reset_size()
	call_deferred("_place_near", anchor_rect)


func dismiss() -> void:
	visible = false
	_action_callback = Callable()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and visible:
		var stack_script := preload("res://scripts/ui/ui_screen_stack.gd")
		if stack_script.consume_go_back():
			dismiss()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") \
			or (InputMap.has_action(&"player_cancel") \
				and event.is_action_pressed(&"player_cancel")):
		dismiss()
		get_viewport().set_input_as_handled()


func _place_near(anchor_rect: Rect2) -> void:
	if not visible or not is_inside_tree():
		return
	var host_size := size if size.x > 1.0 and size.y > 1.0 else get_viewport_rect().size
	var local_anchor := anchor_rect
	var inv := get_global_transform_with_canvas().affine_inverse()
	local_anchor.position = inv * anchor_rect.position
	var max_w := minf(420.0, maxf(220.0, host_size.x - 24.0))
	var max_body_h := clampf(host_size.y * 0.45, 80.0, 260.0)
	var inner_w := maxf(172.0, max_w - 48.0)
	_body.custom_minimum_size.x = inner_w
	if _body_scroll != null:
		_body_scroll.custom_minimum_size = Vector2(inner_w, 0.0)
	_card.size = Vector2(max_w, 0.0)
	await get_tree().process_frame
	if not visible or not is_inside_tree():
		return
	if _body_scroll != null:
		var body_h := _body.get_combined_minimum_size().y
		_body_scroll.custom_minimum_size.y = minf(body_h + 4.0, max_body_h)
		await get_tree().process_frame
		if not visible or not is_inside_tree():
			return
	var card_size := _card.get_combined_minimum_size()
	card_size.x = clampf(card_size.x, 240.0, max_w)
	card_size.y = minf(card_size.y, maxf(80.0, host_size.y - 24.0))
	_card.size = card_size
	var x := clampf(local_anchor.position.x + (local_anchor.size.x - card_size.x) * 0.5,
		12.0, maxf(12.0, host_size.x - card_size.x - 12.0))
	var y := local_anchor.end.y + 8.0
	if y + card_size.y > host_size.y - 12.0:
		y = clampf(local_anchor.position.y - card_size.y - 8.0,
			12.0, maxf(12.0, host_size.y - card_size.y - 12.0))
	_card.position = Vector2(x, y)


func _on_backdrop_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		dismiss()
		accept_event()


func _on_action_pressed() -> void:
	var cb := _action_callback
	dismiss()
	if cb.is_valid():
		cb.call()
	action_triggered.emit()
