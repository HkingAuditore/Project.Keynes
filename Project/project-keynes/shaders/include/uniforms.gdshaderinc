// uniforms.gdshaderinc
// ─────────────────────────────────────────────────────────────────────────
// 职责：world_map.gdshader 的全部 uniform / 常量 / varying 声明集中地。
//        所有"shader 的输入"都在本文件，shader 的"输出"分散在各个 helper include。
// 调用方：world_map.gdshader（主 shader）必须最早 include 本文件。
//         所有 helper include（biome_color / vegetation / weather_front / ...）
//         都假设本文件的 uniform/常量已经在 caller-scope 中可见。
// 依赖：无（叶子模块）。
// 兼容铁律：
//   - 本文件所有 uniform 的【名称 / 类型 / hint 修饰（hint_range / source_color /
//     filter_* / repeat_* / hint_default_black）/ 默认值】对 GDScript 端
//     set_shader_parameter("...") 与 world_map_material.tres 必须 100% 保持不变。
//   - 所有 B_* / V_* / CV_* / WT_* 常量名与数值不可改动（CPU 端 enum 与之对齐）。
//   - MAX_WEATHER_FRONTS=16 不可改（CPU 端会照此大小裁剪 weather_front_* 数组）。
// 性能（PERF）：无。本文件只声明，运行时无开销。
// ─────────────────────────────────────────────────────────────────────────


