extends RefCounted
## Wires the map's front card and the corps drag preview to the published
## military frame. Commands go through the player controller unchanged.

const FrontPopup := preload("res://scripts/ui/components/military/military_front_popup.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const DragHint := preload("res://scripts/ui/components/military/military_drag_hint.gd")


## The HUD layer keeps the card under modals and the pause menu.
static func _layer(host) -> Control:
	var hud := host.get_node_or_null("UIRoot/HUDLayer") as Control
	return hud if hud != null else host.get_node_or_null("UIRoot") as Control


static func _card(host, make: bool) -> FrontPopup:
	var parent := _layer(host)
	if parent == null:
		return null
	var card := parent.get_node_or_null("MilitaryFrontPopup") as FrontPopup
	if card == null and make:
		card = FrontPopup.new()
		card.name = "MilitaryFrontPopup"
		parent.add_child(card)
		var host_ref: WeakRef = weakref(host)
		card.submit = func(command: StringName, args: Dictionary) -> Dictionary:
			var target = host_ref.get_ref()
			return target._player_controller.request_command(command, args) \
				if target != null and target._player_controller != null else {}
		card.details_requested.connect(func(front_id: int): _details(host_ref.get_ref(), front_id, false))
		card.logistics_requested.connect(func(front_id: int): _details(host_ref.get_ref(), front_id, true))
	return card


## True when the sector under the click is a live line of the player's country.
static func open(host, sector: Dictionary, world: Vector2, project: Callable, prefer_corps: int = 0) -> bool:
	if sector.is_empty() or not host.has_method("_military_view_model") or host.is_peace_window_open():
		return false
	var vm: MilitaryViewModel = host._military_view_model()
	if vm == null or not vm.same_frame(sector):
		return false
	var front := int(sector.get("front_id", 0))
	if FrontPopup.live_line(vm, front).is_empty():
		return false
	var card := _card(host, true)
	if card == null:
		return false
	card.set_meta("edge", int(sector.get("focus_edge", -1)))
	return card.open(vm, front, world, prefer_corps, project)


static func close(host) -> void:
	var card := _card(host, false)
	if card != null:
		card.dismiss()


static func refresh(host) -> void:
	var card := _card(host, false)
	if card != null and card.front != 0:
		card.refresh(host._military_view_model())


static func command_settled(host, id: StringName, result: Dictionary) -> void:
	var card := _card(host, false)
	if card != null and card.front != 0 and not bool(result.get("ok", false)) \
			and id in [&"military.front.set_order", &"military.corps.deploy_batch"]:
		card.rejected(String(result.get("message", "")))


static func _details(host, front_id: int, logistics: bool) -> void:
	if host == null:
		return
	var card := _card(host, false)
	var edge := int(card.get_meta("edge", -1)) if card != null else -1
	close(host)
	if edge >= 0:
		host.open_military_dossier("supply_front" if logistics else "front", edge)


## `sector` is what lies under the pointer; empty when it is not a front.
## Returns false when the dragged corps is not the player's.
static func drag_preview(host, corps: int, sector: Dictionary, from: Vector2, to: Vector2) -> bool:
	var vm: MilitaryViewModel = host._military_view_model()
	var parent := _layer(host)
	if vm == null or parent == null:
		return false
	var row := _corps_row(vm, corps)
	if row.is_empty():
		return false
	var hint := parent.get_node_or_null("MilitaryDragHint") as DragHint
	if hint == null:
		hint = DragHint.new()
		hint.name = "MilitaryDragHint"
		parent.add_child(hint)
	var offer := drop_offer(vm, row, sector)
	var local := parent.get_global_transform_with_canvas().affine_inverse()
	hint.display(local * from, local * to, "%s · %s" % [Read.corps_names(vm.snapshot()).get(corps, "军团"), offer.text],
		offer.ready)
	return true


## What releasing here would do: {ready, front, text}.
static func drop_offer(vm: MilitaryViewModel, row: Dictionary, sector: Dictionary) -> Dictionary:
	var front := int(sector.get("front_id", 0))
	if front <= 0:
		return {"ready": false, "front": 0, "text": "拖到战线上增援"}
	if not vm.same_frame(sector) or FrontPopup.live_line(vm, front).is_empty():
		return {"ready": false, "front": 0, "text": "战线已变化"}
	var name: String = Read.front_names(vm).get(front, "战线")
	if int(row.get("front_id", 0)) == front:
		return {"ready": false, "front": front, "text": "已在%s" % name}
	var quote: Dictionary = row.get("deployments", {}).get(front, {})
	return {"ready": quote.get("status", "") == "ready", "front": front,
		"text": "%s：%s" % [name, FrontPopup.quote_text(quote)]}


static func drag_drop(host, corps: int, sector: Dictionary) -> void:
	drag_cancel(host)
	deploy_selected(host, PackedInt64Array([corps]), sector)


## Validate the entire selection against one publication before sending one command.
static func deploy_selected(host, ids: PackedInt64Array, sector: Dictionary) -> bool:
	if host == null or host._player_controller == null or ids.is_empty():
		return false
	var vm: MilitaryViewModel = host._military_view_model()
	if vm == null:
		return false
	var rows := {}
	for row in vm.snapshot().get("corps", []):
		if not row.get("closing", false):
			rows[int(row.id)] = row
	var offer := {}
	ids.sort()
	for id in ids:
		if not rows.has(id):
			host.show_transient_message("军团已变化，未调动")
			return true
		offer = drop_offer(vm, rows[id], sector)
		if not offer.ready:
			if not sector.is_empty():
				host.show_transient_message("%s · %s" % [Read.corps_names(vm.snapshot()).get(id, "军团"), offer.text])
			return true
	var result: Dictionary = host._player_controller.request_command(&"military.corps.deploy_batch",
		{"corps_ids": ids, "front_id": offer.front})
	var text := "已下令增援 · %s" % offer.text if ids.size() == 1 else "已下令增援 %d 支军团" % ids.size()
	host.show_transient_message(text if result.get("ok", false) else String(result.get("message", "未能下达命令")))
	return true


static func drag_cancel(host) -> void:
	var parent := _layer(host)
	var hint := parent.get_node_or_null("MilitaryDragHint") as DragHint if parent != null else null
	if hint != null:
		hint.visible = false


static func _corps_row(vm: MilitaryViewModel, id: int) -> Dictionary:
	for row in vm.snapshot().get("corps", []):
		if int(row.id) == id and not row.get("closing", false):
			return row
	return {}
