extends SceneTree

## 地图战线小卡与拖军团增援：卡片只转发既有命令；过期帧、到不了的目标和
## 非己方旗子一律不下令；手指滑动仍然平移地图。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/military/military_front_card_map_test.gd
##
## 去掉 --headless 并加 `-- shot=<png>` 输出小卡与拖放提示画面。

const Fixture := preload("res://tests/military/military_ui_fixture.gd")
const FrontPopup := preload("res://scripts/ui/components/military/military_front_popup.gd")
const Routes := preload("res://scripts/ui/game_ui/military_front_routes.gd")
const Drag := preload("res://scripts/game/military_corps_drag.gd")
const FLAG := Vector2(100, 300)
const FRONT := Vector2(700, 300)

var _failures := 0
var _session := Fixture.Session.new()


class Host extends Node:
	var vm: MilitaryViewModel
	var messages: Array = []
	var _player_controller

	func is_peace_window_open() -> bool:
		return false

	func _military_view_model() -> MilitaryViewModel:
		return vm

	func show_transient_message(text: String) -> void:
		messages.append(text)


class Camera extends RefCounted:
	var events: Array = []
	var offset := Vector2.ZERO
	var zoom := 1.0

	func safe_world_to_screen(world: Vector2) -> Vector2:
		return world * zoom + offset

	func safe_screen_to_world(screen: Vector2) -> Vector2:
		return screen

	func handle_player_input(event: InputEvent) -> bool:
		events.append(event)
		return true


class Layers extends RefCounted:
	var strategy_layer := {"selected": 0, "additional": PackedInt64Array()}
	func pick_at_world(world: Vector2) -> Dictionary:
		if world.distance_to(FLAG) < 30.0:
			return {"kind": "corps", "id": 102}
		if world.distance_to(FRONT) < 30.0:
			return {"kind": "front", "edge": 6}
		return {}


class Owner extends RefCounted:
	var _ui_manager: Host
	var _camera := Camera.new()
	var layers := Layers.new()
	var sector := {}
	var taps: Array = []

	func _military_layers():
		return layers

	func military_front_sector(_edge: int) -> Dictionary:
		return sector.duplicate()

	func _on_tile_tapped(world: Vector2) -> void:
		taps.append(world)


func _init() -> void:
	_run.call_deferred()


func _expect(label: String, ok: bool) -> void:
	if not ok:
		_failures += 1
		push_error(label)


func _vm(model: Dictionary = {}) -> MilitaryViewModel:
	var vm := MilitaryViewModel.new()
	vm.configure(Fixture.model(_session) if model.is_empty() else model)
	return vm


func _run() -> void:
	root.size = Vector2i(1280, 720)
	root.theme = preload("res://assets/themes/player_session_theme.tres")
	await _test_card()
	await _test_tracking()
	_test_offers()
	await _test_drag()
	print("military front card: %d failures" % _failures)
	quit(1 if _failures else 0)


func _test_card() -> void:
	var parent := Control.new()
	parent.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(parent)
	var card := FrontPopup.new()
	parent.add_child(card)
	card.submit = _session.request_command
	var vm := _vm()
	_expect("unknown front stays closed", not card.open(vm, 99, FRONT) and not card.visible)
	_expect("live front opens", card.open(vm, 31, FRONT))
	await process_frame
	await process_frame
	_expect("card stays on screen", Rect2(Vector2.ZERO, parent.size).encloses(card.get_rect()))
	var buttons := card.find_children("*", "Button", true, false)
	var offers := buttons.filter(func(b): return b.text.begins_with("增派"))
	_expect("corps on the line is not offered", offers.size() == 2)
	_expect("ready corps first with backend days and rations",
		not offers[0].disabled and "6 天可到" in offers[0].text and "口粮 +18" in offers[0].text)
	_expect("unreachable corps says why and is disabled", offers[1].disabled and "没有可走的路线" in offers[1].text)
	_expect("roster visible, reinforcements collapsed", card._stationed.get_child_count() == 1 and not card._offers.visible)
	card._toggle.button_pressed = true
	await process_frame
	_expect("reinforcements expand", offers[0].is_visible_in_tree())
	await _shot("front_card")
	(card.find_child("Order2", true, false) as Button).pressed.emit()
	_expect("order goes through the existing command", _session.orders.back()
		== [&"military.front.set_order", {"front_id": 31, "order": 2}])
	offers[0].pressed.emit()
	_expect("reinforce uses deploy_batch", _session.orders.back()[0] == &"military.corps.deploy_batch"
		and _session.orders.back()[1].corps_ids == PackedInt64Array([102]))
	_expect("sent corps cannot be sent twice", offers[0].disabled)
	card.rejected("军费不足")
	_expect("rejection re-enables the offer", not offers[0].disabled)
	_expect("no retreat order on offer", card.find_child("Order3", true, false) == null)
	var recall := card.find_child("RecallAll", true, false) as Button
	var before := _session.orders.size()
	recall.pressed.emit()
	_expect("first press only asks", recall.visible and "无人防守" in recall.text and _session.orders.size() == before)
	recall.pressed.emit()
	_expect("second press recalls the corps on the line", _session.orders.slice(before)
		== [[&"military.corps.recall", {"corps_id": 101}]] and not recall.visible)
	var sent := _session.orders.size()
	var ended := Fixture.model(_session)
	ended.military.snapshot.fronts[0].active = false
	_expect("ended front closes the card", not card.refresh(_vm(ended)) and not card.visible)
	_expect("no command from a closed front", _session.orders.size() == sent)
	parent.queue_free()
	await process_frame


