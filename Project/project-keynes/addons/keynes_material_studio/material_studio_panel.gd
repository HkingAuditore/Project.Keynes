@tool
extends Control

const ParamZhDocs = preload("res://addons/keynes_material_studio/param_zh_docs.gd")

var _debugger: EditorDebuggerPlugin
var _material_search: LineEdit
var _material_tree: Tree
var _param_search: LineEdit
var _modified_only_check: CheckBox
var _title_label: Label
var _shader_path_label: Label
var _save_btn: Button
var _save_all_btn: Button
var _reload_btn: Button
var _reset_all_btn: Button
var _params_vbox: VBoxContainer

var _selected_id: StringName = &""
var _dirty_ids: Dictionary = {} # StringName -> bool
var _loaded_materials: Dictionary = {} # StringName -> ShaderMaterial
var _baseline_values: Dictionary = {} # StringName -> Dictionary[StringName, Variant]
var _tree_items: Dictionary = {} # StringName -> TreeItem
var _collapsed_groups: Dictionary = {} # String -> bool
var _inspection_shader_cache: Dictionary = {} # StringName -> Shader


func _init() -> void:
	custom_minimum_size = Vector2(0, 240)
	_build_ui()


func _ready() -> void:
	_populate_material_tree()
	var entries := MaterialCatalog.get_entries()
	if not entries.is_empty():
		_select_material(StringName(entries[0]["id"]))


func set_debugger_plugin(dbg: EditorDebuggerPlugin) -> void:
	_debugger = dbg


func _build_ui() -> void:
	var split := HSplitContainer.new()
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	split.split_offset = 240
	add_child(split)

	# ─── Left: Material Browser ──────────────────────────────────────────────
	var left_box := VBoxContainer.new()
	left_box.custom_minimum_size = Vector2(210, 0)
	split.add_child(left_box)

	_material_search = LineEdit.new()
	_material_search.placeholder_text = "Filter materials..."
	_material_search.clear_button_enabled = true
	_material_search.text_changed.connect(func(_t: String) -> void: _populate_material_tree())
	left_box.add_child(_material_search)

	_material_tree = Tree.new()
	_material_tree.hide_root = true
	_material_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_material_tree.item_selected.connect(_on_tree_item_selected)
	left_box.add_child(_material_tree)

	# ─── Right: Material Instance Inspector ──────────────────────────────────
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right_box)

	var header := HBoxContainer.new()
	right_box.add_child(header)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_col)

	_title_label = Label.new()
	_title_label.text = "Select a material"
	title_col.add_child(_title_label)

	_shader_path_label = Label.new()
	_shader_path_label.modulate = Color(0.7, 0.7, 0.7)
	title_col.add_child(_shader_path_label)

	_save_btn = Button.new()
	_save_btn.text = "Save"
	_save_btn.pressed.connect(_on_save_pressed)
	header.add_child(_save_btn)

	_save_all_btn = Button.new()
	_save_all_btn.text = "Save All"
	_save_all_btn.pressed.connect(_on_save_all_pressed)
	header.add_child(_save_all_btn)

	_reload_btn = Button.new()
	_reload_btn.text = "Reload"
	_reload_btn.pressed.connect(_on_reload_pressed)
	header.add_child(_reload_btn)

	_reset_all_btn = Button.new()
	_reset_all_btn.text = "Reset All"
	_reset_all_btn.pressed.connect(_on_reset_all_pressed)
	header.add_child(_reset_all_btn)

	var filter_bar := HBoxContainer.new()
	right_box.add_child(filter_bar)

	_param_search = LineEdit.new()
	_param_search.placeholder_text = "Filter parameters..."
	_param_search.clear_button_enabled = true
	_param_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_param_search.text_changed.connect(func(_t: String) -> void: _rebuild_param_editor())
	filter_bar.add_child(_param_search)

	_modified_only_check = CheckBox.new()
	_modified_only_check.text = "Modified Only"
	_modified_only_check.toggled.connect(func(_on: bool) -> void: _rebuild_param_editor())
	filter_bar.add_child(_modified_only_check)

	var expand_btn := Button.new()
	expand_btn.text = "Expand All"
	expand_btn.pressed.connect(func() -> void:
		for k in _collapsed_groups.keys():
			_collapsed_groups[k] = false
		_rebuild_param_editor()
	)
	filter_bar.add_child(expand_btn)

	var collapse_btn := Button.new()
	collapse_btn.text = "Collapse All"
	collapse_btn.pressed.connect(func() -> void:
		for k in _collapsed_groups.keys():
			_collapsed_groups[k] = true
		_rebuild_param_editor()
	)
	filter_bar.add_child(collapse_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_box.add_child(scroll)

	_params_vbox = VBoxContainer.new()
	_params_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_params_vbox)


