extends VBoxContainer

## Both pages issue one sealed command with stable identities. Quotes are
## already priced by the executor; this view only totals displayed rows.
const ESTIMATE_HINT := "按现有兵力与当前路线估算最后抵达时间及日均口粮、军费变化。"
const UNAVAILABLE := {"empty": "等待兵员", "withdraw": "本线正在撤回", "busy": "部队忙碌，抵达待定",
	"route": "暂无可用路线", "contact": "接触已中断", "planning": "路线待估"}
var unit_names := {}
var _toggle := UIControlParts.button()
var _list := UIControlParts.item_list()
var _summary := UIControlParts.label()
var _confirm := UIControlParts.button()
var _feedback := UIControlParts.label()
var _submit: Callable
var _groups := {}
var _target := {}
var _identity := []
var _template := false
var _invalidated := false


func _ready() -> void:
	_toggle.toggle_mode = true
	_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	MilitaryPaperStyle.ink_link(_toggle)
	_toggle.toggled.connect(_expand)
	add_child(_toggle)
	_list.select_mode = ItemList.SELECT_TOGGLE
	_list.tooltip_text = "可多选，最多 256 个军团。"
	_list.custom_minimum_size.y = 146
	_list.multi_selected.connect(func(_index, _selected):
		_invalidated = false
		_feedback.text = ""
		_feedback.hide()
		_preview())
	add_child(_list)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary)
	_confirm.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_confirm.pressed.connect(_send)
	add_child(_confirm)
	_feedback.visible = false
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_feedback)
	_expand(false)
	visible = false


func _expand(open: bool) -> void:
	_list.visible = open
	_summary.visible = open
	_confirm.visible = open
	if open:
		_preview()


func bind_rows(owner: int, target: Dictionary, groups: Dictionary, template: bool, submit: Callable) -> void:
	_submit = submit
	_template = template
	var key := [owner, template, int(target.get("id" if template else "front_id", 0))]
	var reset := key != _identity
	var selected := PackedInt64Array() if reset else _ids()
	if reset:
		_identity = key
		_toggle.button_pressed = false
		_feedback.text = ""
		_feedback.hide()
		_invalidated = false
	elif template and _target.get("int_pairs") != target.get("int_pairs") and not selected.is_empty():
		_invalidated = true
	_target = target
	_groups = groups
	_toggle.text = "套用模板" if template else "批量派遣军团"
	var name_counts := {}
	for group in groups.values():
		if group.get("template", false) or group.get("closing", false):
			continue
		var label_name := String(group.name) if not String(group.name).is_empty() else "未命名军团"
		name_counts[label_name] = int(name_counts.get(label_name, 0)) + 1
	var options := {}
	for group in groups.values():
		if group.get("template", false) or group.get("closing", false):
			continue
		var line := int(group.get("front_id", 0))
		if not template and line == key[2]:
			continue
		var status := "定额 %d 人" % group.target_heads if template else ("已部署" if line else "预备待命")
		var label_name := String(group.name) if not String(group.name).is_empty() else "未命名军团"
		if int(name_counts.get(label_name, 0)) > 1:
			label_name = "%s #%d" % [label_name, group.id]
		options[group.id] = "%s　·　%s" % [label_name, status]
	# A single eligible corps already has a direct deployment action.
	visible = key[2] > 0 and (not options.is_empty() if template else options.size() > 1 and target.get("active", false))
	if not visible:
		_toggle.button_pressed = false
		_list.clear()
		return
	var rebuild := reset or _list.item_count != options.size()
	var index := 0
	for id in options:
		if rebuild or _list.get_item_metadata(index) != id or _list.get_item_text(index) != options[id]:
			rebuild = true
			break
		index += 1
	if rebuild:
		_list.clear()
		for id in options:
			var item := _list.add_item(options[id])
			_list.set_item_metadata(item, id)
			if selected.has(id):
				_list.select(item, false)
		if selected.size() != _list.get_selected_items().size():
			_invalidated = true
	if _toggle.button_pressed:
		_preview()


func _ids() -> PackedInt64Array:
	var ids := PackedInt64Array()
	for index in _list.get_selected_items():
		ids.append(_list.get_item_metadata(index))
	ids.sort()
	return ids


