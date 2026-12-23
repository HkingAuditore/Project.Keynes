// water_pipeline.gdshaderinc
// ─────────────────────────────────────────────────────────────────────────
// 职责（What）
//   水面渲染管线。按 PBR-ish SurfaceParams 组织：
//     base surface (12 阶段 helper) → overlay surface (shore halo + foam + ice)
//     → shade via evaluate_brdf (BRDF 共用) → apply_water_specials (caustics/sparkle/fresnel)
//
// 调用方（Who）
//   - world_map.gdshader fragment() 在 is_water 分支调用 render_water_pipeline。
//
// 依赖（Why）
//   uniforms / material_constants / common_noise / height / biome_color /
//   weather_front / water / hillshade_tod / surface_params / shore_common / brdf。
//
// 性能（Cost）
//   LOW 不查副格；MID/HIGH 复用地形边界距离/副格纹理。桌面端另保留
//   3×3 water-biome 邻域，移动端不执行该 9-tap。海冰来自 fragment 入口的 dyn_lut.a。
//   [cell-field 2026-11-18] PK_CELL_FIELD 下这三条全换来源：水型软权重 / 水深插值 /
//   岸线与湖岸都改由「三格解析场 + cell_table」给出（方案 §2.3 / §3.7 / §3.8），
//   compute_lake_shore_proxy、water_biome_weights、water_depth_tex 采样全部编译掉。
//   apply_water_specials 在 day_night_enabled 关时保留当地正午日照。
// ─────────────────────────────────────────────────────────────────────────


// ═══════════════════════════════════════════════════════════════════════
// [water-optical-overhaul 2026-12-01] 编译期光学档位
//   PK_WATER_OPTICS_FULL : 桌面端（Heightmap Refraction + 烘焙海床法线 +
//                          双层干涉焦散 + 轻度色散 + Linear Beer-Lambert）
//   PK_WATER_OPTICS_MID  : 移动 HIGH（轻量海底纹理折射 + Linear Beer-Lambert，
//                          不增加 height/normal/noise 采样，无焦散/沙纹/珊瑚斑点）
//   PK_WATER_OPTICS_BASE : 移动 LOW/MID（纯 ALU Beer-Lambert，0 额外采样）
// ═══════════════════════════════════════════════════════════════════════
#if defined(PK_QUALITY_DESKTOP)
#define PK_WATER_OPTICS_FULL
#elif defined(PK_MOBILE_HIGH_SLIM)
#define PK_WATER_OPTICS_MID
#else
#define PK_WATER_OPTICS_BASE
#endif

// ═══════════════════════════════════════════════════════════════════════
// SEA 0: 容器 struct —— 在 base surface helper 之间携带状态
// ═══════════════════════════════════════════════════════════════════════
//   把 compute_water_base_surface 内部的 working state 显式化，避免每个 helper
//   传 10+ 参数。所有分量在调度器中只构造一次。
// ─────────────────────────────────────────────────────────────────────
struct WaterStageCtx {
	int   biome;
	int   secondary_biome;
	float edge_mix;
	float elev;
	vec2  wp;            // 原 world position（不带 warp）
	vec2  wpw;           // 经共享像素噪声轻域扭曲后的 world position（波形/水色共用）
	vec2  uv;
	vec4  scals;
	float lat_signed;
	float current_temp;
	vec2  ocean_current_v;
	vec2  wind_v;
	int   quality;
	int   detail_oct;
	float depth_t;       // 1 - elev/sea_level
	float offshore;      // 邻域离岸度 [0,1]
	float offshore_depth;// 综合离岸 + depth_t
	float deep_layer_w;
	float lake_shore_w;  // shader 端湖岸近似 SDF：1=靠岸，0=湖心
	float lake_depth_proxy; // 湖泊没有海平面深度，使用湖岸距离近似深浅
	float ice_frac;      // 海冰浓度（dyn_atlas_smooth.a；fragment 入口已采样，避免冗余 sample）
	vec4  water_depth_px; // water_depth 一次采样：R 深度，GBA 烘焙湖/礁/海藻权重
	vec4  pixel_noise;    // fragment 入口的静态像素噪声（R raw，GBA 2/3/4 octave fBM）
	// [water-noise-reuse 2026-06-29] 共享低频 fbm：原 base_ripple/calm_brightness（~0.006~0.008）
	// 与 deep_ripple/calm_tint（~0.0038~0.0039）各自独立采样，频率几乎一致 → 合并成两层共享噪声，
	// 全 desktop 路径下省 2 个 fbm(2-oct)/像素。ctx 构造时算一次，多个 helper 复用。
	float macro_lf;      // 低频共享（base_ripple + calm_brightness）
	float macro_vlf;     // 极低频共享（deep_ripple + calm_tint）
	// [water-optical-overhaul 2026-12-01] 前置波面几何 + 折射 + 光照门控状态
	vec3  N_water;
	vec2  N_refract_xy;
	float wave_h;
	float wave_amp_scale;
	float ice_free;
	bool  waves_on;
	vec3  sun_dir_px;
	float pixel_night;
	float direct_shadow;
	vec2  wp_refract;
	vec2  uv_refract;
	vec2  uv_shadow_refract;
	float refracted_elev;
	float refracted_depth;
	float refracted_bed_ndotl;
#ifdef PK_CELL_FIELD
	// [cell-field 2026-11-18] 解析格界数据包（方案 §2.3 / §3.7）：world_map 的 SETUP 算
	// **一次**后透传下来，水面管线内部不再重算（重算等于把 §3.8 的预算翻倍）。
	//   field / fcls0..2 ：三格 offset 坐标、锐化权重 w、原始权重 w_raw 与三格 class
	//   shore_gap        ：到最近陆地格的 gap（三格都是水 ⇒ 1e3，见 shore_common）
	//   shore_dist_wu    ：岸距（世界单位）= 0.5·shore_gap·hex_size ⇒ 桌面 / 移动同宽
	HexCellField field;
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
	float water_depth;
#endif
	vec4 fcls0;
	vec4 fcls1;
	vec4 fcls2;
	float shore_gap;
	float shore_dist_wu;
#endif
};

// 软权重 + 派生标量
struct WaterWeights {
	float w_lake;
	float w_reef;
	float w_kelp;
	float w_ice;
	float open_ocean_w;
};

float water_static_type_mix(
		int primary_biome,
		int secondary_biome,
		float edge_mix,
		int target_biome) {
	float primary_w = (primary_biome == target_biome) ? 1.0 : 0.0;
	float secondary_w = (secondary_biome == target_biome) ? 1.0 : 0.0;
	return mix(primary_w, secondary_w, clamp(edge_mix, 0.0, 0.5));
}

float water_ctx_type_mix(WaterStageCtx ctx, int target_biome) {
	return water_static_type_mix(ctx.biome, ctx.secondary_biome, ctx.edge_mix, target_biome);
}

