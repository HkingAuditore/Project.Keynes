extends RefCounted

## 地图部队铭牌与近景编队对比底环绘制器。
##
## 全部铭牌通过 `draw_set_transform(anchor, 0.0, Vector2.ONE * inv_z)` 在 1:1 屏幕像素
## 空间绘制，彻底避免 8px 世界字体被镜头拉伸发糊；配色、字体与数字缩写严格对齐
## `UITokens` 纸片档案体系。

const MAX_DRAWN_NAMEPLATES := 192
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
	var zoom := maxf(layer._camera_zoom, 0.25)
	var inv_z := 1.0 / zoom
	var font: Font = UITokens.UI_FONT_BOLD
	var tag_font: Font = UITokens.UI_FONT
	if font == null:
		return

	if layer._lod_mode == MilitaryArmyTokenLayer.LOD_AGGREGATE:
		_draw_aggregated(canvas, layer, font, tag_font, inv_z)
		return

	var drawn := 0
	for row in layer._army_count:
		if drawn >= MAX_DRAWN_NAMEPLATES:
			break
		if layer._vis[row] == 0 or is_nan(layer._ax[row]):
			continue
		var heads := int(layer._heads[row])
		var duplicate: bool = layer.single_heads.get(layer._handle[row], -1) == heads
		if heads <= 0 or (duplicate and not (layer._flags[row] & 31)):
			continue
		var pos := Vector2(layer._ax[row], layer._ay[row])
		var slot := int(layer._slot[row])
		var faction := CountryBorderLayer.country_color(
			slot, layer._player_slot, UITokens.DOSSIER_BRASS)
		var is_sel := int(layer._cell[row]) == layer._selected_cell
		var is_formation := int(layer._formed_count[row]) > 0 \
			and layer._lod_mode == MilitaryArmyTokenLayer.LOD_FORMATION
		var y_off := _nameplate_y_offset(layer, row, is_formation, inv_z)
		var icon_key := _unit_icon_key(int(layer._state.klass[row]),
			int(layer._state.formed_proto[row * 5]) if is_formation else -1)
		_draw_paper_plate(canvas, layer, pos + Vector2(0.0, y_off), 0 if duplicate else heads, int(layer._flags[row]),
			faction, icon_key, is_sel, font, tag_font, inv_z)
		drawn += 1


static func _draw_aggregated(canvas: CanvasItem, layer: MilitaryArmyTokenLayer, font: Font,
		tag_font: Font, inv_z: float) -> void:
	var drawn := 0
	var cam_x := layer._camera_x()
	var y_off := layer._token_world_size() * 0.50 + 9.0 * inv_z
	for i in layer._agg_count:
		if drawn >= MAX_DRAWN_NAMEPLATES:
			break
		var heads := int(layer._state.agg_heads[i])
		if heads <= 0:
			continue
		var cell := int(layer._agg_cell[i])
		var pos := layer._cell_world(cell, cam_x)
		if is_nan(pos.x):
			continue
		var slot := int(layer._state.agg_slot[i])
		var faction := CountryBorderLayer.country_color(
			slot, layer._player_slot, UITokens.DOSSIER_BRASS)
		var is_sel := cell == layer._selected_cell
		var icon_key := _unit_icon_key(int(layer._state.agg_klass[i]), -1)
		_draw_paper_plate(canvas, layer, pos + Vector2(0.0, y_off), heads,
			int(layer._state.agg_flags[i]), faction, icon_key, is_sel, font, tag_font, inv_z)
		drawn += 1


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


static func _draw_paper_plate(canvas: CanvasItem, layer: MilitaryArmyTokenLayer, world_anchor: Vector2, heads: int,
		flags: int, faction: Color, icon_key: StringName, is_sel: bool,
		font: Font, tag_font: Font, inv_z: float) -> void:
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
	var rect := Rect2(Vector2(-plate_w * 0.5, -plate_h * 0.5), Vector2(plate_w, plate_h))

	# The same HUD rectangles used for picking reserve space over army art.
	if not layer.strategy_labels.is_empty():
		var screen := canvas.get_global_transform_with_canvas() * world_anchor
		var box := Rect2(screen + rect.position, rect.size).grow(3)
		for marker in layer.strategy_labels:
			if box.intersects(marker.rect):
				return
	canvas.draw_set_transform(world_anchor, 0.0, Vector2.ONE * inv_z)
	# 纸签软投影
	canvas.draw_rect(Rect2(rect.position + Vector2(1.5, 2.0), rect.size), PAPER_SHADOW, true)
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
	IconCatalog.draw_icon(canvas, icon_key, icon_rect, 1.0)
	x += ICON_SIZE_PX + GAP_PX

	var baseline_y := rect.position.y + rect.size.y * 0.5 + float(FONT_SIZE_PX) * 0.35
	canvas.draw_string(font, Vector2(x, baseline_y), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE_PX, INK_TEXT)
	x += text_w + 4.0

	for chip in chips:
		var cw := float(chip["w"])
		var ch := float(TAG_FONT_SIZE_PX) + 4.0
		var crect := Rect2(Vector2(x, rect.position.y + (rect.size.y - ch) * 0.5),
			Vector2(cw, ch))
		canvas.draw_rect(crect, chip["color"], true)
		var c_base := crect.position.y + crect.size.y * 0.5 + float(TAG_FONT_SIZE_PX) * 0.35
		canvas.draw_string(tag_font, Vector2(crect.position.x + 3.0, c_base),
			String(chip["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_FONT_SIZE_PX, TAG_TEXT)
		x += cw + 3.0

	canvas.draw_set_transform(Vector2.ZERO)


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
