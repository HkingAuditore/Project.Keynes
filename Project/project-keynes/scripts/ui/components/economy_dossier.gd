extends VBoxContainer
class_name EconomyDossier

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")

## 国民经济卷宗：国家事务外壳里的一页。章节索引 + 范围选择 + KPI 条 + 章节视口。
## 每日刷新只把新数据推给当前可见章节；章节节点、滚动位置和选中项在刷新间保留。
## 税收与国库章复用 EconomyWorkspace，外壳负责一级导航。

signal locate_cell_requested(cell: int)
signal target_cells_requested(cells: PackedInt32Array)
signal open_district_tax_requested(district_id: int)
signal inspect_district_requested(district_id: int)
signal district_hover_focus_changed(district_id: int)
signal chapter_changed(chapter_id: String)
signal good_chain_requested(good_id: String, context: Dictionary)

const LIVE_REFRESH_INTERVAL_MSEC := 200
const PENDING_RETRY_SECONDS := 0.25
const COMPACT_WIDTH := 760.0
const FILTER_CHAPTERS := {"industry": "sector", "market": "group", "strata": "mode"}
## 页内锚点落位时在区段小标题上方留的空隙。不留会把小标题顶到视口上沿，
## 看起来像被裁掉了半个字。
const SECTION_SCROLL_PAD := 12

var _vm := EconomyDossierViewModel.new()
var _model: Dictionary = {}
var _chapter := "overview"
var _compact := false
var _filters := {"sector": -1, "group": "", "mode": "group"}
var _scroll_by_chapter: Dictionary = {}
var _viewport_was_visible := false
## 合并篇章后的页内锚点（如「利润」卡点落在产业章的「投资风向」一段）。
## 等布局稳定后再滚，避免拿旧高度算出来的偏移。
var _pending_section := ""
var _scope_signature := ""
var _last_refresh_ms := -LIVE_REFRESH_INTERVAL_MSEC
var _refresh_pending := false
var _pages: Dictionary = {}
var _chips: Array[Button] = []
var _player_controller = null
var _tax_reset_armed_did := -1

@onready var _top_bar: BoxContainer = $TopBar
@onready var _chapter_nav: DossierChapterNav = %ChapterNav
@onready var _scope_box: HFlowContainer = %ScopeBox
@onready var _scope_caption: Label = %ScopeCaption
@onready var _scope_option: OptionButton = %ScopeOption
@onready var _scope_tax_badge: Label = %ScopeTaxBadge
@onready var _scope_tax_reset: Button = %ScopeTaxReset
@onready var _scope_reset: Button = %ScopeReset
@onready var _scope_back_politics: Button = %ScopeBackPolitics
@onready var _kpi_row: GridContainer = %KpiRow
@onready var _kpi_strip: PanelContainer = %KpiStrip
@onready var _gdp_band: DossierGdpBand = %GdpCanvas
@onready var _gdp_band_panel: PanelContainer = %GdpBand
@onready var _filter_bar: HBoxContainer = %FilterBar
@onready var _filter_label: Label = %FilterLabel
@onready var _status_label: Label = %StatusLabel
@onready var _viewport: ScrollContainer = %PageViewport
@onready var _page_stack: MarginContainer = %PageStack
@onready var _finance_host: MarginContainer = %FinanceHost
@onready var _workspace: Control = %EconomyWorkspace
@onready var _refresh_timer: Timer = %RefreshTimer


