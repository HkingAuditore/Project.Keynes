extends RefCounted

static func _paint_waiting_guide(host) -> void:
	host._plans.display_branch()
	host._show_preview_cards(true, false, false, false, false)
	if host._directory_mode and host._target_cell >= 0:
		host._state.guide_title.text = "目的地"
		host._state.guide_facts.set_facts([{"id": "target", "title": "前往", "value": host._cell_name(host._target_cell),
			"icon": "system.target", "accent": UITokens.DOSSIER_BRASS}])
		host._state.guide_notes.set_notes([])
		host._state.guide_notes.visible = false
		return
	if host._state.guide_title != null:
		host._state.guide_title.text = "开拓"
	if host._state.guide_facts != null:
		var source_name = host._source_city.text if host._source_city != null and host._source_filter >= 0 else "待选"
		host._state.guide_facts.set_facts([
			{"id": "source", "title": "出发", "value": source_name,
				"subtitle": "", "icon": "metric.territory",
				"accent": UITokens.DOSSIER_VERDIGRIS},
			{"id": "family", "title": "世家", "value": "待选",
				"subtitle": "", "icon": "family.house",
				"accent": UITokens.DOSSIER_BRASS},
			{"id": "target", "title": "目的地", "value": host._cell_name(host._target_cell) if host._target_cell >= 0 else "待选",
				"subtitle": "", "icon": "system.target",
				"accent": UITokens.DOSSIER_BRASS},
		])
	if host._state.guide_notes != null:
		host._state.guide_notes.set_notes([])
		host._state.guide_notes.visible = false


static func _paint_identity_card(host, quote: Dictionary, branch: Dictionary, hovering: bool,
		traits: Dictionary, effects: Dictionary) -> void:
	host._show_preview_cards(false, true, host._state.route_block.visible if host._state.route_block != null else false, true, true)
	host._pulse_identity_card(hovering)
	var maximum = float(quote.get("maximum_population", 0))
	var people := int(branch.get("populations", quote.get("population", 0)))
	var prestige_value: Variant = branch.get("prestige_levels", quote.get("prestige_level", 0))
	var prestige_number = float(prestige_value) if typeof(prestige_value) in [TYPE_INT, TYPE_FLOAT] else 0.0
	var buildings = str(branch.get("owned_buildings", quote.get("owned_buildings", "—")))
	var city_index = host._source_city.get_item_index(int(quote.get("source_cell", host._source_filter)))
	var city_name = host._source_city.get_item_text(city_index) if city_index >= 0 else host._cell_name(int(quote.get("source_cell", -1)))
	city_name = host._plans.source_city(quote, city_name)
	var caravan := int(quote.get("family_handle", 0)) == 0
	if host._state.preview_crest != null:
		host._state.preview_crest.set_semantic(
			&"population.crowd" if caravan else (&"family.workspace.crest" if prestige_number >= 1.0 else &"family.house"),
			UITokens.DOSSIER_VERDIGRIS if caravan else (UITokens.DOSSIER_OXBLOOD if prestige_number >= 3.0 else UITokens.DOSSIER_BRASS))
	# IconBadge.set_semantic also shows the fallback. Resolve the branch last.
	host._plans.preview_seal(quote)
	if host._state.preview_origin != null:
		if not quote.has("maximum_population"):
			host._state.preview_origin.text = "%s · 等待报价" % city_name
			host._state.preview_origin.tooltip_text = host._state.preview_origin.text
		elif caravan:
			host._state.preview_origin.text = "%s · 平民移民" % city_name
			host._state.preview_origin.tooltip_text = "%s · 平民移民 · 可移 %s 人" % [
				city_name, UITokens.format_compact_number_cn(maximum, 0)]
		else:
			var meta := PackedStringArray([String(city_name)])
			if prestige_number > 0.0:
				meta.append("威望 %d" % int(prestige_number))
			if buildings != "—":
				meta.append("产业 %s" % buildings)
			host._state.preview_origin.text = " · ".join(meta)
			host._state.preview_origin.tooltip_text = host._state.preview_origin.text
	if host._state.preview_state_pill != null:
		host._state.preview_state_pill.text = ""
		host._state.preview_state_pill.visible = false
	host._paint_quick_read(traits, effects if not effects.is_empty() else traits)
	var quick_read := host.get_node_or_null("%PreviewQuickRead") as Control
	if quick_read != null:
		var traits_pending := _is_read_pending(traits)
		var eff_dict := effects if not effects.is_empty() else traits
		var effects_pending := _is_read_pending(eff_dict) or traits_pending
		var has_traits := not (traits.get("display_names", PackedStringArray()) as PackedStringArray).is_empty()
		var has_effects := not (eff_dict.get("effect_display_names", PackedStringArray()) as PackedStringArray).is_empty()
		host._plans.display_branch(quote if has_effects and not effects_pending and eff_dict.get("branch_read_ok", true) else {})
		quick_read.visible = not caravan and (traits_pending or effects_pending or has_traits or has_effects)
	if host._state.preview_facts != null:
		host._state.preview_facts.visible = false
		host._state.preview_facts.set_facts([])
	if host._preview_meters != null:
		host._preview_meters.set_meters([])


