class_name GoodChainCanvas
extends Control

## 物资产业链四列因果流图画布：
##   列 1：上游原料 / 自然采集源
##   列 2：产出建筑（含已解锁/未解锁状态、已建座数、营造与产业跳转）
##   列 3：当前聚焦物资（核心锚点）
##   列 4：下游去向（直列 / 行业折叠分组 / 建造维护 / 居民终消费）
##
## 卡片由 GoodChainCards 构造，曲线连线与箭头在背景 _draw() 实时追踪卡片位置绘制。

signal good_selected(good_id: String)
signal building_jump_requested(action: String, type_id: int, stable_id: String, sector_id: String, building_name: String)
signal show_locked_requested()

const Cards := preload("res://scripts/ui/components/good_chain_cards.gd")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")

const COL_GAP := 38
const ROW_GAP := 10
const CURVE_STEPS := 18

var _model: Dictionary = {}
var _expanded_sectors: Dictionary = {}
var _columns: HBoxContainer
var _col_inputs: VBoxContainer
var _col_producers: VBoxContainer
var _col_focus: VBoxContainer
var _col_downstream: VBoxContainer

var _input_nodes: Dictionary = {}
var _producer_nodes: Dictionary = {}
var _focus_card: Control = null
var _downstream_nodes: Array[Control] = []
var _first_focusable: Control = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_columns = HBoxContainer.new()
	_columns.name = "Columns"
	_columns.set_anchors_preset(Control.PRESET_FULL_RECT)
	_columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_columns.add_theme_constant_override("separation", COL_GAP)
	add_child(_columns)

	_col_inputs = _make_column("InputsColumn", "上游原料与采集源", 216.0)
	_col_producers = _make_column("ProducersColumn", "产出建筑", 252.0)
	_col_focus = _make_column("FocusColumn", "当前聚焦物资", 164.0)
	_col_downstream = _make_column("DownstreamColumn", "下游去向与消耗", 224.0)

	resized.connect(_schedule_redraw)
	_columns.sort_children.connect(_schedule_redraw)
	if not _model.is_empty():
		_rebuild()


func set_model(model: Dictionary) -> void:
	var prev_good := String(_model.get("good", {}).get("id", ""))
	var next_good := String(model.get("good", {}).get("id", ""))
	if prev_good != next_good:
		_expanded_sectors.clear()
	_model = model
	if _columns != null:
		_rebuild()


func first_focusable() -> Control:
	return _first_focusable


func _register_focusable(ctrl: Control) -> void:
	if _first_focusable == null:
		_first_focusable = ctrl


func _toggle_sector_group(sector_id: String) -> void:
	_expanded_sectors[sector_id] = not bool(_expanded_sectors.get(sector_id, false))
	_rebuild()


func _make_column(col_name: String, header_title: String, min_width: float) -> VBoxContainer:
	var wrap := VBoxContainer.new()
	wrap.name = col_name + "Wrap"
	wrap.custom_minimum_size = Vector2(min_width, 0.0)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 10)
	_columns.add_child(wrap)

	var hdr := Label.new()
	hdr.theme_type_variation = &"PKDossierKicker"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.text = header_title
	wrap.add_child(hdr)

	var body := VBoxContainer.new()
	body.name = col_name
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_theme_constant_override("separation", ROW_GAP)
	body.sort_children.connect(_schedule_redraw)
	wrap.add_child(body)
	return body


func _clear_children(container: Node) -> void:
	if container == null:
		return
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _rebuild() -> void:
	_input_nodes.clear()
	_producer_nodes.clear()
	_downstream_nodes.clear()
	_focus_card = null
	_first_focusable = null

	_clear_children(_col_inputs)
	_clear_children(_col_producers)
	_clear_children(_col_focus)
	_clear_children(_col_downstream)

	if not bool(_model.get("ok", false)):
		_col_focus.add_child(Cards.make_note_card(String(_model.get("reason", "未找到产业链信息。"))))
		_schedule_redraw()
		return

	_populate_inputs()
	_populate_producers()
	_populate_focus()
	_populate_downstream()
	call_deferred("_sync_canvas_min_size")