func _ready() -> void:
	for page in _page_stack.get_children():
		var chapter_id := String(page.get("chapter_id"))
		if chapter_id.is_empty():
			continue
		_pages[chapter_id] = page
		page.visible = false
		if page.has_signal("navigate_requested"):
			page.navigate_requested.connect(_on_page_navigate)
		if page.has_signal("scope_requested"):
			page.scope_requested.connect(set_scope)
		if page.has_signal("district_scope_requested"):
			page.district_scope_requested.connect(set_district_scope)
		if page.has_signal("open_district_tax_requested"):
			page.open_district_tax_requested.connect(func(did: int) -> void:
				open_district_tax_editor(did))
		if page.has_signal("locate_requested"):
			page.locate_requested.connect(_on_locate_requested)
		if page.has_signal("target_cells_requested"):
			page.target_cells_requested.connect(func(cells: PackedInt32Array) -> void:
				target_cells_requested.emit(cells))
		if page.has_signal("district_hover_focus_changed"):
			page.district_hover_focus_changed.connect(func(did: int) -> void:
				district_hover_focus_changed.emit(did))
		if page.has_signal("good_chain_requested"):
			page.good_chain_requested.connect(func(gid: String, ctx: Dictionary) -> void:
				good_chain_requested.emit(gid, ctx))
		if _player_controller != null and page.has_method("set_player_controller"):
			page.set_player_controller(_player_controller)
	for chip in %FilterChips.get_children():
		if chip is Button:
			var button := chip as Button
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_on_chip_pressed.bind(_chips.size()))
			_chips.append(button)
	_chapter_nav.set_chapters(EconomyDossierViewModel.CHAPTERS, _chapter)
	_chapter_nav.chapter_selected.connect(select_chapter)
	_scope_option.item_selected.connect(_on_scope_selected)
	_scope_reset.pressed.connect(set_scope.bind(-1))
	if _scope_tax_reset != null:
		_scope_tax_reset.pressed.connect(_on_scope_tax_reset_pressed)
	if _scope_back_politics != null:
		_scope_back_politics.pressed.connect(func() -> void:
			var did := int(_workspace.selected_district_id()) \
				if (_chapter == "tax" and _workspace != null and _workspace.has_method("selected_district_id")) \
				else _vm.scope_district
			if did > 0:
				inspect_district_requested.emit(did))
		UIAnimation.bind_tactile_button(_scope_back_politics)
	_refresh_timer.timeout.connect(_flush_pending_refresh)
	if _workspace.has_method("set_embedded"):
		_workspace.set_embedded(true)
	if _workspace.has_signal("open_district_tax_requested"):
		_workspace.open_district_tax_requested.connect(func(did: int) -> void:
			open_district_tax_editor(did))
	if _workspace.has_signal("inspect_district_requested"):
		_workspace.inspect_district_requested.connect(func(did: int) -> void:
			inspect_district_requested.emit(did))
	_apply_chapter_visibility()
	_viewport_was_visible = _viewport.is_visible_in_tree()
	_viewport.visibility_changed.connect(_on_viewport_visibility_changed)
	if TouchUI.is_short_viewport() or ViewportProfileScript.is_portrait(self):
		set_compact(true)
	else:
		_update_layout_mode()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_update_layout_mode()


# ── 外壳 API（CountryPanel 调用） ─────────────────────────────────────────

func set_model(model: Dictionary) -> void:
	_model = model
	if _workspace != null and _workspace.has_method("set_model"):
		_workspace.set_model(model)
	_last_refresh_ms = Time.get_ticks_msec()
	_refresh_now()


func refresh_model(model: Dictionary) -> void:
	_model = model
	if _is_finance_chapter(_chapter) and _workspace != null and _workspace.has_method("refresh_model"):
		_workspace.refresh_model(model)
	var became_available := not _vm.available() and bool(model.get("available", false))
	var now := Time.get_ticks_msec()
	if not became_available and now - _last_refresh_ms < LIVE_REFRESH_INTERVAL_MSEC:
		if not _refresh_pending:
			_refresh_pending = true
			_refresh_timer.start(float(LIVE_REFRESH_INTERVAL_MSEC - (now - _last_refresh_ms)) / 1000.0)
		return
	_last_refresh_ms = now
	_refresh_now()


func set_compact(compact: bool) -> void:
	# 触摸档（手机横屏逻辑 1942×873）恒走紧凑版：章节签与 KPI 条要给 44dp 让位。
	compact = compact or TouchUI.is_short_viewport()
	_compact = compact
	if _workspace != null and _workspace.has_method("set_compact"):
		_workspace.set_compact(compact)
	_update_layout_mode()


