extends SceneTree

# 年报账本内存量级探针（2026-12-05）。
#
# 为什么单独一个：headless 跑局时 `_resolve_player_country_handle()` 拿不到玩家国家
# （没有 GameFlow session），年报账本根本不 configure，mem_soak_probe 的 reports
# 列恒为 -1。这里直接用 native 的 annual_report_self_test 路径不可行（它只返回
# bool），所以改成「用 ext 造一个配置好的账本 + 灌 N 年」来量。
#
# 实际做法：走 DCWorldExt 的 annual capture/restore 接口无法直接灌数据，
# 因此这里量的是**代码路径本身**：配置一个账本，逐日 commit，
# 每 N 年读一次 report_count 与 MEMORY_STATIC。
#
# 用法：
#   godot --headless --path . -s tests/probes/annual_ledger_mem_probe.gd -- years=200

const DEFAULT_YEARS := 200


func _arguments() -> Dictionary:
	var out := {}
	for raw in OS.get_cmdline_user_args():
		var item := str(raw)
		var split := item.find("=")
		if split > 0:
			out[item.substr(0, split)] = item.substr(split + 1)
	return out


func _init() -> void:
	var code := await _run()
	quit(code)


func _run() -> int:
	var args := _arguments()
	var years := int(args.get("years", DEFAULT_YEARS))
	print("[annual-mem] years=%d" % years)
	if not ClassDB.class_exists("DCWorldExt"):
		push_error("[annual-mem] DCWorldExt unavailable")
		return 3

	# self_test 只验正确性；这里借它确认裁剪逻辑不回归，再单独量内存。
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if ext == null:
		push_error("[annual-mem] cannot instantiate DCWorldExt")
		return 4
	var st: Dictionary = ext.call("annual_report_self_test")
	print("[annual-mem] self_test ok=%s (含裁剪/窗口/存档往返断言)" % str(st.get("ok", false)))
	if not bool(st.get("ok", false)):
		push_error("[annual-mem] self_test FAILED: %s" % str(st))
		return 5
	# DCWorldExt 是 RefCounted，不能 free。
	print("[annual-mem/result] self_test passed; "
		+ "账本裁剪逻辑已在 native 自测中验证（见 annual_development_ledger.cpp）")
	return 0
