class_name CountryAiFacade
extends RefCounted

## Cold-path wrapper around the native foreign-country AI.  Configuration and
## save/restore run at safe boundaries on the main thread; everything else is
## read-only diagnostics.  The AI itself plans inside the Country authority day
## (worker or synchronous slice) and only emits player-equivalent commands.

const GUARDED_MODEL := "res://data/country/guarded_tiny.pkml"
const GUARDED_SHA := "65512c581ed064f441d91a03fad01dd97af47a2400ec95a1961f163840c67b31"
const CountryAiCatalogScript = preload("res://scripts/country/country_ai_catalog.gd")
const StartLocationProfile = preload("res://scripts/game/start_location_profile.gd")

var _world_ext: DCWorldExt = null
var _configured := false
var _last_decision_id := 0
var _configure_result: Dictionary = {}


## `excluded_handles` are the player country handles.  The native runtime stays
## unarmed (never plans) until they are set here or restored from `pkai`.
## `catalog_difficulty` 由世界难度传入（easy/normal/hard/extreme）；留空时退回
## 目录资源字段或环境变量。
func configure(world_ext: DCWorldExt, seed: int, map = null,
		excluded_handles: PackedInt64Array = PackedInt64Array(),
		catalog_resource = null, catalog_difficulty: String = "") -> Dictionary:
	_world_ext = world_ext
	_configured = false
	_last_decision_id = 0
	if _world_ext == null:
		_configure_result = {"ok": false, "reason": "country_ai_api_unavailable"}
		return _configure_result
	var resource = catalog_resource
	if resource == null:
		resource = CountryAiCatalogScript.load_default()
	if resource == null:
		_configure_result = {"ok": false, "reason": "country_ai_catalog_unavailable"}
		return _configure_result
	var compiled: Dictionary = resource.compile_native_catalog(seed, catalog_difficulty)
	if not bool(compiled.get("ok", false)):
		_configure_result = compiled
		return _configure_result
	var catalog: Dictionary = compiled.get("catalog", {})
	var policy := OS.get_environment("PK_AI_POLICY")
	if policy.is_empty() and OS.is_debug_build() and "--country-ai-guarded" in OS.get_cmdline_args():
		policy = "GUARDED"
	if policy.is_empty():
		policy = str(ProjectSettings.get_setting("keynes/country_ai/policy", "RULES"))
	if not policy.is_empty() and policy != "RULES":
		catalog.ai_policy = policy
		var path := OS.get_environment("PK_AI_MODEL")
		if policy == "GUARDED":
			if not OS.is_debug_build():
				return {"ok": false, "reason": "ai_guarded_debug_only"}
			if path.is_empty():
				path = GUARDED_MODEL
			if FileAccess.get_sha256(path) != GUARDED_SHA:
				return {"ok": false, "reason": "ai_guarded_model_mismatch"}
		if path.is_empty():
			path = str(ProjectSettings.get_setting("keynes/country_ai/model", ""))
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > 65536:
			return {"ok": false, "reason": "ai_model_invalid"}
		catalog.ai_model = file.get_buffer(file.get_length())
	if OS.is_debug_build() and DisplayServer.get_name() == "headless" and OS.get_environment("PK_AI_SURVEY") == "1":
		catalog.ai_survey = true
	if DisplayServer.get_name() == "headless" and OS.has_environment("PK_AI_BRANCH_DAY"):
		catalog.ai_branch_day = int(OS.get_environment("PK_AI_BRANCH_DAY"))
		catalog.ai_branch_slot = int(OS.get_environment("PK_AI_BRANCH_SLOT"))
		catalog.ai_branch_action = int(OS.get_environment("PK_AI_BRANCH_ACTION"))
	var result: Dictionary = _world_ext.configure_country_ai(catalog)
	if not bool(result.get("ok", false)):
		_configure_result = {"ok": false, "reason": String(result.get("code", "country_ai_configure_failed"))}
		return _configure_result
	if map != null and map.has_method("neighbor_indices_packed"):
		_world_ext.set_country_ai_topology(map.neighbor_indices_packed(),
				colonization_cell_values(map))
	if not excluded_handles.is_empty():
		_world_ext.set_country_ai_excluded_handles(excluded_handles)
	if policy == "GUARDED":
		print("[country_ai] policy=GUARDED mode=%s model=Tiny sha256=%s scope=reserve_tax_100bp" % [result.mode, GUARDED_SHA.left(8)])
	_configured = true
	_configure_result = result
	return result


