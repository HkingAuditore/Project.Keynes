extends RefCounted

## 行政区划规划预览的地图绘制(新设治所、迁治与手动划界共用)。
## 三条分层:新归区(绿)、改划/待划入(金)、迁出/解除/飞地警示(红虚线);
## 手动锁定的地块另用小菱形标记,与自动划分的地块区分开。
## 必须在 DistrictHoverLayer 的 `_draw` 期间调用。

const HexUtilsScript = preload("res://scripts/geography/hex_utils.gd")


const Cells = preload("res://scripts/rendering/border_cells.gd")


static func build(layer, preview: Dictionary, pending: Array) -> ArrayMesh:
	var batch := Cells.new()
	var groups := [
		["abandoned_cells", Color(0.68, 0.28, 0.22), 2],
		["reassigned_cells", Color(0.94, 0.74, 0.28), 1],
		["newly_covered_cells", Color(0.32, 0.82, 0.54), 1],
	]
	for group in groups:
		for idx in preview.get(group[0], PackedInt32Array()):
			_add(batch, layer, idx, group[1], group[2])
	if not preview.get("valid", false):
		_add(batch, layer, preview.get("center_cell", -1), Color(0.82, 0.24, 0.20), 1)
	for item in pending:
		_add(batch, layer, item.cell, Color(0.82, 0.28, 0.20), 3)
	return batch.build()


static func _add(batch, layer, idx: int, color: Color, style: int) -> void:
	if idx < 0:
		return
	var pos = _cell_pos(layer, idx, Vector2.ZERO)
	if pos != null:
		batch.add(pos, layer._hex_size, 63, color, style)


static func draw(layer, preview: Dictionary, offsets: PackedFloat32Array, zc: float) -> void:
	var valid := bool(preview.get("valid", false))
	var center_cell := int(preview.get("center_cell", -1))
	var locked: PackedInt32Array = preview.get("locked_cells", PackedInt32Array())
	var lw := maxf(1.4, 2.2 / zc)
	var hex_size: float = layer._hex_size
	for ox in offsets:
		var tile_v := Vector2(float(ox), 0.0)
		for c_idx in locked:
			var locked_pos = _cell_pos(layer, int(c_idx), tile_v)
			if locked_pos == null:
				continue
			var dr := hex_size * 0.2
			var p: Vector2 = locked_pos
			var diamond := PackedVector2Array([p + Vector2(0.0, -dr), p + Vector2(dr, 0.0),
				p + Vector2(0.0, dr), p + Vector2(-dr, 0.0)])
			layer.draw_colored_polygon(diamond, Color(0.94, 0.80, 0.34, 0.92))
			diamond.append(diamond[0])
			layer.draw_polyline(diamond, Color(0.20, 0.14, 0.06, 0.9), maxf(1.0, lw * 0.6), true)
		if center_cell >= 0:
			var cpos = _cell_pos(layer, center_cell, tile_v)
			if cpos == null:
				continue
			if valid:
				IconCatalog.draw_icon(layer, &"map.admin_district_center",
					Rect2(cpos - Vector2.ONE * hex_size * 0.63, Vector2.ONE * hex_size * 1.26), 0.92)
			else:
				var xr := hex_size * 0.30
				var ink := Color(0.95, 0.86, 0.82, 0.92)
				layer.draw_line(cpos - Vector2(xr, xr), cpos + Vector2(xr, xr), ink, lw * 1.2, true)
				layer.draw_line(cpos + Vector2(-xr, xr), cpos + Vector2(xr, -xr), ink, lw * 1.2, true)


static func _cell_pos(layer, cell_index: int, tile_v: Vector2):
	var cell = layer._map.cell_at(cell_index)
	if cell == null:
		return null
	return HexUtils.cube_to_world(cell.q, cell.r, layer._hex_size) + tile_v
