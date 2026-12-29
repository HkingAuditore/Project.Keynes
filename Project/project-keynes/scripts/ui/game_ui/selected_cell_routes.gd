extends RefCounted

const MilitaryWarFeedback := preload("res://scripts/ui/game_ui/military_war_feedback.gd")
const MilitaryFrontRoutes := preload("res://scripts/ui/game_ui/military_front_routes.gd")

## Refreshes selected cell, object, and army detail from committed state.




static func _invalidate_live_revision(host) -> void:
	host._cell_panel.geography_refresh_id += 1
	host._live_revision_cell = -1
	host._live_revision_tab = ""
	host._live_common_hash = 0
	host._live_category_generation = -1
	host._live_tax_policy_version = -1
	host._live_category_hash = 0
	host._live_revision_valid = false



static func _on_object_details_requested(host, request: Dictionary) -> void:
	if host._selected_cell == null or host._inspector_view_model == null \
			or host._right_panel == null:
		return
	var is_family = String(request.get("kind", "")) == "family"
	var payload = host._inspector_view_model.build_family_detail(host._selected_cell, request) \
		if is_family else host._inspector_view_model.build_object_detail(host._selected_cell, request)
	if bool(payload.get("data_pending", false)):
		host._pending_object_request = request.duplicate(true)
		host._schedule_inspector_retry()
		return
	host._pending_object_request = {}
	if payload.is_empty():
		return
	host._object_detail_context = {
		"cell_idx": int(host._selected_cell.index),
		"kind": "family" if is_family else String(payload.get("kind", "")),
		"item_id": String(payload.get("item_id", "")),
	}
	host._object_detail_context["request"] = request.duplicate(true)
	if is_family:
		var handle := int(payload.get("actions", {}).get("family_handle", 0))
		if handle > 0 and not host._family_prestige_levels.has(handle):
			host._family_prestige_levels[handle] = int(payload.get("header", {}).get("prestige_level", 0))
		host._right_panel.show_family_workspace(payload)
	else:
		host._right_panel.show_object_detail(payload)
		if _needs_detail_refresh(payload) and host.is_inside_tree():
			host.get_tree().create_timer(0.15).timeout.connect(
				host._refresh_object_detail.bind(true), CONNECT_ONE_SHOT)
	host.call_deferred("_layout_right_panel")



static func _needs_detail_refresh(payload: Dictionary) -> bool:
	return bool(payload.get("trade_orders_pending", false)) \
		or bool(payload.get("row", {}).get("construction_pending", false))


static func _close_object_detail_dialog(host) -> void:
	host._pending_object_request.clear()
	host._object_detail_context = {}
	if host._right_panel != null:
		host._right_panel.close_detail(false)
		host.call_deferred("_layout_right_panel")



static func _refresh_object_detail(host, force: bool = false) -> void:
	if host._object_detail_context.is_empty() or host._selected_cell == null \
			or host._inspector_view_model == null or host._right_panel == null \
			or not host._right_panel.detail_open():
		return
	var now_ms = Time.get_ticks_msec()
	if not force and now_ms - host._last_object_detail_ms < 200:
		return
	if int(host._object_detail_context.get("cell_idx", -1)) != int(host._selected_cell.index):
		host._close_object_detail_dialog()
		return
	var request: Dictionary = host._object_detail_context.get("request", {})
	var is_family = String(host._object_detail_context.get("kind", "")) == "family"
	var payload = host._inspector_view_model.build_family_detail(host._selected_cell, request) \
		if is_family else host._inspector_view_model.build_object_detail(host._selected_cell, request)
	host._last_object_detail_ms = now_ms
	if bool(payload.get("data_pending", false)):
		return
	if payload.is_empty():
		host._close_object_detail_dialog()
		return
	if is_family:
		_observe_family_prestige_promotion(host, payload)
		host._right_panel.refresh_family_workspace(payload)
	else:
		host._right_panel.refresh_object_detail(payload)
		if _needs_detail_refresh(payload) and host.is_inside_tree():
			host.get_tree().create_timer(0.15).timeout.connect(
				host._refresh_object_detail.bind(true), CONNECT_ONE_SHOT)


