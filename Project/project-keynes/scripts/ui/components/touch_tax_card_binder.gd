extends Control

## 触摸端税卡无表单化绑定器：在触摸档隐藏卡片内密集的 OptionButton/SpinBox，
## 将整张税卡变为清爽的大尺寸可读摘要按钮，点击即打开 TouchTaxSheet 侧滑抽屉集中编辑。
## 桌面档（is_touch() == false）全程零介入。

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTapGuardScript = preload("res://scripts/ui/components/touch_tap_guard.gd")
const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const SHEET_SCENE_PATH := "res://scenes/ui/touch_tax_sheet.tscn"

const TOUCH_CARD_SIZE := Vector2(260.0, 72.0)
const TOUCH_CARD_SIZE_MULTI := Vector2(320.0, 72.0)
const DRAG_TOLERANCE := 14.0
const KIND_NAMES := {
	"income": "所得税",
	"consumption": "交易",
	"business": "营业税",
	"import": "进口",
	"export": "出口",
}

var _workspace_ref: WeakRef
var _card_key := ""
var _tap_guard := TouchTapGuardScript.new(DRAG_TOLERANCE)
var _press_touch_index := -1


static func bind_card(workspace: Control, key: String, card: Dictionary) -> void:
	if not TouchUI.is_touch() or workspace == null:
		return
	var panel := card.get("control") as PanelContainer
	if panel == null:
		return
	var kinds: Array = card.get("kinds", [])
	panel.custom_minimum_size = TOUCH_CARD_SIZE_MULTI if kinds.size() > 1 else TOUCH_CARD_SIZE
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lanes_box := panel.get_node_or_null("Body/Lanes") as Control
	if lanes_box != null:
		lanes_box.visible = false
	var sub := card.get("sub") as Label
	if sub != null:
		sub.visible = true
		# Godot 4 中同时启用 AUTOWRAP_WORD_SMART 与 OVERRUN_TRIM_ELLIPSIS（.tscn 预设）
		# 且未限定 max_lines_visible 时，Label 高度会塌缩为 1px、visible_lines=0。
		sub.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var existing_hit := panel.get_node_or_null("TouchTaxCardHit") as Control
	if existing_hit != null:
		existing_hit._workspace_ref = weakref(workspace)
		existing_hit._card_key = key
		return
	var script := load("res://scripts/ui/components/touch_tax_card_binder.gd") as GDScript
	var hit := script.new() as Control
	hit.name = "TouchTaxCardHit"
	hit._workspace_ref = weakref(workspace)
	hit._card_key = key
	hit.mouse_filter = Control.MOUSE_FILTER_PASS
	hit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(hit)


static func bind_group(controller: RefCounted, group_key: String, entry: Dictionary) -> void:
	if not TouchUI.is_touch() or controller == null:
		return
	var root := entry.get("control") as Control
	if root == null:
		return
	var lanes_box := root.get_node_or_null("Header/Row/Lanes") as Control
	var edit_btn := root.get_node_or_null("Header/Row/GroupTouchEdit") as Button
	if lanes_box == null or edit_btn == null:
		return
	lanes_box.visible = false
	edit_btn.visible = true
	var ctrl_weak: WeakRef = weakref(controller)
	edit_btn.pressed.connect(func() -> void:
		var target_ctrl: RefCounted = ctrl_weak.get_ref() as RefCounted
		if target_ctrl == null:
			return
		var groups: Dictionary = target_ctrl.get("_groups_by_key")
		if not groups.has(group_key):
			return
		var grp: Dictionary = groups[group_key]
		var kinds: Array = grp.get("kinds", [])
		var spins: Dictionary = grp.get("spins", {})
		var lanes: Array = []
		for kind in kinds:
			var spin := spins.get(kind) as SpinBox
			if spin == null:
				continue
			var cleaned: String = MoneyDisplay.strip_unit(spin.get_line_edit().text).replace("%", "").replace(" ", "").strip_edges()
			var captured_kind := String(kind)
			var mode := int(target_ctrl.call("_group_mode", group_key, captured_kind))
			lanes.append({
				"kind": captured_kind,
				"label": String(KIND_NAMES.get(captured_kind, captured_kind)),
				"value_text": cleaned if (cleaned.is_valid_int() or cleaned.is_valid_float()) else "0",
				"mode": mode,
				"hint": "将本组全部条目统一设为该税率",
				"can_reset": true,
				"commit": func(text: String, new_mode: int) -> void:
					var c: RefCounted = ctrl_weak.get_ref() as RefCounted
					if c != null:
						c.call("_on_group_rate_confirmed", text, group_key, captured_kind, new_mode),
				"reset": func() -> void:
					var c: RefCounted = ctrl_weak.get_ref() as RefCounted
					if c != null:
						c.call("_on_group_reset_pressed", group_key, captured_kind),
			})
		var sheet: Control = _ensure_sheet_for_node(edit_btn)
		if sheet != null:
			sheet.call("open_for_card", "%s（整组）" % String(grp.get("label", "分组")), lanes, 0))


