shader_type canvas_item;
render_mode unshaded;
#ifdef PK_WEB_BUILDING_MIN
// Web restricted tier: these building shaders never include
// shader_quality.gdshaderinc, so they never received MOBILE_QUALITY_LOW.
// Without it the LOW branch of terrain_horizon.gdshaderinc does not apply and
// the gi_horizon_lut dynamic-array loop (8 iterations x 4 taps) is not DCE'd,
// which made the first compile 15-22 s in the browser. Web bakes a horizon
// texture. Desktop Web drops the local evaluation only when the shared
// lighting composite has actually been drawn and bound.
#define MOBILE_QUALITY_LOW
#endif

// One instance is one building volume (footprint + eave/ridge heights + roof
// form + material, see building_form.gdshaderinc). The quad is expanded in the
// vertex stage to cover the footprint and its leaned roof; the fragment stage
// corrects one parallax step onto the roof height field, intersects the walls
// analytically, lights the result with the shared earth daylight, and paints
// procedural roof materials.

uniform sampler2D dyn_lut : filter_nearest, repeat_disable;
uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform sampler2D weather_lut : filter_nearest, repeat_disable;
// B1 16-layer seamless painterly material pack (BM_THATCH=0 .. BM_STONE=15).
// Eliminates the 14-branch procedural roof shader and 3-octave fBm divergence.
uniform sampler2DArray building_mat_albedo : filter_linear_mipmap, repeat_enable;
uniform bool building_mat_bound = false;
#ifndef PK_WEB_BUILDING_MIN
uniform sampler2DArray building_mat_aux : filter_linear_mipmap, repeat_enable;
uniform bool building_mat_aux_bound = false;
#endif
uniform vec2 lut_dims = vec2(1.0);
uniform float cell_count = 1.0;
uniform float camera_zoom = 1.0;
uniform float geometry_alpha = 1.0;
uniform int visual_quality = 1;
// Instances whose in-cell importance rank (COLOR.a) exceeds this collapse.
uniform float lod_fraction = 1.0;
// Screen-space lean per world unit of height. The map camera looks straight
// down; a slight lean toward screen-up keeps one facade sliver readable.
uniform float oblique = 0.30;

uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform float season_phase = 1.0;
uniform float day_phase = 0.25;
uniform float axial_tilt_rad = 0.4101523;
uniform bool day_night_enabled = true;
uniform bool tod_debug_sun_position_enabled = false;
uniform vec2 tod_debug_sun_uv = vec2(0.25, 0.5);
uniform float tod_debug_sun_height_scale = 1.0;
uniform vec3 tod_sun_dir = vec3(0.4, -0.7, 0.6);
uniform float tod_exposure = 1.0;

// Windows are emissive only after the local sun has crossed into night. Keep
// the transition soft so the whole map does not pop when the terminator moves.
const float BUILDING_WINDOW_NIGHT_START = 0.18;
const float BUILDING_WINDOW_NIGHT_FULL = 0.62;
const float BUILDING_WINDOW_LIGHT_GAIN = 1.45;
const float BUILDING_WINDOW_HALO_GAIN = 0.34;
const float BUILDING_AMBIENT_GAIN = 0.62;
const float BUILDING_SUN_GAIN = 0.78;
const float BUILDING_MOON_GAIN = 0.40;

// [early-hearth 2026-11-20] Stone and agrarian houses have no window grid, so at
// night they used to read as solid black blocks. Their era language is firelight:
// a lit doorway, a warm bounce under the eaves and a stronger ground halo. The
// boost fades out by the high middle ages, where glass takes over.
const float BUILDING_EARLY_FADE_START = 1.5;   // kingdom era: first glazed openings
const float BUILDING_EARLY_FADE_END = 5.0;     // enlightenment era: full glass read
const float BUILDING_HEARTH_GAIN = 1.7;
const vec3 BUILDING_HEARTH_COLOR = vec3(1.0, 0.54, 0.22);
const vec3 BUILDING_HEARTH_FILL = vec3(0.20, 0.10, 0.04);
const float BUILDING_EARLY_HALO_LEVEL = 0.5;
const float BUILDING_EARLY_HALO_FALLOFF = 2.4;