static func _observe_family_prestige_promotion(host, payload: Dictionary) -> void:
	var handle := int(payload.get("actions", {}).get("family_handle", 0))
	if handle <= 0:
		return
	var header: Dictionary = payload.get("header", {})
	var level := int(header.get("prestige_level", 0))
	if not host._family_prestige_levels.has(handle):
		host._family_prestige_levels[handle] = level
		return
	var prev := int(host._family_prestige_levels[handle])
	host._family_prestige_levels[handle] = level
	if level > prev and level > 0:
		host._ensure_research_toast()
		if host._research_toast != null:
			var label := String(header.get("prestige_label", str(level)))
			var name := String(header.get("name", "显赫家族"))
			host._research_toast.show_family_promoted(name, label, "威望升阶 · 地域独特效果增强")


## ── 军务档案（右栏部队 / 战线页）──────────────────────────────────────────
## 拾取在地图层、格式在 MilitaryViewModel；这里只负责开合、定位、动作转发与
## 每日合并刷新。它和对象详情共用 DetailShell，所以面板变宽/目录列都由既有的
## _layout_right_panel() 与 InspectorPanel._sync_split_layout() 决定。



static func set_world_context(host, map: MapData,
		generator: MapGenerator,
		view_adapter: DCViewAdapter,
		world_clock: WorldClock,
		sea_level: float,
		hex_size: float) -> void:
	if host._inspector_view_model == null:
		host._inspector_view_model = CellInspectorViewModel.new()
	if host._player_controller is PlayerController:
		host._inspector_view_model.military_available = host._player_controller.panel_access.lock_reason("military").is_empty()
	host._cancel_inspector_retry()
	host._map = map
	host._world_clock = world_clock
	host._family_prestige_levels.clear()
	host._gdp_ledger.configure(generator, world_clock, map)
	if host._colonization_route != null:
		var wrap_period := float(host._diagnostics_source.map_wrap_period_x()) \
			if host._diagnostics_source != null and host._diagnostics_source.has_method(
				"map_wrap_period_x") else 0.0
		host._colonization_route.set_context(map, world_clock, hex_size, wrap_period)
	host._inspector_view_model.set_context(map, generator, view_adapter, world_clock, sea_level, hex_size)
	host._inspector_view_model.set_gdp_ledger(host._gdp_ledger)
	host._hover_hex_size = hex_size
	if host._cell_hover_view_model == null:
		host._cell_hover_view_model = CellHoverViewModel.new()
	host._cell_hover_view_model.set_context(map, generator, host._inspector_view_model, world_clock)
	if host._cell_hover_card != null:
		host._cell_hover_card.reset_for_world()
		host._configure_cell_hover_card()
	host._object_detail_context.clear()
	host._selection_context = ""
	host._invalidate_live_revision()
	if host._country_view_model == null:
		host._country_view_model = CountryViewModel.new()
	# 地图必须一起交出去：军事/外交视图模型要读领土镜像、邻接与视野，而 MapGenerator
	# 没有公开的 map getter（它的 `current_map()` 只在截图 fixture 里存在）。
	host._country_view_model.set_context(generator, map)
	host._country_view_model.set_gdp_ledger(host._gdp_ledger)
	if host._country_panel != null and host._country_panel.has_method("set_country_view_model"):
		host._country_panel.set_country_view_model(host._country_view_model)
	host._bind_country_runtime_events(generator)
	if host._era_reward_dialog != null:
		host._era_reward_dialog.close_offer()
		host._era_reward_dialog.close_overview(true)
	if host._era_indicator != null:
		host._era_indicator.reset_for_world()
		# refresh_country_binding 已同步新世界候选；重置动画后保留待领提示。
		host._era_indicator.set_offer_available(String(host._era_offer.get("status", "NONE")) in ["OPEN", "ERROR"])
	if host._era_flight != null:
		host._era_flight.cancel()
	host._era_transfer_name = ""
	# 新世界/读档：撤掉进行中的大典（不补发落地，不恢复旧世界的时钟），只建立显示基线。
	host._abort_era_ceremony()
	host._era_celebrated_index = -1
	host._era_advancement_snapshot = {}
	if host._era_panel != null:
		host._era_panel.close(true)
	host._refresh_era_indicator()
	host._refresh_player_discovery_context()
	if host._right_panel != null:
		host._right_panel.reset_for_world()
	if host._country_panel != null and host._country_panel.has_method("set_player_controller"):
		host._country_panel.set_player_controller(host._player_controller)
	if host._map_overlay_toolbar != null:
		host._map_overlay_toolbar.reset_for_world()
	if host._map_overlay_legend != null:
		host._map_overlay_legend.update_for_mode(OverlayMode.MODE.NONE)
	if host._right_panel != null:
		host._right_panel.close_detail(false)
	if host._colonization_panel != null:
		host._colonization_panel.close_panel()
	if host._gm_console != null:
		host._gm_console.refresh_gm_capabilities()
	if host._country_panel != null:
		host._country_panel.visible = false
	if host._country_action_bar != null:
		host._country_action_bar.set_active("")

