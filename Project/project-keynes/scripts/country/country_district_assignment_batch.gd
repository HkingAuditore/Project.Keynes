extends RefCounted
class_name CountryDistrictAssignmentBatch

## 行政区划手动划界(地块锁定)的命令组装。
## 一次涂抹被拆成逐格的既有原生 opcode(38 划入、39 解除),按点击顺序提交到同一
## effective_day。单次请求受 CHUNK_LIMIT 限制；超过时在提交前整批拒绝，避免前面
## 分块已经受理、调用方却只拿到最后一块回执。每条命令由后台独立校验(范围、相邻、
## 治所保护、费用),前台不判断归属是否合法,只负责按顺序转发。

const CHUNK_LIMIT := 256


## 先解除后划入:预览与提交使用同一顺序,保证后点的地块相邻于先点的地块。
static func submit_boundary_changes(host, handle: int, district_id: int,
		assign_cells: PackedInt32Array, release_cells: PackedInt32Array,
		effective_day: int, sequence: int = 0) -> Dictionary:
	if not host.is_configured():
		return {"ok": false, "reason": "country facade is not configured"}
	if assign_cells.is_empty() and release_cells.is_empty():
		return {"ok": false, "reason": "empty boundary change"}
	if assign_cells.size() + release_cells.size() > CHUNK_LIMIT:
		return {"ok": false, "reason": "boundary change exceeds single request limit"}
	if not assign_cells.is_empty() and district_id <= 0:
		return {"ok": false, "reason": "invalid district"}
	var commands: Array[Dictionary] = []
	for cell in release_cells:
		if cell < 0:
			return {"ok": false, "reason": "invalid cell index"}
		commands.append({
			"opcode": host.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT,
			"target_handle": handle,
			"cell": cell,
			"effective_day": effective_day,
			"sequence": sequence,
		})
	for cell in assign_cells:
		if cell < 0:
			return {"ok": false, "reason": "invalid cell index"}
		commands.append({
			"opcode": host.Opcode.ASSIGN_CELL_TO_DISTRICT,
			"target_handle": handle,
			"technology": district_id,
			"cell": cell,
			"effective_day": effective_day,
			"sequence": sequence,
		})
	return _submit_chunked(host, commands)


static func _submit_chunked(host, commands: Array[Dictionary]) -> Dictionary:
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
