extends RefCounted

## Builds read-only local construction row hints (existing/pending counts,
## primary output market price signal, hover preview market/labor context, and
## regime guidance metadata) from snapshots already loaded by CellInspectorViewModel.

const OverviewEmployment = preload("res://scripts/ui/cell_inspector/overview_employment.gd")
const RegimeCatalogScript = preload("res://scripts/country/political_regime_catalog.gd")

static var _regime_catalog: PoliticalRegimeCatalog = null


static func regime_display_name(summary: Dictionary) -> String:
	var regime_key := String(summary.get("political_regime_key", "")).strip_edges()
	if regime_key.is_empty():
		var politics: Variant = summary.get("politics", {})
		if politics is Dictionary:
			regime_key = String((politics as Dictionary).get("regime_key", "")).strip_edges()
	if regime_key.is_empty():
		return "当前体制"
	if _regime_catalog == null:
		_regime_catalog = RegimeCatalogScript.load_default()
	if _regime_catalog != null:
		var defn: PoliticalRegimeDefinition = _regime_catalog.definition_for(StringName(regime_key))
		if defn != null and not defn.display_name.strip_edges().is_empty():
			return defn.display_name.strip_edges()
	return "当前体制"


static func cell_district_id(host, cell_idx: int) -> int:
	if cell_idx < 0 or host == null:
		return 0
	var generator: Variant = host.get("_generator")
	if generator == null or not generator.has_method("get_country_facade"):
		return 0
	var country = generator.get_country_facade()
	if country == null or not country.has_method("cell_district_info"):
		return 0
	var info: Dictionary = country.cell_district_info(cell_idx)
	if not bool(info.get("ok", false)) or not bool(info.get("is_covered", false)):
		return 0
	return maxi(0, int(info.get("district_id", 0)))


static func existing_and_pending_counts(snapshot: Dictionary) -> Dictionary:
	var existing := {}
	var pending := {}
	if snapshot.is_empty():
		return {"existing": existing, "pending": pending}
	var counts: PackedInt64Array = snapshot.get("building_counts_by_type", PackedInt64Array())
	for type_id in range(counts.size()):
		var c := int(counts[type_id])
		if c > 0:
			existing[type_id] = c
	var c_types: PackedInt32Array = snapshot.get("construction_type_ids", PackedInt32Array())
	var c_counts: PackedInt64Array = snapshot.get("construction_counts", PackedInt64Array())
	for i in range(mini(c_types.size(), c_counts.size())):
		var tid := int(c_types[i])
		var cnt := int(c_counts[i])
		if tid >= 0 and cnt > 0:
			pending[tid] = int(pending.get(tid, 0)) + cnt
	return {"existing": existing, "pending": pending}


static func market_signal_by_good(market: Dictionary) -> Dictionary:
	var out := {}
	if market.is_empty() or not bool(market.get("ok", false)):
		return out
	var good_ids: PackedStringArray = market.get("good_ids", PackedStringArray())
	if good_ids.is_empty():
		return out
	var prices: PackedInt32Array = market.get("price", PackedInt32Array())
	var anchors: PackedInt32Array = market.get("cost_anchor_price", PackedInt32Array())
	var shortage_q16: PackedInt32Array = market.get("shortage_q16", PackedInt32Array())
	var tech: PackedByteArray = market.get("good_technology_available", PackedByteArray())
	var enforce_tech := tech.size() == good_ids.size()
	for i in range(good_ids.size()):
		if enforce_tech and int(tech[i]) == 0:
			continue
		var gid := String(good_ids[i])
		var price_raw := int(prices[i]) if i < prices.size() else 0
		if price_raw <= 0:
			continue
		var anchor_raw := int(anchors[i]) if i < anchors.size() else 0
		var ratio := float(price_raw) / float(anchor_raw) if anchor_raw > 0 else 1.0
		var delta_pct := int(round((ratio - 1.0) * 100.0)) if anchor_raw > 0 else 0
		var shortage_pct := float(maxi(0, int(shortage_q16[i]))) * 100.0 / 65536.0 \
			if i < shortage_q16.size() else 0.0
		var profile = GoodProfileRegistry.profile_by_id(gid)
		var display_name := String(profile.display_name) \
			if profile != null and not String(profile.display_name).is_empty() else gid
		var tone := "neutral"
		if shortage_pct >= 5.0 or delta_pct >= 15:
			tone = "risk"
		elif delta_pct <= -15:
			tone = "good"
		out[gid] = {
			"good_id": gid,
			"name": display_name,
			"price_raw": price_raw,
			"price_text": _format_price(price_raw),
			"ratio": ratio,
			"delta_pct": delta_pct,
			"shortage_pct": shortage_pct,
			"tone": tone,
		}
	return out