static func _sync_military_map_toolbar(host) -> void:
	var layers = host._diagnostics_source.get("military_map_layers") \
		if host._diagnostics_source != null else null
	MilitaryWarFeedback.bind(host, layers)
	if host._cell_hover_view_model != null and host._cell_hover_view_model.has_method("set_military_layers"):
		host._cell_hover_view_model.set_military_layers(layers)
	if host._military_map_toolbar == null:
		return
	if layers == null or not layers.has_method("layer_visibility") or (host._player_controller is PlayerController \
			and not host._player_controller.panel_access.lock_reason("military").is_empty()):
		host._military_map_toolbar.set_available(false)
		return
	host._military_map_toolbar.set_available(true)
	var state: Dictionary = layers.layer_visibility()
	for key in state:
		host._military_map_toolbar.set_layer_visibility(StringName(key), bool(state[key]))

static func _report_inspector_daily_timing(host, timing: Dictionary, started_usec: int) -> void:
	if not WebTelemetry.enabled():
		return
	var total := float(Time.get_ticks_usec() - started_usec) / 1000.0
	if total < 200.0:
		return
	WebTelemetry.emit("inspector_daily", {
		"dur": int(total),
		"ran": bool(timing.get("ran", false)),
		"tab": String(timing.get("tab", "")),
		"build_ms": int(float(timing.get("live_patch_build_ms", 0.0))),
		"apply_ms": int(float(timing.get("live_patch_apply_ms", 0.0))),
	})

