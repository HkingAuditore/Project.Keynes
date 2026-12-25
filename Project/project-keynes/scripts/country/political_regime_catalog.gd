class_name PoliticalRegimeCatalog
extends Resource

const DEFAULT_PATH := "res://data/country/default_political_regime_catalog.tres"
const PoliticalRegimeDefinitionScript = preload(
	"res://scripts/country/political_regime_definition.gd")

const CAP_TREASURY_CONSTRUCTION := 1 << 0
const CAP_DOMESTIC_FREE_MIGRATION := 1 << 1
const CAP_PRIVATE_INVESTMENT := 1 << 2
const CAP_DISTRICT_DECREES := 1 << 3
const CAPABILITY_BITS := {
	"treasury_construction": CAP_TREASURY_CONSTRUCTION,
	"domestic_free_migration": CAP_DOMESTIC_FREE_MIGRATION,
	"private_investment": CAP_PRIVATE_INVESTMENT,
	"district_decrees": CAP_DISTRICT_DECREES,
}

@export var catalog_version: int = 2
@export var slot_ids: PackedStringArray = PackedStringArray()
@export var slot_display_names: PackedStringArray = PackedStringArray()
@export var slot_default_law_ids: PackedStringArray = PackedStringArray()
@export var definitions: Array[Resource] = []

static func load_default() -> PoliticalRegimeCatalog:
	return ResourceLoader.load(DEFAULT_PATH, "Resource") as PoliticalRegimeCatalog

func validate() -> String:
	if catalog_version <= 0 or definitions.is_empty():
		return "political_regime_catalog_empty"
	if slot_ids.is_empty():
		return "political_regime_slots_empty"
	if slot_display_names.size() != slot_ids.size() \
			or slot_default_law_ids.size() != slot_ids.size():
		return "political_regime_slot_shape_invalid"
	var slot_index_by_id := {}
	for i in range(slot_ids.size()):
		var sid := String(slot_ids[i]).strip_edges()
		if sid.is_empty():
			return "political_regime_slot_id_empty"
		if slot_index_by_id.has(sid):
			return "political_regime_slot_id_duplicate"
		if String(slot_display_names[i]).strip_edges().is_empty():
			return "political_regime_slot_name_empty"
		if String(slot_default_law_ids[i]).strip_edges().is_empty():
			return "political_regime_slot_default_empty"
		slot_index_by_id[sid] = i
	var seen := {}
	var def_slot_by_id := {}
	for raw_definition in definitions:
		if raw_definition == null or not raw_definition is PoliticalRegimeDefinitionScript:
			return "political_regime_definition_invalid"
		var definition: PoliticalRegimeDefinition = raw_definition
		var error := definition.validate()
		if not error.is_empty():
			return error
		var id := String(definition.id)
		var sid := String(definition.slot_id)
		if not slot_index_by_id.has(sid):
			return "political_regime_slot_unknown:%s" % sid
		if seen.has(id):
			return "political_regime_id_duplicate"
		seen[id] = definition
		def_slot_by_id[id] = sid
		for raw_key in definition.capability_keys:
			if not CAPABILITY_BITS.has(String(raw_key)):
				return "political_regime_capability_unknown"
	for i in range(slot_ids.size()):
		var sid := String(slot_ids[i])
		var default_id := String(slot_default_law_ids[i])
		if not seen.has(default_id) or String(def_slot_by_id.get(default_id, "")) != sid:
			return "political_regime_slot_default_invalid:%s" % sid
	var sym_incompat := {}
	for raw_definition in definitions:
		var definition: PoliticalRegimeDefinition = raw_definition
		var id := String(definition.id)
		var sid := String(definition.slot_id)
		for raw_other in definition.incompatible_law_ids:
			var other := String(raw_other).strip_edges()
			if not seen.has(other):
				return "political_regime_incompatible_unknown:%s" % other
			if String(def_slot_by_id.get(other, "")) == sid:
				return "political_regime_incompatible_same_slot:%s" % other
			if not sym_incompat.has(id):
				sym_incompat[id] = {}
			if not sym_incompat.has(other):
				sym_incompat[other] = {}
			(sym_incompat[id] as Dictionary)[other] = true
			(sym_incompat[other] as Dictionary)[id] = true
	for i in range(slot_default_law_ids.size()):
		var left := String(slot_default_law_ids[i])
		var conflicts: Dictionary = sym_incompat.get(left, {})
		for j in range(i + 1, slot_default_law_ids.size()):
			var right := String(slot_default_law_ids[j])
			if conflicts.has(right):
				return "political_regime_defaults_incompatible"
	return ""

