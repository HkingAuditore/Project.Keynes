extends RefCounted

## Declarative chapter-start bootstrap for "氏族的黎明" (Dawn) practice chapters 1..7.
## Drives the real simulation runtime through formal PlayerController commands and
## deterministic day boundaries during loading, eliminating binary .pksv chapter presets.

const Dawn = preload("res://scripts/game/dawn_chapters.gd")
const FAST_SPEED := 8.0
const STEP_TIMEOUT_MSEC := 45000


static func prepare(
		host_node: Node,
		runtime_host: WorldRuntimeHost,
		player: PlayerController,
		clock: WorldClock,
		ui: GameUIManager,
		chapter: int
) -> bool:
	if chapter <= 0 or chapter >= Dawn.CHECKPOINTS.size():
		return true
	if host_node == null or runtime_host == null or player == null or clock == null:
		return false
	var tree := host_node.get_tree()
	if tree == null:
		return false
	var frames = runtime_host._session_frames
	var spec: Dictionary = Dawn.chapter_spec(chapter)
	var guide = player.clan_guide
	if not guide.dawn:
		guide.start_dawn()
	var prev_speed := clock.speed_multiplier
	clock.speed_multiplier = FAST_SPEED
	clock.pause(true)

	# 1. Founding family choice (required for chapters 1..7).
	if bool(spec.get("founding", false)):
		if not await _complete_founding(tree, frames, runtime_host, player, clock, guide):
			return _finish(clock, prev_speed, false)

	# 2. Starter industry build + initial production output (chapters 2..7).
	if bool(spec.get("starter_industry", false)):
		if not await _complete_starter_industry(tree, frames, player, clock, guide):
			return _finish(clock, prev_speed, false)

	# 3. Research ("思考" -> "战团组织") + colonization to second settlement (chapters 5..7).
	if bool(spec.get("research", false)) or bool(spec.get("colonization", false)):
		if not await _complete_research_and_colonization(
				tree, frames, player, clock, ui, guide,
				bool(spec.get("research", false)),
				bool(spec.get("colonization", false)),
				bool(spec.get("research", false)) and bool(spec.get("lodge", false))):
			return _finish(clock, prev_speed, false)

	# 4. Ideology free draw & choice (chapters 6..7).
	if bool(spec.get("ideology", false)):
		if not await _complete_ideology(tree, frames, runtime_host, player, clock, guide):
			return _finish(clock, prev_speed, false)

	# 6. Warrior lodge + 2-conscript garrison stationed at new_cell (chapter 7).
	if bool(spec.get("lodge", false)):
		if not await _complete_lodge(tree, frames, player, clock, guide):
			return _finish(clock, prev_speed, false)
	if bool(spec.get("garrison", false)):
		if not await _complete_garrison(tree, frames, player, clock, guide):
			return _finish(clock, prev_speed, false)

	# 7. Fixed short warmup so market flows, yesterday's treasury and military expenses are populated.
	var warmup_days := int(spec.get("warmup_days", 0))
	if warmup_days > 0:
		await _advance_days(tree, frames, clock, warmup_days)
		if frames.canceled:
			return _finish(clock, prev_speed, false)

	clock.pause(true)
	clock.speed_multiplier = prev_speed
	_finalize_guide_state(player, ui, guide, chapter)
	return true


static func _finish(clock: WorldClock, prev_speed: float, ok: bool) -> bool:
	if is_instance_valid(clock):
		clock.pause(true)
		clock.speed_multiplier = prev_speed
	return ok


static func _advance_days(tree: SceneTree, frames, clock: WorldClock, days: int) -> bool:
	var target_day := clock.day_index() + days
	clock.pause(false)
	var deadline := Time.get_ticks_msec() + STEP_TIMEOUT_MSEC
	while clock.day_index() < target_day and Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			clock.pause(true)
			return false
	clock.pause(true)
	return clock.day_index() >= target_day


