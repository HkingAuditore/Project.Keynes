extends SceneTree

const COLS := 32
const ROWS := 18
const HEX_WORLD_DIAMETER := 2.0
const WRAP_PERIOD_X := COLS * 1.7320508075688772
const STRIDE := COLS * ROWS * 4
const FRAME_STRIDE := COLS * ROWS * 12

var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	print("[surface-wind-native] ", "PASS " if ok else "FAIL ", message)
	if not ok:
		failures += 1


func _identity_offsets(cells: int) -> PackedInt32Array:
	var offsets := PackedInt32Array()
	offsets.resize(cells)
	for index in cells:
		offsets[index] = index
	return offsets


func _wind_bytes(direction: Vector2, speed: float) -> PackedByteArray:
	var normalized := direction.normalized() if direction.length_squared() > 0.0 else Vector2.ZERO
	var bytes := PackedByteArray()
	bytes.resize(STRIDE)
	var rx := clampi(roundi(normalized.x * 127.0 + 128.0), 0, 255)
	var ry := clampi(roundi(normalized.y * 127.0 + 128.0), 0, 255)
	var rs := clampi(roundi(speed * (255.0 / 20.0)), 0, 255)
	for cell in COLS * ROWS:
		var offset := cell * 4
		bytes[offset] = rx
		bytes[offset + 1] = ry
		bytes[offset + 2] = rs
		bytes[offset + 3] = 255
	return bytes


func _drag_table(forest_id: int, forest_drag: float) -> PackedFloat32Array:
	var drag := PackedFloat32Array()
	drag.resize(256)
	drag.fill(0.0)
	drag[forest_id] = forest_drag
	return drag


func _inputs(wind: PackedByteArray, vegetation := PackedByteArray(),
		drag := PackedFloat32Array(), town := PackedByteArray(),
		elevation := PackedFloat32Array(), reset := true) -> Dictionary:
	var cells := COLS * ROWS
	if vegetation.size() != cells:
		vegetation = PackedByteArray()
		vegetation.resize(cells)
		vegetation.fill(0)
	if drag.size() != 256:
		drag = _drag_table(1, 0.58)
	if town.size() != cells:
		town = PackedByteArray()
		town.resize(cells)
		town.fill(0)
	if elevation.size() != cells:
		elevation = PackedFloat32Array()
		elevation.resize(cells)
		elevation.fill(0.0)
	return {
		"wind": wind,
		"offsets": _identity_offsets(cells),
		"elevation": elevation,
		"vegetation": vegetation,
		"drag": drag,
		"town": town,
		"columns": COLS,
		"rows": ROWS,
		"reset": reset,
	}


func _make_field() -> Object:
	var field: Object = ClassDB.instantiate(&"NativeCloudShadowField")
	var bounds := Rect2(0.0, -0.75, WRAP_PERIOD_X, float(ROWS) * 1.5)
	field.call(&"configure", COLS, ROWS, bounds, 0.0, WRAP_PERIOD_X,
		HEX_WORLD_DIAMETER, COLS, ROWS, _identity_offsets(COLS * ROWS))
	return field


func _byte(frame: PackedByteArray, band: int, texel: int, channel: int) -> int:
	return frame[band * STRIDE + texel * 4 + channel]


func _rotor(frame: PackedByteArray, texel: int, current: bool) -> Vector2:
	var offset := 2 * STRIDE + texel * 4 + (2 if current else 0)
	return Vector2(
		(float(frame[offset]) - 128.0) / 127.0,
		(float(frame[offset + 1]) - 128.0) / 127.0)


