// terrain_horizon.gdshaderinc
// ─────────────────────────────────────────────────────────────────────────
// 8-direction baked heightfield horizon. The texture is RGBA8, with two 4-bit
// horizon-angle samples packed into each byte: E/NE, N/NW, W/SW, S/SE.
//
// [terrain-gi 2026-07-31] 同一张图现在派生三个量，共用同一次 4-tap 采样：
//   direct_visibility ：按太阳方位插值的直射光可见度（原有行为，公式逐字不变）
//   sky_visibility    ：cosine-weighted 天空可见度 V_sky（档 0 AO）
//   bent_normal       ：平均可见方向，给环境光定向（档 1）
// 纹理采样次数为零增量：解满 8 个 nibble 是纯 ALU，原本只解 2 个。
//
// V_sky 推导（详见 docs/cpp-dots-runtime/terrain-gi-bake.md）：
//   设仰角 θ 自水平面 0 到天顶 π/2，天顶角 z = π/2 - θ，则单个方位扇区内遮挡
//   仰角 h 以上的 cosine-weighted 可见部分为
//       ∫[z=0..π/2-h] cos(z)·sin(z) dz = ½·cos²(h)
//   半球归一化因子 ∫cos(z)dω = π，8 个扇区各占 Δφ = π/4，故
//       V_sky = Σ_d (π/4)·½·cos²(h_d) / π = (1/8)·Σ_d cos²(h_d)
//   即 HBAO/GTAO 的解析形式。h_d 只有 16 个离散取值，全部经 gi_horizon_lut 查表，
//   运行期不出现任何三角函数调用。
//
// bent_normal 推导：第 d 扇区可见锥自 h_d 张到 π/2，质心仰角取中点 m_d = (h_d+π/2)/2，
//   扇区权重即其可见度 cos²(h_d)：
//       bent = normalize( Σ_d cos²(h_d)·vec3(DIR_d.xy·cos(m_d), sin(m_d)) )
//
// gi_horizon_lut[n] = vec3(cos²(h_n), cos(m_n), sin(m_n))，h_n = n/15·max_angle。
// 由 HexRenderer 按 terrain_horizon_max_angle 预计算推送（见 _push_gi_horizon_lut）。
// gi_lut_bound=false 时全部 GI 派生量退化为中性（V_sky=1、bent=几何法线），
// 视觉与接入 GI 之前完全一致，因此旧材质/未更新的 renderer 不会变黑。
//
// [baked-surface 2026-11-01] 本 include 现在被 world_map 的**所有**变体引用（含 Web LOW）。
// Web HIGH 水面通过同一个 surface array 的方向角层取直射可见度，AO 保持中性。
// ─────────────────────────────────────────────────────────────────────────
#include "res://shaders/include/terrain_horizon_shadow.gdshaderinc"

#ifndef VT_USE_HORIZON
struct TerrainHorizonSample {
	float direct_visibility;
	float sky_visibility;
	vec3 bent_normal;
	vec4 nearest_packed;
	bool has_data;
};

TerrainHorizonSample terrain_horizon_evaluate(vec2 uv, vec3 light_dir) {
	TerrainHorizonSample neutral;
#ifdef PK_WEB_SURFACE_HORIZON
	neutral.direct_visibility = terrain_horizon_web_visibility(uv, light_dir);
#else
	neutral.direct_visibility = 1.0;
#endif
	neutral.sky_visibility = 1.0;
	neutral.bent_normal = vec3(0.0, 0.0, 1.0);
	neutral.nearest_packed = vec4(0.0);
	neutral.has_data = false;
	return neutral;
}

TerrainHorizonSample terrain_horizon_sample_gi_sky_only(vec2 uv) {
	TerrainHorizonSample neutral;
	neutral.direct_visibility = 1.0;
	neutral.sky_visibility = 1.0;
	neutral.bent_normal = vec3(0.0, 0.0, 1.0);
	neutral.nearest_packed = vec4(0.0);
	neutral.has_data = false;
	return neutral;
}

