class_name PoliticalRegimeDefinition
extends Resource

## Stable, country-owned political law content belonging to a single law slot.
## The native runtime only receives the compiled dense id/slot/capability/
## incompatibility columns; presentation remains in this resource so UI text
## never enters the simulation hot path.

@export var id: StringName = &""
@export var slot_id: StringName = &""
@export var display_name: String = ""
@export_multiline var detail: String = ""
@export var icon_key: StringName = &"country.politics"
@export var capability_keys: PackedStringArray = PackedStringArray()
## Modifier definitions this law keeps applied while it is in force. The
## definitions live in the Modifier catalog (a law never authors stat values
## itself), so switching laws reconciles the union of active slot modifiers
## and keeps a single authority. Keys are validated against the Modifier
## catalog at compile time.
@export var modifier_definition_keys: PackedStringArray = PackedStringArray()
## Optional technology gate before a country may enact this law.
## `required_technology_id` is the authoritative native gate.
@export var required_era_id: StringName = &""
@export var required_technology_id: StringName = &""
## Optional cross-slot mutual-exclusion list. Laws in the same slot are already
## mutually exclusive; listing another slot's law here prevents enacting this
## law while that law is active (and vice versa once compiled symmetrically).
@export var incompatible_law_ids: PackedStringArray = PackedStringArray()
@export var effect_rows: Array[Resource] = []

func validate() -> String:
	if id.is_empty():
		return "political_regime_id_empty"
	if slot_id.is_empty():
		return "political_regime_slot_empty"
	if display_name.strip_edges().is_empty():
		return "political_regime_display_name_empty"
	var seen := {}
	for raw_key in capability_keys:
		var key := String(raw_key).strip_edges()
		if key.is_empty():
			return "political_regime_capability_empty"
		if seen.has(key):
			return "political_regime_capability_duplicate"
		seen[key] = true
	seen.clear()
	for raw_key in modifier_definition_keys:
		var key := String(raw_key).strip_edges()
		if key.is_empty():
			return "political_regime_modifier_key_empty"
		if seen.has(key):
			return "political_regime_modifier_key_duplicate"
		seen[key] = true
	seen.clear()
	for raw_incompat in incompatible_law_ids:
		var other := String(raw_incompat).strip_edges()
		if other.is_empty():
			return "political_regime_incompatible_empty"
		if other == String(id):
			return "political_regime_incompatible_self"
		if seen.has(other):
			return "political_regime_incompatible_duplicate"
		seen[other] = true
	return ""

func presentation() -> Dictionary:
	return {
		"id": String(id),
		"slot_id": String(slot_id),
		"display_name": display_name,
		"detail": detail,
		"icon_key": icon_key,
		"capability_keys": capability_keys.duplicate(),
		"modifier_definition_keys": modifier_definition_keys.duplicate(),
		"required_era_id": String(required_era_id),
		"required_technology_id": String(required_technology_id),
		"incompatible_law_ids": incompatible_law_ids.duplicate(),
		"effects": effect_rows.duplicate(),
	}
