extends RefCounted

## `AdminDistrictsWorkspace` 的纯视图渲染协作者：
## 负责顶栏 4 张全国 KPI 卡、左栏区划纸片卡池差量修补、右栏选中行政区/独立散地详情渲染与规划预览文案，
## 仅更新 `.tscn` 既有控件属性，控件由场景提供。

const Cards = preload("res://scripts/ui/components/admin_districts_cards.gd")
const InlineControls = preload("res://scripts/ui/components/admin_districts_inline_controls.gd")
const WATER_LABELS := ["仅陆运", "内河航运", "近海航运", "远洋航运"]
const UNCOVERED_ID := -100


static func compute_signature(ws, districts: Array, uncovered_count: int) -> String:
	var dossier: Dictionary = ws._dossier
	var parts := PackedStringArray([
		str(ws._selected_id), str(int(ws._docked)), str(int(ws._planning_active)),
		str(ws._planning_moving_id), str(ws._active_coarse_tax_kind),
		str(int(ws._expand_all_resources)), str(int(ws._expand_all_industries)),
		str(ws._pending_added_count), str(ws._pending_tax_by_did.hash()),
		str(ws._pending_name_by_did.hash()), str(ws._pending_removed_ids.hash()),
		str(ws._pending_moved_by_did.hash()),
		str(int(dossier.get("district_limit", 0))),
		str(int(dossier.get("district_radius_cost", 0))),
		str(int(dossier.get("total_owned_land_cells", 0))),
		str(uncovered_count), str(dossier.get("family_count", -1)), str(dossier.get("market_scope", -1)),
		str(int(round(float(dossier.get("total_collected_daily", 0.0)) * 10.0))),
	])
	for raw in districts:
		var d: Dictionary = raw
		parts.append(str(d.get("family_summary", {}).hash()))
		for branch in d.get("families", []):
			parts.append(str([branch.family_handle, branch.cell, branch.prestige, branch.district_branches, branch.dominant_sector]))
		var ts: Dictionary = d.get("tax_summary", {})
		var sh_sig := _market_balance_sig(d.get("top_shortages", []))
		var su_sig := _market_balance_sig(d.get("top_surpluses", []))
		parts.append("%d:%s:%d:%d:%d:%d:%d:%d:%s:%s" % [
			int(d.get("district_id", 0)),
			String(d.get("name", "")),
			int(d.get("cell_count", 0)),
			int(round(float(d.get("population", 0.0)))),
			int(round(float(d.get("daily_income", 0.0)) * 10.0)),
			int(round(float(d.get("daily_tax", 0.0)) * 10.0)),
			int(bool(d.get("has_custom_tax", false))),
			int(ts.get("override_count", 0)) + int(ts.get("custom_default_count", 0)) * 100,
			sh_sig,
			su_sig,
		])
	return "|".join(parts)


static func _market_balance_sig(items: Array) -> String:
	var out := PackedStringArray()
	for raw in items:
		var it: Dictionary = raw
		out.append("%s=%d" % [String(it.get("id", "")), int(round(float(it.get("score", 0.0)) * 10.0))])
	return ",".join(out)


