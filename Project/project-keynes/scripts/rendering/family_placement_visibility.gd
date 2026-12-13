extends RefCounted
## Read-only projection of a published placement onto the map actually on screen.
## Never redact in place: the same signed quote is used for dispatch.

static func visible(frame: MapDrawnFrame, cell: int) -> bool:
	return frame != null and frame.valid and cell >= 0 and cell < frame.visible.size() \
		and cell < frame.explored.size() and frame.visible[cell] != 0

static func project(frame: MapDrawnFrame, info: Dictionary, source: int, target: int) -> Dictionary:
	if frame == null or not frame.valid or frame.day < 0 or info.get("day", -1) != frame.day \
		or target < 0 or info.get("target_cell", -1) != target or target >= frame.explored.size() \
		or target >= frame.visible.size(): return {}
	var local := visible(frame, target)
	if not local and not frame.explored[target]: return {}
	var view := {"known":false, "stable_id":info.get("stable_id", 0)}
	if visible(frame, source) and not info.get("departure", {}).is_empty():
		view.departure = info.departure
	if not local or not info.get("known", false): return view
	view.known = true
	view.manufacturing_groups = info.manufacturing_groups
	view.potential = {"rows":[]}
	for row: Dictionary in info.potential.rows:
		if not row.provider:
			view.potential.rows.append(row)
			continue
		var primary := int(row.get("provider_cell", -1))
		var cells := PackedInt32Array()
		for cell in row.get("provider_cells", [primary]):
			if visible(frame, cell): cells.append(cell)
		# A hidden primary may have another visible water source. Preserve
		# that coverage without assigning the hidden family's name to it.
		var projected := {"rule_id":row.rule_id, "combo":row.combo, "provider_cells":cells,
			"provider":not cells.is_empty(), "unknown":cells.is_empty()}
		if cells.has(primary): projected.provider_surname = row.get("provider_surname", "")
		if row.has("workshop_days"): projected.workshop_days = row.workshop_days
		view.potential.rows.append(projected)
	return view
