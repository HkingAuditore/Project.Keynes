class_name CrowdfundingEasterEggPack
extends Resource

## Optional text-only crowdfunding supporter easter-egg pack.
## Kept separate from the default historical catalogs and merged only when the
## player enables `base.crowdfunding_easter_egg` in NewGameConfig.

const DEFAULT_PATH := "res://data/patron/crowdfunding_easter_egg_pack.tres"
const PATRON_CULTURE_GROUP_ID := "patron"
const PATRON_CULTURE_DISPLAY_NAME := "众筹彩蛋"
const PATRON_CULTURE_NAMING_FORMAT := "CITY_SEPARATOR_SURNAME"
const PATRON_CULTURE_SEPARATOR := "·"
const PATRON_CULTURE_SUFFIX := ""

@export var stable_id: StringName = &"crowdfunding_easter_egg_v1"
@export var country_name_ids: PackedStringArray = PackedStringArray()
@export var country_display_names: PackedStringArray = PackedStringArray()
@export var settlement_name_ids: PackedStringArray = PackedStringArray()
@export var settlement_display_names: PackedStringArray = PackedStringArray()
@export var surname_ids: PackedStringArray = PackedStringArray()
@export var surname_text: PackedStringArray = PackedStringArray()
@export var surname_weights: PackedInt32Array = PackedInt32Array()
@export var given_name_ids: PackedStringArray = PackedStringArray()
@export var given_name_text: PackedStringArray = PackedStringArray()
@export var given_name_weights: PackedInt32Array = PackedInt32Array()


static func load_default() -> CrowdfundingEasterEggPack:
	var res := ResourceLoader.load(DEFAULT_PATH, "Resource")
	return res as CrowdfundingEasterEggPack


func validate() -> Dictionary:
	if stable_id == &"" \
			or country_name_ids.size() != country_display_names.size() \
			or settlement_name_ids.size() != settlement_display_names.size() \
			or surname_ids.size() != surname_text.size() \
			or surname_ids.size() != surname_weights.size() \
			or given_name_ids.size() != given_name_text.size() \
			or given_name_ids.size() != given_name_weights.size():
		return {"ok": false, "reason": "crowdfunding_pack_invalid"}
	for w in surname_weights:
		if int(w) <= 0:
			return {"ok": false, "reason": "crowdfunding_pack_invalid"}
	for w in given_name_weights:
		if int(w) <= 0:
			return {"ok": false, "reason": "crowdfunding_pack_invalid"}
	return {"ok": true}


static func merge_country_name_pack(base_pack: CountryNamePackProfile,
		egg_pack: CrowdfundingEasterEggPack = null) -> CountryNamePackProfile:
	if base_pack == null:
		return null
	var pack := egg_pack if egg_pack != null else load_default()
	if pack == null or not bool(pack.validate().get("ok", false)):
		return base_pack
	var merged := CountryNamePackProfile.new()
	merged.stable_id = StringName("%s_with_%s" % [String(base_pack.stable_id), String(pack.stable_id)])
	var ids := PackedStringArray(base_pack.name_ids)
	var names := PackedStringArray(base_pack.display_names)
	var seen_ids := {}
	var seen_names := {}
	for i in range(ids.size()):
		seen_ids[String(ids[i]).strip_edges()] = true
		seen_names[String(names[i]).strip_edges()] = true
	for i in range(pack.country_name_ids.size()):
		var cid := String(pack.country_name_ids[i]).strip_edges()
		var cname := String(pack.country_display_names[i]).strip_edges()
		if cid.is_empty() or cname.is_empty() or seen_ids.has(cid) or seen_names.has(cname):
			continue
		seen_ids[cid] = true
		seen_names[cname] = true
		ids.append(cid)
		names.append(cname)
	merged.name_ids = ids
	merged.display_names = names
	return merged


static func apply_to_compiled_economy_catalog(compiled: Dictionary,
		egg_pack: CrowdfundingEasterEggPack = null) -> Dictionary:
	if compiled.is_empty() or not bool(compiled.get("ok", false)):
		return compiled
	var pack := egg_pack if egg_pack != null else load_default()
	if pack == null or not bool(pack.validate().get("ok", false)):
		return compiled
	var catalog := compiled.duplicate(true)
	_merge_settlements(catalog, pack)
	_merge_surnames(catalog, pack)
	_merge_given_names(catalog, pack)
	_rebind_historical_figures(catalog)
	_recompute_economy_hashes(catalog)
	return catalog


