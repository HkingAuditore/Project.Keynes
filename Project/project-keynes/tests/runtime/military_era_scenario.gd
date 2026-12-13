extends "res://tests/runtime/background_daily_military_scenario.gd"

## Only Country milestones are staged. Compare the actual command and every
## published forecast against the authored standing / mobilization schedule.
const BANDS := [[20, 25, 30, 40], [20, 28, 36, 48], [20, 30, 40, 60]]


var _ids: PackedStringArray
var _milestones: PackedInt32Array


func ready(max_slices: int) -> bool:
	_host.simulation_committed.disconnect(_issue_military_on_boundary)
	if not await super.ready(max_slices): return false
	_ids = _country.native_catalog().technology_ids
	_milestones = CountryFacade.era_milestone_indices()
	_check.call("eleven formal era milestones", _milestones.size() == 11)
	return _milestones.size() == 11


func issue_for_day(day: int) -> void:
	if day > 10: return
	var tech := StringName(_ids[_milestones[day]])
	var grant: Dictionary = _country.grant_technology(_player, tech, day + 2, 931000 + day, true)
	_check.call("D%d authorize %s" % [day + 2, tech], grant.get("ok", false))


func collect_day(day: int, _max_slices: int) -> void:
	if day == 1:
		var player := PlayerController.new()
		_host.add_child(player)
		var clock := _host.get_world_clock_ref()
		player.configure(null, null, _host, clock, null)
		player.refresh_country_binding()
		clock.current_day = 2.0
		var order := player.request_command(&"military.force.set_target", {"mode": 0, "value": 20})
		var mobilize := player.request_command(&"military.set_mobilization", {"tier": 3})
		var group := player.request_command(&"military.corps.create", {"name": "河谷军团",
			"int_pairs": PackedInt32Array([_militia, 3])})
		_check.call("standing, mobilization and corps orders sealed", order.get("effective_day") == 2
			and mobilize.get("effective_day") == 2 and group.get("effective_day") == 2)
		return
	var era: int = _country.current_era_index(_player)
	var frame: Dictionary = _military.country_snapshot(_player)
	var expected := mini(10, day - 2)
	var targets: Array = BANDS[2 if expected >= 8 else (1 if expected >= 4 else 0)]
	var preview := []
	for row in frame.mobilization_preview: preview.append(row.target)
	if day <= 13: print("ERA D", day, " country=", era, " target=", frame.effective_target, " preview=", preview)
	_check.call("D%d committed milestone only" % day, era == expected and frame.published_day == day)
	_check.call("D%d every preview and execution agree with Country" % day, preview == targets
		and frame.standing_target == 20 and frame.effective_target == targets[3] and frame.mobilization == 3)
	if day >= 10:
		_check.call("D%d personnel remain physically limited" % day, frame.corps.size() == 1
			and frame.corps[0].actual_heads == 3 and frame.soldiers_total <= 4 and frame.local_muster_limit == 4)
