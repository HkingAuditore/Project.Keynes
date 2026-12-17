extends MilitaryFramePanel

## Only the published country supplies candidates, progress and the suggested line.
const NAMES := ["恢复原有控制", "取得地区", "吞并", "一次性赔款"]
const PAGE := 20
var _host
var _country := 0
var _war: Dictionary = {}
var _target: Dictionary = {}
var _pending: Dictionary = {}
var _editing := false
var _claims := PackedInt32Array()
var _page := 0
var _title := UIControlParts.label()
var _progress_bar := AimProgressBar.new()
var _change := UIControlParts.button()
var _jump := UIControlParts.button()
var _selected_line := 0
var _editor := UIControlParts.h_flow_container()
var _kind := UIControlParts.option_button()
var _amount := UIControlParts.spin_box()
var _place := UIControlParts.option_button()
var _prev := UIControlParts.button()
var _next := UIControlParts.button()
var _confirm := UIControlParts.button()
var _cancel := UIControlParts.button()
var _note := UIControlParts.label()


class AimProgressBar extends DossierChart:
	var _label := ""
	var _ratio := 0.0
	var _value_text := ""
	var _obsolete := false

	func _init() -> void:
		super()
		custom_minimum_size = Vector2(180.0, 22.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func set_progress(label: String, ratio: float, value_text: String, obsolete: bool) -> void:
		_label = label
		_ratio = clampf(ratio, 0.0, 1.0)
		_value_text = value_text
		_obsolete = obsolete
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		if w < 80.0:
			return
		var lbl_w := _text_width(_label, 12, "sans_strong") + 8.0
		_text(Vector2(0.0, 15.0), _label, 12, UITokens.DOSSIER_INK_MUTED, "sans_strong")
		var val_w := maxf(48.0, _text_width(_value_text, 12, "numeral") + 6.0)
		var ink := UITokens.DOSSIER_INK_MUTED if _obsolete else (
			UITokens.DOSSIER_VERDIGRIS if _ratio >= 0.99 else (
				UITokens.DOSSIER_BRASS if _ratio >= 0.4 else UITokens.DOSSIER_OXBLOOD))
		_text(Vector2(w - val_w, 15.0), _value_text, 12, ink, "numeral", HORIZONTAL_ALIGNMENT_RIGHT, val_w)
		var bar_x := lbl_w
		var bar_w := maxf(24.0, w - bar_x - val_w - 8.0)
		var track := Rect2(Vector2(bar_x, 7.0), Vector2(bar_w, 8.0))
		_rounded_bar(track, UITokens.DOSSIER_TRACK, 4.0)
		if not _obsolete and _ratio > 0.001:
			_rounded_bar(Rect2(track.position, Vector2(bar_w * _ratio, 8.0)), ink, 4.0)


func _ready() -> void:
	visible = false
	content_margin = Vector4(14, 10, 14, 10)
	var body := UIControlParts.v_box_container()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var heading := UIControlParts.h_flow_container()
	heading.add_theme_constant_override("h_separation", 10)
	body.add_child(heading)
	heading.add_child(MilitaryPaperStyle.sticker("military.war.score", 24))
	_title.theme_type_variation = &"PKDossierKicker"
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title.custom_minimum_size.x = 160
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.add_child(_title)
	heading.add_child(_change)
	heading.add_child(_jump)
	body.add_child(_progress_bar)
	body.add_child(_editor)
	_editor.add_theme_constant_override("h_separation", 8)
	_editor.add_theme_constant_override("v_separation", 6)
	for item in [_kind, _prev, _place, _next, _amount, _confirm, _cancel]:
		_editor.add_child(item)
	body.add_child(_note)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.theme_type_variation = &"PKDossierCaption"
	_change.text = "调整诉求"
	MilitaryPaperStyle.ink_link(_change)
	_change.pressed.connect(_edit)
	_jump.text = "查看相关战线"
	MilitaryPaperStyle.ink_link(_jump)
	_jump.pressed.connect(func(): _host.open_front_command(_war.war_id, _war.recommended_front))
	_kind.fit_to_longest_item = false
	_kind.clip_text = true
	_kind.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_kind.custom_minimum_size.x = 124
	_place.fit_to_longest_item = false
	_place.clip_text = true
	_place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_place.custom_minimum_size.x = 156
	for label in NAMES:
		_kind.add_item(label)
	_kind.item_selected.connect(_show_kind)
	_amount.min_value = 100
	_amount.max_value = 100000000
	_amount.step = 100
	_amount.custom_minimum_size.x = 160
	_prev.text = "上一页"
	_next.text = "下一页"
	_prev.pressed.connect(func(): _fill(_page - 1))
	_next.pressed.connect(func(): _fill(_page + 1))
	_confirm.theme_type_variation = &"PKSealPrimaryButton"
	_confirm.pressed.connect(_send)
	_cancel.text = "取消"
	MilitaryPaperStyle.ink_link(_cancel)
	_cancel.pressed.connect(_close)


func refresh(host) -> void:
	_host = host
	var snap: Dictionary = host._vm.snapshot()
	var country := int(snap.get("country", 0))
	var row: Dictionary = {}
	for war in snap.get("wars", []):
		if war.war_id == host._selected_war and war.has("aim"):
			row = war
	if country != _country:
		_pending = {}
		_target = {}
		_editing = false
	_country = country
	if not _target.is_empty():
		var candidate: Dictionary = host._declare_row(_target.id)
		if not candidate.get("can_declare", false) or candidate.handle != _target.handle:
			_target = {}
			_editing = false
	elif row.get("war_id") != _war.get("war_id") or row.get("aim") != _war.get("aim") or row.get("aim_value") != _war.get("aim_value"):
		_editing = false
	_war = row
	if not _pending.is_empty() and snap.get("published_day", -1) >= _pending.day:
		var applied := false
		for war in snap.get("wars", []):
			if (_pending.id == war.war_id if _pending.id else war.defender_slot == _pending.slot and war.attacker_slot == snap.country_slot):
				applied = war.get("aim") == _pending.kind and war.get("aim_value") == _pending.value
		host._flash("战争诉求已生效。" if applied else "诉求未生效，请核对战争和领土变化。", not applied)
		_pending = {}
	visible = country != 0 and (not row.is_empty() or not _target.is_empty() or not _pending.is_empty())
	if not visible:
		return
	var slot := int(_target.get("slot", -1))
	if _target.is_empty() and not row.is_empty():
		slot = row.defender_slot if row.attacker_slot == snap.country_slot else row.attacker_slot
	var claims: PackedInt32Array = snap.get("known_claims", {}).get(slot, PackedInt32Array())
	if _editing and _claims != claims:
		_editing = false
		_target = {}
		host._flash("候选地区已变化，请重新选择。", true)
		refresh(host)
		return
	_claims = claims
	_title.text = "战争诉求"
	_progress_bar.visible = false
	if not _target.is_empty():
		_title.text = "向 %s 宣战　·　选择本国诉求" % _target.name
	elif not row.is_empty():
		var detail := String(NAMES[row.aim])
		if row.aim == 1:
			detail += " · " + host._vm.cell_name(row.aim_value)
		elif row.aim == 3:
			detail += " %d" % row.aim_value
		var kind_label := "谈判筹码" if row.aim == 3 else "控制进度"
		var pct := float(row.aim_progress_bp) / 100.0
		var progress := "已失效" if row.aim_obsolete else "%.1f%%" % pct
		_title.text = "本国诉求　%s" % detail
		_progress_bar.visible = not _editing
		_progress_bar.set_progress(kind_label, float(row.aim_progress_bp) / 10000.0, progress, bool(row.aim_obsolete))
	_change.visible = not _editing and _pending.is_empty() and not row.is_empty()
	show_line(_selected_line)
	_editor.visible = _editing
	_note.visible = not _pending.is_empty()
	_note.text = "明日生效" if not _pending.is_empty() else ""
	if _editing:
		_show_kind(_kind.selected)


func show_line(front: int) -> void:
	_selected_line = front
	var target: int = _war.get("recommended_front", 0)
	_jump.visible = not _editing and target > 0 and target != front


func declare(row: Dictionary) -> void:
	if not _pending.is_empty():
		return
	_target = row
	_editing = false
	refresh(_host)
	if not _target.is_empty():
		_edit()


func _edit() -> void:
	_editing = true
	refresh(_host)
	if not _editing:
		return
	var kind := 0 if not _target.is_empty() else int(_war.aim)
	_amount.value = _war.aim_value if kind == 3 else 100
	var index := _claims.find(_war.aim_value) if kind == 1 else -1
	_fill(floori(maxi(index, 0) / float(PAGE)))
	if index >= 0:
		_place.select(index % PAGE)
	_kind.select(kind)
	_show_kind(kind)
	_confirm.text = "确认宣战" if not _target.is_empty() else "确认调整"


func _fill(page: int) -> void:
	_page = page
	_place.clear()
	for i in range(page * PAGE, mini((page + 1) * PAGE, _claims.size())):
		_place.add_item(_host._vm.cell_name(_claims[i]), _claims[i])
	_prev.disabled = page == 0
	_next.disabled = (page + 1) * PAGE >= _claims.size()


func _show_kind(kind: int) -> void:
	_amount.visible = kind == 3
	_place.visible = kind == 1
	_prev.visible = kind == 1 and _claims.size() > PAGE
	_next.visible = _prev.visible
	_confirm.disabled = kind == 1 and _claims.is_empty()
	_note.visible = _confirm.disabled or not _pending.is_empty()
	_note.text = "无已探索敌地" if _confirm.disabled else ("明日生效" if not _pending.is_empty() else "")


func _close() -> void:
	_target = {}
	_editing = false
	refresh(_host)


func _send() -> void:
	refresh(_host)
	if not _editing or _confirm.disabled or not _host._vm.available():
		return
	if _amount.get_line_edit().has_focus():
		_amount.apply()
	var kind := _kind.selected
	var value := _place.get_selected_id() if kind == 1 else (int(_amount.value) if kind == 3 else 0)
	var declaring := not _target.is_empty()
	var args := {"aim": kind, "aim_value": value}
	args["target" if declaring else "war_id"] = _target.handle if declaring else _war.war_id
	var ticket: Dictionary = _host._request(&"military.war.declare" if declaring else &"military.war.set_objective", args)
	if ticket.get("ok", false):
		if ticket.has("effective_day"):
			_pending = {"day": ticket.effective_day, "id": args.get("war_id", 0), "slot": _target.get("slot", -1), "kind": kind, "value": value}
		_close()
