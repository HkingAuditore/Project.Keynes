extends PanelContainer
class_name TechnologyDetailCard

const RelationRowScene := preload("res://scenes/ui/technology_relation_row.tscn")
const TechnologyEffectTextScript := preload(
	"res://scripts/ui/components/technology_effect_text.gd")

signal enqueue_requested(index: int)
signal remove_requested(index: int)
signal target_cells_requested(cells: PackedInt32Array)
signal technology_jump_requested(index: int)

const STATE_NAMES := ["未知", "已知但未就绪", "可研究", "研究队列中", "即将完成", "已掌握"]
const UIAudioFeedback = preload("res://scripts/ui/ui_audio_feedback.gd")

var _index := -1
var _state := 0
var _submitted := false
var _accent: Color = UITokens.ACCENT
var _header_icon: IconBadge
var _name: Label
var _state_label: Label
var _summary: Label
var _chips: TechnologyFactSheet
var _gauge: TechnologyProgressBlock
var _condition_title: Button
signal subject_requested(kind: String, id: String, source: Button)

var subjects := {}
var _shown := -2
var _conditions: VBoxContainer
var _effect_title: Button
var _effects: InsightList
var _preview_rows: Array = []
var _expanded_stats := {}
var _snowball_title: Label
var _snowball_list: InsightList
var _territory_button: Button
var _territory_cells := PackedInt32Array()
var _body: VBoxContainer
var _detail_block: VBoxContainer
var _prerequisite_title: Label
var _prerequisites: VBoxContainer
var _hard_successor_title: Button
var _hard_successors: VBoxContainer
var _branch_successor_title: Label
var _branch_successors: VBoxContainer
var _application_title: Label
var _applications: VBoxContainer
var _action: Button
var _placeholder: Label
var _scroll: ScrollContainer


func _ready() -> void:
	if _body != null:
		return
	_body = get_node_or_null("%Body") as VBoxContainer
	_header_icon = get_node_or_null("%HeaderIcon") as IconBadge
	_name = get_node_or_null("%NameLabel") as Label
	_state_label = get_node_or_null("%StateLabel") as Label
	_placeholder = get_node_or_null("%Placeholder") as Label
	_detail_block = get_node_or_null("%DetailBlock") as VBoxContainer
	_summary = get_node_or_null("%Summary") as Label
	_chips = get_node_or_null("%Chips") as TechnologyFactSheet
	_gauge = get_node_or_null("%Gauge") as TechnologyProgressBlock
	_condition_title = get_node_or_null("%ConditionTitle") as Button
	_conditions = get_node_or_null("%Conditions") as VBoxContainer
	_effect_title = get_node_or_null("%EffectTitle") as Button
	_effects = get_node_or_null("%Effects") as InsightList
	_snowball_title = get_node_or_null("%SnowballTitle") as Label
	_snowball_list = get_node_or_null("%SnowballList") as InsightList
	_territory_button = get_node_or_null("%TerritoryMatchButton") as Button
	_prerequisite_title = get_node_or_null("%PrerequisiteTitle") as Label
	_prerequisites = get_node_or_null("%Prerequisites") as VBoxContainer
	_hard_successor_title = get_node_or_null("%HardSuccessorTitle") as Button
	_hard_successors = get_node_or_null("%HardSuccessors") as VBoxContainer
	_branch_successor_title = get_node_or_null("%BranchSuccessorTitle") as Label
	_branch_successors = get_node_or_null("%BranchSuccessors") as VBoxContainer
	_application_title = get_node_or_null("%ApplicationTitle") as Label
	_applications = get_node_or_null("%Applications") as VBoxContainer
	_action = get_node_or_null("%Action") as Button
	_scroll = get_node_or_null("Column/Scroll") as ScrollContainer
	if _body == null or _header_icon == null or _name == null \
			or _state_label == null or _placeholder == null \
			or _detail_block == null or _chips == null or _gauge == null \
			or _summary == null or _conditions == null or _condition_title == null \
			or _effect_title == null \
			or _effects == null or _prerequisite_title == null \
			or _prerequisites == null or _hard_successor_title == null \
			or _hard_successors == null or _branch_successor_title == null \
			or _branch_successors == null or _application_title == null \
			or _applications == null or _action == null:
		push_error("TechnologyDetailCard 必须通过 technology_detail_card.tscn 实例化。")
		return
	_header_icon.set_semantic(&"country.technology", UITokens.DOSSIER_UMBER)
	_snowball_list.item_activated.connect(_toggle_contribution)
	_action.pressed.connect(_on_action_pressed)
	for title in [_effect_title, _condition_title, _hard_successor_title]:
		title.theme_type_variation = &"PKDossierSection"
		title.add_theme_font_size_override("font_size", 17)
		for color in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
			title.add_theme_color_override(color, UITokens.DOSSIER_UMBER)
		title.toggled.connect(_apply_folds)
	_conditions.subject_requested.connect(subject_requested.emit)
	_conditions.item_activated.connect(_on_condition_item_activated)
	if _territory_button != null:
		_territory_button.pressed.connect(_on_territory_pressed)
		UIAnimation.bind_tactile_button(_territory_button)
	show_empty()