// =========================================================================
// 【纹理输入组】
// =========================================================================
// world_map.gdshader v9.atlas：高分辨率地理仿真渲染
//   height_tex       (RGBA8, hm_size, LINEAR)
//                     RG = 16-bit 归一化海拔 [0,1]，解码 (R*256 + G) / 257
//                     B  = river flow SDF [0,1]（原独立 flow_tex；Web 省 1 sampler）
//                     A  = 0（保留）
//   terrain_horizon_tex (RGBA8, hm_size, NEAREST)
//                     8 directions horizon angle, high/low nibble packed; shader manually filters after unpack
//   map_index_atlas  (RGBA8, derived_size, NEAREST)
//                     R = biome id
//                     G/B = cell.index low/high byte
//                     A = landform id
// scalar/vector 与旧 dynamic/smooth/ecology per-pixel atlas 已退役：
// moisture/temp/snow/ice/eco 改由 per-cell LUT 提供，flow/风场视觉退化为中性值。
// [terrain-normal-bake 2026-06-25 / packed-surface 2026-11-01] 生成期烘焙的地形静态表面。
// 非 tiled 的 world_map 地形程序把两张 RGBA8 打包进 visual_tile_sampling 声明的
// 2 层 sampler2DArray `terrain_surface_tex`（layer0=normal，layer1=relief），省 1 个采样槽：
//   2D terrain_normal_tex (RGBA8)：RG = 粗法线 xy（0.5+n*0.5），BA = 近景高度细节坡度，
//     仅供只开 VT_USE_TERRAIN_NORMAL 的其它层（植被/建筑/资源/贸易）使用；
//   array layer0 = normal（同上布局），layer1 = relief（RG 粗段 / BA 细段分地形细节坡度）。
// 纹理静态 → 运行期每像素 1-2 次采样拿全部法线/细节，两端都不再做 height 邻域差分。
// bound=false（旧存档/未 rebake/单 tile pass 失败）时退化为"只有粗法线"或平地法线。
uniform bool terrain_normal_tex_bound = false;
uniform bool terrain_relief_tex_bound = false;
// [terrain-horizon 2026-07-03] RGBA8 nibble-packed 8-direction horizon angle：
// R=E/NE, G=N/NW, B=W/SW, A=S/SE（high/low nibble）。只用于遮蔽直射光。
uniform bool terrain_horizon_tex_bound = false;
uniform float terrain_horizon_max_angle = 1.309; // ~75 degrees
uniform float terrain_horizon_softness = 0.30;
// [macro-relief 2026-11-06] 加强宏观地形遮蔽，让山脊背光面与谷地的总体走向
// 在中远景仍保持可读；renderer 同步放宽到 1.20，避免运行时 clamp 回 1.0。
uniform float terrain_horizon_strength = 1.20;
uniform float terrain_horizon_cast_floor = 0.82;
uniform int terrain_horizon_debug_view = 0; // 0=off, 1=shadow mask, 2=direct visibility
// [terrain-gi 2026-07-31] 同一张 horizon 图派生的全局光照量。设计与推导见
// docs/cpp-dots-runtime/terrain-gi-bake.md。三个 gi_*_strength 全部归零即可精确
// 回退到接入 GI 之前的行为，这是视觉回归定位的主要手段。
//   gi_horizon_lut[n] = vec3(cos²(h_n), cos(m_n), sin(m_n))，h_n = n/15·max_angle，
//   m_n = (h_n + π/2)/2。由 HexRenderer 按 terrain_horizon_max_angle 预计算推送，
//   让 shader 在解 4-bit 量化角时不出现任何三角函数调用。
//   gi_lut_bound=false（未推送/旧 renderer）时 AO 与 bent normal 退化为中性值，
//   绝不能让未初始化的全零表把地表打黑。
uniform bool gi_lut_bound = false;
uniform vec3 gi_horizon_lut[16];
uniform float gi_ao_strength : hint_range(0.0, 1.0) = 0.95;
// V_sky 的下限。几何遮蔽算出的 0 意味着"看不到任何天空"，但真实峡谷底部仍被岩壁多次
// 散射照亮；没有下限时封闭地形会被压成死黑，暗部还会把地表 dither 的对比度一并放大。
uniform float gi_ao_floor : hint_range(0.0, 1.0) = 0.38;
// 0=双线性（保留高频残差）；1=2×2 箱式低通。AO 与 bent normal 共用，不增加采样次数。
uniform float gi_ao_smoothing : hint_range(0.0, 1.0) = 0.75;
// 环境光查询法线向 bent normal 偏转的比例。**1.0 会完全丢弃几何法线**，让环境光只跟随
// 4-bit × 8 扇区的量化方向，出现块状跳变；保持在 0.5 以下才是"倾斜"而非"替换"。
uniform float gi_bent_strength : hint_range(0.0, 1.0) = 0.45;
uniform float gi_normal_floor : hint_range(0.0, 1.0) = 0.80;
uniform float gi_bounce_strength : hint_range(0.0, 8.0, 0.01) = 0.18;
// 0=off 1=sky visibility 2=bent normal 3=occluder cell id 4=bounce only
// 5=白模光照（底色换中性灰，光照全保留）
uniform int gi_debug_view = 0;
// [terrain-gi 档 2] per-cell 弹射代表色（RGBA8 NEAREST，与 enum/dyn/eco 同 lut_dims 网格）。
// RGB=该 cell 当前地表代表色，A=有效性/强度缩放（0=水体或 map 外，不参与弹射）。
// 刻意是近似量而非 fragment albedo 的精确镜像：弹射项乘了 (1-V_sky) 与 ≤0.3 的增益，
// 能量占比极低，公式偏差不可见，不值得再引入一处必须永久同步的 CPU/GPU 双份实现。
// [pk-web-texture-budget] 唯一消费者 gi_evaluate_bounce() 整体挂在
// #ifdef VT_USE_GI_OCCLUDER 下（见 brdf.gdshaderinc）；该宏关闭时一并裁掉声明。
#if !defined(PK_WEB_TEXTURE_BUDGET) && !defined(PK_NATIVE_LOW_LIGHTING)
uniform sampler2D bounce_lut : filter_nearest, repeat_disable;
#endif
uniform bool gi_bounce_bound = false;
// [river-render-restore 2026-06-19 / height-flow-pack 2026-08-06]
// 河流 SDF：Legacy/Tiled 均读 height*.B（RGBA8）。
// has_flow_tex=false 时视觉降级为无河（不可靠"未绑采样得 0"）。
// [water-depth-tex 2026-06-26] 海/湖统一归一水深（R8, derived_size）：R = 水深 [0,1]，0=岸/陆、
// 1=最深。C++ 生成期算好 per-cell（海洋 1-E/sea + 湖泊湖岸→湖心碗形），bake 经 pixel_to_cell_index
// 扇出。water_pipeline 用它做深浅着色，单次采样取代旧"海洋 5×5 height 邻域 + 湖泊 16× biome 多半径"。
// has_water_depth_tex=false（未烘焙/旧存档/fused 失败）时回退旧逐邻域估算。
uniform bool has_water_depth_tex = false;
// [terrain-detail-bake 2026-07-05 / web-high-features 2026-11-01] 静态 biome 内部细节调制。
// tiled 桌面用 visual_terrain_detail_tiles 数组；非 tiled（含 Web）改读共享
// terrain_surface_tex 的 layer2（见 visual_tile_sampling），本 bool 只服务 tiled 路径。
uniform bool has_terrain_detail_tex = false;
uniform bool has_terrain_edge_data = false;
// 归一化到 bake 的 0.90 hex 中心距差范围；只混合视觉量，不改变权威状态。
uniform float terrain_ecotone_width = 0.84;
uniform float terrain_ecotone_noise = 0.22;
// [terrain-material-tiles] 四方连续材质族数组。只在 HIGH 且运行时成功绑定时
// 采样；其它画质继续使用 terrain_detail_tex / 程序化旧路径。
// [pk-web-texture-budget 2026-08-06] Compatibility 预算砍掉 eco_lut 后腾出 1 槽，
// 材质数组重新纳入；height+flow 合并后再腾 1 槽。
// [cell-field-web 2026-11-18] **槽位数字不要再写在本注释里**：上面那句"现为
// height/horizon/map_index/noise/enum/dyn/material = 7，留 1 裕量"已经过时 —— 实测是
// **8 张**，正好顶到设备上限，一丁点裕量都没有（这正是 W2 要删旧三槽的原因）。
// 唯一权威口径 = `tests/world/terrain_shader_variant_test.gd` 的 sampler 普查
// （逐变体**等值**断言，多一个少一个都要人确认，不是阈值）。当前事实（方案 §3.3 第 5 条）：
//   Web/Compatibility 陆地 OFF = 8：height / map_index / enum / dyn / material /
//     terrain_surface / horizon / noise；
//   Web/Compatibility 陆地 **PK**（PK_CELL_FIELD_NO_LEGACY_LUT）= **6**：height / horizon /
//     noise / material / terrain_surface / cell_table —— 旧三槽退役（-3）、
//     cell_table 补 1。
// 微纹理仍裁掉（材质激活时本就跳过；未激活走 procedural）。
#ifndef PK_WATER_ONLY
uniform sampler2DArray terrain_material_tex : filter_linear_mipmap, repeat_enable;
#endif
uniform bool terrain_material_tex_bound = false;
uniform bool terrain_materials_enabled = true;
uniform float terrain_material_world_size = 384.0;
uniform float terrain_material_albedo_strength = 0.6;
uniform float terrain_material_normal_strength = 0.24;
uniform float terrain_material_roughness_strength = 0.35;
// [slope-aware-mapping 2026-11-29] 陡坡岩石暴露、层理与微法线增强参数
uniform bool slope_mapping_enabled = true;
uniform float slope_rock_start = 0.22;
uniform float slope_rock_end = 0.54;
uniform float slope_rock_strength = 1.0;
uniform float slope_rock_normal_boost = 0.45;
uniform float slope_strata_uv_shift = 0.22;
uniform float slope_strata_contrast = 0.65;
uniform float slope_gully_ao_strength = 0.14;
// [web-high-features 2026-11-01 / 方案 B] 共享材质 array 的第 5 层（index 4）= micro。
// 4 层原材质族之后追加 terrain_micro_data 的平铺 micro；=4 时有效，<0 表示未绑定
// （旧图/创建失败）。非 tiled 预算程序用它替代被裁掉的 terrain_micro_tex，不新增 sampler。
uniform int terrain_material_micro_layer = -1;
// [pk-web-texture-budget] GLES3 canvas 把顶部单元预留给内建纹理（MAX-7 高光 / MAX-6 法线
// / MAX-5 SDF / MAX-4 屏幕 / MAX-2 灯光图集），材质 sampler 从 unit 1 顺序分配——WebGL2
// 16 单元下材质最多 8 张（unit 1..8），第 9 张起每帧被内建默认白纹覆盖。2026-08-05 web
// flow 恒 1 全河/全白的真根因即第 9 张 sampler（flow）落在 unit 9 被高光槽顶替，与格式无关。
// [web-high-features 2026-11-01] 预算后端的 micro 改走 terrain_material_tex 第 5 层
// （PK_TERRAIN_MICRO_ARRAY），所以下面这张独立 2D micro 采样器只在非预算平台声明。
#ifndef PK_WEB_TEXTURE_BUDGET
uniform sampler2D terrain_micro_tex : filter_linear_mipmap, repeat_enable;
#endif
uniform bool has_terrain_micro_tex = false;
uniform float camera_zoom = 1.0;
// [pixel-scale-detail 2026-11-03] 一个**物理**像素覆盖多少世界单位（world units / px）。
// = 1 / (camera_zoom × canvas_scale)。移动端 content_scale_mode=CANVAS_ITEMS 时
// canvas_scale ≈ 1.375（440dpi、2220×1080 实测），只用 camera_zoom 会把"一个纹素占
// 几个屏幕像素"低估 37% —— 所有 zoom 门控（dither 淡出、micro 淡入）都会提前触发，
// 近景细节还没出来就被关掉，正是"手机上放大发糊"的一半原因。
// shader 内要逐像素精确值时用 fwidth(wp)（自动含 warp 与全部变换）；本 uniform 留给
// 需要"整帧稳定值"的门控、以及 fwidth 退化（导数为 0）时的兜底。
uniform float pixel_world_size = 1.0;
// 表面调试视图：0 关 / 1 主导下标 / 2 次级下标 / 3 边缘距离 / 4 次级权重 / 5 微样本UVα /
// 6 保留给植被层 LOD 调试（renderer 侧消费）/ 7 材质贴图门禁
//   （绿=active 蓝=tex未绑定 品红=enabled=false 橙=quality<2或编译裁剪）。
uniform int terrain_surface_debug_view = 0;
// map-visual-overhaul-v1：weather_field_tex 已从主地图 shader 完全移除。
// 海面天气视觉（storm/rain/cloud_field）现在全部由 weather_overlay.gdshader 的
// 三层独立云（cirrus/cumulus/fog）承担——主地图保持"清爽地表"，不画云。
// 历史 uniform：weather_field_tex / weather_field_ocean_enabled /
//               weather_field_ocean_strength （已删除）。
// v10.noise-pack：共享 noise 贴图（256×256 RGBA8 tileable，由 MapBaker 烘焙）。
// R=raw value_noise，G/B/A=2/3/4 octave fBM 预积分；fbm(p,N) 全局降为 1 次采样。
// [packed-surface 2026-11-01 / 方案 A] Web 地形程序的 normal+relief 合并成 1 个 2 层
// array 后腾出 1 个材质槽，本采样器恢复**无条件**声明与绑定（陆地程序、HIGH 水面
// 独立程序、桌面全部档位都消费它）；上一轮为省槽的程序化噪声 fallback 已删除。
uniform sampler2D noise_tex    : filter_linear_mipmap, repeat_enable;
const float NOISE_TEX_SCALE = 256.0;