float terrain_horizon_apply_normal(float sky_visibility, vec3 geometric_normal,
		vec3 bent_normal) {
	if (gi_normal_floor >= 1.0) {
		return clamp(sky_visibility, 0.0, 1.0);
	}
	float align = clamp(dot(normalize(geometric_normal), normalize(bent_normal)), 0.0, 1.0);
	return clamp(sky_visibility * mix(gi_normal_floor, 1.0, align), 0.0, 1.0);
}
#else // VT_USE_HORIZON

const float GI_INV_SQRT2 = 0.70710678;

bool terrain_horizon_sky_enabled() {
#ifdef PK_MACRO_LIGHTING_COMPOSITE
	return gi_ao_strength > 0.0 || gi_bent_strength > 0.0;
#else
	return gi_ao_strength > 0.0;
#endif
}

// 方位顺序必须与 visual_tile_horizon_trace.glsl 的 DIRECTIONS 以及 C++
// encode_bake_horizon_tex_data 完全一致：E, NE, N, NW, W, SW, S, SE。
const vec2 GI_HORIZON_DIRECTIONS[8] = vec2[8](
	vec2(1.0, 0.0), vec2(GI_INV_SQRT2, GI_INV_SQRT2),
	vec2(0.0, 1.0), vec2(-GI_INV_SQRT2, GI_INV_SQRT2),
	vec2(-1.0, 0.0), vec2(-GI_INV_SQRT2, -GI_INV_SQRT2),
	vec2(0.0, -1.0), vec2(GI_INV_SQRT2, -GI_INV_SQRT2)
);

struct TerrainHorizonSample {
	float direct_visibility;  // 直射光可见度 [0,1]，1=完全受光
	float sky_visibility;     // 天空可见度 V_sky [0,1]，1=完全开阔
	vec3 bent_normal;         // 平均可见方向，+z 为天顶
	vec4 nearest_packed;      // 最近邻 texel 的原始 packed，供 GI occluder argmax
	bool has_data;            // horizon 已绑定；false 时上面三个量为中性值
};

float horizon_unpack_byte(vec4 packed, int channel_index) {
	if (channel_index == 0) return floor(packed.r * 255.0 + 0.5);
	if (channel_index == 1) return floor(packed.g * 255.0 + 0.5);
	if (channel_index == 2) return floor(packed.b * 255.0 + 0.5);
	return floor(packed.a * 255.0 + 0.5);
}

float horizon_unpack_nibble(vec4 packed, int dir_index) {
	int ch = dir_index / 2;
	float byte_v = horizon_unpack_byte(packed, ch);
	float hi = floor(byte_v / 16.0);
	float lo = byte_v - hi * 16.0;
	return ((dir_index % 2) == 0) ? hi : lo;
}

// 向量化解包：4 条 ALU 拿到全部 8 个 nibble 索引，顺序即 GI_HORIZON_DIRECTIONS 的顺序。
void horizon_unpack_all(vec4 packed, out int nibbles[8]) {
	vec4 bytes = floor(packed * 255.0 + 0.5);
	vec4 hi = floor(bytes * 0.0625);
	vec4 lo = bytes - hi * 16.0;
	nibbles[0] = int(hi.r); nibbles[1] = int(lo.r);
	nibbles[2] = int(hi.g); nibbles[3] = int(lo.g);
	nibbles[4] = int(hi.b); nibbles[5] = int(lo.b);
	nibbles[6] = int(hi.a); nibbles[7] = int(lo.a);
}

float horizon_angle_by_index(vec4 packed, int dir_index) {
	int idx = dir_index;
	if (idx < 0) idx += 8;
	if (idx >= 8) idx -= 8;
	return (horizon_unpack_nibble(packed, idx) / 15.0) * terrain_horizon_max_angle;
}

float horizon_angle_from_packed(vec4 packed, float sector) {
	int i0 = int(floor(sector));
	float t = fract(sector);
	float h0 = horizon_angle_by_index(packed, i0);
	float h1 = horizon_angle_by_index(packed, i0 + 1);
	return mix(h0, h1, t);
}

