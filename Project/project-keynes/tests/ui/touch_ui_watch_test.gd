extends SceneTree

const TouchUI := preload("res://scripts/ui/touch_ui.gd")

class ScalingProbe extends Node:
	var touch := false
	var reads := 0

	func is_touch_profile() -> bool:
		reads += 1
		return touch

	func dp_per_unit() -> float:
		return 0.5

class EnteringRow extends Control:
	var early := Button.new()
	var late := Button.new()

	func _enter_tree() -> void:
		add_child(early)

	func _ready() -> void:
		add_child(late)

var _failures := PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _run() -> void:
	var settings := root.get_node("GameSettings")
	var original = settings.get("_ui_scaling")
	var probe := ScalingProbe.new()
	settings.set("_ui_scaling", probe)
	var panel := Control.new()
	root.add_child(panel)
	var scroll := ScrollContainer.new()
	panel.add_child(scroll)
	var rows := VBoxContainer.new()
	scroll.add_child(rows)
	for i in 64:
		rows.add_child(Button.new())
	var first := rows.get_child(0) as Button
	TouchUI.watch(panel)
	_expect(first.mouse_filter == Control.MOUSE_FILTER_STOP and not panel.has_meta(TouchUI.META_WATCH),
		"desktop controls and listeners")
	probe.touch = true
	probe.reads = 0
	TouchUI.watch(panel)
	var initial_reads := probe.reads
	_expect(initial_reads <= 4, "static buttons repeated the same profile lookup")
	_expect(first.mouse_filter == Control.MOUSE_FILTER_PASS, "initial button drag passthrough")
	var bar := scroll.get_v_scroll_bar()
	var style := bar.get_theme_stylebox("scroll")
	TouchUI.watch(scroll, {"scrollbar_dp": 16.0})
	_expect(bar.custom_minimum_size.x == 32.0 and bar.get_theme_stylebox("scroll") == style,
		"nested watch should widen the bar without replacing an existing empty style")
	var branch := Control.new()
	var leaf := branch
	for i in 12:
		var next := Control.new()
		leaf.add_child(next)
		leaf = next
	var heading := Label.new()
	heading.theme_type_variation = &"PKDossierHeading"
	leaf.add_child(heading)
	probe.reads = 0
	rows.add_child(branch)
	var dynamic_reads := probe.reads
	_expect(dynamic_reads <= 14, "dynamic descendants were processed repeatedly")
	_expect(heading.has_theme_font_override("font"), "dynamic heading style")
	var option := OptionButton.new()
	leaf.add_child(option)
	_expect(option.get_popup().get_theme_constant("v_separation") >= 66,
		"dynamic dropdown height")
	_expect(option.mouse_filter == Control.MOUSE_FILTER_PASS, "dynamic button drag passthrough")
	var row := EnteringRow.new()
	rows.add_child(row)
	_expect(row.early.mouse_filter == Control.MOUSE_FILTER_PASS and row.late.mouse_filter == Control.MOUSE_FILTER_PASS,
		"children created from both _enter_tree and _ready")
	var clone := branch.duplicate()
	rows.add_child(clone)
	var button := Button.new()
	clone.add_child(button)
	_expect(button.mouse_filter == Control.MOUSE_FILTER_PASS, "listener on a duplicated row")
	var nested := ScrollContainer.new()
	nested.mouse_filter = Control.MOUSE_FILTER_STOP
	var nested_button := Button.new()
	nested.add_child(nested_button)
	rows.add_child(nested)
	_expect(nested.mouse_filter == Control.MOUSE_FILTER_STOP and nested_button.mouse_filter == Control.MOUSE_FILTER_PASS,
		"nested scrolling boundary")
	var internal := Control.new()
	var popup_button := Button.new()
	internal.add_child(popup_button)
	rows.add_child(internal, false, Node.INTERNAL_MODE_BACK)
	_expect(popup_button.mouse_filter == Control.MOUSE_FILTER_STOP, "engine-owned scroll content")
	rows.remove_child(branch)
	option.mouse_filter = Control.MOUSE_FILTER_STOP
	var late := Button.new()
	leaf.add_child(late)
	rows.add_child(branch)
	_expect(option.mouse_filter == Control.MOUSE_FILTER_PASS and late.mouse_filter == Control.MOUSE_FILTER_PASS,
		"restored subtree with a new button")
	var skipped := Label.new()
	skipped.name = "Skipped"
	skipped.theme_type_variation = &"PKDossierHeading"
	var extra := Control.new()
	extra.add_child(skipped)
	TouchUI.watch(extra, {"skip_names": ["Skipped"]})
	_expect(not skipped.has_theme_font_override("font"), "skip_names on initial tree")
	var inner := ScrollContainer.new()
	extra.add_child(inner)
	var wrapper := Control.new()
	TouchUI.watch(wrapper, {"scrollbar_dp": 24.0})
	panel.add_child(wrapper)
	wrapper.add_child(extra)
	_expect(skipped.has_theme_font_override("font") and inner.get_v_scroll_bar().custom_minimum_size.x == 48.0,
		"new enclosing watch must cover a previously skipped subtree")
	panel.free()
	settings.set("_ui_scaling", original)
	probe.free()
	for failure in _failures:
		push_error(failure)
	print("[touch-watch] profile reads static=%d dynamic=%d failures=%d" % [
		initial_reads, dynamic_reads, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