// =========================================================================
// 【Cell-index 间接寻址组（province-ID indirection）】
// =========================================================================
// cell-index indirection 是唯一动态视觉路径。
// map_index_atlas.g/b：cell.index 低/高字节；0xFFFF=map 外哨兵。
//   **必须 NEAREST**：索引插值会得到垃圾 cell。
// enum_lut（RGBA8 NEAREST）：per-cell R=biome G=veg B=cover A=迷雾知识度 k。
// dyn_lut（RGBA8 NEAREST）：per-cell R=temp G=wet B=snow A=ice|vitality。
// lut_dims：(lut_w, lut_h) LUT 纹理网格尺寸，shader 据此把 cell.index → texel uv。
// eco_lut 已从主地形 shader 移除（2026-08-06）：主地图着色与 dyn_vitality 高度重叠，
// 占一个纹理单元却收益薄；mobile/web 预算把该槽让给 terrain_material_tex。
// 植被实例层（shrub_layer）仍有独立 eco_lut sampler，不走本文件。
//
// ═══════════════════════════════════════════════════════════════════════════
// [cell-field-web 2026-11-18] 预算变体（PK_WEB_TEXTURE_BUDGET）启用场函数后，
// **旧三槽必须从声明里删掉**：Web 陆地 program 已用满 8 个 sampler，`cell_table`
// 会是第 9 个，被引擎静默替换成白纹理（不报错，画面只是全白/全黑）——
// 见 docs/plans/terrain-cell-field-web-plan.md §3.2。
//
// 关键点：**不写「声明保留、只是不调用」**。那样槽位统计能对上，但下一次有人在新路径里
// 误调 visual_sample_map_index() 就又是第 9 槽的静默错误。删声明之后，残留引用直接变成
// 编译错误，漏改不可能溜过去。
//
// `VT_USE_MAP_INDEX` 的关闭在 world_map.gdshader 的 VT_USE 分配块里做；本宏只负责
// enum_lut / dyn_lut 两张 2D LUT。
// ═══════════════════════════════════════════════════════════════════════════
#if defined(PK_CELL_FIELD) && defined(PK_WEB_TEXTURE_BUDGET)
#define PK_CELL_FIELD_NO_LEGACY_LUT
#endif

#ifndef PK_CELL_FIELD_NO_LEGACY_LUT
uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform sampler2D dyn_lut  : filter_nearest, repeat_disable;
#endif
// lut_dims 不是采样器（零槽位），保留声明：`cell_lut_uv()` 在 cell_indirect 里
// 仍被编译，只是在 NO_LEGACY_LUT 组合下没有任何调用点。
uniform vec2 lut_dims = vec2(1.0, 1.0);


// =========================================================================
// 【视野迷雾组】
// -------------------------------------------------------------------------
// 知识度 k 来自 enum_lut.a，主 shader 拿它是零新增 texture sample。
//   k = 0   未探索       → 可选早退（fog_early_out_enabled）
//   k = 0.5 已探索未可见 → 去饱和 + 压暗，表达「这是记忆中的旧信息」
//   k = 1   完全可见     → 原样
// =========================================================================
uniform bool fog_gray_enabled = true;
// [fog-memory-tone 2026-11-18] 0.75 → 0.85：作者要求"灰再深一些"。
// 灰化公式已统一到 fog_memory.gdshaderinc，植被/资源也传同一个值。
uniform float fog_gray_strength : hint_range(0.0, 1.0) = 0.94;
// 未探索像素早退：跳过整条陆地/水体/BRDF/hillshade 管线。净收益取决于
// FogOfWarLayer 的厚云比被跳过的地形便宜，必须按实测开关，不能凭感觉默认开。
uniform bool fog_early_out_enabled = false;
uniform float fog_early_out_k : hint_range(0.0, 0.5) = 0.02;
// 早退时输出的颜色。必须与 FogOfWarLayer 的 unexplored_color 一致：迷雾层做了
// 噪声域扭曲，边界与这里的逐格判定会有一两像素错位，同色才不会露馅。
uniform vec3 fog_unexplored_color : source_color = vec3(0.263, 0.290, 0.353);


// =========================================================================
// 【世界 / 分辨率组】
// =========================================================================
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float hex_size = 22.0;
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform vec2 hm_resolution = vec2(2048.0, 1536.0);
uniform vec2 derived_resolution = vec2(1024.0, 768.0);
// World-scale reference for atlas-anchored DitherUV. Tiled rendering uses the current
// logical visual resolution so the Bayer grain follows the visual raster density.
uniform vec2 visual_reference_resolution = vec2(2048.0, 1536.0);

uniform float sea_level : hint_range(0.0, 1.0) = 0.42;

float wrap_world_x(float x) {
	if (wrap_period_x <= 0.0001) {
		return x;
	}
	return wrap_origin_x + mod(x - wrap_origin_x, wrap_period_x);
}

vec2 wrap_world_pos(vec2 wp) {
	return vec2(wrap_world_x(wp.x), wp.y);
}

vec2 wrap_map_uv(vec2 uv) {
	if (wrap_period_x <= 0.0001) {
		return clamp(uv, vec2(0.0), vec2(1.0));
	}
	float world_x = world_origin.x + uv.x * world_size.x;
	float wrapped_x = wrap_world_x(world_x);
	return vec2((wrapped_x - world_origin.x) / world_size.x, clamp(uv.y, 0.0, 1.0));
}


// =========================================================================
// 【季节 / 时钟 / climate 组】
// =========================================================================
// ─── Phase 1：季节相位 + 气候异常（每帧由 WorldClock 驱动） ───────────────
// season_phase ∈ [0, 4)：0=春 1=夏 2=秋 3=冬
// climate_anomaly ∈ [-0.2, +0.2]：长期气温偏移
// world_time：累积秒数，给海洋洋流流纹动画用（Phase 3）
uniform float season_phase : hint_range(0.0, 4.0) = 1.0;
uniform float climate_anomaly : hint_range(-0.5, 0.5) = 0.0;
uniform float world_time = 0.0;


// =========================================================================
// 【昼夜 / TOD（Time-Of-Day）组】
// =========================================================================
// ─── 任务 2/3：昼夜循环（1 个游戏季 = 1 次完整昼夜） ─────────────────────
// 由 WorldClock.day_phase_changed → HexRenderer.set_day_phase 推入；默认逐帧更新，
uniform float day_phase : hint_range(0.0, 1.0) = 0.25;
uniform bool day_night_enabled = true;
uniform bool tod_debug_sun_position_enabled = false;
uniform vec2 tod_debug_sun_uv = vec2(0.25, 0.5);
uniform float tod_debug_sun_height_scale : hint_range(0.2, 1.5) = 1.0;
// 夜晚整体亮度压到白天的 [min, max]；默认 0.35~0.55（需求 3.4）