func _sector(vm: MilitaryViewModel, front: int) -> Dictionary:
	return {"front_id": front, "published_day": vm.published_day(),
		"published_revision": vm.snapshot().get("published_revision"),
		"publication_id": vm.snapshot().get("publication_id")}


func _test_tracking() -> void:
	var host := Host.new()
	var hud := Control.new()
	hud.name = "UIRoot"
	hud.size = Vector2(1440, 850)
	hud.position = Vector2(16, 20)
	hud.scale = Vector2(0.8, 0.8)
	host.add_child(hud)
	root.add_child(host)
	host.vm = _vm()
	var camera := Camera.new()
	var sector := _sector(host.vm, 31)
	_expect("map route opens", Routes.open(host, sector, FRONT, camera.safe_world_to_screen))
	var card := hud.get_node("MilitaryFrontPopup") as FrontPopup
	await process_frame
	await process_frame
	var dock := card.position
	camera.offset = Vector2(-80, 40)
	await process_frame
	_expect("side panel stays docked while panning", card.position == dock and card.visible)
	camera.offset = Vector2.ZERO
	card.docked = false
	await process_frame
	var start := card.position
	camera.offset = Vector2(-80, 40)
	await process_frame
	_expect("pan follows the map in scaled HUD space", card.position.is_equal_approx(start + Vector2(-100, 50)))
	camera.zoom = 0.8
	await process_frame
	_expect("zoom follows the same world point", card.position.is_equal_approx(start + Vector2(-275, -25)))
	camera.offset.x = -900
	await process_frame
	_expect("offscreen anchor hides card", not card.visible and card.front == 31)
	camera.offset = Vector2.ZERO
	camera.zoom = 1.0
	await process_frame
	_expect("return restores card", card.visible and card.position.is_equal_approx(start))
	camera.offset.x = -900
	await process_frame
	var ended := Fixture.model(_session)
	ended.military.snapshot.fronts[0].active = false
	host.vm = _vm(ended)
	Routes.refresh(host)
	camera.offset = Vector2.ZERO
	await process_frame
	_expect("ended offscreen front stays closed", not card.visible and card.front == 0 and not card.is_processing())
	host.queue_free()
	await process_frame


func _test_offers() -> void:
	var vm := _vm()
	var rows: Array = vm.snapshot().corps
	_expect("ready target accepted", Routes.drop_offer(vm, rows[1], _sector(vm, 31)).ready)
	_expect("no route refused", not Routes.drop_offer(vm, rows[2], _sector(vm, 31)).ready)
	_expect("own front refused", not Routes.drop_offer(vm, rows[0], _sector(vm, 31)).ready)
	_expect("unknown front refused", not Routes.drop_offer(vm, rows[1], _sector(vm, 99)).ready)
	_expect("empty ground refused", not Routes.drop_offer(vm, rows[1], {}).ready)
	var stale := _sector(vm, 31)
	stale.published_day -= 1
	_expect("stale frame refused", not Routes.drop_offer(vm, rows[1], stale).ready)


