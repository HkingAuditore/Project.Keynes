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

func run() -> void:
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