func _populate_material_tree() -> void:
	_material_tree.clear()
	_tree_items.clear()
	var root := _material_tree.create_item()
	var query := _material_search.text.strip_edges().to_lower() if _material_search != null else ""

	var category_items: Dictionary = {}
	for entry in MaterialCatalog.get_entries():
		if entry.get("studio_visible", true) == false:
			continue
		var mat_id := StringName(entry["id"])
		var label := String(entry["label"])
		var cat := String(entry["category"])
		if not query.is_empty():
			if not label.to_lower().contains(query) and not cat.to_lower().contains(query):
				continue
		if not category_items.has(cat):
			var cat_item := _material_tree.create_item(root)
			cat_item.set_text(0, cat)
			cat_item.set_selectable(0, false)
			category_items[cat] = cat_item
		var item := _material_tree.create_item(category_items[cat])
		var dirty_mark := " *" if _dirty_ids.get(mat_id, false) else ""
		item.set_text(0, label + dirty_mark)
		item.set_metadata(0, mat_id)
		_tree_items[mat_id] = item
		if mat_id == _selected_id:
			item.select(0)


func _on_tree_item_selected() -> void:
	var item := _material_tree.get_selected()
	if item == null:
		return
	var meta = item.get_metadata(0)
	if meta is StringName:
		_select_material(meta)