static func render_planning_preview(ws, info: Dictionary) -> void:
	if ws._planning_moving_id < 0:
		# 手动划界:提示文案放在这里,逐格预览与确认在地图下方的确认条里。
		var target_entry: Dictionary = ws._find_district(ws._dossier.get("districts", []), -ws._planning_moving_id)
		if ws._plan_title != null:
			ws._plan_title.text = "地图调整边界：%s" % String(target_entry.get("name", "本行政区"))
		ws._plan_preview_title.text = "在地图上点击与该区相邻的己方地块划入；点击已锁定的地块可解除。"
		ws._plan_preview_meta.text = "须在治理范围内 · 治所不可划走 · 每划入或解除一格收一次行政支出 · 在确认条里确认后次日生效"
		ws._plan_preview_meta.theme_type_variation = &"PKDossierCaption"
		ws._plan_preview_meta.visible = true
		return
	var is_move: bool = ws._planning_moving_id > 0
	var moving_entry: Dictionary = ws._find_district(ws._dossier.get("districts", []), ws._planning_moving_id) if is_move else {}
	var moving_name := String(moving_entry.get("name", "本行政区"))
	if ws._plan_title != null:
		ws._plan_title.text = ("地图迁治：%s" % moving_name) if is_move else "地图规划新治所"
	if info.is_empty():
		ws._plan_preview_title.text = (
			"移动鼠标至己方陆地格预览迁治后辖区变化，单击锁定选址并在地图下方确认迁治。"
			if is_move else "移动鼠标至地图上己方陆地格预览辐射范围，单击锁定选址并在地图下方确认设立。")
		ws._plan_preview_meta.visible = false
		return
	var valid := bool(info.get("valid", false))
	var locked := bool(info.get("locked", false))
	var cell_name := String(info.get("name", "己方领土"))
	if valid:
		var covered := int(info.get("covered_count", 0))
		var newly := int(info.get("newly_covered_count", 0))
		var reassigned := int(info.get("reassigned_count", 0))
		var abandoned := int(info.get("abandoned_count", 0))
		var pop := float(info.get("covered_population", 0.0))
		var action_verb := ("已锁定迁治" if locked else "迁治预览") if is_move \
			else ("已锁定选址" if locked else "选址预览")
		ws._plan_preview_title.text = "%s：%s · 预计管辖 %d 格" % [action_verb, cell_name, covered]
		var parts := PackedStringArray(["新归区散地 %d 格" % newly])
		if reassigned > 0:
			parts.append("改划邻区 %d 格" % reassigned)
		if abandoned > 0:
			parts.append("迁出退回散地 %d 格" % abandoned)
		parts.append("覆盖人口 %s" % UITokens.format_compact_number_cn(pop))
		var res_hint := String(info.get("resource_hint", ""))
		if not res_hint.is_empty():
			parts.append(res_hint)
		parts.append("请在地图下方确认" if locked else "单击锁定选址")
		ws._plan_preview_meta.text = " · ".join(parts)
		ws._plan_preview_meta.theme_type_variation = &"PKDossierCaption"
		ws._plan_preview_meta.visible = true
	else:
		ws._plan_preview_title.text = "%s — 无法在此%s" % [cell_name, "迁治" if is_move else "设立治所"]
		ws._plan_preview_meta.text = String(info.get("reason", "请选择己方陆地地块"))
		ws._plan_preview_meta.theme_type_variation = &"PKDangerText"
		ws._plan_preview_meta.visible = true
	if ws._planning_wrapper.visible:
		ws._planning_wrapper.custom_minimum_size.y = ws._planning_banner.get_combined_minimum_size().y


static func render_top_kpis(ws) -> void:
	var dossier: Dictionary = ws._dossier
	var count := int(dossier.get("district_count", 0))
	var limit := int(dossier.get("district_limit", 1))
	var radius := int(dossier.get("district_radius_cost", 45))
	var water_cap := clampi(int(dossier.get("water_capability", 0)), 0, WATER_LABELS.size() - 1)
	var covered := int(dossier.get("covered_cell_count", 0))
	var total := int(dossier.get("total_owned_land_cells", 0))
	var uncovered := int(dossier.get("uncovered_cell_count", 0))
	var cov_ratio := float(dossier.get("coverage_ratio", 0.0))
	var custom_cnt := int(dossier.get("custom_tax_district_count", 0))
	var daily_tax := float(dossier.get("total_collected_daily", 0.0))

	ws._top_kpi_count.set_metric({
		"id": "dist_count", "title": "已设行政区", "icon": &"metric.territory",
		"kind": "text", "text": "%d / %d" % [count, limit],
		"caption": "剩余 %d 个名额" % maxi(0, limit - count) if count < limit else "名额已满 · 随时代提升",
	})
	ws._top_kpi_radius.set_metric({
		"id": "dist_radius", "title": "辐射半径", "icon": &"metric.trade",
		"kind": "text", "text": "%.1f 格" % (float(radius) / 10.0),
		"caption": "平原折算 · %s" % WATER_LABELS[water_cap],
	})
	ws._top_kpi_coverage.set_metric({
		"id": "dist_cov", "title": "领土归区率", "icon": &"summary.overview",
		"kind": "text", "text": "%d%%" % int(round(cov_ratio * 100.0)),
		"caption": "归区 %d / %d 格 · 散地 %d" % [covered, total, uncovered],
		"tone": "warn" if uncovered > 0 else "",
	})
	ws._top_kpi_tax.set_metric({
		"id": "dist_tax", "title": "全国日税", "icon": &"tax.section",
		"kind": "money", "value": daily_tax, "decimals": 1,
		"caption": "%d 区启用特化税" % custom_cnt if custom_cnt > 0 else "全境统一默认税率",
	})


