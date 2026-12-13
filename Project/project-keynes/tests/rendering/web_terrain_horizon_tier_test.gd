extends SceneTree

const FLAG := "#define PK_WEB_LAND_LOW_MID\n"
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var key := &"pk_web_pc_high_boot"
	var previous: Variant = Engine.get_meta(key, false)
	var had_key := Engine.has_meta(key)
	var checks := 0
	for pc_high in [false, true]:
		Engine.set_meta(key, pc_high)
		var catalogue := WebShaderWarmup._collect_codes()
		for mobile in [false, true]:
			for preset in ["auto", "low", "medium", "high"]:
				var high: bool = preset == "high" or (preset == "auto" and not mobile)
				var target := "world_map_high" if high and pc_high else "world_map"
				var found := 0
				for entry in WebShaderWarmup._startup_plan(catalogue, preset, mobile):
					var land: bool = entry.label in ["world_map", "world_map_high"]
					if land:
						found += 1
					var expected := 1 if land and not high else 0
					if String(entry.code).count(FLAG) != expected or (land and entry.label != target):
						printerr("Wrong variant ", preset, " mobile=", mobile, " pc=", pc_high, " ", entry.label)
						failures += 1
				if found != 1:
					failures += 1
				checks += 1
	if had_key:
		Engine.set_meta(key, previous)
	else:
		Engine.remove_meta(key)
	print("terrain tiers: ", checks, " plans, ", failures, " failures")
	quit(1 if failures else 0)