func compile_native_catalog(_country_catalog: Dictionary = {},
		modifier_catalog: Dictionary = {}) -> Dictionary:
	var error := validate()
	if not error.is_empty():
		return {"ok": false, "reason": error}
	var known_definitions := {}
	for key in modifier_catalog.get("definition_keys", PackedStringArray()):
		known_definitions[String(key)] = true
	var known_technologies := {}
	for tech_id in _country_catalog.get("technology_ids", PackedStringArray()):
		known_technologies[String(tech_id)] = true
	var ordered: Array[Resource] = definitions.duplicate()
	ordered.sort_custom(func(a: Resource, b: Resource) -> bool:
		return String((a as PoliticalRegimeDefinition).id) < String((b as PoliticalRegimeDefinition).id))
	var slot_index_by_id := {}
	var compiled_slot_ids := PackedStringArray()
	for i in range(slot_ids.size()):
		var sid := String(slot_ids[i])
		slot_index_by_id[sid] = i
		compiled_slot_ids.append(sid)
	var id_to_dense := {}
	for i in range(ordered.size()):
		id_to_dense[String((ordered[i] as PoliticalRegimeDefinition).id)] = i
	var ids := PackedStringArray()
	var bits := PackedInt32Array()
	var required_tech_ids := PackedStringArray()
	var law_slot_indices := PackedInt32Array()
	var sym_incompat: Array = []
	for _i in range(ordered.size()):
		sym_incompat.append({})
	var catalog_hash: int = 1469598103934665603
	for i in range(compiled_slot_ids.size()):
		catalog_hash = _fnv_append(catalog_hash, "S:" + compiled_slot_ids[i] + "=" + String(slot_default_law_ids[i]) + ";")
	for i in range(ordered.size()):
		var definition: PoliticalRegimeDefinition = ordered[i]
		var id := String(definition.id)
		var slot_idx := int(slot_index_by_id[String(definition.slot_id)])
		ids.append(id)
		law_slot_indices.append(slot_idx)
		var capability_bits := 0
		var keys := PackedStringArray(definition.capability_keys)
		keys.sort()
		for raw_key in keys:
			var key := String(raw_key)
			capability_bits |= int(CAPABILITY_BITS[key])
			catalog_hash = _fnv_append(catalog_hash, key)
		catalog_hash = _fnv_append(catalog_hash, "|")
		bits.append(capability_bits)
		catalog_hash = _fnv_append(catalog_hash, id)
		catalog_hash = _fnv_append(catalog_hash, ":%d@s%d;" % [capability_bits, slot_idx])
		var modifier_keys := PackedStringArray(definition.modifier_definition_keys)
		modifier_keys.sort()
		if not modifier_keys.is_empty() and known_definitions.is_empty():
			return {"ok": false, "reason": "political_regime_modifier_catalog_empty"}
		for raw_key in modifier_keys:
			var key := String(raw_key).strip_edges()
			if not known_definitions.has(key):
				return {"ok": false, "reason": "political_regime_modifier_definition_unknown:%s" % key}
			catalog_hash = _fnv_append(catalog_hash, "@" + key)
		var req_tech := String(definition.required_technology_id).strip_edges()
		if not req_tech.is_empty() and not known_technologies.is_empty() \
				and not known_technologies.has(req_tech):
			return {"ok": false, "reason": "political_regime_required_technology_unknown:%s" % req_tech}
		required_tech_ids.append(req_tech)
		if not req_tech.is_empty():
			catalog_hash = _fnv_append(catalog_hash, "#" + req_tech)
		for raw_other in definition.incompatible_law_ids:
			var other_idx := int(id_to_dense[String(raw_other).strip_edges()])
			(sym_incompat[i] as Dictionary)[other_idx] = true
			(sym_incompat[other_idx] as Dictionary)[i] = true
	var slot_default_indices := PackedInt32Array()
	for raw_default in slot_default_law_ids:
		slot_default_indices.append(int(id_to_dense[String(raw_default)]))
	var incompat_offsets := PackedInt32Array()
	var incompat_ids := PackedInt32Array()
	incompat_offsets.append(0)
	for i in range(ordered.size()):
		var peers: Array = (sym_incompat[i] as Dictionary).keys()
		peers.sort()
		for peer_idx in peers:
			incompat_ids.append(int(peer_idx))
			catalog_hash = _fnv_append(catalog_hash, "!%d:%d;" % [i, int(peer_idx)])
		incompat_offsets.append(incompat_ids.size())
	return {
		"ok": true,
		"political_regime_ids": ids,
		"political_regime_capability_bits": bits,
		"political_regime_required_technology_ids": required_tech_ids,
		"political_regime_slot_ids": compiled_slot_ids,
		"political_regime_slot_default_indices": slot_default_indices,
		"political_regime_law_slot_indices": law_slot_indices,
		"political_regime_incompatible_offsets": incompat_offsets,
		"political_regime_incompatible_ids": incompat_ids,
		"political_regime_catalog_hash": catalog_hash,
		"political_regime_default_id": String(slot_default_law_ids[0]),
		"political_regime_default_ids": slot_default_law_ids.duplicate(),
	}