func _exit_tree() -> void:
	_tap_guard.cancel()
	_press_touch_index = -1


static func sync_card(_workspace: Control, card: Dictionary) -> void:
	if not TouchUI.is_touch():
		return
	var sub := card.get("sub") as Label
	if sub == null:
		return
	var kinds: Array = card.get("kinds", [])
	var spins: Dictionary = card.get("spins", {})
	var modes: Dictionary = card.get("assessment_modes", {})
	var rates: Dictionary = card.get("rates", {})
	var effective_rates: Dictionary = card.get("effective_rates", {})
	var overridden: Dictionary = card.get("overridden", {})
	var pendings: Dictionary = card.get("pendings", {})
	var is_default := bool(card.get("is_default", false))
	var parts := PackedStringArray()
	var any_override := is_default
	var any_pending := false
	for kind in kinds:
		var spin := spins.get(kind) as SpinBox
		if spin == null:
			continue
		var raw_text := MoneyDisplay.strip_unit(spin.get_line_edit().text).replace("%", "").strip_edges()
		var mode := int(modes.get(kind, 0))
		var shown := ("金币 %s" % raw_text) if mode == 1 else ("%s%%" % raw_text)
		var has_ovr := bool(overridden.get(kind, false))
		if has_ovr:
			any_override = true
		var p_ctl := pendings.get(kind) as Control
		var is_pending := p_ctl != null and p_ctl.visible
		if is_pending:
			any_pending = true
		var eff_suffix := ""
		if not is_default and not is_pending and mode == 0 and effective_rates.has(kind):
			var base_bp := int(rates.get(kind, effective_rates[kind]))
			var eff_bp := int(effective_rates[kind])
			if eff_bp != base_bp:
				eff_suffix = "（修正后 %s）" % TaxLaneEditor._format_value(eff_bp, 0)
		if kinds.size() > 1:
			parts.append("%s %s%s%s" % [String(KIND_NAMES.get(kind, kind)), shown,
				"*" if has_ovr and not is_default else "", eff_suffix])
		elif is_default:
			parts.append(shown)
		elif has_ovr:
			parts.append("覆写 %s%s" % [shown, eff_suffix])
		else:
			parts.append("默认 %s%s" % [shown, eff_suffix])
	var summary := "  ·  ".join(parts)
	if any_pending:
		summary = "%s  ·  待生效" % summary if not summary.is_empty() else "待生效"
	sub.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.text = summary
	sub.visible = true
	sub.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if (any_override or any_pending) else UITokens.DOSSIER_INK_SOFT)