// 单个 texel 的天空可见度 (1/8)Σcos²(h_d) 与未归一化 bent normal。两者共用同一次
// nibble 解包与同一组查表：cos²(h_d) 既是 V_sky 的被加项，也是 bent 的扇区权重。
// 分开算会把 8 次解包做两遍，而它们本来就是同一个循环的两个累加器。
void horizon_gi_from_packed(vec4 packed, out float visibility, out vec3 bent) {
	int nibbles[8];
	horizon_unpack_all(packed, nibbles);
	float sum = 0.0;
	bent = vec3(0.0);
	for (int d = 0; d < 8; d++) {
		vec3 entry = gi_horizon_lut[nibbles[d]];
		sum += entry.x;
		bent += entry.x * vec3(GI_HORIZON_DIRECTIONS[d] * entry.y, entry.z);
	}
	visibility = clamp(sum * 0.125, 0.0, 1.0);
}

// 只要 V_sky 的 caller（调试视图等）。
float horizon_sky_visibility_from_packed(vec4 packed) {
	float v;
	vec3 unused_bent;
	horizon_gi_from_packed(packed, v, unused_bent);
	return v;
}

void terrain_horizon_apply_gi_sky_tex(vec2 uv, inout TerrainHorizonSample result) {
#ifdef PK_HAS_GI_SKY_TEX
	vec4 gi_sky_px = visual_sample_gi_sky(uv);
	float v_scaled = mix(1.0, gi_sky_px.r, gi_ao_strength);
	result.sky_visibility = clamp(mix(gi_ao_floor, 1.0, v_scaled), 0.0, 1.0);
	if (gi_bent_strength > 0.0) {
		vec3 bent = vec3(gi_sky_px.g * 2.0 - 1.0, gi_sky_px.b * 2.0 - 1.0, gi_sky_px.a);
		if (dot(bent, bent) > 1e-6) {
			result.bent_normal = normalize(bent);
		}
	}
#endif
}

