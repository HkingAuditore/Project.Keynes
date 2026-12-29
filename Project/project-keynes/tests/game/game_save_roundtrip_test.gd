extends Node

var _failures := PackedStringArray()
var _game_flow: Node
var _game_save: Node
var _saved_paused := true
var _extension = preload("res://tests/game/fixtures/extension_state_module.gd").new()
const GENERATION_CONTROLS := {
	"terrain_ruggedness": 60,
	"terrain_diversity": 70,
	"mineral_abundance": 65,
}


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_game_flow = get_tree().root.get_node_or_null("GameFlow")
	_game_save = get_tree().root.get_node_or_null("GameSave")
	_expect("game flow autoload is available", _game_flow != null)
	_expect("game save autoload is available", _game_save != null)
	if _game_flow == null or _game_save == null:
		_finish()
		return
	# 这个测试会写 manual_1/2/3。指向玩家真实存档目录时拒绝运行，否则每跑一次
	# 就把玩家的手动存档轮换进 .bak 再覆盖掉。用 PK_SAVE_DIR 指到临时目录。
	var repository = _game_save.get("_repository")
	var save_dir := String(repository.get("_save_dir")) if repository != null else ""
	if save_dir == SaveRepository.SAVE_DIR:
		_expect("PK_SAVE_DIR points the round-trip away from the player's saves", false)
		_finish()
		return
	var registered: Dictionary = _game_save.register_state_module(
		_extension.provider(), PackedStringArray(["ecp2"]))
	_expect("an added module registers without changing the save coordinator", bool(registered.ok))
	var config := NewGameConfig.new()
	config.country.name = "Roundtrip Nation"
	var foreign_count_override := OS.get_environment("PK_GAME_SAVE_FOREIGN_COUNT")
	config.country.foreign_count = (
		int(foreign_count_override)
		if not foreign_count_override.is_empty()
		else 3
	)
	config.base.map_width = 40
	config.base.map_height = 28
	config.base.initial_seed = 20260727
	config.base.num_continents = 2
	config.base.continent_size = 0.9
	config.base.sea_level = 0.42
	config.base.river_count = 8
	config.world_controls = GENERATION_CONTROLS.duplicate()
	var previous_scene := get_tree().current_scene
	var begin: Dictionary = _game_flow.call("begin_new_game", config)
	_expect("new game request accepted", bool(begin.get("ok", false)))
	var first_host: WorldRuntimeHost = await _wait_for_runtime(previous_scene)
	_expect("new game reached ready runtime", first_host != null)
	if first_host == null:
		_finish()
		return
	_expect("new game applies the generation controls", _has_generation_controls(first_host))

	var first_scene := first_host.get_parent() as PlayerGame
	var guide = first_scene.get_node("PlayerController").clan_guide
	guide.mode = "active"
	guide.collapsed = true
	guide.finish("home")
	guide.finish("population", true)
	var first_clock: WorldClock = first_scene.get_node("WorldClock")
	first_clock.speed_multiplier = 0.0
	first_clock.pause(false)
	_expect("new game binds a valid player country for vision",
		first_host.player_country_slot() >= 0)
	_expect("new game has non-empty explored progress",
		_count_nonzero(first_host.current_map().explored_arr) > 0)
	# 生成结束可能已完成第1日；根据真实账本验证保存结果，不能把 ready 当作尚未结算。
	# 未结算的拒绝另由 runtime 夹具在受控开局中覆盖。
	var early: Dictionary = await _game_save.call("request_manual_save", "manual_1")
	if String(early.get("code", "")) == "save_requires_first_settlement":
		_expect("save before first settlement is rejected with its own code",
			not bool(early.get("ok", false)))
	else:
		_expect("a committed startup world can be saved immediately", bool(early.get("ok", false))
			and int(first_host.generator().get_economy_report().get("last_committed_day", -1)) >= 0)
	_expect("startup save leaves the worker healthy",
		String(first_host.generator().get_runtime_thread_report().get(
			"simulation_host_state", "")) != "FAULTED")
	_expect("new game reaches its first economy settlement",
		await _advance_to_first_settlement(first_host, first_clock))
	# 多跑一段再存档，让国家状态真的在 worker 上发生变化。只跑到首次结算时
	# 国家与开局一模一样，"worker 上的国家进展在存档时丢失"会原样通过。
	var capital_cell := int(first_host.generator().gameplay_start_report().get("cell", -1))
	var country_facade = first_host.generator().get_country_facade()
	var start_capital: Dictionary = country_facade.cell_summary(capital_cell)
	var player_handle := int(start_capital.get("country_handle", 0))
	# 所得税 10%：改写国家税率状态，此后每个结算周期都有税款入国库。
	var tax_change: Dictionary = country_facade.set_tax_default(
		player_handle, CountryFacade.TaxKind.INCOME, 10, first_clock.day_index() + 1, 1)
	_expect("income tax change is admitted", bool(tax_change.get("ok", false)))
	var gm_enabled := first_host.set_gm_toggle("ui.suppress_popups", true)
	_expect("GM popup policy is admitted before the advancing save fixture",
		gm_enabled.get("ok", false) and gm_enabled.has("effective_day"))
	await _advance_days(first_host, first_clock, 20)
	_expect("GM popup policy takes effect before saving",
		first_host.get_gm_toggle_state("ui.suppress_popups").get("enabled") == true)
	var gm_disabled := first_host.set_gm_toggle("ui.suppress_popups", false)
	_expect("the save fixture has a future GM popup policy change",
		gm_disabled.get("ok", false) and int(gm_disabled.get("effective_day", -1)) >
			first_host.generator().get_data_core_world_ext().runtime_committed_day())
	_expect("country state actually changed on the worker before saving",
		int(country_facade.cell_summary(capital_cell).get("cash", 0)) \
			!= int(start_capital.get("cash", 0)))
	_saved_paused = first_clock.paused
	var before_save_environment: Dictionary = \
		first_host.generator().export_environment_runtime_state()
	var save_result: Dictionary = await _game_save.call("request_manual_save", "manual_3")
	# 存档完成后再取样：speed=0 时 worker 仍会把 ring 里已挂起的输入跑完，
	# 存档前取的值可能比真正写进存档的状态早一次提交。
	var expected := _capture_hashes(first_host, first_clock)
	var expected_capital: Dictionary = country_facade.cell_summary(capital_cell)
	var expected_tax: Dictionary = country_facade.tax_policy_snapshot(player_handle)
	var expected_environment: Dictionary = \
		first_host.generator().export_environment_runtime_state()
	if _hash_variant(before_save_environment) != _hash_variant(expected_environment):
		print("[save-roundtrip] environment drifted during the save call: %s" % [
			_diff_keys(before_save_environment, expected_environment)])
	if not bool(save_result.get("ok", false)):
		# 不打出 code/message 的话，一次写档失败在日志里只剩一行 FAIL，
		# 既看不出是边界没停稳还是 provider 缺 section。
		print("[save-roundtrip] manual save rejected: %s" % JSON.stringify(save_result))
	_expect("PKSV manual save completed", bool(save_result.get("ok", false)))
	var save_header: Dictionary = save_result.get("header", {})
	_expect("save includes the added module's format", _manifest_schema(
		save_header.get("provider_manifest", []), "test_extension") == 1)
	_extension.value = PackedByteArray([9])
	_expect("save header declares technology industry revision 2",
		int(save_header.get("technology_industry_revision", 0)) == 2)
	_expect("provider manifest declares technology industry revision 2",
		_manifest_schema(save_header.get("provider_manifest", []),
			"technology_industry") == 2)
	var slots: Array = _game_save.call("list_slots")
	var slot := _slot(slots, "manual_3")
	_expect("saved slot is visible and loadable",
		bool(slot.get("exists", false)) and bool(slot.get("loadable", false)))
	_expect("save restores request-time pause state",
		first_clock.paused == _saved_paused and is_zero_approx(first_clock.speed_multiplier))
	if not bool(save_result.get("ok", false)):
		_finish()
		return
	var expected_overlays := _capture_map_overlays(first_host)
	var expected_valley_fog := first_host.world_data().valley_fog.current
	_expect("the saved weather has one RGBA fog tuple per map cell",
		expected_valley_fog.size() == first_host.current_map().cell_count() * 4)
	await _verify_wiped_fog_is_never_persisted(first_host)

	# Compare frozen military bytes at load completion, before the worker starts
	# its next day. A later live hash can legitimately include new daily work.
	var saved_container: Dictionary = _game_save.get("_repository").load_slot("manual_3")
	_expect("saved dynamic world matches the committed map",
		_hash_variant(bytes_to_var(saved_container.section_bytes.dynamic_world)) == expected.dynamic_world)
	var saved_military: PackedByteArray = saved_container.section_bytes.pkmi
	var saved_clock: Dictionary = bytes_to_var(saved_container.section_bytes.world_clock)
	expected.clock = _hash_variant(saved_clock)
	_expect("saved clock records the requested pause state and speed",
		bool(saved_clock.paused) == _saved_paused and is_zero_approx(float(saved_clock.speed_multiplier)))
	var restored_clocks: Array[Dictionary] = []
	_game_save.load_completed.connect(func(_slot_id: String, _result: Dictionary) -> void:
		restored_clocks.append((_game_save.get("_world_clock") as WorldClock).export_state()), CONNECT_ONE_SHOT)
	var previous_session = first_host.get("_runtime_session")
	var previous_generation: int = previous_session.generation
	var load_begin: Dictionary = _game_flow.call("begin_load_game", "manual_3")
	_expect("load request accepted", bool(load_begin.get("ok", false)))
	var first_fog_frames: Array[Dictionary] = []
	var capture_first_fog := func(_map: MapData, world: WorldData, _generator: MapGenerator, _view) -> void:
		var fog := world.valley_fog
		first_fog_frames.append({"current": fog.current, "previous": fog.previous,
			"generation": fog.generation, "previous_generation": fog.previous_generation,
			"fog_stamp": fog.stamp, "weather_stamp": world.weather_lut_update_usec})
	var loaded_host: WorldRuntimeHost = await _wait_for_runtime(first_scene, capture_first_fog)
	_expect("load reached ready runtime", loaded_host != null)
	_expect("scene replacement closes the previous world before release", previous_session.report().state == "CLOSED")
	if loaded_host != null:
		_expect("the first cold-load weather frame is observed", first_fog_frames.size() == 1)
		if first_fog_frames.size() == 1:
			var fog := first_fog_frames[0]
			_expect("cold-load fog is reconstructed from the saved committed weather",
				not expected_valley_fog.is_empty() and fog.current == expected_valley_fog)
			_expect("cold-load fog starts on a single generation shared with weather",
				fog.generation > 0 and fog.previous_generation == fog.generation and fog.previous == fog.current
				and fog.fog_stamp > 0 and fog.fog_stamp == fog.weather_stamp)
		_expect("load restores the generation controls", _has_generation_controls(loaded_host))
		_expect("loaded world has a distinct session generation",
			int(loaded_host.session_report().generation) != previous_generation)
		_expect("the loaded scene starts with the overlays closed",
			not loaded_host.map_overlay_diagnostics().active)
		var restored_overlays := _capture_map_overlays(loaded_host)
		for mode in [OverlayMode.MODE.ELEVATION, OverlayMode.MODE.WIND_DIR]:
			_expect("overlay %d restores the saved image and stats byte for byte" % mode,
				expected_overlays.has(mode) and restored_overlays.get(mode) == expected_overlays[mode])
		loaded_host.clear_map_overlay()
		var resaved: Dictionary = await _game_save.call("request_manual_save", "manual_2")
		var reopened: Dictionary = _game_save.get("_repository").load_slot("manual_2")
		var restored_military: PackedByteArray = reopened.get("section_bytes", {}).get("pkmi", PackedByteArray())
		_expect("military bytes and MDJ1 survive restore and a second native capture exactly",
			bool(resaved.get("ok", false)) and not saved_military.is_empty()
			and restored_military == saved_military)
		var loaded_scene := loaded_host.get_parent() as PlayerGame
		var restored_guide = loaded_scene.get_node("PlayerController").clan_guide
		_expect("ordinary save keeps progress in the collapsed handbook", restored_guide.mode == "manual" and not restored_guide.dawn
			and restored_guide.collapsed and restored_guide.completed.has("home")
			and restored_guide.skipped.has("population") and restored_guide.home == capital_cell
			and loaded_scene.has_node("UI/UIRoot/ModalLayer/ClanGuideBook"))
		var loaded_clock: WorldClock = loaded_scene.get_node("WorldClock")
		var loaded_generator := loaded_host.generator()
		_expect("added module restores its own opaque state", _extension.restored
			and _extension.value == PackedByteArray([3, 1, 4, 1, 5]))
		_expect("load finalized restore-only country/economy bootstrap",
			String(loaded_generator.gameplay_start_report().get(
				"settlement_source", "")) == "save_restore")
		_expect("restored native authorities are bootstrapped",
			bool(loaded_generator.get_country_report().get("bootstrapped", false))
			and bool(loaded_generator.get_economy_report().get("bootstrapped", false)))
		_expect("restored economy trade topology is ready",
			bool(loaded_generator.get_economy_report().get("trade_topology_ready", false)))
		var actual := _capture_hashes(loaded_host, loaded_clock)
		# A restored offer may pause the presentation after world_ready. Test
		# clock restoration at the provider boundary before that UI interaction.
		_expect("load completion exposes the restored clock", restored_clocks.size() == 1)
		if not restored_clocks.is_empty():
			actual.clock = _hash_variant(restored_clocks[0])
		if str(actual.get("environment", "")) != str(expected.get("environment", "")):
			# 整份 hash 只能说"不一样"；逐键给出差异才看得出是哪个字段没进存档。
			print("[save-roundtrip] environment keys differing after load: %s" % [
				_diff_keys(expected_environment,
					loaded_host.generator().export_environment_runtime_state())])
		for key in expected:
			_expect("round-trip hash %s" % key, str(actual.get(key, "")) == str(expected[key]))
		# cell_summary 读的是 worker 已提交状态的查询副本，也就是玩家在 UI 上
		# 看到的国家。存读档前后必须逐字段一致。
		var loaded_capital: Dictionary = loaded_generator.get_country_facade() \
			.cell_summary(capital_cell)
		# 读档后主线程会为下一天重新捕获环境输入，而 worker 从恢复那一刻就拥有
		# 权威，测试读到时它可能已经提交了一天。generation 相同必须逐字段相等；
		# 前进了一次则身份/领地/科技不变，国库只可能因收税而增加。
		var saved_generation := int(expected_capital.get("generation", 0))
		var loaded_generation := int(loaded_capital.get("generation", 0))
		# generation 是全局计数：外国 Country AI 的研究推进与国库划拨同一天内
		# 也会各自 +1，AI 开着时只能断言"没有回退"。
		var country_ai = loaded_generator.get_country_ai_facade()
		var ai_mutates_foreign: bool = country_ai != null and country_ai.is_configured() \
			and String(country_ai.report().get("mode", "OFF")) == "ACTIVE"
		_expect("loaded country starts from the saved generation (%d -> %d)" % [
			saved_generation, loaded_generation],
			loaded_generation == saved_generation or loaded_generation == saved_generation + 1
			or (ai_mutates_foreign and loaded_generation > saved_generation))
		for key in ["country_handle", "technology_count", "territory_count",
				"nonzero_good_count"]:
			_expect("capital country %s survives save/load (%s -> %s)" % [
				key, str(expected_capital.get(key)), str(loaded_capital.get(key))],
				str(loaded_capital.get(key)) == str(expected_capital.get(key)))
		if loaded_generation == saved_generation:
			_expect("capital country cash survives save/load exactly (%s -> %s)" % [
				str(expected_capital.get("cash")), str(loaded_capital.get("cash"))],
				int(loaded_capital.get("cash", -1)) == int(expected_capital.get("cash", -2)))
		else:
			_expect("capital country cash continues from the saved treasury (%s -> %s)" % [
				str(expected_capital.get("cash")), str(loaded_capital.get("cash"))],
				int(loaded_capital.get("cash", -1)) >= int(expected_capital.get("cash", 0)))
		var loaded_tax: Dictionary = loaded_generator.get_country_facade() \
			.tax_policy_snapshot(player_handle)
		_expect("country tax policy survives save/load",
			str(loaded_tax.get("rates", "")) == str(expected_tax.get("rates", "")))
		_expect("load rebinds a valid player country for vision",
			loaded_host.player_country_slot() >= 0)
		_expect("load preserves non-empty explored progress",
			_count_nonzero(loaded_host.current_map().explored_arr) > 0)
		_expect("loaded clock retains request-time pause state and zero speed",
			not restored_clocks.is_empty() and bool(restored_clocks[0].paused) == _saved_paused
			and is_zero_approx(float(restored_clocks[0].speed_multiplier)))
		_expect("the committed GM popup policy survives restore",
			loaded_host.get_gm_toggle_state("ui.suppress_popups").get("enabled") == true
			and loaded_host.get_gm_toggle_state("ui.hide_all_except_gm").get("enabled") == false)
		await _verify_post_restore_cycle(loaded_host, loaded_clock)
		_expect("the pending GM popup policy change applies after restore",
			loaded_host.get_gm_toggle_state("ui.suppress_popups").get("enabled") == false)
	_finish()


