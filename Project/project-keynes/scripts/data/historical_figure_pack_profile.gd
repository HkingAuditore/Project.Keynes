class_name HistoricalFigurePackProfile
extends Resource

## Maps (surname_id, given_name_id) pairs to boost authentic historical figures
## when notable people are promoted inside matching families.

@export var stable_id: StringName = &"historical_figures_v1"
@export_range(0, 65536, 1) var figure_share_q16: int = 26214
@export var surname_ids: PackedStringArray = PackedStringArray()
@export var given_name_ids: PackedStringArray = PackedStringArray()
@export var weights: PackedInt32Array = PackedInt32Array()


func compile_native_columns(catalog: Dictionary) -> Dictionary:
	if stable_id == &"" or figure_share_q16 < 0 or figure_share_q16 > 65536 \
			or surname_ids.size() != given_name_ids.size() \
			or surname_ids.size() != weights.size():
		return {"ok": false, "reason": "historical_figure_pack_invalid"}
	var catalog_surnames: PackedStringArray = catalog.get(
		"family_surname_ids", PackedStringArray())
	var catalog_givens: PackedStringArray = catalog.get(
		"person_given_name_ids", PackedStringArray())
	var surname_index := {}
	for i in range(catalog_surnames.size()):
		surname_index[String(catalog_surnames[i])] = i
	var given_index := {}
	for i in range(catalog_givens.size()):
		given_index[String(catalog_givens[i])] = i

	var rows: Array[Dictionary] = []
	var seen_pairs := {}
	for i in range(surname_ids.size()):
		var sid := String(surname_ids[i]).strip_edges()
		var gid := String(given_name_ids[i]).strip_edges()
		var w := int(weights[i])
		if sid.is_empty() or gid.is_empty() or w <= 0:
			return {"ok": false, "reason": "historical_figure_pack_invalid"}
		if not surname_index.has(sid):
			return {"ok": false, "reason": "historical_figure_surname_unknown"}
		if not given_index.has(gid):
			return {"ok": false, "reason": "historical_figure_given_name_unknown"}
		var s_idx := int(surname_index[sid])
		var g_idx := int(given_index[gid])
		var pair_key := "%d:%d" % [s_idx, g_idx]
		if seen_pairs.has(pair_key):
			return {"ok": false, "reason": "historical_figure_duplicate_pair"}
		seen_pairs[pair_key] = true
		rows.append({"s": s_idx, "g": g_idx, "w": w})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.s) != int(b.s):
			return int(a.s) < int(b.s)
		return int(a.g) < int(b.g))

	var out_s := PackedInt32Array()
	var out_g := PackedInt32Array()
	var out_w := PackedInt32Array()
	for row in rows:
		out_s.append(int(row.s))
		out_g.append(int(row.g))
		out_w.append(int(row.w))

	return {
		"ok": true,
		"historical_figure_pack_id": String(stable_id),
		"historical_figure_share_q16": figure_share_q16,
		"historical_figure_surname_indices": out_s,
		"historical_figure_given_name_indices": out_g,
		"historical_figure_weights": out_w,
	}
