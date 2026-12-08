extends SceneTree

## 手动划界的前台路由:点击整理成请求、后台预览驱动界面、确认转发成命令。
## 用假的宿主与控制器验证路由本身;后台规则由 tests/country/country_district_assignment_*_test.gd 覆盖。

const BoundaryRoutes = preload("res://scripts/ui/game_ui/district_boundary_brush_routes.gd")
const PlanningRoutes = preload("res://scripts/ui/game_ui/district_planning_routes.gd")

var _checks := 0
var _failures := 0


class FakeBar extends RefCounted:
	var state: Dictionary = {}
	var dismissed := false

	func show_state(next: Dictionary) -> void:
		state = next
		dismissed = false

	func dismiss() -> void:
		dismissed = true


class FakeLayer extends RefCounted:
	var preview: Dictionary = {}

	func set_planning_preview(next: Dictionary) -> void:
		preview = next


class FakeClock extends RefCounted:
	var day := 5

	func day_index() -> int:
		return day


class FakeController extends RefCounted:
	var legal := PackedInt32Array([10, 11, 12])
	var locked := PackedInt32Array([20])
	var cash := 5 * 10000 * 10000
	var commands: Array = []
	var fail_reason := ""

	func preview_cell_assignment(district_id: int, pending: PackedInt32Array,
			release: PackedInt32Array = PackedInt32Array()) -> Dictionary:
		var accepted := PackedInt32Array()
		var accepted_release := PackedInt32Array()
		var rejected: Array = []
		for c in release:
			if locked.has(c):
				accepted_release.append(c)
			else:
				rejected.append({"cell": c, "op": "release", "reason": "country_admin_district_assignment_noop"})
		for c in pending:
			if legal.has(c):
				accepted.append(c)
			else:
				rejected.append({"cell": c, "op": "assign",
					"reason": "country_admin_district_assignment_not_adjacent"})
		var unit := 10000 * 10000
		var total := unit * (accepted.size() + accepted_release.size())
		return {
			"ok": true, "district_id": district_id,
			"accepted_assign_cells": accepted, "accepted_release_cells": accepted_release,
			"rejected": rejected, "legal_frontier": legal, "locked_cells": locked,
			"locked_district_ids": PackedInt32Array([district_id]),
			"cascade_released_cells": PackedInt32Array(), "stranded_cells": PackedInt32Array(),
			"total_cost": total, "cash": cash, "money_scale": 10000, "affordable": cash >= total,
		}

	func request_command(command: StringName, payload: Dictionary) -> Dictionary:
		commands.append({"command": command, "payload": payload.duplicate(true)})
		if not fail_reason.is_empty():
			return {"ok": false, "reason": fail_reason}
		return {"ok": true}


class FakeHost extends RefCounted:
	var _district_boundary_session: Dictionary = {}
	var _district_boundary_bar = null
	var _district_hover_layer = null
	var _player_controller = null
	var _world_clock = null
	var _cell_hover_card = null
	var _country_panel = null
	var _district_planning_active := false
	var toggled: Array = []

	func _on_district_planning_toggled(active: bool) -> void:
		toggled.append(active)