static func _rebind_historical_figures(catalog: Dictionary) -> void:
	var historical_pack = ResourceLoader.load(
		"res://data/economy/default_historical_figures.tres", "Resource")
	if historical_pack == null or not historical_pack.has_method("compile_native_columns"):
		return
	var cols: Dictionary = historical_pack.compile_native_columns(catalog)
	if not bool(cols.get("ok", false)):
		return
	for key in cols:
		if key != "ok":
			catalog[key] = cols[key]


static func _merge_settlements(catalog: Dictionary, pack: CrowdfundingEasterEggPack) -> void:
	var ids := PackedStringArray(catalog.get("settlement_full_name_ids", PackedStringArray()))
	var texts := PackedStringArray(catalog.get("settlement_full_name_text", PackedStringArray()))
	var weights := PackedInt32Array(catalog.get("settlement_full_name_weights", PackedInt32Array()))
	var seen_ids := {}
	var seen_texts := {}
	for i in range(ids.size()):
		seen_ids[String(ids[i])] = true
		if i < texts.size():
			seen_texts[String(texts[i])] = true
	for i in range(pack.settlement_name_ids.size()):
		var sid := String(pack.settlement_name_ids[i]).strip_edges()
		var stext := String(pack.settlement_display_names[i]).strip_edges()
		if sid.is_empty() or stext.is_empty() or seen_ids.has(sid) or seen_texts.has(stext):
			continue
		seen_ids[sid] = true
		seen_texts[stext] = true
		ids.append(sid)
		texts.append(stext)
		weights.append(1)
	catalog["settlement_full_name_ids"] = ids
	catalog["settlement_full_name_text"] = texts
	catalog["settlement_full_name_weights"] = weights
	catalog["settlement_catalog_hash"] = hash([
		StringName(String(catalog.get("settlement_name_pack_id", "default_zh"))),
		ids, texts, weights,
		catalog.get("settlement_full_name_alias_ids", PackedStringArray()),
		catalog.get("settlement_full_name_alias_targets", PackedStringArray()),
		int(catalog.get("settlement_full_name_share_q16", 32768)),
		catalog.get("settlement_prefix_ids", PackedStringArray()),
		catalog.get("settlement_prefix_text", PackedStringArray()),
		catalog.get("settlement_prefix_weights", PackedInt32Array()),
		catalog.get("settlement_prefix_alias_ids", PackedStringArray()),
		catalog.get("settlement_prefix_alias_targets", PackedStringArray()),
		catalog.get("settlement_root_ids", PackedStringArray()),
		catalog.get("settlement_root_text", PackedStringArray()),
		catalog.get("settlement_root_weights", PackedInt32Array()),
		catalog.get("settlement_root_alias_ids", PackedStringArray()),
		catalog.get("settlement_root_alias_targets", PackedStringArray()),
		catalog.get("settlement_suffix_ids", PackedStringArray()),
		catalog.get("settlement_suffix_text", PackedStringArray()),
		catalog.get("settlement_suffix_weights", PackedInt32Array()),
		catalog.get("settlement_suffix_alias_ids", PackedStringArray()),
		catalog.get("settlement_suffix_alias_targets", PackedStringArray()),
	])