static func _complete_founding(tree: SceneTree, frames, runtime_host: WorldRuntimeHost, player: PlayerController, clock: WorldClock, guide) -> bool:
	var deadline := Time.get_ticks_msec() + STEP_TIMEOUT_MSEC
	while not player.family_founding_locked() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			return false
	if not player.family_founding_locked():
		return false
	var offer: Dictionary = runtime_host.player_confirmation_view().get("family_offer", {})
	var offer_id := int(offer.get("offer_id", 0))
	var generation := int(offer.get("generation", 0))
	if offer_id <= 0 or generation <= 0:
		push_warning("[dawn-bootstrap] missing family_offer in player_confirmation_view: %s" % str(offer))
		return false
	var res: Dictionary = player.request_command(&"family.founding.choose", {
		"offer_id": offer_id,
		"generation": generation,
		"choice_index": 0,
	})
	if not bool(res.get("ok", false)):
		push_warning("[dawn-bootstrap] founding choose failed: %s" % str(res))
		return false
	clock.pause(false)
	while player.family_founding_locked() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			clock.pause(true)
			return false
	clock.pause(true)
	guide.completed["founding"] = true
	guide.completed["home"] = true
	guide.completed["clock"] = true
	return not player.family_founding_locked()


static func _pick_starter_building_id(tree: SceneTree, frames, player: PlayerController, cell: int) -> String:
	var econ = player.get_economy_facade()
	if econ == null or not econ.has_method("construction_candidates") or not econ.has_method("construction_quotes"):
		return ""
	var candidates: PackedInt32Array = econ.construction_candidates("", PackedByteArray(), -1)
	if candidates.is_empty():
		return ""
	var handle := player.get_player_country_handle()
	var deadline := Time.get_ticks_msec() + 8000
	var quotes: Dictionary = econ.construction_quotes(handle, cell, candidates, 1)
	while (not bool(quotes.get("ok", false)) or bool(quotes.get("busy", false)) or bool(quotes.get("read_view_pending", false))) \
			and Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			return ""
		quotes = econ.construction_quotes(handle, cell, candidates, 1)
	if not bool(quotes.get("ok", false)):
		push_warning("[dawn-bootstrap] construction_quotes failed: %s" % str(quotes))
		return ""
	var catalog: Dictionary = econ.native_catalog()
	var stable_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	var sectors: PackedInt32Array = catalog.get("building_economic_sectors", PackedInt32Array())
	var country = player.get_country_facade()
	var tech_avail := PackedByteArray()
	if country != null and country.has_method("building_technology_availability"):
		tech_avail = country.building_technology_availability(handle)
	var items: Array = quotes.get("items", [])
	for raw in items:
		if not raw is Dictionary:
			continue
		var item: Dictionary = raw
		if not bool(item.get("eligible", false)):
			continue
		var type_id := int(item.get("type_id", -1))
		if type_id < 0 or type_id >= stable_ids.size():
			continue
		if tech_avail.size() == stable_ids.size() and tech_avail[type_id] == 0:
			continue
		if type_id < sectors.size() and sectors[type_id] >= 5:
			continue
		var stable_id := String(item.get("building_id", ""))
		if not stable_id.is_empty():
			return stable_id
	push_warning("[dawn-bootstrap] no eligible starter building (items=%d)" % items.size())
	return ""


