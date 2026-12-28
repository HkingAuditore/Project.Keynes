extends RefCounted

const MilitaryFrontRoutes := preload("res://scripts/ui/game_ui/military_front_routes.gd")

# G5 collaborator. The host owns all mutable state; it is passed per call.

func military_map_pick(host, world: Vector2) -> bool:
	if host._ui_manager == null or not host._ui_manager.has_method("open_military_dossier"):
		return false
	var layers = host._military_layers()
	if layers == null or not layers.has_method("pick_at_world"):
		return false
	var pick: Dictionary = layers.pick_at_world(world)
	MilitaryFrontRoutes.close(host._ui_manager)
	match String(pick.get("kind", "")):
		"supply_front", "supply_corps":
			var key := int(pick.get("edge", -1)) if pick.kind == "supply_front" else int(pick.get("id", 0))
			return bool(host._ui_manager.call("open_military_dossier", pick.kind, key))
		"corps":
			var id := int(pick.get("id", 0))
			if id <= 0 or not host._ui_manager.call("open_military_dossier", "field", id, int(pick.get("cell", -1))):
				return false
			return true
		"army":
			var handle = int(pick.get("handle", 0))
			if handle == 0:
				return false
			host._military_component._apply_military_render_selection(host, handle)
			if layers.has_method("set_selected_cell"):
				layers.call("set_selected_cell", int(pick.get("cell", -1)))
			return bool(host._ui_manager.call("open_military_dossier", "army", handle,
				int(pick.get("cell", -1))))
		"front":
			var edge = int(pick.get("edge", -1))
			if edge < 0:
				return false
			if _open_front_card(host, layers, edge, world):
				return true
			if not bool(host._ui_manager.call("open_military_dossier", "front", edge)):
				return false
			host._military_component._apply_military_render_selection(host, 0)
			if layers.has_method("set_selected_front_edge"):
				layers.call("set_selected_front_edge", edge)
			return true
	return false


## 军务档案的战线扇区：几何与聚合都在图层侧，UI 只消费结果。

## 己方活动战线先开地图小卡；其余情况仍走军务档案。
func _open_front_card(host, layers, edge: int, world: Vector2) -> bool:
	if host._camera == null or not layers.has_method("front_sector"):
		return false
	var sector: Dictionary = layers.front_sector(edge)
	sector["focus_edge"] = edge
	var selected: int = layers.strategy_layer.selected if "strategy_layer" in layers else 0
	if not MilitaryFrontRoutes.open(host._ui_manager, sector, world,
			Callable(host._camera, &"safe_world_to_screen"), selected):
		return false
	host._military_component._apply_military_render_selection(host, 0)
	if layers.has_method("set_selected_front_edge"):
		layers.call("set_selected_front_edge", edge)
	return true


func military_front_sector(host, edge_key: int) -> Dictionary:
	var layers = host._military_layers()
	if layers == null or not layers.has_method("front_sector"):
		return {}
	return layers.call("front_sector", int(edge_key))


## 同格部队（军务档案「同格部队」名录）。空数组 = 该格只有这一支或图层未就绪。

func military_armies_at_cell(host, cell: int) -> Array:
	var layers = host._military_layers()
	if layers == null or not layers.has_method("armies_at_cell"):
		return []
	var rows = layers.call("armies_at_cell", int(cell))
	return rows if rows is Array else []


## 部队所在格（-1 = 未知）。换页时用来留住「同格部队」名录。

func military_army_cell(host, handle: int) -> int:
	var layers = host._military_layers()
	if layers == null or not layers.has_method("army_cell"):
		return -1
	return int(layers.call("army_cell", int(handle)))


func select_military_corps(host, id: int) -> void:
	var layers = host._military_layers()
	if layers != null and layers.has_method("select_corps"):
		layers.select_corps(id)


## 关掉档案时同时撤掉地图上的选中态（部队选中环 / 战线高亮 / 区域与路线层）。
func clear_military_map_selection(host) -> void:
	host._military_component._apply_military_render_selection(host, 0)
	var layers = host._military_layers()
	if layers == null:
		return
	if layers.has_method("select_corps"):
		layers.select_corps(0)
	if layers.has_method("set_selected_front_edge"):
		layers.call("set_selected_front_edge", -1)
	if layers.has_method("set_selected_cell"):
		layers.call("set_selected_cell", -1)