static func _merge_surnames(catalog: Dictionary, pack: CrowdfundingEasterEggPack) -> void:
	if pack.surname_ids.is_empty():
		return
	var old_groups: PackedStringArray = catalog.get("family_culture_group_ids", PackedStringArray())
	var old_display: PackedStringArray = catalog.get("family_culture_group_display_names", PackedStringArray())
	var old_formats: PackedStringArray = catalog.get("family_culture_group_naming_formats", PackedStringArray())
	var old_seps: PackedStringArray = catalog.get("family_culture_group_separators", PackedStringArray())
	var old_suffixes: PackedStringArray = catalog.get("family_culture_group_suffixes", PackedStringArray())

	var group_rows: Array[Dictionary] = []
	var has_patron := false
	for i in range(old_groups.size()):
		var gid := String(old_groups[i])
		if gid == PATRON_CULTURE_GROUP_ID:
			has_patron = true
		group_rows.append({
			"id": gid,
			"display": String(old_display[i]) if i < old_display.size() else gid,
			"format": String(old_formats[i]) if i < old_formats.size() else "CITY_SURNAME_SUFFIX",
			"sep": String(old_seps[i]) if i < old_seps.size() else "-",
			"suffix": String(old_suffixes[i]) if i < old_suffixes.size() else "氏",
		})
	if not has_patron:
		group_rows.append({
			"id": PATRON_CULTURE_GROUP_ID,
			"display": PATRON_CULTURE_DISPLAY_NAME,
			"format": PATRON_CULTURE_NAMING_FORMAT,
			"sep": PATRON_CULTURE_SEPARATOR,
			"suffix": PATRON_CULTURE_SUFFIX,
		})
	group_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.id) < String(b.id))

	var new_groups := PackedStringArray()
	var new_display := PackedStringArray()
	var new_formats := PackedStringArray()
	var new_seps := PackedStringArray()
	var new_suffixes := PackedStringArray()
	var group_index_by_id := {}
	for i in range(group_rows.size()):
		var row: Dictionary = group_rows[i]
		group_index_by_id[String(row.id)] = i
		new_groups.append(String(row.id))
		new_display.append(String(row.display))
		new_formats.append(String(row.format))
		new_seps.append(String(row.sep))
		new_suffixes.append(String(row.suffix))

	var old_sids: PackedStringArray = catalog.get("family_surname_ids", PackedStringArray())
	var old_stext: PackedStringArray = catalog.get("family_surname_text", PackedStringArray())
	var old_sw: PackedInt32Array = catalog.get("family_surname_weights", PackedInt32Array())
	var old_sg: PackedInt32Array = catalog.get("family_surname_culture_group_ids", PackedInt32Array())

	var surname_rows: Array[Dictionary] = []
	var seen_sids := {}
	for i in range(old_sids.size()):
		var g_idx := int(old_sg[i]) if i < old_sg.size() else 0
		var g_id := String(old_groups[g_idx]) if g_idx >= 0 and g_idx < old_groups.size() else "default"
		var sid := String(old_sids[i])
		seen_sids[sid] = true
		surname_rows.append({
			"group_id": g_id,
			"group_idx": int(group_index_by_id[g_id]),
			"sid": sid,
			"text": String(old_stext[i]),
			"weight": int(old_sw[i]),
		})
	for i in range(pack.surname_ids.size()):
		var sid := String(pack.surname_ids[i]).strip_edges()
		var txt := String(pack.surname_text[i]).strip_edges()
		var w := int(pack.surname_weights[i])
		if sid.is_empty() or txt.is_empty() or w <= 0 or seen_sids.has(sid):
			continue
		seen_sids[sid] = true
		surname_rows.append({
			"group_id": PATRON_CULTURE_GROUP_ID,
			"group_idx": int(group_index_by_id[PATRON_CULTURE_GROUP_ID]),
			"sid": sid,
			"text": txt,
			"weight": w,
		})
	surname_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.group_idx) != int(b.group_idx):
			return int(a.group_idx) < int(b.group_idx)
		return String(a.sid) < String(b.sid))

	var new_sids := PackedStringArray()
	var new_stext := PackedStringArray()
	var new_sw := PackedInt32Array()
	var new_sg := PackedInt32Array()
	for row in surname_rows:
		new_sids.append(String(row.sid))
		new_stext.append(String(row.text))
		new_sw.append(int(row.weight))
		new_sg.append(int(row.group_idx))

	catalog["family_culture_group_ids"] = new_groups
	catalog["family_culture_group_display_names"] = new_display
	catalog["family_culture_group_naming_formats"] = new_formats
	catalog["family_culture_group_separators"] = new_seps
	catalog["family_culture_group_suffixes"] = new_suffixes
	catalog["family_surname_ids"] = new_sids
	catalog["family_surname_text"] = new_stext
	catalog["family_surname_weights"] = new_sw
	catalog["family_surname_culture_group_ids"] = new_sg
	var fcols := {
		"family_surname_pack_id": String(catalog.get("family_surname_pack_id", "default_zh")),
		"family_surname_ids": new_sids,
		"family_surname_text": new_stext,
		"family_surname_weights": new_sw,
		"family_culture_group_ids": new_groups,
		"family_culture_group_display_names": new_display,
		"family_culture_group_naming_formats": new_formats,
		"family_culture_group_separators": new_seps,
		"family_culture_group_suffixes": new_suffixes,
		"family_surname_culture_group_ids": new_sg,
	}
	var fh := hash(fcols)
	catalog["family_catalog_hash"] = 1 if fh == 0 else fh


