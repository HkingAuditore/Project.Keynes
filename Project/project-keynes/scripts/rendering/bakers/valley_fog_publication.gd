extends RefCounted

## Two weather endpoints in dense offset order (RGBA: humidity, valley floor,
## depression or -1 for water, wind speed). This publication owns no GPU resources.
const MAX_HUMIDITY := 8.0
const MAX_WIND := 32.0

var generation := 0
var previous_generation := 0
var terrain_generation := 0
var stamp := 0
var current := PackedFloat32Array()
var previous := PackedFloat32Array()
var has_land := false
var previous_has_land := false
var max_humidity := 0.0
var previous_max_humidity := 0.0
var min_wind := 0.0
var previous_min_wind := 0.0
var _map_id := 0
var _dimensions := Vector2i.ZERO


func publish(payload: Variant, map_id: int, dimensions: Vector2i, next_stamp: int,
		reset_previous: bool = false, encoder = null) -> bool:
	if not payload is Dictionary or map_id == 0 or dimensions.x <= 0 or dimensions.y <= 0 \
			or next_stamp <= 0 or next_stamp < stamp:
		return false
	var payload_map: Variant = payload.get("map_id")
	var payload_dimensions: Variant = payload.get("size")
	if (_map_id != 0 and (_map_id != map_id or _dimensions != dimensions)) \
			or not payload_map is int or payload_map != map_id \
			or not payload_dimensions is Vector2i or payload_dimensions != dimensions:
		return false
	var serial: Variant = payload.get("generation")
	var terrain: Variant = payload.get("terrain_generation")
	var raw: Variant = payload.get("rgba")
	var land_summary: Variant = payload.get("has_land")
	if not serial is int or serial <= 0 or serial < generation or not terrain is int or terrain <= 0 \
			or terrain < terrain_generation or not raw is PackedFloat32Array \
			or raw.size() != dimensions.x * dimensions.y * 4 or not land_summary is bool:
		return false
	var values: PackedFloat32Array = raw
	if serial == generation:
		return stamp > 0 and terrain == terrain_generation and land_summary == has_land and values == current
	var bounds: Dictionary = encoder.summarize_valley_fog(values) \
		if encoder != null and encoder.has_method("summarize_valley_fog") else _summarize(values)
	if bounds.is_empty() or bounds.has_land != land_summary:
		return false
	var found_land: bool = bounds.has_land
	var peak_humidity: float = bounds.max_humidity
	var lowest_wind: float = bounds.min_wind
	var continues: bool = not reset_previous and not current.is_empty() and serial == generation + 1 \
			and terrain == terrain_generation
	previous = current if continues else values
	previous_has_land = has_land if continues else found_land
	previous_max_humidity = max_humidity if continues else peak_humidity
	previous_min_wind = min_wind if continues else lowest_wind
	previous_generation = generation if continues else serial
	current = values
	has_land = found_land
	max_humidity = peak_humidity
	min_wind = lowest_wind
	generation = serial
	terrain_generation = terrain
	stamp = next_stamp
	_map_id = map_id
	_dimensions = dimensions
	return true


func retime(next_stamp: int) -> bool:
	if next_stamp < stamp or current.is_empty():
		return false
	stamp = next_stamp
	return true


func invalidate(next_stamp: int) -> void:
	# Retain the serial watermark across missing/invalid weather publications.
	if next_stamp < stamp:
		return
	stamp = next_stamp
	previous_generation = 0
	current = PackedFloat32Array()
	previous = PackedFloat32Array()
	has_land = false
	previous_has_land = false
	max_humidity = 0.0
	previous_max_humidity = 0.0
	min_wind = 0.0
	previous_min_wind = 0.0


func belongs_to(map: MapData) -> bool:
	return _map_id == map.get_instance_id() and _dimensions == Vector2i(map.width, map.height)


static func _summarize(values: PackedFloat32Array) -> Dictionary:
	var found_land := false
	var peak_humidity := 0.0
	var lowest_wind := MAX_WIND
	for index in range(0, values.size(), 4):
		var humidity: float = values[index]
		var floor_height: float = values[index + 1]
		var depression: float = values[index + 2]
		var wind: float = values[index + 3]
		# Positive bounds reject NaN and infinity as well as out-of-range values.
		if not (floor_height >= 0.0 and floor_height <= 1.0):
			return {}
		if depression == -1.0:
			if humidity != 0.0 or wind != 0.0:
				return {}
		else:
			if not (depression >= 0.0 and depression <= 1.0 and humidity >= 0.0 \
					and humidity <= MAX_HUMIDITY and wind >= 0.0 and wind <= MAX_WIND):
				return {}
			found_land = true
			peak_humidity = maxf(peak_humidity, humidity)
			lowest_wind = minf(lowest_wind, wind)
	return {"has_land": found_land, "max_humidity": peak_humidity,
		"min_wind": lowest_wind if found_land else 0.0}