static func _complete_starter_industry(tree: SceneTree, frames, player: PlayerController, clock: WorldClock, guide) -> bool:
	var home: int = guide.home
	var building_id := await _pick_starter_building_id(tree, frames, player, home)
	if building_id.is_empty():
		push_warning("[dawn-bootstrap] no starter building available at cell %d" % home)
		return false
	var res: Dictionary = player.request_command(&"construction.build", {
		"cell_idx": home,
		"building_id": StringName(building_id),
		"count": 1,
		"ownership_policy": &"treasury_sponsored_private",
	})
	if not bool(res.get("ok", false)):
		push_warning("[dawn-bootstrap] starter build failed: %s" % str(res))
		return false
	clock.pause(false)
	var deadline := Time.get_ticks_msec() + STEP_TIMEOUT_MSEC
	while not guide.completed.has("production") and Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			clock.pause(true)
			return false
		# Fallback if production step didn't auto-mark within 20 sim days after built_cell settled.
		if guide.built_cell >= 0 and clock.day_index() >= int(guide.evidence.get("build_day", 0)) + 20:
			break
	clock.pause(true)
	if guide.built_cell < 0:
		guide.built_cell = home
		guide.built_type = building_id
	guide.evidence["decision"] = "tax"
	return true


static func _pick_colonization_quote(tree: SceneTree, frames, player: PlayerController, ui: GameUIManager, home: int) -> Dictionary:
	var map = ui._map if ui != null else null
	if map == null:
		return {}
	for direction in 6:
		var cell: int = map.neighbor_index(home, direction)
		if cell < 0 or not map.explored_arr[cell] or player.is_player_owned_cell(cell):
			continue
		var deadline := Time.get_ticks_msec() + 8000
		var result: Dictionary = player.get_family_colonization_quotes(cell, 0, home, 0, 8)
		while (not bool(result.get("ok", false)) or bool(result.get("busy", false))
				or bool(result.get("pending", false)) or bool(result.get("read_view_pending", false))) \
				and Time.get_ticks_msec() < deadline:
			await tree.process_frame
			if frames.canceled:
				return {}
			result = player.get_family_colonization_quotes(cell, 0, home, 0, 8)
		if bool(result.get("ok", false)) and int(result.get("total", 0)) > 0:
			var families: PackedInt64Array = result.get("family_handles", PackedInt64Array())
			var tokens: PackedInt64Array = result.get("quote_tokens", PackedInt64Array())
			var fallback := {}
			for i in range(mini(families.size(), tokens.size())):
				if int(tokens[i]) <= 0:
					continue
				var candidate := {
					"target_cell": cell,
					"family_handle": int(families[i]),
					"quote_token": int(tokens[i]),
				}
				if int(families[i]) > 0:
					return candidate
				if fallback.is_empty():
					fallback = candidate
			if not fallback.is_empty():
				return fallback
	return {}


static func _tech_domain(country, tech_idx: int) -> int:
	if country == null or tech_idx < 0:
		return 0
	var domains: PackedInt32Array = country.native_catalog().get("technology_domain_indices", PackedInt32Array())
	return int(domains[tech_idx]) if tech_idx < domains.size() else 0


