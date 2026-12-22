extends Control
class_name DiplomacyWorkspace

## 国家事务 · 外交章（总览 / 国家 / 战事）；数据来自 DiplomacyViewModel，命令走 PlayerController。

signal locate_cell_requested(cell: int)
signal peace_negotiation_requested(war_id: int)
signal war_declare_ceremony_requested(payload: Dictionary)

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const MobileDrill = preload("res://scripts/ui/components/diplomacy_mobile_drill.gd")
const PlayerControllerScript = preload("res://scripts/game/player_controller.gd")
const PlayerCommandValidationScript = preload("res://scripts/game/player_command_validation.gd")
const VIEW_MODEL_SCRIPT = preload("res://scripts/ui/diplomacy_view_model.gd")

const LIVE_REFRESH_INTERVAL_MSEC := 200
const NARROW_WIDTH := 820.0
const SHORT_HEIGHT := 520.0
const CHAPTER_NAV_PAD := 22.0
const CHAPTER_NAV_MIN_WIDTH := 300.0

var _vm = VIEW_MODEL_SCRIPT.new()
var _drill := MobileDrill.DrillState.new()
var _model: Dictionary = {}
var _chapter := "overview"
var _compact := false
var _short := false
var _narrow := false
var _player_controller = null
var _last_refresh_ms := -LIVE_REFRESH_INTERVAL_MSEC
var _refresh_pending := false
var _refresh_timer: Timer
var _scroll_by_chapter := {}
var _signatures: Dictionary = {}
var _selected_country := 0
var _selected_war := 0
var _pending_country_drill := false
var _overview: Dictionary = {}
var _countries: Dictionary = {}
var _wars: Dictionary = {}
var _flash_text := ""
var _declare_pending_slot := -1
var _declare_pending_day := -1
var _declare_armed_handle := 0
var _declare_armed_until_ms := 0

# 外交条约与贸易关税控件（挂载在 SheetColumn 底部，空态隐藏）
var _diplomacy_section: VBoxContainer = null
var _opinion_badge: Label = null
var _opinion_bar: Control = null
var _opinion_bar_value: int = 0
var _treaty_tags_label: Label = null
var _opinion_factors_label: Label = null
var _open_borders_button: Button = null
var _non_aggression_button: Button = null
var _alliance_button: Button = null
var _embargo_button: Button = null
var _tariff_value_label: Label = null
var _their_tariff_label: Label = null
var _tariff_minus_button: Button = null
var _tariff_reset_button: Button = null
var _tariff_plus_button: Button = null
var _good_tariff_toggle: Button = null
var _good_tariff_panel: VBoxContainer = null
var _good_tariff_expanded := false
var _good_select: OptionButton = null
var _good_mult_select: OptionButton = null
var _good_apply_button: Button = null
var _good_overrides_box: VBoxContainer = null
var _good_catalog_cache: Array = []
var _diplo_armed_key := ""
var _diplo_armed_handle := 0
var _diplo_armed_until_ms := 0

const TARIFF_PRESETS_BP: Array[int] = [0, 5000, 10000, 15000, 20000, 30000, 50000]

@onready var _chapter_nav: DossierChapterNav = %ChapterNav
@onready var _status_label: Label = %StatusLabel
@onready var _viewport: ScrollContainer = %PageViewport
@onready var _kpi_strip: PanelContainer = %KpiStrip
@onready var _kpi_row: GridContainer = %KpiRow
@onready var _pages := {
	"overview": %OverviewPage,
	"countries": %CountriesPage,
	"wars": %WarsPage,
}

@onready var _wars_caption: Label = %WarsCaption
@onready var _overview_war_table: DossierLedgerTable = %OverviewWarTable
@onready var _wars_empty: Label = %WarsEmpty
@onready var _powers_caption: Label = %PowersCaption
@onready var _power_list: DossierBarList = %PowerList
@onready var _insights: InsightList = %Insights

@onready var _roster_caption: Label = %RosterCaption
@onready var _roster_table: DossierLedgerTable = %RosterTable
@onready var _roster_empty: Label = %RosterEmpty
@onready var _sheet_icon: IconBadge = %SheetIcon
@onready var _sheet_title: Label = %SheetTitle
@onready var _sheet_era: Label = %SheetEra
@onready var _sheet_contact: Label = %SheetContact
@onready var _sheet_note: Label = %SheetNote
@onready var _sheet_facts: InspectorFactGrid = %SheetFacts
@onready var _territory_bar: DossierStackedBar = %TerritoryBar
@onready var _soldier_bar: DossierStackedBar = %SoldierBar
@onready var _locate_button: Button = %LocateButton
@onready var _declare_button: Button = %DeclareButton
@onready var _peace_button: Button = %PeaceButton

@onready var _war_list_caption: Label = %WarListCaption
@onready var _war_table: DossierLedgerTable = %WarTable
@onready var _war_empty: Label = %WarEmpty
@onready var _war_icon: IconBadge = %WarIcon
@onready var _war_title: Label = %WarTitle
@onready var _war_role: Label = %WarRole
@onready var _war_note: Label = %WarSheetNote
@onready var _score_list: DossierBarList = %ScoreList
@onready var _front_list: DossierBarList = %FrontList
@onready var _front_empty: Label = %FrontEmpty
@onready var _log_tag: Label = %LogTag
@onready var _log_rows: Array = [%Log0, %Log1, %Log2, %Log3, %Log4]
@onready var _war_locate_button: Button = %WarLocateButton
@onready var _war_peace_button: Button = %WarPeaceButton


func _ready() -> void:
	_chapter_nav.set_chapters(_chapter_definitions(), _chapter)
	_size_chapter_nav()
	_chapter_nav.chapter_selected.connect(select_chapter)
	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	add_child(_refresh_timer)
	_refresh_timer.timeout.connect(_flush_pending_refresh)
	_bind_countries()
	_bind_wars()
	MobileDrill.setup(self, _drill)
	for card in _kpi_row.get_children():
		(card as DossierKpiCard).show_divider = card.get_index() < _kpi_row.get_child_count() - 1
	_apply_chapter_visibility()
	if TouchUI.is_short_viewport():
		set_compact(true)
	_apply_kpi_density()
	call_deferred("_refresh_layout")


func _bind_countries() -> void:
	_roster_table.empty_text = "尚未接触任何国家"
	_roster_table.row_selected.connect(_on_roster_selected)
	_roster_table.row_action.connect(_on_roster_action)
	_roster_table.set_columns([
		{"id": "name", "label": "国名", "kind": "text", "expand": true, "min_width": 104.0},
		{"id": "era", "label": "纪元", "kind": "text", "width": 52.0, "optional": true},
		{"id": "cells", "label": "领土", "kind": "number", "width": 52.0},
		{"id": "tech", "label": "科技", "kind": "number", "width": 48.0, "optional": true},
		{"id": "opinion", "label": "好感", "kind": "number", "width": 50.0, "optional": true},
		{"id": "contact", "label": "关系", "kind": "text", "width": 96.0},
		{"id": "actions", "label": "", "kind": "actions", "width": 34.0, "sortable": false},
	], "cells")
	_territory_bar.show_legend = true
	_soldier_bar.show_legend = true
	_declare_button.pressed.connect(_on_declare_pressed)
	_peace_button.pressed.connect(_on_peace_pressed)
	_locate_button.pressed.connect(_on_locate_pressed)
	UIAnimation.bind_tactile_button(_declare_button)
	UIAnimation.bind_tactile_button(_peace_button)
	preload("res://scripts/ui/components/touch_inspectable.gd").bind_disabled_reason(
		_declare_button, "暂不可宣战")
	_build_diplomacy_controls()