func _capture_map_overlays(host: WorldRuntimeHost) -> Dictionary:
	var captured := {}
	for mode in [OverlayMode.MODE.ELEVATION, OverlayMode.MODE.WIND_DIR]:
		var before: int = host.map_overlay_diagnostics().refresh_count
		host.set_map_overlay({"mode": mode})
		var diag := host.map_overlay_diagnostics()
		var image := host._map_overlay_image
		var built: bool = diag.refresh_count == before + 1 and image != null \
			and host._map_overlay_layer.has_cell_lut_texture(host._map_overlay_tex)
		_expect("overlay %d generates and binds its texture when opened" % mode, built)
		if built:
			captured[mode] = [image.get_data(), var_to_bytes(diag.last_result.stats)]
	return captured


## Changing the display copy must not change the authoritative saved exploration.
func _verify_wiped_fog_is_never_persisted(host: WorldRuntimeHost) -> void:
	var ext: DCWorldExt = host.generator().get_data_core_world_ext()
	var committed: PackedByteArray = ext.get_runtime_vision_frame(-1).explored_arr
	var altered := committed.duplicate()
	var unexplored := altered.find(0)
	_expect("fixture contains unexplored terrain", unexplored >= 0)
	if unexplored >= 0:
		altered[unexplored] = 1
	host.current_map().explored_arr = altered
	var guarded: Dictionary = await _game_save.call("request_manual_save", "manual_2")
	host.current_map().explored_arr = committed
	_expect("native exploration can be saved with a corrupted display copy", bool(guarded.get("ok", false)))
	if not bool(guarded.get("ok", false)):
		return
	var probe: Dictionary = _game_save.call("prepare_load", "manual_2")
	var sections: Dictionary = probe.get("bundle", {}).get("sections", {})
	var header = preload("res://scripts/game/pksr_bundle_header.gd")
	var expected: int = header.SECTION_VISION | header.SECTION_BIO | header.SECTION_CLIMATE_CALENDAR
	var mask := header.section_mask(sections.simulation_runtime)
	_expect("the committed bundle owns exploration, species and the climate draw",
		(mask & expected) == expected)
	_expect("the display files contain no duplicate simulation seeds",
		not sections.pkfg.has("explored") and not sections.pkfg.has("fog_enabled")
		and not sections.dynamic_world.cells.has("cell_bio_occupancy_bits")
		and not sections.world_clock.has("rng_state") and not sections.world_clock.has("climate_rng_year"))
	var bytes: PackedByteArray = sections.pkmi
	_expect("the same bundle provides nonempty story and military checkpoint sections",
		sections.pknr is Dictionary and not sections.pknr.is_empty()
		and bytes.size() > 28 and bytes.decode_u32(bytes.size() - 28) == 0x314a444d)
	print("ARCHIVE_AUTHORITY day=", ext.runtime_committed_day(), " native_mask=", mask & expected,
		" mirror_altered=", unexplored, " PKMI=", bytes.size())