func set_player_controller(controller) -> void:
	_player_controller = controller
	if _workspace != null and _workspace.has_method("set_player_controller"):
		_workspace.set_player_controller(controller)
	for page in _pages.values():
		if page != null and page.has_method("set_player_controller"):
			page.set_player_controller(controller)


func economy_workspace() -> Control:
	return _workspace if _workspace != null else get_node_or_null("FinanceHost/EconomyWorkspace") as Control


func current_chapter() -> String:
	return _chapter


func focused_district_id() -> int:
	if _chapter == "tax" and _workspace != null and _workspace.has_method("selected_district_id"):
		var tax_did := int(_workspace.selected_district_id())
		if tax_did > 0:
			return tax_did
	if _vm.scope_district > 0:
		return _vm.scope_district
	if _chapter == "cities":
		var cities_page = _pages.get("cities", null)
		if cities_page != null and cities_page.has_method("expanded_district_id"):
			return int(cities_page.expanded_district_id())
	return 0


func scope_cell() -> int:
	return _vm.scope_cell


func page(chapter_id: String) -> Control:
	return _pages.get(chapter_id, null)


func view_model() -> EconomyDossierViewModel:
	return _vm


func kpi_texts() -> PackedStringArray:
	var texts := PackedStringArray()
	for card in _kpi_row.get_children():
		if card is DossierKpiCard:
			texts.append((card as DossierKpiCard).value_text())
	return texts


func scroll_value() -> int:
	return _viewport.scroll_vertical


## 页头（产值横幅 / KPI 条）只在总览章出现，这里给出可断言的读法。
func gdp_band_visible() -> bool:
	return _gdp_band_panel != null and _gdp_band_panel.visible


func kpi_strip_visible() -> bool:
	return _kpi_strip != null and _kpi_strip.visible


func set_scroll_for_test(value: int) -> void:
	_viewport.scroll_vertical = value


func select_chapter(chapter_id: String) -> void:
	if chapter_id == _chapter or not _is_known_chapter(chapter_id):
		return
	_disarm_tax_reset()
	if _viewport.is_visible_in_tree():
		_scroll_by_chapter[_chapter] = _viewport.scroll_vertical
	_chapter = chapter_id
	_chapter_nav.select(chapter_id)
	_apply_chapter_visibility()
	_refresh_scope_options()
	_refresh_page()
	chapter_changed.emit(_chapter)
	var target: Control = _finance_host if _is_finance_chapter(chapter_id) else _viewport
	UIAnimation.crossfade(target, UITokens.ANIM_FAST)
	_viewport.scroll_vertical = int(_scroll_by_chapter.get(chapter_id, 0))
	if not _is_finance_chapter(chapter_id):
		call_deferred("_restore_scroll", chapter_id, _viewport.scroll_vertical)


func set_scope(cell: int) -> void:
	_disarm_tax_reset()
	var changed := (cell != _vm.scope_cell or _vm.scope_district > 0)
	_vm.scope_cell = cell
	_vm.scope_district = -1
	if _workspace != null and _workspace.has_method("set_tax_district_scope"):
		_workspace.set_tax_district_scope(0)
	if not changed:
		_refresh_scope_options()
		return
	_scroll_by_chapter.clear()
	if _chapter == "cities" and cell >= 0:
		select_chapter("overview")
	_refresh_now()


func set_district_scope(district_id: int, center_cell: int) -> void:
	_disarm_tax_reset()
	var target_did := district_id if district_id > 0 else -1
	var target_cell := center_cell if target_did > 0 else -1
	var changed := (target_did != _vm.scope_district or target_cell != _vm.scope_cell)
	_vm.scope_district = target_did
	_vm.scope_cell = target_cell
	if _workspace != null and _workspace.has_method("set_tax_district_scope"):
		_workspace.set_tax_district_scope(maxi(0, target_did))
	if not changed:
		_refresh_scope_options()
		return
	_scroll_by_chapter.clear()
	if _chapter == "cities" and target_did > 0:
		select_chapter("overview")
	_refresh_now()
	chapter_changed.emit(_chapter)


