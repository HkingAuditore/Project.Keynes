extends "res://tests/game/country_ai_continuity.gd"

# Audit only: read the published, post-commit queue without admitting a new day.
# Unlike the pre-command branch row, this view can confirm who got the points.
func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	if not await super._wait_golden_read_boundary(host, economy, day):
		return false
	var first := int(OS.get_environment("PK_AI_DAY"))
	if day not in [first, first+30, first+90]:
		return true
	var handle := int(OS.get_environment("PK_AI_PROBE_HANDLE"))
	var country = host.get_generator().get_country_facade()
	var view: Dictionary = country.research_snapshot(handle)
	if not view.get("ok", false) or int(view.get("country_handle", -1)) != handle or int(view.get("last_research_day", -1)) != day:
		push_error("research publication does not match intervention day %d" % day)
		return false
	var sample := {"day": day, "handle": handle}
	for key in ["technology_states", "technology_progress", "queue_offsets", "queue_technology_indices", "domain_weights_bp"]:
		sample[key] = Array(view[key])
	for key in ["technology_points_stock", "purchased_total", "consumed_total", "progress_total", "completed_total"]:
		sample[key] = view[key]
	print("AI_RESEARCH=" + JSON.stringify(sample))
	return true