func _init() -> void:
	_run()
	print("district boundary routes: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("[FAIL] %s" % label)


func _host() -> FakeHost:
	var host := FakeHost.new()
	host._district_boundary_bar = FakeBar.new()
	host._district_hover_layer = FakeLayer.new()
	host._player_controller = FakeController.new()
	host._world_clock = FakeClock.new()
	host._district_boundary_session = BoundaryRoutes.new_session(7)
	return host


func _run() -> void:
	_case_pick_toggle_and_release()
	_case_rejected_pick_is_dropped_with_reason()
	_case_confirm_forwards_ordered_command()
	_case_confirm_failure_keeps_nothing_pending()
	_case_unaffordable_blocks_confirm()
	_case_planning_routes_dispatch()
	_case_inactive_session_ignores_clicks()


func _case_pick_toggle_and_release() -> void:
	var host := _host()
	BoundaryRoutes.begin(host)
	_expect("session starts active", BoundaryRoutes.is_active(host))
	_expect("hover layer shows the legal frontier",
		(host._district_hover_layer.preview.get("newly_covered_cells", PackedInt32Array()) as PackedInt32Array).has(11))
	_expect("locked cells are marked", (host._district_hover_layer.preview.get("locked_cells", PackedInt32Array()) as PackedInt32Array).has(20))
	_expect("click on a legal cell is consumed", BoundaryRoutes.handle_map_cell(host, 10))
	_expect("click order is kept", BoundaryRoutes.handle_map_cell(host, 12) and
		(host._district_boundary_session.pending as PackedInt32Array) == PackedInt32Array([10, 12]))
	_expect("picked cells are drawn as reassigned",
		(host._district_hover_layer.preview.get("reassigned_cells", PackedInt32Array()) as PackedInt32Array) == PackedInt32Array([10, 12]))
	BoundaryRoutes.handle_map_cell(host, 10)
	_expect("clicking a picked cell again takes it back",
		(host._district_boundary_session.pending as PackedInt32Array) == PackedInt32Array([12]))
	BoundaryRoutes.handle_map_cell(host, 20)
	_expect("clicking a locked cell queues a release",
		(host._district_boundary_session.release as PackedInt32Array) == PackedInt32Array([20]))
	_expect("the bar offers the confirmation", bool(host._district_boundary_bar.state.get("can_confirm", false)))
	_expect("the bar states the cost of both changes",
		String(host._district_boundary_bar.state.get("meta", "")).find("划入 1 · 解除 1") >= 0)
	BoundaryRoutes.handle_map_cell(host, 20)
	_expect("clicking the queued release cancels it", (host._district_boundary_session.release as PackedInt32Array).is_empty())


func _case_rejected_pick_is_dropped_with_reason() -> void:
	var host := _host()
	BoundaryRoutes.begin(host)
	BoundaryRoutes.handle_map_cell(host, 99)
	_expect("a pick the backend refuses is not kept", (host._district_boundary_session.pending as PackedInt32Array).is_empty())
	_expect("the reason is shown in plain language",
		String(host._district_boundary_bar.state.get("meta", "")).find("与目标行政区不相邻") >= 0)
	_expect("nothing can be confirmed", not bool(host._district_boundary_bar.state.get("can_confirm", true)))
	_expect("negative cell ids never change the session", BoundaryRoutes.handle_map_cell(host, -1) and
		(host._district_boundary_session.pending as PackedInt32Array).is_empty())


func _case_confirm_forwards_ordered_command() -> void:
	var host := _host()
	BoundaryRoutes.begin(host)
	BoundaryRoutes.handle_map_cell(host, 12)
	BoundaryRoutes.handle_map_cell(host, 11)
	BoundaryRoutes.handle_map_cell(host, 20)
	BoundaryRoutes.confirm(host)
	var controller: FakeController = host._player_controller
	_expect("one command is forwarded", controller.commands.size() == 1)
	var sent: Dictionary = controller.commands[0] if not controller.commands.is_empty() else {}
	_expect("it is the assign command", sent.get("command", &"") == PlayerController.COMMAND_ADMIN_DISTRICT_ASSIGN_CELLS)
	var payload: Dictionary = sent.get("payload", {})
	_expect("target district and click order are preserved",
		int(payload.get("district_id", 0)) == 7 and
		(payload.get("cells", PackedInt32Array()) as PackedInt32Array) == PackedInt32Array([12, 11]))
	_expect("releases travel in the same request",
		(payload.get("release_cells", PackedInt32Array()) as PackedInt32Array) == PackedInt32Array([20]))
	_expect("the list is empty after a successful submit",
		(host._district_boundary_session.pending as PackedInt32Array).is_empty())
	BoundaryRoutes.handle_map_cell(host, 12)
	_expect("a submitted cell cannot be picked again before it takes effect",
		(host._district_boundary_session.pending as PackedInt32Array).is_empty())
	host._world_clock.day = 6
	BoundaryRoutes.handle_map_cell(host, 12)
	_expect("it can be picked again once the day has passed",
		(host._district_boundary_session.pending as PackedInt32Array) == PackedInt32Array([12]))
	# A release only request goes through the clear command.
	var release_only := _host()
	BoundaryRoutes.begin(release_only)
	BoundaryRoutes.handle_map_cell(release_only, 20)
	BoundaryRoutes.confirm(release_only)
	var only: Dictionary = (release_only._player_controller as FakeController).commands[0]
	_expect("a release only change uses the clear command",
		only.command == PlayerController.COMMAND_ADMIN_DISTRICT_CLEAR_CELLS and
		(only.payload.cells as PackedInt32Array) == PackedInt32Array([20]))
	# Confirming with nothing to do forwards nothing.
	var idle := _host()
	BoundaryRoutes.begin(idle)
	BoundaryRoutes.confirm(idle)
	_expect("confirm without changes forwards nothing", (idle._player_controller as FakeController).commands.is_empty())


func _case_confirm_failure_keeps_nothing_pending() -> void:
	var host := _host()
	(host._player_controller as FakeController).fail_reason = "country_command_queue_full"
	BoundaryRoutes.begin(host)
	BoundaryRoutes.handle_map_cell(host, 11)
	BoundaryRoutes.confirm(host)
	_expect("a refused submit is reported", String(host._district_boundary_session.message).find("划界未能提交") >= 0)
	_expect("a refused submit does not mark cells as submitted",
		(host._district_boundary_session.submitted as Dictionary).is_empty())


func _case_unaffordable_blocks_confirm() -> void:
	var host := _host()
	(host._player_controller as FakeController).cash = 10000 * 10000 - 1
	BoundaryRoutes.begin(host)
	BoundaryRoutes.handle_map_cell(host, 11)
	_expect("the bar blocks an unaffordable change", not bool(host._district_boundary_bar.state.get("can_confirm", true)))
	_expect("the bar says why", String(host._district_boundary_bar.state.get("meta", "")).find("国库现金不足") >= 0)


func _case_planning_routes_dispatch() -> void:
	var host := _host()
	host._district_planning_active = true
	# Without an open country panel the planning flag alone is not active.
	_expect("routes only act while the panel is open", not PlanningRoutes.is_active(host))
	BoundaryRoutes.end(host)
	_expect("ending the session clears it", not BoundaryRoutes.is_active(host))
	_expect("ending the session hides the bar", host._district_boundary_bar.dismissed)
	_expect("ending the session clears the map preview", host._district_hover_layer.preview.is_empty())


func _case_inactive_session_ignores_clicks() -> void:
	var host := FakeHost.new()
	_expect("an inactive session does not consume clicks", not BoundaryRoutes.handle_map_cell(host, 3))
	_expect("an inactive session reports inactive", not BoundaryRoutes.is_active(host))
