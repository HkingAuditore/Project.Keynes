extends RefCounted

## Internal shader, water-pass, LUT binding, and render-gate state owned by HexRenderer.

var apply_shader_clock: Callable
var water_variant_prefix: String = ""
var water_pass_failed: bool = false
var water_program_kind: String = ""
var water_variant_kind: String = ""
var water_uses_world_map: bool = false
var lut_bound: Dictionary = {}
var active_material_source_path: String = ""
var pushed_lut_dims: Vector2i = Vector2i.ZERO
var shader_disabled_by_toggle: bool = false
var ocean_current_debug: bool = false
var weather_gate_last_drawn: bool = true
var fog_early_out: bool = false
