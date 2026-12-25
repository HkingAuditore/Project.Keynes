extends RefCounted

## 行政区划「区划政令」卡片协作者（挂在 AdminDistrictsWorkspace._detail_body 内）。
##
## 由第 4 政体槽位「地方治理 → 区划政令（CAP_DISTRICT_DECREES）」解锁：
## - 人口引导政令：鼓励迁入 (1) / 保持平衡 (0) / 引导疏散 (2)
## - 产业导向政令：无导向 (-1) / 农业 (0) / 采掘 (1) / 制造 (2) / 能源 (3) / 知识 (4)

const POP_DECREE_LABELS := {
	0: "保持平衡",
	1: "鼓励迁入",
	2: "引导疏散",
}
const SECTOR_LABELS := [
	[-1, "无导向"],
	[0, "农业优先"],
	[1, "采掘优先"],
	[2, "制造优先"],
	[3, "能源优先"],
	[4, "知识优先"],
]


static func ensure_card(ws) -> Control:
	if ws == null or ws._detail_body == null:
		return null
	if ws.has_meta(&"_decrees_card"):
		var existing := ws.get_meta(&"_decrees_card") as Control
		if is_instance_valid(existing):
			return existing

	var card := PanelContainer.new()
	card.name = "DistrictDecreesCard"
	card.theme_type_variation = &"PKPaperCard"
	ws._detail_body.add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title := Label.new()
	title.name = "Title"
	title.text = "区划政令（地方治理）"
	title.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	box.add_child(title)

	var lock_hint := Label.new()
	lock_hint.name = "LockHint"
	lock_hint.text = "当前为「中央直辖」：在政务→政体切换至「区划政令」后，可为本区下达人口引导与产业导向。"
	lock_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lock_hint.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	box.add_child(lock_hint)

	var controls := VBoxContainer.new()
	controls.name = "Controls"
	controls.add_theme_constant_override("separation", 6)
	box.add_child(controls)

	var pop_row := HBoxContainer.new()
	pop_row.add_theme_constant_override("separation", 8)
	controls.add_child(pop_row)
	var pop_lbl := Label.new()
	pop_lbl.text = "人口引导"
	pop_lbl.custom_minimum_size = Vector2(72.0, 0.0)
	pop_row.add_child(pop_lbl)
	var pop_picker := OptionButton.new()
	pop_picker.name = "PopPicker"
	pop_picker.focus_mode = Control.FOCUS_NONE
	pop_picker.add_item("保持平衡", 0)
	pop_picker.add_item("鼓励迁入", 1)
	pop_picker.add_item("引导疏散", 2)
	pop_picker.item_selected.connect(func(idx: int) -> void:
		_submit_decree(ws, true, pop_picker.get_item_id(idx)))
	pop_row.add_child(pop_picker)

	var ind_row := HBoxContainer.new()
	ind_row.add_theme_constant_override("separation", 8)
	controls.add_child(ind_row)
	var ind_lbl := Label.new()
	ind_lbl.text = "产业导向"
	ind_lbl.custom_minimum_size = Vector2(72.0, 0.0)
	ind_row.add_child(ind_lbl)
	var ind_picker := OptionButton.new()
	ind_picker.name = "IndPicker"
	ind_picker.focus_mode = Control.FOCUS_NONE
	for spec in SECTOR_LABELS:
		ind_picker.add_item(String(spec[1]), int(spec[0]))
	ind_picker.item_selected.connect(func(idx: int) -> void:
		_submit_decree(ws, false, ind_picker.get_item_id(idx)))
	ind_row.add_child(ind_picker)

	ws.set_meta(&"_decrees_card", card)
	ws.set_meta(&"_decrees_pop_picker", pop_picker)
	ws.set_meta(&"_decrees_ind_picker", ind_picker)
	ws.set_meta(&"_decrees_lock_hint", lock_hint)
	ws.set_meta(&"_decrees_controls", controls)
	return card


static func sync(ws, district: Dictionary, unlocked: bool) -> void:
	var card := ensure_card(ws)
	if card == null:
		return
	var did := int(district.get("district_id", 0))
	card.visible = did > 0
	if did <= 0:
		return
	var lock_hint := ws.get_meta(&"_decrees_lock_hint") as Control
	var controls := ws.get_meta(&"_decrees_controls") as Control
	var pop_picker := ws.get_meta(&"_decrees_pop_picker") as OptionButton
	var ind_picker := ws.get_meta(&"_decrees_ind_picker") as OptionButton
	if lock_hint != null:
		lock_hint.visible = not unlocked
	if controls != null:
		controls.visible = unlocked
	if not unlocked:
		return
	var pop_val := int(district.get("population_decree", 0))
	var ind_val := int(district.get("industry_decree_sector", -1))
	_select_by_id(pop_picker, pop_val)
	_select_by_id(ind_picker, ind_val)


static func _select_by_id(picker: OptionButton, id_val: int) -> void:
	if picker == null:
		return
	for i in range(picker.item_count):
		if picker.get_item_id(i) == id_val:
			picker.select(i)
			return


static func _submit_decree(ws, is_population: bool, value: int) -> void:
	if ws == null or ws._player_controller == null:
		return
	var did := int(ws._selected_id)
	if did <= 0:
		return
	var country = ws._player_controller.get_country_facade() \
		if ws._player_controller.has_method("get_country_facade") else null
	if country == null:
		return
	var handle := int(ws._player_controller.player_country_handle()) \
		if ws._player_controller.has_method("player_country_handle") else 0
	var eff_day := int(ws._player_controller.next_command_day()) \
		if ws._player_controller.has_method("next_command_day") else 1
	var res: Dictionary
	if is_population:
		res = country.submit_set_district_population_decree(handle, did, value, eff_day)
	else:
		res = country.submit_set_district_industry_decree(handle, did, value, eff_day)
	if ws._status_label != null:
		var ok := bool(res.get("ok", false))
		ws._status_label.text = "区划政令已提交（次日生效）。" if ok \
			else ("无法设置区划政令：%s" % String(res.get("reason", "条件不满足")))