static func _merge_given_names(catalog: Dictionary, pack: CrowdfundingEasterEggPack) -> void:
	if pack.given_name_ids.is_empty():
		return
	var old_ids: PackedStringArray = catalog.get("person_given_name_ids", PackedStringArray())
	var old_text: PackedStringArray = catalog.get("person_given_name_text", PackedStringArray())
	var old_w: PackedInt32Array = catalog.get("person_given_name_weights", PackedInt32Array())
	var old_g: PackedStringArray = catalog.get("person_given_name_culture_group_ids", PackedStringArray())

	var rows: Array[Dictionary] = []
	var seen_ids := {}
	for i in range(old_ids.size()):
		var gid := String(old_ids[i])
		seen_ids[gid] = true
		rows.append({
			"id": gid,
			"text": String(old_text[i]),
			"weight": int(old_w[i]),
			"group": String(old_g[i]) if i < old_g.size() else "",
		})
	for i in range(pack.given_name_ids.size()):
		var gid := String(pack.given_name_ids[i]).strip_edges()
		var txt := String(pack.given_name_text[i]).strip_edges()
		var w := int(pack.given_name_weights[i])
		if gid.is_empty() or txt.is_empty() or w <= 0 or seen_ids.has(gid):
			continue
		seen_ids[gid] = true
		rows.append({
			"id": gid,
			"text": txt,
			"weight": w,
			"group": PATRON_CULTURE_GROUP_ID,
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.id) < String(b.id))

	var new_ids := PackedStringArray()
	var new_text := PackedStringArray()
	var new_w := PackedInt32Array()
	var new_g := PackedStringArray()
	for row in rows:
		new_ids.append(String(row.id))
		new_text.append(String(row.text))
		new_w.append(int(row.weight))
		new_g.append(String(row.group))

	catalog["person_given_name_ids"] = new_ids
	catalog["person_given_name_text"] = new_text
	catalog["person_given_name_weights"] = new_w
	catalog["person_given_name_culture_group_ids"] = new_g
	var pcols := {
		"person_given_name_pack_id": String(catalog.get("person_given_name_pack_id", "default_zh")),
		"person_given_name_ids": new_ids,
		"person_given_name_text": new_text,
		"person_given_name_weights": new_w,
		"person_given_name_culture_group_ids": new_g,
	}
	var ph := hash(pcols)
	catalog["person_catalog_hash"] = 1 if ph == 0 else ph


static func _recompute_economy_hashes(catalog: Dictionary) -> void:
	var CatalogIO = preload("res://scripts/economy/economy_catalog_io.gd")
	catalog.erase("ok")
	catalog.erase("catalog_hash")
	catalog.erase("catalog_compat_hash_v39")
	catalog.erase("family_catalog_compat_hash_v39")
	var family_v39_columns := {
		"family_surname_pack_id": catalog.family_surname_pack_id,
		"family_surname_ids": catalog.family_surname_ids,
		"family_surname_text": catalog.family_surname_text,
		"family_surname_weights": catalog.family_surname_weights,
	}
	var family_v39_hash := hash(family_v39_columns)
	if family_v39_hash == 0:
		family_v39_hash = 1
	var catalog_v39 := catalog.duplicate(true)
	for key in ["ethnicity_culture_group_ids", "family_culture_group_ids",
			"family_culture_group_display_names", "family_culture_group_naming_formats",
			"family_culture_group_separators", "family_culture_group_suffixes",
			"family_surname_culture_group_ids", "person_given_name_culture_group_ids",
			"historical_figure_pack_id", "historical_figure_share_q16",
			"historical_figure_surname_indices", "historical_figure_given_name_indices",
			"historical_figure_weights"]:
		catalog_v39.erase(key)
	catalog_v39["family_catalog_hash"] = family_v39_hash
	catalog["family_catalog_compat_hash_v39"] = family_v39_hash
	catalog["catalog_compat_hash_v39"] = CatalogIO._catalog_hash_impl.call(catalog_v39, null)
	catalog["catalog_hash"] = CatalogIO._catalog_hash_impl.call(catalog, null)
	catalog["ok"] = true