static func refresh_selected_daily_lines(host, force: bool = false, day_idx: int = -1) -> Dictionary:
	var _t_all := Time.get_ticks_usec()
	var timing: Dictionary = {
		"ran": false,
		"tab": "",
		"live_patch_build_ms": 0.0,
		"live_patch_apply_ms": 0.0,
	}
	if host._selected_cell == null or host._inspector_view_model == null or host._right_panel == null:
		host._report_inspector_daily_timing(timing, _t_all)
		return timing
	# 视野状态变了意味着页签集合变了，打补丁改不动页签栏，必须整块重建。
	var fog := VisionSolver.displayed_fog_state(host._map, int(host._selected_cell.index))
	if fog != host._selected_fog_state:
		host._selected_fog_state = fog
		host._set_inspector_trace_cell(int(host._selected_cell.index) \
			if fog == VisionSolver.FOG_VISIBLE else -1)
		host.refresh_selected_panel()
		timing["rebuilt"] = true
		timing["ran"] = true
		host._report_inspector_daily_timing(timing, _t_all)
		return timing
	var tab_id = host._right_panel.current_tab()
	timing["tab"] = tab_id
	if host._inspector_view_model.has_method("set_economy_segment") \
			and host._right_panel.has_method("economy_segment"):
		host._inspector_view_model.set_economy_segment(host._right_panel.economy_segment())
	host._inspector_view_model.observe_temperature(host._selected_cell, day_idx)
	var now_ms := Time.get_ticks_msec()
	var population_list = tab_id == "population" or (
		tab_id == "economy" and host._right_panel.has_method("economy_segment") \
		and host._right_panel.economy_segment() == "population")
	# 市场/建筑/地理的完整 category 仍按墙钟合并。人口列表改走无需求预览的
	# list snapshot，每个模拟日都能改人数，不再被 750ms 拖住。
	if not force and not population_list \
			and now_ms - host._last_cached_panel_ms < host.INSPECTOR_FULL_PATCH_INTERVAL_MSEC:
		host._refresh_object_detail(false)
		if host._right_panel.detail_open():
			timing["ran"] = true
		host._report_inspector_daily_timing(timing, _t_all)
		return timing
	if not population_list:
		host._last_cached_panel_ms = now_ms
	var revision: Dictionary = host._inspector_view_model.live_patch_revision(
		host._selected_cell, tab_id, population_list)
	var next_selection_context = host._revision_selection_context(revision)
	if not host._selection_context.is_empty() and next_selection_context != host._selection_context:
		host._selection_context = next_selection_context
		host.refresh_selected_panel()
		timing["rebuilt"] = true
		timing["ran"] = true
		host._report_inspector_daily_timing(timing, _t_all)
		return timing
	host._selection_context = next_selection_context
	host._cell_panel.geography_refresh_id += 1
	var build_started_usec := Time.get_ticks_usec()
	var patch = host._inspector_view_model.build_live_patch(
		host._selected_cell,
		tab_id,
		true,
		revision.get("population_summary", {}),
		not population_list
	)
	timing["live_patch_build_ms"] = (
		Time.get_ticks_usec() - build_started_usec) / 1000.0
	if population_list:
		var next_category_hash := 0
		if patch.has("category"):
			next_category_hash = hash(patch["category"])
		var same_target = host._live_revision_valid \
			and host._live_revision_cell == int(host._selected_cell.index) \
			and host._live_revision_tab == tab_id
		if same_target and next_category_hash == host._live_category_hash:
			patch.erase("category")
		else:
			host._live_category_hash = next_category_hash
		host._live_revision_cell = int(host._selected_cell.index)
		host._live_revision_tab = tab_id
		host._live_common_hash = int(revision.get("common_hash", 0))
		host._live_category_generation = int(revision.get("category_generation", -1))
		host._live_tax_policy_version = int(revision.get("tax_policy_version", -1))
		host._live_revision_valid = true
	var apply_started_usec := Time.get_ticks_usec()
	# Sample once on the drawn map. Update the header and GDP immediately so
	# the queued category can never overwrite newer published KPIs.
	if tab_id == "geography" and patch.has("category") and not force \
			and not host._right_panel.detail_open() and not host._right_panel.military_workspace_open() \
			and host.is_inside_tree():
		var content := {"tab_id": tab_id, "category": patch["category"]}
		patch.erase("category")
		host.get_tree().process_frame.connect(_flush_geography.bind(host,
			host._cell_panel.geography_refresh_id, host._selected_cell, host._map,
			host._right_panel, fog, content), CONNECT_ONE_SHOT)
	host._right_panel.apply_live_patch(patch)
	if host._right_panel.military_workspace_open():
		var mil_category: Dictionary = host._inspector_view_model.build_tab_category(
			host._selected_cell, "military")
		if not mil_category.is_empty():
			host._right_panel.set_military_cell_model(mil_category)
	host._refresh_object_detail(force or not population_list)
	timing["live_patch_apply_ms"] = (
		Time.get_ticks_usec() - apply_started_usec) / 1000.0
	timing["ran"] = true
	host._report_inspector_daily_timing(timing, _t_all)
	return timing

static func _flush_geography(host, request: int, cell, map, panel, fog: int, content: Dictionary) -> void:
	if not is_instance_valid(host) or not host.is_inside_tree() or host.is_queued_for_deletion() \
			or request != host._cell_panel.geography_refresh_id or host._selected_cell != cell \
			or host._map != map or not is_instance_valid(panel) or host._right_panel != panel \
			or panel.current_tab() != "geography" or host._inspector_view_model == null \
			or host._selected_fog_state != fog or VisionSolver.displayed_fog_state(map, cell.index) != fog:
		return
	panel.apply_live_patch(content)


