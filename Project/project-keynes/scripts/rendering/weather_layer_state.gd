extends RefCounted

## Internal collaborator state owned by WeatherLayer.

# Map / particle pool & material caches
var weather_map: MapData
var particles_root: Node2D
var particles_pool: Array[GPUParticles2D] = []
var particles_type_cache: Array[int] = []
var particles_amount_cache: Array[int] = []
var particles_vis_radius_cache: Array[float] = []
var process_material_cache: Dictionary = {}
var fallback_particle_texture: ImageTexture

# Overlay textures & uniform push caches
var map_index_atlas_tex: ImageTexture = null
var noise_tex: ImageTexture = null
var fog_enum_lut_tex: Texture2D = null
var fog_mask_enabled: bool = false
var wx_lut_diag_count: int = 0
var wx_lut_diag_last_msec: int = -1000000
var wx_pushed_weather_lut: Texture2D = null
var wx_pushed_weather_prev: Texture2D = null
var endpoints: SubViewport
var endpoints_revision: int = -1
var wx_pushed_weather_table: Texture2DArray = null
var wx_pushed_weather_cur: int = -2
var wx_pushed_weather_bound: bool = false
var wx_pushed_cell_table: Texture2DArray
var wx_pushed_cell_bound: bool = false
var wx_cell_field_warned: bool = false
var wind_lut_prev_tex: Texture2D

# Visual front interpolation state
var front_start_snapshots: Array = []
var front_target_snapshots: Array = []
var front_visual_snapshots: Array = []
var front_blend_elapsed: float = 0.0
var front_blend_duration: float = 0.0
var last_front_snapshot_time: float = -1.0
var front_snapshot_interval_sec: float = 0.65
var drift_debug_last_log_time: float = -1.0