func _verify_post_restore_cycle(host: WorldRuntimeHost, clock: WorldClock) -> void:
	var generator := host.generator()
	var player := host.get_parent().get_node("PlayerController") as PlayerController
	var start_day := clock.day_index()
	var target_day := start_day + 6
	var start_economy: Dictionary = generator.get_economy_report()
	var start_newest_day := int(start_economy.get("newest_state_day", -1))
	print("[save-roundtrip/post-restore] before cycle clock=%s country=%s economy=%s" % [
		JSON.stringify(clock.export_state()),
		JSON.stringify(generator.get_country_report()),
		JSON.stringify(start_economy),
	])
	clock.set_speed(1.0)
	clock.pause(false)
	var submitted_offer := -1
	for frame in range(1200):
		await get_tree().process_frame
		var offer: Dictionary = player.narrative_service().active_offer()
		if not offer.is_empty() and int(offer.offer_id) != submitted_offer:
			if not _answer_narrative(player, generator, offer):
				break
			# The published offer can remain visible until the worker receives the choice.
			submitted_offer = int(offer.offer_id)
		clock.pause(false)
		var economy: Dictionary = generator.get_economy_report()
		if bool(economy.get("fatal", false)):
			break
		if clock.day_index() >= target_day and \
				int(economy.get("newest_state_day", -1)) > start_newest_day:
			print("[save-roundtrip/post-restore] cycle completed day=%d frame=%d economy=%s" % [
				clock.day_index(), frame, JSON.stringify(economy),
			])
			_expect("loaded runtime advances through a full economy settlement cycle", true)
			_expect("loaded economy remains non-fatal after its first settlement cycle",
				not bool(economy.get("fatal", false)))
			clock.set_speed(0.0)
			return
	print("[save-roundtrip/post-restore] timeout clock=%s country=%s economy=%s" % [
		JSON.stringify(clock.export_state()),
		JSON.stringify(generator.get_country_report()),
		JSON.stringify(generator.get_economy_report()),
	])
	_expect("loaded runtime advances through a full economy settlement cycle", false)
	_expect("loaded economy remains non-fatal after its first settlement cycle",
		not bool(generator.get_economy_report().get("fatal", false)))
	clock.set_speed(0.0)