func _bind_wars() -> void:
	_war_table.empty_text = ""
	_war_table.row_selected.connect(_on_war_selected)
	_war_table.row_action.connect(_on_war_action)
	_war_table.set_columns([
		{"id": "enemy", "label": "对手", "kind": "text", "expand": true, "min_width": 104.0},
		{"id": "role", "label": "角色", "kind": "text", "width": 56.0, "optional": true},
		{"id": "days", "label": "已战", "kind": "number", "width": 52.0},
		{"id": "score", "label": "战争分", "kind": "number", "width": 62.0},
		{"id": "status", "label": "战况", "kind": "text", "width": 76.0},
		{"id": "actions", "label": "", "kind": "actions", "width": 34.0, "sortable": false},
	], "score")
	_overview_war_table.empty_text = ""
	_overview_war_table.row_selected.connect(_on_war_selected)
	_overview_war_table.row_action.connect(_on_war_action)
	_overview_war_table.set_columns([
		{"id": "enemy", "label": "对手", "kind": "text", "expand": true, "min_width": 96.0},
		{"id": "days", "label": "已战", "kind": "number", "width": 52.0},
		{"id": "score", "label": "战争分", "kind": "number", "width": 62.0},
		{"id": "actions", "label": "", "kind": "actions", "width": 34.0, "sortable": false},
	], "score")
	_power_list.row_height = 26.0
	_power_list.label_width = 108.0
	_power_list.value_width = 58.0
	_score_list.diverging = true
	_score_list.row_height = 22.0
	_score_list.label_width = 64.0
	_score_list.value_width = 40.0
	_front_list.row_height = 22.0
	_front_list.label_width = 132.0
	_front_list.value_width = 56.0
	_front_list.selectable = true
	_front_list.row_selected.connect(_on_front_selected)
	_war_peace_button.pressed.connect(_on_peace_pressed)
	_war_locate_button.pressed.connect(_on_war_locate_pressed)
	UIAnimation.bind_tactile_button(_war_peace_button)


# ── shell API（CountryPanel）────────────────────────────────────────────

func set_model(model: Dictionary) -> void:
	_model = model if model != null else {}
	_vm.configure(_model)
	_last_refresh_ms = Time.get_ticks_msec()
	_signatures.clear()
	_refresh_now()


func refresh_model(model: Dictionary) -> void:
	var was_available := _vm.available()
	_model = model if model != null else {}
	_vm.configure(_model)
	var now := Time.get_ticks_msec()
	if was_available and now - _last_refresh_ms < LIVE_REFRESH_INTERVAL_MSEC:
		if not _refresh_pending:
			_refresh_pending = true
			_refresh_timer.start(float(LIVE_REFRESH_INTERVAL_MSEC - (now - _last_refresh_ms)) / 1000.0)
		return
	_refresh_pending = false
	_last_refresh_ms = now
	_refresh_now()


func set_compact(compact: bool) -> void:
	_compact = compact or TouchUI.is_short_viewport()
	_short = _compact or (size.y > 1.0 and size.y < SHORT_HEIGHT)
	_apply_layout()


func set_player_controller(controller) -> void:
	_player_controller = controller
	_vm.set_player_controller(controller)

func player_controller(): return _player_controller
func current_chapter() -> String: return _chapter
func view_model(): return _vm
func selected_country() -> int: return _selected_country
func selected_war() -> int: return _selected_war
func session_bound() -> bool: return _vm.available()


func chapter_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for chapter in VIEW_MODEL_SCRIPT.CHAPTERS:
		ids.append(String(chapter.id))
	return ids


func select_chapter(chapter_id: String) -> void:
	if not chapter_ids().has(chapter_id):
		return
	if chapter_id == _chapter:
		_refresh_now()
		return
	_scroll_by_chapter[_chapter] = _viewport.scroll_vertical
	_chapter = chapter_id
	_chapter_nav.select(chapter_id)
	MobileDrill.on_chapter_changed(self, _drill)
	_apply_chapter_visibility()
	_refresh_now()
	UIAnimation.crossfade(_viewport, UITokens.ANIM_FAST)
	_viewport.scroll_vertical = int(_scroll_by_chapter.get(chapter_id, 0))

func has_mobile_subview() -> bool: return MobileDrill.has_subview(self, _drill)
func pop_mobile_subview() -> bool: return MobileDrill.pop_subview(self, _drill)


## 选中某个国家（名录行 id）。测试与「从战事跳回该国」共用这一个入口。
func select_country(row_id: int) -> void:
	_selected_country = row_id
	if _chapter != "countries":
		select_chapter("countries")
	elif _vm.available():
		_refresh_countries()


## 从外国地块检视器直达该国外交档案：兼容缓存命中、异步加载与窄屏自动钻入详情。
func focus_country(country_handle: int, country_slot: int = -1) -> void:
	var row_id := country_handle if country_handle != 0 else (-1 - country_slot if country_slot >= 0 else 0)
	_pending_country_drill = row_id != 0
	if row_id != 0:
		select_country(row_id)
	else:
		select_chapter("countries")


func select_war(war_id: int) -> void:
	_selected_war = war_id
	if _chapter != "wars":
		select_chapter("wars")
	else:
		_refresh_wars()


func debug_snapshot() -> Dictionary:
	return {
		"chapter": _chapter,
		"selected_country": _selected_country,
		"selected_war": _selected_war,
		"declare_enabled": _vm.available() and _declare_button != null \
		and not _declare_button.disabled and _declare_button.visible,
		"declare_reason": _declare_button.tooltip_text if _declare_button != null else "",
		"peace_visible": _peace_button != null and _peace_button.visible,
		"war_peace_visible": _war_peace_button != null and _war_peace_button.visible,
		"status": _status_label.text if _status_label != null else "",
		"roster_rows": _roster_table.row_count() if _roster_table != null else 0,
		"war_rows": _war_table.row_count() if _war_table != null else 0,
	}


# ── 章节与布局 ──────────────────────────────────────────────────────────

func _chapter_definitions() -> Array:
	var definitions: Array = []
	for chapter in VIEW_MODEL_SCRIPT.CHAPTERS:
		definitions.append({"id": String(chapter.id), "label": String(chapter.label),
			"icon": chapter.icon, "question": ""})
	return definitions


## 页签宽度按标签量出来：DossierChapterNav 一旦放不下就退成纯图标，
## 静态猜的宽度只够两个中文章节名。
func _chapter_nav_width() -> float:
	var width := 0.0
	for chapter in _chapter_definitions():
		var text_width := UITokens.dossier_font("sans_strong").get_string_size(
			String(chapter.label), HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			DossierChapterNav.FONT_SIZE).x
		width += ceilf(text_width + DossierChapterNav.ICON + CHAPTER_NAV_PAD)
	return minf(maxf(CHAPTER_NAV_MIN_WIDTH, width), maxf(200.0, size.x - 16.0)) if size.x > 1.0 else maxf(CHAPTER_NAV_MIN_WIDTH, width)