func _on_condition_item_activated(item: Dictionary) -> void:
	var target_index := int(item.get("target_index", -1))
	if target_index >= 0:
		technology_jump_requested.emit(target_index)


func show_empty() -> void:
	if _body == null:
		_ready()
	_shown = -2
	_index = -1
	_state = 0
	_submitted = false
	_header_icon.set_semantic(&"country.technology", UITokens.DOSSIER_INK_MUTED)
	_name.text = "科技详情"
	_state_label.text = "尚未选择"
	_state_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	_placeholder.visible = true
	_placeholder.text = "选择科技以查看详情"
	_detail_block.visible = false
	_action.visible = false


func show_unknown(condition_items: Array = [], state: int = 0, node_index: int = -1) -> void:
	if _body == null:
		_ready()
	_index = -1
	_state = 0
	_submitted = false
	_header_icon.set_semantic(&"technology.state.unknown", UITokens.DOSSIER_INK_MUTED)
	_header_icon.tooltip_text = ""
	_name.text = "未知科技"
	_state_label.text = STATE_NAMES[clampi(state, 0, 1)]
	_state_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	_placeholder.visible = false
	_placeholder.text = ""
	_detail_block.visible = true
	for child in _detail_block.get_children():
		child.visible = child == _condition_title or child == _conditions
	_condition_title.text = "发现与研究条件"
	_condition_title.visible = not condition_items.is_empty()
	_conditions.visible = not condition_items.is_empty()
	var changed := _shown != node_index
	_shown = node_index
	_conditions.set_items(condition_items, subjects, changed)
	if changed:
		_scroll.scroll_vertical = 0
		_condition_title.set_pressed_no_signal(true)
	_apply_folds()
	_action.visible = false


## A retired era token that an older save still carries in a research queue.
## It is no longer researchable, so the only offered action is removal.
func show_retired_queued(index: int, definition: Dictionary) -> void:
	show_unknown([])
	_index = index
	_state = 3
	_header_icon.set_semantic(&"technology.state.locked", UITokens.DOSSIER_INK_MUTED)
	_name.text = String(definition.get("display_name", "已停用的研究项"))
	_state_label.text = "已停用"
	_state_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	_placeholder.visible = false
	_detail_block.visible = false
	_action.visible = true
	_action.disabled = false
	_action.text = "移出研究队列"