func _answer_narrative(player: PlayerController, generator: MapGenerator,
		offer: Dictionary) -> bool:
	var options: Array = offer.get("options", [])
	var index := -1
	for i in range(options.size()):
		if bool(options[i].get("eligible", false)):
			index = i
			break
	_expect("the restored session has an eligible narrative choice", index >= 0)
	if index < 0:
		return false
	var day := int(generator.get_runtime_thread_report().get("simulation_committed_day", -1))
	var result: Dictionary = player.narrative_flow().on_option_chosen(
		int(offer.offer_id), int(offer.offer_generation), index)
	var accepted := bool(result.get("ok", false)) and bool(result.get("pending", false)) \
		and int(result.get("effective_day", -1)) == day + 1
	_expect("the narrative choice is accepted for the day after the blocked commit", accepted)
	if accepted:
		var offer_id := int(offer.offer_id)
		player.narrative_service().choice_resolved.connect(func(record: Dictionary) -> void:
			_expect("the accepted choice settles in the following commit",
				int(record.get("offer_id", -1)) == offer_id and int(record.get("resolved_day", -1)) == day + 1)
			player.narrative_flow().on_outcome_acknowledged(), CONNECT_ONE_SHOT)
		print("ROUNDTRIP_NARRATIVE_CHOICE day=%d effective_day=%d event=%s" % [
			day, int(result.effective_day), String(offer.event_id)])
	return accepted


