extends RefCounted

const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")

## Coordinates economy chapters and their budget controls.


static func _refresh_tabs(owner: EconomyWorkspace) -> void:
	var treasury: Dictionary = owner._model.get("treasury", {})
	var signature_parts: Array[String] = []
	var tabs: Array = []
	for page in EconomyWorkspace.TOP_PAGE_IDS:
		if owner._embedded and page == "trade":
			continue
		var definition: Dictionary = EconomyWorkspace.PAGE_DEFINITIONS[page]
		var tooltip := String(definition.label)
		if page == "trade":
			tooltip = "贸易"
			signature_parts.append("trade")
		elif page == "treasury":
			var good_count := int(treasury.get("nonzero_good_count", 0))
			tooltip = "国库 · %d 种物资" % good_count
			signature_parts.append("%s:%d" % [page, good_count])
		else:
			tooltip = "税制"
			signature_parts.append("tax")
		tabs.append({"id": page, "label": String(definition.label),
			"icon": definition.icon, "tooltip": tooltip})
	var signature := "|".join(signature_parts)
	if signature == owner._tab_signature and owner._tabs.get_child_count() > 0:
		owner._tabs.select_tab(owner._top_page_for(owner._page))
		return
	owner._tab_signature = signature
	owner._tabs.set_tabs(tabs, owner._top_page_for(owner._page), true)



static func _refresh_tax_tabs(owner: EconomyWorkspace) -> void:
	if owner._tax_tabs == null:
		return
	var tax_open := owner._is_tax_page(owner._page)
	owner._tax_tabs.visible = tax_open
	if not tax_open:
		return
	var presentation: Dictionary = owner._model.get("tax_presentation", {})
	var signature_parts: Array[String] = []
	var tabs: Array = []
	for page in EconomyWorkspace.TAX_PAGE_IDS:
		if owner._embedded and page == "local_zones":
			continue
		var definition: Dictionary = EconomyWorkspace.PAGE_DEFINITIONS[page]
		if page == "local_zones":
			var dist_snap: Dictionary = owner._model.get("districts", {})
			var drows: Array = dist_snap.get("districts", []) if bool(dist_snap.get("ok", false)) else []
			var custom_count := 0
			for raw in drows:
				if raw is Dictionary and bool((raw as Dictionary).get("has_custom_tax", false)):
					custom_count += 1
			signature_parts.append("local_zones:%d:%d" % [drows.size(), custom_count])
			tabs.append({"id": page,
				"label": "%s (%d)" % [String(definition.label), custom_count] if custom_count > 0 else String(definition.label),
				"icon": definition.icon,
				"tooltip": "已设特化区划税率的行政区（%d / %d 个）" % [custom_count, drows.size()]})
			continue
		var page_pres: Dictionary = presentation.get(page, {})
		var unlocked_count := (page_pres.get("unlocked", []) as Array).size()
		var total := int(page_pres.get("total_count", 0))
		signature_parts.append("%s:%d:%d" % [page, unlocked_count, total])
		tabs.append({"id": page, "label": String(definition.label),
			"icon": definition.icon,
			"tooltip": "%s · 已解锁 %d/%d" % [String(definition.label), unlocked_count, total]})
	var signature := "|".join(signature_parts)
	if signature == owner._state.tax_tab_signature and owner._tax_tabs.get_child_count() > 0:
		owner._tax_tabs.select_tab(owner._page)
		return
	owner._state.tax_tab_signature = signature
	owner._tax_tabs.set_tabs(tabs, owner._page, true)



static func _select_page(owner: EconomyWorkspace, page: String) -> void:
	if page == "tax":
		page = owner._page if owner._is_tax_page(owner._page) else "income"
	if owner._is_tax_page(page):
		owner._last_tax_page = page
	owner._page = page
	owner._apply_summary_visibility()
	if owner._tabs != null:
		owner._tabs.select_tab(owner._top_page_for(page))
	if owner._tax_tabs != null:
		owner._refresh_tax_tabs()
		owner._tax_tabs.visible = owner._is_tax_page(page)
		if owner._tax_tabs.visible:
			owner._tax_tabs.select_tab(page)
	var is_local_zones := page == "local_zones"
	if owner._search != null:
		owner._search.visible = owner._is_tax_page(page)
		owner._overrides_only.visible = owner._is_tax_page(page) and not is_local_zones
	if owner._tax_groups != null:
		owner._tax_groups.sync_toolbar_visibility(owner._is_tax_page(page) and not is_local_zones,
			owner._group_axis_picker, owner._expand_all_button)
	if owner._state.trade_views != null:
		owner._state.trade_views.visible = page == "trade"
		owner._state.trade_prev.visible = page == "trade"
		owner._state.trade_next.visible = page == "trade"
		owner._state.trade_page_label.visible = page == "trade"
	if owner._insights != null:
		owner._insights.visible = page == "treasury" and not owner._compact
	if owner._state.ledger_title != null:
		var definition: Dictionary = EconomyWorkspace.PAGE_DEFINITIONS.get(page, {})
		owner._state.ledger_title.text = String(definition.get("label", "财政"))
		owner._state.ledger_subtitle.text = owner._page_description(page)
		owner._state.ledger_subtitle.visible = not owner._state.ledger_subtitle.text.is_empty()
	sync_district_scope_bar(owner)
	owner._apply_budget_visibility(page)
	owner._refresh_page()
	owner._refresh_treasury_insights()
	owner._refresh_budget()
	owner._animate_cards_in()