func show_technology(index: int, definition: Dictionary, state: int, fraction: float,
		accent: Color, era_name: String, domain_name: String,
		relations: Dictionary) -> void:
	if _body == null:
		_ready()
	var saved_scroll := Vector2i.ZERO
	if _scroll != null:
		saved_scroll = Vector2i(_scroll.scroll_horizontal, _scroll.scroll_vertical)
	var selection_changed := _shown != index
	_shown = index
	_index = index
	_state = state
	_accent = accent
	_placeholder.visible = false
	_detail_block.visible = true
	_chips.visible = true
	for host in [_prerequisites, _hard_successors, _branch_successors, _applications]:
		host.visible = true
	_submitted = false
	_header_icon.set_semantic(IconCatalog.technology_domain_semantic(
		String(definition.get("domain_id", ""))), accent)
	_header_icon.tooltip_text = "%s · %s" % [domain_name, era_name]
	_name.text = String(definition.get("display_name", ""))
	var is_application := _is_application(definition)
	_state_label.text = _application_state_name(state) if is_application \
		else STATE_NAMES[clampi(state, 0, STATE_NAMES.size() - 1)]
	_state_label.add_theme_color_override("font_color", _state_colour(state))
	_chips.set_facts(_facts_for(definition, era_name, domain_name, is_application))
	_gauge.visible = not is_application
	if not is_application:
		_gauge.set_progress(fraction, _progress_caption(definition, fraction, state),
			accent, state)
	var condition_items: Array = relations.get("condition_items", [])
	_condition_title.text = "应用条件" if is_application else "研究条件"
	_condition_title.visible = not condition_items.is_empty()
	_conditions.visible = not condition_items.is_empty()
	_conditions.set_items(condition_items, subjects, selection_changed)
	# 效果排在详情栏最前面：它是玩家「点不点这个科技」的唯一依据，研究条件、
	# 前置科技、后继与应用都退到它下面。最上面那行合并摘要负责一眼扫完，下面
	# 逐条列表负责看清每一项——两者是同一批结构化数据的两种写法，所以数字必须
	# 都出自 presentation 的同一个格式化函数，否则同一张卡会自己打脸（曾经
	# 「种子与繁育观察」的摘要是 +3.8%、列表是 +4%，「地产测绘」的摘要是 +4%、
	# 列表是 +40000%）。
	var summary := String(definition.get("effect_summary", "")).strip_edges()
	var effect_items := _effect_items(definition)
	var note := str(relations.get("council_note", ""))
	var effect := summary if not effect_items.is_empty() else ""
	_summary.text = note + ("\n" if not note.is_empty() and not effect.is_empty() else "") + effect
	_summary.visible = not _summary.text.is_empty()
	_effect_title.text = "启用后效果" if is_application else "掌握后效果"
	_effect_title.visible = not effect_items.is_empty()
	_effects.visible = not effect_items.is_empty()
	_effects.set_items(effect_items)
	var snowball_items: Array = relations.get("snowball_items", [])
	if _snowball_title != null and _snowball_list != null:
		_snowball_title.visible = not snowball_items.is_empty()
		_snowball_list.visible = not snowball_items.is_empty()
		_snowball_list.set_meta("has_items", not snowball_items.is_empty())
		if selection_changed:
			_expanded_stats.clear()
		_preview_rows = snowball_items
		_render_previews()
	_apply_territory_match(relations.get("territory_match", {}))
	_territory_button.set_meta("has_match", _territory_button.visible)
	var prerequisites: Array = relations.get("prerequisites", [])
	if is_application:
		_prerequisite_title.text = "应用所需科技"
	else:
		_prerequisite_title.text = "前置科技"
	_prerequisite_title.visible = not prerequisites.is_empty()
	_fill_relation_rows(_prerequisites, prerequisites)
	var hard_successors: Array = relations.get("hard_successors", [])
	_fill_relation_rows(_hard_successors, hard_successors)
	var branch_successors: Array = relations.get("branch_successors", [])
	_branch_successor_title.visible = not branch_successors.is_empty()
	_fill_relation_rows(_branch_successors, branch_successors)
	var applications: Array = relations.get("applications", [])
	_application_title.visible = not applications.is_empty()
	_fill_relation_rows(_applications, applications)
	if is_application:
		_action.visible = false
	else:
		_apply_action(state)
	_effect_title.visible = not effect_items.is_empty() or not snowball_items.is_empty() or _territory_button.visible
	_condition_title.visible = not condition_items.is_empty() or not prerequisites.is_empty()
	_hard_successor_title.visible = not hard_successors.is_empty() or not branch_successors.is_empty() or not applications.is_empty()
	_hard_successor_title.text = "后续科技与应用"
	if selection_changed:
		_effect_title.set_pressed_no_signal(state >= 2)
		_condition_title.set_pressed_no_signal(state < 2)
		_hard_successor_title.set_pressed_no_signal(state >= 5)
	_apply_folds()
	_restore_scroll.call_deferred(Vector2i.ZERO if selection_changed else saved_scroll)
	if selection_changed and not UIAnimation.reduced_motion():
		UIAnimation.crossfade(_detail_block, UITokens.ANIM_MED)


