extends RefCounted

## Internal collaborator state owned by ShrubLayer.

# Rebuild / incremental / native diagnostics
var last_candidate_count: int = 0
var last_wrap_edge_copy_count: int = 0
var last_rebuild_reason: String = ""
var last_incremental_cells: int = 0
var last_incremental_missing_slots: int = 0
var last_incremental_dropped_instances: int = 0
var last_dirty_chunks: int = 0
var last_native_sampled_cells: int = 0
var last_native_active_cells: int = 0
var last_native_water_cache_ms: float = 0.0
var last_native_context_ms: float = 0.0
var last_native_knobs_ms: float = 0.0
var last_native_call_ms: float = 0.0
var last_native_apply_ms: float = 0.0
var last_cache_update_ms: float = 0.0

# Native caches & chunk layout caches
var cell_instance_lookup: Dictionary = {}
var native_offset_is_water_cache: PackedByteArray = PackedByteArray()
var native_offset_cache_dims: Vector2i = Vector2i.ZERO
var native_veg_climate_tables: Dictionary = {}
var chunked_multimesh_enabled: bool = true
var chunk_cell_indices_cache: Dictionary = {}
var chunk_world_bounds_cache: Dictionary = {}
var defer_initial_rebuild: bool = false

# Material, shadow & visibility caches
var enum_lut_bound: Texture2D = null
var shadow_blob_mesh: ArrayMesh = null
var single_shadow_wrap_nodes: Array[MultiMeshInstance2D] = []
var shadow_built_total: int = 0
var shadow_strength_base: float = 0.32
var camera_zoom_initialized: bool = false
var lod_far_visible_fraction: float = 1.0
var visible_chunk_count: int = 0
var prefetch_chunk_count: int = 0
var family_style_id: int = 0

# Single-mesh instance arrays
var instance_rotations: PackedFloat32Array = PackedFloat32Array()
var instance_seeds: PackedFloat32Array = PackedFloat32Array()
var instance_variants: PackedFloat32Array = PackedFloat32Array()
var instance_forms: PackedFloat32Array = PackedFloat32Array()
var instance_scores: PackedFloat32Array = PackedFloat32Array()
var instance_cells: Array = []
var far_instance_count: int = 0

# Viewport budget cache & counters
var vp_budget_cache_valid: bool = false
var vp_budget_cache_rect: Rect2 = Rect2()
var vp_budget_cache_zoom: float = -1.0
var vp_budget_cache_fraction: float = -1.0
var vp_budget_cache_diag: Dictionary = {}
var vp_budget_applies: int = 0
var vp_budget_skips: int = 0
var vp_budget_last_ms: float = 0.0
var vp_budget_log_enabled: bool = false
var vp_budget_log_count: int = 0