static func _is_read_pending(snapshot: Dictionary) -> bool:
	if bool(snapshot.get("ok", false)):
		return false
	return bool(snapshot.get("read_view_pending", false)) \
		or bool(snapshot.get("pending", false)) \
		or bool(snapshot.get("busy", false)) \
		or String(snapshot.get("reason", "")) in ["read_view_pending", "economy_read_view_pending"]


static func _is_preview_pending(preview: Dictionary) -> bool:
	if bool(preview.get("read_view_pending", false)) or bool(preview.get("availability_pending", false)) or _is_read_pending(preview):
		return true
	var traits: Variant = preview.get("traits", {})
	if traits is Dictionary and _is_read_pending(traits as Dictionary):
		return true
	var effects: Variant = preview.get("effects", {})
	if effects is Dictionary and _is_read_pending(effects as Dictionary):
		return true
	return false


static func _paint_quick_read(host, traits: Dictionary, effects: Dictionary) -> void:
	if host._state.preview_trait_summary == null or host._state.preview_effect_summary == null:
		return
	var traits_pending := _is_read_pending(traits)
	var effects_pending := _is_read_pending(effects) or traits_pending
	var trait_names: PackedStringArray = traits.get("display_names", PackedStringArray())
	var trait_descriptions: PackedStringArray = traits.get("descriptions", PackedStringArray())
	var trait_parts = PackedStringArray()
	for index in mini(trait_names.size(), 2):
		var trait_name = String(trait_names[index]).strip_edges()
		if not trait_name.is_empty():
			trait_parts.append("[b]%s[/b]" % _bbcode_escape(trait_name))
	if trait_names.size() > 2:
		trait_parts.append("[color=#%s]另 %d 项[/color]" % [
			UITokens.DOSSIER_INK_MUTED.to_html(false), trait_names.size() - 2])
	var empty_trait_label := "家风：读取中…" if traits_pending else "家风：无"
	host._state.preview_trait_summary.text = "  ·  ".join(trait_parts) if not trait_parts.is_empty() \
		else "[color=#%s]%s[/color]" % [UITokens.DOSSIER_INK_MUTED.to_html(false), empty_trait_label]
	var trait_tooltip = PackedStringArray()
	for index in trait_names.size():
		var description = String(trait_descriptions[index]).strip_edges() \
			if index < trait_descriptions.size() else ""
		trait_tooltip.append("%s：%s" % [String(trait_names[index]), description])
	host._state.preview_trait_summary.tooltip_text = "\n".join(trait_tooltip)

	var effect_names: PackedStringArray = effects.get("effect_display_names", PackedStringArray())
	var effect_copy: PackedStringArray = effects.get("effect_current_descriptions",
		effects.get("effect_descriptions", PackedStringArray()))
	var effect_parts := PackedStringArray()
	var tiers: Array = effects.get("effect_prestige_descriptions", [])
	var branch_names: PackedStringArray = effects.get("branch_effect_names", effect_names)
	var level := int(effects.get("branch_prestige_level", effects.get("prestige_level", 0)))
	for index in effect_names.size():
		var label := String(effect_names[index])
		var current := _compact_effect_text(effect_copy[index]) if index < effect_copy.size() else ""
		var statements := _tier_statements(tiers, index)
		var state := ""
		if not effects.get("branch_read_ok", true):
			state = "状态待确认"
		elif not branch_names.has(label):
			state = "当地未生效"
		elif level <= 0 and not statements.is_empty():
			state = effects.get("base_by_name", {}).get(label, "威望Ⅰ解锁")
		var summary := _tier_sentence(statements, level if state.is_empty() else 1)
		if summary.is_empty(): summary = _clean_effect_copy(current)
		var line := "[b]%s[/b]" % _bbcode_escape(label)
		if not state.is_empty(): line += " · " + state
		if not summary.is_empty(): line += "  " + _highlight_effect_metrics(summary)
		effect_parts.append(line)
	var empty_effect_label := "效果：读取中…" if effects_pending else "效果：无"
	host._state.preview_effect_summary.text = "\n".join(effect_parts) if not effect_parts.is_empty() \
		else "[color=#%s]%s[/color]" % [UITokens.DOSSIER_INK_MUTED.to_html(false), empty_effect_label]
	host._state.preview_effect_summary.tooltip_text = host._state.preview_effect_summary.get_parsed_text()