func _toggle_contribution(item: Dictionary) -> void:
	var index := int(item.get("preview_index", -1))
	if index >= 0:
		_expanded_stats[index] = not _expanded_stats.get(index, false)
		_render_previews()


func _render_previews() -> void:
	var rows := []
	for i in _preview_rows.size():
		var item: Dictionary = _preview_rows[i].duplicate()
		if item.has("contribution"):
			item.preview_index = i
			var expanded := bool(_expanded_stats.get(i, false))
			item.text = ("▾ " if expanded else "▸ ") + String(item.text)
			if expanded:
				item.text += "\n" + String(item.contribution)
		rows.append(item)
	_snowball_list.set_items(rows)


func refresh_conditions(items: Array) -> void:
	_conditions.set_items(items, subjects, false)


func _apply_folds(_pressed := false) -> void:
	for title in [_condition_title, _effect_title, _hard_successor_title]:
		if title.visible:
			title.text = title.text.get_slice("  ·  ", 0) + ("  ·  收起" if title.button_pressed else "  ·  展开")
	_conditions.visible = _condition_title.visible and _condition_title.button_pressed
	if _index < 0:
		return
	_effects.visible = _effect_title.button_pressed and _effect_title.visible
	_snowball_list.visible = _effect_title.button_pressed and _snowball_list.get_meta("has_items", false)
	_snowball_title.visible = _snowball_list.visible
	_territory_button.visible = _effect_title.button_pressed and _territory_button.get_meta("has_match", false)
	_prerequisites.visible = _conditions.visible and _prerequisites.get_child_count() > 0
	_prerequisite_title.visible = _prerequisites.visible
	var opened := _hard_successor_title.visible and _hard_successor_title.button_pressed
	_hard_successors.visible = opened and _hard_successors.get_child_count() > 0
	_branch_successors.visible = opened and _branch_successors.get_child_count() > 0
	_branch_successor_title.visible = _branch_successors.visible
	_applications.visible = opened and _applications.get_child_count() > 0
	_application_title.visible = _applications.visible


# Daily ticks take this path: gauge value, state text and the action button only.
func update_progress(state: int, fraction: float, definition: Dictionary) -> void:
	if _index < 0 or _detail_block == null or not _detail_block.visible:
		return
	var previous_state := _state
	_state = state
	var is_application := _is_application(definition)
	if state != previous_state:
		# Theme overrides re-run theme propagation and layout; daily ticks only
		# move the gauge, so restyle on real state changes.
		_state_label.text = _application_state_name(state) if is_application \
			else STATE_NAMES[clampi(state, 0, STATE_NAMES.size() - 1)]
		_state_label.add_theme_color_override("font_color", _state_colour(state))
	_gauge.visible = not is_application
	if not is_application:
		_gauge.set_progress(fraction, _progress_caption(definition, fraction, state),
			_accent, state)
	# Release the action once the authoritative state actually moves,
	# or once the node is observably queued (state 3) / finished (state >= 4).
	if _submitted and (state != previous_state or state == 3 or state >= 4):
		_submitted = false
	if not _submitted and not is_application:
		_apply_action(state)
	elif is_application:
		_action.visible = false


## Daily schedule line beside the progress bar (ETA or queue position).
func set_schedule(text: String) -> void:
	if _gauge != null:
		_gauge.set_schedule(text)


func schedule_text() -> String:
	return _gauge.schedule_text() if _gauge != null else ""


