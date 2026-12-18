// biome_detail.gdshaderinc
// ─────────────────────────────────────────────────────────────────────────
// 职责：每个 biome 的"程序化贴图"——用 fbm / voronoi 噪声让大块地表内部产生
//        具有地理含义的细节调制（森林冠层斑驳 / 沙丘走向 / 高山岩纹 / 红树根 /
//        盐沼晶体 / 荒原沉积层条纹 / ...）。返回乘性 modulator（围绕 1.0）。
// 调用方：fragment() 陆地分支在 vegetation tint 与湿度调制之间调用一次。
// 依赖（caller 必须先 include）：
//   - uniforms.gdshaderinc：B_* 常量。
//   - common_noise.gdshaderinc：fbm / voronoi_cell。
// 性能（PERF）：本函数是 fragment 内单像素 fbm 调用的最大集中地。最差路径
//                （B_JUNGLE）：1 次 voronoi + 3 次 fbm（octaves 3/3/1）≈ 8 个
//                octave 的噪声 fetch。其他 biome 通常 1~2 次 fbm + 0~1 次
//                voronoi。分档：
//                  - 移动端 / 桌面 visual_quality<=1 + 已绑 terrain_detail_tex → 读烘焙 L8
//                  - 桌面 visual_quality>=2 → **完整 per-biome 程序配方**（不因 tiled
//                    绑了 L8 而早退；否则高画质永远看不到沙丘/林冠等纹理）
//                  - visual_quality==0 → 恒等 1.0
//
// 每个 biome 的噪声配方一览（方便手动调整某一种地表）：
//   B_FOREST   : voronoi(0.30) + fbm(0.40, oct=3)             — 林冠斑驳
//   B_GRASSLAND: fbm(0.18, 3) + fbm(0.45, 1)                  — 草地起伏 + 微纹
//   B_DESERT   : sin(wp · dune_dir + fbm(0.06,1)) + fbm(0.30,1)— 沙丘走向 + 微沙
//   B_HILL     : fbm(0.20, 3) + fbm(0.45, 1)                  — 丘陵起伏 + 微纹
//   B_MOUNTAIN : fbm(0.30, 4) + voronoi(0.16)                 — 岩纹 + 大块山体
//   B_PLAIN    : fbm(0.12, 3) + fbm(0.40, 1)
//   B_TUNDRA   : fbm(0.16, 3)
//   B_SNOW     : fbm(0.20, 3) + fbm(0.50, 1)
//   B_SWAMP    : fbm(0.55, 3) + fbm(0.18, 2)                  — 水洼 + 泥纹
//   B_JUNGLE   : voronoi(0.45) + fbm(0.55, 3) + fbm(1.20, 1)  — 林冠 + 中层 + 微纹
//   B_SAVANNA  : fbm(0.16, 3) + voronoi(0.22)                 — 草 + 散点树丛
//   B_TAIGA    : voronoi(0.34) + fbm(0.40, 3) + fbm(0.65, 2)
//   B_STEPPE   : fbm(0.14, 3) + fbm(0.50, 1)
//   B_SHRUBLAND: voronoi(0.36) + fbm(0.30, 3)
//   B_MANGROVE : fbm(0.50, 3) + voronoi(0.55)
//   B_GLACIER  : fbm(0.18, 3)                                 — 冰起伏
//   B_DELTA    : fbm(0.35, 3) + fbm(0.55, 2)
//   B_OASIS    : voronoi(0.40) + fbm(0.50, 3)                 — 绿洲核心 + 周围沙渐变
//   B_SALT_FLAT: voronoi(1.10) + voronoi(0.30)                — 晶体 + 大块裂纹
//   B_BADLANDS : sin(y + fbm(0.12,2)) + fbm(0.40, 3)          — 横向沉积层
//
// [pixel-scale-detail 2026-11-03] 近景高频（手机主路径）：上面所有配方都是**固定世界
// 尺度**（k=0.12~1.20 ⇒ 纹素 5.5~0.83 world units），相机放大时被等比拉大；移动端更
// 彻底——它走 baked L8（单通道烘焙细节，纹素 ≈2 world units），近景完全没有高频。
// 现在对外入口 procedural_biome_detail() = 原配方 + 一层常量世界尺度的高频颗粒，
// 只按「参照图层的纹素投影到几个屏幕像素」交叉淡入（pk_near_detail_blend）。
// 低频项频率一律不动 ⇒ 缩放时 biome 大斑块不跳变；高频层世界尺度常量 ⇒ 纹理不游动。
// ─────────────────────────────────────────────────────────────────────────

