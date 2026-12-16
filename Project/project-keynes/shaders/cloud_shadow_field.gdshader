shader_type canvas_item;

// Authoring-only parameter surface for NativeCloudShadowField
// (gdext/src/cloud_shadow_field_native.cpp). Runtime cloud-shadow advection runs
// on CPU into a compact R8 ImageTexture sampled linearly by terrain, water,
// vegetation, and composite passes — no SubViewport RT, no map_index lookup, and
// no per-pixel 7-cell hex-neighborhood loop.
//
// Keep the uniform names, hint ranges, and defaults aligned with Material Studio
// (cloud_shadow_field_material.tres) and NativeCloudShadowField::set_params().
uniform float cloud_shadow_coverage_gain : hint_range(0.25, 3.0, 0.01) = 1.0;
uniform float cloud_shadow_motion_speed : hint_range(0.0, 2.0, 0.005) = 0.15;
// UV 平流增益。motion_speed 保留为世界尺度调参，单独的增益避免
// 小地图/大地图在归一化 UV 后看起来像完全不动。
uniform float cloud_shadow_uv_scroll_gain : hint_range(0.0, 128.0, 0.5) = 8.0;
// 低频云形随时间翻涌变形的速度（0 = 静止不变形，只随风平移）。
uniform float cloud_shadow_morph_speed : hint_range(0.0, 8.0, 0.05) = 1.0;
uniform float cloud_shadow_shape_contrast : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform float cloud_shadow_noise_warp : hint_range(0.0, 1.0, 0.01) = 0.36;
uniform float cloud_shadow_dynamic_detail_gain : hint_range(0.0, 1.0, 0.01) = 0.32;
uniform float cloud_shadow_dynamic_warp_gain : hint_range(0.0, 6.0, 0.05) = 0.8;
uniform float cloud_shadow_edge_softness : hint_range(0.0, 2.0, 0.01) = 1.1;
// Retained for material ABI compatibility; wind only transports clouds via drift.
uniform float cloud_shadow_wind_influence : hint_range(0.0, 1.0, 0.01) = 0.22;
uniform float cloud_shadow_mask_bias : hint_range(0.0, 0.8, 0.01) = 0.1;
// 每个世界 wrap 周期里铺几遍噪声纹理，取整生效（避免 wrap 接缝错位）。
uniform float cloud_shadow_tile_repeat : hint_range(1.0, 8.0, 1.0) = 1.0;
// 云体内部的厚薄调制幅度：0 = 均匀，1 = 最强。
uniform float cloud_shadow_interior_detail : hint_range(0.0, 1.0, 0.01) = 0.45;
// Retained for material ABI compatibility with legacy cloud shadow authoring presets.
uniform float cloud_shadow_detail_texel_world : hint_range(1.0, 64.0, 0.5) = 8.0;
uniform float cloud_shadow_world_scale : hint_range(0.001, 0.1, 0.001) = 0.1;
uniform float cloud_shadow_erosion : hint_range(0.0, 1.0, 0.01) = 0.4;

void fragment() {
	COLOR = vec4(1.0);
}