func _gui_input(event: InputEvent) -> void:
	var ws: Control = _workspace_ref.get_ref() as Control if _workspace_ref != null else null
	if not TouchUI.is_touch() or ws == null or not is_instance_valid(ws):
		return
	if event is InputEventMouseMotion:
		if _tap_guard.is_active() and _press_touch_index < 0:
			var gpos := get_global_transform_with_canvas() * (event as InputEventMouseMotion).position
			_tap_guard.move(gpos, -1)
		return
	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _tap_guard.is_active() and _press_touch_index == drag.index:
			_tap_guard.move(drag.position, drag.index)
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var global_pos := get_global_transform_with_canvas() * mb.position
		if mb.pressed:
			# 不在按下时 accept_event()，确保外层 ScrollContainer 可顺畅接管触摸拖拽滚动。
			if _press_touch_index >= 0:
				return
			_press_touch_index = -1
			_tap_guard.begin(global_pos, -1)
			return
		if _press_touch_index >= 0:
			return
		if _tap_guard.end_tap(global_pos, -1):
			_open_sheet(ws)
			accept_event()
		return
	var touch := event as InputEventScreenTouch
	if touch == null:
		return
	if touch.pressed:
		_press_touch_index = touch.index
		_tap_guard.begin(touch.position, touch.index)
		return
	if _press_touch_index != touch.index:
		return
	_press_touch_index = -1
	if _tap_guard.end_tap(touch.position, touch.index):
		_open_sheet(ws)
		accept_event()


func _open_sheet(ws: Control) -> void:
	var rows: Dictionary = ws.get("_rows")
	if not rows.has(_card_key):
		return
	var card: Dictionary = rows[_card_key]
	var title_label := card.get("name") as Label
	var title_text: String = title_label.text if title_label != null else "调整税率"
	var is_default := bool(card.get("is_default", false))
	var kinds: Array = card.get("kinds", [])
	var spins: Dictionary = card.get("spins", {})
	var modes: Dictionary = card.get("assessment_modes", {})
	var overridden: Dictionary = card.get("overridden", {})
	var ws_weak: WeakRef = weakref(ws)
	var card_key_copy: String = _card_key
	var lanes: Array = []
	for kind in kinds:
		var spin := spins.get(kind) as SpinBox
		if spin == null:
			continue
		var cleaned: String = MoneyDisplay.strip_unit(spin.get_line_edit().text).replace("%", "").replace(" ", "").strip_edges()
		var mode := int(modes.get(kind, 0))
		var def_rate := int(ws.call("_default_rate", kind))
		var def_mode := int(ws.call("_default_mode", kind))
		var hint: String = "" if is_default else ("国家默认 %s" % TaxLaneEditor._format_value(def_rate, def_mode))
		var captured_kind := String(kind)
		lanes.append({
			"kind": captured_kind,
			"label": String(KIND_NAMES.get(captured_kind, captured_kind)),
			"value_text": cleaned if not cleaned.is_empty() else "0",
			"mode": mode,
			"hint": hint,
			"can_reset": not is_default and bool(overridden.get(captured_kind, false)),
			"commit": func(text: String, new_mode: int) -> void:
				var target_ws: Control = ws_weak.get_ref() as Control
				if target_ws != null and is_instance_valid(target_ws):
					target_ws.call("_on_rate_confirmed", text, card_key_copy, captured_kind, new_mode),
			"reset": func() -> void:
				var target_ws: Control = ws_weak.get_ref() as Control
				if target_ws != null and is_instance_valid(target_ws):
					target_ws.call("_on_reset_pressed", card_key_copy, captured_kind),
		})
	var sheet: Control = _ensure_sheet()
	if sheet != null:
		sheet.call("open_for_card", title_text, lanes, 0)


func _ensure_sheet() -> Control:
	return _ensure_sheet_for_node(self)


static func _ensure_sheet_for_node(origin: Node) -> Control:
	var layer: Node = ViewportProfileScript.modal_host_for(origin)
	if layer == null:
		return null
	var existing := layer.get_node_or_null("TouchTaxSheet") as Control
	if existing != null:
		return existing
	var scene := load(SHEET_SCENE_PATH) as PackedScene
	if scene == null:
		return null
	var inst := scene.instantiate() as Control
	inst.name = "TouchTaxSheet"
	layer.add_child(inst)
	return inst
