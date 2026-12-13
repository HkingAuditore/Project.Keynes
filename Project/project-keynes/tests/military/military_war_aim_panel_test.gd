extends SceneTree

const AimPanel := preload("res://scripts/ui/components/military/military_war_aim_panel.gd")
const Validation := preload("res://scripts/game/player_command_validation.gd")
var failures := 0
var _selected_war := 0
var _vm
var candidate := {"id": 24, "handle": 24, "slot": 3, "name": "东邻", "can_declare": true}
var frame := {"country": 42, "country_slot": 0, "wars": [], "published_day": 5,
	"known_claims": {3: PackedInt32Array(range(100, 141))}}
var requests: Array = []
var feedback := ""

func _initialize() -> void:
	_run.call_deferred()

func _declare_row(_id: int) -> Dictionary:
	return candidate

func snapshot() -> Dictionary:
	return frame

func cell_name(cell: int) -> String:
	return "格 %d" % cell

func available() -> bool:
	return true

func _request(id: StringName, args: Dictionary) -> Dictionary:
	requests.append([id, args])
	return {"ok": true, "effective_day": 6}

func _flash(message: String, _danger: bool) -> void:
	feedback = message

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("[FAIL] ", label)

func _run() -> void:
	_vm = self
	var panel := AimPanel.new()
	root.add_child(panel)
	panel.refresh(self)
	check(not panel.visible, "no active war")
	panel.declare(candidate)
	panel._cancel.pressed.emit()
	check(not panel.visible and requests.is_empty(), "cancel without submission")
	panel.declare(candidate)
	panel._kind.select(1)
	panel._kind.item_selected.emit(1)
	panel._next.pressed.emit()
	panel._next.pressed.emit()
	check(panel._place.item_count == 1 and panel._place.get_selected_id() == 140, "page IDs")
	frame.known_claims[3] = PackedInt32Array([100, 101])
	panel._confirm.pressed.emit()
	check(requests.is_empty() and not panel.visible, "reject stale territory")
	panel.declare(candidate)
	panel._kind.select(1)
	panel._kind.item_selected.emit(1)
	panel._place.select(1)
	panel._confirm.pressed.emit()
	panel._confirm.pressed.emit()
	check(requests == [[&"military.war.declare", {"aim": 1, "aim_value": 101, "target": 24}]], "one confirmed declaration")
	frame.published_day = 6
	_selected_war = 4
	frame.wars = [{"war_id": 4, "attacker_slot": 0, "defender_slot": 3, "aim": 1, "aim_value": 101,
		"aim_progress_bp": 0, "aim_obsolete": false, "recommended_front": 0}]
	panel.refresh(self)
	check(panel._pending.is_empty() and "已生效" in feedback and "101" in panel._title.text, "published match")
	panel._change.pressed.emit()
	frame.country = 98
	panel._confirm.pressed.emit()
	check(requests.size() == 1 and not panel._editing, "cannot submit another country's draft")
	for args in [{}, {"war_id": 4}, {"war_id": 4, "aim": 1}, {"war_id": 4, "aim": 3, "aim_value": 1},
			{"war_id": -1, "aim": 0}, {"war_id": 4, "aim": true}, {"war_id": 4, "aim": 2, "aim_value": 1}]:
		var result := Validation._validate_command_args(null, null, Callable(), &"military.war.set_objective", args)
		check(not result.ok, "invalid objective %s" % str(args))
	panel.queue_free()
	print("military war aim panel: %d failures" % failures)
	quit(int(failures != 0))
