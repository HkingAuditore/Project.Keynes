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


static func _meta_text(_owner: FamilyFoundingCard, candidate: Dictionary) -> String:
	var parts := PackedStringArray()
	var cash := cash_text(candidate)
	if not cash.is_empty(): parts.append("现金 " + cash)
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


static func cash_text(candidate: Dictionary) -> String:
	if not candidate.has("cash_claim") and not candidate.has("cash"): return ""
	var raw := maxi(0, int(candidate.get("cash_claim", candidate.get("cash", 0))))
	var amount := float(raw) / CellInspectorViewModel.MONEY_SCALE
	if raw > 0 and raw < 100: return "%.4f" % amount
	return UITokens.format_compact_number_cn(amount, 2)