static func refresh_selected_panel(host) -> void:
	if host._selected_cell == null or host._inspector_view_model == null or host._right_panel == null:
		return
	host._invalidate_live_revision()
	if host._inspector_view_model.has_method("set_economy_segment") \
			and host._right_panel.has_method("economy_segment"):
		host._inspector_view_model.set_economy_segment(host._right_panel.economy_segment())
	host._right_panel.set_model_for_selection(host._inspector_view_model.build(host._selected_cell))
	if host._right_panel.military_workspace_open():
		var mil_category: Dictionary = host._inspector_view_model.build_tab_category(
			host._selected_cell, "military")
		if not mil_category.is_empty():
			host._right_panel.set_military_cell_model(mil_category)
	host._selection_context = host._revision_selection_context(
		host._inspector_view_model.live_patch_revision(
			host._selected_cell, host._right_panel.current_tab()))
	host._refresh_object_detail(true)

static func _revision_selection_context(host, revision: Dictionary) -> String:
	return "%s|%s" % [
		String(revision.get("selection_context", "")),
		String(revision.get("tabs_signature", "")),
	]

static func open_military_dossier(host, kind: String, id: int, cell: int = -1) -> bool:
	var military_locked: bool = host._player_controller is PlayerController \
		and not host._player_controller.panel_access.lock_reason("military").is_empty()
	var logistics := kind in ["supply_front", "supply_corps"]
	if logistics:
		kind = kind.trim_prefix("supply_")
	if military_locked and (logistics or kind != "front"):
		return false
	if host._right_panel == null or host._player_controller == null or kind.is_empty() or (id < 0 if kind == "front" else id == 0):
		return false
	if not military_locked and kind in ["front", "corps"] and host._country_panel != null and host._country_view_model != null:
		var sector: Dictionary = {}
		if kind == "front" and host._player_controller.has_method("military_front_sector"):
			sector = host._player_controller.military_front_sector(id)
		var front := int(sector.get("front_id", 0))
		var war := int(sector.get("war_id", -1))
		if kind == "corps" or (front > 0 and war > 0):
			# Both routes bind to exactly the same country publication as the page.
			host._country_view_model.invalidate_cache(host.COUNTRY_DIRTY_MILITARY)
			var model: Dictionary = host._country_view_model.build("military")
			var section: Dictionary = model.get("military", {})
			var snap: Dictionary = section.get("snapshot", {})
			var player := int(host._player_controller.get_player_country_handle())
			if player != 0 and section.get("available", false) and snap.get("country", 0) == player:
				for row in snap.get("corps" if kind == "corps" else "fronts", []):
					if kind == "corps":
						if row.id != id or row.closing:
							continue
					elif row.war_id != war or row.front_id != front:
						continue
					host.open_country_section("military")
					var workspace = host._country_panel._military_workspace
					if not is_same(workspace._model, model):
						workspace.set_model(model)
					if logistics:
						return workspace.open_logistics(row.front_id)
					if kind == "corps":
						return workspace.open_corps(id)
					return workspace.open_front_command(war, front)
	if logistics or kind == "corps":
		return false
	if kind == "army":
		var vm = host._military_view_model()
		if vm != null:
			for group in vm.snapshot().get("corps", []):
				if not group.closing and id in group.army_handles:
					kind = "field"
					id = group.id
					break
	# 从国家事务全屏卷宗点开部队或战线档案时，必须先收起全屏卷宗，
	# 否则右栏军务档案会被遮在后面，地图也无法交互。
	if host._country_panel != null and host._country_panel.is_panel_open():
		host.close_country_panel()
	if kind == "army" and cell < 0 and host._player_controller.has_method("military_army_cell"):
		cell = int(host._player_controller.call("military_army_cell", id))
	var payload = host._military_dossier_payload(kind, id, cell)
	if payload.is_empty() or payload.get("frame_pending", false):
		return false
	if host._player_controller.has_method("select_military_corps"):
		host._player_controller.select_military_corps(id if kind == "field" else 0)
	# 重选同一支部队保留档案、滚动位置和选点草稿；关闭交给 × / Esc。
	if host._right_panel.military_dossier_open() \
			and host._right_panel.military_dossier_identity() == String(payload.get("identity", "")):
		if kind == "field" and cell >= 0 and cell != host._military_dossier_context.get("cell", -1):
			host._military_dossier_context.cell = cell
			host._right_panel.show_military_dossier(payload)
			if host._player_controller.has_method("focus_cell"):
				host._player_controller.call("focus_cell", cell)
		if kind not in ["army", "field"]:
			host.close_military_dossier()
		return true
	host._player_controller.cancel_military_arm_order()
	var was_visible = host._right_panel.visible
	UIAnimation.cancel(host._right_panel)
	host._military_dossier_context = {"kind": kind, "id": id, "cell": cell}
	host._last_military_dossier_ms = Time.get_ticks_msec()
	host._military_dossier_pending = false
	host._right_panel.set_directory_available(kind not in ["army", "field"] and host._selected_cell != null)
	# 只开军务档案、没有地块档案时，面板本身也要出现。
	if not host._right_panel.visible:
		host._right_panel.visible = true
	host._right_panel.show_military_dossier(payload)
	host._layout_right_panel()
	UIAnimation.refresh_rest_position(host._right_panel)
	if not was_visible:
		UIAnimation.fade_slide_in(host._right_panel, Vector2(24.0, 0.0), UITokens.ANIM_MED)
	host.update_military_arm_order(host._player_controller.military_arm_order())
	var focus := int(payload.get("focus_cell", -1))
	if focus >= 0 and host._player_controller.has_method("focus_cell"):
		host._player_controller.call("focus_cell", focus)
	return true

