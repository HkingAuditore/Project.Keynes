extends "res://tests/game/headless_perf_record.gd"

# Keep production recording and timing; match the intervention world's geography.
const BranchWorld = preload("res://tests/game/country_ai_branch.gd")


func _configure_formal_start(host: WorldRuntimeHost, map_width: int,
		map_height: int, seed: int, foreign_count: int,
		saved_setup: Dictionary) -> Dictionary:
	var config := BranchWorld.experiment_config(seed)
	if not saved_setup.is_empty() or map_width != config.base.map_width or map_height != config.base.map_height or foreign_count != config.country.foreign_count:
		return {"ok": false, "code": "country_ai_experiment_config_mismatch"}
	var validation := config.validate()
	if not validation.get("ok", false):
		return validation
	# Export exactly the same fixed-point preferences as the native planner.
	var compiled: Dictionary = CountryAiCatalogScript.load_default().compile_native_catalog(seed)
	if not compiled.get("ok", false):
		return compiled
	var preferences := {}
	for personality in compiled.catalog.personalities:
		if preferences.has(personality.id):
			return {"ok": false, "code": "duplicate_ai_personality"}
		preferences[personality.id] = Array(personality.agenda_bias_bp)
	print("AI_PREFERENCES=" + JSON.stringify({"agendas": CountryAiCatalogScript.AGENDA_IDS,
		"personalities": preferences}))
	var session := {"kind": "new_game", "config": config.to_dictionary()}
	root.get_node("GameFlow").set_session({"new_game_config": session.config})
	return host.configure_session(session)
