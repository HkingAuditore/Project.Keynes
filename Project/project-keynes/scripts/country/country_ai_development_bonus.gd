class_name CountryAiDevelopmentBonus
extends RefCounted

## Difficulty-scaled permanent development modifiers for foreign AI countries.
##
## All bonuses flow through the authoritative COUNTRY-domain ModifierRuntime
## (`PKCM` persistent, `explain_stat` observable, conservation-safe): no
## resource minting and no AI-only ledger bypasses. Easy/baseline stays at
## 1.0x (no modifier applied) so baseline and parity fixtures remain untouched.

const AI_DEV_SOURCE_TYPE := 0x41494456  # 'AIDV'
const AI_DEV_PRODUCER_ID := 193
const COUNTRY_DOMAIN := 1
const ENTITY_SCOPE := 2
const OP_MULTIPLY := 2
const Q16_ONE := 65536

const DEFINITION_PREFIX := "ai.development_bonus."

const TIER_SOURCE_IDS := {
	"easy": 1,
	"normal": 2,
	"hard": 3,
	"extreme": 4,
}

## Multipliers per AI difficulty tier. Easy has no terms (1.0x baseline).
## Production output multipliers remain authored in CountryAiCatalog
## (`1.0 / 1.25 / 1.50 / 2.00`); these terms cover research, construction,
## demographic resilience, trade logistics, and military readiness.
const TIER_TERMS := {
	"normal": [
		["country.research.agriculture_efficiency", OP_MULTIPLY, 1.20],
		["country.research.engineering_efficiency", OP_MULTIPLY, 1.20],
		["country.research.science_efficiency", OP_MULTIPLY, 1.20],
		["country.research.society_efficiency", OP_MULTIPLY, 1.20],
		["country.research.institution_output_factor", OP_MULTIPLY, 1.20],
		["country.research.cost_factor", OP_MULTIPLY, 0.90],
		["country.construction.cost_factor", OP_MULTIPLY, 0.85],
		["country.construction.time_factor", OP_MULTIPLY, 0.85],
		["country.population.death_factor", OP_MULTIPLY, 0.90],
		["country.trade.capacity_factor", OP_MULTIPLY, 1.15],
		["country.trade.speed_factor", OP_MULTIPLY, 1.10],
		["country.military.barracks_capacity_factor", OP_MULTIPLY, 1.15],
		["country.military.training_time_factor", OP_MULTIPLY, 0.85],
		["country.military.organization_recovery_factor", OP_MULTIPLY, 1.10],
	],
	"hard": [
		["country.research.agriculture_efficiency", OP_MULTIPLY, 1.45],
		["country.research.engineering_efficiency", OP_MULTIPLY, 1.45],
		["country.research.science_efficiency", OP_MULTIPLY, 1.45],
		["country.research.society_efficiency", OP_MULTIPLY, 1.45],
		["country.research.institution_output_factor", OP_MULTIPLY, 1.40],
		["country.research.cost_factor", OP_MULTIPLY, 0.80],
		["country.construction.cost_factor", OP_MULTIPLY, 0.75],
		["country.construction.time_factor", OP_MULTIPLY, 0.70],
		["country.population.death_factor", OP_MULTIPLY, 0.82],
		["country.trade.capacity_factor", OP_MULTIPLY, 1.30],
		["country.trade.speed_factor", OP_MULTIPLY, 1.25],
		["country.military.barracks_capacity_factor", OP_MULTIPLY, 1.35],
		["country.military.training_time_factor", OP_MULTIPLY, 0.75],
		["country.military.organization_recovery_factor", OP_MULTIPLY, 1.25],
	],
	"extreme": [
		["country.research.agriculture_efficiency", OP_MULTIPLY, 1.80],
		["country.research.engineering_efficiency", OP_MULTIPLY, 1.80],
		["country.research.science_efficiency", OP_MULTIPLY, 1.80],
		["country.research.society_efficiency", OP_MULTIPLY, 1.80],
		["country.research.institution_output_factor", OP_MULTIPLY, 1.75],
		["country.research.cost_factor", OP_MULTIPLY, 0.70],
		["country.construction.cost_factor", OP_MULTIPLY, 0.65],
		["country.construction.time_factor", OP_MULTIPLY, 0.55],
		["country.population.death_factor", OP_MULTIPLY, 0.72],
		["country.trade.capacity_factor", OP_MULTIPLY, 1.50],
		["country.trade.speed_factor", OP_MULTIPLY, 1.40],
		["country.military.barracks_capacity_factor", OP_MULTIPLY, 1.60],
		["country.military.training_time_factor", OP_MULTIPLY, 0.60],
		["country.military.organization_recovery_factor", OP_MULTIPLY, 1.40],
	],
}