static func _complete_research_and_colonization(
		tree: SceneTree,
		frames,
		player: PlayerController,
		clock: WorldClock,
		ui: GameUIManager,
		guide,
		need_research: bool,
		need_colonization: bool,
		wait_war_bands: bool
) -> bool:
	var country = player.get_country_facade()
	var handle := player.get_player_country_handle()
	var war_bands_enqueued := false
	if need_research and country != null:
		if not country.has_completed_technology(handle, guide.thinking):
			var r1: Dictionary = player.request_command(&"research.enqueue", {
				"technology_id": StringName(Dawn.REQUIRED_TECHNOLOGIES[0]),
				"domain": _tech_domain(country, guide.thinking),
			})
			if not bool(r1.get("ok", false)):
				push_warning("[dawn-bootstrap] thinking enqueue failed: %s" % str(r1))
				return false
	if need_colonization and guide.new_cell < 0:
		var quote := await _pick_colonization_quote(tree, frames, player, ui, guide.home)
		if frames.canceled:
			return false
		if not quote.is_empty() and int(quote.get("quote_token", 0)) != 0:
			var disp: Dictionary = player.request_command(&"family.colonization.start", {
				"family_handle": int(quote.family_handle),
				"source_cell": guide.home,
				"target_cell": int(quote.target_cell),
				"population": 1,
				"quote_token": int(quote.quote_token),
			})
			if not bool(disp.get("ok", false)):
				push_warning("[dawn-bootstrap] colonization start failed: %s" % str(disp))
				return false
		else:
			push_warning("[dawn-bootstrap] no colonization quote found from cell %d" % guide.home)
			return false

	clock.pause(false)
	var deadline := Time.get_ticks_msec() + STEP_TIMEOUT_MSEC
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			clock.pause(true)
			return false
		var thinking_done: bool = not need_research or (country != null and country.has_completed_technology(handle, guide.thinking))
		if need_research and thinking_done and not war_bands_enqueued and country != null:
			if not country.has_completed_technology(handle, guide.war_bands):
				clock.pause(true)
				var r2: Dictionary = player.request_command(&"research.enqueue", {
					"technology_id": StringName(Dawn.REQUIRED_TECHNOLOGIES[1]),
					"domain": _tech_domain(country, guide.war_bands),
				})
				if not bool(r2.get("ok", false)):
					push_warning("[dawn-bootstrap] war_bands enqueue failed: %s" % str(r2))
					return false
				war_bands_enqueued = true
				clock.pause(false)
			else:
				war_bands_enqueued = true
		var war_bands_done: bool = not wait_war_bands or (country != null and country.has_completed_technology(handle, guide.war_bands))
		var col_done: bool = not need_colonization or guide.new_cell >= 0
		if thinking_done and war_bands_done and col_done:
			break
	clock.pause(true)
	if need_colonization and guide.new_cell < 0:
		push_warning("[dawn-bootstrap] colonization did not settle within timeout")
		return false
	return true


static func _complete_ideology(tree: SceneTree, frames, runtime_host: WorldRuntimeHost, player: PlayerController, clock: WorldClock, _guide) -> bool:
	var elig: Dictionary = player.ideology_offer_eligibility()
	if not bool(elig.get("can_draw", false)) and String(player.ideology_draw_phase()) != "OFFER_OPEN":
		return true
	if String(player.ideology_draw_phase()) != "OFFER_OPEN":
		var draw_res: Dictionary = player.request_command(&"ideology.offer", {})
		if not bool(draw_res.get("ok", false)):
			push_warning("[dawn-bootstrap] ideology offer failed: %s" % str(draw_res))
			return false
		clock.pause(false)
		var deadline := Time.get_ticks_msec() + 10000
		while String(player.ideology_draw_phase()) != "OFFER_OPEN" and Time.get_ticks_msec() < deadline:
			await tree.process_frame
			if frames.canceled:
				clock.pause(true)
				return false
		clock.pause(true)
	var view: Dictionary = runtime_host.player_confirmation_view()
	var gen := int(view.get("ideology_generation", 0))
	if gen <= 0 and runtime_host.generator() != null:
		var ideo = runtime_host.generator().get_ideology_facade()
		if ideo != null and ideo.has_method("country_snapshot"):
			var snap: Dictionary = ideo.country_snapshot(player.get_player_country_handle())
			gen = int(snap.get("offer_generation", snap.get("generation", 0)))
	if gen <= 0:
		return true
	var choose_res: Dictionary = player.request_command(&"ideology.choose", {
		"offer_generation": gen,
		"choice_index": 0,
	})
	if not bool(choose_res.get("ok", false)):
		push_warning("[dawn-bootstrap] ideology choose failed: %s" % str(choose_res))
		return false
	await _advance_days(tree, frames, clock, 1)
	return not frames.canceled


static func _find_military_building_index(player: PlayerController, _cell: int, building_id: String) -> int:
	var military = player._military_facade()
	if military != null and military.has_method("state_building_ids"):
		return military.state_building_ids().find(building_id)
	return -1


