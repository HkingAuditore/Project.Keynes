extends SceneTree
## 生态存档段自检：不依赖世界。
## 运行：Godot --headless --script res://tools/verify_ecology_save.gd

const Provider = preload("res://scripts/ecology/ecology_save_provider.gd")

var _pass := 0
var _fail := 0


class StubPlayer extends Node:
	var service = null
	func ecology_service():
		return service


class StubService extends RefCounted:
	var data: Dictionary = {"schema": 1, "cells": {"5": {"stock": 3000, "degraded": true}}, "day": 12}
	func export_save() -> Dictionary:
		return data.duplicate(true)
	func import_save(payload: Dictionary) -> Dictionary:
		if int(payload.get("schema", 0)) != 1:
			return {"ok": false, "code": "pke1_schema"}
		data = payload.duplicate(true)
		return {"ok": true, "code": "ok"}


func _initialize() -> void:
	print("=== ecology_save verify ===")
	_eq("provider/id", String(Provider.provider_id()), "pke1")
	var adapter = Provider.new()
	var p := StubPlayer.new()
	p.service = StubService.new()
	var payload: Dictionary = adapter.write_sections({"player": p})["sections"]["pke1"]
	_eq("schema", int(payload["schema"]), 1)
	var fresh := StubPlayer.new()
	fresh.service = StubService.new()
	_ok("restore", bool(adapter.restore_sections({"pke1": payload}, {"player": fresh}).get("ok", false)))
	_eq("missing_module", String(adapter.restore_sections({"pke1": payload}, {"player": null}).get("code", "")), "pke1_module_missing")
	_ok("missing_noop", bool(adapter.restore_sections({}, {"player": fresh}).get("ok", false)))
	_eq("bad", String(adapter.restore_sections({"pke1": "bad"}, {"player": fresh}).get("code", "")), "pke1_decode_failed")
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
