extends SceneTree


var _failures := 0
var _capture_dir := ""
## 卷宗开着时事件是否走到了静置路径（本次改动的验收点之一）。
var _deferred_seen := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# macOS window-mode changes can process frames and deferred calls from inside
	# GameSettings._ready. Wait for the final autoload, then leave its ready call,
	# before adding a scene or overriding the viewport used by these assertions.
	while not root.has_node("GameFlow"):
		await root.child_entered_tree
	var flow := root.get_node("GameFlow")
	if not flow.is_node_ready():
		await flow.ready
	await process_frame
	# 此测试的宽/窄断言使用 1:1 逻辑视口；缩放覆盖由截图 QA 单独验证。
	# 经 MobileUIScaling 设成 100%：它在窗口改尺寸时按本机设置重算缩放，
	# 直接写 content_scale_factor 会被下面的 root.size 冲掉。
	root.get_node("GameSettings/MobileUIScaling").call("configure", 100)
	for argument in OS.get_cmdline_user_args():
		var normalized := argument.trim_prefix("--")
		if normalized.begins_with("capture_dir="):
			_capture_dir = normalized.trim_prefix("capture_dir=")
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	var packed := load("res://scenes/player_game.tscn") as PackedScene
	var game := packed.instantiate()
	var runtime: WorldRuntimeHost = game.get_node("RuntimeHost")
	root.add_child(game)
	await runtime.world_ready
	await process_frame
	await process_frame

	var ui := game.get_node("UI") as GameUIManager
	var clock := game.get_node("WorldClock") as WorldClock
	var bar := game.get_node_or_null("UI/UIRoot/HUDLayer/CountryActionBar") as CountryActionBar
	var panel := game.get_node_or_null("UI/UIRoot/PanelLayer/CountryPanel") as CountryPanel
	_expect("country action bar exists", bar != null)
	_expect("country panel exists", panel != null)
	if bar == null or panel == null:
		_finish()
		return
	_expect("country panel starts closed", not panel.is_panel_open())
	var buttons: Dictionary = bar.get("_buttons")
	_expect("country action bar has five sections", buttons.size() == 5)
	_expect("economy replaces taxation in country actions",
		buttons.has("economy") and not buttons.has("taxation"))
	_expect("politics hosts ideology in country actions",
		buttons.has("politics") and not buttons.has("ideology"))
	for button_value in buttons.values():
		var action := button_value as Button
		var action_icons := action.find_children("*", "TextureRect", true, false) \
			if action != null else []
		var captions := action.find_children("*", "Label", true, false) \
			if action != null else []
		_expect("country action uses icon plus caption",
			action != null and action.text.is_empty() and captions.size() == 1)
		_expect("country action icon is compact",
			action_icons.size() == 1 and (action_icons[0] as TextureRect) \
				.custom_minimum_size.x == CountryActionBar.ICON_SIZE)
		_expect("country action has no nested badge",
			action != null and action.find_children("*", "IconBadge", true, false).is_empty())
	_expect("country action bar is compact", bar.size.x <= 422.0)
	# Check the opening gate separately from the full navigation of an
	# established realm. A failed or foreign claim must not open politics.
	var player := game.get_node("PlayerController")
	var local_country := int(player._player_country_handle)
	_expect("unsettled realm starts without politics", local_country != 0 and buttons.politics.disabled)
	player.panel_access.observe_receipt(local_country, {"country_handle": local_country, "code": "CLAIMED", "ok": false})
	player.panel_access.observe_receipt(local_country, {"country_handle": local_country + 1, "code": "CLAIMED", "ok": true})
	_expect("failed and foreign claims cannot unlock politics", buttons.politics.disabled)
	player.panel_access.observe_receipt(local_country, {"country_handle": local_country, "code": "CLAIMED", "ok": true})
	_expect("local successful settlement unlocks politics", not buttons.politics.disabled)
	var history: Dictionary = player.panel_access.capture()
	history.opened.merge({"military": true, "diplomacy": true}, true)
	player.panel_access.restore(player, {"country_panel_access": history})
	await process_frame
	var paused_before := clock.paused
	for section_id in ["technology", "politics", "economy", "military"]:
		var button := buttons.get(section_id) as Button
		_expect("%s action exists" % section_id, button != null)
		if button != null:
			_expect("%s action enabled" % section_id, not button.disabled)
			button.pressed.emit()
			await process_frame
			_expect("%s panel opens" % section_id,
				panel.is_panel_open() and panel.current_section() == section_id)
			await _capture_workspace(section_id)
			if section_id == "economy":
				# 国库页的军费板块读经济章模型的 `military` 段。以前经济章不装配
				# 这一段，板块永远「暂不可用 / 军事账目尚未就绪」。
				var fiscal_military: Dictionary = panel.get("_model").get("military", {})
				_expect("economy model carries the military spending section",
					not fiscal_military.is_empty())
				_expect("fiscal military section publishes the envelope channels",
					fiscal_military.has("budget_wage_bp")
						and fiscal_military.has("wage_paid_last_period"))
				if fiscal_military.get("facade") != null:
					_expect("fiscal military section is available in a live session",
						bool(fiscal_military.get("available", false)))
	# 军事面板（design §14.3）：军事机构未接通时必须给出可读的原因，接通时必须
	# 有八个页签；两种情况下章节导航与动作条都不能被禁用。
	var military_button := buttons.get("military") as Button
	_expect("military action is enabled", military_button != null \
		and not military_button.disabled and not military_button.tooltip_text.contains("尚未开放"))
	var military_workspace := panel.get("_military_workspace") as Control
	_expect("country panel mounts the military workspace",
		military_workspace != null and military_workspace.visible \
			and panel.current_section() == "military")
	if military_workspace != null:
		_expect("military workspace announces its five chapters",
			military_workspace.call("chapter_ids") == PackedStringArray(
				["overview", "corps", "war", "armies", "forces"]))
		var military_model: Dictionary = panel.get("_model").get("military", {})
		var military_available := bool(military_model.get("available", false))
		print("[military] available=%s reason=%s" % [military_available,
			String(military_model.get("reason", ""))])
		if military_available:
			# Opening a chapter flushes a coalesced publication before we
			# inspect its widgets, even when the display clock is paused.
			military_workspace.call("select_chapter", "overview")
			var military_vm = military_workspace.call("view_model")
			_expect("military view model reads the native country snapshot",
				military_vm != null and military_vm.available() \
					and not military_vm.snapshot().is_empty())
			_expect("military catalog exposes unit and equipment rows",
				(military_vm.catalog().get("units", []) as Array).size() > 0
					or military_vm.catalog().get("categories", null) != null)
			# 地块名不再是「未命名地块」：具名聚落 > 地区名 > 地块序号。名字表由
			# Economy 的聚落快照装配，读视图可能还在 worker 侧排队（此时计数为 0、
			# 面板写地区名），所以这里钉的是降级链，条数只作日志诊断。
			print("[military] settlement cell names=%d"
				% int(military_vm.call("cell_name_count")))
			_expect("cell names never fall back to the 未命名 placeholder",
				String(military_vm.call("cell_name", 0)).find("未命名") < 0)
		else:
			_expect("military workspace explains why it is unavailable",
				not String(military_model.get("reason", "")).is_empty())
		military_workspace.call("select_chapter", "forces")
		_expect("military chapter navigation switches pages",
			String(military_workspace.call("current_chapter")) == "forces")
		military_workspace.call("select_chapter", "overview")
	# 外交面板（docs/ui/diplomacy-workspace.md）：已解锁，且必须真的接上会话世界。
	# 「名录非空」不能当断言（开局可能还没接触到任何国家），这里钉的是数据通路：
	# 模型带上了 generator、领土镜像可读、句柄解析与战事通路都成立。
	var military_vm_for_binding = military_workspace.call("view_model") \
		if military_workspace != null else null
	if military_vm_for_binding != null:
		_expect("military view model binds the session world",
			bool(military_vm_for_binding.call("session_bound")))
	var diplomacy_button := buttons.get("diplomacy") as Button
	_expect("diplomacy action is enabled", diplomacy_button != null \
		and not diplomacy_button.disabled \
		and not diplomacy_button.tooltip_text.contains("尚未开放"))
	if diplomacy_button != null:
		diplomacy_button.pressed.emit()
		await process_frame
		await process_frame
		var diplomacy_workspace := panel.get("_diplomacy_workspace") as Control
		_expect("country panel mounts the diplomacy workspace",
			diplomacy_workspace != null and diplomacy_workspace.visible \
				and panel.current_section() == "diplomacy")
		var diplomacy_model: Dictionary = panel.get("_model")
		var diplomacy_section: Dictionary = diplomacy_model.get("diplomacy", {})
		_expect("diplomacy section is available in a live session",
			bool(diplomacy_section.get("available", false)))
		var diplomacy_map = diplomacy_section.get("map")
		_expect("diplomacy section carries the session world",
			diplomacy_map != null and diplomacy_map.has_method("cell_count"))
		if diplomacy_map != null:
			var owners := CountryMapQuery.owner_map(null, {}, diplomacy_map)
			_expect("diplomacy reads the territory mirror the borders use",
				owners.size() > 0
					and owners.size() == int(diplomacy_map.call("cell_count")))
		if diplomacy_workspace != null:
			_expect("diplomacy workspace announces its three chapters",
				diplomacy_workspace.call("chapter_ids") == PackedStringArray(
					["overview", "countries", "wars"]))
			var diplomacy_vm = diplomacy_workspace.call("view_model")
			_expect("diplomacy view model wraps the session military model",
				diplomacy_vm != null and diplomacy_vm.call("view_military") != null
					and bool(diplomacy_vm.call("view_military").call("session_bound")))
			diplomacy_workspace.call("select_chapter", "wars")
			_expect("diplomacy chapter navigation switches pages",
				String(diplomacy_workspace.call("current_chapter")) == "wars")
			diplomacy_workspace.call("select_chapter", "overview")
			await _capture_workspace("diplomacy")
	var navigation: Dictionary = panel.navigation_report()
	_expect("country dossier has one complete chapter navigation system",
		int(navigation.get("desktop_count", 0)) == 5
		and int(navigation.get("mobile_count", 0)) == 5
		and String(navigation.get("active", "")) == "diplomacy")
	_expect("wide country dossier uses the archival bookmark rail",
		bool(navigation.get("desktop_visible", false))
		and not bool(navigation.get("mobile_visible", true)))
	var dossier_buttons: Dictionary = panel.get("_nav_buttons")
	var technology_chapter := dossier_buttons.get("technology") as Button
	if technology_chapter != null:
		technology_chapter.pressed.emit()
		await process_frame
	_expect("country dossier chapter navigation switches the live workspace",
		panel.current_section() == "technology")
	_expect("opening country affairs does not pause", clock.paused == paused_before)

	ui.open_country_section("politics")
	await process_frame
	await process_frame
	var politics_workspace := panel.get("_politics_workspace") as Control
	if politics_workspace != null and politics_workspace.has_method("select_tab"):
		politics_workspace.select_tab("ideology")
	var ideology_workspace := politics_workspace.get_node_or_null("Root/Pages/IdeologyScroll/Ideology") as Control \
		if politics_workspace != null else null
	var ideology_model: Dictionary = panel.get("_model").get("politics", {}).get("ideology", {})
	_expect("politics workspace opens for the politics action",
		politics_workspace != null and ideology_workspace != null and ideology_workspace.is_visible_in_tree() \
			and panel.current_section() == "politics")
	_expect("ideology section snapshot is available",
		bool(ideology_model.get("available", false)))
	_expect("ideology empty collection still shows catalog slot capacity",
		ideology_workspace != null and int(ideology_workspace.call("slots_capacity")) > 0)
	_expect("ideology empty state explains the first draw",
		ideology_workspace != null and bool(ideology_workspace.call("empty_state_visible"))
		and not String(ideology_workspace.call("hint_text")).contains("暂不可用"))
	# Ideology points start at zero and only accrue from growth, so a fresh
	# session shows a disabled draw with the cost explained, plus open niches.
	_expect("ideology draw waits for accrued points on a fresh session",
		ideology_workspace != null and bool(ideology_workspace.call(
			"offer_button_disabled"))
		and String(ideology_workspace.call("points_text")) == "0.00"
		and String(ideology_workspace.call("hint_text")).contains("理念点"))
	_expect("ideology deck table reports open slot capacity",
		ideology_workspace != null
		and int(ideology_workspace.call("niche_count", 1)) >= 2
		and int(ideology_workspace.call("niche_count", 2)) >= 1)

	ui.open_country_section("economy")
	await process_frame
	var model: Dictionary = panel.get("_model")
	var fixed_currency_raw := TaxLaneEditor.parse_value_text("900", 0, 1)
	_expect("fixed tax UI converts player currency to native subunits",
		fixed_currency_raw == 9000000)
	_expect("fixed tax UI formats native subunits as player currency",
		TaxLaneEditor._format_value(fixed_currency_raw, 1, false) == "900")
	var fixed_negative_raw := TaxLaneEditor.parse_value_text("-800", 0, 1)
	_expect("fixed tax UI preserves negative currency text",
		fixed_negative_raw == -8000000 and
		TaxLaneEditor._format_value(fixed_negative_raw, 1, false) == "-800")
	_expect("country summary is available", bool(model.get("available", false)))
	_expect("country summary has a name", not String(model.get("country_name", "")).is_empty())
	_expect("country summary has territory", int(model.get("territory_count", 0)) > 0)
	var treasury: Dictionary = model.get("treasury", {})
	_expect("economy summary exposes the native treasury",
		bool(treasury.get("available", false)) \
			and int(treasury.get("cash", -1)) == int(model.get("cash", -2)))
	var dossier := panel.get("_economy_dossier") as EconomyDossier
	_expect("economy dossier opens on the overview chapter",
		dossier != null and dossier.visible and panel.current_section() == "economy"
		and dossier.current_chapter() == "overview")
	_expect("economy dossier KPI strip reads the live country",
		dossier != null and dossier.kpi_texts().size() == 5 and dossier.view_model().available())
	if dossier != null:
		dossier.select_chapter("treasury")
		await process_frame
	var economy := panel.get("_economy_workspace") as Control
	_expect("treasury chapter hosts the treasury workspace",
		economy != null and economy.is_visible_in_tree() and dossier.current_chapter() == "treasury")
	_expect("economy workspace shows current treasury cash",
		economy != null and String(economy.call("cash_text")) \
			== String(treasury.get("cash_text", "")))
	_expect("economy workspace renders every nonzero treasury good",
		economy != null and int(economy.call("visible_good_count")) \
			== int(treasury.get("nonzero_good_count", -1)))
	dossier.select_chapter("tax")
	_expect("tax chapter opens income taxes without duplicate top navigation",
		dossier.current_chapter() == "tax" and economy.get("_page") == "income"
		and not (economy.get("_tabs") as Control).visible
		and (economy.get("_tax_tabs") as Control).visible)
	var policy: Dictionary = model.get("tax_policy", {})
	var presentation: Dictionary = model.get("tax_presentation", {})
	var income_pres: Dictionary = presentation.get("income", {})
	var unlocked_professions: Array = income_pres.get("unlocked", [])
	var first_profession := String((unlocked_professions[0] as Dictionary).get("id", "")) \
		if not unlocked_professions.is_empty() else ""
	var first_tax_row_id := int(economy.call(
		"tax_row_instance_id", "income", first_profession))
	_expect("income tax page renders default and unlocked profession rows",
		bool(policy.get("ok", false)) and bool(presentation.get("ok", false)) and
		int(economy.call("tax_row_count", "income")) ==
			unlocked_professions.size() + 1 and first_tax_row_id != 0)
	_expect("income tax rows use localized profession names",
		not unlocked_professions.is_empty() and String(economy.call(
			"tax_row_name_text", "income", first_profession)) ==
			String((unlocked_professions[0] as Dictionary).get("display_name", "")))
	var default_rates: PackedInt32Array = policy.get(
		"default_rates", PackedInt32Array())
	var income_default := int(default_rates[0]) if not default_rates.is_empty() else 0
	var preview_default := 79 if income_default == 80 else 80
	economy.call("preview_default_rate_for_test", "income", "income", preview_default)
	_expect("default tax edits preview immediately on inherited rows",
		int(economy.call("tax_row_rate", "income", "__default__", "income")) ==
			preview_default and
		(first_profession.is_empty() or int(economy.call(
			"tax_row_rate", "income", first_profession, "income")) ==
				preview_default))
	economy.call("refresh_model", model)
	await create_timer(EconomyWorkspace.LIVE_REFRESH_INTERVAL_MSEC / 1000.0 + 0.05).timeout
	_expect("authoritative refresh does not snap back an active tax preview",
		first_profession.is_empty() or int(economy.call(
			"tax_row_rate", "income", first_profession, "income")) ==
				preview_default)
	economy.call("set_model", model)
	_expect("reopening tax workspace clears unconfirmed previews",
		int(economy.call("tax_row_rate", "income", "__default__", "income")) ==
			income_default and
		(first_profession.is_empty() or int(economy.call(
			"tax_row_rate", "income", first_profession, "income")) ==
				income_default))
	economy.call("preview_default_rate_for_test", "income", "income", preview_default)
	economy.call("confirm_default_rate_for_test", "income", "income")
	_expect("confirmed default tax keeps its optimistic next-day presentation",
		int(economy.call("pending_default_rate_for_test", "income")) ==
			preview_default and
		(first_profession.is_empty() or int(economy.call(
			"tax_row_rate", "income", first_profession, "income")) ==
				preview_default))
	economy.call("refresh_model", model)
	await create_timer(EconomyWorkspace.LIVE_REFRESH_INTERVAL_MSEC / 1000.0 + 0.05).timeout
	_expect("stale policy snapshots preserve the confirmed default tax",
		first_profession.is_empty() or int(economy.call(
			"tax_row_rate", "income", first_profession, "income")) ==
				preview_default)
	if not first_profession.is_empty():
		var item_base := int(economy.call(
			"tax_row_rate", "income", first_profession, "income"))
		var item_draft := item_base + 3 if item_base <= 97 else item_base - 3
		economy.call("preview_item_rate_for_test", "income", first_profession,
			"income", item_draft)
		_expect("profession override draft stays on the edited row",
			int(economy.call("tax_row_rate", "income", first_profession, "income"))
				== item_draft)
		economy.call("refresh_model", model)
		await create_timer(EconomyWorkspace.LIVE_REFRESH_INTERVAL_MSEC / 1000.0 + 0.05).timeout
		_expect("live refresh does not snap a profession override draft",
			int(economy.call("tax_row_rate", "income", first_profession, "income"))
				== item_draft)
		economy.call("set_model", model)
		_expect("reopening tax workspace clears unconfirmed item drafts",
			int(economy.call("tax_row_rate", "income", first_profession, "income"))
				!= item_draft)
	var unlocked_profession_ids := {}
	for item in unlocked_professions:
		unlocked_profession_ids[String((item as Dictionary).get("id", ""))] = true
	var locked_profession := ""
	for raw_id in policy.get("profession_ids", PackedStringArray()):
		if not unlocked_profession_ids.has(String(raw_id)):
			locked_profession = String(raw_id)
			break
	_expect("locked professions stay hidden from the income page",
		locked_profession == "" or int(economy.call(
			"tax_row_instance_id", "income", locked_profession)) == 0)
	economy.call("select_page_for_test", "consumption")
	var import_pres: Dictionary = presentation.get("import", {})
	_expect("goods tax page exposes all unlocked goods once",
		int(economy.call("tax_row_count", "consumption")) ==
			(presentation.get("consumption", {}).get("unlocked", []) as Array).size() + 1)
	_expect("tariffs have no separate page", not EconomyWorkspace.TAX_PAGE_IDS.has("tariff"))
	var tax_rows: Dictionary = economy.get("_rows")
	for item in import_pres.get("unlocked", []):
		var row: Dictionary = tax_rows.get("consumption:%s" % String(item.id), {})
		_expect("tradeable good combines transaction and both tariff lanes",
			row.get("spins", {}).has_all(["consumption", "import", "export"]))
	economy.call("select_page_for_test", "income")
	economy.call("refresh_model", model)
	_expect("daily tax refresh reuses cached row nodes",
		first_tax_row_id == 0 or int(economy.call(
			"tax_row_instance_id", "income", first_profession)) ==
			first_tax_row_id)
	economy.call("select_page_for_test", "treasury")

	var presented := CountryViewModel.present_treasury({
		"ok": true,
		"cash": 123456789,
		"good_ids": PackedStringArray(["grain"]),
		"quantities": PackedInt64Array([1250]),
	})
	var presented_goods: Array = presented.get("goods", [])
	var grain_profile = GoodProfileRegistry.profile_by_id("grain")
	_expect("treasury presentation localizes goods",
		presented_goods.size() == 1 and grain_profile != null \
			and String(presented_goods[0].get("display_name", "")) \
				== String(grain_profile.display_name))
	_expect("treasury presentation applies fixed-point scales",
		String(presented.get("cash_text", "")) == "1.23万" \
			and String(presented_goods[0].get("quantity_text", "")) == "1.25")
	var synthetic_model := {
		"available": true,
		"country_name": "测试国家",
		"treasury": presented,
	}
	economy.call("set_model", synthetic_model)
	var economy_id: int = economy.get_instance_id()
	var grain_row_id := int(economy.call("good_row_instance_id", "grain"))
	var updated_presented := CountryViewModel.present_treasury({
		"ok": true,
		"cash": 223456789,
		"good_ids": PackedStringArray(["grain"]),
		"quantities": PackedInt64Array([2500]),
	})
	synthetic_model["treasury"] = updated_presented
	economy.call("refresh_model", synthetic_model)
	_expect("daily economy refresh preserves workspace and treasury rows",
		economy.get_instance_id() == economy_id \
			and int(economy.call("good_row_instance_id", "grain")) == grain_row_id)
	_expect("daily economy refresh patches visible values",
		String(economy.call("cash_text")) == "2.23万" \
			and String(economy.call("good_value_text", "grain")) == "2.5")
	# 合成财政快照期间暂停仿真日 tick：否则真实 country_committed 会把
	# 真实模型刷进工作区，覆盖合成快照，断言结果取决于时钟落点。
	var economy_race_paused := clock.paused
	clock.paused = true
	var live_summary := synthetic_model.duplicate(true)
	live_summary["current_day"] = 100
	live_summary["fiscal"] = {
		"collected": PackedInt64Array([10000, 0, 0, 0, 0]),
	}
	economy.call("set_model", live_summary)
	_expect("economy summary paints immediately when opened",
		String(economy.call("tax_text")) == "1")
	var burst_summary := live_summary.duplicate(true)
	burst_summary["current_day"] = 101
	burst_summary["fiscal"] = {
		"collected": PackedInt64Array([20000, 0, 0, 0, 0]),
	}
	economy.call("refresh_model", burst_summary)
	burst_summary = burst_summary.duplicate(true)
	burst_summary["current_day"] = 102
	burst_summary["fiscal"] = {
		"collected": PackedInt64Array([30000, 0, 0, 0, 0]),
	}
	economy.call("refresh_model", burst_summary)
	_expect("rapid economy ticks retain the stable rendered summary",
		String(economy.call("tax_text")) == "1")
	# 慢帧环境下（无头 + 原生仿真占帧）SceneTreeTimer 与 _process 的
	# 200ms 窗口对齐是竞态；改为轮询截止，语义不变：合并后的更新必须
	# 应用最新财政快照。
	var coalesce_deadline := Time.get_ticks_msec() + 2000
	while String(economy.call("tax_text")) != "3" \
			and Time.get_ticks_msec() < coalesce_deadline:
		await process_frame
	_expect("coalesced economy summary applies the newest fiscal snapshot",
		String(economy.call("tax_text")) == "3")
	clock.paused = economy_race_paused

	ui.open_country_section("technology")
	await process_frame
	var workspace := panel.get("_technology_workspace") as Control
	var tree: Control = workspace.tree_view() if workspace != null else null
	var tree_id := tree.get_instance_id() if tree != null else 0
	ui.refresh_country_summary()
	_expect("daily research refresh preserves the tree view",
		tree != null and tree.get_instance_id() == tree_id)
	_expect("technology tree shares one effects layer without per-technology nodes",
		tree != null and tree.get_child_count() == 1 and tree.has_node("ResearchEffects"))

	var layout := panel.layout_diagnostics()
	var dialog_rect: Rect2 = layout.get("dialog_rect", Rect2())
	var viewport_rect: Rect2 = layout.get("viewport_rect", root.get_visible_rect())
	print("[country-layout] dialog=%s viewport=%s" % [dialog_rect, viewport_rect])
	_expect("country dialog stays in viewport", viewport_rect.encloses(dialog_rect))
	_expect("country dialog clears top bar", dialog_rect.position.y >= PlayerTopBar.BAR_HEIGHT)
	_expect("country dialog fills available viewport width",
		dialog_rect.size.x >= viewport_rect.size.x - UITokens.ARCHIVE_EDGE_INSET * 2.0 - 1.0)
	_expect("country dialog fills available viewport height",
		dialog_rect.size.y >= viewport_rect.size.y - PlayerTopBar.BAR_HEIGHT \
			- CountryActionBar.BAR_HEIGHT - UITokens.ARCHIVE_EDGE_INSET * 2.0 - 1.0)
	root.size = Vector2i(640, 480)
	await process_frame
	await process_frame
	var compact_layout := panel.layout_diagnostics()
	var compact_rect: Rect2 = compact_layout.get("dialog_rect", Rect2())
	var compact_viewport: Rect2 = compact_layout.get("viewport_rect", root.get_visible_rect())
	_expect("compact country dialog stays in viewport",
		compact_viewport.encloses(compact_rect))
	_expect("compact country dialog fills available viewport width",
		compact_rect.size.x >= compact_viewport.size.x - UITokens.ARCHIVE_EDGE_INSET * 2.0 - 1.0)
	_expect("compact country dialog fills available viewport height",
		compact_rect.size.y >= compact_viewport.size.y - PlayerTopBar.BAR_HEIGHT \
			- CountryActionBar.BAR_HEIGHT - UITokens.ARCHIVE_EDGE_INSET * 2.0 - 1.0)
	var compact_dossier_navigation: Dictionary = panel.navigation_report()
	_expect("compact country dossier folds chapters into a horizontal navigator",
		bool(compact_dossier_navigation.get("mobile_visible", false))
		and not bool(compact_dossier_navigation.get("desktop_visible", true)))
	ui.open_country_section("economy")
	dossier.select_chapter("treasury")
	await process_frame
	await process_frame
	var goods_scroll: ScrollContainer = economy.scroll_container()
	_expect("compact economy treasury uses a bounded vertical scroll",
		goods_scroll != null \
			and goods_scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED \
			and goods_scroll.size.y > 0.0 \
			and compact_rect.encloses(goods_scroll.get_global_rect()))
	await _capture_workspace("economy_treasury")
	goods_scroll.scroll_vertical = int(goods_scroll.get_v_scroll_bar().max_value
		- goods_scroll.get_v_scroll_bar().page)
	await process_frame
	await process_frame
	var reachable_goods_row := false
	for row in (economy.get("_rows") as Dictionary).values():
		var control := (row as Dictionary).get("control") as Control
		if String(row.get("page", "")) == "treasury" and control != null \
				and control.is_visible_in_tree() \
				and goods_scroll.get_global_rect().intersects(control.get_global_rect()):
			reachable_goods_row = true
	_expect("compact treasury scroll reaches actual goods rows", reachable_goods_row)
	await _capture_workspace("economy_treasury_scrolled")
	goods_scroll.scroll_vertical = 0
	var compact_workspace := panel.get("_technology_workspace") as Control
	var compact_tree := compact_workspace.tree_view() as Control
	var compact_navigation: Dictionary = compact_workspace.navigation_report()
	_expect("compact technology layout preserves the atlas with side drawers",
		not bool(compact_navigation.policy_open) and not bool(compact_navigation.detail_open)
		and compact_tree.offset_left == TechnologyWorkspace.COMPACT_RAIL_WIDTH
		and compact_tree.offset_right == -TechnologyWorkspace.COMPACT_RAIL_WIDTH)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	_expect("Lucide country icon is registered",
		IconBadge.texture_for_key("technology", IconBadge.FAMILY_LUCIDE) != null)
	_expect("economy country icon reuses the treasury asset",
		IconCatalog.texture_for_key(&"country.economy") != null)
	_expect("Tabler summary icon is registered",
		IconBadge.texture_for_key("territory", IconBadge.FAMILY_TABLER) != null)

	# ── 地块税务合并与内嵌详情 ───────────────────────────────
	var right_panel := ui.get("_right_panel") as InspectorPanel
	if right_panel != null:
		# The country dossier hides the inspector. Restore it through the real
		# close route so layout, tax controls and scrolling are actually visible.
		panel.close_requested.emit()
		await process_frame
		await process_frame
		_expect("inspector visible again after closing country workspace", right_panel.is_visible_in_tree())
		var inspector_tabs: Array = (right_panel.get("_model") as Dictionary).get(
			"tabs", [])
		var has_tax_tab := false
		for tab_value in inspector_tabs:
			has_tax_tab = has_tax_tab or String((tab_value as Dictionary).get(
				"id", "")) == "tax"
		_expect("Inspector removes the standalone tax tab", not has_tax_tab)
		right_panel.select_economy_segment("population")
		await process_frame
		var tax_context := right_panel.get("_tax_context") as Dictionary
		_expect("owned population page exposes an editable income default",
			bool(tax_context.get("editable", false)) and
			(tax_context.get("default_lanes", []) as Array).size() == 1)
		var tax_scroll := right_panel.get("_scroll") as ScrollContainer
		# The merged summary can fit without scrolling once the old chapter's
		# layout drains. Exercise a genuinely overflowing panel during refresh.
		var content := right_panel.get("_content_box") as Control
		var original_size := content.custom_minimum_size
		content.custom_minimum_size.y = maxf(720.0, tax_scroll.size.y + 120.0)
		await process_frame
		await process_frame
		tax_scroll.scroll_vertical = 40
		_expect("population scroll fixture reaches the offset", tax_scroll.scroll_vertical == 40)
		ui.refresh_selected_daily_lines(false, clock.day_index())
		await process_frame
		_expect("daily tax refresh preserves the merged page scroll",
			tax_scroll.scroll_vertical == 40)
		content.custom_minimum_size = original_size
	var detail_dialog = right_panel.get("_object_detail_dialog") \
		if right_panel != null else null
	var inspector_vm := ui.get("_inspector_view_model") as CellInspectorViewModel
	var country_facade = ui.get("_country_facade")
	var selected_cell := ui.get("_selected_cell") as HexCell
	_expect("object detail workspace is wired into the Inspector",
		detail_dialog != null and right_panel != null and inspector_vm != null)
	_expect("player start cell stays selected for object details", selected_cell != null)
	var sample_profession_id := ""
	if detail_dialog != null and right_panel != null and inspector_vm != null \
			and selected_cell != null and country_facade != null:
		right_panel.select_economy_segment("population")
		await process_frame
		var cohort_list = right_panel.get("_cohort_list")
		var cohort_rows: Dictionary = cohort_list.get("_row_refs") \
			if cohort_list != null else {}
		_expect("population tab builds cohort rows", not cohort_rows.is_empty())
		if not cohort_rows.is_empty():
			var cohort_row_id := String(cohort_rows.keys()[0])
			var cohort_refs := cohort_rows.values()[0] as Dictionary
			_expect("cohort row removes the nested expansion affordance",
				not cohort_refs.has("chevron") \
					and not (cohort_refs.get("panel") as Node).has_node("Body/Details"))
			var cohort_payload := inspector_vm.build_object_detail(
				selected_cell, {"kind": "cohort", "row_id": cohort_row_id})
			sample_profession_id = String(cohort_payload.get("item_id", ""))
			_expect("cohort detail payload carries all required keys without duplicate tax data",
				cohort_payload.has("row") and not cohort_payload.has("tax") \
					and cohort_payload.has("subtitle") \
					and not cohort_payload.has("country_facade") \
					and not sample_profession_id.is_empty())
			var stale_payload := inspector_vm.build_object_detail(
				selected_cell, {"kind": "cohort", "row_id": "cohort_stale_handle",
					"profession_id": sample_profession_id})
			_expect("stale cohort handles fall back to the same profession row",
				String((stale_payload.get("row", {}) as Dictionary) \
					.get("profession_id", "")) == sample_profession_id)
			_expect("cohort row carries its stable profession id",
				not String((cohort_payload.get("row", {}) as Dictionary) \
					.get("profession_id", "")).is_empty())
			(cohort_refs.get("button") as Button).pressed.emit()
			await process_frame
			_expect("cohort row click opens the embedded object detail workspace",
				right_panel.detail_open() and detail_dialog.is_open())
			_expect("cohort detail header names the object and cell",
				not detail_dialog.title_text().is_empty() \
					and detail_dialog.subtitle_text().contains("阶层") \
					and detail_dialog.subtitle_text().contains("区域"))
			var cohort_row_data := (cohort_list.get("_row_data") as Dictionary) \
				.get(cohort_row_id, {}) as Dictionary
			_expect("cohort detail title shows the localized profession name",
				detail_dialog.title_text() == String(cohort_row_data.get("name", "")))
			_expect("cohort name falls back to the localized profession name",
				String(inspector_vm._object_display_name("cohort",
					{"profession_id": sample_profession_id}, int(selected_cell.index)))
					== String(cohort_row_data.get("name", "")))
			var cohort_grid_columns := detail_dialog.fact_grid_columns() as Array[int]
			_expect("cohort detail balances eight facts as a 4x2 grid",
				cohort_grid_columns.size() == 1 and cohort_grid_columns[0] == 4)
			var detail_nav := detail_dialog.get("_section_nav") as HBoxContainer
			_expect("cohort detail exposes fixed overview and demand navigation",
				detail_nav != null and detail_nav.visible \
					and (detail_nav.get_node("Overview") as Button).text == "概览" \
					and (detail_nav.get_node("Operations") as Button).text == "需求")
			var detail_scroll := detail_dialog.get("_scroll") as ScrollContainer
			detail_scroll.scroll_vertical = 32
			var detail_title_before: String = detail_dialog.title_text()
			ui.refresh_selected_daily_lines(true, clock.day_index())
			await process_frame
			await process_frame
			_expect("live patch preserves the selected detail and its scroll position",
				right_panel.detail_open() and detail_dialog.title_text() == detail_title_before \
					and detail_scroll.scroll_vertical == 32)
			var detail_tax: Array = detail_dialog.tax_editors()
			_expect("cohort detail shows one profession income tax",
				detail_tax.size() == 1)
			var page_tax: Array = right_panel.get("_page_tax_editors")
			_expect("population page retires tab-bottom cell default tax lanes",
				page_tax.is_empty() and right_panel.get("_page_tax_section") == null)
			if detail_tax.size() == 1:
				var income_editor := detail_tax[0] as TaxLaneEditor
				var income_data := income_editor.lane_data()
				_expect("cohort detail income lane binds the profession",
					String(income_data.get("scope", "")) == "item" \
						and String(income_data.get("item_id", "")) \
							== sample_profession_id \
						and bool(income_data.get("editable", false)))
				var base_rate := int(income_data.get("base", 0))
				var new_rate := base_rate + 1 if base_rate < 100 else base_rate - 1
				income_editor._spin.set_value_no_signal(new_rate)
				income_editor._on_text_submitted("")
				var pending_key := "cell:%d/income/%s" % [
					int(selected_cell.index), sample_profession_id]
				var pending_map := right_panel.get("_pending_tax") as Dictionary
				var pending_entry := pending_map.get(pending_key, {}) as Dictionary
				_expect("profession tax edit enters next-day pending in object detail",
					pending_map.has(pending_key) \
						and int(pending_entry.get("effective_day", -1)) \
							== int((right_panel.get("_tax_context") as Dictionary) \
								.get("current_day", -1)) + 1 \
						and right_panel.detail_open())
			right_panel.close_detail()
			await process_frame
			_expect("cohort detail closes without closing the Inspector",
				not right_panel.detail_open() and right_panel.visible)
			_expect("cohort row no longer owns nested tax editors",
				(cohort_refs.get("tax_editors", {}) as Dictionary).is_empty())

		right_panel.select_economy_segment("buildings")
		await process_frame
		var building_list = right_panel.get("_building_list")
		var building_rows: Dictionary = building_list.get("_row_refs") \
			if building_list != null else {}
		_expect("buildings tab builds building rows", not building_rows.is_empty())
		if not building_rows.is_empty():
			var building_refs := building_rows.values()[0] as Dictionary
			_expect("building row no longer owns nested tax editors",
				(building_refs.get("tax_editors", {}) as Dictionary).is_empty())
			(building_refs.get("button") as Button) \
				.pressed.emit()
			await process_frame
			_expect("building row click opens embedded business details",
				right_panel.detail_open() and detail_dialog.is_open())
			_expect("building detail shows one business tax",
				detail_dialog.tax_editors().size() == 1 \
					and bool((detail_dialog.tax_editors()[0] as TaxLaneEditor) \
						.lane_data().get("editable", false)))
			if not detail_dialog.tax_editors().is_empty():
				_expect("building detail does not keep the cell business default",
					String((detail_dialog.tax_editors()[0] as TaxLaneEditor) \
						.lane_data().get("scope", "")) == "item")
			var building_page_tax := right_panel.get("_page_tax_section") as Control
			_expect("building detail hides the page business default",
				building_page_tax == null or not building_page_tax.visible)
			right_panel.close_detail()

		right_panel.select_economy_segment("market")
		await process_frame
		var market_list = right_panel.get("_market_list")
		var market_rows: Dictionary = market_list.get("_row_refs") \
			if market_list != null else {}
		_expect("market tab builds good rows", not market_rows.is_empty())
		if not market_rows.is_empty():
			var market_refs := market_rows.values()[0] as Dictionary
			_expect("good row no longer owns nested tax editors",
				(market_refs.get("tax_editors", {}) as Dictionary).is_empty())
			(market_refs.get("button") as Button) \
				.pressed.emit()
			await process_frame
			_expect("good row click opens embedded supply details",
				right_panel.detail_open() and detail_dialog.is_open())
			var market_detail_tax: Array = detail_dialog.tax_editors()
			_expect("good detail shows consumption and tariff lanes",
				market_detail_tax.size() == 3)
			var import_data: Dictionary = {}
			var saw_default := false
			for editor_value in market_detail_tax:
				var editor_data := (editor_value as TaxLaneEditor).lane_data()
				if String(editor_data.get("kind", "")) == "import":
					import_data = editor_data
				if String(editor_data.get("scope", "")) == "default":
					saw_default = true
			_expect("good detail does not keep cell tariff defaults", not saw_default)
			var market_page_tax := right_panel.get("_page_tax_section") as Control
			_expect("good detail hides the page consumption default",
				market_page_tax == null or not market_page_tax.visible)
			_expect("tariff lanes use live foreign-trade data without placeholders",
				not import_data.is_empty() \
					and String(import_data.get("placeholder_note", "")).is_empty())
			right_panel.close_detail()

		right_panel.select_tab("geography")
		await process_frame
		var resource_list = right_panel.get("_resource_list")
		var resource_rows: Dictionary = resource_list.get("_row_refs") \
			if resource_list != null else {}
		var visible_resource: Dictionary = {}
		for refs_value in resource_rows.values():
			var refs := refs_value as Dictionary
			if (refs.get("panel") as Control).visible:
				visible_resource = refs
				break
		if visible_resource.is_empty():
			print("  [SKIP] no visible natural resource rows on the player start cell")
		else:
			(visible_resource.get("button") as Button).pressed.emit()
			await process_frame
			_expect("resource row click opens the embedded detail workspace",
				right_panel.detail_open() and detail_dialog.is_open() \
					and not detail_dialog.title_text().is_empty())
			var resource_grid_columns := detail_dialog.fact_grid_columns() as Array[int]
			_expect("resource detail lays four facts as a 2x2 grid",
				resource_grid_columns.size() == 1 and resource_grid_columns[0] == 2)
			right_panel.close_detail()

		var cell_idx := int(selected_cell.index)
		var map := ui.get("_map") as MapData
		var unowned_idx := -1
		if map != null:
			for i in range(map.cell_count()):
				var summary: Dictionary = country_facade.cell_summary(i)
				if not bool(summary.get("ok", false)) \
						or not bool(summary.get("owned", false)):
					unowned_idx = i
					break
		_expect("world has unowned cells for tax gating", unowned_idx >= 0)
		if unowned_idx >= 0 and not sample_profession_id.is_empty():
			var unowned_context := inspector_vm._tax_context_for_cell(
				unowned_idx, ["income"])
			_expect("unowned cells cannot edit tax policy",
				not bool(unowned_context.get("editable", true)))
			var owned_context := inspector_vm._tax_context_for_cell(
				cell_idx, ["income"])
			_expect("player cell merged tax context is available and editable",
				bool(owned_context.get("available", false)) \
					and bool(owned_context.get("editable", false)))
			var player_handle := int(inspector_vm._player_country_handle())
			_expect("player handle matches the start cell owner",
				player_handle >= 0 \
					and player_handle == int(owned_context.get("country_handle", -2)))
			var unowned_visibility: Dictionary = inspector_vm._resource_visibility_context(
				unowned_idx)
			var unowned_techs: PackedStringArray = unowned_visibility.get(
				"technology_ids", PackedStringArray())
			_expect("unowned cells identify resources with player technologies",
				bool(unowned_visibility.get("enforce_discovery", false)) \
				and not unowned_techs.is_empty())
			var unowned_landform := 0
			if unowned_idx < map.landform_arr.size():
				unowned_landform = int(map.landform_arr[unowned_idx])
			var unowned_resources: Array = inspector_vm._resource_state(
				unowned_idx, LandformType.is_water(unowned_landform),
				unowned_visibility)
			var unowned_category: Dictionary = inspector_vm._resources_category(
				unowned_resources, unowned_visibility)
			var reported_unconfigured := false
			for insight_value in unowned_category.get("insights", []):
				if String((insight_value as Dictionary).get("id", "")) \
						== "resource_unconfigured":
					reported_unconfigured = true
					break
			_expect("unowned cells do not report unconfigured resource types",
				not reported_unconfigured)
	right_panel.select_tab("geography")
	await process_frame

	# 50x soak: daily refreshes may patch values, but the player-facing controls,
	# keyed rows and navigation state must survive at least 30 committed days.
	ui.open_country_section("economy")
	await process_frame
	var inspector_id := right_panel.get_instance_id()
	var inspector_scroll := right_panel.get("_scroll") as ScrollContainer
	var inspector_scroll_id := inspector_scroll.get_instance_id()
	inspector_scroll.scroll_vertical = mini(48, int(inspector_scroll.get_v_scroll_bar().max_value))
	var inspector_scroll_before := inspector_scroll.scroll_vertical
	var economy_workspace_id := economy.get_instance_id()
	var economy_scroll := economy.get("_scroll") as ScrollContainer
	var economy_scroll_id := economy_scroll.get_instance_id()
	economy_scroll.scroll_vertical = mini(32, int(economy_scroll.get_v_scroll_bar().max_value))
	var economy_scroll_before := economy_scroll.scroll_vertical
	var soak_tax_row_id := int(economy.call(
		"tax_row_instance_id", "income", first_profession))
	var speed_before := clock.speed_multiplier
	var soak_start_day := clock.day_index()
	clock.pause(false)
	clock.set_speed(50.0)
	var soak_deadline := Time.get_ticks_msec() + 30000
	while clock.day_index() < soak_start_day + 30 \
			and Time.get_ticks_msec() < soak_deadline:
		if not _handle_narrative_offer(game):
			break
		await process_frame
	clock.set_speed(speed_before)
	print("[ui-soak] days=%d..%d paused=%s fault=%s" % [soak_start_day,
		clock.day_index(), clock.paused, runtime.get_runtime_fault_diagnostics()])
	_expect("50x soak advances at least 30 simulation days",
		clock.day_index() >= soak_start_day + 30)
	_expect("50x soak preserves Inspector and scroll node identities",
		right_panel.get_instance_id() == inspector_id \
			and inspector_scroll.get_instance_id() == inspector_scroll_id)
	_expect("50x soak preserves Inspector tab and scroll position",
		right_panel.current_tab() == "geography" \
			and inspector_scroll.scroll_vertical == inspector_scroll_before)
	_expect("50x soak preserves economy workspace and scroll identity",
		economy.get_instance_id() == economy_workspace_id \
			and economy_scroll.get_instance_id() == economy_scroll_id \
			and economy_scroll.scroll_vertical == economy_scroll_before)
	_expect("50x soak reuses stable economy tax rows",
		soak_tax_row_id != 0 and int(economy.call(
			"tax_row_instance_id", "income", first_profession)) == soak_tax_row_id)
	_expect("50x soak preserves the technology tree node",
		tree != null and tree.get_instance_id() == tree_id and tree.get_child_count() == 1
			and tree.has_node("ResearchEffects"))
	_expect("50x soak leaves core country actions clickable",
		not (buttons.get("technology") as Button).disabled \
			and not (buttons.get("economy") as Button).disabled)

	# Use a genuinely scrollable viewport; the wide strata page can fit in one
	# screen after its first layout, where a stale scrollbar maximum proves nothing.
	root.size = Vector2i(640, 480)
	ui.open_country_section("economy")
	dossier.select_chapter("strata")
	await process_frame
	await process_frame
	await process_frame
	var strata_page := dossier.page("strata")
	var strata_page_id := strata_page.get_instance_id()
	var dossier_scroll := dossier.get_node("%PageViewport") as ScrollContainer
	dossier.set_scroll_for_test(mini(40, int(dossier_scroll.get_v_scroll_bar().max_value - dossier_scroll.get_v_scroll_bar().page)))
	var dossier_scroll_before := dossier.scroll_value()
	_expect("dossier soak begins with a real nonzero reading position", dossier_scroll_before > 0)
	await _capture_workspace("economy_strata")
	var dossier_start_day := clock.day_index()
	clock.set_speed(50.0)
	soak_deadline = Time.get_ticks_msec() + 20000
	while clock.day_index() < dossier_start_day + 10 \
			and Time.get_ticks_msec() < soak_deadline:
		if not _handle_narrative_offer(game):
			break
		await process_frame
	clock.set_speed(speed_before)
	print("[dossier-soak] chapter=%s page=%s scroll=%d..%d days=%d..%d" % [
		dossier.current_chapter(), dossier.page("strata").get_instance_id() == strata_page_id,
		dossier_scroll_before, dossier.scroll_value(), dossier_start_day, clock.day_index()])
	_expect("50x soak keeps the dossier chapter, page node and scroll",
		dossier.current_chapter() == "strata" and dossier.page("strata").get_instance_id() == strata_page_id
			and dossier.scroll_value() == dossier_scroll_before)
	_expect("50x soak keeps dossier KPIs populated",
		dossier.kpi_texts().size() == 5 and not dossier.kpi_texts()[0].is_empty())
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	dossier.select_chapter("treasury")

	var unavailable := CountryViewModel.new().build()
	_expect("missing country context returns recoverable unavailable state",
		not bool(unavailable.get("available", true)) and not String(unavailable.get("reason", "")).is_empty())
	var capture_path := OS.get_environment("PK_COUNTRY_UI_CAPTURE_PATH")
	if not capture_path.is_empty():
		panel.close_panel()
		right_panel.select_tab("geography")
		await create_timer(UITokens.ANIM_FAST + 0.05).timeout
		var capture_size_text := OS.get_environment("PK_COUNTRY_UI_CAPTURE_SIZE")
		if not capture_size_text.is_empty():
			var size_parts := capture_size_text.to_lower().split("x", false, 1)
			if size_parts.size() == 2:
				var capture_size := Vector2i(
					maxi(640, int(size_parts[0])), maxi(360, int(size_parts[1])))
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				DisplayServer.window_set_size(capture_size)
				root.size = capture_size
				await process_frame
				await process_frame
		await process_frame
		await process_frame
		var image := root.get_texture().get_image()
		_expect("country UI capture is nonblank", image != null and not image.is_empty())
		if image != null and not image.is_empty():
			_expect("country UI capture saves", image.save_png(capture_path) == OK)

	# Capture the state at the input boundary. The soak has deliberately resumed
	# the clock, and a narrative offer may pause it later during the close tween.
	# Neither is an effect of Escape. Reopen after the optional screenshot too.
	if not _handle_narrative_offer(game):
		_finish()
		return
	ui.open_country_section("economy")
	_expect("Escape starts with an open country panel", panel.is_panel_open())
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	var paused_before_escape := clock.paused
	game._unhandled_key_input(escape)
	_expect("Escape close preserves pause state", clock.paused == paused_before_escape)
	# The close is tween-driven; wait for its visible result independently from
	# the synchronous input/clock assertion above.
	for _attempt in range(60):
		if not panel.is_panel_open():
			break
		await create_timer(UITokens.ANIM_FAST + 0.05).timeout
	_expect("Escape closes country panel", not panel.is_panel_open())
	_finish()