static func sync_district_scope_bar(owner: EconomyWorkspace) -> void:
	var bar := owner._state.tax_scope_bar
	if bar == null:
		return
	# 嵌入国民经济卷宗时，顶部统一范围栏已接管全国 / 行政区划切换，隐藏重复的二级范围栏。
	var show_bar := (not owner._embedded) and owner._is_tax_page(owner._page) and owner._page != "local_zones"
	bar.visible = show_bar
	if not show_bar:
		return
	var dist_snap: Dictionary = owner._model.get("districts", {})
	if not bool(dist_snap.get("ok", false)) and owner._player_controller != null \
			and owner._player_controller.has_method("get_country_districts_snapshot"):
		dist_snap = owner._player_controller.get_country_districts_snapshot()
	var districts: Array = dist_snap.get("districts", []) if bool(dist_snap.get("ok", false)) else []
	var settlement_names: Dictionary = {}
	var handle := int(dist_snap.get("country_handle", owner._model.get("country_handle", 0)))
	var eco = owner._model.get("economy_facade", null)
	if eco == null and owner._player_controller != null and "_economy_facade" in owner._player_controller:
		eco = owner._player_controller.get("_economy_facade")
	if eco != null and handle > 0:
		settlement_names = DistrictNaming.collect_settlement_names(eco, handle)
	var name_map := DistrictNaming.resolve_country_map(districts, settlement_names)
	var option := owner._state.tax_scope_option
	var selected_did := owner._state.selected_district_id
	var found_selected := selected_did == 0
	var sig_parts := PackedStringArray(["0"])
	var entries: Array[Dictionary] = []
	for raw in districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		if did <= 0:
			continue
		var is_cap := bool(d.get("is_capital", false))
		var nm := String(name_map.get(did, DistrictNaming.resolve_name(is_cap)))
		var has_custom := bool(d.get("has_custom_tax", false))
		var count := int(d.get("cell_count", 0))
		var tp: Dictionary = d.get("tax_policy", {})
		var ov_count := (tp.get("overrides", []) as Array).size()
		entries.append({
			"did": did, "name": nm, "is_cap": is_cap,
			"has_custom": has_custom, "count": count, "ov_count": ov_count,
		})
		sig_parts.append("%d:%s:%d:%d:%d" % [did, nm, int(has_custom), count, ov_count])
		if did == selected_did:
			found_selected = true
	if not found_selected:
		owner._state.selected_district_id = 0
		selected_did = 0
	var signature := "|".join(sig_parts)
	if option != null and (signature != owner._state.district_scope_signature or option.item_count == 0):
		owner._state.district_scope_signature = signature
		option.clear()
		option.add_item("全国默认税制（基准）", 0)
		for e in entries:
			var tag := "特化" if bool(e.has_custom) else "继承"
			var cap := " [首都]" if bool(e.is_cap) else ""
			option.add_item("%s%s · %d格 (%s)" % [String(e.name), cap, int(e.count), tag], int(e.did))
	if option != null:
		var target_idx := 0
		for i in range(option.item_count):
			if option.get_item_id(i) == selected_did:
				target_idx = i
				break
		if option.selected != target_idx:
			option.select(target_idx)
	var active_entry := {}
	for e in entries:
		if int(e.did) == selected_did:
			active_entry = e
			break
	if owner._state.tax_scope_badge != null:
		if selected_did <= 0:
			owner._state.tax_scope_badge.text = "当前编辑全国默认税制 · 未设特化的行政区将自动继承"
		else:
			var has_custom := bool(active_entry.get("has_custom", false))
			var ov_count := int(active_entry.get("ov_count", 0))
			owner._state.tax_scope_badge.text = (
				"正在特化「%s」（含 %d 项细目覆写 · 未特化项继承全国默认）" % [
					String(active_entry.get("name", "地方辖区")), ov_count]
				if has_custom else
				"正在编辑「%s」· 当前全部沿用全国默认，修改任意税率即启用本区特化" % String(
					active_entry.get("name", "地方辖区")))
	if owner._state.tax_scope_reset != null:
		owner._state.tax_scope_reset.visible = selected_did > 0
		owner._state.tax_scope_reset.disabled = not bool(active_entry.get("has_custom", false))
	if owner._state.tax_scope_inspect != null:
		owner._state.tax_scope_inspect.visible = selected_did > 0