vec4 water_ctx_special_weights(WaterStageCtx ctx) {
	return vec4(
		water_ctx_type_mix(ctx, B_LAKE),
		water_ctx_type_mix(ctx, B_REEF),
		water_ctx_type_mix(ctx, B_KELP),
		water_ctx_type_mix(ctx, B_SEA_ICE));
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.0: SurfaceParams 构造器（材质参数装配）
// ═══════════════════════════════════════════════════════════════════════
//   把 base color + normal + biome 派生 roughness/metallic/ao。
//
//   注：相比 v9 关键改动 —— LAKE 不再 max(gloss_eff, 72.0) 绕过 roughness，
//   而是在 build_water_normal_and_calm 里直接给 LAKE 写入更小的 roughness
//   (~0.12)，让 BRDF 自然得到锐利高光，去掉 land/water spec 双路径分叉。
// ─────────────────────────────────────────────────────────────────────
SurfaceParams make_water_surface_params(
		vec3 base_color,
		vec3 normal,
		int biome,
		float w_ice,
		float w_lake,
		float w_reef,
		float w_kelp) {
	// [sea-ice-render-source-unify 阶段 A] 海冰 roughness 完全由 w_ice 连续驱动，
	// 不再依赖 biome == B_SEA_ICE 硬切换。w_ice 来自 dyn_atlas_smooth.a 的连续
	// sea_ice_fraction，与 UI/info_panel 同源；biome 仍按其他类型（lake/reef/kelp）
	// 决定基础粗糙度，海冰 mix 走 w_ice 路径。
	// [cylindrical-earth-daylight] 顶视正交相机下，所有平静水面共享法线 +Z、视线 +Z，
	// 太阳高悬时整片洋面同时命中 GGX 镜面峰值；roughness 过低 → D_GGX 爆炸 → 向阳侧海面
	// 整体过曝发白（也是此前"快进闪瞎眼"的同源现象）。这里抬高基础粗糙度，让顶视镜面退化为
	// 柔和高光、露出深海蓝；细碎波光由独立 sparkle special 负责，不依赖镜面尖峰。
	// [水面反射增强 2026-06-25] 整体下调水体粗糙度，让海面反射更强、细节更丰富（用户反馈
	// 水体表现偏弱）。配合 water.gdshaderinc 的法线去条纹 + fbm 碎波，低粗糙度产生的高光会
	// 被打散的法线散成粼粼波光而非一整片镜面发白；sparkle special 同步收敛防过曝。
	//   base 0.38→0.30 / lake 0.20→0.15 / reef 0.46→0.36 / kelp 0.56→0.48
	float roughness = 0.30;
	roughness = mix(roughness, 0.15, clamp(w_lake, 0.0, 1.0));
	roughness = mix(roughness, 0.36, clamp(w_reef, 0.0, 1.0));
	roughness = mix(roughness, 0.48, clamp(w_kelp, 0.0, 1.0));
	// [海冰反射 2026-06-25] 海冰是结晶冰面，应有明显镜面/菲涅尔反射：roughness 目标 0.34→0.15，
	// 让 GGX 高光与天空菲涅尔在冰面上聚出清亮反光，区别于哑光积雪。
	roughness = mix(roughness, 0.15, clamp(w_ice, 0.0, 1.0));
	roughness = mix(roughness, 0.50, clamp(w_kelp * 0.35, 0.0, 1.0));
	// [terrain-gi 2026-07-31] 与陆地同源：地形级遮蔽交给 sky visibility，这里只保留
	// 水体自身的局部遮蔽（湖/冰面轻微压暗）。峡谷湖与近岸水域因此也会被两侧山体遮蔽。
	float ao = gi_lut_bound ? 1.0 : mix(0.98, 1.0, clamp(normal.z, 0.0, 1.0));
	ao = mix(ao, 0.96, clamp(w_lake * 0.25 + w_ice * 0.35, 0.0, 1.0));

	// metallic：水默认非金属；冰盖区给一点金属感（菲涅尔更明显）。
	// [海冰反射 2026-06-25] 冰的金属感系数略抬（DEFAULT_METALLIC_ICE 0.05），配合低 roughness
	// 让冰面 F0 上移、掠射反射更突出。
	float metallic = mix(DEFAULT_METALLIC_WATER, DEFAULT_METALLIC_ICE, clamp(w_ice, 0.0, 1.0));
	return make_surface_params(base_color, normal, roughness, metallic, ao);
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.0b: compute_lake_shore_proxy —— 基于 biome 邻域的湖岸近似 SDF
// ═══════════════════════════════════════════════════════════════════════
// 真正的 lake SDF 目前没有由 baker 输出。这里用 map_index_atlas 多半径采样估算：
// 当前湖像素附近若出现非湖 biome，则认为靠岸；越靠近岸边权重越高。
// 它只服务 LAKE 的颜色/透底/halo，避免继续把 sea_level 当湖泊水位线。
// [cell-field 2026-11-18] PK_CELL_FIELD 下整函数删除（方案 §2.3 / §3.7）：解析岸距
// （三格 gap → 世界单位）在 gap ≤ 0.86 内是**精确**的，见 compute_offshore_depth 的
// 场函数分支。顺带修掉一个隐性 bug：本函数的探测半径以**纹素**为单位（o ≤ 3），
// 桌面索引图 1024 探 ≈ 7 wu、移动端 512 探 ≈ 14 wu ⇒ 同一份代码湖岸晕染宽度差一倍。
// ─────────────────────────────────────────────────────────────────────
#ifndef PK_CELL_FIELD
float compute_lake_shore_proxy(vec2 uv, int quality) {
	vec2 tx = 1.0 / derived_resolution;
#if defined(PK_MOBILE_ANY) || defined(PK_MOBILE_HIGH_SLIM)
	float edge_cnt = 0.0;
	edge_cnt += (int(visual_sample_map_index(uv + vec2(tx.x, 0.0)).r * 255.0 + 0.5) == B_LAKE) ? 0.0 : 1.0;
	edge_cnt += (int(visual_sample_map_index(uv - vec2(tx.x, 0.0)).r * 255.0 + 0.5) == B_LAKE) ? 0.0 : 1.0;
	edge_cnt += (int(visual_sample_map_index(uv + vec2(0.0, tx.y)).r * 255.0 + 0.5) == B_LAKE) ? 0.0 : 1.0;
	edge_cnt += (int(visual_sample_map_index(uv - vec2(0.0, tx.y)).r * 255.0 + 0.5) == B_LAKE) ? 0.0 : 1.0;
	return clamp(smoothstep(0.05, 0.55, edge_cnt * 0.25), 0.0, 1.0);
#else
	float near_cnt = 0.0;
	float near_total = 0.0;
	float mid_cnt = 0.0;
	float mid_total = 0.0;
	float far_cnt = 0.0;
	float far_total = 0.0;

	for (int oy = -1; oy <= 1; oy++) {
		for (int ox = -1; ox <= 1; ox++) {
			if (ox == 0 && oy == 0) {
				continue;
			}
			bool is_diag = (ox != 0) && (oy != 0);
			if (quality <= 0 && is_diag) {
				continue;
			}
			vec2 o = vec2(float(ox), float(oy));
			int b = int(visual_sample_map_index(uv + o * tx).r * 255.0 + 0.5);
			float edge = (b == B_LAKE) ? 0.0 : 1.0;
			float sw = 1.0 - 0.18 * clamp(length(o), 0.0, 1.41421356);
			near_cnt += edge * sw;
			near_total += sw;
		}
	}

	for (int i = 0; i < 4; i++) {
		vec2 o = vec2(0.0, -2.0);
		if (i == 0) {
			o = vec2(2.0, 0.0);
		} else if (i == 1) {
			o = vec2(-2.0, 0.0);
		} else if (i == 2) {
			o = vec2(0.0, 2.0);
		}
		int b = int(visual_sample_map_index(uv + o * tx).r * 255.0 + 0.5);
		mid_cnt += (b == B_LAKE) ? 0.0 : 1.0;
		mid_total += 1.0;
	}

	if (quality >= 2) {
		for (int i = 0; i < 4; i++) {
			vec2 o = vec2(0.0, -3.0);
			if (i == 0) {
				o = vec2(3.0, 0.0);
			} else if (i == 1) {
				o = vec2(-3.0, 0.0);
			} else if (i == 2) {
				o = vec2(0.0, 3.0);
			}
			int b = int(visual_sample_map_index(uv + o * tx).r * 255.0 + 0.5);
			far_cnt += (b == B_LAKE) ? 0.0 : 1.0;
			far_total += 1.0;
		}
	}

	float near_t = near_cnt / max(near_total, 1.0);
	float mid_t = mid_cnt / max(mid_total, 1.0);
	float far_t = far_cnt / max(far_total, 1.0);
	float shore = smoothstep(0.05, 0.34, near_t) * 0.78
			+ smoothstep(0.10, 0.42, mid_t) * 0.34
			+ smoothstep(0.12, 0.50, far_t) * 0.18;
	return clamp(shore, 0.0, 1.0);
#endif
}
#endif // PK_CELL_FIELD


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.1: compute_offshore_depth ——离岸度 + 深度梯度准备
// ═══════════════════════════════════════════════════════════════════════
//   从 5×5（quality≥1）/ 3×3 邻域采高度图，统计 deep_cnt，得到 offshore；
//   并合并 depth_t = 1 - elev/sea_level，得到 offshore_depth。
// ─────────────────────────────────────────────────────────────────────
void compute_offshore_depth(inout WaterStageCtx ctx) {
#ifdef PK_CELL_FIELD
	// [cell-field 2026-11-18] 水深改由 cell_table layer2.g 提供（方案 §2.3 / §3.3）：
	//   ① 8bit 精度与今天 surface array layer5.B 完全相同（同一份 C++ per-cell 深度）；
	//   ② 三格按 **w_raw** 插值（连续量，§3.3）⇒ 跨格界不再有"逐格常量"的色阶；
	//   ③ LOW 档只读主导格（1 次 texelFetch，§3.8 的 LOW 行）；两项都是常数采样次数，
	//      不出现"权重 > 0 才采"的分支（§3.9 第 2 条）。
	// water_depth_tex 数组在 PK 变体里不再采样 —— 采样槽由 cell_table 顶掉。
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
	float wd = ctx.water_depth;
#else
	float wd = pk_cell_aux_at(ctx.field.c0).g * ctx.field.w_raw.x
			+ pk_cell_aux_at(ctx.field.c1).g * ctx.field.w_raw.y
			+ pk_cell_aux_at(ctx.field.c2).g * ctx.field.w_raw.z;
#endif
	float depth_signal = wd;
#if !defined(PK_QUALITY_LOW)
	// 海深优先用连续高程反推（公式与下面 water_depth 分支逐字相同，只换数据来源）。
	float continuous_sea_depth = 1.0 - clamp(ctx.elev / max(sea_level, 0.001), 0.0, 1.0);
	float lake_depth_blend_w = water_ctx_type_mix(ctx, B_LAKE);
	depth_signal = mix(continuous_sea_depth, wd, lake_depth_blend_w);
#endif
	ctx.depth_t = depth_signal;
	ctx.offshore = depth_signal;
	ctx.offshore_depth = depth_signal;
	ctx.deep_layer_w = smoothstep(0.36, 1.0, depth_signal);
	// 湖岸（1=靠岸 → 0=湖心）改**解析岸距**：宽度 = PK_SHORE_BAND_HEX · hex_size（世界单位）
	// ⇒ 桌面索引图 1024 与移动端 512 得到完全相同的宽度（旧 compute_lake_shore_proxy 差 2×）。
	float lake_type_w = water_ctx_type_mix(ctx, B_LAKE);
	ctx.lake_shore_w = lake_type_w
			* (1.0 - smoothstep(0.0, PK_SHORE_BAND_HEX * hex_size, ctx.shore_dist_wu));
	ctx.lake_depth_proxy = mix(depth_signal, wd, lake_type_w);
	return;
#else
	// [water-depth-tex 2026-06-26] 快速路径：优先用 C++ 烘焙好的统一水深图（海/湖一张 R8）。
	// 每水像素仅 1 次采样，取代下方"海洋 5×5/plus height 邻域 + compute_lake_shore_proxy 的
	// 16× biome 多半径"两套估算。湖泊深浅、海洋大陆架→深渊全部来自 C++ 真实 per-cell 深度。
#ifdef VT_USE_WATER_DEPTH
	if (has_water_depth_tex) {
		float wd = ctx.water_depth_px.r;
		float depth_signal = wd;
#if !defined(PK_QUALITY_LOW)
		// The baked R8 is cell-owned. For ordinary sea water, height_tex already
		// carries continuous barycentric elevation, so deriving depth from it removes
		// the remaining cell plateau at zero extra texture cost. Lakes retain their
		// basin-size-aware baked depth and blend to it through the same edge field.
		float continuous_sea_depth = 1.0 - clamp(ctx.elev / max(sea_level, 0.001), 0.0, 1.0);
		float lake_depth_blend_w = water_ctx_type_mix(ctx, B_LAKE);
		depth_signal = mix(continuous_sea_depth, wd, lake_depth_blend_w);
#endif
		ctx.depth_t = depth_signal;
		ctx.offshore = depth_signal;
		ctx.offshore_depth = depth_signal;
		ctx.deep_layer_w = smoothstep(0.36, 1.0, depth_signal);
		// 湖岸近似（1=靠岸→0=湖心）由水深反推，免去多半径 biome 采样；非湖为 0。
		float lake_type_w = water_ctx_type_mix(ctx, B_LAKE);
		ctx.lake_shore_w = lake_type_w * clamp(1.0 - smoothstep(0.0, 0.45, wd), 0.0, 1.0);
		ctx.lake_depth_proxy = mix(depth_signal, wd, lake_type_w);
		return;
	}
#endif
	// [pk-web-texture-budget] water_depth tile 已裁掉时，无条件走下方运行期邻域估算
	// （旧存档/未 rebake 时本就走这条路径，是已验证过的完整回退，非临时代码）。
	vec2 tx = 1.0 / hm_resolution;
	float deep_cnt = 0.0;
	// 60 FPS 优化：mobile 全档位直接用已有 ctx.elev 判断海陆，0 个额外 sample。
	// Desktop：原 5×5 / 3×3 邻域 runtime if 路径不动
#if defined(PK_MOBILE_ANY) || defined(PK_MOBILE_HIGH_SLIM)
	// 移动端全档位（含 HIGH）裁掉 3x3 高度邻域循环采样，直接用中心高程。
	ctx.offshore = step(ctx.elev, sea_level - 0.02);
#else
	// Desktop：q2 用 3x3，q1 用 plus pattern，q0 直接用中心高度。
	if (ctx.quality >= 2) {
		for (int oy = -1; oy <= 1; oy++) {
			for (int ox = -1; ox <= 1; ox++) {
				float eh = decode_height_rg8(ctx.uv + vec2(float(ox), float(oy)) * tx);
				deep_cnt += step(eh, sea_level - 0.02);
			}
		}
		ctx.offshore = clamp(deep_cnt / 9.0, 0.0, 1.0);
	} else if (ctx.quality >= 1) {
		float c = ctx.elev;
		float l = decode_height_rg8(ctx.uv + vec2(-tx.x, 0.0));
		float r = decode_height_rg8(ctx.uv + vec2( tx.x, 0.0));
		float u = decode_height_rg8(ctx.uv + vec2(0.0, -tx.y));
		float d = decode_height_rg8(ctx.uv + vec2(0.0,  tx.y));
		deep_cnt = step(c, sea_level - 0.02) + step(l, sea_level - 0.02)
				+ step(r, sea_level - 0.02) + step(u, sea_level - 0.02)
				+ step(d, sea_level - 0.02);
		ctx.offshore = clamp(deep_cnt / 5.0, 0.0, 1.0);
	} else {
		ctx.offshore = step(ctx.elev, sea_level - 0.02);
	}
#endif
	ctx.depth_t = 1.0 - clamp(ctx.elev / max(sea_level, 0.001), 0.0, 1.0);
	// [需求2 2026-06-25] 让真实海底高程（bathymetry）主导海洋深浅着色，避免开阔水域因
	// offshore 邻域计数饱和成 1.0 而整片均一。原 offshore*0.68 + depth_t*0.32 → 现在
	// 反过来以 depth_t 为主（0.66），offshore 仅作"是否远离海岸"的辅助门控（0.34）。
	ctx.offshore_depth = clamp(ctx.offshore * 0.34 + smoothstep(0.00, 0.95, ctx.depth_t) * 0.66, 0.0, 1.0);
	ctx.deep_layer_w = smoothstep(0.36, 1.0, ctx.offshore_depth);
	ctx.lake_shore_w = (ctx.biome == B_LAKE) ? compute_lake_shore_proxy(ctx.uv, ctx.quality) : 0.0;
	ctx.lake_depth_proxy = (ctx.biome == B_LAKE)
			? (1.0 - ctx.lake_shore_w)
			: ctx.offshore_depth;
	if (ctx.biome == B_LAKE) {
		// [需求2 2026-06-25] 湖泊深浅引入真实高程：湖盆海拔越低（低于参考水线越多）越深，
		// 与岸距代理(lake_shore_w)各占一半，让大湖中央不再均一色；高山湖(海拔偏高)自然
		// 退化为浅清色。lake_bathy ∈ [0,1]：sea_level+0.08 处为 0(浅)，低 0.42 处为 1(深)。
		float lake_bathy = clamp((sea_level + 0.08 - ctx.elev) / 0.42, 0.0, 1.0);
		float lake_depth_combined = clamp((1.0 - ctx.lake_shore_w) * 0.55 + lake_bathy * 0.45, 0.0, 1.0);
		ctx.lake_depth_proxy = lake_depth_combined;
		ctx.offshore_depth = mix(0.10, 0.80, smoothstep(0.0, 1.0, lake_depth_combined));
		ctx.deep_layer_w = smoothstep(0.36, 1.0, ctx.offshore_depth);
	}
#endif // PK_CELL_FIELD
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.2: apply_water_depth_gradient —— 三段离岸色 + lagoon lift
// ═══════════════════════════════════════════════════════════════════════
//   用 water_depth_gradient 替换旧的三段 if，得到统一深浅梯度底色；
//   浅水区给 lagoon 偏青提亮。
// ─────────────────────────────────────────────────────────────────────
vec3 apply_water_depth_gradient(vec3 col, WaterStageCtx ctx) {
	vec3 tier_color = water_depth_gradient(ctx.refracted_depth, ctx.refracted_elev);
	float water_fill_w = smoothstep(0.02, 0.92, 0.42 + ctx.refracted_depth * 0.48);
	col = mix(col, tier_color, water_fill_w);
	float lagoon_lift = 1.0 - smoothstep(0.08, 0.56, ctx.refracted_depth);
	col = mix(col, col * vec3(0.93, 1.04, 1.04), lagoon_lift * 0.10);
#if defined(PK_WATER_OPTICS_FULL) && defined(VT_USE_TERRAIN_NORMAL)
	// 用已折射采样的水下烘焙粗法线给中深海沟壑/海脊叠加柔和立体明暗（避开近岸 2 格的
	// BFS 大陆架折角，避免在海岸/海洋交界处勾出明暗棱线）。
	if (water_seabed_normal_strength > 0.001 && ctx.refracted_depth < 0.78) {
		float bathy_relief_w = smoothstep(0.18, 0.42, ctx.refracted_depth)
				* (1.0 - smoothstep(0.48, 0.78, ctx.refracted_depth));
		col *= mix(1.0, mix(0.93, 1.07, ctx.refracted_bed_ndotl), bathy_relief_w * 0.40);
	}
#endif
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.3: apply_global_water_ripple —— 全局低频水色起伏
// ═══════════════════════════════════════════════════════════════════════
//   所有水体共享同一层 ripple，边界无感；deep_layer_w 控制深海额外色温。
//   visual_quality≥1 时叠加慢速 color_block（cartoon 强调）。
// ─────────────────────────────────────────────────────────────────────
vec3 apply_global_water_ripple(vec3 col, WaterStageCtx ctx) {
	// 60 FPS 优化（2026-06-15）：mobile 三档变体
// LOW: 完全跳过（0 extra sample）→ 海面纯色
// MID/HIGH: 复用入口的预烘噪声包
// Desktop: 深海色块同样复用入口噪声包，不额外采样
#if !defined(PK_MOBILE_ANY)
	// [water-noise-reuse 2026-06-29] 复用 ctx.macro_lf（与 calm_brightness 同源），不再单独采样。
	col *= 1.0 + (ctx.macro_lf - 0.5) * mix(0.050, 0.082, ctx.deep_layer_w);
#endif
	vec3 cartoon_chroma = mix(vec3(0.78, 1.20, 1.18), vec3(0.70, 0.96, 1.38),
								smoothstep(0.12, 1.0, ctx.offshore_depth));
	col *= mix(vec3(1.0), cartoon_chroma, water_cartoon_color_strength * 0.26);
	// deep_ripple + color_block 仅 desktop 跑
#if !defined(MOBILE_QUALITY_LOW) && !defined(MOBILE_QUALITY_MID) && !defined(MOBILE_QUALITY_HIGH)
	// [water-noise-reuse 2026-06-29] 复用 ctx.macro_vlf（与 calm_tint 同源）。
	vec3 deep_variation = mix(vec3(0.92, 1.03, 1.14), vec3(1.08, 0.94, 1.05), ctx.macro_vlf);
	col *= mix(vec3(1.0), deep_variation, ctx.deep_layer_w * 0.115);
	if (water_cartoon_color_strength > 0.001) {
		float color_block = ctx.macro_vlf;
		vec3 block_tint = mix(vec3(0.80, 1.16, 1.15), vec3(0.92, 0.93, 1.24), color_block);
		col *= mix(vec3(1.0), block_tint, water_cartoon_color_strength * mix(0.10, 0.18, ctx.deep_layer_w));
	}
#endif
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.4: compute_water_biome_weights —— biome 软权重
// ═══════════════════════════════════════════════════════════════════════
//   3×3 邻域 + radius-aware smoothstep + 海冰 atlas 滞后；special_sum 归一。
//   返回 WaterWeights：lake/reef/kelp/ice + open_ocean_w（深海占比）。
// ─────────────────────────────────────────────────────────────────────
WaterWeights compute_water_biome_weights(WaterStageCtx ctx) {
	WaterWeights ww;
	vec4 bw;
	vec4 edge_bw = water_ctx_special_weights(ctx);
	float water_boundary_softness = clamp(water_biome_blend_radius / 2.2, 0.0, 1.0);
	// 移动端用距离场主/副格直接权重，不执行桌面端 3×3 邻域（省 9 sample）。
#if defined(MOBILE_QUALITY_LOW) || defined(MOBILE_QUALITY_MID) || defined(MOBILE_QUALITY_HIGH)
	bw = edge_bw;
#else
#ifdef PK_CELL_FIELD
	// [cell-field 2026-11-18] 水体类别软权重使用未锐化的重心坐标 w_raw（只对水格分量归一），
	// 避免先经过 field.w 锐化再被 blend_full=0.56 单侧压缩成窄硬边；贴岸时陆地格不稀释水体权重。
	vec3 water_w_raw = vec3(
		terrain_static_biome_is_water(int(ctx.fcls0.r * 255.0 + 0.5)) ? ctx.field.w_raw.x : 0.0,
		terrain_static_biome_is_water(int(ctx.fcls1.r * 255.0 + 0.5)) ? ctx.field.w_raw.y : 0.0,
		terrain_static_biome_is_water(int(ctx.fcls2.r * 255.0 + 0.5)) ? ctx.field.w_raw.z : 0.0);
	water_w_raw /= max(water_w_raw.x + water_w_raw.y + water_w_raw.z, 1e-4);
	bw = water_biome_weights_field(water_w_raw, ctx.fcls0, ctx.fcls1, ctx.fcls2);
#else
	// Desktop：保留 radius-aware 3×3 邻域采样
	if (water_biome_blend_radius > 0.001) {
#ifdef PK_TERRAIN_STATIC_BAKED
		// 3×3 软权重已按默认足迹半径烘焙进 water_depth.gba（1 次采样替代 9 次）。
		if (terrain_static_baked) {
			bw = vec4(ctx.water_depth_px.gba, 0.0);
		} else
#endif
		{
			float blend_radius_eff = water_biome_blend_radius * mix(1.0, 1.45, water_transition_softness);
			bw = water_biome_weights(ctx.uv, 1.0 / derived_resolution, blend_radius_eff);
		}
	} else {
		bw = vec4(
			ctx.biome == B_LAKE    ? 1.0 : 0.0,
			ctx.biome == B_REEF    ? 1.0 : 0.0,
			ctx.biome == B_KELP    ? 1.0 : 0.0,
			0.0
		);
	}
	// At the nearest primary/secondary edge, anchor the broad 3x3 estimate to
	// the exact distance-field pair. This keeps desktop's wide water transition
	// while making both sides converge to the same 50/50 boundary value.
	bw = mix(bw, edge_bw, clamp(ctx.edge_mix * 2.0, 0.0, 1.0));
#endif // PK_CELL_FIELD
#endif
	float transition_soft = clamp(max(water_boundary_softness, water_transition_softness), 0.0, 1.0);
#ifdef PK_CELL_FIELD
	// 对称宽过渡 + 零采样低频有机羽化（仅在 0<bw<1 过渡带生效，不污染纯水体内部）
	float organic_n = (ctx.macro_lf * 0.65 + ctx.macro_vlf * 0.35 - 0.5) * 0.28;
	vec3 edge_env = 4.0 * bw.xyz * (vec3(1.0) - bw.xyz);
	vec3 bw_soft = clamp(bw.xyz + organic_n * edge_env, vec3(0.0), vec3(1.0));
	float blend_entry = mix(0.20, 0.04, transition_soft);
	float blend_full  = mix(0.80, 0.96, transition_soft);
	ww.w_lake = smoothstep(blend_entry, blend_full, bw_soft.x);
	ww.w_reef = smoothstep(blend_entry, blend_full, bw_soft.y);
	ww.w_kelp = smoothstep(blend_entry, blend_full, bw_soft.z);
#else
	float blend_entry = mix(0.28, 0.05, transition_soft);
	float blend_full  = mix(0.92, 0.56, transition_soft);
	ww.w_lake = smoothstep(blend_entry, blend_full, bw.x);
	ww.w_reef = smoothstep(blend_entry, blend_full, bw.y);
	ww.w_kelp = smoothstep(blend_entry, blend_full, bw.z);
#endif

	// [sea-ice-render-source-unify 阶段 A] 海冰单源化（治本方案）：
	//   - 数据源：dyn_atlas_smooth_atlas.a（box-blurred sea_ice_fraction），
	//     与 dynamic_cell_atlas.a 同 byte 量化，跨 cell 平滑无 hex 阶梯。
	//   - 与 UI/info_panel 完全同源（cell.sea_ice_fraction → q01_byte_ice）。
	//   - smoothstep(0.22, 0.72, frac)：低浓度薄冰保留为过渡，不提前刷成满白。
	//   - 不再读 ice_state_atlas（保留为调试通道，主路径不消费）。
	//   - 不再有 `if (biome == B_SEA_ICE) max(w_ice, 0.28)` 兜底——这是
	//     旧路径的根因 bug：当 fraction=0 但 terrain==SEA_ICE 时会强制冰；
	//     当 fraction=1 但 terrain==OCEAN 时却无冰。
	// 60 FPS 优化（2026-06-15）：从 ctx.ice_frac 取（fragment 入口 dyn_atlas_smooth.a 已采样），
	// 避免冗余 texture sample。之前 line 250 重复采一次 dyn_atlas_smooth.a 是 1 个白浪费 sample。
	// [cell-field 2026-11-18] PK_CELL_FIELD 下 dyn_ice_frac 已由 SETUP 按三格 layer1.a 的
	// **w_raw** 插值给出（海冰比例是连续量，§3.3），这里照旧只消费参数、不重复取。
	float ice_frac = ctx.ice_frac;
	// 60 FPS 优化（2026-06-15）：mobile 三档全砍 ridge_n fbm（海冰边缘破碎扰动）。
	float ridge_offset = 0.0;
#if !defined(MOBILE_QUALITY_LOW) && !defined(MOBILE_QUALITY_MID) && !defined(MOBILE_QUALITY_HIGH)
	// 冰缘破碎是静态 2-octave 扰动，直接用入口已采的 pixel_noise.g（同为 fBM-2）。
	ridge_offset = (ctx.pixel_noise.g - 0.5) * 0.06;
#endif
	float lake_freeze = ww.w_lake * (1.0 - smoothstep(0.24, 0.44, ctx.current_temp));
	ww.w_ice = clamp(max(
		smoothstep(0.22, 0.72, ice_frac + ridge_offset),
		lake_freeze
	), 0.0, 1.0);
	// 湖泊低温结冰是 shader 视觉兜底：保留少量湖底色，但让冰面材质/颜色成为主导。
	ww.w_lake *= 1.0 - ww.w_ice * 0.72;
	// 归一以避免叠加过曝
	float special_sum = max(ww.w_lake + ww.w_reef + ww.w_kelp + ww.w_ice, 1.0);
	ww.w_lake /= special_sum;
	ww.w_reef /= special_sum;
	ww.w_kelp /= special_sum;
	ww.w_ice  /= special_sum;

	// Ocean and coast are optically unified: open_ocean_w is driven purely by
	// continuous depth and special-water exclusion, avoiding any seam on the
	// discrete B_OCEAN/B_COAST hex boundary.
	float open_water_w = clamp(1.0 - ww.w_lake - ww.w_reef * 0.62 - ww.w_kelp * 0.78 - ww.w_ice, 0.0, 1.0);
	ww.open_ocean_w = clamp(open_water_w * smoothstep(0.26, 0.92, ctx.offshore_depth), 0.0, 1.0);
	return ww;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.5: apply_open_ocean_patch —— gyre 大色块
// ═══════════════════════════════════════════════════════════════════════
//   open ocean 中两层 fbm 相乘形成"云影感"色块拼贴；
//   patch_boost=deep_ocean_patch_boost*deep_ocean_color_richness。
// ─────────────────────────────────────────────────────────────────────
vec3 apply_open_ocean_patch(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ww.open_ocean_w > 0.001 && water_cartoon_color_strength > 0.001)) return col;
	// 60 FPS 优化（2026-06-15）：mobile 三档全跳 gyre 大色块（2 fbm）。
#if defined(MOBILE_QUALITY_LOW) || defined(MOBILE_QUALITY_MID) || defined(MOBILE_QUALITY_HIGH)
	return col;
#else
	// Packed noise channels already contain distinct 2/3-octave fields; reuse them
	// rather than evaluating two additional FBMs for the deep-ocean patch.
	float gyre_a = ctx.macro_lf;
	float gyre_b = ctx.macro_vlf;
	float gyre_mix = smoothstep(0.20, 0.86, gyre_a * 0.72 + gyre_b * 0.28);
	float patch_boost = clamp(deep_ocean_patch_boost * deep_ocean_color_richness, 0.0, 1.0);
	vec3 cobalt_patch = vec3(0.14, 0.24, 0.34);
	vec3 teal_patch   = vec3(0.14, 0.30, 0.36);
	vec3 violet_patch = vec3(0.14, 0.21, 0.32);
	vec3 cobalt_boost = vec3(0.12, 0.22, 0.36);
	vec3 teal_boost   = vec3(0.12, 0.34, 0.36);
	vec3 violet_boost = vec3(0.14, 0.20, 0.34);
	cobalt_patch = mix(cobalt_patch, cobalt_boost, patch_boost);
	teal_patch   = mix(teal_patch,   teal_boost,   patch_boost);
	violet_patch = mix(violet_patch, violet_boost, patch_boost);
	vec3 ocean_patch = mix(cobalt_patch, teal_patch, gyre_mix);
	ocean_patch = mix(ocean_patch, violet_patch,
		smoothstep(0.70, 1.0, ctx.offshore_depth) * (1.0 - gyre_mix) * 0.55);
	// [water-wave-relief 2026-11-06] 旧权重 0.42~0.66 把远洋染成大块浅蓝/紫灰
	// 云斑（用户截图「没有海洋的感觉」），喧宾夺主盖过浪形。压到 0.12~0.24，
	// 保留一点 gyre 色温层次，让海色回到连续深蓝、由波浪纹理主导画面。
	float patch_w = ww.open_ocean_w * water_cartoon_color_strength * mix(0.12, 0.24, gyre_mix);
	col = mix(col, ocean_patch, patch_w);
	col *= 1.0 + (gyre_mix - 0.5) * ww.open_ocean_w * water_cartoon_color_strength * 0.08;
	return col;
#endif
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.6: apply_deep_ocean_layered_tint —— latitude / current / abyss 三层
// ═══════════════════════════════════════════════════════════════════════
//   仅在 open_ocean_w>0 时叠加；用 lat_signed/current_temp 决定色温带，
//   visual_quality≥1 才启用 current tint。叠加后 clamp ≤1.6 防过曝。
// ─────────────────────────────────────────────────────────────────────
vec3 apply_deep_ocean_layered_tint(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ww.open_ocean_w > 0.001 && deep_ocean_color_richness > 0.001)) return col;

	vec3 lat_tint = deep_ocean_latitude_tint(ctx.lat_signed, ctx.current_temp);
	col *= mix(vec3(1.0), lat_tint, ww.open_ocean_w);

	if (ctx.quality >= 1) {
		float flow_mag = length(ctx.ocean_current_v);
		if (flow_mag > 0.05) {
			vec3 cur_tint = deep_ocean_current_tint(ctx.ocean_current_v, ctx.lat_signed, flow_mag);
			col *= mix(vec3(1.0), cur_tint, ww.open_ocean_w * ocean_current_strength);
		}
	}
	vec3 ab_tint = deep_ocean_abyss_tint(ctx.refracted_depth);
	col *= mix(vec3(1.0), ab_tint, ww.open_ocean_w);
	col = clamp(col, vec3(0.0), vec3(1.6));
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.7: apply_lake_features —— 湖岸浅透、湖心深色、低对比水纹
// ═══════════════════════════════════════════════════════════════════════
vec3 apply_lake_features(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ww.w_lake > 0.001)) return col;

	float lake_shallow_t = smoothstep(0.00, 0.30, ctx.lake_depth_proxy);
	float lake_mid_t = smoothstep(0.18, 0.60, ctx.lake_depth_proxy);
	float lake_deep_t = smoothstep(0.44, 0.84, ctx.lake_depth_proxy);
	float lake_abyss_t = smoothstep(0.70, 1.00, ctx.lake_depth_proxy);
	float lake_edge_t = ctx.lake_shore_w;
	vec3 lake_edge = mix(color_coast_water, lake_water_color, 0.52) * vec3(1.02, 1.05, 1.02);
	vec3 lake_shallow = mix(color_shallow, lake_water_color, 0.66) * vec3(1.03, 1.08, 1.02);
	vec3 lake_mid = mix(lake_water_color, color_mid_ocean, 0.38) * vec3(0.98, 1.02, 1.06);
	vec3 lake_deep = mix(color_mid_ocean, color_deep_ocean, 0.48) * vec3(0.96, 1.00, 1.08);
	vec3 lake_abyss = mix(color_deep_ocean, color_deep_ocean * vec3(0.88, 0.95, 1.10), 0.62);
	vec3 lake_col = lake_edge;
	lake_col = mix(lake_col, lake_shallow, lake_shallow_t);
	lake_col = mix(lake_col, lake_mid, lake_mid_t * 0.76);
	lake_col = mix(lake_col, lake_deep, lake_deep_t * 0.70);
	lake_col = mix(lake_col, lake_abyss, lake_abyss_t * 0.56);
	lake_col = mix(lake_col, lake_edge * vec3(1.05, 1.08, 1.03), lake_edge_t * 0.30);

	float lake_ripple = 0.5;
	float lake_mottle = 0.5;
	float lake_glass = 0.5;
	float lake_lines = 0.0;
#ifndef PK_WEB_WORLD_MIN
	if (ctx.quality >= 1) {
		lake_ripple = water_fbm_cyl(ctx.wpw, 0.020, vec2(world_time * 0.012, -19.0), ctx.detail_oct);
		lake_mottle = water_fbm_cyl(ctx.wpw, 0.008, vec2(-23.0, 11.0), ctx.detail_oct);
		lake_lines = water_shade_lines(ctx.wpw + vec2(7.0, -5.0), world_time * 0.55, 0.58, 1);
		lake_glass = water_fbm_cyl(ctx.wpw, 0.0042, vec2(-world_time * 0.006, world_time * 0.004), ctx.detail_oct);
	}
#endif // PK_WEB_WORLD_MIN
	lake_col *= 1.0 + (lake_ripple - 0.5) * 0.050 + (lake_mottle - 0.5) * 0.032 + lake_lines * 0.055;
	vec3 cool_lift = mix(vec3(0.96, 1.02, 1.04), vec3(1.03, 1.02, 0.96), lake_glass);
	lake_col *= mix(vec3(1.0), cool_lift, 0.045);
	col = mix(col, lake_col, ww.w_lake * 0.94);
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.8: apply_reef_features —— 降饱和浅水礁盘 + 柔和珊瑚斑
// ═══════════════════════════════════════════════════════════════════════
vec3 apply_reef_features(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ww.w_reef > 0.001)) return col;

	float reef_depth = clamp(ctx.offshore_depth * 0.48 + ctx.depth_t * 0.22, 0.0, 1.0);
	vec3 shallow_ref = mix(color_shallow, color_coast_water, 0.54);
	vec3 reef_lagoon = mix(shallow_ref, vec3(0.36, 0.64, 0.62), water_cartoon_color_strength * 0.34);
	vec3 reef_outer = mix(water_depth_gradient(clamp(ctx.offshore_depth * 0.92, 0.0, 1.0), ctx.elev),
							color_coast_water * vec3(0.90, 1.04, 1.05), 0.30);
	vec3 reef_base = mix(reef_lagoon, reef_outer, smoothstep(0.12, 0.88, reef_depth));
	float coral_soft = 0.5;
	float reef_sheen = 0.5;
#ifndef PK_WEB_WORLD_MIN
	if (ctx.quality >= 1) {
		float coral_spots = voronoi_cell(water_cyl_noise_p(ctx.wpw, 0.24, vec2(0.0)));
		coral_soft = smoothstep(0.04, 0.74, coral_spots);
	}
#endif // PK_WEB_WORLD_MIN
#ifndef PK_WEB_WORLD_MIN
	if (ctx.quality >= 2) {
		reef_sheen = water_fbm_cyl(ctx.wpw, 0.018, vec2(17.0, 29.0), 2);
	}
#endif // PK_WEB_WORLD_MIN
	vec3 coral_tint = mix(vec3(0.34, 0.56, 0.54), vec3(0.24, 0.46, 0.50),
						   smoothstep(0.30, 0.88, ctx.offshore_depth));
	vec3 reef_col = mix(reef_base, coral_tint, coral_soft * 0.12);
	reef_col = mix(reef_col, color_shallow, (1.0 - smoothstep(0.14, 0.72, ctx.offshore_depth)) * 0.13);
	reef_col *= 1.0 + (reef_sheen - 0.5) * 0.018;
	float reef_edge_feather = mix(0.50, 0.78, 1.0 - smoothstep(0.18, 0.94, ctx.offshore_depth));
	float reef_mix_w = ww.w_reef * reef_edge_feather * 0.86;
	col = mix(col, reef_col, reef_mix_w);
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.9: apply_kelp_features —— 深绿 + 顺洋流的宽带状明暗
// ═══════════════════════════════════════════════════════════════════════
vec3 apply_kelp_features(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ww.w_kelp > 0.001)) return col;

	// 外缘先晕开清透浅碧绿，核心区再沉入深藻绿，避免海藻林边界出现生硬暗绿台阶
	float kelp_core = smoothstep(0.12, 0.92, ww.w_kelp);
	vec3 kelp_tint = mix(vec3(0.11, 0.40, 0.37), vec3(0.06, 0.35, 0.29), kelp_core);
	vec3 kelp_base = mix(water_depth_gradient(ctx.offshore_depth, ctx.elev),
						  kelp_tint, mix(0.46, 0.62, kelp_core));
	// [water-flow-smooth 2026-12-16] 顺洋流双相位居中平流（消除 WATER_FLOW_ZERO 硬切与整数周期跳阶）
	float kelp_streak = 0.5;
#ifndef PK_WEB_WORLD_MIN
	if (ctx.quality >= 1) {
		float k_ph0 = fract(world_time * 0.025);
		float k_ph1 = fract(k_ph0 + 0.5);
		float k_u = 1.0 - abs(1.0 - 2.0 * k_ph0);
		float k_w0 = k_u * k_u * (3.0 - 2.0 * k_u);
		vec2 k_adv = ctx.ocean_current_v * 18.0 + vec2(4.0, 0.0);
		float ks0 = water_fbm_cyl(ctx.wpw - k_adv * (k_ph0 - 0.5), 0.045, vec2(0.0, 0.0), ctx.detail_oct);
		float ks1 = water_fbm_cyl(ctx.wpw - k_adv * (k_ph1 - 0.5), 0.045, vec2(17.3, -11.7), ctx.detail_oct);
		kelp_streak = mix(ks1, ks0, k_w0);
	}
#endif // PK_WEB_WORLD_MIN
	float kelp_patch = 0.5;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	kelp_patch = water_fbm_cyl(ctx.wpw, 0.018, vec2(5.0, -41.0), ctx.detail_oct);
#endif
	vec3 kelp_col = mix(kelp_base, vec3(0.05, 0.28, 0.23), kelp_patch * 0.26);
	kelp_col *= mix(0.94, 1.045, kelp_streak);
	col = mix(col, kelp_col, ww.w_kelp * 0.86);
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.10: apply_sea_ice_features —— 冷蓝白冰盖
// ═══════════════════════════════════════════════════════════════════════
vec3 apply_sea_ice_features(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ww.w_ice > 0.001)) return col;

	// [sea-ice-render-source-unify 阶段 A] 调试可观测性：
	// 打开 DEBUG_SEA_ICE 宏（在 world_map.gdshader 顶部 #define DEBUG_SEA_ICE）即可
	// 把 w_ice 强度用纯红覆盖在水面上，用于目视核验"shader 端 w_ice 与
	// dyn_atlas_smooth.A 是否吻合预期的海冰分布"。生产构建保持注释。