static func _pulse_identity_card(host, hovering: bool) -> void:
	if host._state.identity_card == null or not hovering or UIAnimation.reduced_motion():
		return
	if host._state.identity_pulse_tween != null and host._state.identity_pulse_tween.is_valid():
		host._state.identity_pulse_tween.kill()
	host._state.identity_card.modulate = Color(1.035, 1.02, 0.975, 1.0)
	host._state.identity_pulse_tween = host.create_tween()
	host._state.identity_pulse_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	host._state.identity_pulse_tween.tween_property(host._state.identity_card, "modulate", Color.WHITE, 0.16)


## 偏好只回答「这门风最在乎什么」：未解锁的目标不进榜，其余按偏离中性值
## 的大小取前几项。整本建筑目录铺成纸签时玩家读不出任何决策信息。
const PREFERENCE_LIMIT := 5


static func _paint_trait_card(host, traits: Dictionary) -> void:
	var rows := _trait_rows(traits)
	if host._state.trait_rows != null:
		host._state.trait_rows.set_rows(rows)
	if host._state.traits_block != null:
		host._state.traits_block.visible = not rows.is_empty() and host._state.family_details_expanded
	if host._state.traits_head != null:
		host._state.traits_head.visible = not rows.is_empty()
	# 开拓面板不展开单建筑行为偏好榜（避免通配家风刷屏与目录噪音），完整偏好归家族档案页。
	if host._state.pref_rows != null:
		host._state.pref_rows.set_rows([])
		host._state.pref_rows.visible = false
	var pref_kicker = host.get_node_or_null("%PrefKicker") as Label
	if pref_kicker != null:
		pref_kicker.visible = false
		pref_kicker.text = ""


static func _trait_rows(traits: Dictionary) -> Array:
	var names: PackedStringArray = traits.get("display_names", PackedStringArray())
	var descriptions: PackedStringArray = traits.get("descriptions", PackedStringArray())
	var core: PackedByteArray = traits.get("core", PackedByteArray())
	var rows: Array = []
	for index in range(names.size()):
		var label := String(names[index]).strip_edges()
		if label.is_empty():
			continue
		var description := String(descriptions[index]).strip_edges() \
			if index < descriptions.size() else ""
		var factor = FamilyBuffCopy.trait_factor_percent(description)
		var badges: Array[Dictionary] = FamilyBuffCopy.extract_trait_badges(description)
		var readout = str(badges[0].get("text", "")).strip_edges() if not badges.is_empty() else ""
		if readout.is_empty() and factor > 100.0:
			readout = "+%.0f%%" % (factor - 100.0)
		rows.append({
			"id": "trait-%d" % index,
			"title": "核心 · %s" % label if index < core.size() and core[index] != 0 else label,
			"value": readout,
			"detail": description,
			"bar_ratio": clampf(factor / 200.0, 0.0, 1.0),
			"accent": UITokens.RISK if index < core.size() and core[index] != 0 \
				else UITokens.WARN,
		})
	if not rows.is_empty():
		return rows
	if _is_read_pending(traits):
		return [{"id": "trait-pending", "title": "家风读取中…", "value": "",
			"detail": "", "bar_ratio": -1.0, "accent": UITokens.DOSSIER_INK_MUTED}]
	if traits.is_empty():
		return []
	# 家族确实存在但还没有成形门风：给一行说明，而不是留一个空标题。
	return [{"id": "trait-none", "title": "尚未形成家风", "value": "",
		"detail": "这支家族还没有可记录的家风特性。", "bar_ratio": -1.0,
		"accent": UITokens.DOSSIER_INK_MUTED}]