static func set_tax_district_scope(owner: EconomyWorkspace, district_id: int) -> void:
	var target := maxi(0, district_id)
	if owner._state.selected_district_id == target:
		sync_district_scope_bar(owner)
		return
	owner._state.selected_district_id = target
	owner._preview_defaults.clear()
	owner._draft_overrides.clear()
	owner._submitted_tax.clear()
	owner._pending.clear()
	owner._stop_draft_timer()
	for row_value in owner._rows.values():
		if row_value is Dictionary:
			(row_value as Dictionary)["signature"] = ""
	if owner._state.ledger_subtitle != null:
		owner._state.ledger_subtitle.text = owner._page_description(owner._page)
	sync_district_scope_bar(owner)
	owner._refresh_page()


static func focus_district_tax(owner: EconomyWorkspace, district_id: int,
		tax_page: String = "income") -> void:
	var page := tax_page if tax_page in ["income", "consumption", "business"] else "income"
	set_tax_district_scope(owner, district_id)
	owner._select_page(page)


static func reset_selected_district_tax(owner: EconomyWorkspace) -> void:
	var did := owner._state.selected_district_id
	if did <= 0 or owner._player_controller == null:
		return
	var res: Dictionary = owner._player_controller.request_command(
		&"country.admin.district.tax.clear_policy", {"district_id": did})
	if bool(res.get("ok", false)):
		owner._preview_defaults.clear()
		owner._draft_overrides.clear()
		owner._submitted_tax.clear()
		owner._pending.clear()
		owner._set_status("")
	else:
		owner._set_status(String(res.get("message", res.get("reason", "重置区划税率失败"))), true)



static func _top_page_for(owner: EconomyWorkspace, page: String) -> String:
	return "tax" if owner._is_tax_page(page) else page


## 预算卷宗只在「国库」页出现：上半部调份额，下半部仍是国库物资列表。
## 两者共用账本区，不再互斥，所以玩家不必先记住「预算在另一个页签里」。
static func _apply_budget_visibility(owner: EconomyWorkspace, page: String) -> void:
	var show_budget := page == "treasury" and owner._fiscal_page != null
	if owner._state.goods_heading != null:
		owner._state.goods_heading.visible = page == "treasury"
	if owner._fiscal_page != null:
		var was_visible := owner._fiscal_page.visible
		owner._fiscal_page.visible = show_budget
		# 打开：滑入 + 淡入（180ms）。切页是玩家动作而非模拟事件，
		# 不做额外节流；减动效偏好直接跳过。
		if show_budget and not was_visible:
			owner._play_fiscal_entrance()
		if show_budget:
			owner._apply_budget_model()
	# 国库页的物资卡片只占一行，把账本剩余高度全让给预算卷宗；
	# 税制 / 贸易页仍要一整块可滚动的主列表。
	if owner._scroll != null:
		if show_budget:
			owner._scroll.size_flags_vertical = Control.SIZE_FILL
			owner._scroll.custom_minimum_size = Vector2(0.0, 88.0)
		else:
			owner._scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			owner._scroll.custom_minimum_size = Vector2(0.0, 0.0)
	if owner._status_label != null:
		owner._status_label.visible = owner._status_label.text != ""


## 预算卷宗入场：整块滑入淡入。只对页面本身做一次，不逐板块错峰——
## 板块里有可拖控件，错峰期间的可点击区域会和视觉位置错开。
static func _play_fiscal_entrance(owner: EconomyWorkspace) -> void:
	if owner._fiscal_page == null or UIAnimation.reduced_motion():
		return
	UIAnimation.fade_slide_in(owner._fiscal_page, Vector2(22.0, 0.0), 0.18)



static func _apply_budget_model(owner: EconomyWorkspace) -> void:
	if owner._fiscal_page == null:
		return
	owner._fiscal_page.set_compact(owner._compact)
	# 分区只在首次进入时构建；之后切回沿用同一批节点，只刷新读数，
	# 这样滑条不会因为来回切页签被销毁重建。
	owner._fiscal_page.set_model(owner._model, false)


## 测试入口：财政页（未实例化时为 null）。
static func fiscal_page(owner: EconomyWorkspace) -> Control:
	return owner._fiscal_page



static func _is_tax_page(owner: EconomyWorkspace, page: String) -> bool:
	return EconomyWorkspace.TAX_PAGE_IDS.has(page)



static func _page_description(owner: EconomyWorkspace, page: String) -> String:
	if page == "treasury":
		return "预算调配 · 国库物资"
	if page == "local_zones":
		return "汇总各行政区划税制状态，一键切入单区精细调税"
	if owner._is_tax_page(page):
		if owner._state.selected_district_id > 0:
			return "行政区划精细调税 · 支持改写本区默认税率及逐项覆写"
		return "全国默认税制 · 支持按职业、物资、建筑设定覆写或切换至指定行政区调税"
	return ""