func _get_or_load_material(mat_id: StringName) -> ShaderMaterial:
	if _loaded_materials.has(mat_id):
		var cached := _loaded_materials[mat_id] as ShaderMaterial
		if cached != null:
			return cached
	var entry := MaterialCatalog.find_entry(mat_id)
	var path := String(entry.get("material_path", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var mat := ResourceLoader.load(path, "ShaderMaterial", ResourceLoader.CACHE_MODE_REUSE) as ShaderMaterial
	if mat != null:
		_loaded_materials[mat_id] = mat
		_capture_material_baseline(mat_id, mat)
	return mat


func _capture_material_baseline(mat_id: StringName, mat: ShaderMaterial) -> void:
	var baseline: Dictionary = {}
	if mat != null and mat.shader != null:
		var shader := _get_inspection_shader(mat_id, mat.shader)
		for info in shader.get_shader_uniform_list():
			var name := StringName(info.get("name", ""))
			if MaterialCatalog.is_authoring_uniform(mat_id, name, int(info.get("type", TYPE_NIL))):
				baseline[name] = mat.get_shader_parameter(name)
	_baseline_values[mat_id] = baseline


func _select_material(mat_id: StringName) -> void:
	_selected_id = mat_id
	var entry := MaterialCatalog.find_entry(mat_id)
	var dirty_mark := " *" if _dirty_ids.get(mat_id, false) else ""
	_title_label.text = String(entry.get("label", String(mat_id))) + dirty_mark
	_title_label.tooltip_text = String(entry.get("description", ""))
	_shader_path_label.text = "%s  (%s)" % [
		String(entry.get("material_path", "")),
		String(entry.get("shader_path", ""))
	]
	_update_header_buttons()
	_rebuild_param_editor()


func _update_header_buttons() -> void:
	var has_sel := _selected_id != &""
	var is_dirty := bool(_dirty_ids.get(_selected_id, false))
	_save_btn.disabled = not (has_sel and is_dirty)
	_save_all_btn.disabled = _dirty_ids.is_empty()
	_reload_btn.disabled = not has_sel
	_reset_all_btn.disabled = not has_sel


func _rebuild_param_editor() -> void:
	for child in _params_vbox.get_children():
		_params_vbox.remove_child(child)
		child.queue_free()
	if _selected_id == &"":
		return
	var mat := _get_or_load_material(_selected_id)
	if mat == null or mat.shader == null:
		var lbl := Label.new()
		lbl.text = "Failed to load ShaderMaterial or Shader."
		_params_vbox.add_child(lbl)
		return

	var query := _param_search.text.strip_edges().to_lower()
	var modified_only := _modified_only_check.button_pressed
	var group_containers: Dictionary = {}

	if not query.is_empty():
		var ordered_entries: Array[Dictionary] = []
		var selected_entry := MaterialCatalog.find_entry(_selected_id)
		if not selected_entry.is_empty():
			ordered_entries.append(selected_entry)
		for entry in MaterialCatalog.get_entries():
			var eid := StringName(entry["id"])
			if entry.get("studio_visible", true) == false:
				continue
			if eid != _selected_id:
				ordered_entries.append(entry)
		for entry in ordered_entries:
			var eid := StringName(entry["id"])
			var emat := _get_or_load_material(eid)
			if emat == null or emat.shader == null:
				continue
			var prefix := "" if eid == _selected_id else "[%s] " % String(entry["label"])
			_populate_material_params(eid, emat, query, modified_only, group_containers, prefix, true)
		return

	_populate_material_params(_selected_id, mat, query, modified_only, group_containers, "", false)


func _populate_material_params(
		mat_id: StringName,
		mat: ShaderMaterial,
		query: String,
		modified_only: bool,
		group_containers: Dictionary,
		group_prefix: String,
		force_expand: bool) -> void:
	var shader := _get_inspection_shader(mat_id, mat.shader)
	var current_group := "General"
	var uniform_list := shader.get_shader_uniform_list(true)

	for info in uniform_list:
		var usage := int(info.get("usage", 0))
		var uname_str := String(info.get("name", ""))
		if (usage & PROPERTY_USAGE_GROUP) != 0:
			current_group = uname_str if not uname_str.is_empty() else "General"
			continue
		if uname_str.is_empty():
			continue
		var uname := StringName(uname_str)
		var utype := int(info.get("type", TYPE_NIL))
		if not MaterialCatalog.is_authoring_uniform(mat_id, uname, utype):
			continue
		var effective_group := current_group
		if effective_group == "General":
			effective_group = _infer_group_name(uname_str)
		var display_group := group_prefix + effective_group
		var zh_desc := ParamZhDocs.get_desc(uname, mat_id)
		if not query.is_empty() and not uname_str.to_lower().contains(query) and not zh_desc.to_lower().contains(query) \
				and not ParamZhDocs.get_label(uname, mat_id).to_lower().contains(query) \
				and not display_group.to_lower().contains(query):
			continue

		var baseline: Dictionary = _baseline_values.get(mat_id, {})
		var baseline_val: Variant = baseline.get(uname)
		var cur_val = mat.get_shader_parameter(uname)
		var is_modified := not _values_equal(cur_val, baseline_val)
		if cur_val == null:
			cur_val = RenderingServer.shader_get_parameter_default(shader.get_rid(), uname)
			if cur_val == null:
				cur_val = _fallback_default_for_type(utype)
		if modified_only and not is_modified:
			continue

		if not group_containers.has(display_group):
			if not force_expand and not _collapsed_groups.has(display_group) and group_containers.size() >= 1:
				_collapsed_groups[display_group] = true
			group_containers[display_group] = _create_group_section(display_group, force_expand)
		var container := group_containers[display_group] as VBoxContainer
		container.add_child(_create_param_row(mat_id, mat, uname, utype, info, cur_val, baseline_val, is_modified))


func _create_group_section(group_name: String, force_expand: bool = false) -> VBoxContainer:
	var outer := VBoxContainer.new()
	_params_vbox.add_child(outer)

	var is_collapsed := false if force_expand else bool(_collapsed_groups.get(group_name, false))
	var toggle := Button.new()
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.text = ("%s %s" % ["▸" if is_collapsed else "▾", group_name])
	outer.add_child(toggle)

	var body := VBoxContainer.new()
	body.visible = not is_collapsed
	outer.add_child(body)

	toggle.pressed.connect(func() -> void:
		var next_collapsed := body.visible
		body.visible = not next_collapsed
		_collapsed_groups[group_name] = next_collapsed
		toggle.text = ("%s %s" % ["▸" if next_collapsed else "▾", group_name])
	)
	return body


func _create_param_row(
		mat_id: StringName,
		mat: ShaderMaterial,
		uname: StringName,
		utype: int,
		info: Dictionary,
		cur_val: Variant,
		default_val: Variant,
		is_modified: bool) -> VBoxContainer:
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 2)

	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 24)
	card.add_child(row)

	var zh_desc := ParamZhDocs.get_desc(uname, mat_id)
	var label := Label.new()
	label.text = ParamZhDocs.get_label(uname, mat_id)
	label.custom_minimum_size = Vector2(220, 0)
	label.clip_text = true
	label.tooltip_text = "%s\n%s\n范围：%s" % [
		String(uname), zh_desc, String(info.get("hint_string", ""))
	] if not zh_desc.is_empty() else String(uname)
	if is_modified:
		label.modulate = Color(0.55, 0.85, 1.0)
	row.add_child(label)

	var editor_ctrl := _build_value_editor(mat_id, mat, uname, utype, info, cur_val)
	editor_ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(editor_ctrl)

	var reset_btn := Button.new()
	reset_btn.text = "↺"
	reset_btn.tooltip_text = "恢复已保存的材质值"
	reset_btn.disabled = not is_modified
	reset_btn.pressed.connect(func() -> void:
		_apply_param_edit(mat, uname, default_val, mat_id)
		_rebuild_param_editor()
	)
	row.add_child(reset_btn)

	if not zh_desc.is_empty():
		var desc_lbl := Label.new()
		desc_lbl.text = zh_desc
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.modulate = Color(0.66, 0.70, 0.76)
		desc_lbl.add_theme_font_size_override("font_size", 11)
		card.add_child(desc_lbl)

	return card


