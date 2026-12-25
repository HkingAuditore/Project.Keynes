extends RefCounted

## Compiles the gear rows of the military catalog: what a corps may mix in.

const CatalogSchema = preload("res://scripts/military/military_catalog_schema.gd")


static func proficiency(raw_value) -> Array:
	var out: Array = [1.0, 1.0, 1.0]
	if raw_value is Array:
		for i in range(mini(out.size(), (raw_value as Array).size())):
			out[i] = clampf(float(raw_value[i]), 0.0, 1.0)
	return out


## Weapons, armour and mounts a corps mixes by share. Weapon attack/defense are
## multipliers over an unarmed man; armour and mobility values are added on top.
static func compile(raw_gear, category_index: Dictionary, categories: Array,
		tech_index: Dictionary, unlock_tech_ids: PackedInt32Array,
		unlock_bits: Dictionary, max_stat: float) -> Dictionary:
	if raw_gear is not Array:
		return CatalogSchema._fail("military_gear_invalid")
	var out: Array = []
	var seen := {}
	for raw_value in raw_gear:
		if not raw_value is Dictionary:
			return CatalogSchema._fail("military_gear_invalid")
		var raw: Dictionary = raw_value
		var gear_id := String(raw.get("id", "")).strip_edges()
		var category_id := String(raw.get("category", ""))
		if gear_id.is_empty() or seen.has(gear_id) or not category_index.has(category_id):
			return CatalogSchema._fail("military_gear_invalid: %s" % gear_id)
		seen[gear_id] = true
		var category: int = category_index[category_id]
		# A piece is one good, so what a unit holds is exactly what it fights with.
		if (categories[category].get("goods", PackedInt32Array()) as PackedInt32Array).size() != 1:
			return CatalogSchema._fail("military_gear_category_not_single_good: %s" % gear_id)
		var slot := int(raw.get("slot", -1))
		var per_100 := float(raw.get("per_100", 0.0))
		if slot < 0 or slot > 2 or per_100 <= 0.0 or per_100 > max_stat:
			return CatalogSchema._fail("military_gear_invalid: %s" % gear_id)
		var bits: Array = []
		var tech_ids: Array = [String(raw.get("tech", ""))]
		for step in raw.get("upgrades", []):
			tech_ids.append(String((step as Dictionary).get("tech", "")))
		for tech_id in tech_ids:
			var resolved := CatalogSchema._resolve_unlock(tech_id, tech_index, unlock_tech_ids, unlock_bits)
			if not bool(resolved.get("ok", false)):
				return resolved
			unlock_tech_ids = resolved.get("unlock_tech_ids", unlock_tech_ids)
			unlock_bits = resolved.get("unlock_bits", unlock_bits)
			bits.append(int(resolved.get("bit", -1)))
		var upgrades: Array = []
		var raw_upgrades: Array = raw.get("upgrades", [])
		for i in range(raw_upgrades.size()):
			upgrades.append({"tech": tech_ids[i + 1], "unlock_bit": bits[i + 1],
				"attack": float(raw_upgrades[i].get("attack", 0.0)),
				"defense": float(raw_upgrades[i].get("defense", 0.0))})
		var supply: Dictionary = raw.get("supply", {})
		out.append({"id": gear_id, "name": String(raw.get("name", "")), "category": category,
			"slot": slot, "gun": bool(raw.get("gun", false)),
			"vehicle": bool(raw.get("vehicle", false)),
			"complexity": clampi(int(raw.get("complexity", 0)), 0, 2),
			"era": clampi(int(raw.get("era", 0)), 0, 10), "tech": tech_ids[0],
			"unlock_bit": bits[0], "per_100": per_100,
			"attack": float(raw.get("attack", 0.0)), "defense": float(raw.get("defense", 0.0)),
			"fortification_ignore": clampf(float(raw.get("fortification_ignore", 0.0)), 0.0, 1.0),
			"speed": float(raw.get("speed", 1.0)), "supply": supply.duplicate(),
			"upgrades": upgrades})
	return {"ok": true, "gear": out, "unlock_tech_ids": unlock_tech_ids,
		"unlock_bits": unlock_bits}


static func compile_categories(raw_categories, good_index: Dictionary,
		good_count: int) -> Dictionary:
	var categories: Array = []
	var ammunition_candidates := PackedInt32Array()
	var ammunition_qualities := PackedInt32Array()
	var seen := {}
	for raw_value in raw_categories:
		if not raw_value is Dictionary:
			return CatalogSchema._fail("military_equipment_category_not_object")
		var raw: Dictionary = raw_value
		var category_id := String(raw.get("id", "")).strip_edges()
		if category_id.is_empty() or seen.has(category_id):
			return CatalogSchema._fail("military_equipment_category_id_invalid")
		seen[category_id] = true
		var goods := PackedInt32Array()
		var qualities := PackedInt32Array()
		var rows: Array = raw.get("goods", [])
		for row_value in rows:
			if not row_value is Dictionary:
				return CatalogSchema._fail("military_equipment_good_not_object")
			var row: Dictionary = row_value
			var good := CatalogSchema._index_optional(good_index, String(row.get("good", "")))
			if good < 0 or good >= good_count:
				return CatalogSchema._fail("military_equipment_good_unknown: %s" % String(
					row.get("good", "")))
			var quality := clampi(int(row.get("quality", 1)), 1, 5)
			goods.append(good)
			qualities.append(quality)
		if goods.is_empty():
			return CatalogSchema._fail("military_equipment_category_empty: %s" % category_id)
		# Native walks candidates quality-ascending, fewer goods first, so the
		# densest packing is chosen only when it is not worse in quality.
		var order := _quality_order(qualities)
		var sorted_goods := PackedInt32Array()
		var sorted_qualities := PackedInt32Array()
		for k in order:
			sorted_goods.append(goods[k])
			sorted_qualities.append(qualities[k])
		categories.append({
			"id": category_id,
			# Display copy for equipment slots (兵器 / 护具 / 火器 …); the native
			# parser only reads `id/goods/qualities`.
			"name": String(raw.get("name", "")).strip_edges(),
			"goods": sorted_goods,
			"qualities": sorted_qualities,
		})
		if category_id == "ammunition":
			ammunition_candidates = sorted_goods
			ammunition_qualities = sorted_qualities
	return {
		"ok": true,
		"categories": categories,
		"ammunition_candidates": ammunition_candidates,
		"ammunition_qualities": ammunition_qualities,
	}


static func _quality_order(qualities: PackedInt32Array) -> PackedInt32Array:
	var order := PackedInt32Array()
	order.resize(qualities.size())
	for i in range(qualities.size()):
		order[i] = i
	# Insertion sort: candidate lists are at most five entries.
	for i in range(1, order.size()):
		var key := order[i]
		var key_quality := qualities[key]
		var j := i - 1
		while j >= 0 and qualities[order[j]] > key_quality:
			order[j + 1] = order[j]
			j -= 1
		order[j + 1] = key
	return order