## 把某一格移进地图安全区（不改变选中态）。军务档案打开后用它把实体带进视野。

func has_military_runtime(host) -> bool:
	var facade = host._military_facade()
	return facade != null



func _submit_military_command(host, id: StringName, args: Dictionary,
		effective_day: int, sequence: int) -> Dictionary:
	var facade = host._military_facade()
	if facade == null:
		return host._result(false, "runtime_unavailable", "军事机构尚未接通。")
	var entry = host._military_command_entry(id, args)
	entry["country"] = host._player_country_handle
	entry["effective_day"] = effective_day
	entry["caller_sequence"] = sequence
	if not facade.has_method(host.MILITARY_FACADE_SUBMIT_METHOD):
		return host._result(false, "runtime_unavailable",
			"军事机构尚未接通：缺少军事命令入口。")
	# 军事运行时确定生效日。控制器保留序号用于回执对齐和显示。
	var raw = facade.call(host.MILITARY_FACADE_SUBMIT_METHOD, [entry])
	var result: Dictionary
	if raw is Dictionary:
		result = raw
	else:
		result = host._result(false, "command_rejected", "军事命令未返回结果。")
	if bool(result.get("ok", false)):
		result["code"] = String(result.get("code", "queued"))
		if not result.has("message"):
			result["message"] = ""
		host._state.military_last_sequence = sequence
	else:
		result["message"] = command_rejection_message(String(result.get("code",
			result.get("reason", "command_rejected"))))
	return result