## Q16 habitability per cell; negative cells are never colonization targets.
## Capture once at generation. On load PKAI replaces these provisional values
## with the saved Q16 map; climate inputs may have changed since generation.
static func colonization_cell_values(map) -> PackedInt32Array:
	var values := PackedInt32Array()
	var count := int(map.is_water_arr.size())
	if count <= 0 or map.base_terrain_arr.size() != count or map.elevation_arr.size() != count \
			or map.base_moisture_arr.size() != count or map.temp_baseline_year_arr.size() != count:
		return values
	values.resize(count)
	for i in count:
		if map.is_water_arr[i] != 0 or not TerrainType.is_passable_land(int(map.base_terrain_arr[i])):
			values[i] = -65536
			continue
		var elevation := float(map.elevation_arr[i])
		var height := clampf(elevation, 0.0, 1.0)
		var temperature := clampf(float(map.temp_baseline_year_arr[i]) - height * 0.40
				- smoothstep(0.45, 1.0, height) * 0.22, 0.0, 1.0)
		var moisture := float(map.base_moisture_arr[i])
		if temperature < StartLocationProfile.TEMPERATURE_MIN \
				or temperature > StartLocationProfile.TEMPERATURE_MAX \
				or moisture < StartLocationProfile.MOISTURE_MIN \
				or moisture > StartLocationProfile.MOISTURE_MAX \
				or elevation < StartLocationProfile.ELEVATION_MIN \
				or elevation > StartLocationProfile.ELEVATION_MAX:
			values[i] = -32768
			continue
		var score := (1.0 - absf(temperature - 0.55) / 0.55) * 0.40 \
				+ (1.0 - absf(moisture - 0.60) / 0.60) * 0.35 \
				+ (1.0 - absf(elevation - 0.35) / 0.65) * 0.25
		values[i] = maxi(1, roundi(clampf(score, 0.0, 1.0) * 65536.0))
	return values


func is_configured() -> bool:
	return _configured


func world_ext() -> Object:
	return _world_ext


func set_player_handles(handles: PackedInt64Array) -> Dictionary:
	if not _configured:
		return {"ok": false, "reason": "country_ai_not_configured"}
	return _world_ext.set_country_ai_excluded_handles(handles)


func set_mode(mode: String) -> Dictionary:
	if not _configured:
		return {"ok": false, "reason": "country_ai_not_configured"}
	return _world_ext.set_country_ai_mode(mode)


func report() -> Dictionary:
	if not _configured:
		return {"ok": false, "configured": false}
	return _world_ext.get_country_ai_report()


func country_snapshot(handle: int) -> Dictionary:
	if not _configured:
		return {"ok": false, "reason": "country_ai_not_configured"}
	return _world_ext.get_country_ai_country_snapshot(handle)


## Decisions newer than `after_id`, optionally filtered to one country.
func decision_log(handle: int = 0, after_id: int = 0, limit: int = 128) -> Array:
	if not _configured:
		return []
	var polled: Dictionary = _world_ext.poll_country_ai_decisions(after_id, limit)
	var rows: Array = polled.get("decisions", [])
	if handle == 0:
		return rows
	return rows.filter(func(row: Dictionary) -> bool: return int(row.get("handle", 0)) == handle)


## Incremental cursor for debug panels: returns only decisions not seen yet.
func poll_new_decisions(limit: int = 256) -> Array:
	if not _configured:
		return []
	var polled: Dictionary = _world_ext.poll_country_ai_decisions(_last_decision_id, limit)
	_last_decision_id = int(polled.get("last_id", _last_decision_id))
	return polled.get("decisions", [])


func drain_record_rows(limit: int = 4096) -> Array:
	if not _configured:
		return []
	return (_world_ext.drain_country_ai_record_rows(limit) as Dictionary).get("rows", [])


func encode_state() -> PackedByteArray:
	if not _configured:
		return PackedByteArray()
	return _world_ext.encode_country_ai_state()


func restore_state(bytes: PackedByteArray) -> Dictionary:
	if not _configured:
		return {"ok": false, "reason": "country_ai_not_configured"}
	var result: Dictionary = _world_ext.restore_country_ai_state(bytes)
	_last_decision_id = 0
	if not bool(result.get("ok", false)):
		return {"ok": false, "reason": String(result.get("code", "pkai_restore_failed"))}
	return result