func _advance_days(host: WorldRuntimeHost, clock: WorldClock, days: int) -> void:
	var generator := host.generator()
	var target := clock.day_index() + days
	clock.set_speed(8.0)
	clock.pause(false)
	for _frame in range(4800):
		await get_tree().process_frame
		# Presentation offers can pause a real player. This fixture explicitly
		# advances simulation; pause(false) still respects authority fault holds.
		clock.pause(false)
		var economy: Dictionary = generator.get_economy_report()
		if bool(economy.get("fatal", false)):
			break
		if clock.day_index() >= target and not bool(economy.get("epoch_active", false)):
			break
	clock.set_speed(0.0)


func _advance_to_first_settlement(host: WorldRuntimeHost, clock: WorldClock) -> bool:
	var generator := host.generator()
	clock.set_speed(4.0)
	clock.pause(false)
	for _frame in range(2400):
		await get_tree().process_frame
		# Presentation offers can pause a real player. This fixture explicitly
		# advances simulation; pause(false) still respects authority fault holds.
		clock.pause(false)
		var economy: Dictionary = generator.get_economy_report()
		if bool(economy.get("fatal", false)):
			break
		if int(economy.get("last_committed_day", -1)) >= 0 \
				and not bool(economy.get("epoch_active", false)):
			clock.set_speed(0.0)
			return true
	clock.set_speed(0.0)
	print("[save-roundtrip] first settlement not reached economy=%s" % JSON.stringify(
		generator.get_economy_report()))
	return false


