extends RefCounted

const Q16_ONE := 65536


static func compile(context, climate_profiles: Array) -> Dictionary:
	var climate_profile_ids := PackedStringArray()
	var climate_temperature_opt_q16 := PackedInt32Array()
	var climate_temperature_tolerance_q16 := PackedInt32Array()
	var climate_water_opt_q16 := PackedInt32Array()
	var climate_water_tolerance_q16 := PackedInt32Array()
	var climate_exposure_q16 := PackedInt32Array()
	var climate_floor_q16 := PackedInt32Array()
	var climate_profile_index := {}
	for climate in climate_profiles:
		if context != null:
			await context.checkpoint("buildings")
			if context.canceled:
				return {"ok": false, "reason": "loading_canceled"}
		var climate_id := String(climate.id).strip_edges()
		if climate_id == "" or climate_profile_index.has(climate_id) \
				or float(climate.temperature_opt) < 0.0 or float(climate.temperature_opt) > 1.0 \
				or float(climate.water_opt) < 0.0 or float(climate.water_opt) > 1.0 \
				or float(climate.temperature_tolerance) <= 0.0 \
				or float(climate.temperature_tolerance) > 1.0 \
				or float(climate.water_tolerance) <= 0.0 \
				or float(climate.water_tolerance) > 1.0 \
				or int(climate.exposure_q16) < 0 or int(climate.exposure_q16) > Q16_ONE \
				or int(climate.floor_q16) < 0 or int(climate.floor_q16) > Q16_ONE:
			return {"ok": false, "reason": "invalid production climate profile: %s" % climate_id}
		climate_profile_index[climate_id] = climate_profile_ids.size()
		climate_profile_ids.append(climate_id)
		climate_temperature_opt_q16.append(roundi(float(climate.temperature_opt) * Q16_ONE))
		climate_temperature_tolerance_q16.append(roundi(float(climate.temperature_tolerance) * Q16_ONE))
		climate_water_opt_q16.append(roundi(float(climate.water_opt) * Q16_ONE))
		climate_water_tolerance_q16.append(roundi(float(climate.water_tolerance) * Q16_ONE))
		climate_exposure_q16.append(int(climate.exposure_q16))
		climate_floor_q16.append(int(climate.floor_q16))
	return {
		"ok": true,
		"climate_profile_ids": climate_profile_ids,
		"climate_temperature_opt_q16": climate_temperature_opt_q16,
		"climate_temperature_tolerance_q16": climate_temperature_tolerance_q16,
		"climate_water_opt_q16": climate_water_opt_q16,
		"climate_water_tolerance_q16": climate_water_tolerance_q16,
		"climate_exposure_q16": climate_exposure_q16,
		"climate_floor_q16": climate_floor_q16,
		"climate_profile_index": climate_profile_index,
	}
