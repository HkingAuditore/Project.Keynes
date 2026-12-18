extends RefCounted

## Internal planning and drain-diagnostics state owned by HexRenderer for RendererDetailScatter.

var plan_probe = null
var plan_key_cursor: int = 0
var plan_chunk_cursor: int = 0
var plan_layer_cursor: int = 0
var plan_dirty_chunks: Dictionary = {}
var plan_chunk_keys: Array = []
var plan_chunks: Array = []
var plan_had_chunk_plan: bool = false
var plan_fallback_profile_mask: int = 0
var plan_all_family_mask: int = 0
var plan_all_profile_mask: int = 0
var drain_last_progress_frame: int = 0
var drain_cfg_logged: bool = false

# Scatter & visibility counters
var detail_offscreen_deferred_cells: int = 0
var detail_coalesced_cells: int = 0
var detail_affected_family_count: int = 0
var detail_stale_generation_drops: int = 0
var detail_visibility_last_ms: float = 0.0
var detail_next_resident_sweep_msec: int = 0
var detail_evicted_superchunks: int = 0
var detail_render_chunk_count: int = 0
var detail_prefetch_chunk_count: int = 0
var scatter_enqueue_dedup_skips: int = 0

# Global instance budget sync state
var detail_budget_target_fraction: float = 1.0
var detail_budget_applied_view_center: Vector2 = Vector2(INF, INF)
var detail_budget_applied_view_zoom: float = -1.0
var detail_budget_apply_fraction: float = 1.0
var detail_budget_apply_ms_total: float = 0.0
var detail_budget_last_apply_ms: float = 0.0
var detail_budget_cached_total: int = 0
var detail_budget_total_dirty: bool = true

# Frame-tail drain diagnostics
var last_detail_drain_ms: float = 0.0
var last_detail_task_count: int = 0
var last_detail_forced_task_count: int = 0
var last_detail_max_task_ms: float = 0.0
var last_detail_plan_ms: float = 0.0
var last_detail_encode_ms: float = 0.0
var last_detail_cache_update_ms: float = 0.0
var last_detail_assemble_ms: float = 0.0
var last_detail_upload_ms: float = 0.0

# Scatter queue, masks & platform/web budget overrides
var detail_family_dirty_chunks: Dictionary = {}
var last_detail_refresh_report: Dictionary = {}
var scatter_pending_cells: PackedInt32Array = PackedInt32Array()
var scatter_requeue_cells: Dictionary = {}
var scatter_cell_family_masks: Dictionary = {}
var scatter_cell_profile_masks: Dictionary = {}
var scatter_cell_generations: Dictionary = {}
var detail_deferred_profile_masks: Dictionary = {}
var filling_chunk_id := -1
var filling_cold_chunk := false
var fill_group := -1
var fill_grid_progress := {}
var scatter_inflight: Dictionary = {}
var last_detail_budget_report: Dictionary = {}
var force_platform_limited_render: int = -1
var web_mobile_layer_keep_ratio_override: float = -1.0
var web_veg_defer_started: bool = false

func join_fill() -> void:
	if fill_group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(fill_group)
		fill_group = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and fill_group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(fill_group)


func reset_plan() -> void:
	plan_probe = null
	plan_key_cursor = 0
	plan_chunk_cursor = 0
	plan_layer_cursor = 0
	plan_dirty_chunks.clear()
	plan_chunk_keys.clear()
	plan_chunks.clear()
	plan_had_chunk_plan = false
	plan_fallback_profile_mask = 0
	plan_all_family_mask = 0
	plan_all_profile_mask = 0