func _facts_for(definition: Dictionary, era_name: String, domain_name: String,
		is_application: bool) -> Array:
	var facts: Array = [
		{"key": "时代", "value": era_name},
		{"key": "领域", "value": domain_name},
	]
	if is_application:
		facts.append({"key": "类型", "value": "静态应用 · 前置齐备后自动启用"})
		var chain_name := String(definition.get("industry_chain_display_name", ""))
		if not chain_name.is_empty():
			facts.append({"key": "产业链", "value": chain_name})
		var step := int(definition.get("progression_step", 0))
		if step > 0:
			facts.append({"key": "产业步骤", "value": "第 %d 步" % step})
		var traits := PackedStringArray()
		for maturity_name in definition.get("maturity_display_names", PackedStringArray()):
			traits.append(String(maturity_name))
		for role in definition.get("progression_roles", PackedStringArray()):
			traits.append(_progression_role_name(String(role)))
		if not traits.is_empty():
			facts.append({"key": "定位", "value": "、".join(traits)})
	else:
		facts.append({"key": "研究成本", "value": "%s 科技值" % _cost_text(definition)})
	if bool(definition.get("is_era_key", false)):
		facts.append({"key": "类型", "value": "时代关键科技", "accent": UITokens.DOSSIER_OXBLOOD})
	var route_tags: PackedStringArray = definition.get("route_tags", PackedStringArray())
	var route_names: PackedStringArray = definition.get(
		"route_display_names", PackedStringArray())
	var routes := PackedStringArray()
	for route_index in range(route_tags.size()):
		routes.append(String(route_names[route_index]) \
			if route_index < route_names.size() else String(route_tags[route_index]))
	if not routes.is_empty():
		facts.append({"key": "研究路线", "value": "、".join(routes)})
	return facts


func _cost_text(definition: Dictionary) -> String:
	var cost_scaled := maxf(1.0, float(definition.get("cost_points_scaled",
		float(definition.get("cost_points", 0)) * 1000.0)))
	var points := cost_scaled / 1000.0
	if points < 0.1:
		return "<0.1"
	return UITokens.format_compact_number_cn(points, 1)


func _progress_caption(definition: Dictionary, fraction: float, state: int) -> String:
	if state >= 5:
		return "已掌握"
	if state == 4:
		return "研究完成"
	if state <= 1:
		return "尚未开始"
	# Derive from the scaled cost: cost_points is an integer point count and
	# reads 0 for anything cheaper than one point, so a node that still owed
	# research points advertised 「还需 0」.
	var cost_scaled := maxf(1.0, float(definition.get("cost_points_scaled",
		float(definition.get("cost_points", 0)) * 1000.0)))
	var remaining_scaled := maxf(
		0.0, cost_scaled * (1.0 - clampf(fraction, 0.0, 1.0)))
	var remaining := remaining_scaled / 1000.0
	if remaining > 0.0 and remaining < 0.1:
		return "还需 <0.1 科技值"
	return "还需 %s 科技值" % UITokens.format_compact_number_cn(remaining, 1)


func _is_application(definition: Dictionary) -> bool:
	return bool(definition.get("is_application", false)) \
		or String(definition.get("anchor_kind", "")) == "application" \
		or String(definition.get("id", "")).begins_with("app.")


func _application_state_name(state: int) -> String:
	return "应用能力已启用" if state >= 5 else "应用条件未满足"


func _progression_role_name(role: String) -> String:
	match role:
		"mainline": return "主线产业"
		"geographic_specialization": return "地理专门化"
		"institutional_variant": return "制度变体"
		"terminal": return "产业终点"
	return role


## 效果行的唯一实现在 TechnologyEffectText：可研究清单的悬停提示共用同一份，
## 否则两边会各自漏掉不同的效果类别。
func _effect_items(definition: Dictionary) -> Array:
	return TechnologyEffectTextScript.effect_items(definition)


func _fill_relation_rows(host: VBoxContainer, entries: Array) -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
	for entry in entries:
		var data: Dictionary = entry
		var row := RelationRowScene.instantiate() as HBoxContainer
		var marker := row.get_node("Marker") as Label
		var state := int(data.get("state", 0))
		IconButton.apply_to_label(marker, IconCatalog.technology_state_semantic(state), 11)
		marker.add_theme_color_override("font_color", _state_colour(state))
		var label := row.get_node("Label") as Label
		label.text = String(data.get("name", "未知科技"))
		label.add_theme_color_override("font_color",
			UITokens.DOSSIER_INK_SOFT if TechnologyTreeView.presents_state(state) \
			else UITokens.DOSSIER_INK_MUTED)
		host.add_child(row)