func _build_value_editor(
		mat_id: StringName,
		mat: ShaderMaterial,
		uname: StringName,
		utype: int,
		info: Dictionary,
		cur_val: Variant) -> Control:
	var hint := int(info.get("hint", PROPERTY_HINT_NONE))
	var hint_str := String(info.get("hint_string", ""))

	match utype:
		TYPE_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = bool(cur_val)
			cb.toggled.connect(func(v: bool) -> void: _apply_param_edit(mat, uname, v, mat_id))
			return cb
		TYPE_INT:
			var sb := SpinBox.new()
			sb.step = 1.0
			sb.rounded = true
			_apply_range_hint(sb, hint, hint_str, -10000.0, 10000.0, 1.0)
			sb.value = float(cur_val if cur_val != null else 0)
			sb.value_changed.connect(func(v: float) -> void: _apply_param_edit(mat, uname, int(round(v)), mat_id))
			return sb
		TYPE_FLOAT:
			if hint == PROPERTY_HINT_RANGE and not hint_str.is_empty():
				return _build_float_slider_row(mat_id, mat, uname, hint_str, float(cur_val if cur_val != null else 0.0))
			var sb := SpinBox.new()
			sb.step = 0.01
			sb.allow_greater = true
			sb.allow_lesser = true
			sb.min_value = -10000.0
			sb.max_value = 10000.0
			sb.value = float(cur_val if cur_val != null else 0.0)
			sb.value_changed.connect(func(v: float) -> void: _apply_param_edit(mat, uname, v, mat_id))
			return sb
		TYPE_COLOR:
			var cp := ColorPickerButton.new()
			cp.color = cur_val if cur_val is Color else Color.WHITE
			cp.color_changed.connect(func(c: Color) -> void: _apply_param_edit(mat, uname, c, mat_id))
			return cp
		TYPE_VECTOR2:
			return _build_vec_editor(mat_id, mat, uname, 2, cur_val)
		TYPE_VECTOR3:
			return _build_vec_editor(mat_id, mat, uname, 3, cur_val)
		TYPE_VECTOR4:
			return _build_vec_editor(mat_id, mat, uname, 4, cur_val)
		_:
			var lbl := Label.new()
			lbl.text = str(cur_val)
			return lbl


