extends SceneTree

## Headless PCKPacker runner invoked by `tools/ota/ota_tool.py build-patch`.
## Usage:
##   godot --headless --path Project/project-keynes --script tools/ota/pack_pck.gd -- \
##     --manifest=<abs_json> --out=<abs_pck>


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var manifest_path := ""
	var out_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--manifest="):
			manifest_path = arg.trim_prefix("--manifest=")
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")

	if manifest_path.is_empty() or out_path.is_empty():
		printerr("[pack_pck] missing --manifest= or --out=")
		quit(2)
		return

	if not FileAccess.file_exists(manifest_path):
		printerr("[pack_pck] manifest not found: %s" % manifest_path)
		quit(2)
		return

	var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not (parsed is Dictionary):
		printerr("[pack_pck] invalid manifest JSON")
		quit(2)
		return

	var entries: Array = parsed.get("files", [])
	if entries.is_empty():
		printerr("[pack_pck] no files to pack")
		quit(3)
		return

	var out_dir := out_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(out_dir):
		DirAccess.make_dir_recursive_absolute(out_dir)

	var packer := PCKPacker.new()
	var err := packer.pck_start(out_path)
	if err != OK:
		printerr("[pack_pck] pck_start failed (err=%d): %s" % [err, out_path])
		quit(4)
		return

	var count := 0
	for item in entries:
		if not (item is Dictionary):
			continue
		var pck_path := String(item.get("pck_path", ""))
		var src_path := String(item.get("src_path", ""))
		if pck_path.is_empty() or src_path.is_empty() or not FileAccess.file_exists(src_path):
			printerr("[pack_pck] invalid entry: %s -> %s" % [pck_path, src_path])
			quit(5)
			return
		var add_err := packer.add_file(pck_path, src_path)
		if add_err != OK:
			printerr("[pack_pck] add_file failed (err=%d): %s" % [add_err, pck_path])
			quit(6)
			return
		count += 1

	var flush_err := packer.flush(true)
	if flush_err != OK:
		printerr("[pack_pck] flush failed (err=%d)" % flush_err)
		quit(7)
		return

	print("[pack_pck] packed %d files -> %s" % [count, out_path])
	quit(0)