// ─── 锐利程序化贴图（不依赖 hex，世界坐标连续） ─────────────────────────

const float TERRAIN_DETAIL_BAKE_MIN = 0.70;
const float TERRAIN_DETAIL_BAKE_MAX = 1.30;

float terrain_macro_amplitude(int biome) {
	// [albedo-visibility 2026-07-31] 烘焙 L8 路径的幅度整体抬高：旧值 ±6~9% 在强法线
	// 明暗下几乎不可见。移动端/中画质仍走这条廉价路径，需要能读出地表差异。
	if (biome == B_MOUNTAIN || biome == B_HILL || biome == B_BADLANDS || biome == B_MESA) {
		return 0.16;
	}
	if (biome == B_FOREST || biome == B_JUNGLE || biome == B_TAIGA || biome == B_MANGROVE) {
		return 0.14;
	}
	if (biome == B_DESERT || biome == B_COLD_DESERT || biome == B_SALT_FLAT) {
		return 0.13;
	}
	if (biome == B_SWAMP || biome == B_DELTA || biome == B_FLOODPLAIN || biome == B_MOOR) {
		return 0.10;
	}
	if (biome == B_SNOW || biome == B_GLACIER) {
		return 0.07;
	}
	return 0.11;
}

#ifdef VT_USE_TERRAIN_DETAIL
vec3 baked_biome_detail(int biome, vec2 uv) {
	float d = visual_sample_terrain_detail(uv).r;
	float signal = clamp((mix(TERRAIN_DETAIL_BAKE_MIN, TERRAIN_DETAIL_BAKE_MAX, d) - 1.0)
			/ max(TERRAIN_DETAIL_BAKE_MAX - 1.0, 0.001), -1.0, 1.0);
	return vec3(1.0 + signal * terrain_macro_amplitude(biome));
}
#endif

// 对外入口：全平台全档位移除程序化群系细节，直接返回中性调制因子。
vec3 procedural_biome_detail_base(int biome, vec2 wp, vec2 uv) {
	return vec3(1.0);
}

vec3 procedural_biome_detail(int biome, vec2 wp, vec2 uv) {
	return vec3(1.0);
}

