extends VBoxContainer

signal item_activated(item: Dictionary)
signal subject_requested(kind: String, id: String, source: Button)

const Catalog = preload("res://scripts/research/development_achievement_catalog.gd")
const Presentation = preload("res://scripts/technology/technology_network_presentation.gd")
const Badge = preload("res://scenes/ui/icon_badge.tscn")

var _rows: Array[Dictionary] = []


func set_items(items: Array, subjects: Dictionary, reset: bool) -> void:
	while _rows.size() < items.size():
		_add_row()
	for i in _rows.size():
		var row := _rows[i]
		row.root.visible = i < items.size()
		if i >= items.size():
			continue
		var item: Dictionary = items[i]
		row.root.add_theme_constant_override("margin_left", mini(3, int(item.get("depth", 0))) * 10)
		row.badge.set_semantic(item.get("icon", &"metric.technology"), item.get("accent", UITokens.DOSSIER_BRASS))
		var jump := int(item.get("target_index", -1)) >= 0
		row.jump.visible = jump
		row.label.visible = not jump
		var prefix := "（%d）" % int(item.ordinal) if item.has("ordinal") else ""
		if jump:
			row.jump.set_meta("item", item)
			row.jump.text = prefix + String(item.text).trim_prefix("前置科技：")
		else:
			var text := String(item.text).trim_prefix("研究条件 · ")
			if item.has("group_size"):
				text = text.replace("以下条件全部满足", "须全部达成").replace("以下条件任意满足一项", "任选一项")
				if text == "须全部达成":
					text += "  ·  %d/%d" % [item.group_met, item.group_size]
				elif text == "任选一项":
					text = "%d 项中任选一项" % item.group_size
			row.label.text = prefix + text
			row.label.add_theme_font_size_override("font_size", 18 if item.has("route") else 16)
			row.label.add_theme_color_override("font_color", UITokens.DOSSIER_UMBER if item.has("route") else UITokens.ARCHIVE_INK)
		row.progress.visible = int(item.get("days", -1)) >= 0 and not item.get("met", false)
		if row.progress.visible:
			row.progress.max_value = item.target_days
			row.progress.value = item.days
		var d: Dictionary = item.get("development", {})
		var key := String(d.get("signal_id", ""))
		if reset or row.key != key or (not key.is_empty() and row.subjects != subjects):
			_rules(row, d, subjects, reset or row.key != key)
			row.key = key
			row.subjects = subjects


func _add_row() -> void:
	var root := MarginContainer.new()
	add_child(root)
	var line := HBoxContainer.new()
	root.add_child(line)
	var badge := Badge.instantiate() as IconBadge
	badge.custom_minimum_size = Vector2(20, 20)
	badge.size_flags_vertical = SIZE_SHRINK_BEGIN
	line.add_child(badge)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(body)
	var label := _label(body)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 6
	body.add_child(bar)
	var row := {"root": root, "badge": badge, "label": label, "progress": bar, "jump": _button(body),
		"toggle": _button(body), "extra": VBoxContainer.new(), "key": null, "subjects": {}}
	body.add_child(row.extra)
	row.jump.pressed.connect(_activate.bind(row.jump))
	row.toggle.theme_type_variation = &"PKDossierLink"
	row.toggle.toggle_mode = true
	row.toggle.toggled.connect(row.extra.set_visible)
	_rows.append(row)


func _activate(button: Button) -> void:
	item_activated.emit(button.get_meta("item"))


func _rules(row: Dictionary, d: Dictionary, subjects: Dictionary, reset: bool) -> void:
	for child in row.extra.get_children():
		row.extra.remove_child(child)
		child.queue_free()
	var kind := ""
	match int(d.get("subject_kind", -1)):
		Catalog.SubjectKind.GOOD: kind = "good"
		Catalog.SubjectKind.BUILDING: kind = "building"
	var hidden := 0
	if not kind.is_empty():
		for id in d.subject_ids:
			if not subjects.has(kind + ":" + id):
				hidden += 1
				continue
			var link := _button(row.extra)
			link.set_meta("subject_id", id)
			link.set_meta("subject_kind", kind)
			link.text = Presentation.content_effect_name({"kind": kind, "id": id})
			link.icon = IconCatalog.texture_for_key(IconCatalog.good_semantic(id) if kind == "good" else &"economy.building")
			link.add_theme_constant_override("icon_max_width", 22)
			link.pressed.connect(subject_requested.emit.bind(kind, id, link))
	if hidden > 0:
		_label(row.extra).text = "%d 项尚未公开" % hidden
	if int(d.get("metric_type", -1)) == Catalog.MetricType.NATIONAL_OUTPUT:
		_label(row.extra).text = "按全国所有建筑的实际产出 ÷ 生产周期合计；仅全国市场模式下累计，未完成前中断会重置连续天数。"
	elif d.get("cumulative", false):
		_label(row.extra).text = "中断保留进度。达到门槛的 2、3、4 倍时，按对应倍数累计，最高 4 倍。"
	elif int(d.get("duration_days", 1)) > 1:
		_label(row.extra).text = "未完成前，达标中断会重置连续天数。"
	row.toggle.visible = row.extra.get_child_count() > 0
	row.toggle.text = "达成规则" if kind.is_empty() else "计入范围与规则"
	if reset or not row.toggle.visible:
		row.toggle.set_pressed_no_signal(false)
	row.extra.visible = row.toggle.button_pressed


func _button(parent: Control) -> Button:
	var btn := Button.new()
	btn.theme_type_variation = &"PKDossierRowButton"
	btn.add_theme_font_size_override("font_size", 16)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.custom_minimum_size.y = 34
	parent.add_child(btn)
	return btn


func _label(parent: Control) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 16)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", UITokens.ARCHIVE_INK)
	parent.add_child(label)
	return label