static func render_district_list(ws, districts: Array, uncovered: Dictionary) -> void:
	ws._list_count.text = ("+%d 待生效" % ws._pending_added_count) if ws._pending_added_count > 0 else ""
	var wanted_order: Array[int] = []
	for raw in districts:
		wanted_order.append(int((raw as Dictionary).get("district_id", 0)))
	var unc_count := int(uncovered.get("cell_count", 0))
	if unc_count > 0:
		wanted_order.append(UNCOVERED_ID)

	if wanted_order != ws._list_order:
		for old_id in ws._list_cards_by_id.keys():
			if not wanted_order.has(int(old_id)):
				var dead: Control = ws._list_cards_by_id[old_id]
				ws._district_list.remove_child(dead)
				dead.queue_free()
				ws._list_cards_by_id.erase(old_id)
		for idx in range(wanted_order.size()):
			var id_val := wanted_order[idx]
			if not ws._list_cards_by_id.has(id_val):
				var card: Button = ws._create_list_card(id_val)
				ws._district_list.add_child(card)
				ws._list_cards_by_id[id_val] = card
			ws._district_list.move_child(ws._list_cards_by_id[id_val], idx)
		ws._list_order = wanted_order

	for raw in districts:
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		var card: Button = ws._list_cards_by_id.get(did, null)
		if card == null:
			continue
		var is_cap := bool(d.get("is_capital", false))
		var has_custom: bool = bool(d.get("has_custom_tax", false)) or ws._pending_tax_by_did.has(did)
		var disp_name: String = ws._effective_district_name(d)
		var tag_parts := PackedStringArray()
		if is_cap:
			tag_parts.append("首都")
		if ws._pending_removed_ids.has(did):
			tag_parts.append("待撤销")
		elif ws._pending_moved_by_did.has(did):
			tag_parts.append("待迁治")
		elif has_custom:
			tag_parts.append("特化税")
		var swatch: Color = d.get("color", UITokens.ACCENT)
		var quota: Dictionary = d.get("family_summary", {})
		if not quota.is_empty():
			tag_parts.append("家族 %d/%d" % [quota.family_count, quota.family_limit])
			if int(quota.family_reserved) > 0:
				tag_parts.append("待立 %d" % quota.family_reserved)
		var sub := "%d 格 · %s 人 · 日税 %s" % [
			int(d.get("cell_count", 0)),
			UITokens.format_compact_number_cn(float(d.get("population", 0.0))),
			UITokens.format_compact_number_cn(float(d.get("daily_tax", 0.0)), 1),
		]
		Cards.patch_list_card(card, disp_name, " · ".join(tag_parts), sub, swatch,
			&"action.pin" if is_cap else (&"tax.section" if has_custom else &"metric.territory"),
			did == ws._selected_id)

	if unc_count > 0:
		var ucard: Button = ws._list_cards_by_id.get(UNCOVERED_ID, null)
		if ucard != null:
			var sub := "%d 格 · %s 人 · 不可立族" % [
				unc_count,
				UITokens.format_compact_number_cn(float(uncovered.get("population", 0.0))),
			]
			Cards.patch_list_card(ucard, "独立散地", "未归区", sub, UITokens.ARCHIVE_INK_MUTED,
				&"summary.overview", ws._selected_id == UNCOVERED_ID)


