extends RefCounted

## 地块级批量税收命令组装与校验。
## 所有写操作均拆分为既有原生 opcode 并按 CHUNK_LIMIT 分块提交到同一 effective_day，
## 不引入新模拟公式或新存档字段，任一参数非法则整批拒绝不留半途改写。

const CHUNK_LIMIT := 256
const KIND_IDS := {
	"income": 0,
	"consumption": 1,
	"business": 2,
	"import": 3,
	"export": 4,
}


static func set_cell_tax_override_group_basis_points(host, handle: int, cell: int, kind: int,
		item_ids: PackedStringArray, rate_basis_points: int,
		effective_day: int, sequence: int, assessment_mode: int = 0) -> Dictionary:
	if not host.is_configured():
		return {"ok": false, "reason": "country facade is not configured"}
	if cell < 0:
		return {"ok": false, "reason": "invalid cell index"}
	if kind < host.TaxKind.INCOME or kind > host.TaxKind.EXPORT:
		return {"ok": false, "reason": "invalid tax kind"}
	if assessment_mode != host.TAX_MODE_PERCENT_BP and assessment_mode != host.TAX_MODE_ABSOLUTE:
		return {"ok": false, "reason": "invalid tax assessment mode"}
	if not host._tax_value_valid(assessment_mode, rate_basis_points):
		return {"ok": false, "reason": "tax value out of range for assessment mode"}
	if item_ids.is_empty():
		return {"ok": false, "reason": "empty tax group"}
	var commands: Array[Dictionary] = []
	for index in item_ids.size():
		var item_id := item_ids[index]
		var item: int = host._tax_item_index(kind, item_id)
		if item < 0:
			return {"ok": false, "reason": "unknown tax item: %s" % String(item_id)}
		commands.append({
			"opcode": host.Opcode.SET_CELL_TAX_OVERRIDE,
			"target_handle": handle,
			"cell": cell,
			"tax_kind": kind,
			"tax_item": item,
			"stable_id": String(item_id),
			"tax_rate_basis_points": rate_basis_points,
			"tax_assessment_mode": assessment_mode,
			"effective_day": effective_day,
			"sequence": sequence,
		})
	return _submit_chunked(host, commands)


static func clear_cell_tax_override_group(host, handle: int, cell: int, kind: int,
		item_ids: PackedStringArray, effective_day: int, sequence: int) -> Dictionary:
	if not host.is_configured():
		return {"ok": false, "reason": "country facade is not configured"}
	if cell < 0:
		return {"ok": false, "reason": "invalid cell index"}
	if kind < host.TaxKind.INCOME or kind > host.TaxKind.EXPORT:
		return {"ok": false, "reason": "invalid tax kind"}
	if item_ids.is_empty():
		return {"ok": false, "reason": "empty tax group"}
	var commands: Array[Dictionary] = []
	for index in item_ids.size():
		var item_id := item_ids[index]
		var item: int = host._tax_item_index(kind, item_id)
		if item < 0:
			return {"ok": false, "reason": "unknown tax item: %s" % String(item_id)}
		commands.append({
			"opcode": host.Opcode.CLEAR_CELL_TAX_OVERRIDE,
			"target_handle": handle,
			"cell": cell,
			"tax_kind": kind,
			"tax_item": item,
			"stable_id": String(item_id),
			"effective_day": effective_day,
			"sequence": sequence,
		})
	return _submit_chunked(host, commands)


static func clear_cells_tax_policy(host, handle: int, cells: PackedInt32Array,
		effective_day: int, sequence: int) -> Dictionary:
	if not host.is_configured():
		return {"ok": false, "reason": "country facade is not configured"}
	if cells.is_empty():
		return {"ok": false, "reason": "empty cell batch"}
	var commands: Array[Dictionary] = []
	var seen := {}
	for cell in cells:
		if cell < 0:
			return {"ok": false, "reason": "invalid cell index: %d" % cell}
		if seen.has(cell):
			continue
		seen[cell] = true
		commands.append({
			"opcode": host.Opcode.CLEAR_CELL_TAX_POLICY,
			"target_handle": handle,
			"cell": cell,
			"effective_day": effective_day,
			"sequence": sequence,
		})
	return _submit_chunked(host, commands)


