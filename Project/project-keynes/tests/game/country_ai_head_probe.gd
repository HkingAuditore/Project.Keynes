extends "res://tests/game/country_ai_branch.gd"

# Offline only. Capture each domain head on the preceding committed day,
# not after the treatment. Report nominal cost, not a forecast of spending.
func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	if not await super._wait_golden_read_boundary(host, economy, day):
		return false
	if OS.get_environment("PK_AI_SURVEY") != "1" or OS.has_environment("PK_AI_BRANCH_DAY"):
		return false
	var handles := OS.get_environment("PK_AI_BUILD_HANDLES").split(",", false)
	if handles.size() != 3:
		return false
	var slot := posmod(-day - 1, 5)
	if slot < 1 or slot > 3 or day >= int(OS.get_environment("PK_AI_DAY")):
		return true
	var handle := int(handles[slot - 1])
	var country = host.get_generator().get_country_facade()
	var view: Dictionary = country.research_snapshot(handle)
	if not view.get("ok", false) or view.country_handle != handle or view.last_research_day != day:
		return false
	var catalog: Dictionary = country.native_catalog()
	var costs: PackedInt64Array = catalog.technology_costs
	var queue: PackedInt32Array = view.queue_technology_indices
	var offsets: PackedInt32Array = view.queue_offsets
	var rows := []
	for domain in 4:
		var length: int = offsets[domain+1] - offsets[domain]
		if length == 0:
			rows.append(null)
			continue
		var head := queue[offsets[domain]]
		if head < 0 or head >= costs.size():
			return false
		rows.append({"head":head, "cost":costs[head], "length":length,
			"progress":view.technology_progress[head], "weight":view.domain_weights_bp[domain]})
	print("AI_HEAD=" + JSON.stringify({"day":day,"handle":handle,"heads":rows}))
	return true