static func close_military_dossier(host) -> void:
	var was_open = host._right_panel != null and host._right_panel.military_dossier_open()
	# 每次点格都会走到这里：什么都没开时直接返回，别为一次选格多付一次原生调用。
	if not was_open and host._military_dossier_context.is_empty():
		return
	if host._player_controller != null:
		host._player_controller.cancel_military_arm_order()
	host._military_dossier_context.clear()
	host._military_dossier_pending = false
	if host._right_panel != null:
		host._right_panel.set_directory_available(true)
		if was_open:
			host._right_panel.close_detail(false)
	if host._player_controller != null \
			and host._player_controller.has_method("clear_military_map_selection"):
		host._player_controller.call("clear_military_map_selection")
	# 没有地块档案可回落时，面板本身也该收起。
	if was_open and host._selected_cell == null:
		host.hide_cell_panel()

static func military_dossier_open(host) -> bool:
	return host._right_panel != null and host._right_panel.military_dossier_open()

static func _military_dossier_payload(host, kind: String, id: int, cell: int = -1) -> Dictionary:
	var vm = host._military_view_model()
	if vm == null:
		return {}
	if kind == "field":
		return vm.MilitaryDossiers.corps_dossier(vm, id, cell)
	if kind == "army":
		var same_cell: Array = []
		# 行军后同格名录跟随部队当前位置，不继续展示开页时的旧驻地。
		if host._player_controller.has_method("military_army_cell"):
			var current_cell := int(host._player_controller.call("military_army_cell", id))
			if current_cell >= 0:
				cell = current_cell
		if cell >= 0 and host._player_controller != null \
				and host._player_controller.has_method("military_armies_at_cell"):
			same_cell = host._player_controller.call("military_armies_at_cell", cell)
		return vm.army_dossier(id, same_cell)
	if kind == "front":
		if host._player_controller == null \
				or not host._player_controller.has_method("military_front_sector"):
			return {}
		var sector: Dictionary = host._player_controller.call("military_front_sector", id)
		if sector.is_empty():
			return {}
		if not vm.same_frame(sector):
			return {"frame_pending": true}
		return vm.front_dossier(sector)
	return {}


## 每次开页/刷新建一个 view model：configure 只拷字典，真正的查询在
## build_military_model（O(armies)，走 200ms 合并窗口）与 facade.army（单支部队）。

static func _military_view_model(host) -> MilitaryViewModel:
	if host._country_view_model == null or host._player_controller == null:
		return null
	var handle := int(host._player_controller.get_player_country_handle())
	if handle == 0:
		return null
	var context: Dictionary = host._country_view_model.military_dossier_context(handle)
	context["current_day"] = int(host._world_clock.day_index()) if host._world_clock != null else -1
	context["player_controller"] = host._player_controller
	var vm = MilitaryViewModel.new()
	vm.configure(context)
	if not vm.available():
		return null
	return vm

