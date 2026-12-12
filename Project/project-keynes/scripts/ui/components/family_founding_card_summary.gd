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


static func _meta_text(owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var parts := PackedStringArray()
	var cash := owner._candidate_cash(candidate)
	if cash >= 0.0:
		parts.append("现金 %s 万" % UITokens.format_compact_number_cn(cash, 2))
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
	for connection in candidate.get("build_connections", []):
		badges.append({"text": "◆ " + String(connection), "accent": UITokens.DOSSIER_BRASS,
			"tooltip": "可形成联动；仍须满足事件和威望条件"})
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
