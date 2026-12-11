## 自检：验证「暂停菜单 → 内容包」页面能真的渲染出条目、开关与排序都能落盘。
## 只验证接线（页面渲染、开关与排序写设置），不做像素比对。
extends SceneTree

const MenuScene := preload("res://scenes/ui/pause_menu.tscn")
const Settings = preload("res://scripts/mod/mod_settings.gd")

var _fail := 0
var _total := 0
const ROOT := "user://probe_ui_mods"
const FIRST := "acme.sample"
const SECOND := "acme.other"


func _initialize() -> void:
	# autoload 与 root 要在第一帧之后才齐，推迟一帧再跑。
	call_deferred("_run")


func _run() -> void:
	# 自检写到临时设置文件，不碰玩家真实的 mods.cfg。
	Settings.config_path = "user://verify_ui_mods.cfg"
	_rm_rf(ROOT)
	_write_pack(FIRST, "样例包", "res://probe_ui_sample.txt")
	_write_pack(SECOND, "第二个包", "res://probe_ui_other.txt")

	var loader = load("res://scripts/mod/mod_loader.gd")
	var report: Dictionary = loader.load_all([ROOT])
	_ok("两个探针包都挂载", str(report.mounted.size()), "2")

	var host: Node = get_root().get_node_or_null("/root/ModHost")
	_ok("ModHost autoload 在树里", str(host != null), "true")
	if host == null:
		_finish()
		return
	# 换成探针报告，页面就会列这两个包（不依赖玩家真实目录）。
	host.set("_report", report)
	host.set("_mounted", PackedStringArray(report.get("mounted", [])))
	host.set("_settings", {"disabled": [], "order": []})

	var menu: Node = MenuScene.instantiate()
	get_root().add_child(menu)
	menu.call("_show_mods")
	var rows: Node = menu.get("_rows")
	_ok("内容包页有行", str(rows.get_child_count()), "2")
	_ok("行文本含包 id", str(_label_of(rows, FIRST).find(FIRST) >= 0), "true")
	_ok("行文本含已挂载", str(_label_of(rows, FIRST).find("已挂载") >= 0), "true")

	# 一行三个按钮：包状态 + 上移 + 下移。首尾各禁一个方向，避免点了没反应。
	var first_row: Node = rows.get_child(0)
	var last_row: Node = rows.get_child(rows.get_child_count() - 1)
	_ok("每行三个按钮", str(_row_buttons(first_row).size()), "3")
	# 图标解析不到时 apply_to_label 会把文字清空，留下一个 44px 的空白按钮。
	# 这类失败不会报错，只能断言贴图真的挂上去了。
	var art := _row_buttons(first_row)[1].get_node_or_null("Row/Icon/SemanticArtwork") as TextureRect
	_ok("排序按钮有图标", str(art != null and art.texture != null), "true")
	_ok("首行上移禁用", str((_row_buttons(first_row)[1] as Button).disabled), "true")
	_ok("首行下移可用", str((_row_buttons(first_row)[2] as Button).disabled), "false")
	_ok("末行下移禁用", str((_row_buttons(last_row)[2] as Button).disabled), "true")

	menu.call("_toggle_mod", FIRST)
	var cfg := ConfigFile.new()
	_ok("设置落盘", str(cfg.load(Settings.config_path) == OK), "true")
	_ok("关闭项已写入", str(_array(cfg, "disabled").has(FIRST)), "true")
	_ok("重渲染显示已关闭", str(_label_of(menu.get("_rows"), FIRST).find("已关闭") >= 0), "true")

	# 排到第二位：写进 order，顺序只影响彼此没有依赖关系的包。
	menu.call("_move_mod", FIRST, 1)
	cfg = ConfigFile.new()
	cfg.load(Settings.config_path)
	var order := _array(cfg, "order")
	_ok("排序落盘", str(order.size()), "2")
	_ok("首位换人", str(order[0]), SECOND)
	_ok("次位是被移的包", str(order[1]), FIRST)

	menu.queue_free()
	_rm_rf(ROOT)
	_finish()


func _write_pack(pid: String, name: String, inner: String) -> void:
	DirAccess.make_dir_recursive_absolute(ROOT.path_join(pid))
	var manifest := {
		"schema": 1, "id": pid, "name": name, "version": "1.0.0",
		"content_version": 1, "game": {"min": "0.0.1", "max": "9.9.x"},
		"api": 1, "save_impact": "none", "requires": [], "optional": [],
		"load_after": [], "load_before": [], "incompatibilities": [], "files": [],
	}
	var mf := FileAccess.open(ROOT.path_join(pid).path_join("manifest.json"), FileAccess.WRITE)
	mf.store_string(JSON.stringify(manifest))
	mf.close()
	_make_pck(ROOT.path_join(pid).path_join("pack.pck"), inner)


## 行里可能嵌了容器（一行三个按钮），要往下找才能拿到包状态那个 Label。
## 行的先后由装载顺序决定，不保证第一个就是目标包，所以按 id 找。
func _label_of(node: Node, pid: String) -> String:
	for text in _labels(node):
		if str(text).find(pid) >= 0:
			return str(text)
	return ""


func _labels(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Button:
			var label := (child as Button).get_node_or_null("Row/Label") as Label
			if label != null and not label.text.is_empty():
				out.append(label.text)
		if child is Container:
			out.append_array(_labels(child))
	return out


func _row_buttons(row: Node) -> Array:
	var found: Array = []
	for child in row.get_children():
		if child is Button:
			found.append(child)
	return found


func _array(cfg: ConfigFile, key: String) -> Array:
	var raw = cfg.get_value("mods", key, [])
	return Array(raw) if raw != null else []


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