func _sync_canvas_min_size() -> void:
	if _columns == null:
		return
	var min_sz := _columns.get_combined_minimum_size()
	custom_minimum_size = Vector2(maxf(min_sz.x + 8.0, 880.0), maxf(min_sz.y + 12.0, 260.0))
	queue_redraw()


func _schedule_redraw() -> void:
	if is_inside_tree():
		call_deferred("queue_redraw")


func _add_column_header(col: VBoxContainer, title_text: String) -> void:
	var lbl := Label.new()
	lbl.theme_type_variation = &"PKDossierKicker"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.text = title_text
	col.add_child(lbl)


func _populate_inputs() -> void:
	var inputs: Array = _model.get("inputs", [])
	if inputs.is_empty():
		if not (_model.get("producers", []) as Array).is_empty():
			_col_inputs.add_child(Cards.make_note_card("当前工艺无需上游原料输入"))
		return
	for raw in inputs:
		var inp: Dictionary = raw
		var card := Cards.build_input_card(self, inp)
		_col_inputs.add_child(card)
		_input_nodes[String(inp.get("key", ""))] = card


func _populate_producers() -> void:
	var producers: Array = _model.get("producers", [])
	if producers.is_empty():
		var locked_count := int(_model.get("locked_producer_count", 0))
		if locked_count > 0:
			var box := PanelContainer.new()
			box.theme_type_variation = &"PKPaperNote"
			var vb := VBoxContainer.new()
			vb.add_theme_constant_override("separation", 8)
			box.add_child(vb)
			var msg := Label.new()
			msg.theme_type_variation = &"PKDossierBody"
			msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			msg.text = "当前科技尚未解锁可产出该物资的建筑。"
			vb.add_child(msg)
			var reveal_btn := Button.new()
			reveal_btn.theme_type_variation = &"PKPrimaryButton"
			reveal_btn.focus_mode = Control.FOCUS_ALL
			reveal_btn.custom_minimum_size = Vector2(0.0, maxf(36.0, TouchUI.dense_units()))
			reveal_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			reveal_btn.text = "查看 %d 座待解锁建筑" % locked_count
			reveal_btn.pressed.connect(func() -> void: show_locked_requested.emit())
			UIAnimation.bind_tactile_button(reveal_btn)
			vb.add_child(reveal_btn)
			_register_focusable(reveal_btn)
			_col_producers.add_child(box)
		else:
			_col_producers.add_child(Cards.make_note_card("当前目录无产出该物资的建筑"))
		return

	for raw in producers:
		var prod: Dictionary = raw
		var card := Cards.build_producer_card(self, prod)
		_col_producers.add_child(card)
		_producer_nodes[String(prod.get("stable_id", ""))] = card


func _populate_focus() -> void:
	var good: Dictionary = _model.get("good", {})
	var card := PanelContainer.new()
	card.theme_type_variation = &"PKDossierBand"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var group_name := String(good.get("group", ""))
	if not group_name.is_empty():
		var kicker := Label.new()
		kicker.theme_type_variation = &"PKDossierKicker"
		kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kicker.text = group_name
		vb.add_child(kicker)

	var icon_wrap := CenterContainer.new()
	icon_wrap.add_child(Cards.make_icon_badge(StringName(good.get("icon", &"metric.goods")), 36.0, UITokens.DOSSIER_BRASS))
	vb.add_child(icon_wrap)

	var title := Label.new()
	title.theme_type_variation = &"PKDossierHeading"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.text = String(good.get("name", ""))
	vb.add_child(title)

	var status_text := String(good.get("status_text", ""))
	if not status_text.is_empty():
		var status_lbl := Label.new()
		status_lbl.theme_type_variation = &"PKPaperTag"
		status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		status_lbl.text = status_text
		var tone := String(good.get("status_tone", "neutral"))
		if tone == "warning":
			status_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		elif tone == "good":
			status_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		vb.add_child(status_lbl)

	var unlocked_n := int(_model.get("unlocked_producer_count", 0))
	var total_n := int(_model.get("total_producer_count", 0))
	var summary := Label.new()
	summary.theme_type_variation = &"PKDossierCaption"
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.text = "已解锁 %d / 共 %d 种工艺" % [unlocked_n, total_n] if total_n > unlocked_n \
		else "共 %d 种产出工艺" % unlocked_n
	vb.add_child(summary)

	_col_focus.add_child(card)
	_focus_card = card