func _build_float_slider_row(mat_id: StringName, mat: ShaderMaterial, uname: StringName, hint_str: String, initial: float) -> HBoxContainer:
	var box := HBoxContainer.new()
	var parts := hint_str.split(",")
	var rmin := float(parts[0]) if parts.size() >= 1 else 0.0
	var rmax := float(parts[1]) if parts.size() >= 2 else 1.0
	var rstep := float(parts[2]) if parts.size() >= 3 and parts[2].is_valid_float() else 0.01
	var allow_greater := hint_str.contains("or_greater")
	var allow_lesser := hint_str.contains("or_less")

	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.min_value = rmin
	slider.max_value = rmax
	slider.step = rstep
	slider.allow_greater = allow_greater
	slider.allow_lesser = allow_lesser
	slider.value = initial
	box.add_child(slider)

	var spin := SpinBox.new()
	spin.custom_minimum_size = Vector2(76, 0)
	spin.min_value = rmin
	spin.max_value = rmax
	spin.step = rstep
	spin.allow_greater = allow_greater
	spin.allow_lesser = allow_lesser
	spin.value = initial
	box.add_child(spin)

	var syncing := [false]
	slider.value_changed.connect(func(v: float) -> void:
		if syncing[0]:
			return
		syncing[0] = true
		spin.value = v
		syncing[0] = false
		_apply_param_edit(mat, uname, v, mat_id)
	)
	spin.value_changed.connect(func(v: float) -> void:
		if syncing[0]:
			return
		syncing[0] = true
		slider.value = v
		syncing[0] = false
		_apply_param_edit(mat, uname, v, mat_id)
	)
	return box


func _build_vec_editor(mat_id: StringName, mat: ShaderMaterial, uname: StringName, dims: int, cur_val: Variant) -> HBoxContainer:
	var box := HBoxContainer.new()
	var vals := [0.0, 0.0, 0.0, 0.0]
	if cur_val is Vector2:
		vals = [cur_val.x, cur_val.y, 0.0, 0.0]
	elif cur_val is Vector3:
		vals = [cur_val.x, cur_val.y, cur_val.z, 0.0]
	elif cur_val is Vector4:
		vals = [cur_val.x, cur_val.y, cur_val.z, cur_val.w]

	var spins: Array[SpinBox] = []
	for i in range(dims):
		var sb := SpinBox.new()
		sb.step = 0.01
		sb.allow_greater = true
		sb.allow_lesser = true
		sb.min_value = -10000.0
		sb.max_value = 10000.0
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.value = vals[i]
		box.add_child(sb)
		spins.append(sb)

	for i in range(dims):
		spins[i].value_changed.connect(func(_v: float) -> void:
			var next_val: Variant
			if dims == 2:
				next_val = Vector2(spins[0].value, spins[1].value)
			elif dims == 3:
				next_val = Vector3(spins[0].value, spins[1].value, spins[2].value)
			else:
				next_val = Vector4(spins[0].value, spins[1].value, spins[2].value, spins[3].value)
			_apply_param_edit(mat, uname, next_val, mat_id)
		)
	return box


func _apply_range_hint(sb: SpinBox, hint: int, hint_str: String, def_min: float, def_max: float, def_step: float) -> void:
	sb.min_value = def_min
	sb.max_value = def_max
	sb.step = def_step
	if hint == PROPERTY_HINT_RANGE and not hint_str.is_empty():
		var parts := hint_str.split(",")
		if parts.size() >= 2:
			sb.min_value = float(parts[0])
			sb.max_value = float(parts[1])
		if parts.size() >= 3 and parts[2].is_valid_float():
			sb.step = float(parts[2])
	sb.allow_greater = true
	sb.allow_lesser = true


