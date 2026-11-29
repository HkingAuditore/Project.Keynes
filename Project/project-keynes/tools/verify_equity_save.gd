extends SceneTree
## 凭证存档段自检：不依赖世界。
## 运行：Godot --headless --script res://tools/verify_equity_save.gd

const Provider = preload("res://scripts/economy/equity/equity_save_provider.gd")
const Book = preload("res://scripts/economy/equity/equity_book.gd")

var _pass := 0
var _fail := 0


class StubPlayer extends Node:
	var service = null
	func equity_service():
		return service


class StubService extends RefCounted:
	var book: Dictionary = Book.empty_book()
	var day := 9
	func export_save() -> Dictionary:
		return {"schema": 1, "book": Book.to_dict(book), "day": day}
	func import_save(payload: Dictionary) -> Dictionary:
		if int(payload.get("schema", 0)) != 1:
			return {"ok": false, "code": "pkc1_schema"}
		book = Book.from_dict(payload.get("book", {}))["book"]
		day = int(payload.get("day", -1))
		return {"ok": true, "code": "ok"}


func _initialize() -> void:
	print("=== equity_save verify ===")
	_eq("provider/id", String(Provider.provider_id()), "pkc1")
	_ok("after_pkb7", Provider.RESTORE_AFTER.has("pkb7"))
	var adapter = Provider.new()
	var service := StubService.new()
	Book.register(service.book, "s0", 100, 0)
	Book.subscribe(service.book, "s0", 7, 10)
	var p := StubPlayer.new()
	p.service = service
	var payload: Dictionary = adapter.write_sections({"player": p})["sections"]["pkc1"]
	_eq("schema", int(payload["schema"]), 1)
	var fresh := StubService.new()
	var p2 := StubPlayer.new()
	p2.service = fresh
	_ok("restore", bool(adapter.restore_sections({"pkc1": payload}, {"player": p2}).get("ok", false)))
	_eq("shares", Book.shares_of(fresh.book, "s0", 7), 10)
	_eq("missing_module", String(adapter.restore_sections({"pkc1": payload}, {"player": null}).get("code", "")), "pkc1_module_missing")
	_ok("missing_noop", bool(adapter.restore_sections({}, {"player": p2}).get("ok", false)))
	_eq("bad", String(adapter.restore_sections({"pkc1": "bad"}, {"player": p2}).get("code", "")), "pkc1_decode_failed")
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
