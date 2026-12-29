extends SceneTree

## Portrait-mode width & clipping regression test for MilitaryWorkspace.
## Exercises every chapter and interactive sub-view (corps sheet, corps editor
## create/edit, war overview tabs, front card + details, open-front panel,
## peace neighbors, readiness + barracks + rules) across portrait viewports.

const PLAYER_THEME := preload("res://assets/themes/player_session_theme.tres")
const CountryPanelScene := preload("res://scenes/ui/country_panel.tscn")
const MilitaryFixture := preload("res://tests/military/military_ui_fixture.gd")

var _checks := 0
var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
		return
	var msg := "%s%s" % [label, (" (%s)" % detail if not detail.is_empty() else "")]
	_failures.append(msg)
	push_error("  [FAIL] %s" % msg)


func _mount_host(sz: Vector2) -> Control:
	root.size = Vector2i(int(sz.x), int(sz.y))
	var host := Control.new()
	host.name = "UIRoot"
	host.theme = PLAYER_THEME
	host.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	host.position = Vector2.ZERO
	host.size = sz
	root.add_child(host)
	return host


func _settle(frames: int = 3) -> void:
	for _i in range(frames):
		await process_frame


## Recursively finds visible interactive/text descendants overflowing `limit_x`
## (skipping horizontal ScrollContainers whose children intentionally scroll).
func _find_overflows(node: Node, limit_x: float, skip_hscroll := false) -> Array[String]:
	var bad: Array[String] = []
	if node is Control:
		var ctrl := node as Control
		if not ctrl.is_visible_in_tree():
			return bad
		if ctrl is ScrollContainer and (ctrl as ScrollContainer).horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			return bad
		if not skip_hscroll:
			var r := ctrl.get_global_rect()
			if r.size.x > 0.5 and r.end.x > limit_x + 2.0:
				var is_leaf := ctrl is Button or ctrl is Label or ctrl is LineEdit or ctrl is OptionButton
				if is_leaf:
					bad.append("%s(%s) x=[%.0f..%.0f] > %.0f" % [
						ctrl.get_class(), ctrl.name, r.position.x, r.end.x, limit_x])
	for child in node.get_children():
		bad.append_array(_find_overflows(child, limit_x, skip_hscroll))
	return bad


func _check_view(label: String, page: Control, dialog: Control, vp_w: float) -> void:
	var dlg_r := dialog.get_global_rect()
	var limit_x := minf(vp_w, dlg_r.end.x)
	var min_w := page.get_combined_minimum_size().x
	var avail_w: float = (page.get_parent() as Control).size.x
	var overflows := _find_overflows(page, limit_x)
	var ok := dlg_r.end.x <= vp_w + 2.0 and min_w <= avail_w + 2.0 and overflows.is_empty()
	var detail := ""
	if not ok:
		detail = "dlg_end=%.1f/%.1f min_w=%.1f/%.1f overflows=%s" % [
			dlg_r.end.x, vp_w, min_w, avail_w, ", ".join(overflows.slice(0, 4))]
	_expect(label, ok, detail)