static func _refresh_military_dossier(host, force: bool = false) -> void:
	MilitaryFrontRoutes.refresh(host)
	if host._military_dossier_context.is_empty() or host._right_panel == null \
			or not host._right_panel.military_dossier_open():
		return
	var now := Time.get_ticks_msec()
	if not force and now - host._last_military_dossier_ms < host.MILITARY_DOSSIER_REFRESH_INTERVAL_MSEC:
		host._military_dossier_pending = true
		host._arm_military_dossier_timer()
		return
	host._last_military_dossier_ms = now
	host._military_dossier_pending = false
	var payload = host._military_dossier_payload(
		String(host._military_dossier_context.get("kind", "")),
		int(host._military_dossier_context.get("id", 0)),
		int(host._military_dossier_context.get("cell", -1)))
	if payload.get("frame_pending", false):
		return # Keep the previous whole dossier until the map catches up.
	if payload.is_empty():
		host.close_military_dossier()
		return
	host._right_panel.refresh_military_dossier(payload)


# A territory transfer can change district coverage elsewhere in either
# country. Keep a full refresh when the ownership delta is unavailable.
static func _selection_territory_affected(host, report: Dictionary) -> bool:
	if not report.has("territory_affected_slots") or host._map == null:
		return true
	var cell := int(host._selected_cell.index)
	var owners: PackedInt32Array = host._map.country_slot_arr
	if cell < 0 or cell >= owners.size():
		return true
	return report.territory_affected_slots.has(owners[cell])


static func apply_country_commit(host, report: Dictionary) -> void:
	host._queue_era_indicator_refresh()
	if host._top_bar != null and host._country_view_model != null:
		host._top_bar.set_country_name(host._country_view_model.published_country_name())
	# 税务/国库 soft-commit 每天都会推 generation，但通常 0 格领土变更。
	# 以前这里无条件 COUNTRY_DIRTY_ALL + 全量科技定义重建，把 50x 主线程打到 ~90ms。
	var territory_changed := int(report.get("changed_cells", 0)) > 0
	var dirty_families := int(report.get("dirty_families", 0))
	var state_dirty = (dirty_families & host.NATIVE_DIRTY_COUNTRY_STATE) != 0 \
		or int(report.get("research_watermark", 0)) > 0 \
		or int(report.get("tax_watermark", 0)) > 0
	# Always check fog, owner and visible tabs immediately, including remote transfers.
	var refresh: Dictionary = host.refresh_selected_daily_lines(territory_changed)
	if territory_changed and host._selected_cell != null \
			and not refresh.get("rebuilt", false) and _selection_territory_affected(host, report):
		host.refresh_selected_panel()
	var domains = 0
	if territory_changed or state_dirty \
			or (dirty_families & host.NATIVE_DIRTY_COUNTRY_TERRITORY) != 0:
		domains |= host.COUNTRY_DIRTY_ECONOMY
	if state_dirty:
		domains |= host.COUNTRY_DIRTY_POLITICS
	# 归属变了，「已发现国家」清单、接壤面数与占领格都会变；外交页必须同一瞬间重算，
	# 否则名录会停在上一张地图上。
	if territory_changed or (dirty_families & host.NATIVE_DIRTY_COUNTRY_TERRITORY) != 0:
		domains |= host.COUNTRY_DIRTY_DIPLOMACY
	# A worker country commit can advance the published country generation while
	# leaving the legacy dirty-family bits empty.  The technology archive reads
	# that committed research snapshot, so while it is open it must observe every
	# committed country boundary; otherwise the old cached model survives until a
	# technology click forces a direct live snapshot.  Closed or other sections
	# only invalidate the cached technology model (no build), so reopening never
	# presents a model from before the panel was closed.
	var research_committed = int(report.get("generation", report.get("country_generation", 0))) > 0 \
			or int(report.get("changed_countries", 0)) > 0 \
			or state_dirty
	if research_committed:
		domains |= host.COUNTRY_DIRTY_TECHNOLOGY
	var research_poll := {"states_changed": false, "completed": false}
	if research_committed:
		var now_ms := Time.get_ticks_msec()
		if now_ms >= host._next_research_toast_poll_ms:
			host._next_research_toast_poll_ms = now_ms + host.RESEARCH_TOAST_POLL_INTERVAL_MSEC
			research_poll = host._poll_research_completion_toasts()
	if bool(research_poll.get("states_changed", false)):
		domains |= host.COUNTRY_DIRTY_TECHNOLOGY
	elif state_dirty and host._country_panel != null and host._country_panel.is_panel_open() \
			and String(host._country_panel.current_section()) == "technology" \
			and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		# Progress-only refresh while the archive is open. Never rebuild during
		# an active click — 50x soft-commits were eating double-click enqueue.
		var progress_now_ms := Time.get_ticks_msec()
		if progress_now_ms >= host._next_tech_panel_progress_ms:
			host._next_tech_panel_progress_ms = progress_now_ms + \
				host.RESEARCH_PANEL_PROGRESS_INTERVAL_MSEC
			domains |= host.COUNTRY_DIRTY_TECHNOLOGY
	if (dirty_families & host.NATIVE_DIRTY_COUNTRY_VISUAL_ERA) != 0:
		domains |= host.COUNTRY_DIRTY_POLITICS
	if domains == 0:
		domains = host.COUNTRY_DIRTY_ECONOMY
	host._mark_country_panel_dirty(domains, "country_committed")
	if bool(research_poll.get("completed", false)):
		host._refresh_player_discovery_context()