static func render_selected_detail(ws, districts: Array, uncovered: Dictionary) -> void:
	ws._district_families.visible = false
	if ws._selected_id == UNCOVERED_ID:
		render_uncovered_detail(ws, uncovered)
		return
	var entry: Dictionary = ws._find_district(districts, ws._selected_id)
	if entry.is_empty():
		return

	var did := int(entry.get("district_id", 0))
	var is_cap := bool(entry.get("is_capital", false))
	preload("res://scripts/ui/components/admin_districts_decrees_card.gd").sync(
		ws, entry, bool(ws._dossier.get("can_district_decrees", false)))
	var pend_taxes: Dictionary = ws._pending_tax_by_did.get(did, {})
	var has_custom := bool(entry.get("has_custom_tax", false)) or not pend_taxes.is_empty()
	var swatch: Color = entry.get("color", UITokens.ACCENT)
	var tax_summary: Dictionary = entry.get("tax_summary", {})
	var ov_count := int(tax_summary.get("override_count", 0))
	var cdef_count := int(tax_summary.get("custom_default_count", 0))

	ws._detail_swatch.color = swatch
	ws._detail_icon.set_semantic(&"action.pin" if is_cap else &"metric.territory", swatch)
	ws._detail_title.text = ws._effective_district_name(entry)
	_render_families(ws._district_families, entry, int(ws._dossier.get("family_count", -1)))
	ws._btn_rename.visible = true
	ws._detail_tag.text = "首都直辖" if is_cap else ("特化税区" if has_custom else "常规行政区")
	var pend_note := ""
	if ws._pending_removed_ids.has(did):
		pend_note = " · 待次日撤销"
	elif ws._pending_moved_by_did.has(did):
		pend_note = " · 待次日迁治至 #%d" % int(ws._pending_moved_by_did[did])
	ws._detail_meta.text = "治所：%s · 辖 %d 格（全国 %d%% · %d 处聚落）%s" % [
		String(entry.get("center_name", "")),
		int(entry.get("cell_count", 0)),
		int(round(float(entry.get("coverage_share", 0.0)) * 100.0)),
		int(entry.get("settled_count", 0)),
		pend_note,
	]

	ws._btn_edit_tax.visible = true
	ws._btn_economy_dossier.visible = true
	ws._btn_locate.visible = int(entry.get("center_cell", -1)) >= 0
	ws._btn_relocate.visible = not is_cap
	if ws._btn_uncovered_plan_new != null:
		ws._btn_uncovered_plan_new.visible = false
	ws._btn_highlight.visible = not (entry.get("cells", PackedInt32Array()) as PackedInt32Array).is_empty()
	ws._btn_remove.visible = not is_cap
	ws._sync_remove_button()
	ws._sync_relocate_button()
	ws._tax_card.visible = true
	ws._district_kpi_band.visible = true
	ws._kpi_jobs.visible = true
	ws._kpi_biz.visible = true
	ws._sync_highlight_button()

	var pop := float(entry.get("population", 0.0))
	var daily_inc := float(entry.get("daily_income", 0.0))
	var daily_tax := float(entry.get("daily_tax", 0.0))
	var daily_sub := float(entry.get("daily_subsidy", 0.0))
	var sat := float(entry.get("satisfaction", 0.0))
	var filled := float(entry.get("jobs_filled", 0.0))
	var req := float(entry.get("jobs_required", 0.0))
	var bcnt := float(entry.get("building_count", 0.0))
	var inact := float(entry.get("inactive_buildings", 0.0))
	var profit := float(entry.get("daily_profit", 0.0))

	ws._kpi_pop.set_metric({
		"id": "pop", "title": "区划人口", "icon": &"family.workspace.people",
		"kind": "count", "value": pop,
		"caption": "%d 处聚落 · %d 格荒野" % [
			int(entry.get("settled_count", 0)), int(entry.get("unsettled_count", 0))],
	})
	ws._kpi_gdp.set_metric({
		"id": "gdp", "title": "估算年 GDP", "icon": &"metric.treasury",
		"kind": "money", "value": float(entry.get("annual_gdp", 0.0)), "decimals": 0,
		"caption": "占全国 %d%% · 人均 %.2f" % [
			int(round(float(entry.get("income_share", 0.0)) * 100.0)),
			float(entry.get("per_capita_income", 0.0))],
	})
	ws._kpi_sat.set_metric({
		"id": "sat", "title": "民众满意度", "icon": &"population.heart",
		"kind": "text", "text": "%d%%" % int(round(sat * 100.0)),
		"caption": "生存满足 %d%%" % int(round(float(entry.get("survival", 0.0)) * 100.0)),
		"tone": "risk" if sat < 0.45 else ("warn" if sat < 0.65 else ""),
	})
	var sub_note := (" · 补贴 %.1f" % daily_sub) if daily_sub > 0.05 else ""
	ws._kpi_tax.set_metric({
		"id": "district_tax", "title": "本区日税收", "icon": &"tax.section",
		"kind": "money", "value": daily_tax, "decimals": 1,
		"caption": "占全国 %d%%%s · 产值日 %s" % [
			int(round(float(entry.get("tax_share", 0.0)) * 100.0)),
			sub_note, UITokens.format_compact_number_cn(daily_inc, 1)],
	})
	var fill_pct := int(round((filled / maxf(1.0, req)) * 100.0)) if req > 0.0 else 100
	ws._kpi_jobs.set_metric({
		"id": "jobs", "title": "岗位填充", "icon": &"population.profession.worker",
		"kind": "text", "text": "%d%%" % fill_pct,
		"caption": "在岗 %s / %s · 失业 %s" % [
			UITokens.format_compact_number_cn(filled),
			UITokens.format_compact_number_cn(req),
			UITokens.format_compact_number_cn(float(entry.get("unemployed", 0.0))),
		],
	})
	var avg_profit := profit / bcnt if bcnt > 0.0 else 0.0
	ws._kpi_biz.set_metric({
		"id": "biz", "title": "企业座均日利润", "icon": &"economy.building.factory",
		"kind": "money", "value": avg_profit, "decimals": 2,
		"caption": "总日利润 %.1f · 运营 %d / %d 座" % [profit, int(round(bcnt - inact)), int(round(bcnt))],
		"tone": "risk" if profit < 0.0 else ("warn" if inact > 0.0 else ""),
	})

	ws._tax_state_hint.text = (
		"点击税种直接粗调（已改默认 %d · 细项覆写 %d）" % [cdef_count, ov_count]
		if has_custom else "沿用全国基准 · 点击下方任一税种即可就地粗调")
	ws._btn_reset_tax.visible = has_custom
	ws._sync_reset_tax_button()
	var kinds: Array = tax_summary.get("kinds", [])
	Cards.patch_tax_slots(ws._tax_slots, kinds, ws._active_coarse_tax_kind, pend_taxes)
	if ws._active_coarse_tax_kind >= 0 and ws._active_coarse_tax_kind < kinds.size():
		var pend_bp := int(pend_taxes.get(ws._active_coarse_tax_kind, -999999))
		InlineControls.sync_coarse_tax_drawer(ws._coarse_tax_drawer, kinds[ws._active_coarse_tax_kind], pend_bp)
	else:
		ws._coarse_tax_drawer.visible = false

	var has_res := Cards.render_resources(ws._resource_card, ws._resource_count, ws._btn_toggle_resources,
		ws._resource_list, ws._resource_row_pool, entry.get("resources", []),
		entry.get("all_resources", []), int(entry.get("total_resource_count", 0)),
		float(entry.get("max_resource_score", 1.0)), ws._expand_all_resources)
	var has_ind := Cards.render_industries(ws._industry_card, ws._sector_bar, ws._btn_toggle_industries,
		ws._market_balance_box, ws._industry_list, ws._industry_row_pool, ws._market_row_pools, entry,
		ws._expand_all_industries)
	ws._res_ind_split.visible = has_res or has_ind
	Cards.render_members(ws._roster_card, ws._roster_summary, ws._member_list, ws._member_row_pool,
		entry.get("members", []), int(entry.get("settled_count", 0)), int(entry.get("unsettled_count", 0)),
		did,
		func(d_id: int, cell: int) -> void: ws.open_district_economy_requested.emit(d_id, cell, "overview"),
		func(cell: int) -> void: ws.locate_cell_requested.emit(cell))


