extends SceneTree

## Web export only. Keep the original paths, RGBA data and full mip chains.
## Build-Web resizes only the shared Web set. Standalone runs may target both. The Python
## wrapper owns the backups and verifies restoration after export.

const DIR := "res://assets/textures/loading_prebaked_v1/"
const COUNT := 4
## 由 PK_WEB_DG_STUB_SIZES（逗号分隔）覆盖；这里只是默认值。
const DEFAULT_SIZES := [512, 1024]
const DEFAULT_STUB_SIZE := 256


func _initialize() -> void:
	call_deferred("_run")


func _sizes() -> Array:
	var raw := OS.get_environment("PK_WEB_DG_STUB_SIZES").strip_edges()
	if raw.is_empty():
		return DEFAULT_SIZES
	var out: Array = []
	for part in raw.split(",", false):
		var token := part.strip_edges()
		if token.is_valid_int():
			out.append(token.to_int())
	if out.is_empty():
		printerr("[web-stub] PK_WEB_DG_STUB_SIZES 解析不出尺寸: %s，用默认" % raw)
		return DEFAULT_SIZES
	return out


func _stub_size(size: int) -> int:
	var raw := OS.get_environment("PK_WEB_DG_STUB_SIZE").strip_edges()
	if raw.is_empty():
		raw = OS.get_environment("PK_WEB_TERRAIN_STUB_%d" % size).strip_edges()
	if raw.is_empty():
		return DEFAULT_STUB_SIZE
	if not raw.is_valid_int():
		printerr("[web-stub] PK_WEB_DG_STUB_SIZE 不是整数: %s" % raw)
		return DEFAULT_STUB_SIZE
	return clampi(raw.to_int(), 64, 1024)


func _run() -> void:
	if OS.get_environment("PK_WEB_DG_STUB") != "1":
		print("[web-stub] PK_WEB_DG_STUB!=1，什么都不做")
		quit(0)
		return
	var changed := 0
	for size in _sizes():
		var stub_size := _stub_size(size)
		for i in COUNT:
			var path := "%smaterial_%d_%d.res" % [DIR, size, i]
			if not FileAccess.file_exists(path):
				printerr("[web-stub] missing: ", path)
				quit(1)
				return
			var image := load(path) as Image
			if image == null or image.is_empty():
				printerr("[web-stub] not an Image: ", path)
				quit(1)
				return
			var before := image.get_size()
			# 源图是正方形；按最长边约束更稳（万一哪天换成非正方形）。
			var longest: int = max(before.x, before.y)
			if longest <= stub_size:
				print("[web-stub] already small, skip: ", path, " ", before)
				continue
			var factor := float(stub_size) / float(longest)
			var target := Vector2i(maxi(1, int(round(before.x * factor))),
					maxi(1, int(round(before.y * factor))))
			image.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
			image.generate_mipmaps()
			var err := ResourceSaver.save(image, path)
			if err != OK:
				printerr("[web-stub] save failed (%d): %s" % [err, path])
				quit(1)
				return
			changed += 1
			print("[web-stub] %s : %s -> %s" % [path.get_file(), before, target])
	print("[web-stub] done, %d file(s) resized" % changed)
	quit(0)
