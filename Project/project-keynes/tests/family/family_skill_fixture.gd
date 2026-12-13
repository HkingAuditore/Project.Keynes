extends RefCounted
## Only the treatment arm adds a trait. Events, progress and expiry are never injected.
static func grant(ext: Object, catalog: Dictionary, house: int, key: String, day: int) -> bool:
	var index: int = catalog.family_trait_ids.find(key)
	if index < 0 or ext.get_family_traits(house).trait_keys.has(key): return false
	var response: Dictionary = ext.submit_family_trait_commands({
		"protocol_version": 1,
		"operations": PackedInt32Array([1]),
		"family_handles": PackedInt64Array([house]),
		"trait_keys": PackedStringArray([key]),
		"strength_q16": PackedInt32Array([catalog.family_trait_strength_min_q16[index]]),
		"effective_days": PackedInt64Array([day]),
		"priorities": PackedInt32Array([100]),
		"sequences": PackedInt64Array([1]),
	})
	return response.get("ok", false)
