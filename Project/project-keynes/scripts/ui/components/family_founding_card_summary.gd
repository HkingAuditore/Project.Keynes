extends RefCounted

## Formats the visible candidate identity, origin, resources, traits, and effects.


static func _origin_text(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var parts := PackedStringArray()
	var building := String(candidate.get("building_display_name", "")).strip_edges()
	var profession := String(candidate.get("owner_profession_display_name", "")).strip_edges()
	if not building.is_empty():
		parts.append(building)
	if not profession.is_empty():
		parts.append(profession)
	return " · ".join(parts) if not parts.is_empty() else "待立新族"


static func _trait_names_text(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var names: PackedStringArray = candidate.get("trait_display_names", PackedStringArray())
	var items: Array = candidate.get("trait_items", [])
	if names.is_empty():
		for item in items:
			if item is Dictionary:
				var name := String(item.get("name", "")).strip_edges()
				if not name.is_empty():
					names.append(name)
	return " · ".join(names) if not names.is_empty() else ""


## Compact positive/negative trait badges shown directly on the founding card face
## so players can compare directional bonuses across all three houses without hovering.
static func _trait_badges(owner: FamilyFoundingCard, candidate: Dictionary) -> Array:
	var out: Array = []
	var items: Array = candidate.get("trait_items", [])
	if not items.is_empty():
		for raw in items:
			if not raw is Dictionary:
				continue
			var item: Dictionary = raw
			var name := String(item.get("name", "")).strip_edges()
			var badges: Array = item.get("badges", [])
			if badges.is_empty():
				badges = FamilyFoundingCard.FamilyBuffCopyScript.extract_trait_badges(
					String(item.get("description", "")))
			if badges.is_empty():
				if not name.is_empty():
					out.append({
						"text": name,
						"accent": UITokens.DOSSIER_BRASS,
						"tooltip": String(item.get("description", name)),
					})
			else:
				var first: Dictionary = badges[0]
				var positive := bool(first.get("positive", true))
				var delta_text := String(first.get("text", ""))
				out.append({
					"text": "%s %s" % [name, delta_text] if not name.is_empty() else delta_text,
					"accent": UITokens.DOSSIER_VERDIGRIS if positive else UITokens.DOSSIER_OXBLOOD,
					"tooltip": String(item.get("description", "")),
				})
			if out.size() >= 3:
				break
		return out
	var names: PackedStringArray = candidate.get("trait_display_names", PackedStringArray())
	var descriptions: PackedStringArray = candidate.get("trait_descriptions", PackedStringArray())
	for index in mini(names.size(), 3):
		var desc := String(descriptions[index]) if index < descriptions.size() else ""
		var badges := FamilyFoundingCard.FamilyBuffCopyScript.extract_trait_badges(desc)
		if badges.is_empty():
			out.append({
				"text": String(names[index]),
				"accent": UITokens.DOSSIER_BRASS,
				"tooltip": desc,
			})
		else:
			var first: Dictionary = badges[0]
			var positive := bool(first.get("positive", true))
			out.append({
				"text": "%s %s" % [String(names[index]), String(first.get("text", ""))],
				"accent": UITokens.DOSSIER_VERDIGRIS if positive else UITokens.DOSSIER_OXBLOOD,
				"tooltip": desc,
			})
	return out


static func _trim_effect_short_body(description: String, max_len: int = 44) -> String:
	for prefix in ["成功开拓时，新地块会获得以下效果：", "成功开拓时，新地块获得以下效果：",
			"该家族分支所在的本地块会持续获得以下效果：", "该家族所在的本地块会持续获得以下效果："]:
		description = description.trim_prefix(prefix)
	var colon := description.find("：")
	if colon >= 0 and colon < 32:
		description = description.substr(colon + 1).strip_edges()
	if description.length() > max_len:
		description = description.substr(0, max_len - 1) + "…"
	return description


static func _effect_short_text(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	return _trim_effect_short_body(owner._current_effect_body(candidate), 44)


static func _effect_item_short_text(item: Dictionary, prestige_level: int = 1,
		max_len: int = 34) -> String:
	var tiers: PackedStringArray = item.get("prestige_descriptions", PackedStringArray())
	if tiers.is_empty():
		tiers = FamilyFoundingCard.FamilyBuffCopyScript.prestige_statements(
			String(item.get("description", "")))
	var level := maxi(1, prestige_level)
	var presentation := FamilyFoundingCard.FamilyBuffCopyScript.founding_effect_rows(tiers)
	var body := ""
	for row in presentation.get("rows", []):
		if int(row.get("level", 0)) == level:
			body = String(row.get("body", "")).strip_edges()
			break
	if body.is_empty():
		body = String(item.get("description", "")).strip_edges()
	return _trim_effect_short_body(body, max_len)


## Compact 5-tier growth preview (e.g., "Ⅰ 2% → Ⅱ 4% → Ⅲ 6% → Ⅳ 8% → Ⅴ 10%")
## extracted from prestige descriptions so scaling payoff is immediately visible.
static func _effect_tier_strip(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var tiers: PackedStringArray = candidate.get("effect_prestige_descriptions", PackedStringArray())
	if tiers.size() < 2:
		return ""
	var presentation := FamilyFoundingCard.FamilyBuffCopyScript.founding_effect_rows(tiers)
	var rows: Array = presentation.get("rows", [])
	if rows.size() < 2:
		return ""
	var regex := RegEx.new()
	regex.compile("[+-]?[0-9]+(?:\\.[0-9]+)?%?")
	var values := PackedStringArray()
	for raw in rows:
		var row: Dictionary = raw
		var body := String(row.get("body", ""))
		var found := regex.search(body)
		if found == null:
			return ""
		values.append(found.get_string())
	if values.size() < 2:
		return ""
	# 卡片只给起止两档的量级，中间档位在详情里看。
	if values[0] == values[values.size() - 1]:
		return "威望Ⅰ→Ⅴ：%s" % values[0]
	return "威望Ⅰ→Ⅴ：%s → %s" % [values[0], values[values.size() - 1]]


## 效果项的触发条件短标签：数据显式给出 condition_short 时优先，否则从当前档描述里取。
static func _effect_item_condition(item: Dictionary, prestige_level: int = 1) -> String:
	var explicit := String(item.get("condition_short", "")).strip_edges()
	if not explicit.is_empty():
		return explicit
	var tiers: PackedStringArray = item.get("prestige_descriptions", PackedStringArray())
	if tiers.is_empty():
		tiers = FamilyFoundingCard.FamilyBuffCopyScript.prestige_statements(
			String(item.get("description", "")))
	return FamilyFoundingCard.FamilyBuffCopyScript.effect_condition_chip(tiers, maxi(1, prestige_level))


static func _candidate_effect_condition(candidate: Dictionary) -> String:
	var level := maxi(1, int(candidate.get("prestige_level", 1)))
	var explicit := String(candidate.get("effect_condition_short", "")).strip_edges()
	if not explicit.is_empty():
		return explicit
	var tiers: PackedStringArray = candidate.get("effect_prestige_descriptions", PackedStringArray())
	if tiers.is_empty():
		tiers = FamilyFoundingCard.FamilyBuffCopyScript.prestige_statements(
			String(candidate.get("effect_description", "")))
	return FamilyFoundingCard.FamilyBuffCopyScript.effect_condition_chip(tiers, level)


static func _current_effect_body(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var tiers: PackedStringArray = candidate.get("effect_prestige_descriptions", PackedStringArray())
	if tiers.is_empty():
		tiers = FamilyFoundingCard.FamilyBuffCopyScript.prestige_statements(
			String(candidate.get("effect_description", "")))
	var level := maxi(1, int(candidate.get("prestige_level", 1)))
	var presentation := FamilyFoundingCard.FamilyBuffCopyScript.founding_effect_rows(tiers)
	for row in presentation.get("rows", []):
		if int(row.get("level", 0)) == level:
			return String(row.get("body", "")).strip_edges()
	return ""


static func _meta_text(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var parts := PackedStringArray()
	var cash := owner._candidate_cash(candidate)
	if cash >= 0.0:
		parts.append("现银 %s 万" % UITokens.format_compact_number_cn(cash, 2))
	var buildings := int(candidate.get("owned_buildings", 0))
	if buildings > 0:
		parts.append("产业 %d 栋" % buildings)
	var assignable := int(candidate.get("assignable_population",
		candidate.get("available_population", -1)))
	if assignable >= 0:
		parts.append("可派 %s" % UITokens.format_compact_number_cn(float(assignable), 0))
	return " · ".join(parts)


static func _meta_badges(owner: FamilyFoundingCard, candidate: Dictionary) -> Array:
	var badges: Array = []
	var effect_items: Array = candidate.get("effect_items", [])
	if effect_items.size() >= 2:
		var count_cn := "三" if effect_items.size() >= 3 else "双"
		badges.append({
			"text": "传世奇门 · %s效果" % count_cn,
			"accent": UITokens.DOSSIER_VERDIGRIS,
			"tooltip": "该家族同时携带%s项互不冲突的独特效果" % count_cn,
		})
	var prestige := int(candidate.get("prestige_level", 0))
	if prestige > 0:
		badges.append({
			"text": "威望 %s" % owner._prestige_roman(prestige),
			"accent": UITokens.DOSSIER_OXBLOOD if prestige >= 3 else UITokens.DOSSIER_BRASS,
			"tooltip": "当前家族威望档位",
		})
	return badges


static func _candidate_cash(owner: FamilyFoundingCard, candidate: Dictionary) -> float:
	if candidate.has("cash_claim"):
		return maxf(0.0, float(candidate.get("cash_claim", 0)) / 10000.0)
	if candidate.has("cash"):
		return maxf(0.0, float(candidate.get("cash", 0)) / 10000.0)
	return -1.0
