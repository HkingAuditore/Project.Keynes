extends SceneTree

const Conditions = preload("res://scripts/era/era_advancement_conditions.gd")
const EraRules = preload("res://scripts/era/era_advancement_catalog.gd")
const FamilyProjection = preload("res://scripts/ui/family_workspace_projection.gd")
const Logistics = preload("res://scripts/ui/military_logistics_projection.gd")
const WeatherInputs = preload("res://scripts/rendering/renderer_weather_inputs.gd")

var _checks := 0
var _failures := 0
var _names_requested: Array[int] = []
var _uniforms: Dictionary = {}
var _wind_calls := 0
var _wind_count := -1


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_conditions()
	_check_validation_ports()
	_check_family_projection()
	_check_logistics_projection()
	_check_weather_projection()
	print("[module-projection-boundaries] %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] " + message)


func _check_conditions() -> void:
	var tech_total := 7
	var tech_gate := int(ceil(float(tech_total) * EraRules.TECH_COMPLETION_RATIO))
	var tech := {"total": tech_total, "completed": tech_gate - 1}
	var summary := {"population": 1000000, "building_units": 1000000}
	var before := var_to_bytes([tech, summary])
	var locked := Conditions._conditions(tech, summary, 1, 1000000, 0, 1)
	_expect(locked.size() == 4, "advancement retains four independent conditions")
	_expect(locked[0].mandatory and not locked[0].met and locked[0].target == tech_gate,
		"mandatory technology uses the catalog completion boundary")
	_expect(locked[1].met and locked[2].met and locked[3].met,
		"optional conditions cannot make unmet technology appear complete")
	_expect(var_to_bytes([tech, summary]) == before, "condition projection leaves input snapshots intact")
	tech.completed = tech_gate
	var ready := Conditions._conditions(tech, summary, 1, 1000000, 0, 1)
	_expect(ready[0].met, "the catalog technology boundary is met exactly")
	var missing := Conditions._conditions({"total": 0, "completed": 0}, summary, 1, 1000000, 0, 1)
	_expect(not missing[0].met, "missing technology catalog does not grant advancement")
	var larger := Conditions._conditions(tech, summary, 2, 1000000, 0, 1)
	_expect(larger[1].target > ready[1].target and larger[2].target > ready[2].target,
		"territory expansion raises both economy requirements")


func _check_validation_ports() -> void:
	var controller := PlayerController.new()
	var sequence := int(controller._command_sequence)
	var checked := controller._validate_command_args(
		PlayerController.COMMAND_MILITARY_STATE_BUILD, {"cell": 12, "building": 3})
	_expect(checked.ok, "build parameters pass without a country or technology snapshot")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_MILITARY_STATE_BUILD,
		{"cell": -1, "building": 3}).ok, "invalid build parameters still reject before forwarding")
	var weights := controller._validate_command_args(
		PlayerController.COMMAND_RESEARCH_SET_WEIGHTS,
		{"weights_bp": PackedInt32Array([2500, 2500, 2500, 2500])})
	_expect(weights.ok,
		"unrelated command validation does not invoke military capabilities")
	controller._era_reward_generation = 7
	var choice := {"offer_generation": 7, "choice_index": 1}
	_expect(controller._validate_command_args(PlayerController.COMMAND_ERA_REWARD_CHOOSE, choice).ok,
		"reward choice parameters pass")
	controller._era_reward_generation = 8
	_expect(controller._validate_command_args(PlayerController.COMMAND_ERA_REWARD_CHOOSE, choice).ok,
		"the display generation cannot reject a reward choice")
	_expect(controller._validate_command_args(PlayerController.COMMAND_COUNTRY_RENAME,
		{"display_name": "新罗马"}).ok, "country rename accepts a normal name")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_COUNTRY_RENAME,
		{"display_name": "   "}).ok, "country rename refuses a blank name")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_COUNTRY_RENAME,
		{}).ok, "country rename refuses a missing name")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_COUNTRY_RENAME,
		{"display_name": "国".repeat(22)}).ok, "country rename refuses a name over 64 bytes")
	_expect(PlayerController.SUPPORTED_COMMANDS.has(PlayerController.COMMAND_COUNTRY_RENAME),
		"country rename is a supported player command")
	_expect(controller._validate_command_args(PlayerController.COMMAND_SETTLEMENT_RENAME,
		{"cell": 4, "display_name": "新长安"}).ok, "settlement rename accepts a normal name")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_SETTLEMENT_RENAME,
		{"cell": -1, "display_name": "新长安"}).ok, "settlement rename refuses an invalid cell")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_SETTLEMENT_RENAME,
		{"cell": 4, "display_name": "  "}).ok, "settlement rename refuses a blank name")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_SETTLEMENT_RENAME,
		{"cell": 4, "display_name": "国".repeat(22)}).ok, "settlement rename refuses a name over 63 bytes")
	_expect(not controller._validate_command_args(PlayerController.COMMAND_SETTLEMENT_RENAME,
		{"cell": 4, "display_name": "新\n长安"}).ok, "settlement rename refuses control characters")
	_expect(PlayerController.SUPPORTED_COMMANDS.has(PlayerController.COMMAND_SETTLEMENT_RENAME),
		"settlement rename is a supported player command")
	_expect(int(controller._command_sequence) == sequence,
		"read-only validation never allocates command sequence numbers")
	controller.free()


