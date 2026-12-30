extends RefCounted

## Builds the country dossier's section snapshots.

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const LocalArmyPopulation = preload("res://scripts/ui/local_army_population.gd")


static func build_summary_snapshot(owner: CountryViewModel, country_handle: int, summary: Dictionary,
		ui_snapshot: Dictionary = {}) -> Dictionary:
	var shell: Dictionary = ui_snapshot.get("summary", summary) \
		if bool(ui_snapshot.get("ok", false)) else summary
	var revision_components: Dictionary = ui_snapshot.get(
		"revision_components", {}).duplicate(false)
	var published_day := int(ui_snapshot.get("published_day", -1))
	if published_day < 0 and owner._generator != null and \
			owner._generator.has_method("get_country_facade"):
		var facade = owner._generator.get_country_facade()
		if facade != null and facade.has_method("report"):
			published_day = int(facade.report().get("last_committed_day", -1))
	return {
		"available": true,
		"country_name": String(shell.get("country_name", "未命名国家")),
		"country_id": String(shell.get("country_id", "")),
		"territory_count": int(shell.get("territory_count", 0)),
		"technology_count": int(shell.get("technology_count", 0)),
		"country_handle": country_handle,
		"country_state_version": int(ui_snapshot.get("country_state_version", 0)),
		"country_generation": int(ui_snapshot.get("country_generation", 0)),
		"revision": int(ui_snapshot.get("revision",
			ui_snapshot.get("country_state_version", 0))),
		"revision_components": revision_components,
		"economy_trade_revision": int(ui_snapshot.get(
			"economy_trade_revision", 0)),
		"economy_class_opinion_revision": int(ui_snapshot.get(
			"economy_class_opinion_revision", 0)),
		"ideology_support_revision": int(ui_snapshot.get(
			"ideology_support_revision", 0)),
		"current_day": published_day,
	}



static func build_technology_snapshot(owner: CountryViewModel, country_handle: int, facade,
		ui_snapshot: Dictionary) -> Dictionary:
	var compact_ok := bool(ui_snapshot.get("ok", false))
	var compact_research = ui_snapshot.get("research", null) if compact_ok else null
	var compact_states = compact_research.get("technology_states", null) \
		if compact_research is Dictionary else null
	var compact_research_ok: bool = compact_research is Dictionary \
		and (not compact_research.has("ok") or bool(compact_research.get("ok", false))) \
		and compact_states is PackedInt32Array and not (compact_states as PackedInt32Array).is_empty()
	var research: Dictionary = compact_research if compact_research_ok \
		else (facade.research_snapshot(country_handle) \
		if facade != null and facade.has_method("research_snapshot") else {})
	var compact_signals = ui_snapshot.get("research_signals", null) if compact_ok else null
	var signals_ok: bool = compact_signals is Dictionary \
		and (not compact_signals.has("ok") or bool(compact_signals.get("ok", false)))
	research["research_signal_snapshot"] = compact_signals if signals_ok \
		else (facade.research_signal_snapshot(country_handle) \
		if facade != null and facade.has_method("research_signal_snapshot") else {})
	return {
		"research": research,
		"development": owner._development_model(country_handle, research),
	}



static func build_economy_snapshot(owner: CountryViewModel, country_handle: int, facade, economy_facade,
		ui_snapshot: Dictionary, start_cell: int) -> Dictionary:
	var compact_ok := bool(ui_snapshot.get("ok", false))
	# 紧凑快照按分页装配。键缺席不是一份 0% 税制，必须回退到权威查询。
	var tax_policy := _dict_or_facade(ui_snapshot, "tax_policy", compact_ok,
		facade, "tax_policy_snapshot", country_handle)
	var fiscal := _dict_or_facade(ui_snapshot, "fiscal", compact_ok,
		facade, "fiscal_snapshot", country_handle)
	var trade_summary: Dictionary = ui_snapshot.get("trade_summary", {}) if compact_ok \
		else (economy_facade.country_trade_snapshot(country_handle, "summary", 0, 1) \
		if economy_facade != null and economy_facade.has_method(
			"country_trade_snapshot") else {"ok": false,
			"reason": "country trade API unavailable"})
	owner._record_economy_pending(trade_summary)
	var country_snapshot := _dict_or_facade(ui_snapshot, "country_snapshot", compact_ok,
		facade, "snapshot", country_handle)
	var tax_availability := owner._tax_availability(economy_facade, start_cell)
	var treasury: Dictionary = CountryViewModel.present_treasury(ui_snapshot.get("treasury", {})) \
		if compact_ok else owner._treasury_model(facade, country_handle)
	var districts: Dictionary = ui_snapshot.get("districts", {})
	if districts.is_empty() and facade != null and facade.has_method("districts_snapshot"):
		districts = facade.districts_snapshot(country_handle)
	return {
		"treasury": treasury,
		"tax_policy": tax_policy,
		"tax_presentation": CountryViewModel.present_tax_policy(tax_policy,
			country_snapshot.get("technology_ids", PackedStringArray()),
			tax_availability),
		"fiscal": fiscal,
		"trade_summary": trade_summary,
		"districts": districts,
	}