func catalog_view() -> Dictionary:
	var error := validate()
	if not error.is_empty():
		return {"ok": false, "reason": error}
	var slots: Array[Dictionary] = []
	for i in range(slot_ids.size()):
		slots.append({
			"id": String(slot_ids[i]),
			"display_name": String(slot_display_names[i]),
			"default_law_id": String(slot_default_law_ids[i]),
		})
	var sym_incompat := {}
	for raw_definition in definitions:
		var definition: PoliticalRegimeDefinition = raw_definition
		var id := String(definition.id)
		for raw_other in definition.incompatible_law_ids:
			var other := String(raw_other).strip_edges()
			if not sym_incompat.has(id):
				sym_incompat[id] = {}
			if not sym_incompat.has(other):
				sym_incompat[other] = {}
			(sym_incompat[id] as Dictionary)[other] = true
			(sym_incompat[other] as Dictionary)[id] = true
	var rows: Array[Dictionary] = []
	for raw_definition in definitions:
		var row := (raw_definition as PoliticalRegimeDefinition).presentation()
		var peers: Array = (sym_incompat.get(String(row["id"]), {}) as Dictionary).keys()
		peers.sort()
		var peer_packed := PackedStringArray()
		for p in peers:
			peer_packed.append(String(p))
		row["incompatible_law_ids"] = peer_packed
		rows.append(row)
	return {
		"ok": true,
		"catalog_version": catalog_version,
		"slots": slots,
		"definitions": rows,
		"capability_bits": CAPABILITY_BITS.duplicate(),
	}

func definition_for(regime_id: StringName) -> PoliticalRegimeDefinition:
	for raw_definition in definitions:
		var definition: PoliticalRegimeDefinition = raw_definition
		if definition != null and definition.id == regime_id:
			return definition
	return null

static func _fnv_append(value: int, text: String) -> int:
	var result := value
	for byte_value in text.to_utf8_buffer():
		result = int((result ^ int(byte_value)) * 1099511628211) & 0x7fffffffffffffff
	return result