func open_district_tax_editor(district_id: int, tax_page: String = "income") -> void:
	_disarm_tax_reset()
	if district_id > 0:
		_vm.scope_district = district_id
		_vm.scope_cell = _district_center_for(district_id)
	else:
		_vm.scope_district = -1
		_vm.scope_cell = -1
	select_chapter("tax")
	if _workspace != null and _workspace.has_method("focus_district_tax"):
		_workspace.focus_district_tax(district_id, tax_page)
	_refresh_scope_options()
	chapter_changed.emit(_chapter)


func open_district_overview(district_id: int, center_cell: int,
		chapter: String = "overview") -> void:
	if district_id > 0:
		_vm.scope_district = district_id
		_vm.scope_cell = center_cell
	elif center_cell >= 0:
		_vm.scope_district = -1
		_vm.scope_cell = center_cell
	_scroll_by_chapter.clear()
	var target_chapter := chapter if _is_known_chapter(chapter) else "overview"
	select_chapter(target_chapter)
	_refresh_now()


# ── 刷新 ───────────────────────────────────────────────────────────────

func _flush_pending_refresh() -> void:
	if not _refresh_pending:
		return
	_refresh_pending = false
	_last_refresh_ms = Time.get_ticks_msec()
	_refresh_now()


func _refresh_now() -> void:
	if not is_node_ready():
		return
	_vm.configure(_model, _model.get("economy_history", null))
	_vm.begin_refresh()
	_refresh_scope_options()
	_refresh_gdp_band()
	_refresh_kpis()
	_refresh_filters()
	_refresh_page()


## 原生只读视图在结算间隙才发布；撞上结算的查询已登记订阅，短延迟后重读即可拿到。
## 暂停时没有新的提交事件推动刷新，必须由这里自行重试。
func _schedule_pending_retry() -> void:
	if not _vm.had_pending() or not is_visible_in_tree() or _refresh_pending:
		return
	_refresh_pending = true
	_refresh_timer.start(PENDING_RETRY_SECONDS)


func _refresh_page() -> void:
	_render_page()
	_schedule_pending_retry()


func _render_page() -> void:
	if _is_finance_chapter(_chapter):
		_status_label.visible = false
		return
	var current = _pages.get(_chapter, null)
	if not _vm.available():
		_show_status(_vm.unavailable_reason())
		return
	var summary := _vm.query("summary")
	if not bool(summary.get("ok", false)):
		_show_status(EconomyDossierViewModel._reason(summary),
			not EconomyDossierViewModel.is_pending(summary))
		return
	var day_min := int(summary.get("state_day_min", -1))
	var day_max := int(summary.get("state_day_max", -1))
	if day_min >= 0 and day_max > day_min:
		_show_status("各城市结算日不同步：数据跨%s至%s" % [
			WorldClock.date_text_for_day(day_min),
			WorldClock.date_text_for_day(day_max)], false)
	else:
		_status_label.visible = false
	if current != null and current.has_method("refresh"):
		var filter = _filters.get(FILTER_CHAPTERS.get(_chapter, ""), null)
		current.refresh(_vm, filter)


func _show_status(text: String, blocking: bool = true) -> void:
	_status_label.text = text
	_status_label.visible = true
	_status_label.theme_type_variation = &"PKDangerText" if blocking else &"PKDossierCaption"


## 页头年度产值横幅。账本未就绪时也刷新，让横幅显示"待结算"而不是留空。
func _refresh_gdp_band() -> void:
	if _gdp_band == null:
		return
	_gdp_band.set_headline(_vm.gdp_headline())