## economy_chapter 非空时直接落到经济卷宗的指定章节（总览 / 阶层民生），
## 顶栏纸签点击走这条路；其它调用方保持原来的「记住上次章节」行为。


static func toggle_selected_cell_construction(host) -> bool:
	if host == null or host._right_panel == null or not host._right_panel.visible \
			or host._selected_cell == null:
		return false
	if host._country_panel != null and host._country_panel.is_panel_open():
		return false
	if host._pause_menu != null and host._pause_menu.visible:
		return false
	if host._colonization_panel != null and host._colonization_panel.visible:
		return false
	if host._gm_console != null and host._gm_console.is_panel_open():
		return false
	if host.is_peace_window_open() or host.is_era_reward_modal_open() \
			or host.is_family_founding_modal_open() or host.is_narrative_event_modal_open() \
			or host.is_era_panel_open() or host.is_era_ceremony_playing():
		return false
	if host._right_panel.toggle_building_workspace():
		host.call_deferred("_layout_right_panel")
		return true
	var action: Dictionary = host._right_panel._model.get("construction_action", {})
	if bool(action.get("player_owned", false)) and not bool(action.get("regime_allowed", false)):
		host.show_transient_message("当前体制下，民用建筑由民间投资建造。")
		return true
	return false


static func _on_construction_requested(host, request: Dictionary) -> void:
	if host._selected_cell == null or host._player_controller == null or host._right_panel == null:
		push_warning("[construction] click dropped: selected_cell=%s controller=%s right_panel=%s" % [
			str(host._selected_cell != null), str(host._player_controller != null),
			str(host._right_panel != null)])
		return
	if int(request.get("cell_idx", host._selected_cell.index)) != int(host._selected_cell.index):
		return
	var cell := int(host._selected_cell.index)
	var id := StringName(request.get("building_id", &""))
	var count: int = request.get("count", 1)
	var command := &"construction.build"
	var args := {"cell_idx": cell, "building_id": id}
	if request.has("military_index"):
		if request.get("op", "") == "state.demolish":
			command = &"military.state.demolish"
			args = {"cell": cell, "building": int(request.military_index), "count": count}
		else:
			command = &"military.state.build"
			args = {"cell": cell, "building": int(request.military_index), "count": count}
	elif request.get("op", "") == "construction.demolish":
		command = &"construction.demolish"
		args["owner_signature"] = request.get("owner_signature", -1)
		args["count"] = count
	else:
		args["count"] = count
		args["ownership_policy"] = &"treasury_sponsored_private"
	var result: Dictionary = host._player_controller.request_command(command, args)
	if result.get("ok", false) and command not in [&"construction.demolish", &"military.state.demolish"] and host._right_panel._construction_workspace != null:
		host._right_panel._construction_workspace.record_order(int(result.get("sequence", 0)), cell, String(id), count)
	host._right_panel.set_construction_feedback(
		String(result.get("message", result.get("reason", "暂时无法建造。"))),
		bool(result.get("ok", false)), String(request.get("building_id", "")))