// ─── [landform 轴可视化 2026-06-25] 地貌专属着色配方 ─────────────────────────
// 职责：给"没有专属 terrain biome、仅靠高程无法辨识"的地貌补充视觉特征。
// 只处理 terrain 表达不了的 5 种：VOLCANO / PLATEAU / CANYON / RIFT_VALLEY / PEAK；
// 其余地貌（PLAIN/LOWLAND/HILL/MOUNTAIN/DELTA/BADLANDS/SALT_FLAT/水体）已由 terrain
// 着色覆盖，直接返回原色（emission=0）。
// 入参：landform id、世界坐标 wp、当前底色 col、坡度 slope_mag、河流距离场 flow、
//       到当前六边形边界的连续距离 edge_distance。边界距离由烘焙场/解析场提供，
//       没有边界层时为 1，保持旧版整格行为。
// 返回 vec4：rgb=调制后底色，a=自发光强度（仅火山口 > 0，caller 乘 lava 色写入 emission）。
// 性能：仅匹配到的地貌像素才跑 voronoi/fbm；其余 early-return。mobile / q<1 走廉价纯色 tint。
vec4 landform_visual(
		int landform,
		vec2 wp,
		vec3 col,
		float slope_mag,
		float flow,
		float edge_distance,
		float volcano_w) {
	if (volcano_w > 0.001) {
		// 火山改为跨格界连续权重 + 受控玄武岩/凝灰岩色板：
		// 1) 用 volcano_w（PK_CELL_FIELD 下为三格 w_raw 平滑插值）自然延伸到环脊内壁，
		//    不再依赖 nearest 格界硬切和 boundary_fade，消除雪地里的白色描边。
		// 2) 不再对暗山地底色做 0.62×0.76 乘性压暗；改用受控 sRGB 目标色并保留原贴图
		//    的局部明度肌理，陡壁/脊线偏暖灰稍亮、火山口中心偏炭褐，避免塌成死黑。
		float col_luma = max(dot(col, vec3(0.299, 0.587, 0.114)), 0.001);
		float detail_mod = clamp(col_luma / 0.38, 0.72, 1.32);
		float cone_w = smoothstep(0.08, 0.65, volcano_w);
		float wall_w = smoothstep(0.18, 0.58, slope_mag);
		float core_w = smoothstep(0.62, 0.94, volcano_w) * (1.0 - wall_w * 0.55);
		vec3 basalt_ash = vec3(0.33, 0.31, 0.30);
		vec3 basalt_ridge = vec3(0.43, 0.39, 0.36);
		vec3 caldera_core = vec3(0.26, 0.22, 0.21);
		vec3 volcano_col = mix(basalt_ash, basalt_ridge, wall_w);
		volcano_col = mix(volcano_col, caldera_core, core_w);
		volcano_col *= mix(1.0, detail_mod, 0.55);
		float blend_w = cone_w * mix(0.68, 0.92, wall_w);
		return vec4(mix(col, volcano_col, blend_w), 0.0);
	}
	if (landform == LF_PLATEAU) {
		// 高原：平顶冷调微提亮 + 崖壁（高坡度）压暗描边，突出"抬升台地"轮廓
		float wall = smoothstep(0.18, 0.55, slope_mag);
		vec3 top = col * vec3(1.02, 1.02, 1.05);
		vec3 wallc = col * vec3(0.80, 0.76, 0.70);
		return vec4(mix(top, wallc, wall), 0.0);
	}
	if (landform == LF_CANYON) {
		// landform id 为 nearest 字段，不能驱动整格明暗。只在连续的坡壁和河道外缘
		// 施加克制的暖岩色；河流本体和没有几何特征的谷底保持原色。
		float wall = smoothstep(0.24, 0.62, slope_mag);
		float bank = smoothstep(river_threshold_low * 0.56, river_threshold_low * 0.94, flow)
				* (1.0 - smoothstep(river_threshold_low, river_threshold_high, flow));
		float dry_land = 1.0 - smoothstep(river_threshold_low, river_threshold_high, flow);
		float rock_mask = clamp(wall * 0.42 + bank * 0.24, 0.0, 0.48) * dry_land;
		vec3 warm_rock = col * vec3(1.055, 0.985, 0.925);
		vec3 rgb = mix(col, warm_rock, rock_mask);
		return vec4(rgb, 0.0);
	}
	if (landform == LF_RIFT_VALLEY) {
		// 裂谷仅保留很弱的坡壁材质提示，体积完全由连续 normal/horizon 表达。
		float wall = smoothstep(0.30, 0.68, slope_mag) * 0.22;
		return vec4(mix(col, col * vec3(1.035, 0.985, 0.945), wall), 0.0);
	}
	if (landform == LF_PEAK) {
		// 高峰：裸岩更冷亮（积雪由雪盖层负责，这里只轻微提冷调岩色）
		return vec4(col * vec3(0.98, 1.00, 1.05), 0.0);
	}
	return vec4(col, 0.0);
}
