extends SceneTree
## 国债存档段自检（不依赖世界、不依赖原生扩展）：
##
##   godot --headless --path Project/project-keynes \
##       --script res://tools/verify_bonds_save.gd
##
## 覆盖：导出/导入字段一致、variant 字节往返、老存档缺段、坏版本拒绝、
## 读档后槽位漂移、POD 请求号游标过档。

const Bonds = preload("res://scripts/economy/bonds/country_bonds.gd")
const BondsSave = preload("res://scripts/economy/bonds/bonds_save_provider.gd")
const Book = preload("res://scripts/economy/bonds/bond_book.gd")

var _total := 0
var _fail := 0


class StubPlayer:
	extends Node
	var bonds = null

	func country_bonds():
		return bonds


func _initialize() -> void:
	_test_roundtrip()
	_test_missing_section_is_empty()
	_test_bad_schema_refused()
	_test_missing_module_refused()
	_test_slot_drift()
	_test_panel_builds()
	_test_receipt_reconciliation()
	print("")
	if _fail == 0:
		print("%d / %d 通过" % [_total, _total])
	else:
		print("%d / %d 通过，%d 失败" % [_total - _fail, _total, _fail])
	quit(0 if _fail == 0 else 1)


func _seeded(slot: int, day: int) -> Node:
	var bonds = Bonds.new()
	var book := Book.empty_book()
	var issued: Dictionary = Book.issue(book, slot, 5_000_000, day, 900_000_000)
	_ok("seed/issue", bool(issued.get("ok", false)))
	bonds.restore_book(Book.to_dict(book))
	bonds._slot = slot
	bonds._saved_slot = slot
	bonds._day = day
	bonds._issued_total = 5_000_000
	bonds._sequence = 7
	return bonds


func _test_roundtrip() -> void:
	var source: Node = _seeded(3, 12)
	var adapter = BondsSave.new()
	var player := StubPlayer.new()
	player.bonds = source
	var written: Dictionary = adapter.write_sections({"player": player})
	_ok("write/ok", bool(written.get("ok", false)))
	var section: Dictionary = written["sections"]["pkb5"]
	_eq("write/schema", int(section["schema"]), 1)
	_eq("write/slot", int(section["slot"]), 3)
	_eq("write/day", int(section["day"]), 12)
	_eq("write/sequence", int(section["sequence"]), 7)
	_eq("write/issued_total", int(section["issued_total"]), 5_000_000)

	# 存档容器会把 Dictionary 折成 Variant 字节；这里走一遍同样的往返。
	var decoded = bytes_to_var(var_to_bytes(section))
	_ok("codec/variant_preserves_dictionary", decoded is Dictionary)

	var target := StubPlayer.new()
	var restored: Node = Bonds.new()
	target.bonds = restored
	var applied: Dictionary = adapter.restore_sections({"pkb5": decoded}, {"player": target})
	_ok("restore/ok", bool(applied.get("ok", false)))
	var before: Dictionary = source.export_save()
	var after: Dictionary = restored.export_save()
	_eq("restore/book_identical", JSON.stringify(after["book"]), JSON.stringify(before["book"]))
	_eq("restore/sequence", int(after["sequence"]), 7)
	_eq("restore/day", int(after["day"]), 12)
	_eq("restore/counters", int(after["issued_total"]), 5_000_000)
	var live: Dictionary = Book.from_dict(restored.book_state())["book"]
	_eq("restore/outstanding", Book.outstanding(Book.country(live, 3)), 5_000_000)
	# 读档后的账本必须能继续结算：下一个到期日仍是发行日 + 90。
	_eq("restore/next_due", Book.next_due_day(Book.country(live, 3)), 102)
	source.free()
	restored.free()
	player.free()
	target.free()


func _test_missing_section_is_empty() -> void:
	var adapter = BondsSave.new()
	var player := StubPlayer.new()
	var bonds: Node = Bonds.new()
	player.bonds = bonds
	# 老存档没有 pkb5：恢复是空操作，不报错。
	var applied: Dictionary = adapter.restore_sections({"pkb5": {}}, {"player": player})
	_ok("missing/ok", bool(applied.get("ok", false)))
	_eq("missing/empty_book", bonds.book_state()["countries"].size(), 0)
	# 模块缺席时写段也必须是合法段（保证 manifest 结构稳定）。
	var written: Dictionary = adapter.write_sections({"player": null})
	_ok("missing/write_ok", bool(written.get("ok", false)) and written["sections"].has("pkb5"))
	bonds.free()
	player.free()