func _capture_workspace(section_id: String) -> void:
	if _capture_dir.is_empty():
		return
	var clock := root.get_node("PlayerGame/WorldClock") as WorldClock
	var was_paused := clock.paused
	clock.pause(true)
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	await create_timer(UITokens.ANIM_MED + 0.05).timeout
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_expect("%s capture contains an image" % section_id, image != null and not image.is_empty())
	if image == null or image.is_empty():
		clock.pause(was_paused)
		return
	var output := _capture_dir.path_join("country_%s_%dx%d.png" % [section_id, root.size.x, root.size.y])
	var error := image.save_png(output)
	_expect("%s capture saves" % section_id, error == OK)
	print("[ui-capture] %s error=%d" % [output, error])
	clock.pause(was_paused)


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		push_error("  [FAIL] %s" % label)


func _finish() -> void:
	var game := root.get_node_or_null("PlayerGame")
	if game != null:
		var host := game.get_node("RuntimeHost") as WorldRuntimeHost
		_expect("UI session closes before scene teardown", bool((await host.close_world()).get("ok", false)))
		game.queue_free()
		await process_frame
	print("=== player country UI smoke: %d failures, deferred_seen=%s ===" % [
		_failures, str(_deferred_seen)])
	quit(0 if _failures == 0 else 1)