static func _preference_rows(traits: Dictionary) -> Dictionary:
	var source: Array = traits.get("behavior_rows", [])
	var seen := {}
	var visible: Array = []
	var locked := 0
	for raw in source:
		var row: Dictionary = raw
		var row_id := String(row.get("id", ""))
		if row_id.is_empty():
			row_id = "%d:%s" % [int(row.get("axis", 0)), String(row.get("name", ""))]
		# 同一目标可能被两条门风各登记一次（例如都写了「全部建筑」）：
		# 榜上只留一次，否则前十项会被同一种建筑占满。
		if seen.has(row_id):
			continue
		seen[row_id] = true
		# Fail-closed：科技可用性尚未确认或明确未解锁时，一律不放行显示。
		if not bool(row.get("availability_known", false)) or not bool(row.get("available", false)):
			locked += 1
			continue
		visible.append(row)
	visible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var left := float(a.get("deviation", 0.0))
		var right := float(b.get("deviation", 0.0))
		# 同权重的目标很多（通配门风会把整本目录展开成同一个权重），
		# 用稳定 id 兜底，日刷新时榜上不会来回换人。
		if is_equal_approx(left, right):
			return String(a.get("id", "")) < String(b.get("id", ""))
		return left > right)
	var rows: Array = []
	for index in range(mini(PREFERENCE_LIMIT, visible.size())):
		rows.append(_preference_row(visible[index], index))
	var names: PackedStringArray = traits.get(
		"behavior_selector_display_names", PackedStringArray())
	if rows.is_empty() and source.is_empty():
		# 旧快照只有名称列：仍然只列前几项，不编造权重与可用性。
		for index in range(mini(PREFERENCE_LIMIT, names.size())):
			rows.append({"id": "pref-name-%d" % index, "title": String(names[index]),
				"value": "", "detail": "", "bar_ratio": -1.0,
				"accent": UITokens.DOSSIER_BRASS})
	var total := seen.size() if not source.is_empty() else names.size()
	return {"rows": rows, "shown": rows.size(), "locked": locked,
		"hidden": maxi(0, total - rows.size())}


static func _preference_row(row: Dictionary, index: int) -> Dictionary:
	var percent := float(row.get("factor_percent", 100.0))
	var delta := String(row.get("delta_text", "")).strip_edges()
	if delta.is_empty():
		var signed := percent - 100.0
		delta = "%s%.0f%%" % ["+" if signed >= 0.0 else "−", absf(signed)]
	var axis := int(row.get("axis", 0))
	return {
		"id": String(row.get("id", "pref-%d" % index)),
		"title": "%s · %s" % [FamilyBuffCopy.axis_short_label(axis),
			String(row.get("name", "偏好"))],
		"value": delta,
		"detail": "",
		"bar_ratio": clampf(percent / 200.0, 0.0, 1.0),
		"accent": UITokens.DOSSIER_VERDIGRIS if percent >= 100.0 else UITokens.RISK,
	}


static func _preference_caption(preferences: Dictionary) -> String:
	var shown := int(preferences.get("shown", 0))
	var hidden := int(preferences.get("hidden", 0))
	var locked := int(preferences.get("locked", 0))
	if hidden <= 0:
		return "行为偏好 · %d 项" % shown
	if locked > 0:
		return "行为偏好 · 最显著的 %d 项（另有 %d 项未显示，其中 %d 项未解锁）" % [
			shown, hidden, mini(locked, hidden)]
	return "行为偏好 · 最显著的 %d 项（另有 %d 项未显示）" % [shown, hidden]


static func _paint_effect_card(host, effects: Dictionary) -> void:
	var rows := _effect_rows(effects)
	if host._state.effect_rows != null:
		host._state.effect_rows.set_rows(rows)
	if host._state.effects_block != null:
		host._state.effects_block.visible = not rows.is_empty() and host._state.family_details_expanded
	if host._state.effects_head != null:
		host._state.effects_head.visible = not rows.is_empty() and host._state.family_details_expanded
	if host._state.traits_head != null and not rows.is_empty():
		host._state.traits_head.visible = true


static func _effect_rows(effects: Dictionary) -> Array:
	var names: PackedStringArray = effects.get("effect_display_names", PackedStringArray())
	var tiers: Array = effects.get("effect_prestige_descriptions", [])
	var branch_names: PackedStringArray = effects.get("branch_effect_names", names)
	var current_by_name: Dictionary = effects.get("effect_current_by_name", {})
	var prestige := int(effects.get("branch_prestige_level",
		effects.get("prestige_level", 0)))
	var branch_known := bool(effects.get("branch_read_ok", true))
	var active_rows: Array = []
	var locked_rows: Array = []
	for index in range(names.size()):
		var label := String(names[index]).strip_edges()
		if label.is_empty():
			continue
		var row := _effect_row(label, _tier_statements(tiers, index),
			branch_names.has(label), branch_known, prestige,
			String(current_by_name.get(label, "")), effects.get("base_by_name", {}).get(label, ""))
		if String(row.get("state", "")) in ["base", "active"]:
			active_rows.append(row)
		else:
			locked_rows.append(row)
	var rows: Array = active_rows + locked_rows
	for line in preload("res://scripts/family/family_build_copy.gd").build_lines(effects.get("build", {})):
		rows.push_front({"id":"build-" + line, "title":line, "value":"", "detail":line})
	if not rows.is_empty():
		return rows
	if _is_read_pending(effects):
		return [{"id": "effect-pending", "title": "效果读取中…", "value": "",
			"detail": "", "bar_ratio": -1.0, "accent": UITokens.DOSSIER_INK_MUTED}]
	if not effects.has("effect_display_names") and not effects.has("owned_effect_display_names"):
		# 无家族移民没有效果档案：整段不显示，而不是写一行「暂无」。
		return []
	# 有家族但没有效果：写清楚是「没有」，不要只留一个标题。
	return [{"id": "effect-none", "title": "暂无独特效果", "value": "",
		"detail": "这支家族当前没有已生效的独特效果。", "bar_ratio": -1.0,
		"accent": UITokens.DOSSIER_INK_MUTED}]