#ifdef DEBUG_SEA_ICE
	return mix(col, vec3(1.0, 0.0, 0.0), clamp(ww.w_ice, 0.0, 1.0));
#endif

	// [需求5 2026-06-19] 海冰转明显冰蓝青(原 0.88,0.94,0.97 近白，与陆地雪盖几乎同色难分)；
	// 降低 mix 比例让底层海水蓝透出更多。配合 snow_cover 那侧改暖白 → 海冰冷蓝 vs 雪暖白可区分。
	vec3 ice_base = mix(water_depth_gradient(ctx.offshore_depth * 0.65, ctx.elev),
						 vec3(0.66, 0.81, 0.95), 0.84);
	float ice_noise = 0.5;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	ice_noise = water_fbm_cyl(ctx.wpw, 0.12, vec2(-9.0, 31.0), ctx.detail_oct);
#endif
	vec3 ice_col = ice_base * mix(0.94, 1.055, ice_noise);
	float ice_edge = smoothstep(0.18, 0.82, ww.w_ice);
	col = mix(col, ice_col, clamp(ww.w_ice * 1.05 + ice_edge * 0.05, 0.0, 0.94));
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.11: 水面光学三件套（Wave Geometry → Heightmap Refraction →
//           Seabed + Fake Caustics → Linear Beer-Lambert Absorption）
// ─────────────────────────────────────────────────────────────────────
// [water-optical-overhaul 2026-12-01]
//   - 零 SCREEN_TEXTURE、零新增 sampler：全部复用 height_tex /
//     terrain_surface_tex(layer0) / noise_tex / cell_table。
//   - 折射仅作用于海底静态数据与焦散，波面高光/反射/SSS 留在表层，
//     物理上避免自折射与海岸陆地穿帮。
// ═══════════════════════════════════════════════════════════════════════