// ─── Pass 2（任务 2）：TOD 全局光照 uniform（单一数据源） ───────────────
// 由 TODProfile 经 HexRenderer.apply_tod 推入。禁止在 shader 内自行从 day_phase
// tod_sun_dir：切线空间下的入射光方向（已归一化，z 为固定高度分量）
uniform vec3  tod_sun_dir       = vec3(0.4, -0.7, 0.6);
uniform vec3  tod_sun_color     : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3  tod_ambient_color : source_color = vec3(0.65, 0.68, 0.75);
// night_factor ∈ [0, 1]，0=白天 1=夜晚；供地表/水体/粒子做一致的夜晚染色
uniform float tod_night_factor  : hint_range(0.0, 1.0) = 0.0;
// tod_exposure：最终 tonemap 前的曝光倍率（艺术化调节用）
uniform float tod_exposure      : hint_range(0.2, 2.5) = 1.0;

// [tod-latitude-sun 2026-06-25] 逐像素太阳方向（近似点光源）总开关。
// true（默认）：主光方向按球面天文逐像素求解，不同纬度/时角得到不同的阴影方向与长度
//   （太阳高悬→短影弱方向；低垂→长影强方向）。配合昼夜晨昏线工作；夜侧无方向光。
// false：昼夜开启时回退到全局 tod_sun_dir 单一方向（旧行为，全图同向）。
// 注：day_night_enabled=false（永昼）时改用季节性全局平行光，保留方向性但不绘制晨昏线。
uniform bool tod_latitude_sun_enabled = true;

// [tod 地形方向性 2026-06-25] 逐像素太阳移动在地形凹凸上的可读性增强。
// tod_sun_relief_max_up：太阳方向 up 分量截顶上限（原硬编码 0.92）。越低 → 太阳越偏水平 →
//   坡面方向性明暗越强、影子方向随时角旋转越明显。默认 0.88。
// tod_terrain_relief_strength：陆地专属的方向性明暗叠加强度（仅作用于陆地 BRDF 之后，
//   不影响水面反射）。朝阳坡变亮、背阳坡变暗，随太阳方位旋转 → 光源移动清晰可见。默认 0.55。
uniform float tod_sun_relief_max_up        : hint_range(0.5, 1.0) = 0.88;
uniform float tod_terrain_relief_strength  : hint_range(0.0, 1.0) = 0.55;
// [tod relief 按坡度 2026-10-09] relief = 强度 × soft(dot(N.xy, L方位) × slope_gain)：
//   明暗随坡度连续变化，缓坡弱、陡坡强；slope_gain 越大越早接近满幅。
uniform float tod_terrain_relief_slope_gain : hint_range(0.5, 12.0) = 3.0;

// ─── Pass 2 新增开关（任务 4/6） ─────────────────────────────────────────
// cloud_tod_tint_enabled：只给云阴影用；云本体渲染在 weather_overlay.gdshader。
uniform bool water_sparkle_enabled = true;


// =========================================================================
// 【水体子系统组】
// =========================================================================
// ─── Water Visual Overhaul（本轮）：水体子特性独立开关与参数 ────────────
// 这组开关对应 requirements.md 的需求 1/2/4/5 的细分子系统，保证"大一键关"
// （water_effect_enabled=false）之外，还能逐个切换每个效果。
// 统一波浪高度场（需求 1）
// 菲涅尔天空反射（需求 2）
// 河流流动条纹（需求 4）
// 珊瑚礁焦散（需求 5.1）
// 浅海/浅湖透底（需求 5.3/5.4）
uniform bool  water_waves_enabled            = true;
uniform bool  water_fresnel_enabled          = true;
uniform bool  river_flow_enabled             = true;
uniform bool  caustics_enabled               = true;
uniform bool  shallow_transparency_enabled   = true;
uniform float water_reflection_strength      : hint_range(0.0, 1.0) = 0.32;
// [sky-sh-water 2026-06-29] 波浪天光明暗（hillshade）：沿太阳方位对波浪法线坡度做漫反射明暗，
// 让没有直射高光的水域也能看出波纹起伏（方向化天光/球谐在波浪上的体现）。0=关闭。
// 注：波浪法线坡度本身很缓（|N.xy|≈0.05~0.15），strength<0.5 时明暗≈2% 几乎不可见，
// 故默认抬到 1.8（slope*strength≈12~25%），背光/无直射水域也能读出起伏。
uniform float water_wave_shade_strength       : hint_range(0.0, 8.0) = 1.5;
// [wave-patchiness 2026-06-29] 波浪强度空间不均：复用法线强度包络（低频 fbm，不新增采样）作为
// 波浪整体斜率乘子，让海面有"浪带"——有的海域浪大、有的平。0=均匀；越大强弱对比越明显。
// 上限放宽到 2（>1 时平静海域系数会被 clamp 防负），可拉更夸张的浪带对比。
uniform float water_wave_patch_strength       : hint_range(0.0, 2.0) = 1.58;
// [wave-patchiness tilling 2026-06-29] 浪带"瓦片密度"：乘到强度包络的低频 fbm 频率上。值越大=浪带
// 越小越碎（强弱切换更频繁）；越小=浪带越大越宽（整片海慢慢起伏）。1.0=原尺度。
uniform float water_wave_patch_scale          : hint_range(0.1, 4.0) = 2.69;
// [base-normal 2026-06-29] 宏观涌浪（base normal）整体强度：单独控制差分法线主波的斜率增益，
// 与 water_detail_normal_strength（细节）解耦；两者都仍受 patch 浪带调制。0=水面拍平。
uniform float water_base_normal_strength      : hint_range(0.0, 6.0) = 1.17;
// [base-normal tilling 2026-06-29] 宏观涌浪"瓦片密度"：乘到主波 3 个频率(FREQ_A/B/C)上，与细节法线
// 的 tilling(water_detail_normal_scale)独立。值越大=涌浪越密越短；越小=涌浪越长越舒缓。1.0=原尺度。
uniform float water_base_normal_scale         : hint_range(0.1, 4.0) = 0.93;
// [water-detail-normal 2026-06-29] 细节法线（高频涟漪）：在宏观波浪法线上叠一层 analytic 高频
// 斜率（零额外差分 tap），把"大涌浪"细化出"小波纹"。仅高画质档(visual_quality>=2)启用。0=关闭。
// 上限放宽到 8，嫌弱可直接往上拉。
uniform float water_detail_normal_strength    : hint_range(0.0, 8.0) = 0.75;
// [water-detail-normal 2026-06-29] 细节法线"瓦片密度"：直接乘到细节频率上。值越小=瓦片越大、
// 涟漪越粗（顶视拉远时才看得出来）；值越大=越细（拉近才合适）。用户反馈拉远时旧默认太细看不见。
uniform float water_detail_normal_scale       : hint_range(0.02, 4.0) = 0.48;
// [water-detail-normal break-tiling 2026-06-29] 细节法线"破 tiling"强度：复用 p+=fbm(p)*warp 域扭曲手法，
// 对细节坐标叠一层中频 warp（频率随细节频率自适应、位移∝细节波长），把两条固定方向正弦搅成不规则涟漪。
// 0=不破（规则平行条纹）；值越大条纹越被打散。用户反馈细节法线 tiling 感重。
uniform float water_detail_normal_warp        : hint_range(0.0, 4.0) = 0.7;
// [water-sss 2026-06-29] 水体次表面散射（廉价近似）：低太阳/逆光时波背透出青绿透亮，
// 近似阳光穿过薄波层的前向散射。mid+ 档(visual_quality>=1)启用。strength=0 关闭。
uniform float water_sss_strength             : hint_range(0.0, 3.0) = 0.18;
uniform float water_sss_power                : hint_range(1.0, 8.0) = 2.0;
uniform vec3  water_sss_color : source_color  = vec3(0.10, 0.52, 0.46);
uniform float river_flow_speed               : hint_range(0.0, 4.0) = 0.75;
uniform float river_flow_freq                : hint_range(0.02, 1.0) = 0.16;
uniform float caustics_strength              : hint_range(0.0, 1.0) = 0.32;
// [water-optical-overhaul 2026-12-01] Heightmap Refraction + Beer-Lambert Absorption + Fake Caustics
// 零新增 sampler：折射偏移高度图与海底程序化底质，Beer-Lambert 在 Linear 空间计算水体吸收与散射，
// 焦散叠加于海底并自然接受 Beer-Lambert 深度吸收与山影/云影门控。
uniform float water_refract_strength         : hint_range(0.0, 100.0) = 4.5;
uniform float water_optical_depth_scale      : hint_range(0.2, 12.0) = 3.2;
uniform vec3  water_absorption_rgb           = vec3(3.4, 1.35, 0.82);
uniform float water_seabed_normal_strength   : hint_range(0.0, 2.0)  = 0.65;
uniform float water_caustics_scale           : hint_range(0.05, 2.0) = 0.42;
uniform float water_caustics_speed           : hint_range(0.0, 2.0)  = 0.22;
uniform float water_caustics_sharpness       : hint_range(1.0, 10.0) = 5.0;
uniform float deep_ocean_contrast            : hint_range(0.5, 3.0) = 0.96;
uniform vec3  lake_water_color : source_color = vec3(0.20, 0.48, 0.56);
uniform float shallow_transparency_factor    : hint_range(0.0, 1.0) = 0.56;
uniform float water_cartoon_color_strength   : hint_range(0.0, 1.0) = 0.75;
uniform float water_transition_softness      : hint_range(0.0, 1.0) = 1.0;
uniform float estuary_plume_strength         : hint_range(0.0, 1.0) = 0.65;