## 一条效果：生效的标「已生效」，家族拥有但没到解锁威望或没绑在当地分支的标出档位。
static func _effect_row(label: String, statements: PackedStringArray, bound: bool,
		branch_known: bool, prestige: int, current: String, base_caption: String = "") -> Dictionary:
	var first_tier := _tier_sentence(statements, 1)
	var active_sentence := _tier_sentence(statements, maxi(1, prestige))
	if active_sentence.is_empty():
		active_sentence = _clean_effect_copy(current)
	var rule_state := "locked"
	var status := ""
	var detail := ""
	if not branch_known:
		rule_state = "unknown"
		status = "状态待确认"
		detail = active_sentence if not active_sentence.is_empty() else first_tier
	elif not bound:
		status = "当地未生效"
		detail = _tier_with_prefix(first_tier)
	elif prestige <= 0 and not base_caption.is_empty():
		rule_state = "base" if base_caption == "基础档" else "preview"
		status = base_caption
		detail = first_tier
	elif prestige <= 0:
		status = "未达威望Ⅰ"
		detail = _tier_with_prefix(first_tier)
	else:
		status = "已生效"
		detail = active_sentence
		rule_state = "active"
	if detail.is_empty():
		detail = active_sentence
	return {
		"id": "effect-%s" % label,
		"title": label,
		"value": status,
		"detail": detail,
		"bar_ratio": -1.0,
		"state": rule_state,
		"accent": UITokens.DOSSIER_VERDIGRIS if rule_state in ["base", "active"] else UITokens.DOSSIER_BRASS,
	}


static func _tier_statements(tiers: Array, index: int) -> PackedStringArray:
	if index < 0 or index >= tiers.size():
		return PackedStringArray()
	var value: Variant = tiers[index]
	if value is PackedStringArray:
		return value
	if value is Array:
		return PackedStringArray(value)
	return PackedStringArray()


## Keep trigger, costs and duration intact, including on unpromoted branches.
static func _tier_sentence(statements: PackedStringArray, level: int) -> String:
	if statements.is_empty(): return ""
	return preload("res://scripts/family/family_build_copy.gd").effect_text(
		{"prestige_descriptions":statements}, clampi(level, 1, statements.size()))


static func _tier_with_prefix(sentence: String) -> String:
	return "威望Ⅰ：%s" % sentence if not sentence.is_empty() else ""


static func _clean_effect_copy(value: String) -> String:
	var clean := value.strip_edges()
	if clean.is_empty() or clean.begins_with("当前未达威望"):
		return ""
	return clean