static func command_rejection_message(code: String) -> String:
	return {
		"command_bad_reserve_policy": "无效的军需储备档位。",
		"front_command_required": "战时军团由战线统一调度，请在「战局」增减军团或开辟新战线。",
		"front_unknown": "原战线已消失，请重新选择。",
		"front_contact_lost": "战线接触中断，可以撤回军团或等待重新接触。",
		"front_not_participant": "本国不是这条战线的参战方。",
		"front_bad_objective": "目标已不在这条战线的对侧，请重新选择。",
		"front_bad_order": "未知的战线指令。",
		"front_segment_gone": "这段边境已有变化，请重新选择。",
		"front_unreachable": "没有能走到这段边境的路线。",
		"corps_deployed": "军团已有任务，请先调回预备队。",
		"corps_empty": "军团还没有兵员到位。",
		"peace_cell_not_occupied": "只能要求割让已经占领的地块。",
		"corps_not_deployed": "该军团目前未派往战线。",
		"scout_personnel_pending": "探路队仍在集结，请等待人员到位。",
		"corps_busy": "请等军团停止任务、脱离交战并完成人员交接。",
		"corps_scattered": "请先行军至同一地块集结。",
		"corps_keep_one": "原军团至少保留 1 人。",
		"corps_bad_order": "请重新选择军团和目标。",
		"command_exploration_capacity_full": "当前侦查任务已满。",
		"corps_bad_batch": "军团列表有误，整批未执行。",
		"corps_template_changed": "模板已改变，整批未执行。请重新确认定额。",
		"corps_unknown": "军团或模板已不存在，请刷新名册。",
		"corps_bad_rally": "请选择本国控制的有效聚落。",
		"corps_bad_name": "名称最多 48 字，不能包含控制字符。",
		"corps_bad_quotas": "请核对各兵种的编制人数。",
	"corps_mixed_service": "一个军团只能是一种兵役：民兵、征召兵或常备军。",
	"corps_changeover_engaged": "军团交战中不能换装兵役，请先撤出战斗。",
		"corps_bad_mix": "同一类装备的比例合计不能超过 100%。",
		"corps_closing": "军团正在解散，兵员返回驻地后将撤销名册。",
		"corps_managed_army": "部队由军团统一调度，请在军团页调整部署。",
		"corps_capacity_full": "军团和模板数量已达上限。",
		"technology_locked": "尚未解锁这项科技。",
		"not_own_territory": "只能编成本国可控领土上的驻军。",
		"cell_occupied": "被占领的地块不能编成部队。",
		"command_no_local_garrison": "当地没有可编成部队的驻军。",
		"command_no_training_garrison": "当地没有可用于训练的驻军。",
		"command_budget_channels_exceed_10000": "军费各项份额合计不能超过 100%。",
		"command_unknown_army": "部队已不存在。",
		"command_not_owner": "只能指挥本国部队。",
		"command_army_in_engagement": "交战中无法开始探路。",
		"military_path_unreachable": "部队与目标之间没有可通行的路线。",
		"command_bad_state_building": "建筑不在军事目录里。",
		"military_state_building_unmapped": "该建筑暂未接入建造系统。",
		"military_executor_unavailable": "军事机构尚未接通。",
		"opinion_too_low": "对方不愿签约，好感不足。",
		"deal_pending": "双方有一笔交易正在等候付款。",
		"deal_reparations_due": "两国间还有战争赔款未清。",
		"gift_no_income": "本国没有足够的年收入。",
		"gift_treasury_short": "国库现金不足。",
		"gift_on_the_way": "上一份礼物还在路上。",
		"diplomacy_payment_failed": "付款没有成功，约定作废。",
		"embargo_active": "双方仍有贸易禁运，对方拒绝签约。",
		"recent_breach": "撕约冷却期未过，对方拒绝重新立约。",
		"at_war": "双方正在交战，无法签约。",
		"peace_offer_missing": "对方没有提出和议。",
		"war_truce_active": "停战尚未到期，未能宣战。",
		"war_allies": "双方仍是盟友，未能宣战。",
		"war_defensive_pact_active": "防御协定生效中，未能宣战。",
		"war_defensive_cooldown": "解除防御协定不满 180 日，未能宣战。",
		"war_non_aggression_active": "互不侵犯条约仍有效，未能宣战。",
		"war_breach_cooldown": "撕约冷却未满，未能宣战。",
		"war_alliance_cooldown": "解盟不满 180 日，未能宣战。",
		"war_already_active": "双方已在交战。",
		"war_no_soldiers": "没有可用兵力，未能宣战。",
		"command_country_unknown": "该国已不存在。",
		"offer_value_too_low": "对方认为交易价值不足，未接受提议。",
		"trade_empty_or_too_large": "交易清单为空或项数过多。",
		"trade_treasury_short": "本国国库现金不足，未能发起交易。",
		"trade_target_treasury_short": "对方国库现金不足，未能达成交易。",
		"trade_cannot_cede_last_cell": "不能转让最后一处领土。",
		"trade_cell_is_capital": "首都所在地块不可交易。",
		"trade_cell_occupied": "被占领地块不可交易。",
		"trade_cell_in_combat": "交战中的地块不可交易。",
		"trade_cell_not_owned": "该地块不属于交易方。",
		"trade_both_sides_cash": "双方不可同时列出现金。",
		"trade_no_embargo_to_lift": "当前没有生效的禁运可解除。",
		"trade_tariff_already_lower": "当前关税已不高于约定上限。",
		"trade_envoy_queue_full": "对方使节队列已满，稍后再试。",
		"treaty_already_active": "该条约已经生效。",
	}.get(code, "无法执行该军事指令。")


func military_last_sequence(host) -> int:
	return host._state.military_last_sequence


# ─── Military army orders on the map (design §14.2) ────────────────────────
# The workspace only asks for the mode; the targeting loop lives here because
# this is where a map click becomes a cell. 地图点击只预览，档案上的确认键提交。

func begin_military_arm_order(host, army: int, mode: String, radius: int = 1) -> Dictionary:
	var facade = host._military_facade()
	if facade == null:
		return host._result(false, "runtime_unavailable", "军事机构尚未接通。")
	if mode != "explore":
		return host._result(false, "front_command_required", "请在「战局」派出军团。")
	if army <= 0 or radius < 1 or radius > 6:
		return host._result(false, "invalid_args", "请选择探路队和 1–6 格的探查半径。")
	var detail = facade.call("army", army) if facade.has_method("army") else {}
	if detail is Dictionary and detail.get("ok", false):
		if not _is_own_army(host, facade, detail):
			return host._result(false, "command_not_owner", "只能指挥本国探路队。")
		if int(detail.get("engagement", -1)) >= 0:
			return host._result(false, "command_army_in_engagement", "交战中无法开始探路。")
		if not detail.get("scout_actions", false):
			return host._result(false, "front_command_required", "仅和平时期已到位的独立探路队可探路。")
	host.cancel_military_arm_order()
	host._state.military_order_army = army
	host._state.military_order_mode = mode
	host._state.military_order_radius = radius
	host._state.military_order_target = -1
	host._state.military_order_message = "点击地图选择探查中心，再确认探查半径。"
	host._military_component._apply_military_render_selection(host, army)
	host._military_component._clear_military_path_preview(host)
	host._military_component._notify_military_arm_order(host)
	var armed = host._result(true, "ok", "在地图上点目标格。")
	armed["mode"] = mode
	armed["radius"] = radius
	return armed


