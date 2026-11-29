class_name CloudMaterialProfile
extends Resource

## Inspector-facing presentation settings for the full-screen weather cloud layer.
## Simulation values and per-weather colors remain owned by WeatherProfile.

@export_group("云层透明度")
@export_storage var cloud_opacity_scale: float = 0.72:
	set(value):
		var next := clampf(value, 0.0, 1.0)
		if cloud_opacity_scale == next:
			return
		cloud_opacity_scale = next
		emit_changed()

@export_group("云形态")
@export_storage var weather_warp_freq: float = 0.004:
	set(value):
		var next := clampf(value, 0.0, 0.05)
		if weather_warp_freq == next:
			return
		weather_warp_freq = next
		emit_changed()
@export_storage var weather_warp_amp: float = 0.75:
	set(value):
		var next := clampf(value, 0.0, 2.0)
		if weather_warp_amp == next:
			return
		weather_warp_amp = next
		emit_changed()

@export_group("云层光照")
@export_storage var cloud_tod_tint_enabled: bool = true:
	set(value):
		var next := value
		if cloud_tod_tint_enabled == next:
			return
		cloud_tod_tint_enabled = next
		emit_changed()
@export_storage var tod_exposure_scale: float = 1.0:
	set(value):
		var next := clampf(value, 0.2, 2.5)
		if tod_exposure_scale == next:
			return
		tod_exposure_scale = next
		emit_changed()