// [building-terrain-light 2026-10-18] 高画质（visual_quality >= 2）下建筑不再自成一套光照：
//   地形法线：vertex 按实例中心 map uv 采一次，flat varying 带进 fragment（每栋建筑一次 fetch）；
//   horizon GI：fragment 用逐像素重建的 map uv 采样，一次拿直射遮蔽 / 天空可见度 / bent normal。
// 与 world_map、植被共用 visual_tile_sampling + terrain_horizon 的解码与强度参数，所以
// 同一格里的屋顶、田地和地形不会各算一套光。低/中画质取中性值，与接入前逐位一致。
#define VT_USE_HORIZON
#define VT_USE_TERRAIN_NORMAL
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"
uniform bool terrain_normal_tex_bound = false;
uniform bool terrain_horizon_tex_bound = false;
uniform float terrain_horizon_max_angle = 1.309;
uniform float terrain_horizon_softness = 0.30;
uniform float terrain_horizon_strength = 0.90;
uniform float terrain_normal_influence = 0.65;
// 建筑体量跟随地形坡向的比例。坡度是**加**到自身法线上的（不是插值），否则屋面彼此的
// 夹角会被压平；这样整栋建筑随坡面偏明暗，屋顶的坡面层次仍然保留。
uniform float building_terrain_tilt = 0.55;
uniform bool gi_lut_bound = false;
uniform vec3 gi_horizon_lut[16];
uniform float gi_ao_strength = 0.90;
uniform float gi_ao_floor = 0.38;
uniform float gi_ao_smoothing = 0.75;
uniform float gi_bent_strength = 0.35;
uniform float gi_normal_floor = 0.85;
#include "res://shaders/include/earth_daylight.gdshaderinc"
#include "res://shaders/include/cloud_shadow.gdshaderinc"
#ifndef PK_WEB_BUILDING_MIN
#define PK_WORLD_LIGHTING_FIELD
#endif
#include "res://shaders/include/world_lighting_field.gdshaderinc"
#include "res://shaders/include/surface_wind.gdshaderinc"
vec2 wrap_map_uv(vec2 uv) { return visual_static_wrap_uv(uv); }
#include "res://shaders/include/terrain_horizon.gdshaderinc"
#include "res://shaders/include/building_form.gdshaderinc"

varying vec2 v_p;
varying flat vec2 v_half;
varying flat vec2 v_height;
varying flat vec2 v_ux;
varying flat vec2 v_lift;
varying flat vec4 v_ids;      // form, material, era, archetype
varying flat float v_seed;
varying flat vec4 v_building_weather;
varying flat vec2 v_map_uv;
varying flat vec3 v_ground_n;  // 实例中心的地形法线（shader 空间，+z=天顶）
varying flat vec3 v_sun_dir;
varying flat vec3 v_sun_col;
varying flat vec3 v_amb_col;
varying flat vec3 v_day;      // local_day, pixel_night, moon_strength
varying flat float v_cloud_sun_visibility;

vec2 lut_uv(float cell_value) {
	float cell = clamp(floor(cell_value * max(cell_count - 1.0, 1.0) + 0.5),
		0.0, max(cell_count - 1.0, 0.0));
	float x = mod(cell, max(lut_dims.x, 1.0));
	float y = floor(cell / max(lut_dims.x, 1.0));
	return (vec2(x, y) + 0.5) / max(lut_dims, vec2(1.0));
}

void vertex() {
	vec2 ax = MODEL_MATRIX[0].xy;
	vec2 ay = MODEL_MATRIX[1].xy;
	float hl = max(length(ax), 1e-4);
	float hw = max(length(ay), 1e-4);
	vec2 ux = ax / hl;
	vec2 uy = ay / hw;
	v_half = vec2(hl, hw);
	v_ux = ux;
	v_height = vec2(COLOR.r, COLOR.g) * BF_HEIGHT_RANGE;
	int form = int(INSTANCE_CUSTOM.a * BF_FORM_SCALE);
	int mat = int(COLOR.b * 16.0);
	float style = floor(INSTANCE_CUSTOM.r * 65.0 + 0.5);
	v_ids = vec4(float(form), float(mat), floor(style / 6.0), mod(style, 6.0));
	v_seed = INSTANCE_CUSTOM.g;
	vec2 lean = vec2(0.0, -oblique);
	v_lift = vec2(dot(lean, ux), dot(lean, uy));

	vec2 extent = v_half;
	if (form == BF_WINDMILL) {
		extent = vec2(bf_sail_radius(mat, v_half.y) + 0.1);
	}
	vec2 shift = v_lift * v_height.y;
	vec2 margin = vec2(visual_quality > 0 ? 0.9 : 0.25);
	vec2 lo = -extent - margin + min(vec2(0.0), shift);
	vec2 hi = extent + margin + max(vec2(0.0), shift);
	vec2 p = mix(lo, hi, VERTEX * 0.5 + 0.5);
	v_p = p;
	// A culled instance collapses to its origin and rasterises nothing.
	VERTEX = p / v_half * step(COLOR.a, lod_fraction);

	vec2 world_center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xy;
	v_map_uv = (world_center - world_origin) / max(world_size, vec2(0.0001));
	float lat_signed = clamp(v_map_uv.y, 0.0, 1.0) * 2.0 - 1.0;
	EarthDaylight ed = eval_earth_daylight(v_map_uv, lat_signed, day_night_enabled);
	v_sun_dir = ed.sun_dir;
	v_sun_col = ed.sun_col;
	v_amb_col = ed.amb_col;
	v_day = vec3(ed.local_day, ed.pixel_night, ed.moon_strength);
	vec2 cell_uv = lut_uv(INSTANCE_CUSTOM.b);
	vec4 dyn = textureLod(dyn_lut, cell_uv, 0.0);
	vec4 knowledge = textureLod(enum_lut, cell_uv, 0.0);
	vec4 weather = textureLod(weather_lut, cell_uv, 0.0);
	bool live = knowledge.a > 0.88;
	float snow = live ? clamp(dyn.b * 1.25, 0.0, 1.0) : 0.0;
	float wet = (live && visual_quality > 0) ? clamp(dyn.g * weather.g, 0.0, 1.0) : 0.0;
	float night = smoothstep(BUILDING_WINDOW_NIGHT_START, BUILDING_WINDOW_NIGHT_FULL, v_day.y);
	v_building_weather = vec4(snow, wet, night, float(live));
	v_cloud_sun_visibility = cloud_shadow_direct_visibility(v_map_uv, ed.local_day);

	// 地形法线每实例只采一次：坡度在 fragment 里作为整栋建筑的基面倾角，
	// 不随像素变化（建筑是刚体，屋面起伏由自身高度场给出）。
	vec2 ground_slope = vec2(0.0);
	if (visual_quality >= 2 && terrain_normal_tex_bound) {
		ground_slope = (visual_sample_terrain_normal(v_map_uv).rg * 2.0 - 1.0)
			* terrain_normal_influence;
	}
	v_ground_n = normalize(vec3(ground_slope, 1.0));
}