static func primary_output_market_signal(placement: Dictionary,
		market_signals: Dictionary) -> Dictionary:
	if placement.is_empty() or market_signals.is_empty():
		return {"text": "", "tone": ""}
	var output_ids: PackedStringArray = placement.get("output_good_ids", PackedStringArray())
	if output_ids.is_empty():
		return {"text": "", "tone": ""}
	var best: Dictionary = {}
	var best_score := -1.0
	for raw_id in output_ids:
		var sig: Dictionary = market_signals.get(String(raw_id), {})
		if sig.is_empty():
			continue
		var shortage := float(sig.get("shortage_pct", 0.0))
		var delta := int(sig.get("delta_pct", 0))
		var score := shortage * 2.0 + absf(float(delta))
		if score > best_score:
			best_score = score
			best = sig
	if best.is_empty():
		return {"text": "", "tone": ""}
	var shortage_pct := float(best.get("shortage_pct", 0.0))
	var delta_pct := int(best.get("delta_pct", 0))
	var good_name := String(best.get("name", ""))
	if shortage_pct >= 5.0:
		var suffix := " %+d%%" % delta_pct if delta_pct != 0 else " 缺货"
		return {"text": "产%s%s" % [good_name, suffix], "tone": "good"}
	if delta_pct >= 10:
		return {"text": "产%s +%d%%" % [good_name, delta_pct], "tone": "good"}
	if delta_pct <= -12:
		return {"text": "产%s %d%%" % [good_name, delta_pct], "tone": "warn"}
	return {"text": "", "tone": ""}


static func enrich_preview(preview: Dictionary, placement: Dictionary,
		market_signals: Dictionary, pop_summary: Dictionary) -> Dictionary:
	if preview.is_empty() or (market_signals.is_empty() and pop_summary.is_empty()):
		return preview
	var outputs: Array = preview.get("outputs", [])
	var output_ids: PackedStringArray = placement.get("output_good_ids", PackedStringArray())
	if not market_signals.is_empty():
		for i in range(mini(outputs.size(), output_ids.size())):
			var row: Dictionary = outputs[i]
			var sig: Dictionary = market_signals.get(String(output_ids[i]), {})
			if sig.is_empty():
				continue
			row["detail"] = _market_row_detail(sig)
		var inputs: Array = preview.get("inputs", [])
		var input_ids: PackedStringArray = placement.get("input_good_ids", PackedStringArray())
		var good_idx := 0
		for i in range(inputs.size()):
			var row: Dictionary = inputs[i]
			if String(row.get("detail", "")) == "自然资源":
				continue
			if good_idx < input_ids.size():
				var sig: Dictionary = market_signals.get(String(input_ids[good_idx]), {})
				if not sig.is_empty():
					row["detail"] = _market_row_detail(sig)
				good_idx += 1
	if not pop_summary.is_empty() and bool(pop_summary.get("ok", false)) \
			and int(pop_summary.get("population", 0)) > 0:
		var jobs: Array = preview.get("jobs", [])
		if not jobs.is_empty():
			var emp := OverviewEmployment.from_snapshot(pop_summary)
			var unemployed := emp[1]
			var openings := maxi(0, int(pop_summary.get("job_openings",
				maxi(0, int(pop_summary.get("job_capacity", 0))
				- int(pop_summary.get("jobs_filled", 0))))))
			var labor_note := "本地失业 %s" % UITokens.format_compact_number_cn(float(unemployed), 1) \
				if unemployed > 0 else ("本地空岗 %s" % UITokens.format_compact_number_cn(
					float(openings), 1) if openings > 0 else "本地满员")
			var first_job: Dictionary = jobs[0]
			var role_label := String(first_job.get("detail", ""))
			first_job["detail"] = "%s · %s" % [role_label, labor_note] \
				if not role_label.is_empty() else labor_note
	return preview


static func population_summary_safe(host, cell_idx: int) -> Dictionary:
	if cell_idx < 0 or host == null:
		return {}
	var delegate: Variant = host.get("_Overview_delegate")
	if delegate == null or not delegate.has_method("_population_summary"):
		return {}
	var pop: Variant = delegate._population_summary(host, cell_idx)
	return pop as Dictionary if pop is Dictionary else {}


static func _market_row_detail(sig: Dictionary) -> String:
	var price_text := String(sig.get("price_text", ""))
	var delta := int(sig.get("delta_pct", 0))
	var shortage := float(sig.get("shortage_pct", 0.0))
	var parts := PackedStringArray()
	if not price_text.is_empty():
		parts.append("市价 %s" % price_text)
	if abs(delta) >= 5:
		parts.append("%+d%%" % delta)
	if shortage >= 5.0:
		parts.append("缺货")
	return " · ".join(parts)


static func _format_price(price_raw: int) -> String:
	var val := float(price_raw) / 10000.0
	if val < 0.01 and price_raw > 0:
		return "%.4f" % val
	return UITokens.format_compact_number_cn(val, 2)