func _is_own_army(host, facade, detail: Dictionary) -> bool:
	var owner_slot := int((detail as Dictionary).get("owner_slot", -1))
	var player_slot := -1
	if facade.has_method("country_snapshot"):
		var snap = facade.call("country_snapshot", host._player_country_handle)
		if snap is Dictionary and snap.has("country_slot"):
			player_slot = int((snap as Dictionary).get("country_slot", -1))
	if player_slot < 0 and host._player_country_handle > 0:
		player_slot = int(host._player_country_handle & 0xFFFFFFFF)
	if player_slot >= 0 and owner_slot >= 0:
		return owner_slot == player_slot
	return true



func begin_corps_order(host, id: int, mode: String) -> Dictionary:
	if id <= 0 or mode not in ["move", "explore"]:
		return host._result(false, "invalid_args", "请选择军团和任务。")
	host.cancel_military_arm_order()
	host._state.military_order_corps = id
	host._state.military_order_mode = mode
	host._state.military_order_radius = 2 if mode == "explore" else 0
	host._state.military_order_message = ""
	_notify_military_arm_order(host)
	return host._result(true, "ok", "")


func cancel_military_arm_order(host) -> void:
	if not host._state.military_order_mode.is_empty():
		host.clear_cell_highlights()
	host._state.military_order_corps = 0
	host._state.military_order_army = 0
	host._state.military_order_mode = ""
	host._state.military_order_radius = 0
	host._state.military_order_target = -1
	host._state.military_order_preview.clear()
	host._state.military_order_message = ""
	host._military_component._clear_military_path_preview(host)
	host._military_component._notify_military_arm_order(host)



func military_arm_order(host) -> Dictionary:
	var selected_count = 0
	var area_cells = host._state.military_order_preview.get("area", PackedInt32Array())
	if area_cells is PackedInt32Array:
		selected_count = (area_cells as PackedInt32Array).size()
	var ready = host._state.military_order_target >= 0
	return {"corps_id": host._state.military_order_corps,
		"army": host._state.military_order_army, "mode": host._state.military_order_mode,
		"radius": host._state.military_order_radius, "target": host._state.military_order_target,
		"ready": ready,
		"message": host._state.military_order_message,
		"days": int(host._state.military_order_preview.get("days", 0)),
		"cell_count": selected_count}



func _notify_military_arm_order(host) -> void:
	if host._ui_manager != null and host._ui_manager.has_method("update_military_arm_order"):
		host._ui_manager.call("update_military_arm_order", host.military_arm_order())



func set_military_arm_order_radius(host, radius: int) -> void:
	if host._state.military_order_mode != "explore":
		return
	host._state.military_order_radius = clampi(radius, 1, 6)
	if host._state.military_order_target >= 0:
		host.military_arm_order_click(host._state.military_order_target)
	else:
		host._military_component._notify_military_arm_order(host)


func confirm_military_arm_order(host) -> Dictionary:
	if host._state.military_order_target < 0:
		return host._result(false, "target_required", "先在地图上选择目标。")
	var target_cell: int = host._state.military_order_target
	var sent: Dictionary
	if host._state.military_order_corps > 0:
		var args := {"corps_id": host._state.military_order_corps, "cell": target_cell}
		if host._state.military_order_mode == "explore":
			args.radius = host._state.military_order_radius
		sent = host.request_command(StringName("military.corps." + host._state.military_order_mode), args)
	else:
		sent = host.request_command(&"military.army.explore", {"army": host._state.military_order_army,
			"cell": target_cell, "radius": host._state.military_order_radius})
	if bool(sent.get("ok", false)):
		host.cancel_military_arm_order()
	else:
		host._state.military_order_message = String(sent.get("message", "命令未能下达，请重试。"))
		host._military_component._notify_military_arm_order(host)
	return sent