func _populate_downstream() -> void:
	var mode := String(_model.get("downstream_mode", "direct"))
	var has_any := false

	if mode == "grouped":
		for raw_g in _model.get("downstream_groups", []):
			var grp: Dictionary = raw_g
			var card := Cards.build_downstream_group_card(self, grp,
				bool(_expanded_sectors.get(String(grp.get("sector_id", "")), false)))
			_col_downstream.add_child(card)
			_downstream_nodes.append(card)
			has_any = true
	else:
		for raw_d in _model.get("downstream_direct", []):
			var card := Cards.build_downstream_item_card(self, raw_d)
			_col_downstream.add_child(card)
			_downstream_nodes.append(card)
			has_any = true

	var needs: Array = _model.get("consumer_needs", [])
	if not needs.is_empty():
		var need_card := Cards.build_consumer_needs_card(needs)
		_col_downstream.add_child(need_card)
		_downstream_nodes.append(need_card)
		has_any = true

	var con_usage: Dictionary = _model.get("construction_usage", {})
	var maint_usage: Dictionary = _model.get("maintenance_usage", {})
	var con_count := int(con_usage.get("count", 0))
	var maint_count := int(maint_usage.get("count", 0))
	if con_count > 0 or maint_count > 0:
		var infra_card := Cards.build_infra_usage_card(con_count, con_usage.get("samples", PackedStringArray()), maint_count)
		_col_downstream.add_child(infra_card)
		_downstream_nodes.append(infra_card)
		has_any = true

	var locked_hidden := int(_model.get("downstream_locked_hidden", 0))
	if locked_hidden > 0:
		var hint := Label.new()
		hint.theme_type_variation = &"PKDossierCaption"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.text = "另有 %d 项待解锁下游用途" % locked_hidden
		_col_downstream.add_child(hint)
		has_any = true

	if not has_any:
		_col_downstream.add_child(Cards.make_note_card("当前已解锁工艺中无下游工业消耗"))


