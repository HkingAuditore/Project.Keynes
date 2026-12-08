extends SceneTree
## 国家订单存档段自检：不依赖世界。
## 运行：Godot --headless --script res://tools/verify_state_order_save.gd

const Provider = preload("res://scripts/economy/orders/state_order_save_provider.gd")
const Book = preload("res://scripts/economy/orders/state_order_book.gd")

var _pass := 0
var _fail := 0


class StubPlayer extends Node:
	var service = null
	func state_order_service():
		return service


class StubService extends RefCounted:
	var book: Dictionary = Book.empty_book()
	var day := 3
	func export_save() -> Dictionary:
		return {"schema": 1, "book": Book.to_dict(book), "day": day}
	func import_save(payload: Dictionary) -> Dictionary:
		if int(payload.get("schema", 0)) != 1:
			return {"ok": false, "code": "pkb7_schema"}
		book = Book.from_dict(payload.get("book", {}))["book"]
		day = int(payload.get("day", -1))
		return {"ok": true, "code": "ok"}


func _initialize() -> void:
	print("=== state_order_save verify ===")
	_eq("provider/id", String(Provider.provider_id()), "pkb7")
	_ok("provider/after_pkb6", Provider.RESTORE_AFTER.has("pkb6"))
	var adapter = Provider.new()
	var service := StubService.new()
	Book.place(service.book, 10, &"grain", 1000, 30, 0)
	var p := StubPlayer.new()
	p.service = service
	var written: Dictionary = adapter.write_sections({"player": p})
	var payload: Dictionary = written["sections"]["pkb7"]
	_eq("write/schema", int(payload["schema"]), 1)
	var fresh := StubService.new()
	var p2 := StubPlayer.new()
	p2.service = fresh
	_ok("restore/ok", bool(adapter.restore_sections({"pkb7": payload}, {"player": p2}).get("ok", false)))
	_eq("restore/qty", int(Book.country_order(fresh.book, 1)["qty"]), 1000)
	# 缺模块拒绝、缺段空操作、坏段拒绝。
	_eq("module/missing", String(adapter.restore_sections({"pkb7": payload}, {"player": null}).get("code", "")), "pkb7_module_missing")
	_ok("missing/noop", bool(adapter.restore_sections({}, {"player": p2}).get("ok", false)))
	_eq("bad/decode", String(adapter.restore_sections({"pkb7": "bad"}, {"player": p2}).get("code", "")), "pkb7_decode_failed")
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