// ShaderToy 启发的两层视觉增强（参考 3tyBRh "2D Stylized Water" 与 dtKcWz
// "2D Ocean Waves"）：
//  - water_domain_warp_strength：在水色采样前把世界坐标做一次 fbm 扭曲，
//    让 "湖/海/礁/藻" 的交界不再是规整直线，而是像水被搅散一样的 wavy edge。
//  - water_wave_line_strength：原为"横向波痕条纹"总强度；本轮（Water Calm
//    防止水面重新出现高对比密集纹理）。字段名保留是为了不破坏既有 .tscn 序列化。
// [water-flow-waves 2026-11-06] 旧值 1.45 会把水色/法线坐标整个推偏 ~1.5 世界单位，
// 与 Flowmap 的逐格方向变化叠加后在水面撕出可见折痕。降到 0.55 只保留柔化 biome 边界的作用。
uniform float water_domain_warp_strength : hint_range(0.0, 4.0) = 0.55;
uniform float water_wave_line_strength   : hint_range(0.0, 1.0) = 0.70;

// ─── 海洋波浪（洋流 + 涟漪 + 浪头笔触）────────────────────────────────────
// 实现见 water.gdshaderinc 的 water_flow_surface。海面 = 底层涟漪 + 两层离散浪脊。
// 再由「海况强度场」决定哪里平静、哪里风浪大。
// 画质门：小尺度涟漪与碎浪笔触需要 visual_quality >= 1。
//
// [整体]
uniform float water_flow_wave_density   : hint_range(0.25, 4.0) = 1.75;   // 浪的疏密：越大笔触 / 涟漪越小越密
uniform float water_flow_advection      : hint_range(0.0, 3.0)  = 1.15;   // 流动速度倍率（速度 ∝ 该值）
uniform float water_flow_wave_amplitude : hint_range(0.0, 3.0)  = 1.35;   // 法线与起伏明暗的总幅度
uniform float water_flow_crest_strength : hint_range(0.0, 1.0)  = 0.38;   // 浪尖碎白强度
// [底层涟漪]
uniform float water_ripple_strength     : hint_range(0.0, 3.0)  = 1.0;    // 涟漪法线强度
uniform float water_ripple_detail_mix   : hint_range(0.0, 1.5)  = 0.5;    // 小尺度涟漪相对大尺度的占比
uniform float water_ripple_scale        : hint_range(0.3, 3.0)  = 1.0;    // 涟漪格子大小倍率（越大越舒缓）
uniform float water_flow_drift_base     : hint_range(0.0, 100.0) = 30.0;  // 无洋流时的漂移位移（世界单位 / 周期）
uniform float water_flow_drift_current  : hint_range(0.0, 300.0) = 100.0; // 洋流带来的额外漂移（× 流速）
uniform float water_mark_strength       : hint_range(0.0, 2.0) = 1.0;    // 浪脊法线与波高强度
uniform float water_mark_coverage       : hint_range(0.0, 2.0) = 1.0;    // 有笔触的格子比例倍率
uniform float water_mark_length         : hint_range(0.3, 3.0) = 1.0;    // 浪脊长度倍率
uniform float water_mark_speed          : hint_range(0.0, 4.0) = 1.0;    // 浪脊笔触运动速度倍率
// [海况强度场：平静 / 风浪分区]
uniform float water_rough_min           : hint_range(0.0, 1.0)  = 0.22;   // 平静海域的法线强度
uniform float water_rough_max           : hint_range(0.0, 2.0)  = 1.0;    // 风浪海域的法线强度
uniform float water_rough_scale         : hint_range(0.25, 4.0) = 1.0;    // 分区块的大小
uniform float water_rough_coverage      : hint_range(0.0, 1.0)  = 0.5;    // 风浪区占比
// ─── Water Calm Noise（本轮）：低对比度柔和噪声的两个细分强度 ───────────
// water_calm_noise_brightness  : 亮度扰动层（大尺度 fbm，默认约 ±5%）的强度系数
// water_calm_noise_tint_strength: 色相扰动层（更低频 fbm 在冷/暖 tint 之间
//                                 mix，默认约 ±2%）的强度系数
uniform float water_calm_noise_brightness    : hint_range(0.0, 1.0) = 0.95;
uniform float water_calm_noise_tint_strength : hint_range(0.0, 1.0) = 0.95;
// biome 软混合半径（世界坐标单位，越大过渡带越宽；0 = 关闭软混合，回退到硬切）
uniform float water_biome_blend_radius   : hint_range(0.0, 4.0) = 3.15;


// =========================================================================
// 【视觉总开关组】
// =========================================================================
// ─── 任务 1：视觉总开关（shader 侧占位；具体分支在后续任务接入） ─────────
// 声明为 uniform 是为了让 CPU 侧 set_shader_parameter 永远有效，避免写入一个
uniform int visual_quality : hint_range(0, 2) = 2;
uniform bool water_effect_enabled = true;
uniform bool ocean_current_enabled = true;
uniform bool extreme_weather_ground_effect_enabled = true;


// =========================================================================
// 【insolation / 季节温度组】
// =========================================================================
// 季节温度振幅。2026-05-19 Plan-C：默认 0.20 → 0.32（与 climate_profile.gd
// season_temp_amp / hex_renderer.gd 同步）。让中高纬地块在年度循环中真正
// 穿过雪线带 [0.30, 0.48]。运行时由 hex_renderer.set_shader_parameter 推送，
// 此默认值仅在 shader 单独编译/调试时生效。
uniform float season_temp_amp : hint_range(0.0, 0.4) = 0.32;
// ─── True Insolation-Driven Climate（Phase F）: CPU/GPU 同源参数 ──────
// 兼容开关。运行时由 renderer 强制保持 true；false 仅用于旧材质/离线对比。
// 黄赤交角（弧度），23.5° ≈ 0.4101523
uniform float axial_tilt_rad : hint_range(0.0, 0.7854) = 0.4101523;
// 连续日长项幅度
// 把 (insol_now - insol_mean) 映射回温度偏移的增益
uniform float insolation_season_gain : hint_range(0.0, 2.0) = 1.0;


