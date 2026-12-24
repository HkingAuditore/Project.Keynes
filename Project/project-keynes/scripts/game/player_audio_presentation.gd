extends RefCounted

## Updates the soundtrack inputs, camera zoom audio, and spatial world soundscape.

const WorldSoundscapeSamplerScript = preload("res://scripts/audio/world_soundscape_sampler.gd")


static func _get_soundscape_sampler(owner: PlayerController):
	if owner.has_meta(&"_pk_soundscape_sampler"):
		return owner.get_meta(&"_pk_soundscape_sampler")
	var sampler = WorldSoundscapeSamplerScript.new()
	owner.set_meta(&"_pk_soundscape_sampler", sampler)
	return sampler


static func _update_world_soundscape(owner: PlayerController, world_rect: Rect2, zoom_ratio: float, force: bool = false) -> void:
	var audio := owner.get_node_or_null("/root/GameAudio")
	if audio == null or not audio.has_method("update_world_soundscape"):
		return
	var map_data: MapData = null
	var fog_enabled := false
	var hex_size := 22.0
	var city_cells := {}
	var road_cells := {}
	if "_runtime_host" in owner and owner._runtime_host != null:
		var host = owner._runtime_host
		if host.has_method("current_map"):
			map_data = host.current_map()
		if host.has_method("is_fog_of_war_enabled"):
			fog_enabled = bool(host.is_fog_of_war_enabled())
		if "hex_size" in host:
			hex_size = float(host.hex_size)
		if "_presentation" in host and host._presentation != null:
			var pres = host._presentation
			if "_building_visual_intel" in pres and pres._building_visual_intel != null \
					and pres._building_visual_intel.has_method("known_cells"):
				for c_idx in pres._building_visual_intel.known_cells():
					city_cells[int(c_idx)] = true
			if "_renderer" in pres and pres._renderer != null and "_road_network_layer" in pres._renderer \
					and pres._renderer._road_network_layer != null:
				var rl = pres._renderer._road_network_layer
				if "changed_road_cells" in rl:
					for r_idx in rl.changed_road_cells:
						road_cells[int(r_idx)] = true
				var geom: Dictionary = rl.road_geometry() if rl.has_method("road_geometry") else (rl._geometry if "_geometry" in rl and rl._geometry is Dictionary else {})
				if not geom.is_empty():
					for key in ["edge_cells", "road_cells"]:
						var rc: PackedInt32Array = geom.get(key, PackedInt32Array())
						for r_idx in rc:
							road_cells[int(r_idx)] = true
	if map_data == null and "_map" in owner:
		map_data = owner._map
	if map_data == null and "_map_data" in owner:
		map_data = owner._map_data
	if map_data == null:
		return
	var frontline_cells := {}
	var mil_layers = owner._military_layers() if owner.has_method("_military_layers") else null
	if mil_layers != null and "_feed" in mil_layers and mil_layers._feed != null:
		var feed = mil_layers._feed
		var front_keys: PackedInt32Array = feed.front_edge_key
		if not front_keys.is_empty() and map_data.has_method("neighbor_indices_packed"):
			var neighbors: PackedInt32Array = map_data.neighbor_indices_packed()
			var n_size := neighbors.size()
			for k in front_keys:
				if k < 0 or k >= n_size:
					continue
				var ca := k / 6
				var cb := int(neighbors[k])
				if ca >= 0:
					frontline_cells[ca] = maxf(float(frontline_cells.get(ca, 0.0)), 1.0)
				if cb >= 0:
					frontline_cells[cb] = maxf(float(frontline_cells.get(cb, 0.0)), 1.0)
		var eng_a: PackedInt32Array = feed.engagement_cell_a
		var eng_b: PackedInt32Array = feed.engagement_cell_b
		for i in mini(eng_a.size(), eng_b.size()):
			var ea := int(eng_a[i])
			var eb := int(eng_b[i])
			if ea >= 0:
				frontline_cells[ea] = maxf(float(frontline_cells.get(ea, 0.0)), 1.8)
			if eb >= 0:
				frontline_cells[eb] = maxf(float(frontline_cells.get(eb, 0.0)), 1.8)
	var sampler = _get_soundscape_sampler(owner)
	var weights: Dictionary = sampler.sample_view(map_data, world_rect, hex_size, road_cells, city_cells, force, fog_enabled, frontline_cells)
	var pans: Dictionary = sampler.last_pans() if sampler.has_method("last_pans") else {}
	audio.update_world_soundscape(weights, zoom_ratio, false, pans)


static func _apply_camera_view_scale_compensation(owner: PlayerController) -> void:
	if owner._camera == null or not owner._camera.has_method("set_view_scale_compensation"):
		return
	var settings := owner.get_node_or_null("/root/GameSettings")
	if settings == null or not settings.has_method("ui_scaling"):
		return
	var scaling = settings.call("ui_scaling")
	if scaling == null or not scaling.has_method("total_scale"):
		return
	var touch_profile: bool = (scaling.has_method("is_touch_profile") and bool(scaling.call("is_touch_profile"))) \
		or OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	if not touch_profile:
		return
	var total_scale := float(scaling.call("total_scale"))
	if total_scale > 0.01:
		owner._camera.set_view_scale_compensation(total_scale)
	if scaling.has_signal("scaling_changed") and not owner.has_meta(&"_pk_scaling_bound"):
		owner.set_meta(&"_pk_scaling_bound", true)
		var weak_owner: WeakRef = weakref(owner)
		scaling.scaling_changed.connect(func(_snap: Dictionary) -> void:
			var live = weak_owner.get_ref()
			if live == null or not is_instance_valid(live):
				return
			var live_ctrl := live as PlayerController
			if live_ctrl == null or not is_instance_valid(live_ctrl._camera):
				return
			var live_scale := float(scaling.call("total_scale"))
			if live_scale > 0.01:
				live_ctrl._camera.set_view_scale_compensation(live_scale)
		)