static func normalize_difficulty(ai_difficulty: String) -> String:
	var key := ai_difficulty.strip_edges().to_lower()
	if TIER_SOURCE_IDS.has(key):
		return key
	return "normal"


static func definition_key_for(ai_difficulty: String) -> String:
	var tier := normalize_difficulty(ai_difficulty)
	if not TIER_TERMS.has(tier):
		return ""
	return DEFINITION_PREFIX + tier


static func all_modifier_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for tier in ["normal", "hard", "extreme"]:
		var raw_terms: Array = TIER_TERMS.get(tier, [])
		var terms: Array[Dictionary] = []
		for row in raw_terms:
			var tuple: Array = row
			terms.append({
				"stat": String(tuple[0]),
				"operation": int(tuple[1]),
				"value": float(tuple[2]),
			})
		specs.append({
			"tier": tier,
			"definition_key": DEFINITION_PREFIX + tier,
			"terms": terms,
		})
	return specs


## Idempotently apply the tier's development bonus to every foreign handle,
## excluding any player handle. Returns {ok, tier, definition_key, applied,
## removed, skipped}.
static func apply_for_foreign_countries(modifier_facade, foreign_handles: PackedInt64Array,
		player_handles: PackedInt64Array, ai_difficulty: String,
		effective_day: int = 0) -> Dictionary:
	var tier := normalize_difficulty(ai_difficulty)
	var def_key := definition_key_for(tier)
	if modifier_facade == null or not modifier_facade.is_configured():
		return {"ok": false, "reason": "modifier_runtime_unavailable",
			"tier": tier, "definition_key": def_key, "applied": 0, "removed": 0, "skipped": 0}
	var player_set := {}
	for handle in player_handles:
		if int(handle) > 0:
			player_set[int(handle)] = true
	var seen := {}
	var applied := 0
	var removed := 0
	var skipped := 0
	var failed := PackedInt64Array()
	var source_id := int(TIER_SOURCE_IDS.get(tier, 0))
	for raw_handle in foreign_handles:
		var handle := int(raw_handle)
		if handle <= 0 or player_set.has(handle) or seen.has(handle):
			skipped += 1
			continue
		seen[handle] = true
		removed += clear_for_country(modifier_facade, handle, effective_day)
		if def_key.is_empty():
			continue
		var request_id: int = modifier_facade.queue_apply(
			StringName(def_key),
			{"domain": COUNTRY_DOMAIN, "scope": ENTITY_SCOPE, "entity_handle": handle},
			{"type": AI_DEV_SOURCE_TYPE, "id": source_id},
			-1, 1, effective_day, AI_DEV_PRODUCER_ID, Q16_ONE)
		if request_id > 0:
			applied += 1
		else:
			failed.append(handle)
	var out := {
		"ok": failed.is_empty(),
		"tier": tier,
		"definition_key": def_key,
		"applied": applied,
		"removed": removed,
		"skipped": skipped,
	}
	if not failed.is_empty():
		out["reason"] = "ai_dev_bonus_apply_rejected"
		out["failed_handles"] = failed
	return out


static func clear_for_country(modifier_facade, country_handle: int,
		effective_day: int = -1) -> int:
	if modifier_facade == null or not modifier_facade.is_configured() \
			or country_handle <= 0:
		return 0
	var listed: Dictionary = modifier_facade.list_for_target(
		COUNTRY_DOMAIN, country_handle, &"")
	var handles: PackedInt64Array = listed.get("handles", PackedInt64Array())
	var source_types: PackedInt64Array = listed.get(
		"source_types", PackedInt64Array())
	var removed := 0
	for index in range(handles.size()):
		if index >= source_types.size():
			break
		if int(source_types[index]) != AI_DEV_SOURCE_TYPE:
			continue
		if modifier_facade.queue_remove(int(handles[index]), COUNTRY_DOMAIN,
				effective_day, AI_DEV_PRODUCER_ID) > 0:
			removed += 1
	return removed