float footprint(vec2 p) {
	return bf_footprint(int(v_ids.x), p, v_half);
}

float roof_z(vec2 p) {
	return bf_roof_height(int(v_ids.x), p, v_half, v_height.x, v_height.y);
}

vec3 to_world(vec3 n) {
	vec2 uy = vec2(-v_ux.y, v_ux.x);
	return normalize(vec3(v_ux * n.x + uy * n.y, n.z));
}

// 建筑体量的基面倾角：把地形坡度加到自身法线的水平分量上，再归一化。
// v_ground_n 在低/中画质或未绑定法线纹理时恒为 +z，这里精确退化为原法线。
vec3 tilt_to_ground(vec3 n) {
	if (v_ground_n.z >= 0.9999) {
		return n;
	}
	return normalize(vec3(n.xy + v_ground_n.xy * building_terrain_tilt, n.z));
}

// 逐像素 map uv：quad 在实例局部平面 v_p 上展开，实例中心 uv 加上局部偏移除以世界尺寸。
// 地图是 top-down 投影，倾斜量（v_lift）只移动屏幕位置，不改变地面落点，所以不参与换算。
vec2 pixel_map_uv(vec2 s) {
	vec2 uy = vec2(-v_ux.y, v_ux.x);
	return v_map_uv + (v_ux * s.x + uy * s.y) / max(world_size, vec2(0.0001));
}

// 只有高画质付 horizon 的 4 次采样；其余情况返回精确中性值，不碰纹理。
// covered=false 是 quad 的留白区（比足印大一圈，含倾斜量），那里不会写任何颜色。
TerrainHorizonSample building_horizon(vec2 map_uv, bool covered, out vec3 wl_bounce) {
	wl_bounce = vec3(0.0);
	TerrainHorizonSample neutral;
	neutral.direct_visibility = 1.0;
	neutral.sky_visibility = 1.0;
	neutral.bent_normal = vec3(0.0, 0.0, 1.0);
	neutral.nearest_packed = vec4(0.0);
	neutral.has_data = false;
	if (!covered || visual_quality < 2) {
		return neutral;
	}
	if (world_lighting_active()) {
		vec4 wl = sample_world_lighting(map_uv);
		neutral.direct_visibility = wl.a;
		neutral.sky_visibility = -1.0;
		neutral.bent_normal = vec3(0.0, 0.0, 1.0);
		neutral.nearest_packed = vec4(0.0);
		neutral.has_data = false;
		wl_bounce = world_lighting_macro_irradiance(wl);
		return neutral;
	}
#ifdef PK_BUILDING_SHARED_ONLY
	return neutral;
#else
	if (terrain_horizon_strength <= 0.0) {
		return neutral;
	}
	return terrain_horizon_evaluate(map_uv, v_sun_dir);
#endif
}

// Unified linear PBR + ACES surface lighting sharing terrain's horizon/GI/cloud
// visibility and Narkowicz ACES curve (building_form.gdshaderinc).
vec3 shade_building(vec3 albedo_srgb, vec3 n, TerrainHorizonSample hs,
		vec3 wl_bounce, float roughness, float metallic, float spec_scale,
		vec3 emit_srgb) {
	vec3 amb_n = n;
	float sky = 1.0;
	if (hs.has_data) {
		amb_n = normalize(mix(n, hs.bent_normal, gi_bent_strength));
		sky = terrain_horizon_apply_normal(hs.sky_visibility, n, hs.bent_normal);
	}
	vec3 amb = sky_ambient_srgb(v_day.x, amb_n, v_amb_col, v_sun_col, v_sun_dir);
	return bf_shade_surface(albedo_srgb, n, v_sun_dir, v_sun_col, amb,
		EARTH_MOONLIGHT, v_day.x, v_day.z,
		hs.direct_visibility * v_cloud_sun_visibility, sky, wl_bounce,
		hs.sky_visibility < 0.0, tod_exposure, roughness, metallic, spec_scale,
		emit_srgb);
}

