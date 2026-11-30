extends RefCounted

## Internal collaborator state owned by dynamic_visual_atlas_upload_system.gd.

var smooth_prep_generation: int = 0
var smooth_prep_abort_count: int = 0
var smooth_prep_equiv_checks: int = 0
var smooth_prep_equiv_failures: int = 0
var dvas_diag_stride_count: int = 0
var dvas_diag_ticks_accum: int = 0
var dvas_diag_max_tick_ms: float = 0.0
var dvas_diag_avg_window: int = 30
var dvas_ice_commit_runs: int = 0
var lut_dense_fallback_count: int = 0
var cpp_pipeline_warned_no_world: bool = false  # 一次性 push_warning
var cpp_commit_skip_count: int = 0