## 家族拥有、但可能还没到解锁威望的效果也要列出来：把「家族拥有」的名单
## 与当地分支的绑定、每一档说明合并成效果区要的形状。
static func _merge_effect_ownership(effects: Dictionary, traits: Dictionary,
		branch: Dictionary, branch_names: PackedStringArray) -> Dictionary:
	var branch_current: PackedStringArray = effects.get("effect_current_descriptions",
		effects.get("effect_descriptions", PackedStringArray()))
	var captions: PackedStringArray = effects.get("base_captions", [])
	var base_by_name := {}
	for i in mini(branch_names.size(), captions.size()):
		if not captions[i].is_empty(): base_by_name[branch_names[i]] = captions[i]
	effects["base_by_name"] = base_by_name
	var current_by_name := {}
	for index in range(mini(branch_names.size(), branch_current.size())):
		current_by_name[String(branch_names[index])] = String(branch_current[index])
	var owned_names: PackedStringArray = traits.get(
		"owned_effect_display_names", PackedStringArray())
	var owned_tiers: Array = traits.get("owned_effect_prestige_descriptions", [])
	var branch_tiers: Array = effects.get("effect_prestige_descriptions", [])
	var tier_by_name := {}
	for index in range(branch_names.size()):
		if index < branch_tiers.size():
			tier_by_name[String(branch_names[index])] = branch_tiers[index]
	for index in range(owned_names.size()):
		var owned_label := String(owned_names[index])
		var existing_tiers: PackedStringArray = tier_by_name.get(
			owned_label, PackedStringArray())
		if not existing_tiers.is_empty() or index >= owned_tiers.size():
			continue
		tier_by_name[owned_label] = owned_tiers[index]
	var merged_names := PackedStringArray()
	var merged_tiers: Array = []
	for index in range(owned_names.size()):
		var owned_label := String(owned_names[index])
		if merged_names.has(owned_label):
			continue
		merged_names.append(owned_label)
		merged_tiers.append(tier_by_name.get(owned_label, PackedStringArray()))
	for index in range(branch_names.size()):
		var branch_label := String(branch_names[index])
		if merged_names.has(branch_label):
			continue
		merged_names.append(branch_label)
		merged_tiers.append(tier_by_name.get(branch_label, PackedStringArray()))
	if not merged_names.is_empty():
		effects["effect_display_names"] = merged_names
		effects["effect_prestige_descriptions"] = merged_tiers
		var merged_current := PackedStringArray()
		for merged_label in merged_names:
			merged_current.append(String(current_by_name.get(merged_label, "")))
		effects["effect_current_descriptions"] = merged_current
	effects["effect_current_by_name"] = current_by_name
	effects["branch_effect_names"] = branch_names
	effects["branch_read_ok"] = bool(effects.get("ok", true))
	effects["branch_prestige_level"] = int(branch.get("prestige_levels",
		effects.get("prestige_level", 0)))
	return effects


static func _preview_party_count(host, quote: Dictionary) -> float:
	if not host._state.preview_hovering and host._population != null and not host._selected_quote.is_empty():
		return float(host._population.value)
	return float(quote.get("maximum_population", 0))


static func _paint_route_card(host, quote: Dictionary) -> void:
	if host._state.route_block == null:
		return
	if host._preview_family <= 0 and host._selected_quote.is_empty():
		return
	host._state.route_block.visible = host._target_cell >= 0
	var route_head := host._state.route_block.get_parent().get_node_or_null("RouteHead") as Control
	if route_head != null:
		route_head.visible = host._state.route_block.visible
	if not host._state.route_block.visible: return
	if host._state.route_ready_pill != null:
		if bool(quote.get("kit_partial", false)) and bool(quote.get("kit_place_buildings", false)):
			host._state.route_ready_pill.text = "先筹备"
		elif bool(quote.get("kit_partial", false)):
			host._state.route_ready_pill.text = "基础物资"
		else:
			host._state.route_ready_pill.text = "可安家"
	if host._state.route_facts != null:
		host._state.route_facts.visible = false
		host._state.route_facts.set_facts([])
	_paint_route_kpi_grid(host, quote)
	var building_badges := _kit_building_badges(quote)
	var profession_badges := _kit_profession_badges(quote)
	if host._state.kit_badges != null:
		host._state.kit_badges.visible = not building_badges.is_empty()
		host._state.kit_badges.set_badges(building_badges)
	var kicker = host.get_node_or_null("%KitKicker") as Label
	if kicker != null:
		kicker.visible = not building_badges.is_empty()
	if host._state.kit_prof_badges != null:
		host._state.kit_prof_badges.visible = not profession_badges.is_empty()
		host._state.kit_prof_badges.set_badges(profession_badges)
	if host._state.kit_prof_kicker != null:
		host._state.kit_prof_kicker.visible = not profession_badges.is_empty()
	if host._state.route_notes != null:
		var notes := _build_kit_readiness_notes(host, quote)
		host._state.route_notes.set_notes(notes)
		host._state.route_notes.visible = not notes.is_empty()