func _refresh_kpis() -> void:
	var metrics := _vm.kpis() if _vm.available() else []
	var cards := _kpi_row.get_children()
	for i in range(cards.size()):
		var card := cards[i] as DossierKpiCard
		if card == null:
			continue
		card.show_divider = i < cards.size() - 1
		if i < metrics.size():
			card.set_metric(metrics[i])
			card.modulate.a = 1.0
		else:
			card.modulate.a = 0.45


func _refresh_scope_options() -> void:
	var is_treasury := _chapter == "treasury"
	if _scope_box != null:
		_scope_box.visible = not is_treasury
	if is_treasury:
		return
	var is_tax := _chapter == "tax"
	if _scope_caption != null:
		_scope_caption.text = "调税范围" if is_tax else "范围"
	var options: Array = []
	var active_has_custom_tax := false
	var active_ov_count := 0
	if is_tax:
		options.append({"kind": "national", "cell": -1, "district_id": 0, "label": "全国默认税制"})
		var dist_snap := _vm.districts_snapshot()
		if bool(dist_snap.get("ok", false)):
			var name_map := _vm.district_names_map(dist_snap)
			for raw in dist_snap.get("districts", []):
				if not (raw is Dictionary):
					continue
				var d: Dictionary = raw
				var did := int(d.get("district_id", 0))
				if did <= 0:
					continue
				var is_cap := bool(d.get("is_capital", false))
				var nm := String(name_map.get(did, DistrictNaming.resolve_name(is_cap)))
				var has_custom := bool(d.get("has_custom_tax", false))
				var tp: Dictionary = d.get("tax_policy", {})
				var ov_count := (tp.get("overrides", []) as Array).size()
				var suffix := " · 特化" if has_custom else ""
				options.append({
					"kind": "district",
					"cell": int(d.get("center_cell", -1)),
					"district_id": did,
					"label": "%s%s" % [nm, suffix],
					"has_custom": has_custom,
					"ov_count": ov_count,
				})
				if did == _vm.scope_district:
					active_has_custom_tax = has_custom
					active_ov_count = ov_count
	else:
		options = _vm.scope_options() if _vm.available() else [
			{"kind": "national", "cell": -1, "district_id": -1, "label": "全国"}]
	var parts := PackedStringArray(["tax" if is_tax else "eco"])
	for option in options:
		parts.append("%s:%d:%d:%s" % [
			String(option.get("kind", "cell")), int(option.get("district_id", -1)),
			int(option.cell), String(option.label)])
	var signature := "|".join(parts)
	if signature != _scope_signature:
		_scope_signature = signature
		_scope_option.clear()
		for option in options:
			_scope_option.add_item(String(option.label))
			_scope_option.set_item_metadata(_scope_option.item_count - 1, {
				"kind": String(option.get("kind", "cell")),
				"cell": int(option.cell),
				"district_id": int(option.get("district_id", -1)),
			})
	var active_tax_did: int = int(_workspace.selected_district_id()) \
		if is_tax and _workspace != null and _workspace.has_method("selected_district_id") \
		else _vm.scope_district
	var matched_idx := 0
	for i in range(_scope_option.item_count):
		var meta: Dictionary = _scope_option.get_item_metadata(i)
		var matched := false
		if is_tax:
			if active_tax_did > 0:
				matched = String(meta.get("kind", "")) == "district" and int(meta.get("district_id", -1)) == active_tax_did
			else:
				matched = String(meta.get("kind", "")) == "national"
		elif _vm.scope_district > 0:
			matched = String(meta.get("kind", "")) == "district" and int(meta.get("district_id", -1)) == _vm.scope_district
		elif _vm.scope_cell >= 0:
			matched = String(meta.get("kind", "")) == "cell" and int(meta.get("cell", -1)) == _vm.scope_cell
		else:
			matched = String(meta.get("kind", "")) == "national"
		if matched:
			matched_idx = i
			break
	if _scope_option.item_count > 0 and _scope_option.selected != matched_idx:
		_scope_option.select(matched_idx)
	if _scope_tax_badge != null:
		_scope_tax_badge.visible = is_tax and active_tax_did > 0
		if _scope_tax_badge.visible:
			_scope_tax_badge.text = ("特化税制 · %d 项覆写" % active_ov_count if active_ov_count > 0 else "特化税制") \
				if active_has_custom_tax else "继承全国默认"
	if _scope_tax_reset != null:
		_scope_tax_reset.visible = is_tax and active_tax_did > 0 and active_has_custom_tax
		if not _scope_tax_reset.visible:
			_disarm_tax_reset()
	_scope_reset.visible = (active_tax_did > 0) if is_tax else (_vm.scope_cell >= 0 or _vm.scope_district > 0)
	if _scope_back_politics != null:
		var back_did := active_tax_did if is_tax else _vm.scope_district
		_scope_back_politics.visible = back_did > 0
	_sync_scope_box_layout()