// Branchless B1 Texture2DArray material lookup replacing the 14-branch procedural
// roof_albedo + 3-octave fBm. Falls back cleanly to a compact flat palette only
// in headless test rigs without imported texture arrays.
vec3 roof_material_sample(int mat, vec2 P, float along, float across,
		float seed, float era, out float roughness, out float snow_hold,
		out vec2 micro_nxy) {
	micro_nxy = vec2(0.0);
	float layer = clamp(float(mat), 0.0, 15.0);
	// Roof-slope oriented UV with deterministic per-building phase offset.
	float tile_scale = (mat == BM_CONCRETE || mat == BM_GLASS || mat == BM_GREEN || mat == BM_SOLAR)
		? 0.42 : 0.62;
	vec2 mat_uv = vec2(along, across) * tile_scale + vec2(seed * 3.7, seed * 5.3);
	vec3 c;
	if (building_mat_bound) {
		c = texture(building_mat_albedo, vec3(mat_uv, layer)).rgb;
		roughness = 0.78;
#ifndef PK_WEB_BUILDING_MIN
		if (building_mat_aux_bound && visual_quality >= 1) {
			vec4 aux = texture(building_mat_aux, vec3(mat_uv, layer));
			micro_nxy = (aux.rg * 2.0 - 1.0) * 0.34;
			roughness = aux.b;
			c *= mix(0.84, 1.04, aux.a);
		}
#endif
	} else {
		// Minimal branchless fallback for unimported headless test environments.
		c = mat == BM_TILE ? vec3(0.65, 0.37, 0.23)
			: (mat == BM_SLATE ? vec3(0.34, 0.36, 0.41)
			: (mat == BM_SHINGLE ? vec3(0.45, 0.37, 0.30)
			: (mat == BM_CONCRETE ? vec3(0.60, 0.59, 0.56)
			: (mat == BM_GLASS ? vec3(0.37, 0.48, 0.55)
			: (mat == BM_EARTH ? vec3(0.56, 0.48, 0.35)
			: (mat == BM_STONE ? vec3(0.56, 0.53, 0.48)
			: (mat == BM_BRICK ? vec3(0.56, 0.33, 0.23) : vec3(0.56, 0.47, 0.29))))))));
		roughness = (mat == BM_GLASS || mat == BM_SOLAR) ? 0.26
			: ((mat == BM_METAL || mat == BM_COPPER) ? 0.42 : 0.82);
	}
	snow_hold = mat == BM_SOLAR ? 0.30 : (mat == BM_CHARCOAL ? 0.40
		: (mat == BM_GLASS ? 0.58 : (mat == BM_METAL ? 0.74 : 0.92)));
	// Subtle per-building warm/cool painterly pigment shift + era weathering.
	vec3 pigment = mix(vec3(0.94, 0.97, 1.04), vec3(1.07, 0.99, 0.92), fract(seed * 7.31));
	c *= pigment * mix(0.91, 1.0, smoothstep(0.0, 8.0, era));
	return clamp(c, vec3(0.02), vec3(0.95));
}

vec3 wall_albedo(int mat, float era, float archetype, float seed) {
	if (mat == BM_GLASS) return vec3(0.28, 0.36, 0.42);
	if (mat == BM_METAL) return vec3(0.46, 0.46, 0.44);
	if (mat == BM_CONCRETE || mat == BM_BITUMEN || mat == BM_SOLAR || mat == BM_GREEN)
		return mix(vec3(0.56, 0.54, 0.50), vec3(0.64, 0.62, 0.57), seed);
	if (mat == BM_BRICK || mat == BM_CHARCOAL) return vec3(0.48, 0.29, 0.21);
	if (mat == BM_STONE || mat == BM_COPPER) return vec3(0.55, 0.52, 0.46);
	if (era < 1.5) return mix(vec3(0.42, 0.34, 0.24), vec3(0.49, 0.40, 0.28), seed);
	// Muted earthy plaster (Soothing Canvas vs Crisp Signal; eliminates bright sticker walls).
	if (era < 6.0) return mix(vec3(0.65, 0.59, 0.49), vec3(0.57, 0.50, 0.40), seed);
	return mix(vec3(0.52, 0.38, 0.29), vec3(0.62, 0.58, 0.51), seed);
}