func _restore_scroll(saved_scroll: Vector2i) -> void:
	if _scroll == null:
		return
	_scroll.set_deferred("scroll_horizontal", saved_scroll.x)
	_scroll.set_deferred("scroll_vertical", saved_scroll.y)


func _apply_action(state: int) -> void:
	# 按钮只写动作；「为什么不能点」由上方逐条带图标的条件列表回答，禁用原因留在 tooltip。
	_action.tooltip_text = ""
	match state:
		2:
			_action.visible = true
			_action.disabled = false
			_action.text = "加入研究队列"
		3:
			_action.visible = true
			_action.disabled = false
			_action.text = "移出研究队列"
		1:
			_action.visible = true
			_action.disabled = true
			_action.text = "加入研究队列"
			_action.tooltip_text = "研究条件尚未满足"
		_:
			_action.visible = false
			_action.disabled = true


# Keep the action label stable until the research list refreshes.
func mark_submitted() -> void:
	if _action == null:
		return
	_submitted = true
	_action.disabled = true
	if is_inside_tree():
		UIAnimation.stamp_confirm(_action)
		UIAudioFeedback.play_for(_action, &"confirm")


func mark_rejected(message: String) -> void:
	if _action == null:
		return
	_submitted = false
	_action.disabled = _state != 2 and _state != 3
	_action.visible = true
	var trimmed := message.strip_edges()
	_action.text = trimmed if not trimmed.is_empty() else "无法操作"
	_action.tooltip_text = trimmed
	if is_inside_tree():
		UIAnimation.reject_shake(_action)
		UIAudioFeedback.play_for(_action, &"close")


func _on_action_pressed() -> void:
	if _index < 0:
		return
	if _state == 3:
		remove_requested.emit(_index)
		return
	if _state == 2:
		enqueue_requested.emit(_index)


func _apply_territory_match(info: Dictionary) -> void:
	_territory_cells = PackedInt32Array()
	if _territory_button == null:
		return
	if not bool(info.get("territory_known", false)) or not bool(info.get("has_specialization", false)):
		_territory_button.visible = false
		return
	_territory_button.visible = true
	var focus := String(info.get("focus_label", "专长地块"))
	var cnt := int(info.get("count", 0))
	var cells: PackedInt32Array = info.get("cells", PackedInt32Array())
	var resource_only := bool(info.get("resource_only", false))
	if cnt > 0 and not cells.is_empty():
		_territory_cells = cells
		_territory_button.disabled = false
		_territory_button.text = ("资源分布：%s（本国 %d 格）" % [focus, cnt]
			if resource_only else "地图对照：%s（本国 %d 格）" % [focus, cnt])
		_territory_button.tooltip_text = (
			"侧边停靠并在左侧地图高亮本国拥有该资源储量的地块" if resource_only
			else "侧边停靠并在左侧地图高亮契合该科技的本国地块")
	else:
		_territory_button.disabled = true
		_territory_button.text = ("本国尚无资源分布：%s（0 格）" % focus if resource_only
			else "本国尚无契合领土：%s（0 格）" % focus)
		_territory_button.tooltip_text = ("当前领土中暂未发现该资源" if resource_only
			else "当前领土中暂无该科技专长的地形或资源地块")


func _on_territory_pressed() -> void:
	if not _territory_cells.is_empty():
		target_cells_requested.emit(_territory_cells)




func _state_colour(state: int) -> Color:
	match state:
		2:
			return UITokens.DOSSIER_OXBLOOD
		3:
			return UITokens.DOSSIER_SLATE
		4:
			return UITokens.DOSSIER_BRASS.lerp(UITokens.DOSSIER_INK, 0.25)
		5:
			return UITokens.DOSSIER_VERDIGRIS
		_:
			return UITokens.DOSSIER_INK_MUTED