func _size_chapter_nav() -> void:
	if _chapter_nav == null:
		return
	_chapter_nav.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var width := _chapter_nav_width()
	if absf(_chapter_nav.custom_minimum_size.x - width) > 0.5:
		_chapter_nav.custom_minimum_size = Vector2(width, DossierChapterNav.HEIGHT)
		_chapter_nav.call_deferred("_relayout")


func _refresh_layout() -> void:
	if not is_node_ready():
		return
	_signatures.erase("__layout_stamp__")
	_apply_layout()


func _apply_layout() -> void:
	var narrow := _compact or ViewportProfile.is_portrait(self) or size.x < NARROW_WIDTH
	var kpi_cols := 2 if ((narrow and size.x <= 1.0) or (size.x > 1.0 and size.x < 640.0)) else 4
	var themed := _chapter_nav.has_theme_stylebox("pressed", "PKChapterTab")
	_size_chapter_nav()
	var stamp := "%s|%s|%s|%d" % [narrow, themed, _short, kpi_cols]
	if stamp == String(_signatures.get("__layout_stamp__", "")):
		return
	_signatures["__layout_stamp__"] = stamp
	_narrow = narrow
	var columns := 1 if narrow else 2
	for grid in [%OverviewGrid, %CountriesGrid, %WarsGrid]:
		(grid as GridContainer).columns = columns
	if _kpi_row != null:
		_kpi_row.columns = kpi_cols
		for card in _kpi_row.get_children():
			var idx := card.get_index()
			(card as DossierKpiCard).show_divider = (idx % kpi_cols) < kpi_cols - 1
	_apply_kpi_density()
	MobileDrill.apply(self, _drill)


func _apply_kpi_density() -> void:
	for card in _kpi_row.get_children():
		var kpi := card as DossierKpiCard
		if kpi.dense != _short:
			kpi.dense = _short


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		var short := _compact or (size.y > 1.0 and size.y < SHORT_HEIGHT)
		if short != _short:
			_short = short
			_signatures.erase("__layout_stamp__")
		_apply_layout()
	if what == NOTIFICATION_POST_ENTER_TREE:
		call_deferred("_refresh_layout")


# ── refresh ─────────────────────────────────────────────────────────────

func _flush_pending_refresh() -> void:
	if not _refresh_pending:
		return
	_refresh_pending = false
	_last_refresh_ms = Time.get_ticks_msec()
	_refresh_now()


func _refresh_now() -> void:
	if not is_node_ready():
		return
	_apply_layout()
	if not _vm.available():
		_show_status(_vm.reason(), true)
		_kpi_strip.visible = false
		for page in _pages.values():
			(page as Control).visible = false
		return
	if _status_label.visible and _flash_text.is_empty():
		_status_label.visible = false
	_apply_chapter_visibility()
	match _chapter:
		"overview":
			_refresh_overview()
		"countries":
			_refresh_countries()
		"wars":
			_refresh_wars()


func _apply_chapter_visibility() -> void:
	for chapter_id in _pages:
		(_pages[chapter_id] as Control).visible = chapter_id == _chapter and _vm.available()
	_kpi_strip.visible = _chapter == "overview" and _vm.available()


func _changed(key: String, value) -> bool:
	var signature := var_to_str(value)
	if String(_signatures.get(key, "")) == signature:
		return false
	_signatures[key] = signature
	return true


# ── 总览 ────────────────────────────────────────────────────────────────

func _refresh_overview() -> void:
	_overview = _vm.build("overview")
	var kpis: Array = _overview.get("kpis", [])
	var cards := _kpi_row.get_children()
	for index in range(cards.size()):
		if index < kpis.size():
			(cards[index] as DossierKpiCard).set_metric(kpis[index])
	var wars: Array = _overview.get("wars", [])
	_wars_caption.text = "%d 场" % wars.size() if not wars.is_empty() else ""
	var wars_hint: String = _vm.wars_empty_text()
	_wars_empty.visible = wars.is_empty() and not wars_hint.is_empty()
	_wars_empty.text = wars_hint
	_overview_war_table.visible = not wars.is_empty()
	if _changed("overview_wars", wars):
		_overview_war_table.set_rows(_war_table_rows(wars, false))
	var powers: Array = _overview.get("powers", [])
	_powers_caption.text = "按领土" if not powers.is_empty() else _vm.roster_empty_text()
	_power_list.visible = not powers.is_empty()
	if _changed("overview_powers", powers):
		_power_list.set_rows(powers)
	_insights.set_items(_overview.get("insights", []))


# ── 国家 ────────────────────────────────────────────────────────────────

func _refresh_countries() -> void:
	_countries = _vm.build("countries", {"country": _selected_country})
	var rows: Array = _countries.get("rows", [])
	_selected_country = int(_countries.get("selected", 0))
	_roster_empty.visible = rows.is_empty()
	_roster_empty.text = String(_countries.get("empty", ""))
	_roster_caption.text = _roster_caption_text(rows)
	_roster_table.visible = not rows.is_empty()
	if _changed("roster", rows):
		_roster_table.set_rows(_roster_rows(rows))
	_roster_table.selected_id = _selected_country
	_roster_table.queue_redraw()
	_apply_sheet(_countries.get("sheet", {}))
	if _pending_country_drill and not rows.is_empty():
		_pending_country_drill = false
		MobileDrill.open_country_detail(self, _drill)


func _roster_caption_text(rows: Array) -> String:
	if rows.is_empty():
		return ""
	var at_war := 0
	for row in rows:
		if String(_as_dict(row.relation).get("state", "")) == "war":
			at_war += 1
	if at_war > 0:
		return "%d 国 · 交战 %d" % [rows.size(), at_war]
	return "%d 国" % rows.size()