void fragment() {
	int form = int(v_ids.x + 0.5);
	int mat = int(v_ids.y + 0.5);
	float era = v_ids.z;
	float archetype = v_ids.w;
	float seed = v_seed;
	float he = v_height.x;
	float hr = v_height.y;
	vec2 s = v_p;
	float px = max(length(fwidth(v_p)) * 0.7, 1e-4);
	// 逐像素地面位置：horizon 图按真实世界坐标采样，跨山脊的建筑才会在脊线处分开。
	vec2 map_uv = pixel_map_uv(s);

	bool live = v_building_weather.w > 0.5;
	float snow = v_building_weather.x;
	float wet = v_building_weather.y;
	float night = v_building_weather.z;
	// 1 for stone/agrarian, fading to 0 by the enlightenment era.
	float early_era = 1.0 - smoothstep(BUILDING_EARLY_FADE_START,
		BUILDING_EARLY_FADE_END, era);
	// Most early homes keep a fire at night, but a uniform glow across the whole
	// village reads as fog. Vary the hearth per building instead.
	float hearth_lit = mix(0.5, 1.0, step(0.22, bf_hash12(vec2(seed * 71.0, 13.0))));
	float hearth = early_era * hearth_lit;

	// Roof: the lean is small next to the roof slopes, so one correction of a
	// mid-pitch guess lands on the surface.
	vec2 P = s - v_lift * mix(he, hr, 0.6);
	P = s - v_lift * roof_z(P);
	float f_roof = footprint(P);
	float roof_cov = 1.0 - smoothstep(-0.6 * px, 0.6 * px, f_roof);

	// Walls: analytic ray/footprint intersection. Gable ends rise to the roof
	// line; elsewhere the wall stops at the eave.
	float wall_t = bf_wall_t(form, s, v_lift, v_half, hr);
	if (wall_t >= 0.0 && wall_t > roof_z(s - v_lift * wall_t) + 0.02) {
		wall_t = bf_wall_t(form, s, v_lift, v_half, he);
	}
	// Coverage from the nearest ground point of the swept footprint keeps the
	// silhouette antialiased without a march.
	float lift2 = dot(v_lift, v_lift);
	float t_near = lift2 > 1e-8 ? clamp(dot(s, v_lift) / lift2, 0.0, he) : 0.0;
	float g_edge = wall_t >= 0.0 ? -px : footprint(s - v_lift * t_near);
	float wall_cov = (1.0 - smoothstep(-0.6 * px, 0.6 * px, g_edge)) * (1.0 - roof_cov);
	if (wall_t < 0.0) wall_t = t_near;
	vec2 wall_B = s - v_lift * wall_t;

	vec3 col = vec3(0.0);
	float alpha = 0.0;
	// 留白区的 fragment 不付 horizon 的 4 次 tap；内院与风车自己会画地面/叶片，
	// 没有足印覆盖率也必须算。
	bool covered = roof_cov > 0.0 || wall_cov > 0.0
		|| form == BF_COURTYARD || form == BF_WINDMILL;
	vec3 wl_bounce = vec3(0.0);
	TerrainHorizonSample hs = building_horizon(map_uv, covered, wl_bounce);

	if (roof_cov > 0.0) {
		// Analytical roof normal replaces 4-tap finite-difference roof_z evaluation.
		vec3 n_loc = bf_roof_normal_local(form, P, v_half, he, hr);
		vec2 slope = n_loc.xy;
		float along = P.x;
		float across = P.y;
		if (length(slope) > 0.05) {
			vec2 down = normalize(slope);
			along = dot(P, vec2(-down.y, down.x));
			across = dot(P, down);
		}
		float mat_rough;
		float snow_hold;
		vec2 micro_nxy;
		vec3 albedo = roof_material_sample(mat, P, along, across, seed, era, mat_rough, snow_hold, micro_nxy);
		vec3 n_pert = normalize(vec3(n_loc.xy + micro_nxy, n_loc.z));
		vec3 n = tilt_to_ground(to_world(n_pert));

		// Rowhouse bay seams and subtle per-bay roof pigment variation.
		if (form == BF_ROWHOUSE) {
			float bays = bf_rowhouse_bays(v_half);
			float bx = (P.x + v_half.x) / max(2.0 * v_half.x, 0.001) * bays;
			float bay_id = floor(bx);
			float bay_f = abs(fract(bx) - 0.5);
			float party_seam = smoothstep(0.45, 0.495, bay_f) * bf_detail(bays / max(2.0 * v_half.x, 0.5), px);
			vec3 bay_tint = mix(vec3(0.93, 0.94, 0.96), vec3(1.07, 1.02, 0.96),
				bf_hash12(vec2(bay_id + seed * 19.0, 3.7)));
			albedo *= bay_tint * (1.0 - party_seam * 0.22);
		}
		// Battlement crenels along historic fortification walls.
		if (form == BF_WALL_SEG) {
			float crenel = step(0.45, fract(P.x * 2.8 + seed * 3.0))
				* (1.0 - smoothstep(0.05, 0.09 + px, -f_roof));
			albedo = mix(albedo * 0.88, albedo * 1.08, crenel * bf_detail(2.8, px));
		}
		// Era-styled cross-river bridges: timber planks (0..2), stone arch (3..6),
		// steel/concrete highway deck (7..10) with side parapets and piers.
		if (form == BF_BRIDGE) {
			float ay = abs(P.y) / max(v_half.y, 0.001);
			float rail = smoothstep(0.70, 0.78, ay);
			float abut = smoothstep(0.76, 0.90, abs(P.x) / max(v_half.x, 0.001));
			if (era < 2.5) {
				float plank = abs(fract(P.x * 3.8 + seed) - 0.5);
				vec3 deck = vec3(0.49, 0.37, 0.24) * (0.88 + 0.20 * bf_hash12(vec2(floor(P.x * 3.8), seed)));
				deck *= mix(1.0, 0.78 + 0.22 * smoothstep(0.48, 0.40, plank), bf_detail(3.8, px));
				albedo = mix(deck, vec3(0.36, 0.27, 0.17), rail * 0.9);
				albedo = mix(albedo, vec3(0.46, 0.42, 0.36), abut * 0.55);
				mat_rough = 0.88;
			} else if (era < 6.5) {
				vec2 cob = abs(fract(P * 2.8 + seed * 5.0) - 0.5);
				vec3 deck = vec3(0.54, 0.51, 0.46) * (0.92 + 0.14 * bf_vnoise(P * 3.0 + seed * 13.0));
				deck *= mix(1.0, 0.86 + 0.14 * smoothstep(0.47, 0.36, max(cob.x, cob.y)), bf_detail(2.8, px));
				float coping = 0.90 + 0.16 * step(0.5, fract(P.x * 2.0 + seed));
				albedo = mix(deck, vec3(0.62, 0.59, 0.53) * coping, rail);
				albedo = mix(albedo, vec3(0.46, 0.44, 0.40), abut * 0.45);
				mat_rough = 0.84;
			} else {
				vec3 deck = vec3(0.28, 0.29, 0.31) * (0.94 + 0.10 * bf_vnoise(P * 3.5 + seed * 7.0));
				float dash = (1.0 - smoothstep(0.05, 0.10, ay)) * step(0.45, fract(P.x * 1.6)) * bf_detail(2.0, px);
				deck = mix(deck, vec3(0.84, 0.81, 0.70), dash * 0.65);
				float girder = (1.0 - smoothstep(0.04, 0.09, abs(fract(P.x * 1.4) - 0.5))) * bf_detail(1.8, px);
				vec3 rail_c = era >= 8.5 ? vec3(0.62, 0.64, 0.66) : vec3(0.40, 0.44, 0.47);
				albedo = mix(deck, rail_c, max(rail, girder * 0.24 * step(0.35, ay)));
				mat_rough = mix(0.76, 0.42, rail);
			}
			snow_hold = 0.65;
		}
		if (form == BF_CHIMNEY || form == BF_COOLING) {
			float r = length(P) / max(v_half.y, 0.001);
			float inner = form == BF_COOLING ? 0.80 : 0.55;
			float hole = 1.0 - smoothstep(inner - 0.05, inner + 0.02, r);
			albedo = mix(albedo, vec3(0.07, 0.07, 0.075), hole);
			snow_hold *= 1.0 - hole;
			if (form == BF_COOLING) {
				vec2 steam_drift = vec2(TIME * 0.12, TIME * 0.05);
				vec2 steam_curl = vec2(0.0);
				if (pk_surface_wind_active()) {
					vec2 steam_world = world_origin + map_uv * max(world_size, vec2(0.0001));
					vec4 wind = pk_surface_wind(steam_world);
					float activity = pk_surface_wind_activity(wind);
					float pressure = clamp(mix(wind.z, wind.w, 0.25), 0.0, 1.0);
					vec2 steam_wind_dir = wind.xy / max(length(wind.xy), 0.0001);
					float phase = steam_world.x * 0.11 + steam_world.y * 0.08
						- surface_wind_time * 0.95 + wind.z * 1.7;
					steam_drift = vec2(surface_wind_time * 0.14, surface_wind_time * 0.06)
						- steam_wind_dir * (activity * (0.22 + 0.34 * pressure));
					steam_curl = vec2(-steam_wind_dir.y, steam_wind_dir.x)
						* sin(phase + seed * 11.0) * activity * (0.10 + 0.16 * pressure);
				}
				float steam = bf_fbm(P * 1.6 + steam_drift + steam_curl + seed * 9.0);
				albedo = mix(albedo, vec3(0.84, 0.86, 0.88), hole * smoothstep(0.35, 0.75, steam) * 0.85);
			}
		}
		if (form == BF_GREENHOUSE) {
			albedo = mix(albedo, vec3(0.34, 0.47, 0.30), 0.35);
		}
		// Subtle warm stone/parapet bevel (eliminates stark white plastic outline).
		if (form == BF_FLAT || form == BF_COURTYARD || form == BF_SAWTOOTH || form == BF_TANK) {
			float rim = 1.0 - smoothstep(0.05, 0.06 + px * 1.4, -f_roof);
			albedo = mix(albedo, albedo * 1.07 + 0.015, rim * 0.42 * bf_detail(4.0, px));
		}
		if (form == BF_TANK) {
			float r = length(P) / max(v_half.y, 0.001);
			float seam = 1.0 - smoothstep(0.0, 0.04 + px, abs(r - 0.62));
			float hatch = 1.0 - smoothstep(0.10, 0.10 + px * 2.0, r);
			albedo *= 1.0 - (seam * 0.18 + hatch * 0.25) * bf_detail(3.0, px);
		}
		float snow_amt = snow * snow_hold * smoothstep(0.30, 0.80, n.z);
		albedo = mix(albedo, vec3(0.84, 0.87, 0.92), snow_amt);
		albedo *= 1.0 - wet * 0.18;

		// Soft eave micro-occlusion (prevents hard cartoon sticker outlines).
		float eave = smoothstep(0.0, 0.09 + px * 1.4, -f_roof);
		albedo *= mix(0.82, 1.0, eave);

		float roughness = clamp(mix(mat_rough, 0.92, snow_amt) * (1.0 - wet * 0.38), 0.16, 0.95);
		float metallic = (mat == BM_METAL || mat == BM_COPPER) ? 0.38 * (1.0 - snow_amt) : 0.0;
		float spec_scale = mix(0.28, 1.0, clamp((1.0 - mat_rough) * (1.0 - snow_amt) + wet * 0.45, 0.0, 1.0));

		vec3 emit = vec3(0.0);
		if (live && night > 0.0 && early_era > 0.0 && form != BF_MOUND && mat != BM_HAY) {
			float eave_warm = 1.0 - eave;
			emit += BUILDING_HEARTH_FILL * hearth * night * (0.50 + 0.85 * eave_warm);
		}
		if (live && era >= 7.5 && (form == BF_FLAT || form == BF_TOWER) && visual_quality > 0) {
			vec2 g = fract(P * 2.2 + seed * 3.0);
			float skylight = step(0.82, bf_hash12(floor(P * 2.2 + seed * 3.0)))
				* (1.0 - smoothstep(0.12, 0.2, length(g - 0.5)));
			emit += vec3(1.0, 0.78, 0.48) * skylight * night * 0.72;
		}
		if (live && mat == BM_CHARCOAL) {
			float ember = smoothstep(0.78, 0.92, bf_vnoise(P * 5.0 + TIME * 0.3));
			emit += vec3(1.0, 0.42, 0.12) * ember * mix(0.15, 0.85, night);
		}
		if (live && form == BF_BRIDGE && era >= 3.5 && night > 0.0) {
			float ay = abs(P.y) / max(v_half.y, 0.001);
			float post = (1.0 - smoothstep(0.08, 0.16, abs(ay - 0.74)))
				* (1.0 - smoothstep(0.10, 0.22, abs(fract(P.x * 1.25 + 0.5) - 0.5)));
			emit += vec3(1.0, 0.72, 0.36) * post * night * 0.85;
		}

		vec3 c = shade_building(albedo, n, hs, wl_bounce, roughness, metallic, spec_scale, emit);
		col = c * roof_cov;
		alpha = roof_cov;
	}

	if (wall_cov > 0.0) {
		vec2 n2 = bf_wall_normal(form, wall_B, v_half);
		vec3 n = tilt_to_ground(to_world(normalize(vec3(n2, 0.14))));
		float face = dot(wall_B, vec2(-n2.y, n2.x));
		vec3 albedo;
		float snow_hold;
		float wall_mat_rough;
		vec2 wall_micro_nxy;
		if (form == BF_MOUND || (form == BF_CONE && he < 0.05)) {
			albedo = roof_material_sample(mat, wall_B, face, wall_t, seed, era, wall_mat_rough, snow_hold, wall_micro_nxy);
		} else {
			albedo = wall_albedo(mat, era, archetype, seed);
			albedo *= 0.92 + 0.14 * bf_vnoise(vec2(face * 3.0, wall_t * 2.0) + seed * 11.0);
		}
		// Ground contact darkening + subtle shadow under eaves.
		albedo *= mix(0.56, 1.0, smoothstep(0.0, 0.48, wall_t));
		albedo *= wall_t > he + 0.02 ? 0.88 : 1.0;

		vec3 emit = vec3(0.0);
		bool early_wall = live && night > 0.0 && era < 1.5
			&& form != BF_MOUND && mat != BM_HAY;
		if (early_wall) {
			float base_t = 1.0 - clamp(wall_t / max(he, 0.05), 0.0, 1.0);
			emit += BUILDING_HEARTH_FILL * hearth * night * (0.45 + 0.80 * base_t);
		}

		bool windows = era >= 1.5 && form != BF_MOUND && form != BF_CHIMNEY
			&& form != BF_COOLING && form != BF_DOME && form != BF_TANK
			&& form != BF_WALL_SEG && form != BF_BRIDGE && mat != BM_HAY && mat != BM_CHARCOAL;
		if (windows && wall_t < he) {
			float floor_h = era >= 7.5 ? 0.62 : 0.85;
			float spacing = era >= 7.5 ? 0.34 : 0.48;
			float fy = fract(wall_t / floor_h);
			float fx = fract(face / spacing + seed * 7.0);
			float win_detail = bf_detail(1.0 / spacing, px);
			float in_win = step(0.36, fy) * step(fy, 0.78) * step(0.28, fx) * step(fx, 0.72)
				* step(0.25, wall_t) * win_detail;
			if (mat == BM_GLASS) in_win = 0.6;
			float lit = step(0.35, bf_hash12(vec2(floor(face / spacing), floor(wall_t / floor_h)) + seed * 17.0));
			albedo = mix(albedo, vec3(0.11, 0.13, 0.16), in_win * 0.78);
			if (live) {
				float glow = in_win * lit + (1.0 - win_detail) * 0.16 * step(0.25, wall_t);
				float window_gain = BUILDING_WINDOW_LIGHT_GAIN * (1.0 + 0.32 * early_era);
				emit += vec3(1.0, 0.64, 0.28) * glow * night * window_gain * 0.72;
			}
		} else if (early_wall) {
			float door_detail = bf_detail(0.9, px);
			float door = (1.0 - smoothstep(0.04, 0.09,
				abs(fract(face * 0.9 + seed * 5.0) - 0.5))) * door_detail;
			door += (1.0 - door_detail) * 0.45;
			door *= 1.0 - smoothstep(0.18, 0.32, wall_t / max(he, 0.05));
			emit += BUILDING_HEARTH_COLOR * door * hearth * night * BUILDING_HEARTH_GAIN * 0.72;
		}
		float wall_rough = mat == BM_GLASS ? 0.22 : 0.88;
		vec3 c = shade_building(albedo, n, hs, wl_bounce, wall_rough, 0.0,
			mat == BM_GLASS ? 0.95 : 0.20, emit);
		col += c * wall_cov;
		alpha += wall_cov;
	}

	// Courtyard interiors are paved or planted ground, never bare terrain.
	if (form == BF_COURTYARD && alpha < 1.0) {
		float wing = bf_courtyard_wing(v_half);
		float d_inner = bf_box(s, v_half - vec2(wing));
		float yard = 1.0 - smoothstep(-px, px, d_inner);
		if (yard > 0.0) {
			vec3 ground = era < 3.5 ? vec3(0.54, 0.50, 0.42) : vec3(0.37, 0.44, 0.28);
			vec2 cob = abs(fract(s * 3.0 + seed * 5.0) - 0.5);
			ground *= mix(1.0, 0.88 + 0.12 * smoothstep(0.46, 0.36, max(cob.x, cob.y)),
				bf_detail(3.0, px) * (era < 3.5 ? 1.0 : 0.3));
			ground = mix(ground, vec3(0.84, 0.87, 0.92), snow * 0.9);
			float court_ao = mix(0.50, 1.0, smoothstep(0.0, 0.7, -d_inner));
			vec3 c = shade_building(ground * court_ao, tilt_to_ground(vec3(0.0, 0.0, 1.0)),
				hs, wl_bounce, 0.92, 0.0, 0.12, vec3(0.0));
			float a = yard * (1.0 - alpha);
			col += c * a;
			alpha += a;
		}
	}

	if (form == BF_WINDMILL) {
		vec2 hub = s - v_lift * (hr + 0.08);
		bool turbine = bf_is_turbine(mat);
		vec2 world_center = world_origin + v_map_uv * max(world_size, vec2(0.0001));
		float angle = seed * 6.2831853
			+ (pk_surface_wind_active() ? pk_wind_rotor(world_center) : TIME * (turbine ? 1.1 : 0.35));
		float sail = bf_sails(hub, mat, v_half.y, angle, px);
		vec3 sail_col = turbine ? vec3(0.82, 0.83, 0.84) : vec3(0.68, 0.63, 0.53);
		vec3 lit_sail = shade_building(sail_col, vec3(0.0, 0.0, 1.0), hs, wl_bounce,
			0.75, 0.0, 0.25, vec3(0.0));
		col = col * (1.0 - sail) + lit_sail * sail;
		alpha = alpha + sail * (1.0 - alpha);
	}

	if (!live && alpha > 0.0) {
		vec3 base = col / max(alpha, 1e-4);
		float gray = dot(base, vec3(0.299, 0.587, 0.114));
		col = (mix(vec3(gray), base, 0.38) * 0.78) * alpha;
	}

	// Night: warm spill on the ground around inhabited buildings.
	if (live && visual_quality > 0 && night > 0.0 && form != BF_MOUND && mat != BM_HAY) {
		float fg = max(footprint(s), 0.0);
		float level = era < 1.5 ? BUILDING_EARLY_HALO_LEVEL * (0.55 + 0.45 * hearth_lit)
			: (era < 5.5 ? 0.40 : (era < 7.5 ? 0.62 : 0.9));
		float falloff = era < 1.5 ? BUILDING_EARLY_HALO_FALLOFF : 2.6;
		float halo = exp(-fg * falloff) * level * night * BUILDING_WINDOW_HALO_GAIN * (1.0 - alpha);
		col += vec3(1.0, 0.56, 0.22) * halo * tod_exposure;
		alpha += halo;
	}

	if (alpha < 0.004) discard;
	float fade = geometry_alpha * smoothstep(0.36, 0.54, camera_zoom);
	COLOR = vec4(col / alpha, clamp(alpha, 0.0, 1.0) * fade);
}