void compute_water_wave_geometry(inout WaterStageCtx ctx, WaterWeights ww) {
	ctx.ice_free = 1.0 - smoothstep(0.10, 0.62, clamp(ww.w_ice, 0.0, 1.0));
	ctx.wave_h = 0.0;
	ctx.wave_amp_scale = 0.0;
	ctx.waves_on = false;
#ifdef PK_WATER_FLAT_LOW
	ctx.N_water = vec3(0.0, 0.0, 1.0);
	ctx.N_refract_xy = vec2(0.0);
#else
	float ocean_w = clamp(1.0 - ww.w_lake - ww.w_reef - ww.w_kelp, 0.0, 1.0);
	ctx.wave_amp_scale = (ocean_w * 0.78 + ww.w_lake * 0.34
			+ ww.w_reef * 0.50 + ww.w_kelp * 0.36) * ctx.ice_free;
	// [water-freq-seam-fix] 波浪空间频率必须全场恒定：water_flow_surface 内部以
	// wp / cell 与 floor(wrap_period_x / cell + 0.5) 划分哈希涟漪与浪脊网格，
	// 若 freq_scale 随 w_kelp/w_reef/w_lake 在边界过渡带内变化，会引发世界坐标扫频
	// 与 n_cells 整数跳格，在海藻林/珊瑚礁/湖泊与海岸交界处画出多层扭动轮廓线。
	// 不同水体的浪况差异仅通过 wave_amp_scale（以及 roughness/calm/crest）连续调节。
	float wave_freq_scale = 0.78;
	vec2 wave_wp = ctx.wpw;
	float wave_h = 0.0;
	vec2 refract_n_xy = vec2(0.0);
	bool waves_on = water_waves_enabled && ctx.wave_amp_scale > 0.001 && water_detail_override != 0;
#ifdef PK_QUALITY_LOW
	waves_on = waves_on && water_detail_override >= 1;
#endif
	ctx.waves_on = waves_on;
#ifdef PK_WEB_WORLD_MIN
	ctx.N_water = vec3(0.0, 0.0, 1.0);
	ctx.N_refract_xy = vec2(0.0);
#else
	if (waves_on) {
		ctx.N_water = sample_flow_water_surface(wave_wp, world_time, ctx.ocean_current_v, ctx.wind_v,
				ctx.wave_amp_scale, wave_freq_scale, ctx.pixel_noise.g, ctx.ice_free,
				wave_h, refract_n_xy);
	} else {
		ctx.N_water = vec3(0.0, 0.0, 1.0);
	}
	ctx.N_refract_xy = refract_n_xy;
#endif
	ctx.wave_h = wave_h;

	// 近岸法线微增
	float coast_sdf = abs(ctx.elev - sea_level);
	float ocean_surface_w = water_ctx_type_mix(ctx, B_OCEAN) + water_ctx_type_mix(ctx, B_COAST);
	if (waves_on && coast_sdf < 0.05 && ocean_surface_w > 0.001) {
		float near_shore_boost = 1.0 + 0.12 * (1.0 - smoothstep(0.0, 0.05, coast_sdf));
		float shore_mul = mix(1.0, near_shore_boost, clamp(ocean_surface_w, 0.0, 1.0));
		ctx.N_water.xy *= shore_mul;
		ctx.N_water = normalize(ctx.N_water);
		ctx.N_refract_xy *= shore_mul;
	}
#endif
}

// 严格各向同性的世界空间噪声 UV（替代 water_cyl_noise_p，消除经线处 sin/cos 投影斜切拉伸）。
// noise_tex 为 repeat_enable（周期 1.0 UV = NOISE_TEX_SCALE 噪声单位）；横向环绕时将 X 向
// 瓦片数对齐到 wrap_period_x 的整数倍 ⇒ 经线无缝且全图无拉伸。
vec2 water_world_noise_uv(vec2 wp, float freq, vec2 ofs_world) {
	float tile_world = NOISE_TEX_SCALE / max(freq, 1e-4);
	float uv_y = (wp.y + ofs_world.y) / tile_world;
	float uv_x;
	if (wrap_period_x > 0.0001) {
		float n_tiles = max(floor(wrap_period_x / tile_world + 0.5), 1.0);
		uv_x = (wp.x + ofs_world.x - wrap_origin_x) * (n_tiles / wrap_period_x);
	} else {
		uv_x = (wp.x + ofs_world.x) / tile_world;
	}
	return vec2(uv_x, uv_y);
}