func _roster_rows(rows: Array) -> Array:
	var out: Array = []
	for row_value in rows:
		var row := _as_dict(row_value)
		var relation := _as_dict(row.relation)
		var dip := _as_dict(row.get("diplomacy", null))
		var at_war := String(relation.get("state", "")) == "war"
		var contact_text := "远方"
		var contact_color := UITokens.DOSSIER_INK_MUTED
		if at_war:
			contact_text = "交战 %d日" % int(relation.get("days", 0))
			contact_color = UITokens.DOSSIER_OXBLOOD
		elif bool(dip.get("alliance", false)):
			contact_text = "同盟"
			contact_color = UITokens.DOSSIER_VERDIGRIS
		elif int(dip.get("truce_until", -1)) > _vm.day():
			contact_text = "停战"
			contact_color = UITokens.DOSSIER_BRASS
		elif int(dip.get("nap_cooldown_until", -1)) > _vm.day():
			contact_text = "撕约冷却"
			contact_color = UITokens.DOSSIER_OXBLOOD
		elif bool(dip.get("non_aggression", false)):
			contact_text = "互不侵犯"
			contact_color = UITokens.DOSSIER_VERDIGRIS
		elif bool(dip.get("open_borders", false)):
			contact_text = "开放边境"
			contact_color = UITokens.DOSSIER_BRASS
		elif bool(dip.get("embargo_by_us", false)) or bool(dip.get("embargo_by_them", false)):
			contact_text = "禁运"
			contact_color = UITokens.DOSSIER_OXBLOOD
		elif bool(row.adjacent):
			contact_text = "接壤"
			contact_color = UITokens.DOSSIER_BRASS
		var opinion := int(dip.get("opinion", 0))
		var opinion_avail := bool(dip.get("available", false))
		var opinion_color := UITokens.DOSSIER_VERDIGRIS if opinion >= 15 \
			else (UITokens.DOSSIER_OXBLOOD if opinion <= -15 else UITokens.DOSSIER_INK_MUTED)
		var gate_reason := String(row.declare_reason)
		var tooltip := "%s · %d 格 · %s 纪" % [String(row.name), int(row.cells),
			String(row.era_label)]
		if opinion_avail:
			tooltip += " · 好感 %s" % String(dip.get("opinion_text", "0"))
		if not gate_reason.is_empty() and not at_war:
			tooltip += "\n%s" % gate_reason
		out.append({
			"id": int(row.id),
			"tooltip": tooltip,
			"cells": {
				"name": {"text": String(row.name), "icon": "country.world",
					"sub": "" if (at_war or bool(row.adjacent)) else "不接壤"},
				"era": {"text": String(row.era_label)},
				"cells": {"text": "%d" % int(row.cells), "sort": float(row.cells)},
				"tech": {"text": "%d" % int(row.technology_count)},
				"opinion": {"text": String(dip.get("opinion_text", "0")) if opinion_avail else "",
					"sort": float(opinion), "color": opinion_color},
				"contact": {"text": contact_text, "color": contact_color},
				"actions": {},
			},
			"actions": [{"id": "locate", "icon": "action.pin",
				"tooltip": "在地图上定位该国领土"}],
		})
	return out


func _apply_sheet(sheet_value) -> void:
	var sheet := _as_dict(sheet_value)
	_sheet_icon.set_semantic(&"country.world", UITokens.DOSSIER_SLATE)
	if not bool(sheet.get("ok", false)):
		_sheet_title.text = "未选择国家"
		_sheet_era.visible = false
		_sheet_contact.visible = false
		_sheet_note.text = String(sheet.get("reason", ""))
		_sheet_facts.set_facts([])
		_territory_bar.visible = false
		_soldier_bar.visible = false
		_declare_button.visible = false
		_peace_button.visible = false
		_locate_button.disabled = true
		if _diplomacy_section != null:
			_diplomacy_section.visible = false
		return
	_sheet_title.text = String(sheet.name)
	_sheet_era.visible = true
	_sheet_era.text = String(sheet.era_label)
	_sheet_contact.visible = true
	_sheet_contact.text = String(sheet.contact_text)
	_sheet_note.text = String(sheet.note)
	_sheet_facts.set_facts(sheet.get("facts", []))
	_apply_compare_bars(sheet.get("compare", []))
	_apply_sheet_actions(sheet)
	_apply_diplomacy_section(sheet)


func _apply_compare_bars(bars_value) -> void:
	var bars := {}
	for bar_value in _as_array(bars_value):
		var bar := _as_dict(bar_value)
		bars[String(bar.get("id", ""))] = bar
	var territory := _as_dict(bars.get("territory", null))
	_territory_bar.visible = not territory.is_empty()
	if _territory_bar.visible:
		_territory_bar.set_segments(String(territory.title),
			territory.get("segments", []), String(territory.get("total", "")))
	var soldiers := _as_dict(bars.get("soldiers", null))
	_soldier_bar.visible = not soldiers.is_empty()
	if _soldier_bar.visible:
		_soldier_bar.set_segments(String(soldiers.title),
			soldiers.get("segments", []), String(soldiers.get("total", "")))


func _apply_sheet_actions(sheet: Dictionary) -> void:
	var gate := _as_dict(sheet.get("declare", null))
	var handle := int(sheet.get("handle", 0))
	var at_war := String(_as_dict(sheet.get("relation", null)).get("state", "")) == "war"
	_locate_button.disabled = int(sheet.get("locate_cell", -1)) < 0
	# 交战中的国家只有「议和」；其余国家只有「宣战」。两者互斥，避免误点。
	_peace_button.visible = at_war
	_declare_button.visible = not at_war
	if at_war:
		_peace_button.disabled = int(sheet.get("peace_war_id", 0)) <= 0
		return
	var pending := _declare_pending_for(sheet)
	var enabled := bool(gate.get("enabled", false)) and not pending
	var armed := _declare_armed_handle == handle and Time.get_ticks_msec() <= _declare_armed_until_ms
	_declare_button.text = "确认宣战" if (enabled and armed) else "宣战"
	_declare_button.disabled = not enabled
	_declare_button.tooltip_text = "向%s宣战" % String(sheet.name) if enabled \
		else ("宣战次日生效" if pending else String(gate.get("reason", "")))
	_declare_button.set_meta(&"handle", handle)


## 已递交但还没生效的宣战：日推进或该国真的进入战争后自动解除。
func _declare_pending_for(sheet: Dictionary) -> bool:
	if _declare_pending_slot < 0:
		return false
	if int(sheet.get("slot", -1)) != _declare_pending_slot:
		return false
	if _vm.day() > _declare_pending_day:
		_declare_pending_slot = -1
		_declare_pending_day = -1
		return false
	return true


# ── 战事 ────────────────────────────────────────────────────────────────

func _refresh_wars() -> void:
	_wars = _vm.build("wars", {"war": _selected_war})
	var rows: Array = _wars.get("rows", [])
	_selected_war = int(_wars.get("selected", 0))
	_war_empty.visible = rows.is_empty()
	_war_empty.text = String(_wars.get("empty", ""))
	_war_table.visible = not rows.is_empty()
	_war_list_caption.text = "%d 场" % rows.size() if not rows.is_empty() else ""
	if _changed("wars", rows):
		_war_table.set_rows(_war_table_rows(rows, true))
	_war_table.selected_id = _selected_war
	_war_table.queue_redraw()
	_apply_war_sheet(_wars.get("sheet", {}))


func _war_table_rows(rows: Array, with_status: bool) -> Array:
	var out: Array = []
	for row_value in rows:
		var row := _as_dict(row_value)
		var score := float(row.get("score", 0.0))
		var cells := {
			"enemy": {"text": String(row.enemy_name), "icon": "military.war.front",
				"sub": String(row.role)},
			"days": {"text": "%d" % int(row.days), "sort": float(row.days)},
			"score": {"text": String(row.score_text), "sort": score,
				"color": UITokens.DOSSIER_VERDIGRIS if score >= 0.0
					else UITokens.DOSSIER_OXBLOOD},
		}
		if with_status:
			cells["role"] = {"text": String(row.role)}
			cells["status"] = {"text": String(row.status),
				"color": UITokens.DOSSIER_OXBLOOD if bool(row.fully_occupied)
					else UITokens.DOSSIER_INK}
		out.append({
			"id": int(row.id),
			"tooltip": "对%s · %s · 已战 %d 日\n%s" % [String(row.enemy_name),
				String(row.role), int(row.days), String(row.losses_text)],
			"cells": cells,
			# 名单里也能直接议和：窄屏下战争档案在折叠线以下，动作必须另有一条路，
			# 而且「开议和窗口」是不可撤销提案，放在行上没有误伤风险（真递交要再确认）。
			"actions": [{"id": "peace", "icon": "military.war.peace",
				"tooltip": "为对%s的战争开议和窗口" % String(row.enemy_name)}],
		})
	return out


