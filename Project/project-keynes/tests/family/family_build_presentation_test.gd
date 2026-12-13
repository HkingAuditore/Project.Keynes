extends SceneTree
const Copy = preload("res://scripts/family/family_build_copy.gd")
const Catalog = preload("res://scripts/family/family_official_catalog.gd")
const BoardScript = preload("res://scripts/ui/components/family_pin_board.gd")
const Board = preload("res://scenes/ui/family_pin_board.tscn")
var failures := 0
var _player_controller
var response := {}

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func family_pin_effects(_h, _cell) -> Dictionary:
	return response

class NameFixture:
	var _configured := true
	var _catalog := {}
	var _world_ext = self
	var snapshot := {"ok":true, "origin_cell":2, "surname":"王", "culture_group_naming_format":"",
		"culture_group_suffix":"", "surname_disambiguator":1, "stable_id":42}
	func get_family_snapshot(_h): return snapshot
	var _family_effect_displays := {}
	var _family_trait_copy := {}
	var names_read := 0
	var cities := {"ok":true, "read_view_day":7, "cell_indices":PackedInt32Array([2]), "settlement_names":PackedStringArray(["伦敦"])}
	func named_settlement_snapshot():
		names_read += 1
		return cities
	var branches := []
	func get_country_family_registry(country):
		if not branches.is_empty(): return {"ok":true,"day":7,"country_handle":country,"branches":branches}
		return {"ok":true,"day":7,"read_view_day":7,"country_handle":country,"branches":[{
			"cell":2,"origin":2,"culture":0,"surname":"王","suffix":0,"prestige":1,
			"effect_keys":PackedStringArray(),"traits":PackedStringArray()}]}
	func family_cell_snapshot(_c, _offset, _limit): return {}
	func compose_family_display_name(city, surname, fmt, sep, suffix):
		return preload("res://scripts/economy/economy_facade_display.gd").compose_family_display_name(city, surname, fmt, sep, suffix)

func check_names_and_money() -> void:
	var queries := preload("res://scripts/economy/economy_facade_queries.gd")
	var host := NameFixture.new()
	var snapshot: Dictionary = queries.family_snapshot(host, 1)
	check(snapshot.family_name == "伦敦王氏（2）", "empty naming format and assigned disambiguator match registry")
	check(not host.snapshot.has("family_name"), "never annotate published family detail in place")
	host.snapshot.culture_group_naming_format = "CITY_SURNAME"
	host.snapshot.surname_disambiguator = 0
	check(queries.family_snapshot(host, 1).family_name == "伦敦王", "preserve suffix-free naming cultures")
	host.names_read = 0
	var view: Dictionary = queries.country_family_registry(host, 7)
	check(view.ok and view.branches[0].city == "伦敦" and view.branches[0].name == "伦敦王氏" and host.names_read == 1, "one settlement page for both branch and family names")
	var giver: Dictionary = host.get_country_family_registry(7).branches[0]
	giver.merge({"family_handle":17,"stable_id":23,"dispatchable":1,"build":{"stable_id":23,"cell":2,"day":7,"rows":[]}})
	var target := giver.duplicate(true)
	target.merge({"family_handle":18,"stable_id":24,"surname":"李","suffix":1,"cell":3},true)
	var edge := {"provider":17,"provider_cell":2,"provider_stable_id":23,"beneficiary":18,"projected":false,
		"rule_id":"canals","combo":"联渠共耕","water_bp":300,"skill_bp":0,"floodplain":true}
	target.build = {"stable_id":24,"cell":3,"day":7,"rows":[edge,edge]}
	var other := giver.duplicate(true)
	other.cell = 4
	other.build.cell = 4
	host.branches = [target,other,giver]
	var registry: Dictionary = queries.country_family_registry(host,7)
	var source: Dictionary = registry.branches[2]
	var lines := Copy.build_lines(source.build)
	check(lines.size() == 1 and lines[0].contains("协助伦敦李氏（2）") and lines[0].contains("地块 3") and lines[0].contains("联渠共耕"), "one outgoing link per branch, with resolved name and target")
	check(Copy.branch_terms(source).contains("伦敦李氏（2）") and not Copy.has_active(source.build), "search outgoing links without inventing gains")
	check(not giver.build.has("assists") and not registry.branches[1].build.has("assists"), "published page and sibling branch remain untouched")
	for pair in [[edge,"provider",19],[edge,"provider_stable_id",25],[edge,"provider_cell",5],[edge,"beneficiary",19],
		[edge,"projected",true],[giver.build,"day",6],[target.build,"day",6],[target.build,"cell",5],[giver.build,"stable_id",20]]:
		var saved = pair[0][pair[1]]
		pair[0][pair[1]] = pair[2]
		check(not queries.country_family_registry(host,7).branches[2].build.has("assists"), "no stale or projected assistance: " + pair[1])
		pair[0][pair[1]] = saved
	host.branches.clear()
	host.cities.read_view_day = 6
	var stale: Dictionary = queries.country_family_registry(host, 7)
	check(not stale.ok and stale.get("read_view_pending",false) and not stale.has("branches"), "never mix registry and settlement dates")
	host.cities = {"ok":false,"read_view_pending":true}
	var cold: Dictionary = queries.country_family_registry(host, 7)
	check(not cold.ok and cold.get("read_view_pending",false) and not cold.has("branches"), "cold lookup cannot publish a false unnamed city")
	host.cities = {"ok":true,"read_view_day":7,"cell_indices":PackedInt32Array(),"settlement_names":PackedStringArray()}
	var unnamed: Dictionary = queries.country_family_registry(host, 7)
	check(unnamed.ok and unnamed.branches[0].city == "地块 2", "a published unnamed cell remains usable")
	host._world_ext = null
	var card := preload("res://scenes/ui/family/family_founding_card.tscn").instantiate() as FamilyFoundingCard
	root.add_child(card)
	for entry in [[10000,"1"],[100000000,"1万"],[1,"0.0001"]]:
		var candidate := {"cash_claim":entry[0]}
		check(card._meta_text(candidate) == "现金 " + entry[1], "card currency scaled once: " + entry[1])
		var metrics := preload("res://scripts/ui/components/family_founding_dossier_content.gd")._build_metrics_row(candidate, FontVariation.new())
		var balance := metrics.get_child(1)
		check(balance.get_child(0).text == "现金" and balance.get_child(1).text == entry[1], "drawer currency matches card: " + entry[1])
		metrics.free()
	card.free()
	var person := preload("res://scripts/ui/components/family_dossier_pages.gd")._person_fact_cells(null, {"net_worth_text":"2", "cash_claim_text":"1"})
	check(person[0].subtitle == "现金 1", "person dossier uses current currency label")
	var house := CellInspectorViewModel.family_workspace_model({"kind":"family", "row":{"cash_claim":"1"}})
	check(house.summary[1].caption == "现金 1", "family dossier uses current currency label")