static func _paint_route_kpi_grid(host, quote: Dictionary) -> void:
	var block: VBoxContainer = host._state.route_block
	if block == null:
		return
	var grid := block.get_node_or_null("RouteKpiGrid") as GridContainer
	if grid == null:
		grid = GridContainer.new()
		grid.name = "RouteKpiGrid"
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		block.add_child(grid)
		block.move_child(grid, 0)
	for child in grid.get_children():
		child.queue_free()
	var items: Array[Dictionary] = []
	var days := int(quote.get("travel_days", 0))
	if days > 0:
		items.append({
			"label": "路程", "value": "%d 日" % days,
			"icon": &"family.metric.time", "accent": UITokens.DOSSIER_BRASS,
			"tooltip": "预计行军到达目标地块所需天数",
		})
	var max_pop := int(quote.get("maximum_population", 0))
	if max_pop > 0:
		items.append({
			"label": "可派", "value": "%s 人" % UITokens.format_compact_number_cn(float(max_pop), 0),
			"icon": &"family.metric.population", "accent": UITokens.DOSSIER_OXBLOOD,
			"tooltip": "本次最多可从此分支抽调的人数",
		})
	var supported := int(quote.get("kit_supported_population", 0))
	if supported > 0:
		items.append({
			"label": "承载", "value": "约 %s 人" % UITokens.format_compact_number_cn(float(supported), 0),
			"icon": &"family.metric.buildings", "accent": UITokens.DOSSIER_VERDIGRIS,
			"tooltip": "随行开工建筑建成后预计可承载人口",
		})
	var food_q16 := int(quote.get("kit_food_coverage_q16", 0))
	if food_q16 > 0:
		var pct := mini(999, int(round(float(food_q16) * 100.0 / 65536.0)))
		items.append({
			"label": "口粮", "value": "%d%%" % pct,
			"icon": &"economy.building.food",
			"accent": UITokens.DOSSIER_VERDIGRIS if pct >= 100 else UITokens.WARN,
			"tooltip": "随行携带口粮对行军与安家初期的覆盖率",
		})
	grid.visible = not items.is_empty()
	if items.is_empty():
		return
	const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")
	for item in items:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.tooltip_text = String(item.get("tooltip", ""))
		var accent: Color = item.get("accent", UITokens.DOSSIER_BRASS)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(UITokens.DOSSIER_PAPER, 0.88)
		style.border_color = Color(UITokens.DOSSIER_RULE, 0.50)
		style.set_border_width_all(1)
		style.set_corner_radius_all(3)
		style.content_margin_left = 7
		style.content_margin_right = 7
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		card.add_theme_stylebox_override("panel", style)
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6)
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(hbox)
		var icon := IconBadgeScene.instantiate() as IconBadge
		icon.custom_minimum_size = Vector2(16.0, 16.0)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_semantic(item.get("icon", &"economy.resource") as StringName, accent)
		hbox.add_child(icon)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(col)
		var cap := Label.new()
		cap.text = String(item.get("label", ""))
		cap.add_theme_font_size_override("font_size", 11)
		cap.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(cap)
		var val := Label.new()
		val.text = String(item.get("value", "—"))
		val.add_theme_font_override("font", UITokens.font_with_weight(650))
		val.add_theme_font_size_override("font_size", 13)
		val.add_theme_color_override("font_color", accent.lerp(UITokens.ARCHIVE_INK, 0.45))
		val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		val.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(val)
		grid.add_child(card)


static func _build_kit_readiness_notes(host, quote: Dictionary) -> Array:
	var notes: Array = []
	var missing_ids: PackedInt32Array = quote.get("kit_missing_goods", PackedInt32Array())
	if not missing_ids.is_empty():
		var names := PackedStringArray()
		for good_id in missing_ids:
			var label := "物资#%d" % int(good_id)
			if host._controller != null and host._controller.has_method("good_display_name"):
				label = String(host._controller.good_display_name(int(good_id)))
			if not names.has(label):
				names.append(label)
		var summary := "、".join(names.slice(0, 3))
		if names.size() > 3:
			summary += "等 %d 项" % names.size()
		var lead := "缺 %s · 源地筹备齐后出发" if bool(quote.get("kit_place_buildings", false)) \
			else "缺 %s · 仅携带现货"
		notes.append({"id": "kit_missing", "text": lead % summary,
			"tooltip": "紧缺清单：" + "、".join(names), "accent": UITokens.WARN})
	return notes


static func _compact_effect_text(value: String) -> String:
	var clean := value.strip_edges()
	for prefix in ["当地当前威望档：", "当前威望档："]:
		if clean.begins_with(prefix):
			return clean.trim_prefix(prefix).strip_edges()
	return clean


static func _bbcode_escape(value: String) -> String:
	return value.replace("[", "[lb]")


static func _highlight_effect_metrics(value: String) -> String:
	var safe := _bbcode_escape(value)
	var regex := RegEx.new()
	regex.compile("[+-]?[0-9]+(?:\\.[0-9]+)?%?")
	var matches := regex.search_all(safe)
	for index in range(matches.size() - 1, -1, -1):
		var found := matches[index]
		var highlighted := "[b][color=#%s]%s[/color][/b]" % [
			UITokens.DOSSIER_OXBLOOD.to_html(false), found.get_string()]
		safe = safe.substr(0, found.get_start()) + highlighted + safe.substr(found.get_end())
	return safe