void compute_water_refraction(inout WaterStageCtx ctx, WaterWeights ww) {
	ctx.wp_refract = ctx.wp;
	ctx.uv_refract = ctx.uv;
	ctx.uv_shadow_refract = ctx.uv;
	ctx.refracted_elev = ctx.elev;
	ctx.refracted_depth = mix(ctx.offshore_depth, ctx.lake_depth_proxy, ww.w_lake);
	ctx.refracted_bed_ndotl = 0.72;
#if defined(PK_WATER_OPTICS_FULL) || defined(PK_WATER_OPTICS_MID)
	if (shallow_transparency_enabled && water_refract_strength > 0.001) {
		// 物理深度相关折射曲线（Δp ∝ depth · N_water.xy，深水段自然饱和防撕裂）：
		//   极浅(0~0.03) 几乎不偏 → 浅海(0.08~0.25) 渐强 → 大陆架/海沟(0.45~1.0) 随深度增强并平滑封顶；冰面归零。
		float raw_d = max(ctx.refracted_depth, 0.0);
		float depth_refract_scale = smoothstep(0.0, 0.025, raw_d)
				* (raw_d / (raw_d + 0.22)) * 1.45 * ctx.ice_free;
		if (depth_refract_scale > 0.001) {
			// [water-flow-smooth 2026-12-16] 折射只吃连续涟漪法线 N_refract_xy，与离散浪脊解耦，
			// 避免浪脊笔触与洋流边界在 36 wu 折射位移下切出硬折射缝。
			vec2 refract_ofs_w = clamp(
					ctx.N_refract_xy * (water_refract_strength * 8.0) * depth_refract_scale,
					vec2(-36.0), vec2(36.0));
			vec2 inv_world = 1.0 / max(world_size, vec2(1.0));
			ctx.wp_refract = wrap_world_pos(ctx.wp + refract_ofs_w);
			ctx.uv_refract = wrap_map_uv(ctx.uv + refract_ofs_w * inv_world);
			// 水下/水体 horizon 阴影使用 0.65× 波面折射偏移（经线无缝 wrap），
			// 贴岸根部几乎不偏、离岸越深阴影边缘折射越明显，结冰处归零。
			ctx.uv_shadow_refract = wrap_map_uv(ctx.uv + (refract_ofs_w * 0.65) * inv_world);
#if defined(PK_WATER_OPTICS_FULL)
			// 桌面端：重采样 1 次 height_tex 拿到折射后的海底高程；若偏移跨入陆地高程则钳回原高程。
			vec4 h_ref = visual_sample_height(ctx.uv_refract);
			float elev_ref = (h_ref.r * 256.0 + h_ref.g) / 257.0;
			float valid_underwater = 1.0 - smoothstep(sea_level - 0.015, sea_level + 0.002, elev_ref);
			float elev_safe = mix(ctx.elev, min(elev_ref, sea_level), valid_underwater);
			ctx.refracted_elev = elev_safe;
			float sea_depth_ref = 1.0 - clamp(elev_safe / max(sea_level, 0.001), 0.0, 1.0);
			float lake_depth_ref = clamp(ctx.lake_depth_proxy + ctx.wave_h * 0.04 * depth_refract_scale, 0.0, 1.0);
			ctx.refracted_depth = mix(sea_depth_ref, lake_depth_ref, ww.w_lake);
#endif
		}
	}
#endif
#if defined(PK_WATER_OPTICS_FULL) && defined(VT_USE_TERRAIN_NORMAL)
	// 单次采样折射后的水下烘焙粗法线，供 Stage 3 深海沟壑浮雕与 Stage 4 浅海海床光照共享（零冗余采样）。
	if (water_seabed_normal_strength > 0.001) {
		vec2 tn = visual_sample_terrain_normal(ctx.uv_refract).rg;
		vec2 nxy = (tn * 2.0 - 1.0) * water_seabed_normal_strength;
		vec3 N_bed = normalize(vec3(nxy, sqrt(max(1.0 - dot(nxy, nxy), 0.04))));
		ctx.refracted_bed_ndotl = clamp(dot(N_bed, ctx.sun_dir_px), 0.30, 1.0);
	}
#endif
#if !defined(PK_MOBILE_ANY)
	// 对海洋浅中海过渡带叠加柔和的低频世界空间深度起伏，打散 C++ 整数 BFS 圈层形成的
	// 等距大陆架折线（贴岸与深海自动归零，湖泊不扰动）。
	float ocean_bathy_w = 1.0 - ww.w_lake;
	if (ocean_bathy_w > 0.001) {
		float d_raw = ctx.refracted_depth;
		float shelf_band = smoothstep(0.03, 0.14, d_raw) * (1.0 - smoothstep(0.45, 0.85, d_raw));
		if (shelf_band > 0.001) {
			vec2 bathy_nuv = water_world_noise_uv(ctx.wp_refract, 0.032, vec2(43.0, -29.0));
			float bathy_n = texture(noise_tex, bathy_nuv).g - 0.5;
			float d_org = clamp(d_raw + bathy_n * 0.11 * shelf_band * ocean_bathy_w, 0.0, 1.0);
			ctx.refracted_depth = d_org;
			ctx.refracted_elev = mix(ctx.refracted_elev, sea_level * (1.0 - d_org), ocean_bathy_w);
		}
	}
#endif
}

#ifdef PK_CELL_FIELD
vec3 water_neighbor_land_substrate_srgb(int lb) {
	// 水下湿润底质反照率明显低于干陆地（约 0.45~0.55 倍），防止浅滩过曝发白。
	if (lb == B_DESERT || lb == B_BADLANDS || lb == B_MESA || lb == B_SALT_FLAT || lb == B_COLD_DESERT) {
		return vec3(0.48, 0.42, 0.29);
	}
	if (lb == B_MOUNTAIN || lb == B_HILL) {
		return vec3(0.22, 0.25, 0.28);
	}
	if (lb == B_TUNDRA || lb == B_SNOW || lb == B_GLACIER || lb == B_TAIGA) {
		return vec3(0.30, 0.35, 0.38);
	}
	if (lb == B_SWAMP || lb == B_MANGROVE || lb == B_DELTA || lb == B_FLOODPLAIN || lb == B_MOOR) {
		return vec3(0.22, 0.27, 0.22);
	}
	return mix(color_beach, color_lowland, 0.40) * 0.50;
}

vec3 water_blend_adjacent_land_seabed(vec3 base_bed, WaterStageCtx ctx) {
	float shore_contact = 1.0 - smoothstep(0.0, PK_SHORE_BAND_HEX * hex_size, ctx.shore_dist_wu);
	if (shore_contact <= 0.001) {
		return base_bed;
	}
	int b0 = int(ctx.fcls0.r * 255.0 + 0.5);
	int b1 = int(ctx.fcls1.r * 255.0 + 0.5);
	int b2 = int(ctx.fcls2.r * 255.0 + 0.5);
	vec3 land_acc = vec3(0.0);
	float land_w = 0.0;
	if (!terrain_static_biome_is_water(b0)) {
		land_acc += water_neighbor_land_substrate_srgb(b0) * ctx.field.w_raw.x;
		land_w += ctx.field.w_raw.x;
	}
	if (!terrain_static_biome_is_water(b1)) {
		land_acc += water_neighbor_land_substrate_srgb(b1) * ctx.field.w_raw.y;
		land_w += ctx.field.w_raw.y;
	}
	if (!terrain_static_biome_is_water(b2)) {
		land_acc += water_neighbor_land_substrate_srgb(b2) * ctx.field.w_raw.z;
		land_w += ctx.field.w_raw.z;
	}
	if (land_w > 0.001) {
		vec3 adj_bed = land_acc / land_w;
		return mix(base_bed, adj_bed, shore_contact * 0.48);
	}
	return base_bed;
}
#endif

vec3 compute_seabed_and_caustics_linear(WaterStageCtx ctx, WaterWeights ww) {
	// 1. 湿润海床底质（sRGB → Linear）：湿沙反照率约为干沙的 ~0.48，避免浅滩在 BRDF 下烧白。
	// 纯按连续折射水深由近岸湿沙过渡到深水泥沙，不再用 B_COAST 类别门控造成格界断层。
	vec3 wet_sand = color_beach * vec3(0.50, 0.52, 0.46);
	vec3 wet_silt = mix(color_lowland * 0.42, color_coast_water * 0.55, 0.45);
	float shallow_sand_w = 1.0 - smoothstep(0.02, 0.36, ctx.refracted_depth);
	vec3 bed_srgb = mix(wet_silt, wet_sand, shallow_sand_w);
#ifdef PK_CELL_FIELD
	bed_srgb = water_blend_adjacent_land_seabed(bed_srgb, ctx);
#endif
	// 特殊水体底质：湿润珊瑚沙 / 暗绿海藻床 / 湖底泥沙
	vec3 reef_bed = vec3(0.42, 0.50, 0.46);
#if defined(PK_WATER_OPTICS_FULL)
	if (ww.w_reef > 0.001 && ctx.quality >= 1) {
		float coral_spots = voronoi_cell(water_cyl_noise_p(ctx.wp_refract, 0.24, vec2(0.0)));
		float coral_mask = smoothstep(0.06, 0.72, coral_spots);
		reef_bed = mix(reef_bed, vec3(0.28, 0.42, 0.38), coral_mask * 0.36);
	}
#endif
	bed_srgb = mix(bed_srgb, reef_bed, ww.w_reef * 0.76);
	bed_srgb = mix(bed_srgb, vec3(0.11, 0.22, 0.18), smoothstep(0.05, 0.90, ww.w_kelp) * 0.74);
	vec3 lake_bed = mix(wet_silt, lake_water_color * 0.52, 0.45);
	bed_srgb = mix(bed_srgb, lake_bed, ww.w_lake * 0.72);

	// 2. 海底沙纹微纹理（温和色温/明暗调制，不用 raw noise 且不压黑，避免浅海出现灰黑脏斑）
#if defined(PK_WATER_OPTICS_FULL)
	if (ctx.refracted_depth < 0.42) {
		vec2 bed_nuv = water_world_noise_uv(ctx.wp_refract, 0.22, vec2(11.3, -7.7));
		vec4 bed_n = texture(noise_tex, bed_nuv);
		float sand_wave = (bed_n.g - 0.5) * 0.10 + (bed_n.b - 0.5) * 0.06;
		float shallow_fade = 1.0 - smoothstep(0.16, 0.42, ctx.refracted_depth);
		bed_srgb *= 1.0 + sand_wave * shallow_fade;
	}
#endif
	vec3 bed_lin = srgb_to_linear(clamp(bed_srgb, vec3(0.0), vec3(0.75)));

	// 3. 水下烘焙粗法线光照（直接复用 compute_water_refraction 的单次采样结果）
#if defined(PK_WATER_OPTICS_FULL) && defined(VT_USE_TERRAIN_NORMAL)
	if (water_seabed_normal_strength > 0.001 && ctx.refracted_depth < 0.80) {
		bed_lin *= mix(0.92, 1.06, ctx.refracted_bed_ndotl);
	}
#endif

	// 4. Fake Caustics（严格各向同性世界空间采样，避免经线处投影拉伸；调制海床反照率）
#if defined(PK_WATER_OPTICS_FULL)
	if (caustics_enabled && caustics_strength > 0.001 && ctx.pixel_night < 0.95
			&& (water_detail_override < 0 || water_detail_override >= 1)) {
		float d = ctx.refracted_depth;
		// 近岸柔和淡入，随后随水深连续指数衰减并平缓归零，消除浅海平台到深海的焦散截止圈。
		float shallow_in = smoothstep(0.008, 0.055, d);
		float deep_fade = exp(-max(d - 0.04, 0.0) * 6.5) * (1.0 - smoothstep(0.24, 0.52, d));
		float depth_win = shallow_in * deep_fade;
		float gate = depth_win * (1.0 - ctx.pixel_night) * ctx.direct_shadow
				* ctx.ice_free * (1.0 - ww.w_kelp * 0.78);
		if (gate > 0.001) {
			float c_scale = max(water_caustics_scale, 0.02);
			float c_t = world_time * water_caustics_speed * 24.0;
			vec2 c_wp = ctx.wp_refract + ctx.N_refract_xy * (water_refract_strength * 1.6);
			// 双层反向平流世界空间采样（B 层 Y 向翻转 + 不同尺度，保持横向环绕无缝且无拉伸）
			vec2 uv_a = water_world_noise_uv(c_wp, c_scale, vec2(c_t * 0.42, -c_t * 0.31));
			vec2 uv_b = water_world_noise_uv(vec2(c_wp.x, -c_wp.y), c_scale * 1.31, vec2(-c_t * 0.34 + 37.0, c_t * 0.46 - 19.0));
			float n_a = texture(noise_tex, uv_a).g;
			float n_b = texture(noise_tex, uv_b).g;
			float net = pow(clamp(1.0 - abs(n_a - n_b) * 2.2, 0.0, 1.0), water_caustics_sharpness);
			vec3 caust_rgb = vec3(
				net * (0.94 + 0.12 * n_a),
				net * 1.03,
				net * (0.94 + 0.12 * n_b));
			float reef_boost = mix(1.0, 1.35, ww.w_reef);
			vec3 sun_lin = srgb_to_linear(tod_sun_color);
			// 焦散乘以海床反照率 + 极轻太阳提亮，避免在 BRDF 下二次过曝
			vec3 caust_contrib = (bed_lin * 1.4 + vec3(0.03)) * caust_rgb * sun_lin;
			bed_lin += min(caust_contrib * (caustics_strength * 0.85 * reef_boost * gate), vec3(0.22));
		}
	}
#endif
	return bed_lin;
}