func _apply_war_sheet(sheet_value) -> void:
	var sheet := _as_dict(sheet_value)
	_war_icon.set_semantic(&"military.war.front", UITokens.DOSSIER_OXBLOOD)
	_log_tag.visible = false
	for entry in _log_rows:
		var log_label := entry as Label
		log_label.visible = false
		log_label.text = ""
	if not bool(sheet.get("ok", false)):
		_war_title.text = "未选择战争"
		_war_role.visible = false
		_war_note.text = String(sheet.get("reason", ""))
		_score_list.visible = false
		_front_list.visible = false
		_front_empty.visible = false
		_war_peace_button.visible = false
		_war_peace_button.disabled = true
		_war_locate_button.disabled = true
		return
	_war_title.text = "对%s" % String(sheet.enemy_name)
	_war_role.visible = true
	_war_role.text = String(sheet.role)
	var note := "已战 %d 日 · %s" % [int(sheet.days), String(sheet.losses_text)]
	if bool(sheet.fully_occupied):
		note += " · 全境沦陷"
	_war_note.text = note
	var score_rows: Array = _as_array(sheet.get("score_rows", []))
	_score_list.visible = not score_rows.is_empty()
	if _score_list.visible:
		_score_list.set_rows(score_rows)
	var fronts: Array = _as_array(sheet.get("fronts", []))
	_front_list.visible = not fronts.is_empty()
	if _front_list.visible:
		if _changed("fronts", fronts):
			_front_list.set_rows(fronts)
	_front_empty.visible = false
	var log: Array = _as_array(sheet.get("log", []))
	_log_tag.visible = not log.is_empty()
	for index in range(_log_rows.size()):
		var label := _log_rows[index] as Label
		var visible_row := index < log.size()
		label.visible = visible_row
		if visible_row:
			var row := _as_dict(log[index])
			label.text = "%s · %s · %s" % [WorldClock.date_text_for_day(int(row.get("day", 0))),
				String(row.get("kind", "战事")), String(row.get("text", ""))]
	_war_peace_button.visible = true
	_war_peace_button.disabled = int(sheet.get("id", 0)) <= 0
	_war_peace_button.set_meta(&"war_id", int(sheet.get("id", 0)))
	_war_locate_button.disabled = int(sheet.get("focus_cell", -1)) < 0
	_war_locate_button.set_meta(&"cell", int(sheet.get("focus_cell", -1)))


# ── 交互 ────────────────────────────────────────────────────────────────

func _on_roster_selected(row_id) -> void:
	var changed := int(row_id) != _selected_country
	_selected_country = int(row_id)
	if changed:
		_clear_armed_confirmations()
		_refresh_countries()
	MobileDrill.open_country_detail(self, _drill)


func _on_roster_action(row_id, action_id: String) -> void:
	if String(action_id) != "locate":
		return
	var sheet: Dictionary = _vm.country_sheet(int(row_id))
	if int(sheet.get("locate_cell", -1)) >= 0:
		locate_cell_requested.emit(int(sheet.locate_cell))


func _on_locate_pressed() -> void:
	var sheet: Dictionary = _as_dict(_countries.get("sheet", null))
	if int(sheet.get("locate_cell", -1)) >= 0:
		locate_cell_requested.emit(int(sheet.locate_cell))


func mark_war_declaration_submitted(slot: int) -> void:
	_declare_pending_slot = slot; _declare_pending_day = _vm.day()
	_declare_armed_handle = 0; _declare_armed_until_ms = 0
	_flash("", false); _refresh_countries()


func _on_declare_pressed() -> void:
	var sheet: Dictionary = _as_dict(_countries.get("sheet", null))
	var handle := int(sheet.get("handle", _declare_button.get_meta(&"handle", 0)))
	if handle == 0:
		_flash("未建立往来，无法递交宣战。", true); return
	if _player_controller == null or not _player_controller.has_method("request_command"):
		_flash("暂时无法宣战。", true); return
	if not war_declare_ceremony_requested.get_connections().is_empty():
		var routes = preload("res://scripts/ui/game_ui/war_declaration_routes.gd")
		war_declare_ceremony_requested.emit(routes.build_attacker_payload(_vm, sheet, handle))
		return
	var now := Time.get_ticks_msec()
	if _declare_armed_handle != handle or now > _declare_armed_until_ms:
		_declare_armed_handle = handle
		_declare_armed_until_ms = now + 6000
		_declare_button.text = "确认宣战"
		_flash("再次点击「确认宣战」以对 %s 开战。" % String(sheet.get("name", "该国")), true)
		return
	_declare_armed_handle = 0
	_declare_armed_until_ms = 0
	var result: Dictionary = _player_controller.request_command(
		PlayerControllerScript.COMMAND_MILITARY_WAR_DECLARE, {"target": handle})
	if bool(result.get("ok", false)):
		_declare_pending_slot = int(sheet.get("slot", -1))
		_declare_pending_day = _vm.day()
		_flash("", false)
		UIAnimation.stamp_confirm(_declare_button)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(_declare_button, &"confirm")
	else:
		_flash(String(result.get("message", "暂时无法宣战。")), true)
		UIAnimation.reject_shake(_declare_button)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(_declare_button, &"close")
	_refresh_countries()


func _on_peace_pressed() -> void:
	var war_id := 0
	if _chapter == "countries":
		war_id = int(_as_dict(_countries.get("sheet", null)).get("peace_war_id", 0))
	else:
		war_id = int(_as_dict(_wars.get("sheet", null)).get("id", 0))
	if war_id <= 0:
		return
	peace_negotiation_requested.emit(war_id)


func _on_war_selected(row_id) -> void:
	var changed := int(row_id) != _selected_war
	_selected_war = int(row_id)
	if _chapter == "wars":
		if changed:
			_refresh_wars()
		MobileDrill.open_war_detail(self, _drill)
	else:
		select_war(_selected_war)
		MobileDrill.open_war_detail(self, _drill)

func _on_war_action(row_id, action_id: String) -> void:
	if String(action_id) != "peace" or int(row_id) <= 0:
		return
	_selected_war = int(row_id)
	peace_negotiation_requested.emit(int(row_id))


func _on_front_selected(front_id) -> void:
	for row_value in _as_array(_as_dict(_wars.get("sheet", null)).get("fronts", [])):
		var row := _as_dict(row_value)
		if String(row.get("id", "")) == String(front_id):
			if int(row.get("cell", -1)) >= 0:
				locate_cell_requested.emit(int(row.cell))
			return


func _on_war_locate_pressed() -> void:
	var cell := int(_war_locate_button.get_meta(&"cell", -1))
	if cell >= 0:
		locate_cell_requested.emit(cell)


# ── 回执 ────────────────────────────────────────────────────────────────