func _draw() -> void:
	if _model.is_empty() or not bool(_model.get("ok", false)) or _focus_card == null:
		return
	var focus_rect := _local_rect_of(_focus_card)
	if focus_rect.size.x <= 1.0:
		return

	for raw_p in _model.get("producers", []):
		var prod: Dictionary = raw_p
		var p_node: Control = _producer_nodes.get(String(prod.get("stable_id", "")), null)
		if p_node == null:
			continue
		var p_rect := _local_rect_of(p_node)
		var unlocked := bool(prod.get("unlocked", true))

		var p_inputs: Array = prod.get("inputs", [])
		var in_count := maxi(1, p_inputs.size())
		for i in range(p_inputs.size()):
			var inp: Dictionary = p_inputs[i]
			var in_node: Control = _input_nodes.get(String(inp.get("key", "")), null)
			if in_node == null:
				continue
			var in_rect := _local_rect_of(in_node)
			var start := Vector2(in_rect.end.x + 2.0, in_rect.get_center().y)
			var frac := float(i + 1) / float(in_count + 1)
			var stop := Vector2(p_rect.position.x - 4.0, p_rect.position.y + p_rect.size.y * frac)
			var required := bool(inp.get("required", true))
			var col := UITokens.DOSSIER_INK if required else UITokens.DOSSIER_SLATE
			if not unlocked:
				col = Color(UITokens.DOSSIER_INK_MUTED.r, UITokens.DOSSIER_INK_MUTED.g, UITokens.DOSSIER_INK_MUTED.b, 0.45)
			_draw_flow_curve(start, stop, col, 2.0 if (required and unlocked) else 1.5, (not required) or (not unlocked))

		var out_start := Vector2(p_rect.end.x + 2.0, p_rect.get_center().y)
		var out_stop := Vector2(focus_rect.position.x - 4.0, focus_rect.get_center().y)
		var out_col := UITokens.DOSSIER_VERDIGRIS if unlocked \
			else Color(UITokens.DOSSIER_INK_MUTED.r, UITokens.DOSSIER_INK_MUTED.g, UITokens.DOSSIER_INK_MUTED.b, 0.48)
		_draw_flow_curve(out_start, out_stop, out_col, 2.4 if unlocked else 1.6, not unlocked)

		for pred_id in prod.get("predecessor_ids", PackedStringArray()):
			var pred_node: Control = _producer_nodes.get(String(pred_id), null)
			if pred_node == null or pred_node == p_node:
				continue
			var pred_rect := _local_rect_of(pred_node)
			var top_pt := Vector2(pred_rect.get_center().x, pred_rect.end.y + 2.0)
			var bot_pt := Vector2(p_rect.get_center().x, p_rect.position.y - 4.0)
			if bot_pt.y > top_pt.y + 2.0:
				draw_dashed_line(top_pt, bot_pt, UITokens.DOSSIER_BRASS, 1.8, 3.0)
				_draw_arrowhead(bot_pt, Vector2.DOWN, UITokens.DOSSIER_BRASS, 5.5)

	var f_out := Vector2(focus_rect.end.x + 2.0, focus_rect.get_center().y)
	for d_node in _downstream_nodes:
		if not is_instance_valid(d_node):
			continue
		var d_rect := _local_rect_of(d_node)
		var d_stop := Vector2(d_rect.position.x - 4.0, d_rect.get_center().y)
		_draw_flow_curve(f_out, d_stop, UITokens.DOSSIER_SLATE, 1.8, false)


func _local_rect_of(node: Control) -> Rect2:
	var inv := get_global_transform().affine_inverse()
	var gr := node.get_global_rect()
	var pos := inv * gr.position
	var end_pos := inv * gr.end
	return Rect2(pos, end_pos - pos)


func _draw_flow_curve(start: Vector2, stop: Vector2, color: Color, width: float, dashed: bool) -> void:
	var dx := maxf(24.0, absf(stop.x - start.x) * 0.45)
	var c1 := start + Vector2(dx, 0.0)
	var c2 := stop - Vector2(dx, 0.0)
	var pts := PackedVector2Array()
	pts.resize(CURVE_STEPS + 1)
	for i in range(CURVE_STEPS + 1):
		var t := float(i) / float(CURVE_STEPS)
		pts[i] = _cubic_bezier(start, c1, c2, stop, t)
	if dashed:
		for i in range(0, CURVE_STEPS, 2):
			draw_line(pts[i], pts[mini(i + 1, CURVE_STEPS)], color, width, true)
	else:
		draw_polyline(pts, color, width, true)
	var dir := (pts[CURVE_STEPS] - pts[CURVE_STEPS - 1]).normalized()
	if dir.length_squared() < 0.001:
		dir = Vector2.RIGHT
	_draw_arrowhead(stop, dir, color, 6.0)


func _draw_arrowhead(tip: Vector2, dir: Vector2, color: Color, length: float) -> void:
	var perp := Vector2(-dir.y, dir.x) * (length * 0.58)
	var base := tip - dir * length
	draw_colored_polygon(PackedVector2Array([tip, base + perp, base - perp]), color)


static func _cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3