func _has_generation_controls(host: WorldRuntimeHost) -> bool:
	var cfg: MapConfig = host.generator()._last_cfg
	return cfg != null \
		and cfg.terrain_ruggedness == GENERATION_CONTROLS.terrain_ruggedness \
		and cfg.terrain_diversity == GENERATION_CONTROLS.terrain_diversity \
		and cfg.mineral_abundance == GENERATION_CONTROLS.mineral_abundance


func _wait_for_runtime(previous_scene, observe_first_display: Callable = Callable()) -> WorldRuntimeHost:
	for _frame in range(2400):
		await get_tree().process_frame
		var scene_ref := get_tree().current_scene
		if scene_ref == null or scene_ref == previous_scene or not scene_ref is PlayerGame:
			continue
		var host := scene_ref.get_node_or_null("RuntimeHost") as WorldRuntimeHost
		if host != null and observe_first_display.is_valid():
			host.world_ready.connect(observe_first_display, CONNECT_ONE_SHOT)
			observe_first_display = Callable()
		if host != null and not host.last_world_generation_error.is_empty():
			print("[save-roundtrip] world failed: %s" % JSON.stringify(host.last_world_generation_error))
			return null
		if host != null and host.is_runtime_ready_for_ticks() \
				and host.current_map() != null and host.generator() != null \
				and bool(host.generator().gameplay_start_report().get("ok", false)):
			await get_tree().process_frame
			return host
	return null


