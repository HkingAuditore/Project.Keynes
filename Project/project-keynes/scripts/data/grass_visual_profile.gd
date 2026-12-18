class_name GrassVisualProfile
extends Resource

## Authoring profile for GrassTuftInstancedLayer (top-down 360-degree GPU-instanced grass tufts).

@export_group("General & Quality Budgets")
@export var enabled: bool = true
@export_range(0, 2, 1) var min_desktop_quality: int = 1
@export_range(0, 2, 1) var min_mobile_quality: int = 2
@export_enum("RadialFan9:0", "RadialFan7:1", "Quad4:2") var desktop_high_mesh_mode: int = 0
@export var desktop_high_grid: Vector2i = Vector2i(360, 240)
@export var desktop_medium_grid: Vector2i = Vector2i(256, 172)
@export var mobile_high_grid: Vector2i = Vector2i(160, 108)

@export_group("Camera Zoom & 2x Clipmap LOD")
@export_range(0.8, 4.0, 0.05) var zoom_fade_start: float = 1.55
@export_range(1.2, 5.0, 0.05) var zoom_fade_full: float = 2.45
@export_range(2.2, 5.0, 0.05) var clipmap_near_zoom_start: float = 3.10
@export_range(2.6, 5.5, 0.05) var clipmap_near_zoom_full: float = 3.75
@export_range(1.0, 8.0, 0.05) var target_near_grid_step: float = 1.25

@export_group("Shape & Asset")
@export var custom_tuft_atlas: Texture2D = null
@export var atlas_color_mode: bool = false
@export_range(0.0, 1.0, 0.02) var ground_match_strength: float = 0.98
@export_range(0.0, 0.8, 0.02) var blade_relief_contrast: float = 0.24
@export_range(0.0, 1.0, 0.02) var color_tint_strength: float = 0.72
@export_range(0.4, 4.5, 0.05) var base_tuft_radius_world: float = 1.85
@export_range(0.2, 2.5, 0.05) var density_scale: float = 1.95
@export_range(0.0, 0.25, 0.005) var accent_tuft_chance: float = 0.06
@export var alpha_scissor_mode: bool = false
@export_range(0.01, 0.35, 0.01) var edge_softness: float = 0.10

@export_group("Ground Blend & Anime Palette")
@export_range(0.0, 0.8, 0.02) var root_blend_start: float = 0.08
@export_range(0.1, 0.95, 0.02) var root_blend_end: float = 0.56
@export var cool_meadow_tint: Color = Color(0.16, 0.46, 0.34, 1.0)
@export var mid_meadow_tint: Color = Color(0.32, 0.63, 0.25, 1.0)
@export var warm_meadow_tint: Color = Color(0.56, 0.77, 0.23, 1.0)
@export_range(0.005, 0.12, 0.002) var patch_macro_freq: float = 0.028
@export_range(0.0, 1.0, 0.02) var patch_toon_sharpness: float = 0.58
@export_range(0.0, 0.35, 0.01) var sub_leaf_variation: float = 0.14

@export_group("Lighting, Colored AO & Anti-Black")
@export_range(0.0, 1.0, 0.02) var ao_strength: float = 0.45
@export var ao_cool_hue_shift: Color = Color(0.56, 0.80, 0.92, 1.0)
@export_range(0.08, 0.45, 0.01) var shadow_color_floor: float = 0.18
@export_range(0.0, 1.0, 0.02) var wind_sheen_strength: float = 0.42
@export_range(0.0, 1.2, 0.02) var terrain_slope_shade_strength: float = 0.55
@export_range(0.0, 1.0, 0.02) var fog_gray_strength: float = 0.75

@export_group("360-Degree Wind Motion")
@export_range(0.0, 6.0, 0.05) var wind_bend_world: float = 1.85
@export_range(0.0, 0.85, 0.02) var wind_stretch_gain: float = 0.48
@export_range(0.0, 0.55, 0.02) var wind_compress_gain: float = 0.24
@export_range(0.005, 0.08, 0.002) var wind_wave_freq: float = 0.022
@export_range(0.2, 4.0, 0.05) var wind_wave_speed: float = 1.35
@export_range(0.0, 1.5, 0.02) var sway_amp_world: float = 0.36
@export_range(0.0, 24.0, 1.0) var wind_stepped_fps: float = 0.0

@export_group("Climate & Snow Response")
@export_range(0.0, 0.8, 0.02) var snow_hide_start: float = 0.18
@export_range(0.2, 1.0, 0.02) var snow_hide_full: float = 0.78
@export_range(0.0, 1.2, 0.02) var dry_golden_strength: float = 0.85
@export_range(0.0, 0.4, 0.01) var vitality_dead_threshold: float = 0.12
@export_range(0.3, 1.0, 0.01) var vitality_healthy_threshold: float = 0.72
@export_range(0.4, 2.0, 0.05) var vitality_density_power: float = 1.05