// =========================================================================
// 【植被 / 雪 / 洋流 / 风组】
// =========================================================================
// 植被换色总开关与强度
uniform float vegetation_season_strength : hint_range(0.0, 1.0) = 0.94;
// 动态雪量（季节性雪盖叠加在 biome SNOW 之外）总开关与强度
uniform float dynamic_snow_strength : hint_range(0.0, 1.0) = 0.94;
// 调试用：true 时雪盖跳过 fbm cosmetic 抖动，直接拿 dyn_snow 上屏，
// 用于验证 CPU→atlas→shader 链路是否健康（屏幕值应 ≈ info_panel.snow_cover）。
uniform bool debug_force_dyn_snow_only = false;
// 洋流动画总开关与强度
uniform float ocean_current_strength : hint_range(0.0, 1.0) = 0.88;
#if !defined(PK_LAND_ONLY) && (!defined(PK_WEB_TEXTURE_BUDGET) || defined(PK_WEB_WATER_ONLY))
uniform sampler2D ocean_current_flow_tex : filter_linear_mipmap, repeat_enable;
#endif
uniform bool ocean_current_flow_tex_bound = false;


// =========================================================================
// 【深海色彩层次组】
// =========================================================================
// ─── Deep Ocean Layered Color（深海色彩层次感） ─────────────────────────
// 总开关振幅。0 = 完全还原旧视觉；1 = 子层按各自默认振幅全量生效。
uniform float deep_ocean_color_richness         : hint_range(0.0, 1.0) = 0.94;
// 洋流冷/暖色偏：暖流（低纬→高纬）偏微暖，寒流（高纬→低纬）偏冷青。
uniform float deep_ocean_current_tint_strength  : hint_range(0.0, 1.0) = 0.60;
// 纬度/温度驱动色温带：热带翠绿—温带中性—极地冷青。
uniform float deep_ocean_latitude_tint_strength : hint_range(0.0, 1.0) = 0.94;
// 深渊幽冷：深海最深段加压暗与微蓝紫偏移，强化质感。
uniform float deep_ocean_abyss_tint_strength    : hint_range(0.0, 1.0) = 0.60;
// 海盆 gyre 色斑增强：放大半封闭海 vs 开阔腹地的色相差。
uniform float deep_ocean_patch_boost            : hint_range(0.0, 1.0) = 0.50;


// =========================================================================
// 【洋流可视化组】
// =========================================================================
// ─── 任务 9：洋流可视化 toggle ──────────────────────────────────────────
// ocean_current_debug：0 = 正常渲染（低对比流纹）；1 = 调试模式（高对比带箭头感流向）。
uniform bool  ocean_current_debug = false;
// Systemic Ocean Currents：独立 L8 纹理，编码 per-pixel 上升流强度（0=下沉 / 128=中性 / 255=上升）。
// 主路径不采样；仅 ocean_current_debug 开启时作为彩色覆盖叠加。
// [pk-web-texture-budget] 纯 GM 调试可视化，map_baker 也一直把
// world.upwelling_tex 留空（见"方案 0"注释）；Compatibility 后端下编译期裁掉。
#ifndef PK_WEB_TEXTURE_BUDGET
uniform sampler2D ocean_upwelling_tex : source_color, filter_linear, repeat_disable;
#endif


// =========================================================================
// 【植被轴 / 覆盖物轴 / 生态可视化组】
// =========================================================================
uniform float vegetation_axis_strength : hint_range(0.0, 1.0) = 0.40;
uniform float cover_axis_strength : hint_range(0.0, 1.0) = 0.65;
uniform float snowline_visual_strength : hint_range(0.0, 1.0) = 0.94;
uniform float temperature_visual_strength : hint_range(0.0, 1.5) = 1.25;
uniform float moisture_visual_strength : hint_range(0.0, 1.5) = 1.18;
uniform float vitality_visual_strength : hint_range(0.0, 1.5) = 1.12;
uniform int ecology_visual_quality : hint_range(0, 2) = 2;


// =========================================================================
// 【天气锋面组】
// =========================================================================
// ─── Milestone 3：天气子系统（最多 MAX_WEATHER_FRONTS 个活跃锋面） ──────
//   weather_front_centers[i] = (center.x, center.y, radius, intensity ∈ [0,1])
//   weather_front_types[i]   = WeatherType.WT id（< 0 表示该 slot 空，shader 跳过）
//   weather_front_count      = 实际活跃数（≤ MAX_WEATHER_FRONTS）
// fragment 端循环遍历，对每个 front 算高斯覆盖 → max-merge 取最强 → 按类型叠加 overlay。
// CPU 兼容铁律：MAX_WEATHER_FRONTS 不可改（weather_layer.gd / weather_system 按此填充）。
const int MAX_WEATHER_FRONTS = 16;
uniform vec4 weather_front_centers[MAX_WEATHER_FRONTS];
uniform vec4 weather_front_shapes[MAX_WEATHER_FRONTS];
uniform vec4 weather_front_visuals[MAX_WEATHER_FRONTS];
uniform float weather_front_types[MAX_WEATHER_FRONTS];
uniform int weather_front_count = 0;



// =========================================================================
// 【地形 Hypsometric 色阶组】
// =========================================================================
// ─── Hypsometric 色阶（海陆双向，等高线设色） ────────────────────────────
// Open Ocean Color Rebalance v3：水体 BRDF 粗糙度抬高后（顶视镜面退化为柔和高光，
// 不再过曝），深海少了镜面"提亮"，色板自带的深/浅对比重新暴露 → 用户反馈"浅海深海
// 差距太大"。v3 进一步压缩：抬亮 deep/mid、轻压 coast，把浅↔深亮度比从 ~1.9x 收到 ~1.4x。
// 注意：实际渲染值由 world_map_material.tres 覆盖，这里的默认值与 .tres 保持一致。
// 旧值 (v2) / 新值 (v3) / 视觉影响：
//   deep_ocean   (0.14, 0.22, 0.34) → (0.22, 0.31, 0.43)   深海明显抬亮，去黑洞感
//   mid_ocean    (0.20, 0.30, 0.42) → (0.25, 0.35, 0.46)   中海域抬亮、过渡更连续
//   color_shallow(0.28, 0.42, 0.52) → (0.27, 0.40, 0.49)   浅海略压暗
//   coast_water  (0.34, 0.50, 0.56) → (0.30, 0.43, 0.51)   海岸再压一档、贴近浅海
uniform vec3 color_deep_ocean   : source_color = vec3(0.22, 0.31, 0.43);
uniform vec3 color_mid_ocean    : source_color = vec3(0.25, 0.35, 0.46);
uniform vec3 color_shallow      : source_color = vec3(0.27, 0.40, 0.49);
uniform vec3 color_coast_water  : source_color = vec3(0.30, 0.43, 0.51);
uniform vec3 color_beach        : source_color = vec3(0.85, 0.78, 0.55);
uniform vec3 color_lowland      : source_color = vec3(0.62, 0.68, 0.42);
uniform vec3 color_hill         : source_color = vec3(0.66, 0.55, 0.32);
uniform vec3 color_mountain     : source_color = vec3(0.45, 0.38, 0.34);
uniform vec3 color_peak         : source_color = vec3(0.55, 0.50, 0.46);