## Map click while an order is pending. Returns true when the click belonged to
## the order (the caller must then not open the cell panel for it).

func military_arm_order_click(host, cell: int) -> bool:
	if host._state.military_order_mode.is_empty() or cell < 0:
		return false
	# 行军模式下再次点击同一预览格直接出发，免去回侧栏点确认。
	if host._state.military_order_mode == "move" and host._state.military_order_target == cell:
		host.confirm_military_arm_order()
		return true
	host._state.military_order_target = -1
	host._state.military_order_preview.clear()
	host._military_component._clear_military_path_preview(host)
	host.clear_cell_highlights()
	if host._state.military_order_mode == "move":
		host._state.military_order_target = cell
		host.highlight_cells(PackedInt32Array([cell]), false)
		host._state.military_order_message = ""
		_notify_military_arm_order(host)
		return true
	var explore_cells = host._military_area_cells(cell, host._state.military_order_radius)
	host._state.military_order_target = cell
	host._state.military_order_preview = {"area": explore_cells, "days": 0,
		"cells": PackedInt32Array()}
	host.highlight_cells(explore_cells, false)
	host._state.military_order_message = ""
	host._military_component._notify_military_arm_order(host)
	return true


func _clear_military_path_preview(host) -> void:
	var layers = host._military_layers()
	if layers != null and layers.has_method("clear_route"):
		layers.call("clear_route")


## 仅预览探路范围；实际探查格由后台根据中心和半径生成。

func _military_area_cells(host, centre: int, radius: int) -> PackedInt32Array:
	var cells = PackedInt32Array()
	var map = host._runtime_host.current_map() if host._runtime_host != null \
		and host._runtime_host.has_method("current_map") else null
	if map == null or centre < 0:
		return cells
	var neighbours: PackedInt32Array = map.neighbor_indices_packed()
	var frontier = PackedInt32Array([centre])
	var seen = {}
	seen[centre] = true
	cells.append(centre)
	for _step in range(maxi(0, radius)):
		var next = PackedInt32Array()
		for cell in frontier:
			var base = int(cell) * 6
			if base + 6 > neighbours.size():
				continue
			for direction in range(6):
				var neighbour = int(neighbours[base + direction])
				if neighbour < 0 or seen.has(neighbour):
					continue
				seen[neighbour] = true
				next.append(neighbour)
				if cells.size() < 256:
					cells.append(neighbour)
		frontier = next
	return cells



func _apply_military_render_selection(host, army: int) -> void:
	var facade = host._military_facade()
	if facade != null and facade.has_method("set_render_selection"):
		facade.call("set_render_selection", army)



func _military_layers(host):
	if host._runtime_host != null and "military_map_layers" in host._runtime_host:
		return host._runtime_host.get("military_map_layers")
	return null


## Workspace selection: ask the native snapshot to expose this army's area and
## remaining path so the area/route layers follow the selection.

func set_military_render_selection(host, army_handle: int) -> Dictionary:
	var facade = host._military_facade()
	if facade == null or not facade.has_method("set_render_selection"):
		return host._result(false, "runtime_unavailable", "军事机构尚未接通。")
	var result: Dictionary = facade.call("set_render_selection", int(army_handle))
	return result if result is Dictionary else host._result(false, "command_rejected", "")


## Same native preview used by the targeting draft, for other UI callers.

func preview_military_path(host, army_handle: int, cell: int) -> Dictionary:
	var facade = host._military_facade()
	if facade == null or not facade.has_method("preview_path"):
		return {"ok": false, "reason": "runtime_unavailable"}
	var result = facade.call("preview_path", int(army_handle), int(cell))
	return result if result is Dictionary else {"ok": false, "reason": "command_rejected"}


## Front-edge probe for the war chapter: the render snapshot carries the per-edge
## progress byte but not the keys (they only feed MilitaryFrontLayer).

