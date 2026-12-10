extends SceneTree

## 物资产业链图谱（GoodProductionChainViewModel / GoodProductionChainDialog / ? 按钮入口）契约测试：
##   godot --headless --path Project/project-keynes -s res://tests/ui/good_production_chain_ui_test.gd

const DIALOG_SCENE := "res://scenes/ui/good_production_chain_dialog.tscn"
const OBJECT_DETAIL_SCENE := "res://scenes/ui/object_detail_dialog.tscn"
const MARKET_PAGE_SCENE := "res://scenes/ui/economy_dossier/market_page.tscn"
const SESSION_THEME := "res://assets/themes/player_session_theme.tres"

var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var catalog: Dictionary = EconomyCatalog.compile_native_catalog()
	_expect("economy catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		_finish()
		return

	var b_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	var bloomery_idx := b_ids.find("bloomery")
	var blast_idx := b_ids.find("blast_furnace_works")
	var iron_ore_col_idx := b_ids.find("iron_ore_collector")
	var charcoal_pit_idx := b_ids.find("charcoal_pit")
	var iron_tool_idx := b_ids.find("iron_tool_workshop")
	_expect("real catalog has metallurgy buildings",
		bloomery_idx >= 0 and blast_idx >= 0 and iron_ore_col_idx >= 0 and iron_tool_idx >= 0)

	# 模拟：已解锁块炼炉、铁矿采集场、木炭窑、铁制工具工坊；高炉厂尚未解锁。
	var unlocked := PackedByteArray()
	unlocked.resize(b_ids.size())
	unlocked.fill(0)
	unlocked[bloomery_idx] = 1
	unlocked[iron_ore_col_idx] = 1
	if charcoal_pit_idx >= 0:
		unlocked[charcoal_pit_idx] = 1
	unlocked[iron_tool_idx] = 1

	var display_buildings := {}
	for i in range(b_ids.size()):
		display_buildings[i] = String(b_ids[i])
	display_buildings[bloomery_idx] = "块炼炉"
	display_buildings[blast_idx] = "高炉厂"
	display_buildings[iron_ore_col_idx] = "地表铁矿采集场"
	display_buildings[iron_tool_idx] = "铁制工具工坊"

	var vm := GoodProductionChainViewModel.new()
	vm.configure_from_catalog(catalog, {"buildings": display_buildings}, {
		"has_unlock_filter": true,
		"building_unlocked": unlocked,
		"completed_techs": {"tech.iron_smelting": true, "tech.surface_iron_collection": true},
		"built_counts_by_type": {bloomery_idx: 3, iron_tool_idx: 2},
		"has_owned_selected_cell": true,
		"treasury_construction_allowed": true,
	})

	# 1. 拒绝不存在的物资。
	var bad := vm.build_chain_model("nonexistent_good_xyz", false)
	_expect("unknown good is refused", not bool(bad.get("ok", true)))

	# 2. 默认只显示当前已解锁建筑（块炼炉），高炉厂计入待解锁数。
	var wi_unlocked := vm.build_chain_model("wrought_iron", false)
	_expect("wrought_iron model ok", bool(wi_unlocked.get("ok", false)))
	_expect("default hides locked producers (only bloomery visible)",
		(wi_unlocked.get("producers", []) as Array).size() == 1
		and String(wi_unlocked.producers[0].stable_id) == "bloomery")
	_expect("locked_producer_count reports blast_furnace_works",
		int(wi_unlocked.get("locked_producer_count", 0)) == 1)
	_expect("built count projected onto producer",
		int(wi_unlocked.producers[0].built_count) == 3)

	# 校验原料属性：铁矿石必需、工具增产且识别循环依赖、木炭有替代提示。
	var has_req_ore := false
	var has_cycle_tools := false
	var has_alt_fuel := false
	for raw_inp in wi_unlocked.get("inputs", []):
		var inp: Dictionary = raw_inp
		match String(inp.get("good_id", "")):
			"iron_ore":
				has_req_ore = bool(inp.get("required", false))
			"tools":
				has_cycle_tools = (not bool(inp.get("required", true))) and bool(inp.get("cycle", false))
			"charcoal":
				has_alt_fuel = not String(inp.get("substitution_text", "")).is_empty()
	_expect("iron_ore marked required", has_req_ore)
	_expect("tools marked optional booster + mutual cycle", has_cycle_tools)
	_expect("charcoal exposes substitution hint", has_alt_fuel)

	# 3. 开启未解锁进阶：同时展示块炼炉与高炉厂，且科技名已本地化（不泄漏 tech. 前缀）。
	var wi_all := vm.build_chain_model("wrought_iron", true)
	_expect("include_locked reveals both producers",
		(wi_all.get("producers", []) as Array).size() == 2)
	var locked_entry: Dictionary = wi_all.producers[1]
	_expect("locked producer carries predecessor link to bloomery",
		(locked_entry.get("predecessor_ids", PackedStringArray()) as PackedStringArray).has("bloomery"))
	var tech_label := String(locked_entry.get("tech_label", ""))
	_expect("locked producer tech label has no raw tech. prefix",
		not tech_label.is_empty() and not tech_label.contains("tech."))

	# 4. 采集建筑：铁矿石显示自然矿脉来源。
	var ore_model := vm.build_chain_model("iron_ore", false)
	var has_natural_res := false
	for raw_inp in ore_model.get("inputs", []):
		if String((raw_inp as Dictionary).get("kind", "")) == "resource":
			has_natural_res = true
	_expect("collector good exposes natural resource source", has_natural_res)

	# 5. 高扇出枢纽（工具）使用按行业分组，不炸成 149 行。
	var vm_all_open := GoodProductionChainViewModel.new()
	vm_all_open.configure_from_catalog(catalog, {"buildings": display_buildings}, {})
	var tools_model := vm_all_open.build_chain_model("tools", true)
	_expect("high fan-out hub tools switches to grouped downstream mode",
		String(tools_model.get("downstream_mode", "")) == "grouped"
		and not (tools_model.get("downstream_groups", []) as Array).is_empty())

	# 6. 终端消费品（成衣）展示居民消费需求。
	var clothing_model := vm_all_open.build_chain_model("clothing", true)
	_expect("final consumer good clothing exposes consumer needs",
		not (clothing_model.get("consumer_needs", []) as Array).is_empty())

	# 7. UI 弹窗交互测试：默认隐藏未解锁、点击切换、节点漫游与面包屑返回、营造/产业跳转信号。
	var root := Control.new()
	root.size = Vector2(1280.0, 720.0)
	root.theme = load(SESSION_THEME) as Theme
	get_root().add_child(root)

	var dialog := (load(DIALOG_SCENE) as PackedScene).instantiate() as GoodProductionChainDialog
	_expect("chain dialog scene instantiates", dialog != null)
	root.add_child(dialog)
	dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame

	var jumps: Array[Dictionary] = []
	dialog.building_jump_requested.connect(func(action: String, type_id: int, stable_id: String, sector_id: String, bname: String) -> void:
		jumps.append({"action": action, "type_id": type_id, "stable_id": stable_id, "sector_id": sector_id, "name": bname}))

	dialog.open_for_good(vm, "wrought_iron", {"status_text": "本地缺口 14%", "status_tone": "warning"})
	await process_frame
	await process_frame
	_expect("dialog opens on wrought_iron with locked hidden by default",
		dialog.is_open() and dialog.current_good_id() == "wrought_iron" and not dialog.include_locked())
	_expect("toggle locked button visible when locked producers exist",
		dialog._toggle_locked.visible)

	# 切换显示未解锁进阶。
	dialog._toggle_locked.button_pressed = true
	await process_frame
	_expect("toggling shows locked producer cards",
		dialog.include_locked() and dialog._canvas._producer_nodes.size() == 2)

	# 点击上游节点漫游到铁矿石，再点返回回到熟铁。
	dialog._canvas.good_selected.emit("iron_ore")
	await process_frame
	_expect("clicking upstream good updates focus and breadcrumb history",
		dialog.current_good_id() == "iron_ore" and PackedStringArray(dialog.history_ids()) == PackedStringArray(["wrought_iron", "iron_ore"]))

	dialog._back_button.pressed.emit()
	await process_frame
	_expect("back button returns to previous good",
		dialog.current_good_id() == "wrought_iron" and PackedStringArray(dialog.history_ids()) == PackedStringArray(["wrought_iron"]))

	# 验证营造与产业跳转按钮。
	var bloomery_card: Control = dialog._canvas._producer_nodes.get("bloomery", null)
	_expect("bloomery card rendered", bloomery_card != null)
	if bloomery_card != null:
		for btn in bloomery_card.find_children("*", "Button", true, false):
			var b := btn as Button
			if b.text == "前往营造" or b.text == "查看产业":
				b.pressed.emit()
	_expect("construction and industry jump signals emitted with target metadata",
		jumps.size() == 2
		and jumps[0].action == "construction" and jumps[0].type_id == bloomery_idx
		and jumps[1].action == "industry" and jumps[1].type_id == bloomery_idx)

	# 8. 全锁定物资（如钢材）打开时显示“查看待解锁建筑”按钮并可一键展开。
	dialog.open_for_good(vm, "steel", {})
	await process_frame
	_expect("all-locked good starts with 0 visible producers",
		dialog._canvas._producer_nodes.is_empty())
	dialog._canvas.show_locked_requested.emit()
	await process_frame
	_expect("reveal button flips include_locked and shows locked steel plants",
		dialog.include_locked() and dialog._canvas._producer_nodes.size() >= 1)

	# 9. 地块物资详情 ? 按钮契约。
	var detail := (load(OBJECT_DETAIL_SCENE) as PackedScene).instantiate() as ObjectDetailDialog
	root.add_child(detail)
	await process_frame
	var detail_requests := PackedStringArray()
	detail.good_chain_requested.connect(func(gid: String, _ctx: Dictionary) -> void:
		detail_requests.append(gid))
	detail.show_details({
		"kind": "good",
		"name": "熟铁",
		"subtitle": "本地市场",
		"row": {"id": "market_wrought_iron", "good_id": "wrought_iron", "name": "熟铁"},
	})
	await process_frame
	var chain_btn := detail.get_node_or_null("%ChainButton") as Button
	_expect("ObjectDetailDialog shows ? button for good dossier",
		chain_btn != null and chain_btn.visible)
	if chain_btn != null:
		chain_btn.pressed.emit()
	_expect("ObjectDetailDialog ? button emits good_chain_requested",
		detail_requests == PackedStringArray(["wrought_iron"]))
	detail.show_details({
		"kind": "building",
		"name": "块炼炉",
		"row": {"id": "building_bloomery", "name": "块炼炉"},
	})
	await process_frame
	_expect("ObjectDetailDialog hides ? button for non-good dossiers",
		chain_btn != null and not chain_btn.visible)

	# 10. 经济卷宗市场页 ? 按钮契约。
	var market := (load(MARKET_PAGE_SCENE) as PackedScene).instantiate()
	root.add_child(market)
	await process_frame
	var market_requests := PackedStringArray()
	market.good_chain_requested.connect(func(gid: String, _ctx: Dictionary) -> void:
		market_requests.append(gid))
	market.call("_refresh_detail", {
		"id": "wrought_iron",
		"name": "熟铁",
		"group": "metals",
		"market_cells": 4,
		"shortage_cells": 1,
		"demand": 18.0,
		"supply": 15.0,
		"shortage": 0.16,
		"days_of_stock": 8.0,
		"price_index": 1.24,
		"price": 12.5,
		"import": 1.0,
		"export": 0.0,
	})
	await process_frame
	var market_chain_btn := market.get_node_or_null("%BtnGoodChain") as Button
	_expect("MarketPage shows ? button when a good is selected",
		market_chain_btn != null and market_chain_btn.visible)
	if market_chain_btn != null:
		market_chain_btn.pressed.emit()
	_expect("MarketPage ? button emits good_chain_requested",
		market_requests == PackedStringArray(["wrought_iron"]))

	root.queue_free()
	await process_frame
	await process_frame
	_finish()


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures.append(label)
		printerr("FAIL: %s" % label)


func _finish() -> void:
	if _failures.is_empty():
		print("PASS good_production_chain_ui_test")
		quit(0)
	else:
		printerr("FAIL good_production_chain_ui_test (%d failures)" % _failures.size())
		quit(1)
