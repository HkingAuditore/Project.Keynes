extends PanelContainer

signal build_requested(request: Dictionary)

@onready var _build: Button = $Box/Header/Build
@onready var _demolish: Button = $Box/Header/Demolish
@onready var _confirm: Timer = $Confirm
@onready var _summary: Label = $Box/Summary
@onready var _feedback: Label = $Box/Feedback
@onready var _pending: Timer = $Pending

var _building_id := ""
var _cell := -1
var _eligible := false
var _owner_signature := -1


func _ready() -> void:
	_build.pressed.connect(_request_build)
	_demolish.pressed.connect(_request_demolition)
	_confirm.timeout.connect(_sync_button)
	_demolish.mouse_exited.connect(_cancel_confirmation)
	visibility_changed.connect(_cancel_confirmation)
	_pending.timeout.connect(_sync_button)


func set_row(row: Dictionary) -> void:
	var option: Dictionary = row.get("construction_option", {})
	var building_id := String(row.get("building_type_id", ""))
	var cell := int(row.get("construction_cell", -1))
	var signature := int(row.get("demolition_owner", -1)) if row.get("can_demolish", false) else -1
	if cell != _cell or building_id != _building_id or signature != _owner_signature:
		_pending.stop()
		_confirm.stop()
		_feedback.hide()
	_owner_signature = signature
	_demolish.visible = signature >= 0 and cell >= 0 and not building_id.is_empty()
	_cell = cell
	_building_id = building_id
	_build.visible = cell >= 0 and not building_id.is_empty() \
		and String(option.get("building_id", "")) == building_id
	_eligible = _build.visible and bool(option.get("eligible", false))
	_sync_button()
	var materials: Array = option.get("material_status", [])
	var free := bool(option.get("material_free", false))
	var use_base := materials.is_empty() and not free
	if use_base:
		materials = row.get("construction_requirements", [])
	$Box/Header/Title.text = "每栋基础建材" if use_base else "每栋建材"
	$Box/Requirements.set_rows(materials)
	$Box/Requirements.visible = not materials.is_empty()
	var parts := PackedStringArray()
	if free:
		parts.append("不耗建材")
	if int(option.get("days", 0)) > 0:
		parts.append("工期 %d 天" % option.days)
	if int(option.get("cash_required", 0)) > 0:
		parts.append("市购支出 %s" % option.cash_text)
	var reason := String(option.get("reason_text", ""))
	if not reason.is_empty():
		parts.append(reason)
	_summary.text = " · ".join(parts)
	_summary.visible = not parts.is_empty()
	_summary.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED \
		if reason.is_empty() else UITokens.DOSSIER_OXBLOOD)
	visible = _build.visible or _demolish.visible or not materials.is_empty() or _summary.visible


func _cancel_confirmation() -> void:
	_confirm.stop()
	_sync_button()


func _sync_button() -> void:
	_build.disabled = not _eligible or not _pending.is_stopped()
	_build.text = "建造"
	_demolish.disabled = not _demolish.visible or not _pending.is_stopped()
	_demolish.text = "拆除" if _confirm.is_stopped() else "确认拆除"


func _request_build() -> void:
	if _build.disabled or not is_visible_in_tree():
		return
	_confirm.stop()
	_pending.start(BuildingWorkspace.PENDING_SECONDS)
	_sync_button()
	build_requested.emit({"cell_idx": _cell, "building_id": StringName(_building_id)})


func _request_demolition() -> void:
	if _demolish.disabled or not _demolish.is_visible_in_tree():
		return
	if _confirm.is_stopped():
		_confirm.start()
		_sync_button()
		return
	_confirm.start()
	_pending.start(BuildingWorkspace.PENDING_SECONDS)
	_sync_button()
	build_requested.emit({"op": "construction.demolish", "cell_idx": _cell,
		"building_id": StringName(_building_id), "owner_signature": _owner_signature})


func set_feedback(building_id: String, message: String, ok: bool) -> void:
	if building_id != _building_id or not (_build.visible or _demolish.visible):
		return
	_pending.stop()
	if not ok:
		_confirm.stop()
	_sync_button()
	_feedback.text = "" if ok else message.strip_edges()
	_feedback.visible = not _feedback.text.is_empty()
	_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