static func build_ideology_snapshot(owner: CountryViewModel, country_handle: int, ui_snapshot: Dictionary) -> Dictionary:
	var native_ideology: Dictionary = ui_snapshot.get("ideology", {})
	var ideology_facade = owner._generator.get_ideology_facade() \
		if owner._generator != null and owner._generator.has_method("get_ideology_facade") else null
	if bool(native_ideology.get("ok", false)) and ideology_facade != null:
		if ideology_facade != owner._ideology_catalog_facade:
			owner._ideology_catalog_facade = ideology_facade
			owner._ideology_catalog_cache = {}
		var ideology_catalog := owner._ideology_catalog_cache
		if ideology_catalog.is_empty():
			ideology_catalog = ideology_facade.catalog_view()
			if bool(ideology_catalog.get("ok", false)):
				owner._ideology_catalog_cache = ideology_catalog
		return {
			"ideology": owner._decorate_ideology({
				"available": true,
				"facade": ideology_facade,
				"snapshot": native_ideology,
				"catalog": ideology_catalog,
			}, country_handle),
		}
	return {"ideology": owner._ideology_model(country_handle)}



static func build_politics_snapshot(owner: CountryViewModel, country_handle: int, ui_snapshot: Dictionary) -> Dictionary:
	var ideology := owner.build_ideology_snapshot(country_handle, ui_snapshot)
	var country_facade = owner._generator.get_country_facade() \
		if owner._generator != null and owner._generator.has_method("get_country_facade") else null
	var native: Dictionary = ui_snapshot.get("politics", {})
	if native.is_empty() and country_facade != null and \
		country_facade.has_method("political_regime_snapshot"):
		native = country_facade.political_regime_snapshot(country_handle)
	var catalog := owner._political_regime_catalog_cache
	if country_facade != null and country_facade != owner._political_regime_catalog_facade:
		owner._political_regime_catalog_facade = country_facade
		owner._political_regime_catalog_cache = {}
		catalog = {}
	if catalog.is_empty() and country_facade != null and \
		country_facade.has_method("political_regime_catalog_view"):
		catalog = country_facade.political_regime_catalog_view()
		if bool(catalog.get("ok", false)):
			owner._political_regime_catalog_cache = catalog
	var regime := CountryViewModel._present_political_regime(native, catalog,
		owner._present_profession_ids(country_handle))
	var districts: Dictionary = ui_snapshot.get("districts", {})
	if districts.is_empty() and country_facade != null \
			and country_facade.has_method("districts_snapshot"):
		districts = country_facade.districts_snapshot(country_handle)
	var economy_facade = owner._generator.get_economy_facade() \
		if owner._generator != null and owner._generator.has_method("get_economy_facade") else null
	var map_data = owner._map
	var compact_ok := bool(ui_snapshot.get("ok", false))
	# 政务分页的紧凑快照只有体制和区划，不含税务、财政与已完成科技。
	var tax_policy := _dict_or_facade(ui_snapshot, "tax_policy", compact_ok,
		country_facade, "tax_policy_snapshot", country_handle)
	var fiscal := _dict_or_facade(ui_snapshot, "fiscal", compact_ok,
		country_facade, "fiscal_snapshot", country_handle)
	var country_snapshot := _dict_or_facade(ui_snapshot, "country_snapshot", compact_ok,
		country_facade, "snapshot", country_handle)
	var districts_dossier: Dictionary = AdminDistrictViewModelScript.build(
		country_handle, country_facade, economy_facade, map_data,
		districts, tax_policy, fiscal,
		country_snapshot.get("technology_ids", PackedStringArray()),
		LocalArmyPopulation.resolve_military_facade(owner._generator))
	# 章首暂停时，家族名录、地名和聚落统计可能分批发布。不要把暂缺数据的卷宗缓存为终态。
	owner._record_economy_pending(districts_dossier)
	return {
		"politics": {"available": bool(regime.get("available", false)),
			"regime": regime, "ideology": ideology.get("ideology", {}),
			"districts": districts, "districts_dossier": districts_dossier},
		# Existing IdeologyWorkspace consumes this top-level row. Keeping the
		# child payload here avoids rebuilding or duplicating the ideology UI.
		"ideology": ideology.get("ideology", {}),
		"districts": districts,
		"districts_dossier": districts_dossier,
	}