static func render_uncovered_detail(ws, uncovered: Dictionary) -> void:
	var cnt := int(uncovered.get("cell_count", 0))
	var settled := int(uncovered.get("settled_count", 0))
	ws._detail_swatch.color = UITokens.ARCHIVE_INK_MUTED
	ws._detail_icon.set_semantic(&"summary.overview", UITokens.ARCHIVE_INK_MUTED)
	ws._detail_title.text = "独立散地"
	ws._btn_rename.visible = false
	ws._rename_row.visible = false
	var market := "市场范围待确认"
	match uncovered.get("market_scope", -1):
		WorldDifficulty.MarketScope.NATIONAL: market = "全国共同市场"
		WorldDifficulty.MarketScope.ADMIN_DISTRICT: market = "单格本地市场"
	ws._detail_tag.text = market
	ws._detail_meta.text = "共 %d 格不在任何治所辐射内（含 %d 处聚落），沿用全国税率，不能新立族。已有家族仍可迁入。" % [cnt, settled]
	ws._btn_edit_tax.visible = false
	ws._btn_economy_dossier.visible = false
	ws._btn_locate.visible = false
	ws._btn_relocate.visible = false
	if ws._btn_uncovered_plan_new != null:
		ws._btn_uncovered_plan_new.visible = cnt > 0
	ws._btn_highlight.visible = cnt > 0
	ws._btn_remove.visible = false
	ws._tax_card.visible = false
	ws._industry_card.visible = false
	ws._district_kpi_band.visible = cnt > 0
	if cnt > 0:
		ws._kpi_pop.set_metric({
			"id": "upop", "title": "散地人口", "icon": &"family.workspace.people",
			"kind": "count", "value": float(uncovered.get("population", 0.0)),
			"caption": "%d 处定居点" % settled,
		})
		ws._kpi_gdp.set_metric({
			"id": "ugdp", "title": "估算年 GDP", "icon": &"metric.treasury",
			"kind": "money", "value": float(uncovered.get("annual_gdp", 0.0)), "decimals": 0,
			"caption": "日产 %s" % UITokens.format_compact_number_cn(float(uncovered.get("daily_income", 0.0)), 1),
		})
		var usat := float(uncovered.get("satisfaction", 0.0))
		ws._kpi_sat.set_metric({
			"id": "usat", "title": "民众满意度", "icon": &"population.heart",
			"kind": "text", "text": "%d%%" % int(round(usat * 100.0)),
			"caption": market,
		})
		ws._kpi_tax.set_metric({
			"id": "utax", "title": "散地日税收", "icon": &"tax.section",
			"kind": "money", "value": float(uncovered.get("daily_tax", 0.0)), "decimals": 1,
			"caption": "沿用全国默认税率",
		})
		ws._kpi_jobs.visible = false
		ws._kpi_biz.visible = false
	ws._sync_highlight_button()
	var has_res := Cards.render_resources(ws._resource_card, ws._resource_count, ws._btn_toggle_resources,
		ws._resource_list, ws._resource_row_pool, uncovered.get("resources", []),
		uncovered.get("all_resources", []), int(uncovered.get("total_resource_count", 0)),
		float(uncovered.get("max_resource_score", 1.0)), ws._expand_all_resources)
	ws._res_ind_split.visible = has_res
	Cards.render_members(ws._roster_card, ws._roster_summary, ws._member_list, ws._member_row_pool,
		uncovered.get("members", []), settled, maxi(0, cnt - settled), -1,
		func(d_id: int, cell: int) -> void: ws.open_district_economy_requested.emit(d_id, cell, "overview"),
		func(cell: int) -> void: ws.locate_cell_requested.emit(cell))


static func _render_families(label: RichTextLabel, entry: Dictionary, total: int) -> void:
	label.clear()
	var q: Dictionary = entry.get("family_summary", {})
	label.visible = not q.is_empty()
	if q.is_empty():
		return
	var note := "剩余 %d 个名额" % int(q.family_remaining)
	if q.family_founding_reason == "district_full":
		note = "暂停新立族，已有家族仍可迁入"
	elif int(q.family_reserved) > 0:
		note += " · 待立族 %d" % int(q.family_reserved)
	label.add_text("本区家族 %d/%d    全国 %d 家    %s" % [q.family_count, q.family_limit, total, note])
	for row in entry.get("families", []):
		var sector := int(row.dominant_sector)
		var industry := "多业" if sector < 0 or sector >= EconomyDossierViewModel.SECTORS.size() else String(EconomyDossierViewModel.SECTORS[sector].name)
		label.newline()
		label.push_meta({"family":row.family_handle, "cell":row.cell})
		label.add_text(String(row.name))
		label.pop()
		label.add_text("    %s    威望 %d    %d 个分支" % [industry, row.prestige, row.district_branches])