func military_front_probe(host) -> Dictionary:
	var facade = host._military_facade()
	if facade == null or not facade.has_method("render_snapshot"):
		return {"ok": false, "keys": PackedInt32Array(), "progress": PackedByteArray()}
	var snapshot = facade.call("render_snapshot", -1)
	if not (snapshot is Dictionary) or snapshot.get("ok") != true \
			or not snapshot.get("available", true) or not snapshot.has("front_edges"):
		return {"ok": false, "keys": PackedInt32Array(), "progress": PackedByteArray()}
	return {"ok": true,
		"published_day": snapshot.get("published_day"), "published_revision": snapshot.get("published_revision"),
		"keys": (snapshot as Dictionary).get("front_edges", PackedInt32Array()),
		"progress": (snapshot as Dictionary).get("front_progress", PackedByteArray())}


## Latest military events for the battle log (same ring as the daily system's
## cursor; this read never advances it).

func military_events_probe(host, limit: int = 512) -> Array:
	var facade = host._military_facade()
	if facade == null or not facade.has_method("poll_events"):
		return []
	var batch = facade.call("poll_events", 0, limit)
	return batch if batch is Array else []


## MilitaryBattleLogRow (the core's last 64 battles) has no bridge accessor yet,
## so there is nothing truthful to report here; the battle log falls back to the
## event ring. Report unavailable rather than invent a row.

static func battle_log_probe(host) -> Dictionary:
	return {"available": false, "reason": "military_battle_log_api_missing"}


## Truce end day with a country slot, -1 when none.
static func military_truce_until(host, slot: int) -> int:
	if slot < 0 or host == null:
		return -1
	var facade = host._military_facade()
	if facade == null or not facade.has_method("country_snapshot"):
		return -1
	var handle := int(host.country_handle()) if host.has_method("country_handle") else 0
	if handle == 0:
		return -1
	var snap = facade.call("country_snapshot", handle)
	if not (snap is Dictionary):
		return -1
	var truces = (snap as Dictionary).get("truces", null)
	if not (truces is Dictionary):
		return -1
	return int((truces as Dictionary).get(slot, (truces as Dictionary).get(str(slot), -1)))




func _military_facade(host):
	var runtime_host = host._runtime_host
	if runtime_host == null:
		return null
	if runtime_host.has_method("get_military_facade"):
		var direct = runtime_host.get_military_facade()
		if direct != null:
			return direct
	if not runtime_host.has_method("generator"):
		return null
	var generator = runtime_host.generator()
	if generator == null or not generator.has_method("get_military_facade"):
		return null
	return generator.get_military_facade()