func _button(pressed: bool, at: Vector2, device := 0, index := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.position = at
	event.device = device
	return event


func _motion(at: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = at
	return event


func _test_drag() -> void:
	var host := Host.new()
	var layer := Control.new()
	layer.name = "UIRoot"
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(layer)
	root.add_child(host)
	host.vm = _vm()
	host._player_controller = _session
	var owner := Owner.new()
	owner._ui_manager = host
	owner.sector = _sector(host.vm, 31)
	var drag := Drag.new()

	_expect("press off a flag is left to the map", not drag.handle(owner, _button(true, Vector2(400, 100))))
	var sent := _session.orders.size()
	_expect("press on a flag is held", drag.handle(owner, _button(true, FLAG)))
	drag.handle(owner, _button(false, FLAG))
	_expect("click without moving still opens the corps", owner.taps.size() == 1 and _session.orders.size() == sent)

	drag.handle(owner, _button(true, FLAG))
	drag.handle(owner, _motion(FRONT))
	var hint := layer.get_node_or_null("MilitaryDragHint")
	_expect("drag previews backend days", hint != null and hint.visible and "6 天可到" in hint.text)
	await process_frame
	await _shot("front_drag")
	drag.handle(owner, _button(false, FRONT))
	_expect("drop deploys the dragged corps", _session.orders.size() == sent + 1
		and _session.orders.back()[1] == {"corps_ids": PackedInt64Array([102]), "front_id": 31})
	_expect("preview closes and the order is confirmed", not hint.visible and "已下令" in host.messages.back())

	sent = _session.orders.size()
	drag.handle(owner, _button(true, FLAG))
	drag.handle(owner, _motion(FRONT))
	_expect("right click cancels the drag", drag.handle(owner, _button(true, FRONT, 0, MOUSE_BUTTON_RIGHT))
		and not drag.active() and not hint.visible and _session.orders.size() == sent)

	owner.sector.published_day -= 1
	drag.handle(owner, _button(true, FLAG))
	drag.handle(owner, _motion(FRONT))
	drag.handle(owner, _button(false, FRONT))
	_expect("drop on a stale frame sends nothing", _session.orders.size() == sent)
	owner.sector = _sector(host.vm, 31)

	var finger := InputEvent.DEVICE_ID_EMULATION
	drag.handle(owner, _button(true, FLAG, finger))
	_expect("a quick swipe pans the map", not drag.handle(owner, _motion(FLAG + Vector2(80, 0)))
		and owner._camera.events.size() == 1 and not drag.active())
	drag.handle(owner, _button(true, FLAG, finger))
	await create_timer(0.45).timeout
	drag.handle(owner, _motion(FRONT))
	_expect("long press drags", drag.active())
	drag.handle(owner, _button(false, FRONT, finger))
	_expect("touch drop deploys", _session.orders.size() == sent + 1)

	owner.layers.strategy_layer.selected = 102
	var single := _button(true, FRONT, 0, MOUSE_BUTTON_RIGHT)
	sent = _session.orders.size()
	_expect("right click sends a single selected corps", drag.handle(owner, single) and _session.orders.size() == sent + 1
		and _session.orders.back()[1] == {"corps_ids": PackedInt64Array([102]), "front_id": 31})
	owner.layers.strategy_layer.selected = 103
	var add := _button(true, FLAG)
	add.shift_pressed = true
	drag.handle(owner, add)
	drag.handle(owner, _button(false, FLAG))
	var right := _button(true, FRONT, 0, MOUSE_BUTTON_RIGHT)
	sent = _session.orders.size()
	_expect("one unreachable member blocks the whole command", drag.handle(owner, right) and _session.orders.size() == sent)
	owner.sector = _sector(host.vm, 32)
	_expect("right click deploys the selected group", drag.handle(owner, right) and _session.orders.size() == sent + 1
		and _session.orders.back()[1] == {"corps_ids": PackedInt64Array([102, 103]), "front_id": 32})
	owner.sector.published_day -= 1
	_expect("stale right click refused", drag.handle(owner, right) and _session.orders.size() == sent + 1)
	owner.sector = _sector(host.vm, 31)
	_session.refuse = "军费不足"
	drag.handle(owner, _button(true, FLAG))
	drag.handle(owner, _motion(FRONT))
	drag.handle(owner, _button(false, FRONT))
	_expect("refusal is shown", host.messages.back() == "军费不足")
	_session.refuse = ""
	host.queue_free()


func _shot(name: String) -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("shot="):
			await create_timer(0.3).timeout
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(argument.trim_prefix("shot=").get_basename() + "_%s.png" % name)