// ─── 统一 4-tap 采样（当 2 层 LINEAR 方向遮蔽图已就绪时走快路径）──────────
// Packed nibbles cannot be hardware-linearly filtered: filtering bytes before unpacking
// creates invalid high/low nibble blends and visible contour/moire artifacts. Use NEAREST
// sampler and manually bilinear-filter decoded quantities instead.
//
// direct 在解码后做手动 bilinear；sky 与 bent 共用同一组按 gi_ao_smoothing 向箱式
// 低通靠拢的权重（见下方 GI 段落）。
// nearest_packed 取最近邻的原始字节：档 2 的遮挡源 argmax 必须与烘焙期同源，
// 绝不能用滤波结果，否则 4 个 tap 的 argmax 方向可能互不相同。
TerrainHorizonSample sample_terrain_horizon(vec2 uv, vec3 light_dir) {
	TerrainHorizonSample result;
	result.direct_visibility = 1.0;
	result.sky_visibility = 1.0;
	result.bent_normal = vec3(0.0, 0.0, 1.0);
	result.nearest_packed = vec4(0.0);
	result.has_data = false;
#ifdef PK_WEB_SURFACE_HORIZON
	result.direct_visibility = terrain_horizon_web_visibility(uv, light_dir);
#endif

	if (!terrain_horizon_tex_bound) {
		return result;
	}

#if defined(PK_HAS_GI_SKY_TEX) && defined(PK_HAS_HORIZON_DIR_TEX)
	if (gi_sky_tex_bound && horizon_dir_tex_bound) {
		result.has_data = true;
#ifndef PK_WEB_SURFACE_HORIZON
		result.direct_visibility = terrain_horizon_direct_from_dir_tex(uv, light_dir);
#endif
		if (gi_lut_bound && gi_ao_strength > 0.0) {
			terrain_horizon_apply_gi_sky_tex(uv, result);
		}
#if defined(VT_USE_GI_OCCLUDER) || defined(PK_TERRAIN_PACKED_BOUNCE)
		if (gi_lut_bound && gi_bounce_strength > 0.0) {
			result.nearest_packed = visual_sample_horizon(uv);
		}
#endif
		return result;
	}
#endif

	vec4 p00;
	vec4 p10;
	vec4 p01;
	vec4 p11;
	vec2 f;
	#ifdef PK_HORIZON_GATHER
	visual_gather_horizon(uv, p00, p10, p01, p11, f);
	#else
	#ifdef MAP_VISUAL_TILED
	vec2 dims = visual_logical_resolution;
	vec2 world_p = world_origin + uv * world_size;
	if (wrap_period_x > 0.0001) {
		world_p.x = wrap_origin_x + mod(world_p.x - wrap_origin_x, wrap_period_x);
	}
	vec2 domain_uv = clamp((world_p - visual_domain_origin) /
		max(visual_domain_size, vec2(0.0001)), vec2(0.0), vec2(1.0));
	vec2 p = domain_uv * dims - vec2(0.5);
	#else
	vec2 dims = vec2(textureSize(terrain_horizon_tex, 0));
	vec2 p = wrap_map_uv(uv) * dims - vec2(0.5);
	#endif
	vec2 b = floor(p);
	f = fract(p);
	vec2 inv_dims = 1.0 / max(dims, vec2(1.0));

	#ifdef MAP_VISUAL_TILED
	vec2 uv00 = (visual_domain_origin + (b + vec2(0.5, 0.5)) * inv_dims *
		visual_domain_size - world_origin) / world_size;
	vec2 uv10 = (visual_domain_origin + (b + vec2(1.5, 0.5)) * inv_dims *
		visual_domain_size - world_origin) / world_size;
	vec2 uv01 = (visual_domain_origin + (b + vec2(0.5, 1.5)) * inv_dims *
		visual_domain_size - world_origin) / world_size;
	vec2 uv11 = (visual_domain_origin + (b + vec2(1.5, 1.5)) * inv_dims *
		visual_domain_size - world_origin) / world_size;
	#else
	vec2 uv00 = wrap_map_uv((b + vec2(0.5, 0.5)) * inv_dims);
	vec2 uv10 = wrap_map_uv((b + vec2(1.5, 0.5)) * inv_dims);
	vec2 uv01 = wrap_map_uv((b + vec2(0.5, 1.5)) * inv_dims);
	vec2 uv11 = wrap_map_uv((b + vec2(1.5, 1.5)) * inv_dims);
	#endif

	p00 = visual_sample_horizon(uv00);
	p10 = visual_sample_horizon(uv10);
	p01 = visual_sample_horizon(uv01);
	p11 = visual_sample_horizon(uv11);
	#endif
	result.has_data = true;

	// 最近邻 texel：step 是选择而非插值，packed 字节保持原值。
	float sx = step(0.5, f.x);
	float sy = step(0.5, f.y);
	result.nearest_packed = mix(mix(p00, p10, sx), mix(p01, p11, sx), sy);

	// ── 直射可见度（沿用原公式，逐字不变）────────────────────────────────
#ifndef PK_WEB_SURFACE_HORIZON
	vec2 sun_xy = light_dir.xy;
	float sun_h_len = length(sun_xy);
	if (sun_h_len > 1e-4) {
		sun_xy /= sun_h_len;
		float angle = atan(sun_xy.y, sun_xy.x);
		if (angle < 0.0) {
			angle += TERRAIN_HORIZON_TAU;
		}
		float sector = angle / TERRAIN_HORIZON_OCTANT;
		float h00 = horizon_angle_from_packed(p00, sector);
		float h10 = horizon_angle_from_packed(p10, sector);
		float h01 = horizon_angle_from_packed(p01, sector);
		float h11 = horizon_angle_from_packed(p11, sector);
		float horizon_angle = mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
		result.direct_visibility = terrain_horizon_visibility_at_angle(light_dir, sun_h_len, horizon_angle);
	}
#endif

	// ── 天空可见度与 bent normal ───────────────────────────────────────────
	if (gi_lut_bound && terrain_horizon_sky_enabled()) {
#ifdef PK_HAS_GI_SKY_TEX
		if (gi_sky_tex_bound) {
			terrain_horizon_apply_gi_sky_tex(uv, result);
		} else {
			float v00; vec3 b00; horizon_gi_from_packed(p00, v00, b00);
			float v10; vec3 b10; horizon_gi_from_packed(p10, v10, b10);
			float v01; vec3 b01; horizon_gi_from_packed(p01, v01, b01);
			float v11; vec3 b11; horizon_gi_from_packed(p11, v11, b11);
			vec2 fw = mix(f, vec2(0.5), gi_ao_smoothing);
			float w00 = (1.0 - fw.x) * (1.0 - fw.y);
			float w10 = fw.x * (1.0 - fw.y);
			float w01 = (1.0 - fw.x) * fw.y;
			float w11 = fw.x * fw.y;
			float v = v00 * w00 + v10 * w10 + v01 * w01 + v11 * w11;
			float v_scaled = mix(1.0, v, gi_ao_strength);
			result.sky_visibility = clamp(mix(gi_ao_floor, 1.0, v_scaled), 0.0, 1.0);
			if (gi_bent_strength > 0.0) {
				vec3 bent = b00 * w00 + b10 * w10 + b01 * w01 + b11 * w11;
				if (dot(bent, bent) > 1e-6) {
					result.bent_normal = normalize(bent);
				}
			}
		}
#else
		float v00; vec3 b00; horizon_gi_from_packed(p00, v00, b00);
		float v10; vec3 b10; horizon_gi_from_packed(p10, v10, b10);
		float v01; vec3 b01; horizon_gi_from_packed(p01, v01, b01);
		float v11; vec3 b11; horizon_gi_from_packed(p11, v11, b11);

		// AO 是低频量，而它的来源——视觉高度场——含有逐 texel 的高频残差。按原样做
		// 双线性会把这些残差原封不动搬进 V_sky，与地表细节纹理叠加后读作"很碎"。
		// 把权重从双线性向等权 1/4 靠拢，等价于在 2×2 texel 上做箱式低通：采样数不变，
		// 却滤掉了 AO 里本就不该有的最高频成分。gi_ao_smoothing=0 精确退回双线性。
		vec2 fw = mix(f, vec2(0.5), gi_ao_smoothing);
		float w00 = (1.0 - fw.x) * (1.0 - fw.y);
		float w10 = fw.x * (1.0 - fw.y);
		float w01 = (1.0 - fw.x) * fw.y;
		float w11 = fw.x * fw.y;

		float v = v00 * w00 + v10 * w10 + v01 * w01 + v11 * w11;
		// 先按强度插值到中性，再整体抬到 gi_ao_floor 之上。地形 AO 描述的是"看得到多少
		// 天空"，而真实峡谷底部仍然有来自岩壁的多次散射，几何遮蔽算出的 0 并不是它应有
		// 的亮度；没有下限时封闭地形会被压成死黑。gi_ao_strength=0 时 v_scaled 恒为 1，
		// 结果精确等于 1.0，与接入 GI 之前逐位一致。
		float v_scaled = mix(1.0, v, gi_ao_strength);
		result.sky_visibility = clamp(mix(gi_ao_floor, 1.0, v_scaled), 0.0, 1.0);

		// bent normal 与 V_sky 共用同一组权重。旧实现只取最近邻 texel，块状边界会在
		// 环境光方向上跳变；现在滤波是顺带的，因为四个 tap 的 bent 已经算出来了。
		// 这里返回纯几何量，与表面法线的混合由 BRDF 侧按 gi_bent_strength 完成，
		// 避免同一个强度参数在两处各混一次。
		if (gi_bent_strength > 0.0) {
			vec3 bent = b00 * w00 + b10 * w10 + b01 * w01 + b11 * w11;
			if (dot(bent, bent) > 1e-6) {
				result.bent_normal = normalize(bent);
			}
		}
#endif
	}
	return result;
}