func _capture_hashes(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.generator()
	var hashes := {}
	hashes.clock = _hash_variant(clock.export_state())
	var world: Dictionary = generator.get_data_core_world().serialize()
	world.cells.erase("cell_bio_occupancy_bits")
	hashes.dynamic_world = _hash_variant(world)
	hashes.species = _hash_variant(host.current_map().bio_occupancy_bits_arr)
	hashes.environment = _hash_variant(generator.export_environment_runtime_state())
	hashes.country = str(generator.get_country_facade().report().get("state_hash", ""))
	hashes.economy = str(generator.get_economy_facade().report().get("state_hash", ""))
	hashes.session = _hash_variant(_game_flow.call("session"))
	# The display is populated by the restored authority before the first new day.
	hashes.explored = _hash_variant(host.current_map().explored_arr)
	return hashes


func _diff_keys(before: Dictionary, after: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var keys := before.keys()
	for key in after.keys():
		if not before.has(key):
			keys.append(key)
	for key in keys:
		if not after.has(key) or not before.has(key):
			out.append("%s(missing)" % str(key))
		elif _hash_variant(before[key]) != _hash_variant(after[key]):
			var detail := ""
			if before[key] is Dictionary and after[key] is Dictionary:
				detail = str(_diff_keys(before[key], after[key]))
			out.append("%s%s" % [str(key), detail])
	return out


func _hash_variant(value) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(value))
	return context.finish().hex_encode()


func _count_nonzero(values: PackedByteArray) -> int:
	var count := 0
	for value in values:
		count += 1 if value != 0 else 0
	return count


func _slot(slots: Array, slot_id: String) -> Dictionary:
	for value in slots:
		if String((value as Dictionary).get("slot_id", "")) == slot_id:
			return value
	return {}


func _manifest_schema(manifest, provider_id: String) -> int:
	if not manifest is Array:
		return -1
	for value in manifest:
		if value is Dictionary and String(value.get("provider_id", "")) == provider_id:
			return int(value.get("schema_version", -1))
	return -1


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)


func _finish() -> void:
	print("game save round-trip: %d failures" % _failures.size())
	if not _failures.is_empty() or _game_flow == null:
		get_tree().quit(1)
	else:
		# Exercise the real close + pending-write drain, not only SceneTree disposal.
		await _game_flow.quit_game()
