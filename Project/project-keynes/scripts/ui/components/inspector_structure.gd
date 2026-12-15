extends RefCounted

const ROW_LIST_KEYS := ["family_rows", "cohort_rows", "resource_rows",
	"market_rows", "building_rows"]

static func _category_structure(data: Dictionary) -> String:
	var parts := PackedStringArray()
	for key in ["insights", "metrics", "gauges", "military_cell", "cell_tax_hub"] \
			+ ROW_LIST_KEYS:
		if data.has(key):
			parts.append(String(key))
	if data.has("construction_entry"):
		var ce: Dictionary = data.get("construction_entry", {})
		parts.append("construction_entry:%s:%s" % [
			String(ce.get("mode", "build")),
			str(bool(ce.get("visible", true)))])
	if not (data.get("badges", []) as Array).is_empty():
		parts.append("badges:%d" % (data["badges"] as Array).size())
	for key in ROW_LIST_KEYS:
		if data.has("list_header") and not (data.get(key, []) as Array).is_empty():
			parts.append("header:%s:%s" % [key, str(data.get("list_header", {}))])
	if data.has("list_caption"):
		parts.append("caption")
	if data.has("economy_segment"):
		parts.append("segment:%s" % String(data.get("economy_segment", "")))
	if data.has("overview_board"):
		parts.append("board:%s" % str(data.get("overview_board", {})))
	for rank_key in ["output_ranks", "shortage_ranks"]:
		if data.has(rank_key):
			parts.append("%s:%d" % [rank_key, (data.get(rank_key, []) as Array).size()])
	for chart in data.get("charts", []):
		parts.append("chart:%s" % String((chart as Dictionary).get("id", "")))
	for section in data.get("sections", []):
		parts.append("section:%s:%s" % [String((section as Dictionary).get("id", "")),
			_category_structure(section)])
	parts.append("tax:%s" % str((data.get("tax_context", {}) as Dictionary).get("available", false)))
	return "|".join(parts)


static func _tabs_signature(tabs: Array) -> String:
	var ids := PackedStringArray()
	for raw in tabs:
		var tab: Dictionary = raw
		ids.append(String(tab.get("id", "")))
	return "|".join(ids)