func _apply_param_edit(mat: ShaderMaterial, uname: StringName, value: Variant, mat_id: StringName = _selected_id) -> void:
	if not MaterialSyncHub.push_param(mat_id, uname, value):
		return
	mat.set_shader_parameter(uname, value)
	if _debugger != null and _debugger.has_method("push_param_to_running_game"):
		_debugger.push_param_to_running_game(mat_id, uname, value)
	var baseline: Dictionary = _baseline_values.get(mat_id, {})
	var dirty := false
	for parameter in baseline:
		if not _values_equal(mat.get_shader_parameter(parameter), baseline[parameter]):
			dirty = true
			break
	_mark_dirty(mat_id, dirty)


func _mark_dirty(mat_id: StringName, dirty: bool) -> void:
	if dirty:
		_dirty_ids[mat_id] = true
	else:
		_dirty_ids.erase(mat_id)
	var item := _tree_items.get(mat_id) as TreeItem
	var entry := MaterialCatalog.find_entry(mat_id)
	var label := String(entry.get("label", String(mat_id)))
	var suffix := " *" if dirty else ""
	if item != null:
		item.set_text(0, label + suffix)
	if mat_id == _selected_id:
		_title_label.text = label + suffix
	_update_header_buttons()


func _on_save_pressed() -> void:
	if _selected_id != &"":
		_save_material(_selected_id)


func _on_save_all_pressed() -> void:
	for mat_id in _dirty_ids.keys().duplicate():
		_save_material(StringName(mat_id))


func _save_material(mat_id: StringName) -> void:
	var mat := _get_or_load_material(mat_id)
	var entry := MaterialCatalog.find_entry(mat_id)
	var path := String(entry.get("material_path", ""))
	if mat == null or path.is_empty():
		return
	var err := MaterialSyncHub.save_authoring_material(mat_id, mat, path)
	if err == OK:
		var baseline: Dictionary = _baseline_values.get(mat_id, {})
		for parameter in baseline:
			baseline[parameter] = mat.get_shader_parameter(parameter)
		_baseline_values[mat_id] = baseline
		_mark_dirty(mat_id, false)
		_rebuild_param_editor()
	else:
		push_warning("MaterialStudio: failed to save %s (err=%d)" % [path, err])


func _on_reload_pressed() -> void:
	if _selected_id == &"":
		return
	var entry := MaterialCatalog.find_entry(_selected_id)
	var path := String(entry.get("material_path", ""))
	if path.is_empty():
		return
	var reloaded := ResourceLoader.load(path, "ShaderMaterial", ResourceLoader.CACHE_MODE_REPLACE) as ShaderMaterial
	if reloaded != null:
		_loaded_materials[_selected_id] = reloaded
		_capture_material_baseline(_selected_id, reloaded)
		MaterialSyncHub.sync_material_to_runtime(_selected_id, reloaded)
		if _debugger != null and reloaded.shader != null:
			for info in _get_inspection_shader(_selected_id, reloaded.shader).get_shader_uniform_list():
				var name := StringName(info.name)
				if MaterialCatalog.is_authoring_uniform(_selected_id, name, int(info.type)):
					_debugger.push_param_to_running_game(_selected_id, name, reloaded.get_shader_parameter(name))
		_mark_dirty(_selected_id, false)
		_rebuild_param_editor()


func _on_reset_all_pressed() -> void:
	if _selected_id == &"":
		return
	var mat := _get_or_load_material(_selected_id)
	if mat == null or mat.shader == null:
		return
	var baseline: Dictionary = _baseline_values.get(_selected_id, {})
	for parameter in baseline:
		if not _values_equal(mat.get_shader_parameter(parameter), baseline[parameter]):
			_apply_param_edit(mat, parameter, baseline[parameter])
	_rebuild_param_editor()