// =========================================================================
// 【Hillshading / 烘焙地形法线组】
// =========================================================================
// ─── 极端天气地表反馈（仅保留 BLIZZARD 雪/薄冰；裂地与热浪/干旱调色已删除）────
// [baked-surface 2026-11-01] 本组参数现在只服务"烘焙法线 → 光照"：
//   hillshade_dir/fill_dir/strength 由 brdf 的双向 stylized 项消费（不再有差分 hillshade），
//   coarse_strength/detail_strength 由 hillshade_tod.terrain_baked_normal 消费，
//   slope_gain 由 snow_cover 的坡度兜底消费。

uniform float hillshade_strength : hint_range(0.0, 1.0) = 0.90;
uniform float hillshade_slope_gain : hint_range(0.5, 24.0) = 8.0;
uniform vec2  hillshade_dir      = vec2(-0.55, -0.55);
uniform vec2  hillshade_fill_dir = vec2( 0.60,  0.40);
// [terrain-normal 分层 2026-06-25 / baked-surface 2026-11-01] 法线全部来自烘焙纹理：
//   粗法线（terrain_normal.rg）给山脉总体走向，normal.ba/relief 给近景与分地形细节。
//   运行期没有任何 height 邻域差分回退，因此下面三个"差分半径/高程比例"参数语义收窄为
//   材质兼容保留项（land_pipeline 的河流顺坡梯度仍用 height_scale 换量纲）。
// [terrain-relief 2026-11-18] 2.10 → 4.50，与 MapBaker / renderer_material_publish 同步。
uniform float terrain_normal_height_scale_hex = 2.60;
// [normal-soften 2026-07-31] 1.6→1.25：先压低 residual 中频引起的过硬阴阳面。
// [起伏增强 2026-09-01] 1.25→1.65：在 1.35-hex 宽半径粗法线上恢复宏观走向，不提高细节法线。
// [macro-relief 2026-11-06] 放大生成期粗法线的 xy 分量，突出山系/盆地的连续大尺度坡向。
uniform float hillshade_coarse_strength : hint_range(0.0, 3.0)  = 2.10;  // 烘焙粗法线 xy 强度再缩放（基底明暗）
// [hillshade-softness 2026-12-01] 粗法线的空间柔化。0 = 单点采样（保持旧输出）；
// 1 = 4 邻点按中心 0.40 / 邻点各 0.15 加权柔化，采样点距中心 0.6 hex。
// 强度仍由 hillshade_coarse_strength 控制，
// 两者分别作用在“过渡宽度”和“明暗幅度”上。桌面中/高、Web 高档和移动高档启用；
// 其余低/中档在编译期保持单点路径。
uniform float hillshade_coarse_softness : hint_range(0.0, 1.0) = 0.0;
uniform bool  hillshade_detail_enabled = true;                          // 细节法线总开关
// [normal-soften 2026-07-31] 细节法线改走更宽差分 + zoom 门控，全局强度再降到 0.16。
// [baked-surface 2026-11-01] 细节来源改为烘焙 normal.ba / relief，不走运行期差分。
uniform float hillshade_detail_strength : hint_range(0.0, 1.0)  = 0.16;
// [terrain-erosion 2026-10-10 / packed-surface 2026-11-01] 分地形细节法线（沟谷 / 台坎 /
//   沙丘 / 起伏 / 丘状凹凸）由生成期烘焙进 terrain_surface_tex 的 layer1（RG/BA 两段；
//   tiled 走 visual_terrain_relief_tiles）。
//   strength = 全局倍率（0 关）；world_size = 全部细节尺度的参照（72 = 表内原值）。
//   每层按屏幕像素波长淡出，远景不产生闪烁。格子尺度以上的谷地由烘焙期汇流刻谷负责。
uniform float terrain_erosion_strength   : hint_range(0.0, 2.0) = 1.0;
uniform float terrain_erosion_world_size : hint_range(8.0, 256.0) = 72.0;
// [shore-normal 2026-06-25] 保留声明：近岸滩坡细节法线已随运行期高度差分一起删除，
//   烘焙 normal.ba 在近景分担了这层起伏。材质兼容保留，避免旧 .tres 参数名漂移。
// [coast-smooth 2026-06-26] 平滑海岸线：水陆边界是 per-cell 六边形枚举硬边(阶梯)，河流是连续 SDF。
// 这里在海岸一圈把陆/水颜色统一混向"水色与陆色的中间色"(mix(color_coast_water,color_lowland))做柔和
// 过渡带，掩盖六边形硬边。定位/粗细由 shore_w(邻域水/陆接触度,已 smoothstep)×width 控制——对称、内陆
// 与开阔水/浅湖 shore_w=0 → 不染(不发灰)。0=关(回退旧硬边)。
uniform float coast_smooth_strength  : hint_range(0.0, 1.0) = 0.65;   // 过渡混合强度(0=关)
uniform float coast_smooth_width     : hint_range(0.2, 4.0) = 1.8;    // 过渡带粗细(越大越粗)
uniform float coast_shore_land_bias  : hint_range(0.0, 1.0) = 0.5;    // 过渡色偏向:0=全水色 1=全陆色(lowland)
// [shore-feather 2026-12-01] 陆海交界连续软羽化 + 岸边湿润过渡（双 pass 零硬切）：
// 下层陆地延展真实材质至浅水底衬，上层水面按精确解析岸距做平滑 alpha 羽化。
uniform float water_shore_feather_width : hint_range(0.0, 8.0) = 3.6;  // 水面岸线软羽化宽度(世界单位, 0=硬切)
uniform float water_shore_feather_curve : hint_range(0.4, 3.0) = 1.15; // 羽化曲线幂次(>1靠岸更薄透)
uniform float water_shore_wet_strength  : hint_range(0.0, 1.0) = 0.42; // 岸边陆地湿润压暗与微光强度


// =========================================================================
// 【河流组】
// =========================================================================
// ─── 河流（从 flow accumulation） ───────────────────────────────────────
uniform float river_strength       : hint_range(0.0, 1.0) = 0.94;
uniform float river_threshold_low  : hint_range(0.0, 1.0) = 0.70;
uniform float river_threshold_high : hint_range(0.0, 1.0) = 0.94;
uniform vec3  river_color          : source_color = vec3(0.30, 0.50, 0.68);
uniform vec3  river_outline_color  : source_color = vec3(0.16, 0.30, 0.45);


// =========================================================================
// 【等高线 / 海岸光晕 / 羊皮纸组】
// =========================================================================
// ─── 可选等高线 ──────────────────────────────────────────────────────────
uniform bool  contour_enabled = false;
uniform float contour_step       : hint_range(0.01, 0.20) = 0.05;
uniform float contour_strength   : hint_range(0.0, 0.40) = 0.18;
uniform vec3  contour_color      : source_color = vec3(0.20, 0.16, 0.10);

// ─── 海岸光晕 ─────────────────────────────────────────────────────────────
uniform vec3  coast_halo_color    : source_color = vec3(0.78, 0.86, 0.88);
uniform float coast_halo_strength : hint_range(0.0, 1.0) = 0.22;