func _test_bad_schema_refused() -> void:
	var adapter = BondsSave.new()
	var player := StubPlayer.new()
	var bonds: Node = Bonds.new()
	player.bonds = bonds
	var applied: Dictionary = adapter.restore_sections(
		{"pkb5": {"schema": 99, "book": {}}}, {"player": player})
	_ok("bad_schema/refused", not bool(applied.get("ok", false)))
	_eq("bad_schema/code", String(applied.get("code", "")), "pkb5_schema")
	bonds.free()
	player.free()


func _test_missing_module_refused() -> void:
	var adapter = BondsSave.new()
	var player := StubPlayer.new()
	var applied: Dictionary = adapter.restore_sections(
		{"pkb5": {"schema": 1, "book": {"schema": 1, "countries": {}}}}, {"player": player})
	_ok("no_module/refused", not bool(applied.get("ok", false)))
	_eq("no_module/code", String(applied.get("code", "")), "pkb5_module_missing")
	player.free()


func _test_slot_drift() -> void:
	var bonds: Node = _seeded(3, 12)
	# 读档时账本在 3，绑定后真实槽位变成 5：账本要跟过去，不能丢。
	bonds._saved_slot = 3
	bonds._slot = 5
	bonds._reconcile_slot()
	var saved: Dictionary = bonds.book_state()
	_eq("slot/old_key_gone", saved["countries"].has("3"), false)
	_ok("slot/new_key_present", saved["countries"].has("5"))
	var live: Dictionary = Book.from_dict(saved)["book"]
	_eq("slot/outstanding_moved", Book.outstanding(Book.country(live, 5)), 5_000_000)
	_eq("slot/saved_cleared", int(bonds._saved_slot), 5)
	bonds.free()


## 面板只做构建与一次刷新：headless 下没有真实主题尺寸，但能抓出
## 空引用、缺方法、错字段这类接线错误。
func _test_panel_builds() -> void:
	var bonds: Node = Bonds.new()
	var script = load("res://scripts/economy/bonds/bonds_panel.gd")
	_ok("panel/script", script != null)
	if script == null:
		bonds.free()
		return
	var panel = script.new()
	root.add_child(panel)
	panel.configure_layout()
	panel.bind(bonds)
	_ok("panel/toggle", panel._toggle != null)
	panel._toggle_open()
	_ok("panel/opens", panel._window.visible)
	_eq("panel/empty_list_rows", panel._list.get_child_count(), 1)
	_ok("panel/issue_disabled_when_cold",
		panel._issue_buttons.size() == 2 and panel._issue_buttons[0].disabled)
	_eq("panel/rating_zero_debt", panel._rating.text, "AAA")
	panel.queue_free()
	bonds.free()


## POD 严格对账：台账按终态分类，只有全 Committed 才算 all_settled。
func _test_receipt_reconciliation() -> void:
	var bonds: Node = Bonds.new()
	_ok("recon/empty", bool(bonds.reconciliation().get("all_settled", true)) == false)

	bonds._receipt_ledger[101] = {"code": 3, "amount": 100, "reason": "committed"}
	bonds._receipt_ledger[102] = {"code": 1, "amount": 200, "reason": ""}
	bonds._receipt_ledger[103] = {"code": 5, "amount": 300, "reason": "apply_failed"}
	var r: Dictionary = bonds.reconciliation()
	_eq("recon/total", int(r.get("total", -1)), 3)
	_eq("recon/committed", int(r.get("committed", -1)), 1)
	_eq("recon/pending", int(r.get("pending", -1)), 1)
	_eq("recon/rejected", int(r.get("rejected", -1)), 1)
	_eq("recon/not_all_settled", bool(r.get("all_settled", true)), false)
	_eq("recon/failure_detail", (r.get("failures", []) as Array).size(), 1)

	# 全 Committed 才算干净。
	bonds._receipt_ledger[102]["code"] = 3
	bonds._receipt_ledger[103]["code"] = 3
	var r2: Dictionary = bonds.reconciliation()
	_eq("recon/all_committed", int(r2.get("committed", -1)), 3)
	_eq("recon/all_settled", bool(r2.get("all_settled", false)), true)

	# Accepted(1) 被 Committed(3) 覆盖时，台账只保留终态（模拟轮询覆盖）。
	bonds._receipt_ledger[101]["code"] = 1
	_eq("recon/reaccepted_pending", int(bonds.reconciliation().get("pending", -1)), 1)
	bonds._receipt_ledger[101]["code"] = 3
	_eq("recon/recommitted_clean", bool(bonds.reconciliation().get("all_settled", false)), true)
	bonds.free()


func _eq(label: String, got: Variant, want: Variant) -> void:
	_total += 1
	if got == want:
		return
	_fail += 1
	print("[FAIL] %s: got %s, want %s" % [label, str(got), str(want)])


func _ok(label: String, condition: bool) -> void:
	_total += 1
	if condition:
		return
	_fail += 1
	print("[FAIL] %s" % label)