func _on_scope_tax_reset_pressed() -> void:
	if _workspace == null or not _workspace.has_method("selected_district_id"):
		return
	var did: int = _workspace.selected_district_id()
	if did <= 0:
		return
	if _tax_reset_armed_did != did:
		_tax_reset_armed_did = did
		if _scope_tax_reset != null:
			_scope_tax_reset.text = "确认重置？"
		return
	_disarm_tax_reset()
	if _workspace.has_method("reset_selected_district_tax"):
		_workspace.reset_selected_district_tax()


func _disarm_tax_reset() -> void:
	_tax_reset_armed_did = -1
	if _scope_tax_reset != null:
		_scope_tax_reset.text = "重置为默认"


func _district_center_for(district_id: int) -> int:
	var dist_snap := _vm.districts_snapshot()
	if bool(dist_snap.get("ok", false)):
		for raw in dist_snap.get("districts", []):
			if raw is Dictionary and int((raw as Dictionary).get("district_id", 0)) == district_id:
				return int((raw as Dictionary).get("center_cell", -1))
	return -1


func _refresh_filters() -> void:
	var kind := String(FILTER_CHAPTERS.get(_chapter, ""))
	_filter_bar.visible = not kind.is_empty() and _vm.available()
	if not _filter_bar.visible:
		return
	var options: Array = [{"id": -1 if kind == "sector" else "", "label": "全部"}]
	if kind == "sector":
		_filter_label.text = "产业部门"
		for sector in EconomyDossierViewModel.SECTORS:
			options.append({"id": int(sector.id), "label": String(sector.name)})
	elif kind == "mode":
		# 人口视角不是筛选而是分组口径：阶层是九个聚合行，职业是原生逐职业行。
		_filter_label.text = "人口视角"
		options = []
		for mode in EconomyDossierViewModel.POPULATION_MODES:
			options.append({"id": String(mode.id), "label": String(mode.label)})
	else:
		_filter_label.text = "物资类别"
		var market := _vm.market_model("")
		for group in market.get("groups", []):
			options.append({"id": String(group.id), "label": "%s %d" % [group.name, int(group.count)]})
	var current = _filters[kind]
	for i in range(_chips.size()):
		var chip := _chips[i]
		chip.visible = i < options.size()
		if not chip.visible:
			continue
		chip.text = String(options[i].label)
		chip.set_meta("filter_id", options[i].id)
		chip.set_pressed_no_signal(options[i].id == current)


func _on_chip_pressed(index: int) -> void:
	var kind := String(FILTER_CHAPTERS.get(_chapter, ""))
	if kind.is_empty() or index >= _chips.size():
		return
	clear_technology_focus()
	_filters[kind] = _chips[index].get_meta("filter_id")
	_refresh_filters()
	_refresh_page()


func _on_scope_selected(index: int) -> void:
	var raw = _scope_option.get_item_metadata(index)
	if raw is Dictionary:
		var meta: Dictionary = raw
		if String(meta.get("kind", "")) == "district":
			set_district_scope(int(meta.get("district_id", -1)), int(meta.get("cell", -1)))
			return
		set_scope(int(meta.get("cell", -1)))
		return
	set_scope(int(raw))