func _handle_narrative_offer(game: Node) -> bool:
	# When production narrative offers a choice, exercise the same
	# choose/acknowledge path as a player before expecting days to advance.
	var controller := game.get_node("PlayerController")
	var flow = controller.get("_narrative_flow")
	if flow == null:
		return true
	# [popup-deferral 2026-11-20] 卷宗开着时事件改为静置：不弹窗、先停表提示。
	# 事件现在只在地块上浮出提示、不再弹窗也不停表：卷宗必须保持原样，
	# 玩家点开提示后才会展开面板（这正是本次改动的验收点）。
	var country_panel = game.get_node("UI").get("_country_panel")
	if country_panel != null and bool(country_panel.is_panel_open()):
		_deferred_seen = true
		_expect("a pending offer leaves the open country dossier untouched",
			not flow.is_locked())
	if not flow.is_locked():
		return true
	var service = controller.get("_narrative_service")
	var offer: Dictionary = service.active_offer()
	if offer.is_empty():
		return true
	var result: Dictionary = flow.on_option_chosen(int(offer.offer_id),
		int(offer.get("offer_generation", 0)), 0)
	_expect("narrative choice resolves through the player command", bool(result.get("ok", false)))
	if bool(result.get("ok", false)):
		flow.on_outcome_acknowledged()
		game.get_node("UI").open_country_section("economy")
	return bool(result.get("ok", false))
