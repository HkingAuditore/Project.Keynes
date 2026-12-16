extends HSlider

## Native keyboard, pointer and focus behaviour; pencil marks instead of a chrome rail.
var ink: Color
var index: int
var in_drag := false


func setup(unit: int) -> void:
	index = unit
	var inks := [UITokens.DOSSIER_OXBLOOD, UITokens.DOSSIER_VERDIGRIS, UITokens.DOSSIER_SLATE, UITokens.DOSSIER_UMBER]
	ink = inks[index % inks.size()]
	custom_minimum_size = Vector2(62, 28)
	size_flags_horizontal = SIZE_EXPAND_FILL
	scrollable = false
	tooltip_text = "拖动或用方向键调整百分比。其余兵种按原比例分配剩余人数。"
	for key in ["slider", "grabber_area", "grabber_area_highlight"]:
		add_theme_stylebox_override(key, StyleBoxEmpty.new())
	var blank := ImageTexture.create_from_image(Image.create_empty(18, 18, false, Image.FORMAT_RGBA8))
	for key in ["grabber", "grabber_highlight", "grabber_disabled"]:
		add_theme_icon_override(key, blank)
	drag_started.connect(func(): in_drag = true)
	drag_ended.connect(func(_changed):
		in_drag = false
		remove_meta("basis")
		remove_meta("parts"))


func _draw() -> void:
	var start := Vector2(9, floorf(size.y / 2))
	var span := Vector2(maxf(8.0, size.x - 18), 0)
	var tip := start + span * ratio
	var track := Rect2(Vector2(start.x, start.y - 3.5), Vector2(span.x, 7.0))
	MilitaryPaperStyle.paper_bar(self, track, UITokens.DOSSIER_TRACK, index, 3.5)
	for i in range(1, 4):
		var tick := start + span * (i / 4.0)
		draw_line(tick - Vector2(0, 5), tick + Vector2(0, 5), Color(UITokens.DOSSIER_RULE, 0.45), 1.0)
	if tip.x > start.x + 1.0:
		MilitaryPaperStyle.paper_bar(self, Rect2(track.position, Vector2(tip.x - start.x, 7.0)), ink, index + 11, 3.5)
	if editable:
		draw_circle(tip + Vector2(0, 1.5), 8.0, Color(0.2, 0.1, 0, 0.18), true, -1, true)
		draw_circle(tip, 7.5, Color("fff3d4"), true, -1, true)
		draw_arc(tip, 6.5, 0.0, TAU, 20, ink, 2.2, true)
		draw_circle(tip, 2.5, ink, true, -1, true)


## Largest-remainder integer allocation: deterministic, zero progressive float drift.
static func allocate_heads(remaining: int, weights: Dictionary, counts: Dictionary, parts: int) -> void:
	var order := []
	var assigned := 0
	for unit in weights:
		var product := remaining * int(weights[unit])
		@warning_ignore("integer_division")
		var heads := product / maxi(1, parts)
		counts[unit] = heads
		assigned += heads
		if product > 0:
			order.append([product % parts, unit])
	order.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	for i in (remaining - assigned):
		counts[order[i][1]] += 1


## Hold the other weights fixed throughout a drag, even across the 100% endpoint.
static func rebalance(picked: int, unit: int, weights: Dictionary, track) -> bool:
	var others := {}
	var parts := 0
	for key in weights:
		if key == unit: continue
		others[key] = int(weights[key])
		parts += others[key]
	if others.is_empty():
		weights[unit] = 1
		return false
	if track.has_meta("basis"):
		others = track.get_meta("basis")
		parts = track.get_meta("parts")
	elif track.in_drag:
		track.set_meta("basis", others)
		track.set_meta("parts", parts)
	if parts > 0:
		track.set_meta("last_nonzero_basis", others.duplicate())
		track.set_meta("last_nonzero_parts", parts)
	elif track.has_meta("last_nonzero_basis"):
		var saved: Dictionary = track.get_meta("last_nonzero_basis")
		var valid := true
		for key in saved:
			if not others.has(key):
				valid = false
				break
		if valid and int(track.get_meta("last_nonzero_parts", 0)) > 0:
			others = saved
			parts = int(track.get_meta("last_nonzero_parts", 0))
	if not parts:
		for key in others: others[key] = 1
		parts = others.size()
	var cumulative := 0
	var assigned := 0
	weights[unit] = picked
	for key in others:
		cumulative += int(others[key])
		var boundary := roundi((100 - picked) * cumulative / parts)
		weights[key] = boundary - assigned
		assigned = boundary
	return true