// 1-tap NEAREST 八合一（4-bit×8 打包 horizon）直射阴影：
// 用于 Web Mid、移动 Mid、桌面 Low，省去 4-tap 手动双线性或 2 张 LINEAR 图采样。
float terrain_horizon_direct_from_packed_nearest(vec2 uv, vec3 light_dir) {
	if (!terrain_horizon_tex_bound || terrain_horizon_strength <= 0.0) {
		return 1.0;
	}
	vec2 sun_xy = light_dir.xy;
	float sun_h_len = length(sun_xy);
	if (sun_h_len <= 1e-4) {
		return 1.0;
	}
	sun_xy /= sun_h_len;
	float angle = atan(sun_xy.y, sun_xy.x);
	if (angle < 0.0) {
		angle += TERRAIN_HORIZON_TAU;
	}
	float sector = angle / TERRAIN_HORIZON_OCTANT;
	vec4 packed = visual_sample_horizon(uv);
	float horizon_angle = horizon_angle_from_packed(packed, sector);
	return terrain_horizon_visibility_at_angle(light_dir, sun_h_len, horizon_angle);
}

TerrainHorizonSample terrain_horizon_sample_nearest_packed(vec2 uv, vec3 light_dir) {
	TerrainHorizonSample s;
#ifdef PK_WEB_SURFACE_HORIZON
	s.direct_visibility = terrain_horizon_web_visibility(uv, light_dir);
#else
	s.direct_visibility = terrain_horizon_direct_from_packed_nearest(uv, light_dir);
#endif
	s.sky_visibility = 1.0;
	s.bent_normal = vec3(0.0, 0.0, 1.0);
	s.nearest_packed = vec4(0.0);
	s.has_data = false;
#ifdef PK_HAS_GI_SKY_TEX
	if (gi_sky_tex_bound && gi_ao_strength > 0.0) {
		terrain_horizon_apply_gi_sky_tex(uv, s);
	}
#endif
	return s;
}

