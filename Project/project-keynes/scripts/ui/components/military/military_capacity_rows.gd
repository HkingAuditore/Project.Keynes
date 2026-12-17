extends GridContainer

## One reusable row per published measurement. Zero capacity has no filled bar.
var _tracks: Array[Control] = []
var _labels: Array[Label] = []
var _numbers: Array[Label] = []
var _notes: Array[Label] = []


func _init() -> void:
	columns = 4
	add_theme_constant_override("h_separation", 8)
	add_theme_constant_override("v_separation", 6)


func display(rows: Array) -> void:
	while _tracks.size() < rows.size():
		var title := UIControlParts.label()
		title.custom_minimum_size.x = 58
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_labels.append(title)
		add_child(title)
		var track := UIControlParts.control()
		track.custom_minimum_size = Vector2(48, 22)
		track.size_flags_horizontal = SIZE_EXPAND_FILL
		track.draw.connect(_paint.bind(track, _tracks.size()))
		_tracks.append(track)
		add_child(track)
		var number := UIControlParts.label()
		number.custom_minimum_size.x = 84
		number.size_flags_horizontal = SIZE_EXPAND_FILL
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		number.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_numbers.append(number)
		add_child(number)
		var note := UIControlParts.label()
		note.theme_type_variation = &"PKDossierCaption"
		note.custom_minimum_size.x = 96
		note.size_flags_horizontal = SIZE_EXPAND_FILL
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_notes.append(note)
		add_child(note)
	visible = not rows.is_empty()
	for i in _tracks.size():
		for child in [_labels[i], _tracks[i], _numbers[i], _notes[i]]:
			child.visible = i < rows.size()
		if i >= rows.size():
			continue
		var row: Array = rows[i]
		_labels[i].text = row[0]
		_numbers[i].text = String(row[5]) if row.size() > 5 and not String(row[5]).is_empty() \
			else "%d / %d" % [row[1], row[2]]
		_notes[i].text = row[3]
		if row.size() > 6 and row[6] is Color:
			_notes[i].add_theme_color_override("font_color", row[6])
		else:
			_notes[i].remove_theme_color_override("font_color")
		var fraction := clampf(float(row[1]) / float(row[2]), 0.0, 1.0) if float(row[2]) > 0.0 else 0.0
		var track := _tracks[i]
		if track.get_meta("fraction", -1.0) != fraction or track.get_meta("ink", Color.WHITE) != row[4]:
			track.set_meta("fraction", fraction)
			track.set_meta("ink", row[4])
			track.queue_redraw()


func _paint(track: Control, index: int) -> void:
	var h := 9.0
	var y := floorf((track.size.y - h) * 0.5)
	var full := Rect2(Vector2(0.0, y), Vector2(track.size.x, h))
	MilitaryPaperStyle.paper_bar(track, full, UITokens.DOSSIER_TRACK, index, 4.0)
	var frac := float(track.get_meta("fraction", 0.0))
	var ink: Color = track.get_meta("ink", UITokens.DOSSIER_VERDIGRIS)
	if frac > 0.001:
		MilitaryPaperStyle.paper_bar(track, Rect2(full.position, Vector2(track.size.x * frac, h)),
			ink, index + 11, 4.0)
	for i in range(1, 4):
		var tx := track.size.x * (float(i) / 4.0)
		track.draw_line(Vector2(tx, y + 1.0), Vector2(tx, y + h - 1.0),
			Color(UITokens.DOSSIER_PAPER, 0.55), 1.0)