func _check_family_projection() -> void:
	var detail := {"kind": "family", "name": "Example", "row": {
		"effect_rows": [
			{"id": "shared", "cell": 4, "kind": "effect", "title": "Same", "detail": ""},
			{"id": "shared", "cell": 4, "kind": "effect", "title": "Same", "detail": ""},
			{"id": "shared", "cell": 9, "kind": "effect", "title": "Same", "detail": ""},
		],
		"trait_rows": [{"id": "trait", "name": "Trait", "detail": ""}],
	}}
	var before := var_to_bytes(detail)
	var result := FamilyProjection.family_workspace_model(detail)
	_expect(result.kind == "family_workspace", "family projection retains its public result kind")
	var effects: Array = result.pages.effects
	_expect(effects.size() == 2 and effects[0].cell == 4 and effects[1].cell == 9,
		"duplicate display rows collapse without merging effects from different branches")
	_expect(var_to_bytes(detail) == before, "family presentation does not mutate borrowed native rows")
	result.pages.traits[0]["name"] = "Edited display"
	_expect(detail.row.trait_rows[0].name == "Trait", "display edits cannot modify the source snapshot")


func _check_logistics_projection() -> void:
	var convoys := [
		{"id": 1, "current_cell": 2, "dest_cell": 3, "risk_q16": 0, "eta_day": 9},
		{"id": 2, "current_cell": 4, "dest_cell": 5, "risk_q16": 65536, "eta_day": 15},
	]
	var before := var_to_bytes(convoys)
	var rows := Logistics.convoy_rows(10, {}, _cell_name, convoys)
	_expect(rows.size() == 2 and rows[0].id == 2 and rows[1].id == 1,
		"convoy display sorts by risk without changing native convoy order")
	_expect(rows[0].eta == 5 and rows[1].eta == 0, "ETA uses the supplied committed day")
	_expect(rows[0].route == "Cell 4 → Cell 5" and _names_requested == [2, 3, 4, 5],
		"logistics resolves route names through the caller's bound capability")
	_expect(var_to_bytes(convoys) == before, "logistics presentation leaves its input untouched")


func _cell_name(cell: int) -> String:
	_names_requested.append(cell)
	return "Cell %d" % cell


func _check_weather_projection() -> void:
	var material := ShaderMaterial.new()
	var fronts: Array = []
	for i in range(WeatherInputs.MAX_WEATHER_FRONTS + 2):
		fronts.append({"center": Vector2(i, 2), "radius": 3.0, "intensity": 0.5})
	WeatherInputs._push_weather_fronts_to_shader(material, _capture_uniform, _capture_wind, fronts)
	_expect(_uniforms.size() == 5 and _wind_calls == 1,
		"weather publishes one coherent uniform set before one wind refresh")
	_expect(_uniforms.weather_front_count == WeatherInputs.MAX_WEATHER_FRONTS
		and _wind_count == WeatherInputs.MAX_WEATHER_FRONTS,
		"shader and vegetation wind consume the same bounded front count")
	_expect(_uniforms.weather_front_centers[0] == Vector4(0, 2, 3, 0.5),
		"weather packing retains center, radius and intensity")
	_uniforms.clear()
	WeatherInputs._push_weather_fronts_to_shader(material, _capture_uniform, _capture_wind, [])
	_expect(_uniforms.weather_front_count == 0 and _wind_count == 0,
		"an empty weather publication clears a previous nonempty set")
	_expect(_uniforms.weather_front_centers[0] == Vector4.ZERO
		and _uniforms.weather_front_types[0] == -1.0,
		"unused weather entries receive neutral values instead of retaining old fronts")


func _capture_uniform(key: String, value) -> void:
	_uniforms[key] = value


func _capture_wind(_fronts: Array, count: int) -> void:
	_expect(_uniforms.has("weather_front_count"), "wind refresh observes the completed uniform publication")
	_wind_calls += 1
	_wind_count = count