// ─── 兼容入口 ───────────────────────────────────────────────────────────
// 只需要直射遮蔽的 caller（water debug view 等）继续用这个；主 BRDF 路径应改用
// sample_terrain_horizon 一次拿全三个量，避免同一 uv 采两遍 horizon。
float terrain_horizon_direct_visibility(vec2 uv, vec3 light_dir) {
#if defined(PK_WEB_SURFACE_HORIZON)
	return terrain_horizon_web_visibility(uv, light_dir);
#elif defined(MOBILE_QUALITY_LOW) && !defined(PK_WEB_HORIZON)
	return 1.0;
#elif (defined(MOBILE_QUALITY_MID) || defined(MOBILE_QUALITY_HIGH)) && !defined(PK_WEB_HORIZON)
	return terrain_horizon_direct_from_packed_nearest(uv, light_dir);
#else
	#if defined(PK_WEB_HORIZON)
	if (!terrain_horizon_tex_bound || visual_quality <= 0 || terrain_horizon_strength <= 0.0) {
		return 1.0;
	}
	if (visual_quality == 1) {
		return terrain_horizon_direct_from_packed_nearest(uv, light_dir);
	}
	#else
	if (!terrain_horizon_tex_bound || terrain_horizon_strength <= 0.0) {
		return 1.0;
	}
	if (visual_quality <= 0) {
		return terrain_horizon_direct_from_packed_nearest(uv, light_dir);
	}
	#endif
	#ifdef PK_HAS_HORIZON_DIR_TEX
	if (horizon_dir_tex_bound) {
		return terrain_horizon_direct_from_dir_tex(uv, light_dir);
	}
	#endif
	return sample_terrain_horizon(uv, light_dir).direct_visibility;
#endif
}

