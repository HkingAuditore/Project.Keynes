extends "res://tests/family/family_market_recovery_test.gd"
const Skill = preload("res://tests/family/family_skill_fixture.gd")
## The same three settlements with flax and tools supplied to the weavers.
## Only ordinary shipments count. No calls to a progress or prestige mutator.
func _run_all() -> void:
	var pack := _focused_catalogs(["trade_sparks_industry", "crossroads_emporium"])
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	var techs := PackedStringArray(["tech.early_trade", "tech.gathering", "tech.wild_flax_collection",
		"tech.fiber_twisting", "tech.stone_tools"])
	for skilled in [false, true]:
		var rules := trade_profile()
		rules.family_milestone_populations = PackedInt64Array([100])
		var ext := _setup_world(pack.catalog, pack.effect_ir, mods, 3, 6005, "AUTO", [0, 1, 2], [1],
			14, false, techs, 2, rules, 12)
		# The manufacturing trait only extends the effect in a settlement with a workshop.
		bootstrap_markets(ext, pack.catalog, true, 500, 80, 1, true)
		if not _failures: check_arrivals(ext, pack.catalog, skilled)
	print("family loom shipments: %d failures" % _failures)
	quit(int(_failures > 0))


func check_arrivals(ext: Object, catalog: Dictionary, skilled: bool) -> void:
	var provider := int(ext.get_family_cell_snapshot(1, 0, 64).family_handles[0])
	var house := 0
	var artisan := 0
	var expiry := 158 if skilled else 143
	var boosted := 0
	var arrivals := 0
	var progress := 0
	for day in 190:
		# Higher transport costs stop new orders while existing shipments still settle.
		if day == 85:
			var neighbors := PackedInt32Array()
			neighbors.resize(18)
			neighbors.fill(-1)
			neighbors[0] = 1
			neighbors[9] = 0
			neighbors[6] = 2
			neighbors[15] = 1
			_capture_family_trade_map(ext, neighbors, PackedByteArray([2,2,2]), 2, 10000)
		var report := _step_day(ext, day)
		if not report.done or report.get("fatal", false) or report.population_error or report.money_error or report.goods_error:
			_expect("ledger conservation day %d" % day, false)
			return
		if day == 30 and skilled:
			for h in ext.get_family_cell_snapshot(1, 0, 64).family_handles:
				var branch: Dictionary = ext.get_family_branch_effects(h, 1)
				if h != provider and not branch.build.rows.is_empty():
					artisan = h
					break
			_expect("manufacturing trait before threshold", artisan != 0 and Skill.grant(ext, catalog, artisan, "i003_manufacturing", 31))
		if day < 53: continue
		if day == 53:
			for h in ext.get_family_cell_snapshot(1, 0, 64).family_handles:
				var fx: Dictionary = ext.get_family_branch_effects(h, 1)
				if h != provider and not fx.build.rows.is_empty() and fx.build.rows[0].stacks == 1:
					house = h
			_expect("different merchant and industrial families", house != 0 and house != provider)
			if _failures: return
		var events: Dictionary = ext.poll_gameplay_events({"consumer_id":&"loom", "after_event_id":0, "max_events":512, "type":7})
		var now := int(events.get("cell_idx", PackedInt32Array()).count(1))
		var row: Dictionary = ext.get_family_branch_effects(house, 1).build.rows[0]
		if day == 53:
			_expect("first layer from 15 arrivals before cooperation", now == 15 and row.progress == 0 and row.expiry_day == expiry)
			_expect("workshop contribution, shared expiry %d" % expiry, (not skilled or artisan == house)
				and row.workshop_days == (15 if skilled else 0) and row.duration_days == (105 if skilled else 90))
			arrivals = now
		if day == 67:
			_expect("partner unlocked through prestige", ext.get_family_branch_effects(provider, 1).effect_definition_keys.has("family.effect.crossroads_emporium"))
		# The partner also needs two distinct goods produced by neighboring settlements.
		var linked := (day >= 67 and day < 106) or (day >= 165 and day < 176) or (day >= 185)
		var received := now - arrivals
		if linked: boosted += received
		progress += received * (2 if linked else 1)
		if received < 0 or row.provider != (provider if linked else 0) or row.delta != (2 if linked else 1) \
				or row.progress != progress or row.stacks != (1 if day < expiry else 0):
			_expect("day %d: credited progress, partner and expiry match actual shipments" % day, false)
			return
		arrivals = now
	_expect("23 actual arrivals, 5 boosted, 13 progress retained after expiry", arrivals == 23 and boosted == 5 and progress == 13)
