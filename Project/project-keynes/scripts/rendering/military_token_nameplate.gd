extends RefCounted

## 地图部队铭牌与近景编队对比底环绘制器。
##
## 与战略层共用视口像素坐标，先排版再绘制，不修改棋子可见性或拾取位置。
const MarkerLayout := preload("res://scripts/rendering/military_marker_layout.gd")
const URGENT_FLAGS := (1 << 1) | (1 << 4)
const STATUS_FLAGS := (1 << 5) - 1
const PLATE_SHADOW := Vector2(1.5, 2.0)
const MAX_DRAWN_NAMEPLATES := 192
const PLATE_CACHE := &"_military_plate_layout"
const FONT_SIZE_PX := 13
const TAG_FONT_SIZE_PX := 10
const ICON_SIZE_PX := 14.0
const PAD_X := 5.0
const PAD_Y := 3.0
const STRIPE_W := 4.0
const GAP_PX := 4.0

const PAPER_BG := Color(0.955, 0.915, 0.815, 0.95)
const PAPER_SHADOW := Color(0.08, 0.06, 0.04, 0.34)
const BORDER_NORMAL := Color(0.27, 0.19, 0.12, 0.88)
const BORDER_SELECTED := Color(0.55, 0.19, 0.13, 0.98)
const INK_TEXT := Color(0.12, 0.075, 0.04, 1.0)
const TAG_TEXT := Color(0.98, 0.96, 0.90, 0.98)


static func draw_ground_rings(layer: MilitaryArmyTokenLayer) -> void:
	if not layer._enabled or layer._army_count <= 0 \
			or layer._lod_mode != MilitaryArmyTokenLayer.LOD_FORMATION:
		return
	var inv_z := 1.0 / maxf(layer._camera_zoom, 0.25)
	var drawn := 0
	for row in layer._army_count:
		if drawn >= MAX_DRAWN_NAMEPLATES:
			break
		if layer._vis[row] == 0 or int(layer._formed_count[row]) <= 0 or is_nan(layer._ax[row]):
			continue
		if int(layer._heads[row]) <= 0:
			continue
		var pos := Vector2(layer._ax[row], layer._ay[row])
		var faction := CountryBorderLayer.country_color(
			int(layer._slot[row]), layer._player_slot, UITokens.DOSSIER_BRASS)
		var is_sel := int(layer._cell[row]) == layer._selected_cell
		_draw_formation_contrast_ring(layer, row, pos, faction, is_sel, inv_z)
		drawn += 1


static func draw_nameplates(canvas: CanvasItem, layer: MilitaryArmyTokenLayer) -> void:
	if not layer._enabled or layer._army_count <= 0:
		return
	var transform := canvas.get_global_transform_with_canvas()
	var plates := _layout_plates(layer, transform, canvas.get_viewport_rect())
	if plates.is_empty():
		return
	canvas.draw_set_transform_matrix(transform.affine_inverse())
	for plate in plates:
		var faction := CountryBorderLayer.country_color(plate.slot, layer._player_slot, UITokens.DOSSIER_BRASS)
		_draw_paper_plate(canvas, plate, faction)
	canvas.draw_set_transform(Vector2.ZERO)