func _flash(text: String, danger: bool) -> void:
	_flash_text = text
	_show_status(text, danger)
	if not is_inside_tree():
		return
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if _flash_text == text:
			_flash_text = ""
			_status_label.visible = false)

func _show_status(text: String, danger: bool) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()
	_status_label.theme_type_variation = &"PKDangerText" if danger else &"PKDossierCaption"

# ── 双边外交、好感度与贸易关税区 ────────────────────────────────────────

func _diplo_button_height() -> float:
	return 44.0 if TouchUI.is_touch() else 36.0


func _clear_armed_confirmations() -> void:
	_declare_armed_handle = 0
	_declare_armed_until_ms = 0
	_diplo_armed_key = ""
	_diplo_armed_handle = 0
	_diplo_armed_until_ms = 0


func _arm_or_confirm_diplo(action_key: String, handle: int, warn_text: String) -> bool:
	var now := Time.get_ticks_msec()
	if _diplo_armed_key == action_key and _diplo_armed_handle == handle and now <= _diplo_armed_until_ms:
		_diplo_armed_key = ""
		_diplo_armed_handle = 0
		_diplo_armed_until_ms = 0
		return true
	_diplo_armed_key = action_key
	_diplo_armed_handle = handle
	_diplo_armed_until_ms = now + 5000
	_flash(warn_text, true)
	_refresh_countries()
	return false


func _is_diplo_armed(action_key: String, handle: int) -> bool:
	return _diplo_armed_key == action_key and _diplo_armed_handle == handle \
		and Time.get_ticks_msec() <= _diplo_armed_until_ms


func _draw_opinion_bar() -> void:
	if _opinion_bar == null:
		return
	var rect := Rect2(Vector2.ZERO, _opinion_bar.size)
	if rect.size.x <= 2.0 or rect.size.y <= 1.0:
		return
	var track_color := Color(UITokens.DOSSIER_INK_MUTED.r, UITokens.DOSSIER_INK_MUTED.g,
		UITokens.DOSSIER_INK_MUTED.b, 0.18)
	_opinion_bar.draw_rect(rect, track_color, true)
	var mid_x := rect.size.x * 0.5
	var ratio := clampf(float(_opinion_bar_value) / 100.0, -1.0, 1.0)
	if absf(ratio) > 0.005:
		var fill_color := UITokens.DOSSIER_VERDIGRIS if ratio > 0.0 else UITokens.DOSSIER_OXBLOOD
		var fill_w := absf(ratio) * mid_x
		var fill_x := mid_x if ratio > 0.0 else (mid_x - fill_w)
		_opinion_bar.draw_rect(Rect2(fill_x, 0.0, fill_w, rect.size.y), fill_color, true)
	# 零点基准刻线
	var zero_color := Color(UITokens.DOSSIER_INK.r, UITokens.DOSSIER_INK.g,
		UITokens.DOSSIER_INK.b, 0.45)
	_opinion_bar.draw_line(Vector2(mid_x, 0.0), Vector2(mid_x, rect.size.y), zero_color, 1.5)


func _build_diplomacy_controls() -> void:
	var sheet_col := _sheet_facts.get_parent() as VBoxContainer
	if sheet_col == null:
		return
	var RuleScript = preload("res://scripts/ui/components/military/military_paper_rule.gd")
	var btn_h := _diplo_button_height()
	_diplomacy_section = VBoxContainer.new()
	_diplomacy_section.name = "DiplomacyTreatySection"
	_diplomacy_section.visible = false
	_diplomacy_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diplomacy_section.add_theme_constant_override("separation", 6)
	sheet_col.add_child(_diplomacy_section)

	var rule1: Control = RuleScript.new()
	_diplomacy_section.add_child(rule1)

	# 1. 好感度与条约标题行
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	_diplomacy_section.add_child(head)

	var kicker := Label.new()
	kicker.text = "外交协议"
	kicker.theme_type_variation = &"PKDossierKicker"
	kicker.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(kicker)

	_opinion_badge = Label.new()
	_opinion_badge.theme_type_variation = &"PKPaperTag"
	_opinion_badge.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(_opinion_badge)

	_treaty_tags_label = Label.new()
	_treaty_tags_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_treaty_tags_label.theme_type_variation = &"PKDossierCaption"
	_treaty_tags_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_treaty_tags_label)

	# 好感度 -100..0..+100 双向刻度条
	_opinion_bar = Control.new()
	_opinion_bar.custom_minimum_size = Vector2(0, 6)
	_opinion_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opinion_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opinion_bar.draw.connect(_draw_opinion_bar)
	_diplomacy_section.add_child(_opinion_bar)

	_opinion_factors_label = Label.new()
	_opinion_factors_label.theme_type_variation = &"PKDossierCaption"
	_opinion_factors_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_diplomacy_section.add_child(_opinion_factors_label)

	# 2. 条约按钮组（自动换行，适配窄屏）
	var treaty_flow := HFlowContainer.new()
	treaty_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	treaty_flow.add_theme_constant_override("h_separation", 6)
	treaty_flow.add_theme_constant_override("v_separation", 6)
	_diplomacy_section.add_child(treaty_flow)

	_open_borders_button = _make_diplomacy_button("开放边境", _on_open_borders_pressed)
	_non_aggression_button = _make_diplomacy_button("互不侵犯", _on_non_aggression_pressed)
	_alliance_button = _make_diplomacy_button("结盟", _on_alliance_pressed)
	treaty_flow.add_child(_open_borders_button)
	treaty_flow.add_child(_non_aggression_button)
	treaty_flow.add_child(_alliance_button)

	# 3. 双边贸易与关税
	var rule2: Control = RuleScript.new()
	_diplomacy_section.add_child(rule2)

	var trade_head := HBoxContainer.new()
	trade_head.add_theme_constant_override("separation", 8)
	_diplomacy_section.add_child(trade_head)

	var trade_kicker := Label.new()
	trade_kicker.text = "双边贸易"
	trade_kicker.theme_type_variation = &"PKDossierKicker"
	trade_kicker.autowrap_mode = TextServer.AUTOWRAP_OFF
	trade_head.add_child(trade_kicker)

	var trade_spacer := Control.new()
	trade_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trade_head.add_child(trade_spacer)

	_embargo_button = _make_diplomacy_button("贸易禁运", _on_embargo_pressed)
	trade_head.add_child(_embargo_button)

	# 默认关税倍率行
	var tariff_row := HBoxContainer.new()
	tariff_row.add_theme_constant_override("separation", 6)
	_diplomacy_section.add_child(tariff_row)

	var tariff_lbl := Label.new()
	tariff_lbl.text = "关税倍率"
	tariff_lbl.theme_type_variation = &"PKDossierCaption"
	tariff_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	tariff_row.add_child(tariff_lbl)

	_tariff_value_label = Label.new()
	_tariff_value_label.theme_type_variation = &"PKPaperTag"
	_tariff_value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	tariff_row.add_child(_tariff_value_label)

	_their_tariff_label = Label.new()
	_their_tariff_label.visible = false
	_their_tariff_label.theme_type_variation = &"PKDossierCaption"
	_their_tariff_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	tariff_row.add_child(_their_tariff_label)

	var tariff_spacer := Control.new()
	tariff_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tariff_row.add_child(tariff_spacer)

	_tariff_minus_button = _make_diplomacy_button("-25%", func() -> void: _step_tariff_default(-2500, _tariff_minus_button))
	_tariff_reset_button = _make_diplomacy_button("100%", func() -> void: _set_tariff_default(10000, _tariff_reset_button))
	_tariff_plus_button = _make_diplomacy_button("+25%", func() -> void: _step_tariff_default(2500, _tariff_plus_button))
	tariff_row.add_child(_tariff_minus_button)
	tariff_row.add_child(_tariff_reset_button)
	tariff_row.add_child(_tariff_plus_button)

	# 按物资细调折叠开关（平时收起保持首屏简洁，有覆盖时自动展开）
	_good_tariff_toggle = _make_diplomacy_button("按物资细调", _on_good_tariff_toggle_pressed)
	_good_tariff_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_diplomacy_section.add_child(_good_tariff_toggle)

	_good_tariff_panel = VBoxContainer.new()
	_good_tariff_panel.visible = false
	_good_tariff_panel.add_theme_constant_override("separation", 6)
	_diplomacy_section.add_child(_good_tariff_panel)

	var good_row := HBoxContainer.new()
	good_row.add_theme_constant_override("separation", 6)
	_good_tariff_panel.add_child(good_row)

	_good_select = OptionButton.new()
	_good_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_good_select.custom_minimum_size = Vector2(96, btn_h)
	good_row.add_child(_good_select)

	_good_mult_select = OptionButton.new()
	_good_mult_select.custom_minimum_size = Vector2(78, btn_h)
	for bp in TARIFF_PRESETS_BP:
		_good_mult_select.add_item("%d%%" % int(bp / 100), bp)
	_good_mult_select.selected = 2 # 默认 100%
	good_row.add_child(_good_mult_select)

	_good_apply_button = _make_diplomacy_button("应用", _on_good_tariff_apply_pressed)
	good_row.add_child(_good_apply_button)

	_good_overrides_box = VBoxContainer.new()
	_good_overrides_box.visible = false
	_good_overrides_box.add_theme_constant_override("separation", 4)
	_good_tariff_panel.add_child(_good_overrides_box)