static func _building_icon_for_name(label: String) -> String:
	if label.contains("商") or label.contains("市") or label.contains("驿"):
		return "economy.building.market"
	if label.contains("渔") or label.contains("鱼"):
		return "economy.building.fishing"
	if label.contains("农") or label.contains("田") or label.contains("麦") or label.contains("谷"):
		return "economy.building.farm"
	if label.contains("猎"):
		return "economy.building.hunting"
	if label.contains("林") or label.contains("伐木") or label.contains("柴") or label.contains("枯枝"):
		return "economy.building.forestry"
	if label.contains("矿") or label.contains("石"):
		return "economy.building.mine"
	if label.contains("采集"):
		return "economy.building.gathering"
	if label.contains("坊") or label.contains("窑"):
		return "economy.building.workshop"
	return "economy.building"


static func _kit_building_badges(quote: Dictionary) -> Array:
	var badges: Array = []
	var names: PackedStringArray = quote.get("kit_building_display_names", PackedStringArray())
	var counts: PackedInt64Array = quote.get("kit_building_counts", PackedInt64Array())
	for index in range(names.size()):
		var label = String(names[index]).strip_edges()
		if label.is_empty() or label.contains("_") or label.contains("."):
			continue
		var count = int(counts[index]) if index < counts.size() else 1
		badges.append({
			"text": "%s ×%d" % [label, count],
			"icon": _building_icon_for_name(label),
			"tooltip": "随行开工建筑：%s（×%d）" % [label, count],
			"accent": UITokens.DOSSIER_VERDIGRIS,
		})
	return badges


static func _kit_profession_badges(quote: Dictionary) -> Array:
	var badges: Array = []
	var professions: PackedStringArray = quote.get("profession_display_names", PackedStringArray())
	var populations: PackedInt64Array = quote.get("profession_populations", PackedInt64Array())
	for index in range(professions.size()):
		var label = String(professions[index]).strip_edges()
		if label.is_empty() or label.contains("_") or label.contains("."):
			continue
		var count = int(populations[index]) if index < populations.size() else 0
		var text = label if count <= 0 else "%s %s人" % [label, UITokens.format_compact_number_cn(float(count), 0)]
		badges.append({
			"text": text,
			"icon": "population.crowd",
			"tooltip": text,
			"accent": UITokens.DOSSIER_BRASS,
		})
	return badges


static func _kit_badge_items(_host, quote: Dictionary) -> Array:
	return _kit_building_badges(quote) + _kit_profession_badges(quote)


static func _paint_expedition_card(host, title: String, metrics: String, effects: String, route: String) -> void:
	host._show_preview_cards(false, true, true, false, false)
	host._preview_title.text = title
	host._state.preview_route.text = route
	(host.get_node("%PreviewQuickRead") as Control).visible = false
	if host._state.preview_origin != null:
		host._state.preview_origin.text = metrics
		host._state.preview_origin.tooltip_text = metrics
	if host._state.preview_state_pill != null:
		host._state.preview_state_pill.text = "在途"
		host._state.preview_state_pill.visible = true
	if host._state.preview_crest != null:
		host._plans.preview_seal({})
		host._state.preview_crest.set_semantic(&"action.history", UITokens.DOSSIER_BRASS)
	if host._state.preview_facts != null:
		host._state.preview_facts.visible = false
	if host._state.route_ready_pill != null:
		host._state.route_ready_pill.text = "在途"
	if host._state.route_block != null:
		var kpi := host._state.route_block.get_node_or_null("RouteKpiGrid") as Control
		if kpi != null:
			kpi.visible = false
	if host._state.route_notes != null:
		if effects.is_empty():
			host._state.route_notes.set_notes([])
			host._state.route_notes.visible = false
		else:
			host._state.route_notes.visible = true
			host._state.route_notes.set_notes([{
				"id": "block", "text": effects, "accent": UITokens.DOSSIER_BRASS,
			}])
	if host._state.kit_badges != null:
		host._state.kit_badges.visible = false
	if host._state.kit_prof_badges != null:
		host._state.kit_prof_badges.visible = false
	if host._state.kit_prof_kicker != null:
		host._state.kit_prof_kicker.visible = false
	var kicker = host.get_node_or_null("%KitKicker") as Label
	if kicker != null:
		kicker.visible = false