// ─── 羊皮纸 ───────────────────────────────────────────────────────────────
uniform vec3  parchment_tint        : source_color = vec3(0.96, 0.88, 0.74);
uniform float parchment_strength    : hint_range(0.0, 0.4) = 0.10;
uniform float paper_grain_strength  : hint_range(0.0, 0.2) = 0.05;

// ─── 陆地色度 ─────────────────────────────────────────────────────────────
// 地形类型乘色、物候色、植被轴色与环境调色都是逐通道相乘，色度会逐层复利放大；
// 逐通道 ACES 的 toe 又会把暗通道压得更低。三个旋钮分别在源头、光照前、色调映射处收敛。
// biome_tint_strength：biome_hue_modulate 乘数向 1 收拢的比例（1 = 原始偏色）。
uniform float biome_tint_strength    : hint_range(0.0, 1.0) = 0.80;
// land_albedo_saturation：所有陆地变色/覆盖层之后、BRDF 之前的反照率饱和度。
uniform float land_albedo_saturation : hint_range(0.0, 1.5) = 0.92;
// tonemap_hue_preserve：陆地像素在逐通道 ACES 与按明度 ACES 之间的混合（0 = 纯逐通道）。
uniform float tonemap_hue_preserve   : hint_range(0.0, 1.0) = 0.3;


// =========================================================================
// 【Biome / Vegetation / Cover / Weather ID 常量组】
// =========================================================================
// CPU 兼容铁律：以下常量名与数值必须与 scripts/terrain_type.gd、
// scripts/vegetation_type.gd、scripts/cover_type.gd、scripts/weather_type.gd
// 的 enum 顺序与值严格一致；改一处必须改另一处。
//
// TerrainType.TERRAIN id
const int B_OCEAN     = 0;
const int B_COAST     = 1;
const int B_PLAIN     = 2;
const int B_GRASSLAND = 3;
const int B_FOREST    = 4;
const int B_HILL      = 5;
const int B_MOUNTAIN  = 6;
const int B_DESERT    = 7;
const int B_TUNDRA    = 8;
const int B_SNOW      = 9;
const int B_SWAMP     = 10;
const int B_JUNGLE    = 11;
const int B_SAVANNA   = 12;
const int B_TAIGA     = 13;
const int B_STEPPE    = 14;
const int B_SHRUBLAND = 15;
const int B_MANGROVE  = 16;
const int B_GLACIER   = 17;
const int B_LAKE      = 18;
const int B_REEF      = 19;
const int B_SEA_ICE   = 20;
const int B_KELP      = 21;
const int B_DELTA     = 22;
const int B_OASIS     = 23;
const int B_SALT_FLAT = 24;
const int B_BADLANDS  = 25;
// terrain-overhaul 新增地形（与 terrain_type.gd 尾部追加严格对齐）
const int B_COLD_DESERT = 26;
const int B_CHAPARRAL   = 27;
const int B_MOOR        = 28;
const int B_FLOODPLAIN  = 29;
const int B_MESA        = 30;

// ─── Milestone 2：VegetationType.VEG id ──────────────────────────────────
// 与 scripts/vegetation_type.gd 严格按 enum 顺序对齐，shader 端按 id 直接 if-else 派色。
const int V_NONE                = 0;
const int V_POLAR_DESERT        = 1;
const int V_TUNDRA              = 2;
const int V_ALPINE_TUNDRA       = 3;
const int V_ALPINE_MEADOW       = 4;
const int V_TAIGA               = 5;
const int V_BOREAL_SHRUB        = 6;
const int V_TEMPERATE_DECIDUOUS = 7;
const int V_TEMPERATE_CONIFER   = 8;
const int V_TEMPERATE_GRASSLAND = 9;
const int V_TEMPERATE_STEPPE    = 10;
const int V_MEDITERRANEAN_SHRUB = 11;
const int V_SUBTROPICAL_FOREST  = 12;
const int V_SAVANNA             = 13;
const int V_TROPICAL_RAINFOREST = 14;
const int V_TROPICAL_DRY_FOREST = 15;
const int V_DESERT_SCRUB        = 16;
const int V_XERIC_DESERT        = 17;
const int V_OASIS_VEG           = 18;
const int V_MANGROVE            = 19;
const int V_SWAMP               = 20;
const int V_MARSH               = 21;
const int V_KELP_FOREST         = 22;
const int V_CORAL_REEF          = 23;
// terrain-overhaul 新增植被（与 vegetation_type.gd 尾部追加严格对齐）
const int V_CLOUD_FOREST        = 24;
const int V_MONSOON_FOREST      = 25;
const int V_SEAGRASS            = 26;
const int V_PEAT_BOG            = 27;
const int V_COUNT               = 28;

// ─── Milestone 2：CoverType.CV id ────────────────────────
const int CV_NONE       = 0;
const int CV_SNOW       = 1;
const int CV_GLACIER    = 2;
const int CV_SEA_ICE    = 3;
const int CV_PERMAFROST = 4;
const int CV_FLOODING   = 5;
// Systemic Ocean Currents：远洋华（浮游生物繁殖）
const int CV_PELAGIC_BLOOM = 6;
// ─── landform 轴可视化（LandformType.LF id，与 scripts/geography/landform_type.gd 严格对齐）──
// 由 map_index_atlas.A 通道（per-pixel）承载。仅用于给 terrain 无法表达的地貌补充视觉特征。
const int LF_DEEP_OCEAN  = 0;
const int LF_OCEAN       = 1;
const int LF_COAST       = 2;
const int LF_LAKE        = 3;
const int LF_PLAIN       = 4;
const int LF_LOWLAND     = 5;
const int LF_HILL        = 6;
const int LF_MOUNTAIN    = 7;
const int LF_PEAK        = 8;
const int LF_DELTA       = 9;
const int LF_BADLANDS    = 10;
const int LF_SALT_FLAT   = 11;
const int LF_VOLCANO     = 12;
const int LF_PLATEAU     = 13;
const int LF_RIFT_VALLEY = 14;
const int LF_CANYON      = 15;
// ─── Milestone 3：WeatherType.WT id ──────────────────────────────────────
const int WT_CLEAR    = 0;
// 与 scripts/weather_type.gd 严格按 enum 数值对齐；4(DROUGHT)/6(HEATWAVE) 的地表调色已删除。
const int WT_RAIN     = 1;
const int WT_STORM    = 2;
const int WT_BLIZZARD = 3;
const int WT_FOG      = 5;


// =========================================================================
// 【植被物候 LUT 组（依赖 V_COUNT 常量必须先声明）】
// =========================================================================
// ─── map-visual-overhaul-v1：植被物候换色 LUT ─────────────────────────
// 24 个植被类型 × 4 槽（萌芽/繁茂/金黄/休眠）× 4 通道（rgb 叠乘色 + 保留 a）。
// 由 hex_renderer._push_vegetation_season_lut() 在 setup 时 push 一次，运行时不刷新。
// shader 端按当前温度、湿度与植被活力混合四槽；season_phase 不参与叶色选择。
// climate_anomaly 叠加：vegetation_anomaly_shift[veg] * climate_anomaly。
// 96 个 vec4 占 1.5 KiB uniform buffer，远低于 Godot 默认 16 KiB UBO 上限。
uniform vec4 vegetation_season_lut[V_COUNT * 4];     // [veg*4 + season]
uniform vec4 vegetation_anomaly_shift[V_COUNT];      // 每种植被一个 climate_anomaly 叠加色


// =========================================================================
// 【varying（vertex → fragment）】
// =========================================================================
varying vec2 v_world;
