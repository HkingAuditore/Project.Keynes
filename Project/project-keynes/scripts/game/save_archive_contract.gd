extends RefCounted

## Shared save archive constants and coordinator result values.

const REQUIRED_SECTIONS := [
	"new_game_config", "world_clock", "dynamic_world", "environment",
	"simulation_runtime",
	"pkcm", "pkcn", "ecp2", "pkgp", "pkfg", "journal",
	"player_context", "player_view", "preview", "pktr", "pkef", "pkid", "pkai",
	"pkmi",
]
## New campaigns only. Container schema and native core move together.
const PKMI_SCHEMA := 18
const COUNCIL_SCHEMAS := [1, 2, 3, 4]
const MILB_SCHEMA := 6
const LEGACY_MILITARY_REASON := "该存档无法使用。"

const TECHNOLOGY_INDUSTRY_PROVIDER_ID := "technology_industry"
const TECHNOLOGY_INDUSTRY_REVISION := 2
## Plan 11.5, the WHOLE-PACKAGE half. The ideology execution-contract identity
## already travels inside the PKID payload (the native reader refuses a payload
## stamped by a different contract with `cell_program_execution_contract_mismatch`).
## It also has to enter the CONTAINER-level compatibility check, so the manifest
## of every provider is asked whether it can certify the same identity.
##
## The refusal code here is deliberately NOT the payload's. The payload code is a
## native verdict reached after restore has begun; this one is a GDScript
## pre-flight reached before any provider has touched the world. Sharing one
## string would make the two layers indistinguishable in a log -- and in a test,
## where an assertion that "the whole-package gate refused" could be satisfied by
## the payload reader instead, passing while the new gate did nothing.
const EXECUTION_CONTRACT_KEY := "execution_contract_hash"
const EXECUTION_CONTRACT_PROVIDER_ID := "pkid"
const EXECUTION_CONTRACT_PAYLOAD_CODE := "cell_program_execution_contract_mismatch"
const EXECUTION_CONTRACT_MANIFEST_CODE := \
	"cell_program_execution_contract_manifest_mismatch"


static func result(ok: bool, code: String, message: String) -> Dictionary:
	return {"ok": ok, "code": code, "message": message}


static func council_matches(manifest: Array, sections: Dictionary) -> bool:
	# Check the cross-section contract before any provider installs its state.
	var version := 0
	for entry in manifest:
		if entry.provider_id == "pkad": version = int(entry.schema_version)
	var state = sections.get("pkad", {})
	var view = sections.get("player_view", {})
	if not state is Dictionary or not view is Dictionary: return false
	var access = view.get("country_panel_access", {})
	if not access is Dictionary: return false
	if version == 0: return state.is_empty() and not access.has("council_seen")
	if version not in COUNCIL_SCHEMAS or not is_same(state.get("version"), version): return false
	# WorldClock can already display the following day. PKSR and PKAD are both
	# dated by the executor's last committed day, never by presentation time.
	const Header = preload("res://scripts/game/pksr_bundle_header.gd")
	var runtime = sections.get("simulation_runtime")
	var date := -1
	if runtime is PackedByteArray and Header.valid(runtime):
		date = runtime.decode_s64(Header.OFFSET_COMMITTED_DAY)
	elif runtime is Dictionary and runtime.get("committed_day") is int:
		date = runtime.committed_day
	else: return false
	if date < -1 or not state.get("day") is int or state.day < -1: return false
	# An unstarted campaign or an immediately resaved legacy game has no published day.
	if state.day != -1 and state.day != date: return false
	if version >= 2 and view.has("country_panel_access") and not access.has("council_seen"): return false
	var seen = access.get("council_seen", 0)
	return seen is int and seen >= 0 and state.get("serial") is int and seen <= state.serial


## Preserve the precise save-boundary condition for failure diagnostics.
static func blocked_result(code: String, message: String, condition: String) -> Dictionary:
	var blocked := result(false, code, message)
	blocked["blocking_condition"] = condition
	return blocked


## Last PKMI section id (kSection_Diplomacy in military_core_save_internal.h).
const MILITARY_LAST_SECTION := 29


## Before any provider installation. Semantic validation remains in MilitaryCore.
static func military_archive_error(bytes: PackedByteArray) -> String:
	if bytes.size() < 20 or bytes.decode_u32(0) != 0x4d494c42 or bytes.decode_u32(12) != 0x494d4b50:
		return "pkmi_bad_envelope"
	if bytes.decode_u32(4) != MILB_SCHEMA or bytes.decode_u32(16) != PKMI_SCHEMA:
		return "pkmi_version_incompatible"
	var end := 12 + bytes.decode_u32(8)
	if end < 62 or end + 64 > bytes.size():
		return "pkmi_bad_envelope"
	var rows := bytes.decode_u32(end + 32)
	if rows > 1048576 or end + 64 + 92 * rows != bytes.size() \
			or bytes.decode_u32(bytes.size() - 28) != 0x314a444d:
		return "pkmi_bad_envelope"
	var at := 56 # 12-byte bridge header + 44-byte core header
	var seen := 0
	while at + 6 <= end:
		var section := bytes.decode_u16(at)
		var length := bytes.decode_u32(at + 2)
		at += 6
		if section == 0xffff:
			if at != end or length != (0x494d4b50 ^ (end - 16)):
				return "pkmi_invalid_end"
			# Only the budget override (26) is omitted for defaults.
			return "" if (seen | (1 << 26)) == (1 << (MILITARY_LAST_SECTION + 1)) - 2 else "pkmi_required_section_missing"
		if section < 1 or section > MILITARY_LAST_SECTION or (seen & (1 << section)) != 0 or at + length > end:
			return "pkmi_bad_section"
		seen |= 1 << section
		at += length
	return "pkmi_invalid_end"


static func world_rules_match(config: Variant, header: Dictionary) -> bool:
	var base: Variant = config.get("base") if config is Dictionary else null
	var level: Variant = base.get("difficulty") if base is Dictionary else null
	if not level is int or level < 0 or level >= WorldDifficulty.COUNT:
		return false
	return header.get("difficulty") == level and header.get("market_scope") == WorldDifficulty.preset(level).market_scope
