## 自检：验证「暂停菜单 → 内容包」页面能真的渲染出条目、开关能落盘。
## 只验证接线（页面渲染、开关落盘），不做像素比对。
extends SceneTree

const MenuScene := preload("res://scenes/ui/pause_menu.tscn")
const Settings = preload("res://scripts/mod/mod_settings.gd")

var _fail := 0
var _total := 0
const ROOT := "user://probe_ui_mods"


func _initialize() -> void:
	# autoload 与 root 要在第一帧之后才齐，推迟一帧再跑。
	call_deferred("_run")


func _run() -> void:
	# 自检写到临时设置文件，不碰玩家真实的 mods.cfg。
	Settings.config_path = "user://verify_ui_mods.cfg"
	_rm_rf(ROOT)
	DirAccess.make_dir_recursive_absolute(ROOT.path_join("sample"))
	var manifest := {
		"schema": 1, "id": "acme.sample", "name": "样例包", "version": "1.0.0",
		"content_version": 1, "game": {"min": "0.0.1", "max": "9.9.x"},
		"api": 1, "save_impact": "none", "requires": [], "optional": [],
		"load_after": [], "load_before": [], "incompatibilities": [], "files": [],
	}
	var mf := FileAccess.open(ROOT.path_join("sample/manifest.json"), FileAccess.WRITE)
	mf.store_string(JSON.stringify(manifest))
	mf.close()
	_make_pck(ROOT.path_join("sample/pack.pck"), "res://probe_ui_sample.txt")

	var loader = load("res://scripts/mod/mod_loader.gd")
	var report: Dictionary = loader.load_all([ROOT])
	_ok("探针包挂载", str(report.mounted.has("acme.sample")), "true")

	var host: Node = get_root().get_node_or_null("/root/ModHost")
	_ok("ModHost autoload 在树里", str(host != null), "true")
	if host == null:
		_finish()
		return
	# 换成探针报告，页面就会列这个包（不依赖玩家真实目录）。
	host.set("_report", report)
	host.set("_mounted", PackedStringArray(report.get("mounted", [])))
	host.set("_settings", {"disabled": [], "order": []})

	var menu: Node = MenuScene.instantiate()
	get_root().add_child(menu)
	menu.call("_show_mods")
	var rows: Node = menu.get("_rows")
	_ok("内容包页有行", str(rows.get_child_count() >= 1), "true")
	var label := _first_row_text(rows)
	_ok("行文本含包 id", str(label.find("acme.sample") >= 0), "true")
	_ok("行文本含已挂载", str(label.find("已挂载") >= 0), "true")

	menu.call("_toggle_mod", "acme.sample")
	var cfg := ConfigFile.new()
	_ok("设置落盘", str(cfg.load(Settings.config_path) == OK), "true")
	var disabled: Array = cfg.get_value("mods", "disabled", [])
	_ok("关闭项已写入", str(disabled.has("acme.sample")), "true")
	_ok("重渲染显示已关闭", str(_first_row_text(menu.get("_rows")).find("已关闭") >= 0), "true")

	menu.queue_free()
	_rm_rf(ROOT)
	_finish()


func _first_row_text(rows: Node) -> String:
	if rows.get_child_count() == 0:
		return "<empty>"
	var row := rows.get_child(0)
	var label := row.get_node_or_null("Row/Label") as Label
	return label.text if label != null else "<no label>"


func _make_pck(path: String, inner: String) -> void:
	var tmp := "user://__probe_ui.txt"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string("probe\n")
	f.close()
	var packer := PCKPacker.new()
	packer.pck_start(path, 32)
	packer.add_file(inner, ProjectSettings.globalize_path(tmp))
	packer.flush()
	DirAccess.remove_absolute(tmp)


func _rm_rf(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for sub in da.get_directories():
		_rm_rf(path.path_join(sub))
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])


func _finish() -> void:
	if FileAccess.file_exists(Settings.config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	Settings.config_path = "user://mods.cfg"
	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)