static func _military_command_entry(id: StringName, args: Dictionary, command_map: Dictionary) -> Dictionary:
	var entry := {"op": String(command_map[id]), "country": 0}
	match String(id):
		"military.force.set_target":
			entry["count"] = int(args.get("mode", 0))
			entry["value"] = int(args.get("value", 0))
		"military.config.set_quality_policy":
			entry["policy"] = int(args.get("policy", 0))
		"military.config.auto_retrain", "military.force.set_levy", \
				"military.force.set_auto_discharge":
			entry["count"] = 1 if bool(args.get("enabled", false)) else 0
		"military.barracks.pause":
			entry["cell"] = int(args.get("cell", -1))
			entry["count"] = 1 if bool(args.get("paused", false)) else 0
		"military.train":
			entry["cell"] = int(args.get("cell", -1))
			entry["unit_from"] = String(args.get("from", "militia"))
			entry["unit_to"] = String(args.get("to", ""))
			entry["count"] = int(args.get("count", 0))
		"military.state.build", "military.state.demolish":
			entry["cell"] = int(args.get("cell", -1))
			entry["unit_to"] = int(args.get("building", -1))
			if id == &"military.state.build":
				entry["count"] = int(args.get("count", 1))
		"military.policy.set_wage":
			entry["count"] = int(args.get("mode", 0))
			entry["value"] = int(args.get("value", 0))
		"military.policy.set_reserve", "military.set_mobilization":
			entry["count"] = args.tier
		"military.policy.set_procurement":
			entry["value"] = int(args.get("bp", 0))
		"military.policy.set_budget":
			# -1 表示本项不改；原生按未传入项沿用当前值校验三项之和 <= 100%。
			entry["value"] = int(args.get("total_bp", 0))
			entry["int_pairs"] = PackedInt32Array([
				int(args.get("wage_bp", -1)),
				int(args.get("upkeep_bp", -1)),
				int(args.get("procurement_bp", -1)),
			])
		"military.corps.move", "military.corps.hold", "military.corps.stop", "military.corps.explore", "military.corps.split", "military.corps.merge":
			entry["corps_id"] = args.corps_id
			for key in ["cell", "radius", "count"]:
				if args.has(key):
					entry[key] = args[key]
		"military.corps.open_front":
			entry["corps_id"] = args.corps_id
			entry["segment_id"] = args.segment_id
		"military.corps.assign_war":
			entry["war_id"] = args.war_id
			entry["corps_ids"] = args.corps_ids
		"military.war.set_strategy":
			entry["war_id"] = args.war_id
			entry["strategy"] = args.strategy
		"military.corps.apply_template", "military.corps.deploy_batch":
			entry["corps_ids"] = args.corps_ids
			if id == &"military.corps.apply_template":
				entry["template_id"] = args.template_id
				entry["int_pairs"] = args.int_pairs
			else:
				entry["front_id"] = args.front_id
		"military.corps.assign_front", "military.corps.recall":
			entry["corps_id"] = args.corps_id
			if args.has("front_id"):
				entry["front_id"] = args.front_id
		"military.front.set_objective":
			entry["front_id"] = args.front_id
			entry["objective"] = args.objective
		"military.front.set_order":
			entry["front_id"] = args.front_id
			entry["order"] = args.order
		"military.corps.create", "military.corps.template", "military.corps.edit", "military.corps.remove":
			entry["name"] = args.get("name", "")
			entry["other"] = args.get("other", 0)
			entry["cell"] = args.get("rally_cell", -1)
			entry["priority"] = args.get("priority", 1)
			entry["int_pairs"] = args.get("int_pairs", PackedInt32Array())
		"military.army.station", "military.army.stop":
			entry["army"] = int(args.get("army", 0))
		"military.army.explore":
			entry["army"] = int(args.get("army", 0))
			entry["cell"] = int(args.get("cell", -1))
			entry["radius"] = int(args.get("radius", 0))
		"military.war.declare", "military.war.set_objective":
			entry["other"] = args["target" if entry.op == "war.declare" else "war_id"]
			entry["aim"] = args.get("aim", 0)
			entry["aim_value"] = args.get("aim_value", 0)
		"military.peace.propose", "military.peace.respond":
			entry["other"] = int(args.get("war_id", 0))
			entry["terms"] = args.get("terms", [])
			if String(id) == "military.peace.respond":
				entry["count"] = 1 if bool(args.get("accept", false)) else 0
				entry["proposal"] = int(args.get("proposal", 0))
		"diplomacy.open_borders", "diplomacy.non_aggression", "diplomacy.alliance", "diplomacy.defensive_pact", "diplomacy.trade_agreement", "diplomacy.embargo":
			entry["other"] = int(args.get("target", 0))
			entry["enabled"] = bool(args.get("enabled", true))
		"diplomacy.propose_trade":
			entry["other"] = int(args.get("target", 0))
			entry["items"] = args.get("items", [])
		"diplomacy.set_trade_stance":
			entry["other"] = int(args.get("target", 0))
			entry["count"] = preload("res://scripts/game/player_command_validation.gd").DIPLOMACY_STANCES.find(args.get("stance", ""))
		"diplomacy.send_gift":
			entry["other"] = int(args.get("target", 0))
			entry["count"] = int(args.get("tier", -1))
		"diplomacy.tariff_default":
			entry["other"] = int(args.get("target", 0))
			entry["mult_bp"] = int(args.get("mult_bp", 10000))
			if args.has("direction"):
				entry["direction"] = int(args.get("direction", 0))
		"diplomacy.tariff_good":
			entry["other"] = int(args.get("target", 0))
			entry["good"] = int(args.get("good", -1))
			entry["mult_bp"] = int(args.get("mult_bp", -1))
			if args.has("direction"):
				entry["direction"] = int(args.get("direction", 0))
	return entry