func _run() -> void:
	for vp in [Vector2(540, 960), Vector2(720, 1600), Vector2(800, 1600)]:
		await _test_portrait(vp)
	await _test_desktop_landscape()
	print("military_portrait_overflow_test: %d checks, %d failures" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _test_portrait(vp: Vector2) -> void:
	var tag := "%dx%d" % [int(vp.x), int(vp.y)]
	var host := _mount_host(vp)
	var panel := CountryPanelScene.instantiate() as CountryPanel
	host.add_child(panel)
	panel.visible = true
	var session := MilitaryFixture.Session.new()
	panel.show_section("military", MilitaryFixture.model(session, true))
	await _settle(4)

	var dialog := panel.get_node("Center/Dialog") as Control
	var mil := panel.get_node("%MilitaryWorkspace")

	# 1. Situation: war overview (fronts tab, battles tab, events tab, archive tab)
	mil.select_chapter("situation")
	await _settle(3)
	_check_view("Situation overview/fronts(%s)" % tag, mil._situation, dialog, vp.x)
	mil._situation._overview_card._select(1)
	await _settle(2)
	_check_view("Situation overview/battles(%s)" % tag, mil._situation, dialog, vp.x)
	mil._situation._overview_card._select(2)
	await _settle(2)
	_check_view("Situation overview/events(%s)" % tag, mil._situation, dialog, vp.x)
	mil._situation._overview_card._select(3)
	await _settle(2)
	_check_view("Situation overview/archive(%s)" % tag, mil._situation, dialog, vp.x)

	# 2. Situation: front card + details
	mil._situation.select_front(7, 31, false)
	await _settle(3)
	_check_view("Situation front card(%s)" % tag, mil._situation, dialog, vp.x)
	mil._situation.select_front(7, 31, true)
	await _settle(3)
	_check_view("Situation front details(%s)" % tag, mil._situation, dialog, vp.x)

	# 3. Situation: open new front
	mil._situation.begin_opening(102)
	await _settle(3)
	_check_view("Situation open front(%s)" % tag, mil._situation, dialog, vp.x)

	# 4. Corps: existing corps sheet
	mil.select_chapter("corps")
	await _settle(3)
	_check_view("Corps sheet(%s)" % tag, mil._corps_page, dialog, vp.x)

	# 5. Corps: create new corps editor (exact screenshot repro)
	mil._corps_page.edit(0)
	await _settle(3)
	_check_view("Corps editor create(%s)" % tag, mil._corps_page, dialog, vp.x)
	var ed = mil._corps_page._editor
	_expect("Corps editor(%s) capital & save buttons inside viewport" % tag,
		ed._capital.get_global_rect().end.x <= vp.x + 2.0
		and ed._save.get_global_rect().end.x <= vp.x + 2.0,
		"capital_end=%.1f save_end=%.1f vp=%.1f" % [
			ed._capital.get_global_rect().end.x, ed._save.get_global_rect().end.x, vp.x])

	# 6. Corps: edit existing corps + expand More
	mil._corps_page.edit(101)
	ed._more.button_pressed = true
	await _settle(3)
	_check_view("Corps editor edit+more(%s)" % tag, mil._corps_page, dialog, vp.x)
	mil._corps_page.close_editor()
	await _settle(2)

	# 7. Readiness: default, barracks, rules
	mil.select_chapter("readiness")
	await _settle(3)
	_check_view("Readiness default(%s)" % tag, mil._readiness, dialog, vp.x)
	mil._readiness._open("barracks")
	await _settle(3)
	_check_view("Readiness barracks(%s)" % tag, mil._readiness, dialog, vp.x)
	mil._readiness._open("rules")
	await _settle(3)
	_check_view("Readiness rules(%s)" % tag, mil._readiness, dialog, vp.x)

	# 8. Peace state (neighbors)
	panel.show_section("military", MilitaryFixture.model(session, false))
	mil.select_chapter("situation")
	await _settle(3)
	_check_view("Situation peace(%s)" % tag, mil._situation, dialog, vp.x)

	host.queue_free()
	await _settle(2)


func _test_desktop_landscape() -> void:
	var vp := Vector2(1280, 720)
	var host := _mount_host(vp)
	var panel := CountryPanelScene.instantiate() as CountryPanel
	host.add_child(panel)
	panel.visible = true
	panel.show_section("military", MilitaryFixture.model(MilitaryFixture.Session.new(), true))
	var mil := panel.get_node("%MilitaryWorkspace")
	mil.select_chapter("corps")
	mil._corps_page.edit(0)
	await _settle(4)
	_expect("Desktop 1280x720 corps page stays horizontal", not mil._corps_page.vertical)
	_expect("Desktop 1280x720 corps editor stays inside viewport",
		mil._corps_page._editor._save.get_global_rect().end.x <= vp.x + 2.0)
	host.queue_free()
	await _settle(2)
