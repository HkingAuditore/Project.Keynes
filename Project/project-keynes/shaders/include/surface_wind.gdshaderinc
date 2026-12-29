#ifndef PK_SURFACE_WIND_INCLUDED
#define PK_SURFACE_WIND_INCLUDED
// 三带纹理：前风 / 现风 / 转子相位。X 周期延拓，每带 Y 截止在首末像素中心。
global uniform bool surface_wind_bound;
global uniform float surface_wind_time;
global uniform vec4 surface_wind_domain;
global uniform float surface_wind_phase;

#if !defined(PK_WEB_TEXTURE_BUDGET) && !defined(PK_WEB_RESOURCE_MIN) \
		&& !defined(PK_WEB_BUILDING_MIN) && !defined(PK_WEB_VEGETATION) \
		&& !defined(PK_SURFACE_WIND_OFF) \
		&& !defined(MOBILE_QUALITY_LOW) && !defined(MOBILE_QUALITY_MID) \
		&& !defined(PK_MOBILE_ANY)
#define PK_SURFACE_WIND_SAMPLED
global uniform sampler2D surface_wind_tex : filter_linear, repeat_enable;
#endif

float pk_surface_wind_activity(vec4 wind_sample) {
	return smoothstep(0.005, 0.06, length(wind_sample.xy));
}

// True only when this program actually compiled the shared sampler and the
// renderer currently publishes a field. Consumers use this instead of testing
// surface_wind_bound directly so Web / budget variants take their legacy path.
bool pk_surface_wind_active() {
#ifdef PK_SURFACE_WIND_SAMPLED
	return surface_wind_bound;
#else
	return false;
#endif
}

vec4 pk_surface_wind(vec2 world_pos) {
#ifdef PK_SURFACE_WIND_SAMPLED
	if (!pk_surface_wind_active()) {
		return vec4(0.0);
	}
	vec2 uv = (world_pos - surface_wind_domain.xy) * surface_wind_domain.zw;
	float band_pixels = max(float(textureSize(surface_wind_tex, 0).y) / 3.0, 1.0);
	float margin = 0.5 / band_pixels;
	float local_y = clamp(uv.y, margin, 1.0 - margin);
	uv.y = local_y / 3.0;
	vec4 a = textureLod(surface_wind_tex, uv, 0.0);
	vec4 b = textureLod(surface_wind_tex, uv + vec2(0.0, 1.0 / 3.0), 0.0);
	vec4 field = mix(a, b, surface_wind_phase);
	// 128 精确表示无风。RG 为速度分量，B 为阵风，A 为低通风压。
	return vec4((field.rg * 255.0 - 128.0) / 127.0, field.ba);
#else
	return vec4(0.0);
#endif
}

float pk_wind_rotor(vec2 world_pos) {
#ifdef PK_SURFACE_WIND_SAMPLED
	if (!pk_surface_wind_active()) {
		return 0.0;
	}
	vec2 uv = (world_pos - surface_wind_domain.xy) * surface_wind_domain.zw;
	float band_pixels = max(float(textureSize(surface_wind_tex, 0).y) / 3.0, 1.0);
	float margin = 0.5 / band_pixels;
	uv.y = (clamp(uv.y, margin, 1.0 - margin) + 2.0) / 3.0;
	vec4 rotor = textureLod(surface_wind_tex, uv, 0.0);
	vec2 previous = (rotor.rg * 255.0 - 128.0) / 127.0;
	vec2 current = (rotor.ba * 255.0 - 128.0) / 127.0;
	vec2 phasor = mix(previous, current, surface_wind_phase);
	return length(phasor) > 0.0001 ? atan(phasor.y, phasor.x) : 0.0;
#else
	return 0.0;
#endif
}
#endif
