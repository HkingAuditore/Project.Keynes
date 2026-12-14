extends SceneTree

## Component contract, independent of the workspace's deployment signal wiring.
const Fixture := preload("res://tests/military/military_workspace_screenshot.gd")
const Command := preload("res://scripts/ui/components/military/military_front_command.gd")
const Workspace := preload("res://scenes/ui/military_workspace.tscn")
const LONG_ID := 4294967328
var _failures := 0
var _orders: Array = []


func _init() -> void:
	_run.call_deferred()


func _expect(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		push_error(label)


func _submit(op: StringName, payload: Dictionary) -> Dictionary:
	_orders.append([op, payload])
	return {"ok": true}


func _run() -> void:
	var model: Dictionary = Fixture.session_model(Fixture.FixtureSession.new())
	var snap: Dictionary = model.military.snapshot
	var group: Dictionary = snap.corps[0]
	var other := group.duplicate(true)
	other.id = 102
	other.name = "预备军团"
	other.front_id = 0
	snap.corps.push_front(other)
	var workspace = Workspace.instantiate()
	root.add_child(workspace)
	workspace.set_model(model)
	var command = workspace._front_command
	var page = workspace._corps_page
	var vm = workspace.view_model()
	command.submit = _submit
	_expect(workspace.open_corps(101), "select the second corps")
	_expect(command.begin_deployment(vm, 101, page, workspace.open_front_command), "existing posting goes straight to its command")
	_expect(command._id(command._front) == 31 and command._id(command._corps) == 101 and command._recall.visible, "keep posting and identity")
	_expect("运力不足 0.28" in command._daily.text and "净申请" not in command._summary.text
		and "仓库实发" not in command._summary.text and "就地订单" not in command._summary.text, "one shortage in supply pipeline, no duplicate ledger")
	var ledger: String = Command.supply_text(snap.fronts[0])
	_expect("申请 0.9" in ledger and "仓发 0.5" in ledger and "就地 0.12" in ledger, "full breakdown uses scaled units")
	var filled: Dictionary = snap.fronts[0].duplicate(true)
	filled.supply_flow[0].remaining = 0
	filled.supply_flow[0].reasons = {}
	_expect(Command.supply_text(filled, false).is_empty(), "filled requests leave the command summary empty")
	command.focus(32)
	_expect(not command._recall.visible and command._recall.disabled and command._assign.visible
		and "#31 →" in command._status.text and "#32" in command._status.text and "6 日到齐" in command._estimate.text, "transfer labels both endpoints and quotes destination")
	command._return_home()
	_expect(_orders.is_empty(), "wrong-line recall cannot be submitted even directly")
	command.focus(31)
	command._return_home()
	_expect(_orders == [[&"military.corps.recall", {"corps_id": 101}]], "recall only on current line")
	_orders.clear()
	group.front_id = 0
	workspace.set_model(model)
	workspace.open_corps(101)
	_expect(command.begin_deployment(vm, 101, page, workspace.open_front_command), "multiple destinations")
	_expect(workspace.current_chapter() == "corps" and page._selected == 101, "picker stays on corps page")
	var menu := command._destination_menu as PopupMenu
	_expect(is_instance_valid(menu) and menu.item_count == 2, "one anchored list")
	if is_instance_valid(menu):
		menu.index_pressed.emit(1)
	_expect(workspace.current_chapter() == "war" and command._id(command._front) == 32
		and command._id(command._corps) == 101 and command._estimate.visible and "6 日到齐" in command._estimate.text,
		"explicit second destination keeps the corps and its quote")
	workspace.open_corps(101)
	command.begin_deployment(vm, 101, page, workspace.open_front_command)
	menu = command._destination_menu
	page._select(102)
	if is_instance_valid(menu): menu.index_pressed.emit(1)
	_expect(workspace.current_chapter() == "corps" and page._selected == 102, "changed corps cancels the original choice")
	page._select(101)
	snap.fronts[1].front_id = LONG_ID
	snap.fronts[1].war_id = 9
	var second_war: Dictionary = snap.wars[0].duplicate(true)
	second_war.war_id = 9
	snap.wars.append(second_war)
	snap.front_edge_ids[2] = LONG_ID
	snap.front_edge_wars[2] = 9
	group.deployments[LONG_ID] = group.deployments[32].duplicate()
	workspace.set_model(model)
	command.begin_deployment(vm, 101, page, workspace.open_front_command)
	menu = command._destination_menu
	if is_instance_valid(menu): menu.index_pressed.emit(1)
	_expect(workspace._selected_war == 9 and command._id(command._front) == LONG_ID
		and command._id(command._corps) == 101 and "6 日到齐" in command._estimate.text, "cross-war route keeps full identity and quote")
	workspace.open_corps(101)
	workspace.set_model(model)
	command.begin_deployment(vm, 101, page, workspace.open_front_command)
	menu = command._destination_menu
	_expect(is_instance_valid(menu) and menu.get_item_metadata(1).front_id == LONG_ID, "full-width destination identity")
	snap.fronts[1].war_id = 7
	snap.front_edge_wars[2] = 7
	workspace.set_model(model)
	if is_instance_valid(menu): menu.index_pressed.emit(1)
	_expect(workspace.current_chapter() == "corps", "stale war never redirects")
	snap.fronts[1].active = false
	workspace.set_model(model)
	_expect(command.begin_deployment(vm, 101, page, workspace.open_front_command)
		and workspace.current_chapter() == "war" and command._id(command._front) == 31, "only active line opens directly")
	workspace.open_corps(101)
	snap.fronts[0].active = false
	workspace.set_model(model)
	_expect(not command.begin_deployment(vm, 101, page, workspace.open_front_command)
		and workspace.current_chapter() == "corps", "no eligible destination")
	_expect(_orders.is_empty(), "navigation never places an order")
	workspace.queue_free()
	quit(1 if _failures else 0)