static func apply_cells_tax_profile(host, handle: int, cells: PackedInt32Array,
		profile: Dictionary, effective_day: int, sequence: int) -> Dictionary:
	if not host.is_configured():
		return {"ok": false, "reason": "country facade is not configured"}
	if cells.is_empty():
		return {"ok": false, "reason": "empty cell batch"}
	if profile.is_empty():
		return {"ok": false, "reason": "empty tax profile"}
	var clear_existing := bool(profile.get("clear_existing", true))
	var parsed_defaults: Array[Dictionary] = []
	for raw in profile.get("defaults", []):
		if not (raw is Dictionary):
			return {"ok": false, "reason": "invalid default entry"}
		var entry: Dictionary = raw
		var kind_id := _resolve_kind_id(entry.get("kind", -1))
		if kind_id < host.TaxKind.INCOME or kind_id > host.TaxKind.EXPORT:
			return {"ok": false, "reason": "invalid tax kind in profile"}
		var mode := int(entry.get("mode", host.TAX_MODE_PERCENT_BP))
		var rate := int(entry.get("rate", 0))
		if mode != host.TAX_MODE_PERCENT_BP and mode != host.TAX_MODE_ABSOLUTE:
			return {"ok": false, "reason": "invalid tax assessment mode in profile"}
		if not host._tax_value_valid(mode, rate):
			return {"ok": false, "reason": "tax value out of range in profile"}
		parsed_defaults.append({"kind": kind_id, "rate": rate, "mode": mode})
	var parsed_overrides: Array[Dictionary] = []
	for raw in profile.get("overrides", []):
		if not (raw is Dictionary):
			return {"ok": false, "reason": "invalid override entry"}
		var entry: Dictionary = raw
		var kind_id := _resolve_kind_id(entry.get("kind", -1))
		if kind_id < host.TaxKind.INCOME or kind_id > host.TaxKind.EXPORT:
			return {"ok": false, "reason": "invalid tax kind in profile override"}
		var item_id := String(entry.get("item_id", "")).strip_edges()
		var item: int = host._tax_item_index(kind_id, StringName(item_id))
		if item_id.is_empty() or item < 0:
			return {"ok": false, "reason": "unknown tax item in profile: %s" % item_id}
		var mode := int(entry.get("mode", host.TAX_MODE_PERCENT_BP))
		var rate := int(entry.get("rate", 0))
		if mode != host.TAX_MODE_PERCENT_BP and mode != host.TAX_MODE_ABSOLUTE:
			return {"ok": false, "reason": "invalid tax assessment mode in profile override"}
		if not host._tax_value_valid(mode, rate):
			return {"ok": false, "reason": "tax value out of range in profile override"}
		parsed_overrides.append({
			"kind": kind_id, "item": item, "stable_id": item_id, "rate": rate, "mode": mode,
		})
	if not clear_existing and parsed_defaults.is_empty() and parsed_overrides.is_empty():
		return {"ok": false, "reason": "profile has no operations"}
	var unique_cells := PackedInt32Array()
	var seen := {}
	for cell in cells:
		if cell < 0:
			return {"ok": false, "reason": "invalid cell index: %d" % cell}
		if not seen.has(cell):
			seen[cell] = true
			unique_cells.append(cell)
	var commands: Array[Dictionary] = []
	for cell in unique_cells:
		if clear_existing:
			commands.append({
				"opcode": host.Opcode.CLEAR_CELL_TAX_POLICY,
				"target_handle": handle,
				"cell": cell,
				"effective_day": effective_day,
				"sequence": sequence,
			})
		for entry in parsed_defaults:
			commands.append({
				"opcode": host.Opcode.SET_CELL_TAX_DEFAULT,
				"target_handle": handle,
				"cell": cell,
				"tax_kind": int(entry.kind),
				"tax_rate_basis_points": int(entry.rate),
				"tax_assessment_mode": int(entry.mode),
				"effective_day": effective_day,
				"sequence": sequence,
			})
		for entry in parsed_overrides:
			commands.append({
				"opcode": host.Opcode.SET_CELL_TAX_OVERRIDE,
				"target_handle": handle,
				"cell": cell,
				"tax_kind": int(entry.kind),
				"tax_item": int(entry.item),
				"stable_id": String(entry.stable_id),
				"tax_rate_basis_points": int(entry.rate),
				"tax_assessment_mode": int(entry.mode),
				"effective_day": effective_day,
				"sequence": sequence,
			})
	var res := _submit_chunked(host, commands)
	res["cell_count"] = unique_cells.size()
	return res


static func _resolve_kind_id(value: Variant) -> int:
	if value is int:
		return int(value)
	return int(KIND_IDS.get(String(value), -1))


static func _submit_chunked(host, commands: Array[Dictionary]) -> Dictionary:
	if commands.is_empty():
		return {"ok": false, "reason": "empty command batch"}
	var offset := 0
	var last_result: Dictionary = {"ok": true}
	var total := commands.size()
	while offset < total:
		var end_idx := mini(offset + CHUNK_LIMIT, total)
		var chunk: Array[Dictionary] = []
		for i in range(offset, end_idx):
			chunk.append(commands[i])
		last_result = host.submit(chunk)
		if not bool(last_result.get("ok", false)):
			last_result["group_size"] = total
			last_result["submitted_before_error"] = offset
			return last_result
		offset = end_idx
	last_result["group_size"] = total
	return last_result