// 档位门控后的完整入口：
//   - 移动 LOW：无直射阴影、无 GI
//   - Web LOW：无直射阴影，保留 gi_sky AO/bent normal
//   - Web MID/HIGH：与水面共用 surface array 的方向角层；缺层时两侧直射可见度为 1
//   - 原生逐片元回退：移动 MID / 桌面 LOW 用 packed 最近邻，高档优先用 LINEAR 方向遮蔽图
TerrainHorizonSample terrain_horizon_evaluate(vec2 uv, vec3 light_dir) {
#if defined(MOBILE_QUALITY_LOW) && !defined(PK_WEB_HORIZON)
	TerrainHorizonSample neutral;
	neutral.direct_visibility = 1.0;
	neutral.sky_visibility = 1.0;
	neutral.bent_normal = vec3(0.0, 0.0, 1.0);
	neutral.nearest_packed = vec4(0.0);
	neutral.has_data = false;
	return neutral;
#elif (defined(MOBILE_QUALITY_MID) || defined(MOBILE_QUALITY_HIGH)) && !defined(PK_WEB_HORIZON)
	return terrain_horizon_sample_nearest_packed(uv, light_dir);
#else
	#if defined(PK_WEB_HORIZON)
	if (visual_quality <= 0) {
		TerrainHorizonSample web_low;
		web_low.direct_visibility = 1.0;
		web_low.sky_visibility = 1.0;
		web_low.bent_normal = vec3(0.0, 0.0, 1.0);
		web_low.nearest_packed = vec4(0.0);
		web_low.has_data = false;
#ifdef PK_HAS_GI_SKY_TEX
		if (gi_sky_tex_bound && gi_ao_strength > 0.0) {
			terrain_horizon_apply_gi_sky_tex(uv, web_low);
		}
#endif
		return web_low;
	}
	#else
	if (visual_quality <= 0) {
		return terrain_horizon_sample_nearest_packed(uv, light_dir);
	}
	#endif
#if defined(PK_WEB_HORIZON) && defined(PK_WEB_LAND_LOW_MID)
	return terrain_horizon_sample_nearest_packed(uv, light_dir);
#else
#ifdef PK_WEB_HORIZON
	if (visual_quality == 1) {
		return terrain_horizon_sample_nearest_packed(uv, light_dir);
	}
#endif
	TerrainHorizonSample s = sample_terrain_horizon(uv, light_dir);
	if (terrain_horizon_strength <= 0.0) {
		s.direct_visibility = 1.0;
	}
	return s;
#endif
#endif
}

// 仅做 1 次 gi_sky LINEAR 采样拿 sky_visibility 与 bent_normal（配合共享 world_lighting_tex
// 快路径使用）；direct_visibility 置 1.0，移动端 LOW 非 Web 仍返回中性。
TerrainHorizonSample terrain_horizon_sample_gi_sky_only(vec2 uv) {
	TerrainHorizonSample result;
	result.direct_visibility = 1.0;
	result.sky_visibility = 1.0;
	result.bent_normal = vec3(0.0, 0.0, 1.0);
	result.nearest_packed = vec4(0.0);
	result.has_data = false;
#if defined(MOBILE_QUALITY_LOW) && !defined(PK_WEB_HORIZON)
	return result;
#else
	result.has_data = true;
#ifdef PK_HAS_GI_SKY_TEX
	if (gi_sky_tex_bound && terrain_horizon_sky_enabled()) {
		terrain_horizon_apply_gi_sky_tex(uv, result);
	}
#endif
	return result;
#endif
}

// 倾斜法线修正：完整 GTAO 内积分需要在每个扇区做法线投影，代价偏高。这里用 bent normal
// 与几何法线的夹角做一次余弦加权近似，gi_normal_floor 防止陡坡被过度压暗。
//
// 这是**二阶修正，必须保持轻微**。方向性本身已经由 sky_sh_ambient_brdf 沿 bent normal
// 查天光完成了；这里再乘一次同源的方向项属于重复计入。更要命的是传进来的几何法线含有
// 逐 texel 的细节与微噪扰动，而 bent normal 是 4-bit × 8 扇区的量化量，两者点乘会在像素
// 频率上剧烈摆动——floor 定得低（早期 0.55）时这一项单独就能制造近 45% 的亮度噪声，
// 是"很碎"的主因。默认把 floor 抬到 0.85，只留一点陡坡的层次。
float terrain_horizon_apply_normal(float sky_visibility, vec3 geometric_normal, vec3 bent_normal) {
	if (gi_normal_floor >= 1.0) {
		return clamp(sky_visibility, 0.0, 1.0);
	}
	float align = clamp(dot(normalize(geometric_normal), normalize(bent_normal)), 0.0, 1.0);
	return clamp(sky_visibility * mix(gi_normal_floor, 1.0, align), 0.0, 1.0);
}

#endif // VT_USE_HORIZON
