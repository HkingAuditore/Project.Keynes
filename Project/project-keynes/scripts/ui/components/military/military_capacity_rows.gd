extends GridContainer

## One reusable row per published measurement. Zero capacity has no filled bar.
var _tracks: Array[Control] = []
var _labels: Array[Label] = []
var _numbers: Array[Label] = []
var _notes: Array[Label] = []


func _init() -> void:
	columns = 4
	add_theme_constant_override("h_separation", 14)


func display(rows: Array) -> void:
	while _tracks.size() < rows.size():
		var title := Label.new()
		title.custom_minimum_size.x = 80
		_labels.append(title)
		add_child(title)
		var track := Control.new()
		track.custom_minimum_size = Vector2(66, 24)
		track.size_flags_horizontal = SIZE_EXPAND_FILL
		track.draw.connect(_paint.bind(track, _tracks.size()))
		_tracks.append(track)
		add_child(track)
		var number := Label.new()
		number.custom_minimum_size.x = 120
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_numbers.append(number)
		add_child(number)
		var note := Label.new()
		note.theme_type_variation = &"PKDossierCaption"
		note.custom_minimum_size.x = 150
		note.size_flags_horizontal = SIZE_EXPAND_FILL
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_notes.append(note)
		add_child(note)
	visible = not rows.is_empty()
	for i in _tracks.size():
		for child in [_labels[i], _tracks[i], _numbers[i], _notes[i]]:
			child.visible = i < rows.size()
		if i >= rows.size(): continue
		var row: Array = rows[i]
		_labels[i].text = row[0]
		_numbers[i].text = "%d / %d" % [row[1], row[2]]
		_notes[i].text = row[3]
		var fraction := clampf(float(row[1]) / row[2], 0, 1) if row[2] > 0 else 0.0
		var track := _tracks[i]
		if track.get_meta("fraction", -1.0) != fraction or track.get_meta("ink", Color.WHITE) != row[4]:
			track.set_meta("fraction", fraction)
			track.set_meta("ink", row[4])
			track.queue_redraw()


func _paint(track: Control, index: int) -> void:
	var start := Vector2(0, floorf(track.size.y / 2))
	var span := Vector2(track.size.x, 0)
	var end := start + span * float(track.get_meta("fraction"))
	var ink: Color = track.get_meta("ink")
	MilitaryPaperStyle.wobble_line(track, start, start + span, UITokens.DOSSIER_TRACK, 10, index)
	MilitaryPaperStyle.wobble_line(track, start, end, ink, 9, index)
	MilitaryPaperStyle.wobble_line(track, start + Vector2(0, 5), end + Vector2(0, 3), Color(ink, 0.72), 2, index + 5)
	for i in range(1, 4):
		var tick := start + span * (i / 4.0)
		track.draw_line(tick - Vector2(0, 6), tick + Vector2(0, 6), UITokens.DOSSIER_PAPER, 1.5)