# Only aggregate complete, published quotes. An unpriced member must never
# turn a partial total into a cheaper-looking option.
static func deployment_text(rows: Array, front: int) -> String:
	var days := 0
	var cost := 0
	var food := 0
	var unavailable := PackedStringArray()
	for row in rows:
		var estimate: Dictionary = row.get("deployments", {}).get(front, {})
		var state: String = estimate.get("status", "unknown")
		if state != "ready" or estimate.get("days", -1) < 0 or estimate.get("daily_rations", -1) < 0:
			var reason: String = UNAVAILABLE.get(state, "暂无可靠预估")
			if not unavailable.has(reason):
				unavailable.append(reason)
			continue
		days = maxi(days, estimate.days)
		var price: int = estimate.get("daily_cost", -1)
		cost = -1 if cost < 0 or price < 0 or price > 9223372036854775807 - cost else cost + price
		if estimate.daily_rations > 9223372036854775807 - food:
			return "暂无可靠预估"
		food += estimate.daily_rations
	if not unavailable.is_empty():
		return "、".join(unavailable)
	if rows.is_empty():
		return ""
	var arrival := "现员已在前线" if not days else "现员约 %d 日到齐" % days
	var price_text := MilitaryViewModel._money_text(cost) if cost >= 0 else "待估"
	return "%s　·　口粮 +%d / 日　·　军团日费 %s" % [arrival, food, price_text]


func _preview() -> void:
	var ids := _ids()
	_confirm.disabled = true
	_confirm.text = "确认套用" if _template else "确认派遣"
	_confirm.tooltip_text = "仅替换已保存的编制定额，保留名称、补员优先级和部署。人员逐日调整。" if _template else "整团调动，原战线不再保留这些军团。"
	if _invalidated:
		_summary.text = "模板或名单已改变，请重新勾选后确认。"
		return
	if ids.is_empty() or ids.size() > 256:
		_summary.text = "最多选择 256 个军团"
		return
	if not _template:
		var rows := []
		for id in ids:
			rows.append(_groups[id])
		_summary.tooltip_text = ESTIMATE_HINT
		var dest_name := String(_target.get("zone", ""))
		var dest_label := "%s 战线" % dest_name if not dest_name.is_empty() else "战线 #%d" % _target.front_id
		_summary.text = "%d 个军团 → %s　·　%s" % [ids.size(), dest_label, deployment_text(rows, _target.front_id)]
		_confirm.disabled = false
		return
	if _target.get("template_locked", false):
		_summary.text = "此模板含未解锁兵种，不能批量套用。"
		return
	var composition := {}
	var old_heads := 0
	var new_heads := 0
	var old_cost := 0
	var new_cost := 0
	var priced := true
	for id in ids:
		var row: Dictionary = _groups[id]
		for side in 2:
			var pairs: PackedInt32Array = (row if side == 0 else _target).int_pairs
			for i in range(0, pairs.size(), 2):
				var totals: Array = composition.get(pairs[i], [0, 0])
				totals[side] += pairs[i + 1]
				composition[pairs[i]] = totals
		old_heads += int(row.target_heads)
		new_heads += int(_target.target_heads)
		var before := int(row.get("quota_daily_cost", -1))
		var after := int(_target.get("quota_daily_cost", -1))
		if before < 0 or after < 0 or before > 9223372036854775807 - old_cost or after > 9223372036854775807 - new_cost:
			priced = false
		elif priced:
			old_cost += before
			new_cost += after
	var price := "%s → %s" % [MilitaryViewModel._money_text(old_cost), MilitaryViewModel._money_text(new_cost)] if priced else "暂无可靠估价"
	_summary.text = "%d 个军团　·　总定额 %d → %d 人　·　满编日成本估计 %s" % [ids.size(), old_heads, new_heads, price]
	var changes := PackedStringArray()
	var units := composition.keys()
	units.sort()
	for unit in units:
		var values: Array = composition[unit]
		if values[0] != values[1]:
			changes.append("%s %d → %d" % [unit_names.get(unit, "#%d" % unit), values[0], values[1]])
	if not changes.is_empty():
		_summary.text += "\n" + "　·　".join(changes)
	_confirm.disabled = false


func _send() -> void:
	if not visible or not _toggle.button_pressed or _confirm.disabled or not _submit.is_valid():
		return
	var args := {"corps_ids": _ids()}
	if _template:
		args.template_id = _target.id
		args.int_pairs = _target.int_pairs
	else:
		args.front_id = _target.front_id
	var op := &"military.corps.apply_template" if _template else &"military.corps.deploy_batch"
	var result: Dictionary = _submit.call(op, args)
	if result.get("ok", false):
		_feedback.text = ""
		_feedback.hide()
		_list.deselect_all()
		_toggle.button_pressed = false
	else:
		_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		var msg := String(result.get("message", ""))
		_feedback.text = msg if not msg.is_empty() else "未能执行该操作。"
		_feedback.show()