static func _values_equal(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		if (a is int or a is float) and (b is int or b is float):
			return is_equal_approx(float(a), float(b))
		return false
	if a is float and b is float:
		return is_equal_approx(a, b)
	if a is Color and b is Color:
		return a.is_equal_approx(b)
	if a is Vector2 and b is Vector2:
		return a.is_equal_approx(b)
	if a is Vector3 and b is Vector3:
		return a.is_equal_approx(b)
	if a is Vector4 and b is Vector4:
		return a.is_equal_approx(b)
	return a == b


func _get_inspection_shader(mat_id: StringName, base_shader: Shader) -> Shader:
	if base_shader == null:
		return base_shader
	var prefix := ""
	if mat_id == &"weather_overlay":
		prefix = "#define PK_WEATHER_HIGH\n#define PK_VALLEY_FOG\n"
	elif mat_id == &"world_map" or mat_id == &"world_water":
		prefix = "#define PK_CLOUD_SHADOW_DIRECT\n"
	elif mat_id == &"cloud_shadow_composite":
		# The composite shader declares the shared authoring controls itself.
		# Do not append duplicate uniforms here, otherwise the inspector shader
		# fails to compile and the edited values cannot be pushed to runtime.
		return base_shader
	elif mat_id == &"fog_of_war":
		prefix = "#define PK_CELL_FIELD\n#define PK_FOG_VOLUMETRIC\n"
	elif mat_id == &"world_gi_gather":
		prefix = "#define PK_PTT_SECOND_BOUNCE\n"
	if prefix.is_empty():
		return base_shader
	if _inspection_shader_cache.has(mat_id):
		var cached := _inspection_shader_cache[mat_id] as Shader
		if cached != null:
			return cached
	var expanded := Shader.new()
	expanded.code = prefix + base_shader.code
	if expanded.get_shader_uniform_list(true).is_empty():
		return base_shader
	_inspection_shader_cache[mat_id] = expanded
	return expanded


static func _infer_group_name(uname: String) -> String:
	if uname.begins_with("terrain_horizon_") or uname.begins_with("gi_"):
		return "Terrain Horizon & GI"
	if uname.begins_with("water_") or uname.begins_with("ocean_") or uname.begins_with("deep_ocean_") \
			or uname.begins_with("caustics_") or uname.begins_with("shallow_") \
			or uname.begins_with("lake_") or uname.begins_with("estuary_"):
		return "Water & Ocean"
	if uname.begins_with("terrain_") or uname.begins_with("slope_") or uname.begins_with("hillshade_") \
			or uname.begins_with("shore_") or uname.begins_with("coast_"):
		return "Terrain Surface & Slope"
	if uname.begins_with("color_") or uname.begins_with("biome_") or uname.begins_with("land_") \
			or uname.begins_with("tonemap_"):
		return "Colors & Biome"
	if uname.begins_with("river_") or uname.begins_with("contour_") or uname.begins_with("parchment_") \
			or uname.begins_with("paper_"):
		return "Rivers, Contours & Paper"
	if uname.begins_with("vol_lit_"):
		return "Volumetric Lighting"
	if uname.begins_with("vol_"):
		return "Volumetric Cloud"
	if uname.begins_with("cloud_"):
		return "Cloud Shadow"
	if uname.begins_with("fog_") or uname.begins_with("unexplored_"):
		return "Fog"
	if uname.begins_with("season_") or uname.begins_with("vegetation_") or uname.begins_with("dynamic_snow_") \
			or uname.begins_with("ecology_") or uname.begins_with("foliage_") or uname.begins_with("temperature_") \
			or uname.begins_with("moisture_") or uname.begins_with("vitality_") or uname.begins_with("snowline_") \
			or uname.begins_with("cover_") or uname.begins_with("insolation_") or uname.begins_with("true_insolation_") \
			or uname.begins_with("extreme_weather_") or uname == "sea_level" or uname.begins_with("climate_"):
		return "Climate & Ecology"
	return "General"


static func _fallback_default_for_type(utype: int) -> Variant:
	match utype:
		TYPE_BOOL:
			return false
		TYPE_INT:
			return 0
		TYPE_FLOAT:
			return 0.0
		TYPE_COLOR:
			return Color.WHITE
		TYPE_VECTOR2:
			return Vector2.ZERO
		TYPE_VECTOR3:
			return Vector3.ZERO
		TYPE_VECTOR4:
			return Vector4.ZERO
		_:
			return null
