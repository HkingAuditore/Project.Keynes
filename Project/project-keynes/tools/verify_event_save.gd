extends SceneTree
## 事件/难度存档段自检：不依赖世界。
## 运行：Godot --headless --script res://tools/verify_event_save.gd

const Provider = preload("res://scripts/economy/events/event_save_provider.gd")

var _pass := 0
var _fail := 0


class StubPlayer extends Node:
	var service = null
	func event_service():
		return service


class StubService extends RefCounted:
	var payload: Dictionary = {"schema": 1, "difficulty": "hard",
		"rng_state": 99, "history": [{"id": "drought", "day": 30}]}
	func export_save() -> Dictionary:
		return payload.duplicate(true)
	func import_save(p: Dictionary) -> Dictionary:
		if int(p.get("schema", 0)) != 1:
			return {"ok": false, "code": "pkd1_schema"}
		payload = p.duplicate(true)
		return {"ok": true, "code": "ok"}


func _initialize() -> void:
	print("=== event_save verify ===")
	_eq("provider/id", String(Provider.provider_id()), "pkd1")
	var adapter = Provider.new()
	var p := StubPlayer.new()
	p.service = StubService.new()
	var payload: Dictionary = adapter.write_sections({"player": p})["sections"]["pkd1"]
	_eq("schema", int(payload["schema"]), 1)
	_eq("difficulty", String(payload["difficulty"]), "hard")
	var fresh := StubPlayer.new()
	fresh.service = StubService.new()
	_ok("restore", bool(adapter.restore_sections({"pkd1": payload}, {"player": fresh}).get("ok", false)))
	_eq("missing_module", String(adapter.restore_sections({"pkd1": payload}, {"player": null}).get("code", "")), "pkd1_module_missing")
	_ok("missing_noop", bool(adapter.restore_sections({}, {"player": fresh}).get("ok", false)))
	_eq("bad", String(adapter.restore_sections({"pkd1": "bad"}, {"player": fresh}).get("code", "")), "pkd1_decode_failed")
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