static func _on_clock_control_changed(owner: PlayerController, _paused: bool, _speed: float) -> void:
	owner.ClockPresentation._sync_clock_visual_state(owner)
	owner.ClockPresentation._sync_time_ui(owner)



static func music_situation_diagnostics(owner: PlayerController) -> Dictionary:
	return owner._music_situation.diagnostics() if owner._music_situation != null else {}



static func selected_cell(owner: PlayerController):
	return owner._selected_cell


## The many-cell overlay that answers "where does this card act?". Injected
## separately from `configure` so every existing caller keeps working, and so a
## headless session (which builds no WorldRoot children) can simply not set it.
static func _configure_music_situation(owner: PlayerController) -> void:
	owner._narrative_component._configure_music_situation(owner)



static func _sync_era_music(owner: PlayerController, force_population_sync: bool = false) -> void:
	owner._narrative_component._sync_era_music(owner, force_population_sync)



static func _sync_camera_zoom_audio(owner: PlayerController, reset_baseline: bool = false) -> void:
	owner._narrative_component._sync_camera_zoom_audio(owner, reset_baseline)



static func _on_camera_zoom_changed(owner: PlayerController, zoom_val: float) -> void:
	var audio := owner.get_node_or_null("/root/GameAudio")
	if audio == null or not audio.has_method("set_active_suite_camera_zoom"):
		return
	if not owner._state.camera_zoom_user_engaged:
		if owner._state.camera_zoom_baseline < 0.0:
			owner._state.camera_zoom_baseline = zoom_val
		if absf(zoom_val - owner._state.camera_zoom_baseline) <= 0.02:
			return
		owner._state.camera_zoom_user_engaged = true
	var min_z := 0.55
	var max_z := 3.6
	if owner._camera != null:
		if owner._camera.has_method("_minimum_zoom"):
			min_z = clampf(float(owner._camera._minimum_zoom()), 0.25, 1.2)
		elif "zoom_min" in owner._camera:
			min_z = maxf(0.35, float(owner._camera.zoom_min))
		if "zoom_max" in owner._camera:
			max_z = maxf(min_z + 0.6, minf(float(owner._camera.zoom_max), 4.0))
	var zoom_ratio := PlayerController.camera_zoom_to_audio_ratio(zoom_val, min_z, max_z)
	audio.set_active_suite_camera_zoom(zoom_ratio, false)
	if owner._camera != null and owner._camera.has_method("current_world_view_rect"):
		var rect: Rect2 = owner._camera.current_world_view_rect()
		if owner._music_situation != null:
			owner._music_situation.refresh_local_from_view(rect, zoom_ratio)
		_update_world_soundscape(owner, rect, zoom_ratio)



static func _on_camera_view_changed(owner: PlayerController, world_rect: Rect2, _center: Vector2, zoom_value: float) -> void:
	var min_z := 0.55
	var max_z := 3.6
	if owner._camera != null:
		if owner._camera.has_method("_minimum_zoom"):
			min_z = clampf(float(owner._camera._minimum_zoom()), 0.25, 1.2)
		if "zoom_max" in owner._camera:
			max_z = maxf(min_z + 0.6, minf(float(owner._camera.zoom_max), 4.0))
	var zoom_ratio := PlayerController.camera_zoom_to_audio_ratio(zoom_value, min_z, max_z)
	if owner._music_situation != null:
		owner._music_situation.refresh_local_from_view(world_rect, zoom_ratio)
	_update_world_soundscape(owner, world_rect, zoom_ratio)



static func music_camera_zoom_ratio(owner: PlayerController) -> float:
	return owner._narrative_component.music_camera_zoom_ratio(owner)



static func camera_zoom_to_audio_ratio(zoom_val: float,
		min_zoom: float = 0.55, max_zoom: float = 3.6) -> float:
	var lo := maxf(0.1, min_zoom)
	var hi := maxf(lo + 0.2, max_zoom)
	var clamped := clampf(zoom_val, lo, hi)
	var t := inverse_lerp(log(lo), log(hi), log(clamped))
	return clampf(1.0 - t, 0.0, 1.0)


## 理念音效：抽（offer/choose/reroll）与用（equip/unequip/promote）分开。
## 只在成功时发声，被拒绝的命令不响。
## 日常游戏事件音效：经济 trace 流自带消费游标，不遍历全图。
##   贸易 / 人口 → 经济 trace 流；建筑由可见地图活动层播放。
##   科技/理念 → GameUIManager 的完成通知与命令回执，避免日切重复播放。
##   开拓      → diff territory_cells.size()
static func _sync_event_audio(owner: PlayerController) -> void:
	owner._narrative_component._sync_event_audio(owner)