func run() -> void:
	if not ClassDB.class_exists(&"NativeCloudShadowField"):
		check(false, "NativeCloudShadowField binding exists")
		quit(1)
		return
	var open := _make_field()
	var east := _wind_bytes(Vector2.RIGHT, 12.0)
	check(bool(open.call(&"update_surface_wind", _inputs(east))),
		"update_surface_wind accepts published bytes")
	var seed: PackedByteArray = open.call(&"step_surface_wind", 0.0, 0.0)
	check(seed.size() == FRAME_STRIDE, "three-band RGBA8 frame has exact size")
	check(seed.slice(0, STRIDE) == seed.slice(STRIDE, STRIDE * 2),
		"seed step duplicates current wind into previous band")
	var center := (ROWS / 2) * COLS + COLS / 2
	check(_byte(seed, 1, center, 0) >= 250 and absi(_byte(seed, 1, center, 1) - 128) <= 1,
		"eastward wind preserves normalized direction")
	check(_byte(seed, 1, center, 3) > 16,
		"seed pressure is published for rotor integration")

	var calm := _make_field()
	var quiet := _wind_bytes(Vector2.ZERO, 0.0)
	calm.call(&"update_surface_wind", _inputs(quiet))
	calm.call(&"step_surface_wind", 0.0, 0.0)
	var calm_frame: PackedByteArray = calm.call(&"step_surface_wind", 0.1, 0.1)
	check(absf(float(_byte(calm_frame, 1, center, 0)) - 128.0) <= 1.0
			and absf(float(_byte(calm_frame, 1, center, 1)) - 128.0) <= 1.0,
		"calm cell never gains a minimum breeze")

	var forest_veg := PackedByteArray()
	forest_veg.resize(COLS * ROWS)
	forest_veg.fill(1)
	var forest := _make_field()
	forest.call(&"update_surface_wind", _inputs(east, forest_veg, _drag_table(1, 0.58)))
	forest.call(&"step_surface_wind", 0.0, 0.0)
	var forest_frame: PackedByteArray = forest.call(&"step_surface_wind", 0.1, 0.1)
	check(_byte(forest_frame, 1, center, 0) + 25 < _byte(seed, 1, center, 0),
		"forest drag shelters the local surface wind")

	var towns := PackedByteArray()
	towns.resize(COLS * ROWS)
	towns.fill(12)
	var city := _make_field()
	city.call(&"update_surface_wind", _inputs(east, PackedByteArray(), PackedFloat32Array(), towns))
	city.call(&"step_surface_wind", 0.0, 0.0)
	var city_frame: PackedByteArray = city.call(&"step_surface_wind", 0.1, 0.1)
	check(_byte(city_frame, 1, center, 0) + 20 < _byte(seed, 1, center, 0),
		"settlement density retards near-surface wind")

	var duplicate := _make_field()
	duplicate.call(&"update_surface_wind", _inputs(east))
	duplicate.call(&"step_surface_wind", 0.0, 0.0)
	var duplicate_frame: PackedByteArray = duplicate.call(&"step_surface_wind", 0.1, 0.1)
	check(duplicate_frame == open.call(&"step_surface_wind", 0.1, 0.1),
		"identical inputs and time produce deterministic frames")

	open.call(&"update_surface_wind", _inputs(_wind_bytes(Vector2.UP, 12.0), PackedByteArray(),
		PackedFloat32Array(), PackedByteArray(), PackedFloat32Array(), false))
	var turned: PackedByteArray = open.call(&"step_surface_wind", 0.025, 0.4)
	check(_byte(turned, 1, center, 0) > 185 and _byte(turned, 1, center, 1) < 145,
		"direction changes relax instead of snapping immediately")
	var previous_rotor := _rotor(turned, center, true)
	var continuity_ok := true
	var current_frame := turned
	for step_index in 40:
		current_frame = open.call(&"step_surface_wind", 0.1, 0.4 + float(step_index) * 0.1)
		var rotor_old := _rotor(current_frame, center, false)
		var rotor_new := _rotor(current_frame, center, true)
		continuity_ok = continuity_ok and previous_rotor.distance_to(rotor_old) < 0.02
		continuity_ok = continuity_ok and absf(rotor_new.length() - 1.0) < 0.05
		continuity_ok = continuity_ok and rotor_old.dot(rotor_new) > 0.5
		previous_rotor = rotor_new
	check(continuity_ok, "rotor phasor remains continuous and unit-length across turns")

	# 180-degree wind reversal must rotate along an arc with bounded angular rate
	# rather than linearly passing through (0, 0) and flipping direction in one step.
	var reverse_field := _make_field()
	reverse_field.call(&"update_surface_wind", _inputs(east))
	reverse_field.call(&"step_surface_wind", 0.0, 0.0)
	var west := _wind_bytes(Vector2.LEFT, 12.0)
	reverse_field.call(&"update_surface_wind", _inputs(west, PackedByteArray(),
		PackedFloat32Array(), PackedByteArray(), PackedFloat32Array(), false))
	var prev_dir := Vector2.RIGHT
	var min_speed := 1.0
	var max_step_angle := 0.0
	for rev_step in 60:
		var rev_frame: PackedByteArray = reverse_field.call(
			&"step_surface_wind", 0.066, 0.066 * float(rev_step + 1))
		var vx := (float(_byte(rev_frame, 1, center, 0)) - 128.0) / 127.0
		var vy := (float(_byte(rev_frame, 1, center, 1)) - 128.0) / 127.0
		var v := Vector2(vx, vy)
		min_speed = minf(min_speed, v.length())
		if v.length() > 0.01:
			var cur_dir := v.normalized()
			max_step_angle = maxf(max_step_angle, absf(prev_dir.angle_to(cur_dir)))
			prev_dir = cur_dir
	check(min_speed > 0.5,
		"180-degree wind reversal keeps speed non-zero without crossing origin (min=%.3f)" % min_speed)
	check(max_step_angle < 0.08,
		"180-degree wind reversal obeys bounded turn rate per step (max=%.4f rad)" % max_step_angle)

	var weather := PackedByteArray()
	weather.resize(STRIDE)
	weather.fill(180)
	var isolated := _make_field()
	isolated.call(&"update_surface_wind", _inputs(east))
	isolated.call(&"step_surface_wind", 0.0, 0.0)
	var isolated_frame: PackedByteArray = isolated.call(&"step_surface_wind", 0.1, 0.7)
	# The mixed field has already advanced once, so compare a fresh matched sequence.
	var cloud_only := _make_field()
	cloud_only.call(&"update_surface_wind", _inputs(east))
	cloud_only.call(&"step_surface_wind", 0.0, 0.0)
	var surface_only := _make_field()
	surface_only.call(&"update_surface_wind", _inputs(east))
	surface_only.call(&"step_surface_wind", 0.0, 0.0)
	cloud_only.call(&"update_weather_and_wind", weather, east, true)
	for cloud_step in 8:
		cloud_only.call(&"step", 0.1, 0.1, float(cloud_step) * 0.1)
	var cloud_mixed_frame: PackedByteArray = cloud_only.call(&"step_surface_wind", 0.1, 0.7)
	var pure_frame: PackedByteArray = surface_only.call(&"step_surface_wind", 0.1, 0.7)
	check(cloud_mixed_frame == pure_frame and pure_frame == isolated_frame,
		"cloud advection does not contaminate surface wind or gust state")

	var smooth_vegetation := PackedByteArray()
	smooth_vegetation.resize(COLS * ROWS)
	for row in ROWS:
		for col in COLS:
			smooth_vegetation[row * COLS + col] = col
	var smooth_drag := _drag_table(1, 0.0)
	for col in COLS:
		smooth_drag[col] = 0.45 * (0.5 + 0.5 * cos(TAU * float(col) / float(COLS)))
	var wrapped := _make_field()
	wrapped.call(&"update_surface_wind",
		_inputs(east, smooth_vegetation, smooth_drag))
	wrapped.call(&"step_surface_wind", 0.0, 0.0)
	var wrapped_frame: PackedByteArray = wrapped.call(&"step_surface_wind", 0.1, 0.1)
	var seam_max := 0
	var interior_max := 0
	var row := ROWS / 2
	for x in COLS - 1:
		var left := _byte(wrapped_frame, 1, row * COLS + x, 0)
		var right := _byte(wrapped_frame, 1, row * COLS + x + 1, 0)
		interior_max = maxi(interior_max, absi(left - right))
	var seam_left := _byte(wrapped_frame, 1, row * COLS + COLS - 1, 0)
	var seam_right := _byte(wrapped_frame, 1, row * COLS, 0)
	seam_max = absi(seam_left - seam_right)
	check(seam_max <= interior_max + 8,
		"longitude wrap seam matches interior continuity (%d vs %d)" % [seam_max, interior_max])

	print("surface wind native: failures=%d" % failures)
	quit(0 if failures == 0 else 1)