static func _complete_lodge(tree: SceneTree, frames, player: PlayerController, clock: WorldClock, guide) -> bool:
	var idx := _find_military_building_index(player, guide.home, Dawn.REQUIRED_BUILDINGS[0])
	if idx < 0:
		push_warning("[dawn-bootstrap] warrior_lodge military index not found")
		return false
	var res: Dictionary = player.request_command(&"military.state.build", {
		"cell": guide.home,
		"building": idx,
		"count": 1,
	})
	if not bool(res.get("ok", false)):
		push_warning("[dawn-bootstrap] warrior_lodge build failed: %s" % str(res))
		return false
	await _advance_days(tree, frames, clock, 2)
	return not frames.canceled


static func _complete_garrison(tree: SceneTree, frames, player: PlayerController, clock: WorldClock, guide) -> bool:
	var military = player._military_facade()
	if military == null:
		return false
	var handle := player.get_player_country_handle()
	var conscript: int = military.unit_ids().find(Dawn.REQUIRED_UNITS[0])
	if conscript < 0:
		return false
	var create_res: Dictionary = player.request_command(&"military.corps.create", {
		"other": 0,
		"name": "河谷巡卫",
		"priority": 1,
		"rally_cell": guide.home,
		"int_pairs": PackedInt32Array([conscript, 2]),
	})
	if not bool(create_res.get("ok", false)):
		push_warning("[dawn-bootstrap] corps create failed: %s" % str(create_res))
		return false
	clock.pause(false)
	var deadline := Time.get_ticks_msec() + STEP_TIMEOUT_MSEC
	var corps_id := 0
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if frames.canceled:
			clock.pause(true)
			return false
		var snap: Dictionary = military.country_snapshot(handle)
		var corps_list: Array = snap.get("corps", [])
		if not corps_list.is_empty() and int(corps_list[0].get("actual_heads", 0)) > 0:
			corps_id = int(corps_list[0].get("id", 0))
			break
	clock.pause(true)
	if corps_id <= 0:
		push_warning("[dawn-bootstrap] garrison did not finish training within timeout")
		return false
	guide.evidence["corps"] = corps_id
	if guide.new_cell >= 0:
		var move_res: Dictionary = player.request_command(&"military.corps.move", {
			"corps_id": corps_id,
			"cell": guide.new_cell,
		})
		if not bool(move_res.get("ok", false)):
			push_warning("[dawn-bootstrap] corps move failed: %s" % str(move_res))
			return false
		var move_day := int(move_res.get("effective_day", clock.day_index()))
		clock.pause(false)
		deadline = Time.get_ticks_msec() + STEP_TIMEOUT_MSEC
		while Time.get_ticks_msec() < deadline:
			await tree.process_frame
			if frames.canceled:
				clock.pause(true)
				return false
			var snap: Dictionary = military.country_snapshot(handle)
			var arrived := false
			for row in snap.get("corps", []):
				if int(row.get("id", 0)) == corps_id \
						and int(row.get("anchor_cell", -1)) == guide.new_cell \
						and int(row.get("marching_heads", 0)) == 0 \
						and int(snap.get("published_day", -1)) >= move_day:
					arrived = true
					break
			if arrived:
				break
		clock.pause(true)
	return true


static func _finalize_guide_state(player: PlayerController, ui: GameUIManager, guide, chapter: int) -> void:
	guide.completed.clear()
	guide.skipped.clear()
	guide.feedback.clear()
	guide.pending_tax.clear()
	guide.previous_tax.clear()
	guide.pending_build = -1
	guide.pending_dispatch = -1
	guide.expeditions.clear()
	for step_id in Dawn.prior_steps(chapter):
		guide.completed[String(step_id)] = true
	guide.checkpoint = chapter
	guide.mode = "active"
	guide.collapsed = false
	guide.changed.emit()
	if ui != null and ui._map != null and guide.home >= 0:
		var home_cell = ui._map.cell_at(guide.home)
		if home_cell != null:
			player.select_cell(home_cell)