func _make_diplomacy_button(label_text: String, handler: Callable) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, _diplo_button_height())
	btn.theme_type_variation = &"PKDossierLink"
	btn.pressed.connect(handler)
	UIAnimation.bind_tactile_button(btn)
	return btn


func _configure_treaty_button(btn: Button, active: bool, active_label: String,
		confirm_key: String, confirm_label: String, propose_label: String,
		accept_ev: Dictionary, accept_tip: String, active_tip: String,
		at_war: bool, handle: int) -> void:
	if active:
		btn.disabled = false
		btn.text = confirm_label if (not confirm_key.is_empty() and _is_diplo_armed(confirm_key, handle)) else active_label
		btn.tooltip_text = active_tip
		return
	var reason := String(accept_ev.get("reason", ""))
	var hard_blocked := at_war or reason in ["at_war", "embargo_active", "recent_breach"]
	var accepted := bool(accept_ev.get("accepted", false))
	btn.disabled = hard_blocked
	if hard_blocked:
		btn.text = propose_label
	else:
		btn.text = "%s · %s" % [propose_label, "可签" if accepted else "拒"]
	btn.tooltip_text = accept_tip


func _apply_diplomacy_section(sheet: Dictionary) -> void:
	if _diplomacy_section == null:
		return
	var dip := _as_dict(sheet.get("diplomacy", null))
	var handle := int(sheet.get("handle", 0))
	if not bool(dip.get("available", false)) or handle == 0:
		_diplomacy_section.visible = false
		return
	_diplomacy_section.visible = true
	var at_war := String(_as_dict(sheet.get("relation", null)).get("state", "")) == "war"
	var op := int(dip.get("opinion", 0))
	var tier := String(dip.get("opinion_tier", "中立"))
	_opinion_badge.text = "%s %s" % [tier, String(dip.get("opinion_text", "0"))]
	var op_color := UITokens.DOSSIER_VERDIGRIS if op >= 20 \
		else (UITokens.DOSSIER_OXBLOOD if op <= -20 else UITokens.DOSSIER_INK)
	_opinion_badge.add_theme_color_override("font_color", op_color)
	if _opinion_bar != null and _opinion_bar_value != op:
		_opinion_bar_value = op
		_opinion_bar.queue_redraw()
	var tags: Array = dip.get("tags", [])
	_treaty_tags_label.visible = not tags.is_empty()
	_treaty_tags_label.text = " · ".join(tags) if not tags.is_empty() else ""
	var factors_text := String(dip.get("factors_text", ""))
	_opinion_factors_label.visible = not factors_text.is_empty()
	_opinion_factors_label.text = factors_text

	var open_borders := bool(dip.get("open_borders", false))
	var nap := bool(dip.get("non_aggression", false))
	var alliance := bool(dip.get("alliance", false))
	var embargo_us := bool(dip.get("embargo_by_us", false))

	_configure_treaty_button(_open_borders_button, open_borders,
		"取消开放边境", "", "", "开放边境",
		_as_dict(dip.get("accept_open_borders", null)),
		String(dip.get("accept_open_borders_text", "提议双方开放边境")),
		"取消双方军队过境许可（境内驻军享有 90 日撤军期）", at_war, handle)

	_configure_treaty_button(_non_aggression_button, nap,
		"撕毁互不侵犯", "break_nap", "确认撕约", "互不侵犯",
		_as_dict(dip.get("accept_non_aggression", null)),
		String(dip.get("accept_non_aggression_text", "提议缔结 10 年互不侵犯条约")),
		"撕毁后需冷却 1 年方可宣战并大幅降低好感", at_war, handle)

	_configure_treaty_button(_alliance_button, alliance,
		"解除同盟", "break_alliance", "确认解盟", "结盟",
		_as_dict(dip.get("accept_alliance", null)),
		"%s\n一方交战时另一方自动向敌方宣战（共同盟友除外）" % String(dip.get("accept_alliance_text", "提议结盟")),
		"解除同盟关系并降低好感", at_war, handle)

	if embargo_us:
		_embargo_button.text = "解除禁运"
		_embargo_button.tooltip_text = "恢复本国与该国的双边跨国贸易"
	else:
		_embargo_button.text = "确认禁运" if _is_diplo_armed("impose_embargo", handle) else "贸易禁运"
		_embargo_button.tooltip_text = "切断本国与该国的所有跨国贸易并降低好感"

	var default_bp := int(dip.get("tariff_default_bp", 10000))
	_tariff_value_label.text = "%d%%" % int(round(float(default_bp) / 100.0))
	var their_pct := int(dip.get("their_tariff_default_percent", 100))
	_their_tariff_label.visible = their_pct != 100
	if _their_tariff_label.visible:
		_their_tariff_label.text = "对方对我 %d%%" % their_pct
	_tariff_minus_button.disabled = default_bp <= 0
	_tariff_plus_button.disabled = default_bp >= 50000
	_tariff_reset_button.disabled = default_bp == 10000

	var catalog: Array = _as_array(dip.get("good_catalog", []))
	if catalog.size() != _good_catalog_cache.size():
		_good_catalog_cache = catalog
		_good_select.clear()
		for item_v in catalog:
			var item := _as_dict(item_v)
			_good_select.add_item(String(item.get("name", "")), int(item.get("id", -1)))
	var has_goods := _good_select.item_count > 0
	var overrides: Array = _as_array(dip.get("tariff_good_overrides", []))
	_good_tariff_toggle.visible = has_goods
	if has_goods:
		var count_suffix := " (%d)" % overrides.size() if not overrides.is_empty() else ""
		_good_tariff_toggle.text = ("收起物资细调" if _good_tariff_expanded else "按物资细调") + count_suffix
	var show_panel := has_goods and (_good_tariff_expanded or not overrides.is_empty())
	_good_tariff_panel.visible = show_panel
	_good_overrides_box.visible = not overrides.is_empty()
	if _changed("good_overrides_%d" % handle, overrides):
		for child in _good_overrides_box.get_children():
			child.queue_free()
		for ov_v in overrides:
			var ov := _as_dict(ov_v)
			var gid := int(ov.get("good_id", -1))
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 6)
			var lbl := Label.new()
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.theme_type_variation = &"PKDossierCaption"
			lbl.text = "%s · %s" % [String(ov.get("name", "")), String(ov.get("percent_text", "100%"))]
			line.add_child(lbl)
			var clr := _make_diplomacy_button("清除", func() -> void: _clear_good_tariff(gid))
			line.add_child(clr)
			_good_overrides_box.add_child(line)