vec3 apply_beer_lambert_absorption(vec3 scatter_srgb, WaterStageCtx ctx, WaterWeights ww) {
	if (!shallow_transparency_enabled || shallow_transparency_factor <= 0.001) {
		return scatter_srgb;
	}
	float transp_gain = clamp(shallow_transparency_factor / 0.56, 0.0, 1.5);
	// 水体浊度调制：珊瑚礁最清澈，海藻区偏浑浊，湖泊略清透
	float turbidity = mix(1.0, 0.62, ww.w_reef);
	turbidity = mix(turbidity, 1.44, smoothstep(0.08, 0.94, ww.w_kelp));
	turbidity = mix(turbidity, 0.88, ww.w_lake);
	// 最小水层厚度 0.035：保证紧贴岸边仍有清晰水膜折射与吸收，不退化成干陆地。
	float optical_d = (max(ctx.refracted_depth, 0.0) + 0.035) * water_optical_depth_scale * turbidity;

	vec3 sigma = max(water_absorption_rgb, vec3(0.05));
	// 浅水最大透射率封顶 0.78，保留表层散射与水体通透质感，防止浅海烧白。
	vec3 T = exp(-sigma * optical_d) * min(transp_gain, 1.0) * ctx.ice_free;
	T = min(T * (transp_gain > 1.0 ? transp_gain : 1.0), vec3(0.78));

	vec3 bed_lin = compute_seabed_and_caustics_linear(ctx, ww);
	vec3 scatter_lin = srgb_to_linear(clamp(scatter_srgb, vec3(0.0), vec3(1.2)));
	vec3 underwater_lin = bed_lin * T + scatter_lin * (vec3(1.0) - T);
	return linear_to_srgb(clamp(underwater_lin, vec3(0.0), vec3(1.0)));
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.12: apply_ocean_currents —— 数据驱动的洋流条纹 + debug
// ═══════════════════════════════════════════════════════════════════════
//   方向固定来自 vector_atlas.rg；ocean_current_debug 时彩色化方向并叠加
//   upwelling 黄/紫高亮。
// ─────────────────────────────────────────────────────────────────────
#ifndef PK_WEB_WORLD_MIN
vec3 apply_ocean_currents(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	if (!(ocean_current_enabled && ctx.quality >= 1)) return col;

	vec2 oc = ctx.ocean_current_v;
	float flow_mag = clamp(length(oc), 0.0, 1.0);
	vec2 oc_dir = (flow_mag > 0.035) ? normalize(oc) : vec2(1.0, 0.0);
	float non_static = clamp(1.0 - ww.w_ice - ww.w_lake * 0.85, 0.0, 1.0);
	float current_w = ocean_current_strength * non_static
				   * mix(0.48, 1.0, smoothstep(0.08, 0.74, ctx.offshore_depth));
	current_w = clamp(current_w * mix(0.45, 1.0, flow_mag), 0.0, 1.0);
	vec3 current_tint = mix(vec3(0.78, 1.08, 1.16), vec3(0.50, 0.76, 1.25),
							 smoothstep(0.34, 1.0, ctx.offshore_depth));
	col = mix(col, col * current_tint, current_w * 0.10);
	if (ocean_current_debug) {
		vec3 dir_tint = vec3(0.5 + oc_dir.x * 0.5, 0.5 + oc_dir.y * 0.3, 0.5 - oc_dir.x * 0.5);
		col = mix(col, dir_tint, 0.28 * ocean_current_strength * non_static);
		// [pk-web-texture-budget] upwelling 覆盖层纯 GM 调试用途，Compatibility
		// 后端下 ocean_upwelling_tex 编译期不声明，这里同步跳过采样。
#ifndef PK_WEB_TEXTURE_BUDGET
		float up_raw = texture(ocean_upwelling_tex, ctx.uv).r;
		float up_signed = up_raw * 2.0 - 1.0;
		float up_mag = abs(up_signed);
		if (up_mag > 0.1) {
			vec3 up_color = (up_signed > 0.0)
				? vec3(1.00, 0.90, 0.15)
				: vec3(0.62, 0.25, 0.85);
			col = mix(col, up_color, 0.55 * up_mag * non_static);
		}
#endif
	}
	return col;
}
#endif // PK_WEB_WORLD_MIN


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.13: apply_estuary_plume —— 河口羽流与水色衔接
// ═══════════════════════════════════════════════════════════════════════
//   在 Beer-Lambert 吸收之后执行，避免浅海湿沙海床高透射把河口水色冲白；
//   利用 height*.B 的完整河流 SDF 渐变域，在河口核心承接陆侧河水色、向外围
//   随噪声柔化扩散进浅海。
// ─────────────────────────────────────────────────────────────────────
vec3 apply_estuary_plume(vec3 col, WaterStageCtx ctx, WaterWeights ww) {
	float river_sdf_water = ctx.scals.g;
	if (!(estuary_plume_strength > 0.001 && river_sdf_water > 0.08 && river_strength > 0.001)) return col;

	vec2 plume_vec = ctx.ocean_current_v;
	vec2 plume_dir = (length(plume_vec) > 0.05) ? normalize(plume_vec) : vec2(1.0, 0.0);
	float plume_noise = ctx.macro_lf;
#ifndef PK_WEB_WORLD_MIN
	if (ctx.quality >= 1) {
		plume_noise = water_fbm_cyl(ctx.wpw, 0.048,
				plume_dir * world_time * 0.055 - ctx.wind_v * 0.14, ctx.detail_oct);
	}
#endif // PK_WEB_WORLD_MIN
	float organic = (plume_noise - 0.5) * 0.24 + (ctx.macro_lf - 0.5) * 0.12;
	float sdf_warped = clamp(river_sdf_water + organic * (1.0 - river_sdf_water * 0.55), 0.0, 1.0);
	// 外延淡羽流（低 SDF）+ 河口核心水体衔接（高 SDF）
	float plume_tail = smoothstep(0.10, max(river_threshold_low, 0.12), sdf_warped);
	float mouth_core = smoothstep(river_threshold_low * 0.52, river_threshold_high, river_sdf_water);
	float ice_gate = clamp(1.0 - ww.w_ice, 0.0, 1.0);
	float depth_fade = 1.0 - smoothstep(0.18, 0.62, ctx.offshore_depth);
	vec3 mouth_water = mix(color_coast_water, lake_water_color, ww.w_lake);
	vec3 river_mouth_col = mix(
		mix(river_color * vec3(1.02, 1.04, 1.02), color_mid_ocean, 0.18),
		mouth_water,
		0.48);
	vec3 plume_col = mix(river_mouth_col, mouth_water * vec3(0.94, 1.04, 1.05), 0.45);
	float tail_w = clamp(plume_tail * (0.42 + 0.58 * depth_fade) * estuary_plume_strength * 0.52 * ice_gate, 0.0, 0.52);
	float core_w = clamp(mouth_core * estuary_plume_strength * 0.72 * ice_gate * river_strength, 0.0, 0.72);
	col = mix(col, plume_col, tail_w);
	col = mix(col, river_mouth_col, core_w);
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1.14: build_water_normal_and_calm —— 表层波高明暗 + Water Calm Noise
// ═══════════════════════════════════════════════════════════════════════
//   [water-optical-overhaul 2026-12-01] 波面法线 N_water 与波高 wave_h 已在
//   compute_water_wave_geometry 前置计算供折射复用，此处直接消费 ctx 状态，
//   零重复采样。
// ─────────────────────────────────────────────────────────────────────
vec3 build_water_normal_and_calm(vec3 col, WaterStageCtx ctx, WaterWeights ww,
		inout vec3 N_out) {
	N_out = ctx.N_water;
#ifndef PK_WATER_FLAT_LOW
	// Water Calm Noise（仅作为材质亮度/色相柔噪声，不参与几何法线）
#ifndef PK_WEB_WORLD_MIN
	if (water_wave_line_strength > 0.001 && ctx.waves_on && ctx.quality >= 1) {
		float calm_amp_mul = mix(1.0, 0.65, ww.w_lake);
		calm_amp_mul = mix(calm_amp_mul, 0.28, ww.w_kelp);
		calm_amp_mul = mix(calm_amp_mul, 0.0, clamp(ww.w_ice, 0.0, 1.0));

		float calm = clamp(ctx.macro_lf * 1.9 - 0.95, -1.0, 1.0);
		float bright_amp = water_wave_line_strength * water_calm_noise_brightness * calm_amp_mul;
		col *= mix(1.0, 1.0 + calm * 0.045, clamp(bright_amp, 0.0, 1.0));

		float tint_mix = clamp(ctx.macro_vlf * 1.15, 0.0, 1.0);
		vec3 TINT_COLD = vec3(0.97, 0.99, 1.03);
		vec3 TINT_WARM = vec3(1.03, 1.015, 0.97);
		vec3 tint = mix(TINT_COLD, TINT_WARM, tint_mix);
		float tint_amp = water_wave_line_strength * water_calm_noise_tint_strength * calm_amp_mul;
		col *= mix(vec3(1.0), tint, 0.035 * clamp(tint_amp, 0.0, 1.0));
	}
	// 波高参与着色：波峰波谷明暗与浪尖碎白（均受 ice_free 抑制）
	if (ctx.waves_on) {
		float relief = clamp(ctx.wave_h * ctx.wave_amp_scale * water_flow_wave_amplitude, -1.0, 1.0);
		col *= 1.0 + relief * 0.22;
#if !defined(PK_QUALITY_MID)
		float crest_w = clamp(1.0 - ww.w_lake * 0.60 - ww.w_kelp * 0.80 - ww.w_reef * 0.30,
				0.0, 1.0);
		float crest_jitter = (ctx.macro_lf - 0.5) * 0.32;
		float crest = smoothstep(0.30, 0.72, ctx.wave_h + crest_jitter) * ctx.wave_amp_scale * crest_w;
		vec3 crest_col = mix(col, vec3(0.72, 0.84, 0.88), 0.80);
		col = mix(col, crest_col, crest * water_flow_crest_strength);
#endif
	}
#endif // PK_WEB_WORLD_MIN
#endif // PK_WATER_FLAT_LOW
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 1: 调度器 compute_water_base_surface —— 光学分层串联
// ═══════════════════════════════════════════════════════════════════════
SurfaceParams compute_water_base_surface(
		int biome,
		int secondary_biome,
		float edge_mix,
		float elev,
		vec2 wp,
		vec2 uv,
		vec4 scals,
		float lat_signed,
		float current_temp,
		vec2 ocean_current_v,
		vec2 wind_v,
		float dyn_ice_frac,
		vec4 pixel_noise,
		vec3 sun_dir_px,
		float pixel_night,
		EarthDaylight ed,
		float ice_cover,
		out LightingContext out_lc,
		out vec2 out_cloud_vis
// [cell-field 2026-11-18] 解析格界数据包（由 render_water_pipeline_raw 透传）。
// 关闭 PK_CELL_FIELD 时这几行被预处理剔除 ⇒ 函数原型与今日逐字相同。
#ifdef PK_CELL_FIELD
		, HexCellField field, vec4 fcls0, vec4 fcls1, vec4 fcls2
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
		, float field_water_depth
#endif
#endif
		) {

	// ── 0. ctx 构造 ───────────────────────────────────────────────────
	WaterStageCtx ctx;
	ctx.pixel_noise = pixel_noise;
	ctx.biome = biome;
	ctx.secondary_biome = secondary_biome;
	ctx.edge_mix = edge_mix;
	ctx.elev = elev;
	ctx.wp = wp;
	ctx.uv = uv;
	ctx.scals = scals;
	ctx.lat_signed = lat_signed;
	ctx.current_temp = current_temp;
	ctx.ocean_current_v = ocean_current_v;
	ctx.wind_v = wind_v;
	ctx.sun_dir_px = sun_dir_px;
	ctx.pixel_night = pixel_night;
	ctx.direct_shadow = 1.0;
	ctx.N_water = vec3(0.0, 0.0, 1.0);
	ctx.N_refract_xy = vec2(0.0);
	ctx.wave_h = 0.0;
	ctx.wave_amp_scale = 0.0;
	ctx.ice_free = 1.0;
	ctx.waves_on = false;
	ctx.wp_refract = wp;
	ctx.uv_refract = uv;
	ctx.uv_shadow_refract = uv;
	ctx.refracted_elev = elev;
	ctx.refracted_depth = 0.0;
	ctx.refracted_bed_ndotl = 0.72;
#ifdef PK_QUALITY_LOW
	ctx.quality = 0;
#elif defined(PK_QUALITY_MID)
	ctx.quality = min(visual_quality, 1);
#elif defined(PK_QUALITY_HIGH)
	ctx.quality = visual_quality;
#else
	ctx.quality = visual_quality;
#endif
	ctx.quality = water_detail_override < 0 ? ctx.quality : water_detail_override;
	ctx.ice_frac = dyn_ice_frac;
#ifdef PK_CELL_FIELD
	ctx.field = field;
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
	ctx.water_depth = field_water_depth;
#endif
	ctx.fcls0 = fcls0;
	ctx.fcls1 = fcls1;
	ctx.fcls2 = fcls2;
	ctx.shore_gap = shore_gap_from_field(field, fcls0, fcls1, fcls2);
	ctx.shore_dist_wu = shore_distance_wu(ctx.shore_gap);
	ctx.water_depth_px = vec4(0.0);
#elif defined(VT_USE_WATER_DEPTH)
	ctx.water_depth_px = visual_sample_water_depth(uv);
#else
	ctx.water_depth_px = vec4(0.0);
#endif
#if defined(PK_MOBILE_HIGH_SLIM)
	ctx.detail_oct = 1;
#else
	ctx.detail_oct = (ctx.quality >= 2) ? 2 : 1;
#endif
	{
#if defined(PK_MOBILE_ANY)
		ctx.wpw = wp;
#else
		float water_boundary_softness = clamp(water_biome_blend_radius / 2.2, 0.0, 1.0);
		float warp_for_water = water_domain_warp_strength * mix(0.45, 1.0, water_boundary_softness);
		ctx.wpw = wp + (pixel_noise.rg - vec2(0.5)) * warp_for_water * 2.0;
#endif
	}
	ctx.macro_lf = pixel_noise.g;
	ctx.macro_vlf = pixel_noise.b;

	// ── Stage 1: 水深、水体软权重、前置波面几何 ───────────────────────
	compute_offshore_depth(ctx);
	WaterWeights ww = compute_water_biome_weights(ctx);
	compute_water_wave_geometry(ctx, ww);

	// ── Stage 2: Heightmap Refraction（波面法线偏移海底高程与坐标）────
	compute_water_refraction(ctx, ww);

	// ── Stage 2.5: 折射后的地形 Horizon 阴影 + 云影（零额外采样，焦散与 BRDF 共享）
	out_lc = make_lighting_context_from_daylight(AMBIENT_FLOOR_WATER, ctx.uv_shadow_refract, ed);
	out_cloud_vis = cloud_shadow_water_visibility(uv, out_lc.local_day);
	out_lc.direct_shadow *= out_cloud_vis.x;
	out_lc.cloud_ambient = out_cloud_vis.y;
	out_lc.direct_shadow = mix(out_lc.direct_shadow, 1.0, smoothstep(0.22, 0.72, ice_cover));
	ctx.direct_shadow = out_lc.direct_shadow;

	// ── Stage 3: 深水体散射底色 C_scatter（吃折射后的海底高程/深度，沟壑与色带一起折射）
	vec3 col = hypsometric_tint(ctx.refracted_elev, true);
	col = apply_water_depth_gradient(col, ctx);
	col = apply_global_water_ripple(col, ctx);
	col = apply_open_ocean_patch(col, ctx, ww);
	col = apply_deep_ocean_layered_tint(col, ctx, ww);
	col = apply_lake_features(col, ctx, ww);
	col = apply_reef_features(col, ctx, ww);
	col = apply_kelp_features(col, ctx, ww);
#ifndef PK_WEB_WORLD_MIN
	col = apply_ocean_currents(col, ctx, ww);
#endif

	// ── Stage 4: Linear Beer-Lambert Absorption + Seabed + Fake Caustics
#ifndef PK_WEB_WORLD_MIN
	col = apply_beer_lambert_absorption(col, ctx, ww);
#endif
	// 河口羽流在 Beer-Lambert 之后叠加，防止浅海海床高透射把河口水色冲淡截断
	col = apply_estuary_plume(col, ctx, ww);

	// ── Stage 5: 表层海冰与波高明暗（绝不参与水下折射）────────────────
	col = apply_sea_ice_features(col, ctx, ww);
	vec3 N_water = vec3(0.0, 0.0, 1.0);
	col = build_water_normal_and_calm(col, ctx, ww, N_water);

	// ── Stage 6: 装配 SurfaceParams ───────────────────────────────────
	return make_water_surface_params(col, N_water, biome, ww.w_ice, ww.w_lake, ww.w_reef, ww.w_kelp);
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 2: apply_water_overlay_surface —— 海岸 halo + 浪花 + 薄冰
// ═══════════════════════════════════════════════════════════════════════
//   覆盖层；shore halo 由 shore_common 共用，role=1 表示水面侧看陆地接触。
//   estuary_flow=0：water 路径不消费 flow_accum，避免双侧 halo 干扰。
// ─────────────────────────────────────────────────────────────────────
SurfaceParams apply_water_overlay_surface(
		SurfaceParams surface,
		int biome,
		int secondary_biome,
		float edge_mix,
		float elev,
		vec2 wp,
		vec2 uv,
		vec2 wind_v,
		vec2 shore_frac,
		float dyn_ice_frac,
		float river_flow
// [cell-field 2026-11-18] 解析格界数据包（仅 PK 变体；关闭时原型与今日逐字相同）。
#ifdef PK_CELL_FIELD
		, HexCellField field, vec4 fcls0, vec4 fcls1, vec4 fcls2
#endif
		) {
	vec3 col = surface.base_color;
	float coast_sdf = abs(elev - sea_level);
	// 入海口开口掩码：河水直接汇入海面处应减弱海岸浅滩泛白、海岸光晕、陆色过渡与拍岸浪花，
	// 避免在河口横截出一条生硬的浅色海岸弧线。
	float estuary_mouth_w = smoothstep(river_threshold_low * 0.45, river_threshold_high, river_flow)
			* clamp(river_strength, 0.0, 1.0);
	// [water-flow-waves 2026-11-06] 冰面不该有滚动浪花：静态冰 biome 与动态冰量
	// 取最大，用与法线同口径的连续窗口把 foam 整段压掉（冰缘渐变不硬切）。
	float foam_ice_free = 1.0 - smoothstep(0.18, 0.60, clamp(max(
			water_static_type_mix(biome, secondary_biome, edge_mix, B_SEA_ICE),
			dyn_ice_frac), 0.0, 1.0));

	// 近岸浅水过渡：B_OCEAN 与 B_COAST 统一按连续深度（coast_sdf）平滑衰减，
	// 不再给 B_COAST 附加按格生效的常量底座，消除海岸/海洋格界上的浅色台阶与粗糙度突变。
	// REEF/KELP 保留自身浅滩语义。
	float ocean_type_w = water_static_type_mix(biome, secondary_biome, edge_mix, B_OCEAN);
	float coast_type_w = water_static_type_mix(biome, secondary_biome, edge_mix, B_COAST);
	float reef_type_w = water_static_type_mix(biome, secondary_biome, edge_mix, B_REEF);
	float kelp_type_w = water_static_type_mix(biome, secondary_biome, edge_mix, B_KELP);
	float shoal_domain_w = clamp(ocean_type_w + coast_type_w + reef_type_w + kelp_type_w, 0.0, 1.0);
	if (shoal_domain_w > 0.001) {
		float shore_dist_w = 1.0 - smoothstep(0.0, 0.045, coast_sdf);
		float special_shoal_w = reef_type_w * 0.30;
		float shoal_w = clamp(max(shore_dist_w * 0.42, special_shoal_w), 0.0, 1.0)
				* shoal_domain_w * (1.0 - estuary_mouth_w * 0.78);
		vec3 shoal_col = mix(color_coast_water, color_beach * vec3(0.78, 0.93, 1.02), 0.34);
		col = mix(col, shoal_col, shoal_w * 0.22);
		surface.roughness = mix(surface.roughness, 0.58, shoal_w * 0.18);
	}

	// SEA 2.1：海岸 / 湖岸 halo ───────────────────────────────────────
	// 60 FPS 优化：mobile 全档位跳过 shore_neighborhood 邻域 sample。
#if defined(PK_MOBILE_ANY) || (defined(PK_MOBILE_HIGH_SLIM) && !defined(PK_CELL_FIELD))
	// 无 halo —— 海面/陆面边界硬切（视觉上海岸线略硬，但不影响功能）
#else
#ifdef PK_CELL_FIELD
	// [cell-field 2026-11-18] 解析岸线（方案 §3.7）：接触度来自**世界单位岸距**
	// （shore_gap → 0.5·gap·hex_size），水 / 湖 / 海占比来自 Σ w_raw ——
	// 没有 map_index 邻域采样，晕染宽度只依赖 hex_size ⇒ 桌面与移动一致。
	ShoreSamples shore_samp = sample_shore_neighborhood_field(field, fcls0, fcls1, fcls2);
#else
	ShoreSamples shore_samp = sample_shore_neighborhood(uv, shore_frac);
#endif
	ShoreHaloResult shore_halo_r = compute_shore_halo(shore_samp, elev, 0.0, 1);
	float water_halo_w = shore_halo_r.halo_weight * (1.0 - estuary_mouth_w * 0.85);
	col = mix(col, shore_halo_r.halo_color, water_halo_w);
	surface.roughness = mix(surface.roughness, shore_halo_r.roughness_target,
							clamp(water_halo_w, 0.0, 1.0));
	// [coast-smooth 2026-06-26] 海岸过渡带（水侧）：在贴陆的一圈把水色混向"水色与陆色的中间色"，与陆侧
	// 对称收敛成一条柔和过渡带。粗细 = shore_w(贴陆接触度)×coast_smooth_width；开阔水/浅湖内部 shore_w=0
	// 不染(不发灰)。颜色 = mix(color_coast_water, color_lowland, coast_shore_land_bias) → 水色+陆色混合。
	if (coast_smooth_strength > 0.001) {
		float band = smoothstep(0.0, 1.0, clamp(shore_halo_r.shore_w * coast_smooth_width, 0.0, 1.0))
				* (1.0 - estuary_mouth_w * 0.90);
		vec3 shore_mix = mix(color_coast_water, color_lowland, coast_shore_land_bias);
		col = mix(col, shore_mix, band * coast_smooth_strength);
	}
#endif

	// SEA 2.2：海岸滚动浪花 ───────────────────────────────────────────
	// [reef 浪花修复 2026-06-25] 把 B_REEF 纳入近岸浪花判断：珊瑚礁多贴岸，原来只覆盖
	// COAST/OCEAN 会在 reef 水格处出现浪花断裂空隙（用户截图红圈）。reef 浪花用稍弱权重
	// （礁盘消浪、白沫较碎），与 coast 自然衔接、消除空隙。
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	float foam_domain_w = clamp(coast_type_w + ocean_type_w + reef_type_w + kelp_type_w, 0.0, 1.0)
			* foam_ice_free;
	if (foam_domain_w > 0.001 && water_detail_override != 0) {
		float reef_foam_scale = clamp(
			coast_type_w + ocean_type_w + reef_type_w * 0.72 + kelp_type_w * 0.50,
			0.0, 1.0);
		float wind_mag = clamp(length(wind_v), 0.0, 1.4);
		float foam_mask_raw = (1.0 - smoothstep(0.0, 0.045 * (1.0 + wind_mag * 0.18), coast_sdf))
				* (1.0 - estuary_mouth_w * 0.92);
		if (foam_mask_raw > 0.001) {
			float local_noise = 0.5;
			float sub_wave = 0.5;
			bool fine_foam = water_detail_override >= 2 || (water_detail_override < 0 && visual_quality >= 1);
			if (fine_foam) {
#if defined(PK_MOBILE_HIGH_SLIM)
				int foam_oct = 1;
#else
				int foam_oct = (water_detail_override >= 2 || visual_quality >= 2) ? 2 : 1;
#endif
				local_noise = water_fbm_cyl(wp, 0.10,
						vec2(world_time * 0.08, -world_time * 0.06) - wind_v * 0.25, foam_oct);
			}
			float main_phase = coast_sdf * 130.0 - world_time * 1.10 + local_noise * 1.20;
			float main_wave = sin(main_phase) * 0.5 + 0.5;
			if (fine_foam) {
				float sub_phase = coast_sdf * 240.0 - world_time * 1.65 + local_noise * 0.75;
				sub_wave = sin(sub_phase) * 0.5 + 0.5;
			}
			float wave_stack = main_wave * 0.82 + sub_wave * 0.18;
			float foam_mask = foam_mask_raw * (1.0 + wind_mag * 0.28);
			float foam = smoothstep(0.74, 0.98, wave_stack) * foam_mask * 0.16 * reef_foam_scale;
			float crest = smoothstep(0.95, 1.0, main_wave) * foam_mask * 0.07 * reef_foam_scale;
			float foam_w = clamp(foam + crest, 0.0, 0.24);
			col = mix(col, vec3(0.90, 0.95, 0.98), foam_w);
			surface.roughness = mix(surface.roughness, 0.82, foam_w);
			surface.ao = mix(surface.ao, 1.0, foam_w);
		}
	}
#endif

	// SEA 2.3：BLIZZARD 薄冰 ──────────────────────────────────────────
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	if (extreme_weather_ground_effect_enabled && weather_front_count > 0) {
		float ice_mask = compute_extreme_weather_mask(wp, WT_BLIZZARD);
		if (ice_mask > 0.001) {
			vec3 thin_ice = vec3(0.82, 0.88, 0.92);
			float thin_ice_w = clamp(ice_mask * 0.70, 0.0, 0.70);
			col = mix(col, thin_ice, thin_ice_w);
			surface.normal = normalize(mix(surface.normal, vec3(0.0, 0.0, 1.0), thin_ice_w * 0.55));
			surface.roughness = mix(surface.roughness, 0.28, thin_ice_w);
		}
	}
#endif
	surface.base_color = col;
	return surface;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 3: apply_water_specials —— caustics / sparkle / fresnel-water
// ═══════════════════════════════════════════════════════════════════════
//   把 v9 中混在 shade_water_surface 里的水面特殊效果（属于 stylized
//   modulator，不是 BRDF 主路径）抽出来。三段都在 BRDF 输出后 sRGB 域叠加：
//
//     - caustics    : 在 BRDF 之后，sparkle 之前；只在 REEF + day 触发。
//     - fresnel_sky : 用 sky_tint 模拟天空反射，与 BRDF 的 F_Schlick 不冲突
//                     （BRDF 给的是 albedo×F，这里给的是天空环境光反射）。
//     - sparkle     : 高频颗粒高光，纯 stylized 风味。
//
//   day_night_enabled=false 时保留当地正午日照：不再关闭波坡明暗 / 高光等方向性。
// ─────────────────────────────────────────────────────────────────────
vec3 apply_water_specials(vec3 col, SurfaceParams surface, int biome, int secondary_biome, float edge_mix, vec2 wp, int quality, float pixel_night, vec3 sun_dir_px, float ice_cover, float direct_shadow) {
	vec3 N = normalize(surface.normal);
	float day_factor = 1.0 - pixel_night;
	float ice_free = 1.0 - smoothstep(0.15, 0.65, clamp(ice_cover, 0.0, 1.0));

	// SEA 3.1：旧水下光斑 caustics 已迁至海底阶段（compute_seabed_and_caustics_linear），
	// 在 Beer-Lambert 吸收之前叠加并受 direct_shadow/云影门控，避免浅深同亮或浮在波面之上。

	// SEA 3.15：波浪天光明暗（hillshade，不依赖直射高光）─────────────────────
	//   问题：顶视 + 低菲涅尔下，只有太阳直射的镜面 glint 处能看出波浪，背光/无直射水域
	//   一片死蓝。这里给波浪法线沿「太阳方位」做一层漫反射明暗：迎光波坡提亮、背光波坡压暗，
	//   全水面（含阴影侧）都显出起伏。平静/冰面 N≈+z → slope≈0 自动归零；夜侧整体减弱。
#if !defined(PK_MOBILE_ANY)
	if (water_wave_shade_strength > 0.001) {
		vec2 sun_h = sun_dir_px.xy;
		vec2 light_az = (length(sun_h) > 1e-4) ? normalize(sun_h) : vec2(0.0, 1.0);
		float slope_lit = dot(N.xy, light_az);  // 波坡沿光方位投影：迎光 + / 背光 −
		float shade = clamp(slope_lit * water_wave_shade_strength, -0.60, 0.60);
		float amp = mix(0.45, 1.0, day_factor);  // 夜侧仍留一点天光起伏
		col *= (1.0 + shade * amp);
	}
#endif

	// SEA 3.16：水体次表面散射（SSS，廉价近似）──────────────────────────────
	//   低太阳/逆光时阳光穿过薄波层 → 迎光波坡透出青绿透亮（前向散射）。无需厚度纹理：
	//   facing=波坡迎太阳方位，wave_act=(1-N.z) 波动强度（平静/冰面≈0 自动归零），
	//   low_sun=掠射加权（日出日落更明显）。叠的是颜色(青绿)而非亮度，与 hillshade 区分。
	//   mid+ 档(visual_quality>=1)启用。
#if !defined(PK_MOBILE_ANY)
	if (quality >= 1 && water_sss_strength > 0.001) {
		vec2 sun_h = sun_dir_px.xy;
		vec2 light_az = (length(sun_h) > 1e-4) ? normalize(sun_h) : vec2(0.0, 1.0);
		// [sss-calibration-fix 2026-06-29] 波浪法线很缓（|N.xy|≈0.1），旧版 pow(facing,3)×(1-N.z)*2.5
		// 把信号压到 ~0.001 → 完全不可见。改：先用 gain 把迎光坡度放大到可用域再取幂；平静/冰面
		// N≈+z → facing≈0 自动归零，不再需要会把信号压没的 wave_act。
		float facing = clamp(dot(N.xy, light_az) * 5.0, 0.0, 1.0);
		float low_sun = 1.0 - clamp(sun_dir_px.z, 0.0, 1.0);
		float sss = pow(facing, water_sss_power) * water_sss_strength
				* day_factor * mix(0.55, 1.0, low_sun);
		col += water_sss_color * sss;
	}
#endif

#ifndef PK_WATER_FLAT_LOW
	// SEA 3.2：菲涅尔天空反射（与 BRDF 的 F_Schlick 互补） ──────────────
	if (water_fresnel_enabled && water_detail_override != 0) {
		float F;
		if (quality <= 1) {
			// 顶视正交：视线近乎垂直水面，菲涅尔反射本应很弱。旧的 0.30 平值在快进/低画质下
			// 把整片洋面糊上一层天空色 → 偏白。降到 0.16 让深海蓝重新主导。
			F = 0.16;
		} else {
			// Schlick 形式保留水体 0.04 垂直基础反射，并用 3 次幂让顶视波浪陡坡显出细腻天空反光。
			float ndotv = clamp(N.z, 0.0, 1.0);
			F = 0.04 + 0.36 * pow(1.0 - ndotv, 3.0);
		}
		// [sky-sh-ambient] 天空反射用方向化 L1 球谐天光（按波浪法线 N 取样）：波面朝天顶/朝太阳
		// 方位会反射不同天色 → 水面浮现随法线变化的光影（这才是球谐补光在水面的体现），
		// 而非平铺一层 tod_ambient_color。flat 水面(N≈+z)≈原值，故无回归；波纹处显出体积。
		vec3 sky_tint = sky_ambient_srgb(1.0 - pixel_night, N,
			tod_ambient_color, tod_sun_color, sun_dir_px) * mix(1.0, 0.70, pixel_night);
#if defined(PK_SKY_HAS_REFLECTION)
		if (sky_ibl_bound && sky_specular_bound) {
			vec3 env_reflection = sky_sample_prefiltered_reflection(
				reflect(-VIEW_DIR_TOP_DOWN, N), surface.roughness, 1.0 - pixel_night);
			sky_tint = sky_linear_to_srgb(env_reflection) * mix(1.0, 0.70, pixel_night);
		}
#endif
		col = mix(col, sky_tint, F * water_reflection_strength * mix(0.35, 1.0, ice_free));
	}

	// SEA 3.3：sparkle 高频颗粒高光 ────────────────────────────────────
#if !defined(PK_MOBILE_ANY) || !defined(PK_WEB_TEXTURE_BUDGET)
	bool sparkle_detail = water_detail_override >= 2;
#ifndef PK_MOBILE_ANY
	sparkle_detail = sparkle_detail || (water_detail_override < 0 && quality >= 1);
#endif
	if (sparkle_detail && water_sparkle_enabled) {
		vec3 L = normalize(sun_dir_px);
		vec3 H = normalize(L + VIEW_DIR_TOP_DOWN);
		float NdotH = max(dot(N, H), 0.0);
		float NdotL = max(dot(N, L), 0.0);
		float rough = clamp(surface.roughness, 0.04, 1.0);
		float rough_window = 1.0 - smoothstep(0.18, 0.72, rough);
		float sun_vis = day_factor * clamp(direct_shadow, 0.0, 1.0) * smoothstep(0.02, 0.18, L.z);

		// 纯波面法线驱动的双瓣太阳镜面高光（不用低频噪声云斑裁剪，100% 贴合真实海浪法线，无经线拉伸）：
		//   1) soft_spec ：紧贴波峰迎光面的柔和光晕
		//   2) sharp_spec：精准命中 N≈H 的锐利波脊高光，随当前海浪法线自然流动闪烁
		float soft_spec = pow(NdotH, mix(36.0, 88.0, 1.0 - rough)) * 0.22;
		float sharp_spec = pow(NdotH, mix(180.0, 420.0, 1.0 - rough)) * 1.15;
		vec3 glint_col = mix(tod_sun_color, vec3(1.0, 0.99, 0.94), 0.35);
		vec3 glint_add = glint_col * (soft_spec + sharp_spec)
				* NdotL * rough_window * water_reflection_strength * sun_vis * mix(0.25, 1.0, ice_free);
		col += min(glint_add, vec3(0.55));

		// Fade the finest noise as it shrinks on screen; retain the broad glint.
#if !defined(PK_MOBILE_HIGH_SLIM)
		float sparkle_visibility = 1.0 - smoothstep(0.8, 2.4, pixel_world_size);
		if (sparkle_visibility > 0.0) {
			vec2 sp_uv = water_world_noise_uv(wp, 0.12, vec2(world_time * 1.6, -world_time * 1.1));
			float sparkle = texture(noise_tex, sp_uv).g;
			float spark_mask = smoothstep(0.86, 0.98, sparkle) * pow(NdotH, 16.0);
			vec3 day_sparkle_col = vec3(1.03, 1.02, 0.96);
			vec3 night_sparkle_col = vec3(0.76, 0.86, 1.03);
			vec3 sparkle_col = mix(day_sparkle_col, night_sparkle_col, pixel_night);
			float base_intensity = 0.028;
			float intensity = mix(base_intensity, base_intensity * 0.45, pixel_night);
			float night_freq_scale = mix(1.0, 0.55, pixel_night);
			spark_mask *= night_freq_scale * clamp(direct_shadow, 0.0, 1.0);
			col = mix(col, col * sparkle_col, spark_mask * intensity * sparkle_visibility);
		}
#endif
	}
#endif
#endif // PK_WATER_FLAT_LOW
	return col;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 4: shade_water_surface —— 主光照入口（BRDF + specials）
// ═══════════════════════════════════════════════════════════════════════
//   [water-optical-overhaul 2026-12-01] LightingContext 已在 render_water_pipeline_raw
//   前置构造一次（供海底粗法线与焦散复用山影/云影），此处直接消费，零重复采样。
// ─────────────────────────────────────────────────────────────────────
vec3 shade_water_surface(SurfaceParams surface, LightingContext lc, vec2 cloud_visibility,
		int biome, int secondary_biome, float edge_mix, vec2 wp, int quality,
		float pixel_night, vec3 sun_dir_px, float ice_cover) {
	vec3 lit = evaluate_brdf(surface, lc, SPEC_MAX_WATER_LEGACY, SPEC_MIN_WATER_LEGACY);
	// [terrain-horizon 2026-07-03] 水面阴影先压 BRDF 结果，再叠加 fresnel/sparkle，
	// 让高光与波浪可以覆盖在阴影之上；强度比陆地轻，避免水面变脏。
	float cast_shadow = clamp((1.0 - lc.direct_shadow) * lc.local_day, 0.0, 1.0);
	float cloud_cast_shadow = clamp((1.0 - cloud_visibility.x) * lc.local_day, 0.0, 1.0);
	cast_shadow = clamp(cast_shadow - cloud_cast_shadow, 0.0, 1.0);
	if (cast_shadow > 0.001) {
		float water_floor = mix(1.0, terrain_horizon_cast_floor, 0.38);
		lit *= mix(1.0, water_floor, cast_shadow);
	}
	// stylized water specials —— 在阴影之后叠加（fresnel-sky / sparkle / SSS 覆盖阴影）
	lit = apply_water_specials(lit, surface, biome, secondary_biome, edge_mix,
		wp, quality, pixel_night, sun_dir_px, ice_cover, lc.direct_shadow);
	return lit;
}


// ═══════════════════════════════════════════════════════════════════════
// SEA 5: render_water_pipeline —— 顶层调度
// ═══════════════════════════════════════════════════════════════════════
//   前置光照/阴影上下文 → base surface（折射/海底/焦散/Beer-Lambert）→ overlay → shade。
// ─────────────────────────────────────────────────────────────────────
vec3 render_water_pipeline_raw(
		int biome,
		int cover,
		int secondary_biome,
		int secondary_cover,
		float edge_mix,
		float elev,
		vec2 wp,
		vec2 uv,
		vec4 scals,
		float lat_signed,
		float current_temp,
		vec2 ocean_current_v,
		vec2 wind_v,
		float dyn_ice_frac,
		vec2 shore_frac,
		vec4 pixel_noise
#ifdef PK_CELL_FIELD
		, HexCellField field, vec4 fcls0, vec4 fcls1, vec4 fcls2
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
		, float field_water_depth
#endif
#endif
		) {
	// ── 前置日照参数（horizon 阴影在 compute_water_base_surface 的折射阶段之后采样）──
	float pixel_night = day_night_enabled ? (1.0 - solar_day_factor(compute_solar_elevation(uv, lat_signed))) : 0.0;
	vec3 physical_sun = day_night_enabled ? compute_sun_dir_enu(uv, lat_signed) : compute_eternal_visual_sun_dir(lat_signed);
	vec3 sun_dir_px = (day_night_enabled && !tod_latitude_sun_enabled)
			? normalize(tod_sun_dir) : physical_sun;
	EarthDaylight ed = eval_earth_daylight_from_sun(physical_sun, day_night_enabled);
	float ice_cover = max(
		water_static_type_mix(biome, secondary_biome, edge_mix, B_SEA_ICE),
		clamp(dyn_ice_frac, 0.0, 1.0));
	if (cloud_shadow_debug_mode > 0 || terrain_horizon_debug_view == 1 || terrain_horizon_debug_view == 2) {
		LightingContext dbg_lc = make_lighting_context_from_daylight(AMBIENT_FLOOR_WATER, uv, ed);
		vec2 dbg_cloud = cloud_shadow_water_visibility(uv, dbg_lc.local_day);
		dbg_lc.direct_shadow *= dbg_cloud.x;
		dbg_lc.direct_shadow = mix(dbg_lc.direct_shadow, 1.0, smoothstep(0.22, 0.72, ice_cover));
		if (cloud_shadow_debug_mode > 0) {
			float debug_value = cloud_shadow_debug_value(uv, dbg_lc.local_day);
			return vec3(clamp(debug_value, 0.0, 1.0));
		}
		if (terrain_horizon_debug_view == 1) {
			return vec3(clamp((1.0 - dbg_lc.direct_shadow) * dbg_lc.local_day, 0.0, 1.0));
		}
		return vec3(dbg_lc.direct_shadow);
	}

	LightingContext lc;
	vec2 cloud_visibility;
	vec2 wave_wind = wind_v;
#if defined(PK_SURFACE_WIND_INCLUDED) && !defined(PK_WATER_FLAT_LOW)
	if (pk_surface_wind_active() && water_waves_enabled && water_detail_override != 0 && ice_cover < 0.62) {
		vec4 local = pk_surface_wind(wp);
		wave_wind = local.xy * (0.56 + 0.28 * local.w + 0.16 * local.z);
	}
#endif
	SurfaceParams surface = compute_water_base_surface(
		biome, secondary_biome, edge_mix, elev, wp, uv, scals, lat_signed,
		current_temp, ocean_current_v, wave_wind, dyn_ice_frac, pixel_noise,
		sun_dir_px, pixel_night, ed, ice_cover, lc, cloud_visibility
#ifdef PK_CELL_FIELD
		, field, fcls0, fcls1, fcls2
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
		, field_water_depth
#endif
#endif
		);
	// Underwater resources (oil/gas seeps, fish shoals) are drawn by ResourceVisualLayer's
	// MultiMesh pass, not here: the terrain shader carries no per-resource cost.
	float bloom_cover_w = mix(
		(cover == CV_PELAGIC_BLOOM) ? 1.0 : 0.0,
		(secondary_cover == CV_PELAGIC_BLOOM) ? 1.0 : 0.0,
		clamp(edge_mix, 0.0, 0.5));
	if (bloom_cover_w > 0.001) {
		float bloom = 0.5;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
		if (visual_quality >= 1) {
			bloom = water_fbm_cyl(wp, 0.014, vec2(world_time * 0.010, -7.0), 2);
		}
#endif
		vec3 bloom_col = vec3(0.18, 0.52, 0.40);
		surface.base_color = mix(surface.base_color, bloom_col,
			clamp(0.20 + (bloom - 0.5) * 0.14, 0.0, 0.34) * bloom_cover_w);
	}
	surface = apply_water_overlay_surface(
		surface, biome, secondary_biome, edge_mix, elev, wp, uv, wave_wind, shore_frac,
		dyn_ice_frac, scals.g
#ifdef PK_CELL_FIELD
		, field, fcls0, fcls1, fcls2
#endif
		);
	int lighting_quality = water_detail_override < 0 ? visual_quality : water_detail_override;
	return shade_water_surface(
		surface, lc, cloud_visibility, biome, secondary_biome, edge_mix, wp,
		lighting_quality, pixel_night, sun_dir_px, ice_cover);
}

vec3 render_water_pipeline(
		int biome,
		int cover,
		int secondary_biome,
		int secondary_cover,
		float edge_mix,
		float elev,
		vec2 wp,
		vec2 uv,
		vec4 scals,
		float lat_signed,
		float current_temp,
		vec2 ocean_current_v,
		vec2 wind_v,
		float dyn_ice_frac,
		vec2 shore_frac,
		vec4 pixel_noise
#ifdef PK_CELL_FIELD
		, HexCellField field, vec4 fcls0, vec4 fcls1, vec4 fcls2
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
		, float field_water_depth
#endif
#endif
		) {
	return render_water_pipeline_raw(
		biome, cover, secondary_biome, secondary_cover, edge_mix, elev,
		wrap_world_pos(wp), uv, scals, lat_signed, current_temp,
		ocean_current_v, wind_v, dyn_ice_frac, shore_frac, pixel_noise
#ifdef PK_CELL_FIELD
		, field, fcls0, fcls1, fcls2
#if defined(PK_WATER_ONLY) || defined(PK_QUALITY_LOW)
		, field_water_depth
#endif
#endif
		);
}