## 紧凑快照里出现的字典直接用。键缺席或空字典时按方法名回退，避免把「没读到」显示成 0。
static func _dict_or_facade(ui_snapshot: Dictionary, key: String, compact_ok: bool,
		facade, method: String, country_handle: int) -> Dictionary:
	var packed: Variant = ui_snapshot.get(key, null) if compact_ok else null
	if packed is Dictionary and not (packed as Dictionary).is_empty():
		return packed
	if facade != null and facade.has_method(method):
		var loaded = facade.call(method, country_handle)
		if loaded is Dictionary:
			return loaded
	return {}


## 本国当前实际存在的职业（有人口队列）。读不到时返回 null，调用方不做过滤。
static func _present_profession_ids(owner: CountryViewModel, country_handle: int):
	var economy = owner._generator.get_economy_facade() \
		if owner._generator != null and owner._generator.has_method("get_economy_facade") else null
	if economy == null or not economy.has_method("country_economy_overview"):
		return null
	var page: Dictionary = economy.country_economy_overview(country_handle, "professions")
	owner._record_economy_pending(page)
	if not bool(page.get("ok", false)):
		return null
	page = LocalArmyPopulation.apply_to_country_professions(
		page, LocalArmyPopulation.for_country(owner._generator, country_handle))
	var present := {}
	var ids: PackedStringArray = page.get("profession_stable_ids", PackedStringArray())
	var population: PackedInt64Array = page.get("population", PackedInt64Array())
	for i in range(ids.size()):
		if i >= population.size() or int(population[i]) > 0:
			present[String(ids[i])] = true
	return present