func run() -> void:
	check_names_and_money()
	var doc := Catalog.load_document()
	var triggers := {}
	for trigger in preload("res://scripts/trigger/trigger_catalog.gd")._family_buff_definitions():
		triggers[String(trigger.key)] = trigger
	var total := 0
	for entry: Dictionary in doc.effects:
		var def := Catalog._effect_from_row(entry)
		var rules := Copy.rules(def)
		check(not rules.role.is_empty() and not rules.scope.is_empty() and rules.tags.size() >= 3 and rules.outputs.size() == def.commands.size(), "missing semantics " + entry.key)
		check(rules.theme >= 0, "missing theme " + entry.key)
		if entry.key == "hedonism":
			check(rules.base_caption == "基础档", "day-zero verified local modifier")
			for field in ["commands", "lifecycle", "target_selector_kind", "magnitude_by_prestige_q16"]:
				var changed: Resource = def.duplicate(true)
				match field:
					"commands": changed.commands.clear()
					"lifecycle": changed.lifecycle = FamilyEffectDefinition.Lifecycle.EVENT_ONCE
					"target_selector_kind": changed.target_selector_kind = FamilyEffectDefinition.TargetSelectorKind.NEIGHBORS_R1
					"magnitude_by_prestige_q16": changed.magnitude_by_prestige_q16[0] = 0
				check(Copy.rules(changed).base_caption == "Ⅰ档预览", "refuse unverified base terms: " + field)
		for level in range(1, 6):
			var summary := Copy.effect_text({"rules":rules, "prestige_descriptions":def.prestige_descriptions}, level)
			check(not summary.is_empty() and not summary.contains("%s"), "invalid copy " + entry.key)
			if entry.key == "valley_farm" and level == 1:
				check(summary.contains("10%") and not summary.contains("14.3%"), "normalized magnitudes are not yields")
			if entry.key == "trade_sparks_industry" and level == 1:
				for term in ["15", "3%", "90", "5层"]: check(summary.contains(term), "trade missing " + term)
			if not def.trigger_definition_keys_by_tier.is_empty():
				var trigger: Resource = triggers[String(def.trigger_definition_keys_by_tier[level])]
				var unit: String = {"drought_stores":"日", "lucky_pair":"座"}.get(entry.key, "次")
				check(summary.contains(str(trigger.threshold) + unit), "threshold mismatch " + entry.key)
				if trigger.window_days > 0:
					check(summary.contains("%d日内" % trigger.window_days), "window mismatch " + entry.key)
				if trigger.effects[0].duration_days > 0:
					check(summary.contains("持续%d日" % trigger.effects[0].duration_days), "duration mismatch " + entry.key)
			total += 1
	var changes := Copy.trait_text({"description":"蔬果需求增加28%，蛋白质需求减少14%"})
	check(changes.contains("28%") and changes.contains("14%"), "two trait changes")
	var preview := preload("res://scripts/ui/components/colonization_preview_cards.gd")
	var tiers := PackedStringArray(["威望Ⅰ：奢侈品消费量提高8%，产量降低3%。"])
	var base: Dictionary = preview._effect_row("享乐主义", tiers, true, true, 0, "", "基础档")
	check(base.value == "基础档" and base.state != "locked" and base.detail.contains("3%"), "an attached base rule isn't locked")
	check(preview._effect_row("享乐主义", tiers, false, true, 0, "", "基础档").value == "当地未生效", "not bound locally")
	check(preview._effect_row("享乐主义", tiers, true, false, 0, "", "基础档").value == "状态待确认", "unknown branch takes precedence")
	check(preview._effect_row("河谷农法", tiers, true, true, 0, "", "Ⅰ档预览").state == "preview", "preview is not an active or locked rule")
	var workshop := Copy.build_lines({"day":22, "rows":[{"provider":5, "combo":"商路织造",
		"rule_id":"loom", "threshold":15, "delta":2, "progress":12, "stacks":3, "cap":5,
		"expiry_day":33, "workshop_days":15, "stack_contribution_bp":900}]})[0]
	for term in ["12/15", "制造 +9%", "实业经营 +15日", "余11日"]:
		check(workshop.contains(term), "missing trade status: " + term)
	var water := Copy.build_lines({"rows":[{"provider":42, "provider_surname":"李", "combo":"联渠共耕",
		"rule_id":"canals", "floodplain":true, "water_bp":300, "skill_bp":200}]})[0]
	check(water.contains("李氏") and water.contains("+3") and water.contains("+2") and not water.contains("+5"), "separate provider and skill")
	check(water.contains("联动 +3个百分点") and water.contains("精耕 +2个百分点") and not water.contains("水利 +3"), "bonus is not the ordinary shared water modifier")
	var board: BoardScript = Board.instantiate()
	root.add_child(board)
	board.hud = self
	_player_controller = self
	for id in range(1, 5):
		board.toggle({"actions":{"stable_id":id, "family_handle":id, "cell":1, "effects":{}},
			"header":{"name":"孟氏", "prestige_level":1}, "row_id":str(id)})
	check(board.pins.size() == 3, "fourth house refused")
	var twin := {"effect_definition_keys":PackedStringArray(["first", "second"]),
		"effect_display_names":PackedStringArray(["同名", "同名"]),
		"effect_current_descriptions":PackedStringArray(["甲城", "乙城"]),
		"build":{"applied_keys":PackedStringArray(["second"]), "applied_names":PackedStringArray(["同名"])}}
	board.show_effects(board.pins[2], twin)
	var labels := String(board.pins[2].body).split("\n")
	check(labels.size() == 2 and not labels[0].contains("已生效") and labels[1].begins_with("已生效 · 同名") and labels[1].contains("乙城"), "only the acknowledged effect ID is marked even when names collide")
	twin.effect_display_names[1] = "另一项"
	twin.build.applied_keys[0] = "unrelated"
	board.show_effects(board.pins[2], twin)
	check(not String(board.pins[2].body).get_slice("\n", 0).contains("已生效"), "an unrelated same-name acknowledgement cannot activate a rule")
	board.place(2, 1, 2, "洛阳 · 等待跨地区到货")
	check(board.pins[2].label.text.begins_with("洛阳") and not board.pins[1].label.text.contains("洛阳"), "only quoted pin shows placement")
	board.show_effects(board.pins[2], {})
	check(board.pins[2].label.text.contains("洛阳"), "pin refresh retains current comparison")
	board.place(2, 9, 2, "过期分支")
	check(not board.pins[2].label.text.contains("洛阳") and not board.pins[2].label.text.contains("过期"), "stale branch clears comparison")
	board.place(2, 1, 3, "错误身份")
	check(not board.pins[2].label.text.contains("错误"), "handle mismatch")
	board.refresh()
	check(board.pins.size() == 3, "pending frame keeps pins")
	response = {"ok":true, "build":{"stable_id":2,"rows":[]}}
	board.refresh()
	check(board.pins.keys() == [2], "reused handles rejected")
	board.clear_session()
	check(board.pins.is_empty(), "world reset")
	board.queue_free()
	print("family copy: %d tier statements, %d failures" % [total, failures])
	quit(int(failures > 0))