func _on_good_tariff_toggle_pressed() -> void:
	_good_tariff_expanded = not _good_tariff_expanded
	_refresh_countries()


func _submit_diplomacy(command_id: StringName, args: Dictionary, ok_text: String, btn: Button) -> void:
	if _player_controller == null or not _player_controller.has_method("request_command"):
		_flash("外交指令暂不可用。", true)
		return
	var result: Dictionary = _player_controller.request_command(command_id, args)
	if bool(result.get("ok", false)):
		_flash(ok_text, false)
		if btn != null:
			UIAnimation.stamp_confirm(btn)
			preload("res://scripts/ui/ui_audio_feedback.gd").play_for(btn, &"confirm")
		_vm.invalidate_diplomacy_cache()
		_refresh_countries()
	else:
		_flash(String(result.get("message", "外交操作未能生效。")), true)
		if btn != null:
			UIAnimation.reject_shake(btn)
			preload("res://scripts/ui/ui_audio_feedback.gd").play_for(btn, &"close")


## 后台执行后的结果。受理成功只表示次日会执行，被拒必须明确告诉玩家。
func apply_command_settled(id: StringName, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		var action: String = {&"diplomacy.open_borders": "开放边境", &"diplomacy.non_aggression": "互不侵犯",
			&"diplomacy.alliance": "结盟", &"diplomacy.embargo": "禁运"}.get(id, "关税")
		_flash("%s未成：%s" % [action, String(result.get("message", "对方没有接受。"))], true)
	_vm.invalidate_diplomacy_cache()
	if is_node_ready() and _vm.available() and _chapter == "countries":
		_refresh_countries()


func _current_sheet_handle() -> int:
	return int(_as_dict(_countries.get("sheet", null)).get("handle", 0))


func _current_sheet_diplomacy() -> Dictionary:
	return _as_dict(_as_dict(_countries.get("sheet", null)).get("diplomacy", null))


func _on_open_borders_pressed() -> void:
	var handle := _current_sheet_handle()
	if handle == 0:
		return
	var active := bool(_current_sheet_diplomacy().get("open_borders", false))
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_OPEN_BORDERS,
		{"target": handle, "enabled": not active},
		"已提交取消开放边境（次日生效）" if active else "已提议开放边境（次日生效）",
		_open_borders_button)


func _on_non_aggression_pressed() -> void:
	var handle := _current_sheet_handle()
	if handle == 0:
		return
	var active := bool(_current_sheet_diplomacy().get("non_aggression", false))
	if active and not _arm_or_confirm_diplo("break_nap", handle,
			"再次点击「确认撕约」以撕毁互不侵犯条约（1 年内不可宣战并降低好感）。"):
		return
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_NON_AGGRESSION,
		{"target": handle, "enabled": not active},
		"已提交撕毁互不侵犯条约（次日生效）" if active else "已提议互不侵犯条约（次日生效）",
		_non_aggression_button)


func _on_alliance_pressed() -> void:
	var handle := _current_sheet_handle()
	if handle == 0:
		return
	var active := bool(_current_sheet_diplomacy().get("alliance", false))
	if active and not _arm_or_confirm_diplo("break_alliance", handle,
			"再次点击「确认解盟」以解除同盟关系（将降低双方好感）。"):
		return
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_ALLIANCE,
		{"target": handle, "enabled": not active},
		"已提交解除同盟（次日生效）" if active else "已提议结盟（次日生效）",
		_alliance_button)


func _on_embargo_pressed() -> void:
	var handle := _current_sheet_handle()
	if handle == 0:
		return
	var active := bool(_current_sheet_diplomacy().get("embargo_by_us", false))
	if not active and not _arm_or_confirm_diplo("impose_embargo", handle,
			"再次点击「确认禁运」以切断与该国的跨国贸易（将降低好感）。"):
		return
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_EMBARGO,
		{"target": handle, "enabled": not active},
		"已提交解除贸易禁运（次日生效）" if active else "已提交实施贸易禁运（次日生效）",
		_embargo_button)


func _step_tariff_default(delta_bp: int, btn: Button = null) -> void:
	var cur := int(_current_sheet_diplomacy().get("tariff_default_bp", 10000))
	_set_tariff_default(clampi(cur + delta_bp, 0, 50000), btn)


func _set_tariff_default(mult_bp: int, btn: Button = null) -> void:
	var handle := _current_sheet_handle()
	if handle == 0:
		return
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_TARIFF_DEFAULT,
		{"target": handle, "mult_bp": clampi(mult_bp, 0, 50000)},
		"双边关税倍率已设为 %d%%（次日生效）" % int(round(float(mult_bp) / 100.0)),
		btn if btn != null else _tariff_reset_button)


func _on_good_tariff_apply_pressed() -> void:
	var handle := _current_sheet_handle()
	if handle == 0 or _good_select.item_count <= 0:
		return
	var good_id := _good_select.get_selected_id()
	var mult_bp := _good_mult_select.get_selected_id()
	if good_id < 0:
		return
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_TARIFF_GOOD,
		{"target": handle, "good": good_id, "mult_bp": mult_bp},
		"已设定单物资关税倍率 %d%%（次日生效）" % int(round(float(mult_bp) / 100.0)),
		_good_apply_button)


func _clear_good_tariff(good_id: int) -> void:
	var handle := _current_sheet_handle()
	if handle == 0 or good_id < 0:
		return
	_submit_diplomacy(
		PlayerCommandValidationScript.COMMAND_DIPLOMACY_TARIFF_GOOD,
		{"target": handle, "good": good_id, "mult_bp": -1},
		"已清除该物资的专属关税倍率（次日生效）",
		null)

static func _as_dict(value) -> Dictionary: return value if value is Dictionary else {}
static func _as_array(value) -> Array: return value if value is Array else []