func _on_page_navigate(chapter_id: String, payload: Dictionary) -> void:
	if payload.has("sector"):
		_filters["sector"] = int(payload.sector)
	if payload.has("group"):
		_filters["group"] = String(payload.group)
	# 章节页可以自己改分组口径（阶层页点职业 = 从阶层视角跳到职业视角）。
	if payload.has("mode"):
		_filters["mode"] = String(payload.mode)
	var target = _pages.get(chapter_id, null)
	if target != null and target.has_method("focus_item") and payload.has("focus"):
		target.focus_item(payload.focus)
	# 页内锚点：合并章里同一页装着两段内容，光换章看不到目标那一段。
	_pending_section = String(payload.get("section", ""))
	if chapter_id == _chapter:
		_refresh_filters()
		_refresh_page()
		# 同章跳转不走 select_chapter，滚动要自己补一次（且只在带锚点时才补，
		# 否则点表格行会把视口拽回上次保存的位置）。
		if not _pending_section.is_empty():
			call_deferred("_apply_pending_section")
	else:
		select_chapter(chapter_id)
		_refresh_filters()


func _on_locate_requested(cell: int) -> void:
	locate_cell_requested.emit(cell)


func clear_technology_focus() -> void:
	for chapter in ["market", "industry"]:
		if _pages.has(chapter):
			_pages[chapter].clear_technology_focus()


func focus_technology_subject(kind: String, stable_id: String) -> void:
	var chapter := "market" if kind == "good" else "industry"
	_scroll_by_chapter[chapter] = 0
	set_scope(-1)
	_on_page_navigate(chapter, {"focus": {"technology_subject": stable_id}, "sector": -1, "group": ""})
	_viewport.scroll_vertical = 0


func focus_industry_building(type_id: int) -> void:
	if type_id < 0:
		select_chapter("industry")
		return
	_on_page_navigate("industry", {"focus": type_id, "sector": -1})


# ── 布局 / 可见性 ───────────────────────────────────────────────────────

func _is_known_chapter(chapter_id: String) -> bool:
	for chapter in EconomyDossierViewModel.CHAPTERS:
		if String(chapter.id) == chapter_id:
			return true
	return false


func _is_finance_chapter(chapter_id: String) -> bool:
	return chapter_id in ["tax", "treasury"]


func _apply_chapter_visibility() -> void:
	var finance := _is_finance_chapter(_chapter)
	# 页头是总览专属：产值横幅与 KPI 条都是全国/全城快照，放在阶层、产业这类
	# 逐项表格上方只会挤掉首屏，不提供对照价值。税收与国库章把 _viewport 整体隐藏，
	# 这个判断对它冗余但无害。
	var overview := _chapter == "overview"
	_gdp_band_panel.visible = overview
	_kpi_strip.visible = overview
	_viewport.visible = not finance
	_finance_host.visible = finance
	for chapter_id in _pages:
		(_pages[chapter_id] as Control).visible = chapter_id == _chapter
	_refresh_filters()
	if finance and _workspace != null:
		if _chapter == "tax" and _workspace.has_method("set_tax_district_scope"):
			_workspace.set_tax_district_scope(maxi(0, _vm.scope_district))
		_workspace.select_embedded_chapter(_chapter)
		if not _model.is_empty():
			_workspace.refresh_model(_model)


func _on_viewport_visibility_changed() -> void:
	var shown := _viewport.is_visible_in_tree()
	if shown == _viewport_was_visible:
		return
	_viewport_was_visible = shown
	if not shown:
		# Containers collapse hidden content and clamp the ScrollBar afterwards.
		# Keep the last reading position before that layout pass, including when
		# a narrative dialog closes the entire country panel.
		_scroll_by_chapter[_chapter] = _viewport.scroll_vertical
	elif not _is_finance_chapter(_chapter):
		call_deferred("_restore_scroll", _chapter, _viewport.scroll_vertical)