static func _ordered_rows(layer: MilitaryArmyTokenLayer, aggregate: bool) -> PackedInt32Array:
	var buckets := [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	var count := layer._agg_count if aggregate else layer._army_count
	for row in count:
		if not aggregate and (not layer._vis[row] or layer.covered.has(layer._handle[row])
				or layer.covered_plates.has(layer._handle[row])):
			continue
		var flags := layer._state.agg_flags[row] if aggregate else layer._flags[row]
		var cell := layer._agg_cell[row] if aggregate else layer._cell[row]
		# 缺粮、交战优先；同级保留发布顺序，不按人数或同格合并不同部队。
		var rank := 3
		if flags & URGENT_FLAGS:
			rank = 0
		elif cell == layer._selected_cell:
			rank = 1
		elif flags & STATUS_FLAGS:
			rank = 2
		buckets[rank].append(row)
	var rows := PackedInt32Array()
	for bucket in buckets:
		rows.append_array(bucket)
	return rows


static func _layout_plates(layer: MilitaryArmyTokenLayer, transform: Transform2D, view: Rect2) -> Array[Dictionary]:
	var plates: Array[Dictionary] = []
	if UITokens.UI_FONT_BOLD == null or UITokens.UI_FONT == null:
		return plates
	var aggregate := layer._lod_mode == MilitaryArmyTokenLayer.LOD_AGGREGATE
	# Keep one result per owner. Packed columns compare by value; a row signature
	# alone misses interpolation, fog, formation offsets and same-frame selection.
	var stamp := [transform, view, layer._lod_mode, layer._camera_zoom, layer._hex_size,
		layer._selected_cell, UITokens.UI_FONT_BOLD, UITokens.UI_FONT]
	var positions := PackedVector2Array()
	if aggregate:
		var cam_x := layer._camera_x()
		positions.resize(layer._agg_count)
		for i in layer._agg_count:
			positions[i] = layer._cell_world(layer._agg_cell[i], cam_x)
		stamp.append_array([positions, layer._agg_cell, layer._state.agg_heads, layer._state.agg_flags,
			layer._state.agg_slot, layer._state.agg_klass])
	else:
		stamp.append_array([layer._army_count, layer._vis, layer._handle, layer._heads, layer._flags,
			layer._cell, layer._slot, layer._state.klass, layer._ax, layer._ay,
			layer.covered, layer.covered_plates, layer.single_heads])
		if layer._lod_mode == MilitaryArmyTokenLayer.LOD_FORMATION:
			stamp.append_array([layer._formed_count, layer._formed_dx, layer._formed_dy, layer._formed_scale,
				layer._state.heading, layer._state.formed_proto])
	for marker in layer.strategy_labels:
		stamp.append(marker.bounds)
		if marker.flag:
			stamp.append(marker.pole)
	var cache: Dictionary = layer.get_meta(PLATE_CACHE, {})
	if not cache.is_empty() and cache.stamp == stamp:
		return cache.plates
	var inv_z := 1.0 / maxf(layer._camera_zoom, 0.25)
	var occupied: Array[Rect2] = []
	for row in _ordered_rows(layer, aggregate):
		if plates.size() >= MAX_DRAWN_NAMEPLATES:
			break
		var heads := layer._state.agg_heads[row] if aggregate else layer._heads[row]
		if heads <= 0:
			continue
		var flags := layer._state.agg_flags[row] if aggregate else layer._flags[row]
		# 远景聚合已经由 token_visibility 排除军团成员，不能再按格或人数扣除。
		if not aggregate and layer.single_heads.get(layer._handle[row], -1) == heads:
			if not (flags & STATUS_FLAGS):
				continue
			heads = 0
		var cell := layer._agg_cell[row] if aggregate else layer._cell[row]
		var pos := positions[row] if aggregate else Vector2(layer._ax[row], layer._ay[row])
		var center := transform * pos
		if not center.is_finite() or not view.has_point(center):
			continue
		var formed := not aggregate and layer._lod_mode == MilitaryArmyTokenLayer.LOD_FORMATION \
			and layer._formed_count[row] > 0
		var offset := layer._token_world_size() * 0.50 + 9.0 * inv_z if aggregate \
			else _nameplate_y_offset(layer, row, formed, inv_z)
		var plate := _measure_plate(heads, flags)
		var rect := _reserve(center, offset * transform.y.length(), plate.size_px,
			view, layer.strategy_labels, occupied)
		if not rect.has_area():
			continue
		plate.rect = rect
		plate.slot = layer._state.agg_slot[row] if aggregate else layer._slot[row]
		plate.selected = cell == layer._selected_cell
		var klass := layer._state.agg_klass[row] if aggregate else layer._state.klass[row]
		plate.icon = _unit_icon_key(klass, layer._state.formed_proto[row * 5] if formed else -1)
		plates.append(plate)
	layer.set_meta(PLATE_CACHE, {"stamp": stamp.duplicate(true), "plates": plates})
	return plates


static func _reserve(center: Vector2, offset: float, size: Vector2, view: Rect2,
		markers: Array[Dictionary], occupied: Array[Rect2]) -> Rect2:
	# Only use adjacent positions: a distant unconnected plate could identify the wrong army.
	var dy := maxf(offset, size.y * 0.5 + 6.0)
	var dx := size.x * 0.5 + 10.0
	for shift in [Vector2(0, dy), Vector2(0, -dy), Vector2(dx, 0), Vector2(-dx, 0)]:
		var rect := Rect2((center + shift - size * 0.5).round(), size)
		var bounds := rect.grow_individual(1, 1, PLATE_SHADOW.x, PLATE_SHADOW.y)
		if not MarkerLayout._free(bounds, view, markers):
			continue
		var padded := bounds.grow(MarkerLayout.PAD)
		var blocked := false
		for other in occupied:
			if padded.intersects(other):
				blocked = true
				break
		if not blocked:
			occupied.append(bounds)
			return rect
	return Rect2()


static func _draw_formation_contrast_ring(layer: MilitaryArmyTokenLayer, row: int,
		pos: Vector2, faction: Color, is_sel: bool, inv_z: float) -> void:
	var radius := layer._hex_size * 0.52
	var count := int(layer._formed_count[row])
	for member in count:
		var idx := row * 5 + member
		var extent := Vector2(layer._formed_dx[idx], layer._formed_dy[idx]).length() \
			+ layer._formed_scale[idx] * 0.44
		radius = maxf(radius, extent)
	# 柔和深底托盘 + 阵营细环，让古铜/深色小人在深绿林地上也能一眼剥离出来。
	layer.draw_circle(pos, radius, Color(0.09, 0.08, 0.06, 0.24))
	layer.draw_arc(pos, radius, 0.0, TAU, 32, Color(0.10, 0.08, 0.05, 0.52),
		2.6 * inv_z, true)
	layer.draw_arc(pos, radius, 0.0, TAU, 32,
		Color(faction.r, faction.g, faction.b, 0.88 if is_sel else 0.66),
		1.4 * inv_z, true)


static func _nameplate_y_offset(layer: MilitaryArmyTokenLayer, row: int,
		is_formation: bool, inv_z: float) -> float:
	if not is_formation:
		return layer._token_world_size() * 0.48 + 9.0 * inv_z
	var max_y := layer._hex_size * 0.48
	var count := int(layer._formed_count[row])
	var angle := layer._heading_radians(row)
	for member in count:
		var idx := row * 5 + member
		var rotated := Vector2(layer._formed_dx[idx], layer._formed_dy[idx]).rotated(angle)
		max_y = maxf(max_y, rotated.y + layer._formed_scale[idx] * 0.46)
	return max_y + 10.0 * inv_z


static func _measure_plate(heads: int, flags: int) -> Dictionary:
	var font: Font = UITokens.UI_FONT_BOLD
	var tag_font: Font = UITokens.UI_FONT
	var label := format_heads_cn(heads) if heads else ""
	var text_w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE_PX).x
	var chips := _status_chips(flags)
	var chips_w := 0.0
	for chip in chips:
		var cw := tag_font.get_string_size(
			String(chip["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_FONT_SIZE_PX).x + 6.0
		chip["w"] = cw
		chips_w += cw + 3.0
	if not chips.is_empty():
		chips_w += 1.0

	var plate_h := float(FONT_SIZE_PX) + PAD_Y * 2.0 + 3.0
	var plate_w := STRIPE_W + PAD_X + ICON_SIZE_PX + GAP_PX + text_w + chips_w + PAD_X
	return {"size_px": Vector2(ceilf(plate_w), plate_h), "label": label, "text_w": text_w, "chips": chips}


static func _draw_paper_plate(canvas: CanvasItem, plate: Dictionary, faction: Color) -> void:
	var rect: Rect2 = plate.rect
	var is_sel: bool = plate.selected
	var font: Font = UITokens.UI_FONT_BOLD
	var tag_font: Font = UITokens.UI_FONT
	# 纸签软投影
	canvas.draw_rect(Rect2(rect.position + PLATE_SHADOW, rect.size), PAPER_SHADOW, true)
	# 羊皮纸底
	canvas.draw_rect(rect, PAPER_BG, true)
	# 左侧阵营旗带
	canvas.draw_rect(Rect2(rect.position, Vector2(STRIPE_W, rect.size.y)), faction, true)
	# 墨线边框（选中时朱砂加粗）
	canvas.draw_rect(rect, BORDER_SELECTED if is_sel else BORDER_NORMAL, false,
		1.8 if is_sel else 1.1)

	var x := rect.position.x + STRIPE_W + PAD_X
	var icon_rect := Rect2(
		Vector2(x, rect.position.y + (rect.size.y - ICON_SIZE_PX) * 0.5),
		Vector2(ICON_SIZE_PX, ICON_SIZE_PX))
	IconCatalog.draw_icon(canvas, plate.icon, icon_rect, 1.0)
	x += ICON_SIZE_PX + GAP_PX

	var baseline_y := rect.position.y + rect.size.y * 0.5 + float(FONT_SIZE_PX) * 0.35
	canvas.draw_string(font, Vector2(x, baseline_y), plate.label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE_PX, INK_TEXT)
	x += float(plate.text_w) + 4.0

	for chip in plate.chips:
		var cw := float(chip["w"])
		var ch := float(TAG_FONT_SIZE_PX) + 4.0
		var crect := Rect2(Vector2(x, rect.position.y + (rect.size.y - ch) * 0.5),
			Vector2(cw, ch))
		canvas.draw_rect(crect, chip["color"], true)
		var c_base := crect.position.y + crect.size.y * 0.5 + float(TAG_FONT_SIZE_PX) * 0.35
		canvas.draw_string(tag_font, Vector2(crect.position.x + 3.0, c_base),
			String(chip["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_FONT_SIZE_PX, TAG_TEXT)
		x += cw + 3.0


static func _status_chips(flags: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if (flags & (1 << 4)) != 0:
		out.append({"text": "战", "color": Color(0.74, 0.20, 0.15, 0.96)})
	if (flags & (1 << 1)) != 0:
		out.append({"text": "缺粮", "color": Color(0.72, 0.16, 0.14, 0.96)})
	elif (flags & (1 << 0)) != 0:
		out.append({"text": "低补", "color": Color(0.76, 0.44, 0.14, 0.96)})
	if (flags & (1 << 2)) != 0 and out.size() < 2:
		out.append({"text": "欠饷", "color": Color(0.74, 0.54, 0.14, 0.96)})
	if (flags & (1 << 3)) != 0 and out.size() < 2:
		out.append({"text": "低气", "color": Color(0.46, 0.28, 0.58, 0.96)})
	return out


static func _unit_icon_key(klass: int, prototype_row: int) -> StringName:
	if prototype_row == 3:
		return &"military.unit.armored"
	if prototype_row == 2 or klass == 2:
		return &"military.unit.artillery"
	if prototype_row == 1 or klass == 1:
		return &"military.unit.mobile"
	return &"military.unit.line"


static func format_heads_cn(heads: int) -> String:
	if heads >= 10000:
		return UITokens.format_compact_number_cn(float(heads), 1)
	return "%d" % heads