static func _present_political_regime(snapshot: Dictionary,
		catalog: Dictionary, present_professions = null) -> Dictionary:
	if not bool(catalog.get("ok", false)):
		return {"available": false, "reason": "法律目录尚未就绪。"}
	var definitions: Array = RegimePresenter.enrich(catalog.get("definitions", []),
		present_professions)
	var def_by_id := {}
	for raw_definition in definitions:
		var defn: Dictionary = raw_definition
		def_by_id[String(defn.get("id", ""))] = defn

	var raw_slots: Array = catalog.get("slots", [])
	var active_by_slot := {}
	var snap_slot_ids: PackedStringArray = snapshot.get("slot_ids", PackedStringArray())
	var snap_slot_keys: PackedStringArray = snapshot.get("slot_regime_keys", PackedStringArray())
	for i in range(mini(snap_slot_ids.size(), snap_slot_keys.size())):
		active_by_slot[String(snap_slot_ids[i])] = String(snap_slot_keys[i])

	var raw_regime_key = snapshot.get("regime_key",
		snapshot.get("regime_stable_id", ""))
	var regime_id := String(raw_regime_key)
	if regime_id.is_empty() or raw_regime_key is int:
		var dense := int(snapshot.get("regime_index", snapshot.get("regime_id_index", -1)))
		if dense >= 0 and dense < definitions.size():
			regime_id = String((definitions[dense] as Dictionary).get("id", ""))
	if regime_id.is_empty() and not snap_slot_keys.is_empty():
		regime_id = String(snap_slot_keys[0])
	if regime_id.is_empty() and not raw_slots.is_empty():
		regime_id = String((raw_slots[0] as Dictionary).get("default_law_id", ""))
	if regime_id.is_empty() and not definitions.is_empty():
		regime_id = String((definitions[0] as Dictionary).get("id", ""))

	var current: Dictionary = (def_by_id.get(regime_id, {}) as Dictionary).duplicate(true)
	if current.is_empty():
		return {"available": false, "reason": "当前法律不在本局目录中。"}

	var capability_bits := int(snapshot.get("capability_bits", 0))
	var has_explicit_bits := snapshot.has("capability_bits")
	var can_build := bool(snapshot.get("can_treasury_construction",
		(capability_bits & 1) != 0 if has_explicit_bits
		else PackedStringArray(current.get("capability_keys", PackedStringArray())).has("treasury_construction")))
	var can_migrate := bool(snapshot.get("can_domestic_free_migration",
		(capability_bits & 2) != 0 if has_explicit_bits
		else PackedStringArray(current.get("capability_keys", PackedStringArray())).has("domestic_free_migration")))
	var can_private := bool(snapshot.get("can_private_investment",
		(capability_bits & 4) != 0 if has_explicit_bits
		else PackedStringArray(current.get("capability_keys", PackedStringArray())).has("private_investment")))
	var current_capabilities: Array = []
	if can_build:
		current_capabilities.append({"label": "国库建造"})
	if can_migrate:
		current_capabilities.append({"label": "国内自由流动"})
	if can_private:
		current_capabilities.append({"label": "民间自主投资与破产"})

	var locked_keys := PackedStringArray(snapshot.get("locked_regime_keys", PackedStringArray()))
	var incompatible_keys := PackedStringArray(snapshot.get("incompatible_regime_keys", PackedStringArray()))
	var incompatible_conflicts: Dictionary = snapshot.get("incompatible_conflicts", {})
	var gates := {}
	var visible_definitions: Array = []
	for raw_definition in definitions:
		var definition: Dictionary = raw_definition
		var id := String(definition.get("id", ""))
		var is_locked := locked_keys.has(id)
		var is_incompatible := incompatible_keys.has(id)
		definition["locked"] = is_locked
		definition["incompatible"] = is_incompatible
		definition["selectable"] = not is_locked and not is_incompatible
		if is_incompatible:
			var blocker_names := PackedStringArray()
			for blocker_id in incompatible_conflicts.get(id, PackedStringArray()):
				var bdef: Dictionary = def_by_id.get(String(blocker_id), {})
				blocker_names.append("《%s》" % String(bdef.get("display_name", blocker_id)))
			definition["lock_reason"] = "与%s互斥" % "、".join(blocker_names) \
				if not blocker_names.is_empty() else "与现行法律互斥"
		else:
			definition["lock_reason"] = ""
		var keys := PackedStringArray(definition.get("capability_keys", PackedStringArray()))
		gates[id] = {
			"treasury_construction": keys.has("treasury_construction"),
			"domestic_free_migration": keys.has("domestic_free_migration"),
			"private_investment": keys.has("private_investment"),
		}
		if not is_locked or id == regime_id or active_by_slot.values().has(id):
			visible_definitions.append(definition)

	var presented_slots: Array = []
	if not raw_slots.is_empty():
		for raw_slot in raw_slots:
			var slot_meta: Dictionary = raw_slot
			var sid := String(slot_meta.get("id", ""))
			var active_id := String(active_by_slot.get(sid, slot_meta.get("default_law_id", "")))
			var slot_options: Array = []
			var switchable_count := 0
			for raw_definition in definitions:
				var defn: Dictionary = raw_definition
				if String(defn.get("slot_id", "")) != sid:
					continue
				var did := String(defn.get("id", ""))
				if did != active_id and bool(defn.get("locked", false)):
					continue
				slot_options.append(defn)
				if did != active_id and bool(defn.get("selectable", true)):
					switchable_count += 1
			var active_def: Dictionary = def_by_id.get(active_id, {})
			presented_slots.append({
				"id": sid,
				"display_name": String(slot_meta.get("display_name", sid)),
				"icon_key": RegimePresenter.slot_icon(sid),
				"current_id": active_id,
				"current_name": String(active_def.get("display_name", active_id)),
				"switchable_count": switchable_count,
				"options": slot_options,
			})
	else:
		var fallback_switchable := 0
		for raw_definition in visible_definitions:
			var defn: Dictionary = raw_definition
			if String(defn.get("id", "")) != regime_id and bool(defn.get("selectable", true)):
				fallback_switchable += 1
		presented_slots.append({
			"id": "default",
			"display_name": "法律",
			"icon_key": &"country.politics",
			"current_id": regime_id,
			"current_name": String(current.get("display_name", regime_id)),
			"switchable_count": fallback_switchable,
			"options": visible_definitions,
		})

	var active_names := PackedStringArray()
	for raw_slot in presented_slots:
		var sname := String((raw_slot as Dictionary).get("current_name", ""))
		if not sname.is_empty():
			active_names.append(sname)
	var summary_name := " / ".join(active_names) if not active_names.is_empty() \
		else String(current.get("display_name", regime_id))
	return {
		"available": true,
		"regime_id": regime_id,
		"display_name": summary_name,
		"detail": String(current.get("detail", "")),
		"icon_key": current.get("icon_key", &"country.politics"),
		"capability_keys": PackedStringArray(current.get("capability_keys", PackedStringArray())),
		"capability_bits": capability_bits,
		"can_treasury_construction": can_build,
		"can_domestic_free_migration": can_migrate,
		"can_private_investment": can_private,
		"current_id": regime_id,
		"current_name": summary_name,
		"current_detail": String(current.get("detail", "")),
		"current_capabilities": current_capabilities,
		"slots": presented_slots,
		"active_by_slot": active_by_slot,
		"options": visible_definitions,
		"definitions": visible_definitions,
		"feature_gates": gates,
		"revision": int(snapshot.get("revision", snapshot.get("state_version", 0))),
	}