func _restore_scroll(chapter_id: String, scheduled_value: int) -> void:
	# A deferred layout restore must not overwrite a scroll made after navigation.
	if chapter_id != _chapter or _viewport.scroll_vertical != scheduled_value:
		return
	if not _pending_section.is_empty():
		_apply_pending_section()
		return
	_viewport.scroll_vertical = int(_scroll_by_chapter.get(chapter_id, 0))


## 把视口滚到当前章的某个页内区段。页面用 section_offset(id) 报告区段相对自身的高度。
## 等布局完成再算：切章会改页头可见性，容器要重排，早一帧拿到的是旧高度。
func _apply_pending_section() -> void:
	var section := _pending_section
	_pending_section = ""
	var page = _pages.get(_chapter, null)
	if section.is_empty() or page == null or not page.has_method("section_offset"):
		return
	var chapter := _chapter
	var target := 0
	var max_scroll := 0.0
	# 产业页的投资段还包含一层动态子页；连续等两帧让页和容器完成重排。
	for _attempt in range(2):
		await get_tree().process_frame
		if chapter != _chapter:
			return
		var offset := float(page.call("section_offset", section))
		if offset <= 0.0:
			return
		# 滚动量以 PageColumn 为坐标原点：PageStack 的自身偏移 + 页在该容器内的位置 + 区段偏移。
		target = maxi(0, int(_page_stack.position.y + (page as Control).position.y + offset) - SECTION_SCROLL_PAD)
		var scroll_bar := _viewport.get_v_scroll_bar()
		# ScrollBar.max_value 包含 page 高度；ScrollContainer 能设置的实际
		# scroll_vertical 上限是 max_value - page。
		max_scroll = maxf(0.0, scroll_bar.max_value - scroll_bar.page)
	_viewport.scroll_vertical = clampi(target, 0, int(max_scroll))


func _effective_layout_width() -> float:
	var parent_ctrl := get_parent() as Control
	if parent_ctrl != null and parent_ctrl.size.x > 1.0:
		return parent_ctrl.size.x
	if size.x > 1.0:
		return size.x
	return ViewportProfileScript.safe_size_for(self).x


func _is_narrow_layout(width: float) -> bool:
	return _compact or ViewportProfileScript.is_portrait(self) or (width > 0.0 and width < COMPACT_WIDTH)


func _sync_scope_box_layout() -> void:
	if _scope_box == null or _top_bar == null:
		return
	var width := _effective_layout_width()
	var narrow := _is_narrow_layout(width)
	_top_bar.vertical = narrow
	_top_bar.add_theme_constant_override(&"separation", 6 if narrow else 14)
	if _scope_option != null:
		_scope_option.custom_minimum_size.x = 156.0 if narrow else 190.0
	if narrow:
		_scope_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scope_box.custom_minimum_size.x = 0.0
		return
	_scope_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	var total := 0.0
	var shown := 0
	for child in _scope_box.get_children():
		if child is Control and (child as Control).visible:
			total += (child as Control).get_combined_minimum_size().x
			shown += 1
	if shown > 1:
		total += float(shown - 1) * 8.0
	var max_desktop_w := maxf(240.0, width - 360.0) if width > 1.0 else total
	_scope_box.custom_minimum_size.x = minf(total, max_desktop_w)


func _update_layout_mode() -> void:
	var width := _effective_layout_width()
	var narrow := _is_narrow_layout(width)
	var tight := narrow or TouchUI.is_touch()
	add_theme_constant_override(&"separation", 4 if tight else 8)
	_sync_scope_box_layout()
	if _page_stack != null:
		_page_stack.add_theme_constant_override(&"margin_bottom", 8 if tight else 28)
	for chapter_id in _pages:
		var target = _pages[chapter_id]
		if target.has_method("set_narrow"):
			target.set_narrow(narrow, width)
	if _kpi_row != null:
		_kpi_row.columns = 2 if (narrow and (width <= 1.0 or width < 680.0)) else (3 if narrow else 5)
	for card in _kpi_row.get_children():
		if card is DossierKpiCard:
			(card as Control).custom_minimum_size.x = 120.0 if narrow else 150.0
