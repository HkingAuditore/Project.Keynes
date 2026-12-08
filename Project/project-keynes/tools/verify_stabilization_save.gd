extends SceneTree
## 平准仓存档段自检：不依赖世界、不依赖原生扩展。
## 运行：Godot --headless --script res://tools/verify_stabilization_save.gd

const Provider = preload("res://scripts/economy/stabilization/stabilization_save_provider.gd")
const Book = preload("res://scripts/economy/stabilization/stabilization_book.gd")

var _pass := 0
var _fail := 0


class StubPlayer:
	extends Node
	var service = null
	func stabilization_service():
		return service


class StubService:
	extends RefCounted
	var book: Dictionary = Book.empty_book()
	var day := 7
	func export_save() -> Dictionary:
		return {"schema": 1, "book": Book.to_dict(book), "day": day}
	func import_save(payload: Dictionary) -> Dictionary:
		if int(payload.get("schema", 0)) != 1:
			return {"ok": false, "code": "pkb6_schema"}
		book = Book.from_dict(payload.get("book", {}))["book"]
		day = int(payload.get("day", -1))
		return {"ok": true, "code": "ok"}


func _initialize() -> void:
	print("=== stabilization_save verify ===")
	_test_provider_ids()
	_test_roundtrip()
	_test_missing_section_is_noop()
	_test_bad_payload_refused()
	_test_module_missing_refused()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _player(service) -> Dictionary:
	var p := StubPlayer.new()
	p.service = service
	return {"player": p}


func _test_provider_ids() -> void:
	_eq("provider/id", String(Provider.provider_id()), "pkb6")
	_ok("provider/restore_after", Provider.RESTORE_AFTER.has("pkb5"))


func _test_roundtrip() -> void:
	var adapter = Provider.new()
	var service := StubService.new()
	Book.buy(service.book, 3, &"grain", 500, 10, 0)
	var ctx := _player(service)
	var written: Dictionary = adapter.write_sections(ctx)
	var payload: Dictionary = written["sections"]["pkb6"]
	_eq("write/schema", int(payload["schema"]), 1)
	_eq("write/day", int(payload["day"]), 7)
	var fresh := StubService.new()
	var restored: Dictionary = adapter.restore_sections({"pkb6": payload}, _player(fresh))
	_ok("restore/ok", bool(restored.get("ok", false)))
	_eq("restore/held", int(Book.site(fresh.book, 3, &"grain")["held"]), 500)
	_eq("restore/day", int(fresh.day), 7)


func _test_missing_section_is_noop() -> void:
	var adapter = Provider.new()
	var fresh := StubService.new()
	var r: Dictionary = adapter.restore_sections({}, _player(fresh))
	_ok("missing/ok", bool(r.get("ok", false)))
	_eq("missing/book_empty", (fresh.book["sites"] as Dictionary).size(), 0)


func _test_bad_payload_refused() -> void:
	var adapter = Provider.new()
	var r: Dictionary = adapter.restore_sections({"pkb6": "not-a-dict"}, _player(StubService.new()))
	_eq("bad/decode", String(r.get("code", "")), "pkb6_decode_failed")


func _test_module_missing_refused() -> void:
	var adapter = Provider.new()
	var payload := {"schema": 1, "book": Book.to_dict(Book.empty_book()), "day": 1}
	var r: Dictionary = adapter.restore_sections({"pkb6": payload}, {"player": null})
	_eq("module/code", String(r.get("code", "")), "pkb6_module_missing")


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
