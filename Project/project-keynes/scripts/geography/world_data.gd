# world_data.gd
# 由 MapBaker.synthesize_world 产出的"世界"——高分辨率地理仿真结果。
#
# - height_buffer    (hm_size, [0,1])：归一化海拔，深海到山顶
# - moisture_buffer  (derived_size, [0,1])：湿度，受 flow 扩散影响
# - flow_buffer      (derived_size, [0,1])：log-scaled 流量累积，0=干旱，1=主河道
# - biome_buffer     (derived_size, byte)：每像素 TerrainType.TERRAIN id
#
# 4 张对应的 ImageTexture 直接喂给 world_map.gdshader 做像素级合成。
# 同时提供给 MapGenerator 在 hex 中心采样，反推 cell.terrain / elevation / has_river。

class_name WorldData
extends RefCounted

const FogTerrainCoverage = preload("res://scripts/rendering/fog_terrain_coverage.gd")

# ─── 高分辨率原始 buffer（GDScript 端可直接采样） ─────────────────────────
var height_buffer: PackedFloat32Array = PackedFloat32Array()
var moisture_buffer: PackedFloat32Array = PackedFloat32Array()
var flow_buffer: PackedFloat32Array = PackedFloat32Array()
var river_clearance: Dictionary = {}
var biome_buffer: PackedByteArray = PackedByteArray()
# Milestone 2：植被 / 覆盖物双通道（与 biome_buffer 同分辨率，warp 完全一致，
# 因此 fragment 端 sample 同一 uv 直接对齐）。
#   - vegetation_buffer (R8) ：每像素 = VegetationType.VEG id（0..23）
#   - cover_buffer      (R8) ：每像素 = CoverType.CV id（0..5）
# 这两轴允许 shader 在不动现有 biome 着色路径的前提下，给 HILL/MOUNTAIN/PLAIN 等
# 主色单一的地形按真实植被微调色相，并把 SNOW/GLACIER/FLOODING 等覆盖物独立叠加。
var vegetation_buffer: PackedByteArray = PackedByteArray()
var cover_buffer: PackedByteArray = PackedByteArray()
# 气候带叠层的 ny。原生纬度场每行恒定，Web 仅保留该行的首个 F32。
var latitude_buffer: PackedFloat32Array = PackedFloat32Array()
var latitude_pixels_per_value: int = 1
# Phase 3：每像素海洋洋流向量；陆地像素值无意义。RG 各编码 [-1, 1] → [0, 1]
var ocean_current_buffer: PackedByteArray = PackedByteArray()  # RG8
# Systemic Ocean Currents：每像素上升/下沉流强度。R8 编码：
#   0   = 下沉流满强度（映射为 upwelling_strength = -1）
#   128 = 无（0）
#   255 = 上升流满强度（+1）
# 产出自 MapBaker._bake_ocean_upwelling（高纬冷水汇点 + 沿岸 Ekman 抽吸识别）。
# 陆地像素维持 128（0）。由 MapGenerator._compute_ocean_currents 回填到
# HexCell.upwelling_strength，下游海冰 / 海洋生物 / 调试可视化共用。
var ocean_upwelling_buffer: PackedByteArray = PackedByteArray()  # R8
# Phase 6：每像素当前物理风向（C++/DOTS 风场快照光栅化；fallback 为纬度背景风）。RG8。
# 海洋洋流通过 Ekman 偏转读它当主驱动力；主地图水面和 WeatherLayer 仍消费它。

var wind_field_buffer: PackedByteArray = PackedByteArray()  # RG8
# [water-depth-tex 2026-06-26] 每像素海/湖统一归一水深（R8，0=岸/陆，255=最深）。
# C++ 在 post_base 算好 per-cell water_depth01（海洋 1-E/sea + 湖泊湖岸→湖心碗形），
# bake 经 pixel_to_cell_index 扇出到此 buffer → water_depth_tex；shader 每水像素 1 次采样。
var water_depth_buffer: PackedByteArray = PackedByteArray()  # R8
# 兼容旧调试/数据通道的海冰覆盖率 buffer。主地图海冰视觉已经改为 shader
# 按逐像素水温/纬度/水深派生，不再依赖此 buffer 上传。
var sea_ice_fraction_buffer: PackedByteArray = PackedByteArray()  # R8
# RGBA8 weather field texture, baked from per-cell weather state.
# R=WeatherType id, G=intensity, B=cloud, A=vapor.
var weather_field_buffer: PackedByteArray = PackedByteArray()
# RGBA8 dynamic cell atlas：把每日会变的真实 cell 状态喂给主地图材质。
# R=temperature, G=moisture/wetness, B=snow_cover, A=vegetation_vitality。
var dynamic_cell_atlas_buffer: PackedByteArray = PackedByteArray()
# RGBA8 ecology visual atlas. R=foliage_density, G=stress/dryness,
# B=vegetation transition age, A=recent growth/damage.
var ecology_visual_atlas_buffer: PackedByteArray = PackedByteArray()

# ─── map-visual-overhaul-v1：地图视觉重构新增 atlas（病灶 B / A）───

# dyn_atlas_smooth_buffer：dynamic_cell_atlas 的"沿 hex 邻接 box blur"产物，
#   shader 单点采样它即可得到跨 hex 平滑的 R=temp / G=moist / B=snow / A=vitality。
#   原 dynamic_cell_atlas_buffer 保留给调试/info 面板，不再供主 shader 消费。
# ice_state_buffer：R8，每像素 = 该 cell.sea_ice_frac × 255 量化。仅水域 cell 写
#   非零，陆地恒 0。shader 据此替换原 lat-driven 静态 ice mask（病灶 A 解药）。
var dyn_atlas_smooth_buffer: PackedByteArray = PackedByteArray()  # RGBA8
var ice_state_buffer: PackedByteArray = PackedByteArray()         # R8

# ─── 视野静态预烘（per-cell，非像素 buffer）────────────────────────────
# 地形静态，bake_world 里算一次就不再变，因此不进 MapData SoA，也不进存档
# （读档会用同一 seed 重新 generate + bake）。
#   cell_view_height : 观察者视高加成，由 landform 派生（山 > 丘 > 平原 > 水）。
#   cell_view_block  : 视线穿透代价，由 landform + vegetation 派生（密林/山地高）。
# VisionSolver 的多源 Dijkstra 直接消费这两张表。
var cell_view_height: PackedByteArray = PackedByteArray()
var cell_view_block: PackedByteArray = PackedByteArray()

# ─── 元数据 ───────────────────────────────────────────────────────────────
var hm_size: Vector2i = Vector2i.ZERO       # heightmap 分辨率（高，用于 hillshading）
var derived_size: Vector2i = Vector2i.ZERO  # 派生 buffer 分辨率（低，省内存）
var world_bounds: Rect2 = Rect2()
var wrap_period_x: float = 0.0
var sea_level: float = 0.42                  # 与 cfg.sea_level 一致，[0,1] 范围
var bake_seed: int = 0                       # Phase 2：复刷 biome_tex 时复用同一 seed
# 高分辨率全驻留视觉 Tile。低分全局 buffer/texture 继续作为生成基线与回退，
# 因此画质预算不会改变 HexCell、DataCore 或存档结果。
var border_field: RefCounted
var visual_tiles: RefCounted

# ─── shader 用 ImageTexture（编码后） ─────────────────────────────────────
# v9.atlas：把 9 张 derived 贴图合并成 3 张 atlas，降低 sampler 绑定数与 uniform 上传量。
# height_tex 因为分辨率与精度需求独立保留（hm_size；现为 RGBA8：RG=16-bit height，B=flow）。
#
# enum_atlas_tex   (RGBA8 NEAREST, derived_size；map_index_atlas)
#   R = biome (TerrainType.TERRAIN id)
#   G/B = cell.index low/high byte
#   A = landform id

#
# scalar_atlas_tex (RGBA8 LINEAR, derived_size)
#   R = moisture              (原 moisture_tex)
#   G = flow_accum            (原 flow_tex)
#   B = latitude_norm         (原 latitude_tex)
#   A = 0（保留，无语义；原先是 sea_ice_fraction，自 SoA 阶段 1 起拆为独立 sea_ice_tex）
#
# vector_atlas_tex (RGBA8 LINEAR, derived_size)
#   RG = ocean_current  (原 ocean_current_tex，[-1,1] mapped from [0,1])
#   BA = wind_field     (原 wind_field_tex，[-1,1] mapped from [0,1])
var height_tex: ImageTexture
var enum_atlas_tex: ImageTexture
var scalar_atlas_tex: ImageTexture
var vector_atlas_tex: ImageTexture
var ocean_current_flow_tex: ImageTexture
# [river-render-restore 2026-06-19 / height-flow-pack 2026-08-06]
# Legacy 主地图不再单独上传 flow：flow_buffer 打进 height_tex.B。本字段保留为 null
#（兼容旧诊断/读档路径）；Tiled 亦已打进 visual_height_tiles.B。
var flow_tex: ImageTexture
# [water-depth-tex 2026-06-26 / terrain-web-baked-surface-B 2026-11-01]
# 海/湖统一水深 R8 纹理（derived_size，与 height/biome 同 uv）。
# 主水体 shader 按它做深浅着色（深海蓝 / 浅滩青 / 湖心暗），单次采样取代旧海洋邻域 + 湖泊多半径。
# Web（B 方案）：HIGH water / compact water 两个水面程序直接在非 tiled 分支绑这张 2D 纹理
# （HexRenderer._apply_water_uniforms），不再需要额外 sampler。bake 一次，之后不变。
var water_depth_tex: ImageTexture
# 跨 biome 连续的静态宏观细节信号（L8, derived_size）。
# MID/HIGH 在 shader 中按材质类别调整振幅；LOW 跳过采样。纹理本身不编码硬 biome，
# 避免 LINEAR 采样仍显露 cell/图集块状边界。
# [terrain-web-baked-surface-B 2026-11-01] 非 tiled 主地形改读 terrain_surface_tex.layer2
# （本字段仍在 bake 期保留：tiled 用 visual_terrain_detail_tiles，非 tiled 时作为
#  layer2 的源数据，同时兼容旧诊断）。
var terrain_detail_tex: ImageTexture
# 无抖动主 cell 的通用视觉边界辅助纹理。所有合法相邻 cell 都可成为副格；
# RG8 为索引低/高字节，0xFFFF 表示无邻格；R8 距离场供 terrain/fog/weather 组合
# fwidth 内层 AA 与视觉 ecotone。地表 Shader 另行拒绝跨水陆材质混合。
# [surface-array-edge 2026-11-02] 非 tiled 的地形 / 水面 program 已改读
# terrain_surface_tex 的 layer4/layer5（少 2 个 sampler）；这两张 2D 图仍由
# terrain_index_baker 产出并绑给 fog / 边线 / 天气等独立图层。
var terrain_edge_neighbor_tex: ImageTexture
var terrain_edge_distance_tex: ImageTexture
# [terrain-normal-bake 2026-06-25 / terrain-web-baked-surface-A 2026-11-01]
# 生成期烘焙的"总体地形法线"**2D 版本**（RGBA8，仅非 tiled 路径）：
#   RG = 粗法线 xy（0.5+n*0.5）；BA = 近景高度细节坡度（pk_relief::encode_slope）。
# 只供只开 `VT_USE_TERRAIN_NORMAL` 的其它层采样（植被/建筑/资源/贸易/ground cover）；
# 主地形 shader 用下面 terrain_surface_tex 的 layer0（内容相同，因此 normal 数据存两份：
# 这是让其它层继续用 2D sampler 的显式取舍）。桌面 tiled 用 visual_tiles.terrain_normal
# 数组，此时本字段为 null。地形静态 → 运行期 shader 不再做任何高度差分。
var terrain_normal_tex: ImageTexture
# [terrain-web-baked-surface-A 2026-11-01 / -B 2026-11-01 / surface-array-edge 2026-11-02]
# 主地形非 tiled 路径（Web 全档位 + 桌面 legacy）的**固定 6 层 Texture2DArray**
# （RGBA8，各层同尺寸；陆地与两个水面程序共用，合并后少占材质 sampler）：
#   layer0 = normal：RG=粗法线 xy（0.5+n*0.5），BA=近景高度细节坡度（encode_slope）；
#   layer1 = relief：RG=粗段细节坡度，BA=细段细节坡度（encode_slope）；
#   layer2 = detail：R=静态细节噪声（0x80=恒等），GBA=0（B 方案迁入，MID/HIGH 用）；
#   layer3 = occluder：RGBA8 = 两个 16-bit cell.index（主/次遮挡源，0xFFFF=无；B 方案
#            GI 弹射用，shader texelFetch；不再需要 bounce_lut）；
#   layer4 = edge_distance：R=到次生格的归一距离、G=沟谷 crease、BA=8 邻域水/湖占比
#            （海岸 halo 的连续场；LINEAR 采样）；
#   layer5 = edge_neighbor：RG=次生 cell id 16-bit（0xFFFF=无，shader 必须 texelFetch）、
#            B=water_depth R（陆地侧覆盖场备用）、A 预留 0。
# layer4/5 直接取自同一个 native tile bundle（edge_distance / edge_neighbor），
# **零新增烘焙计算**；层数门控 terrain_edge_layers_bound=(layers>=6)。
# 与 2D terrain_normal_tex 同尺寸、同 uv；由 _bake_legacy_static_surface 用 native
# run_bake_visual_tile_layer_pass 整图单 tile 烘一次后上传（detail 来自
# terrain_detail_tex、occluder 来自 gi_occluder_tex，均在 bake 期已就绪）。
# 桌面 tiled 用 visual_tiles 的 normal/relief/detail/water/edge 数组，此时本字段为 null。
var terrain_surface_tex: Texture2DArray
# [terrain-horizon 2026-07-03] 生成期烘焙 8 方向 horizon angle（RGBA8，每通道拆 high/low
# nibble 承载两个方向）。运行期按 TOD 太阳方位插值，只遮蔽 direct lighting；移动端可为空。
var terrain_horizon_tex: ImageTexture
# [terrain-horizon-gpu 2026-07-03] GPU 离屏烘焙登记位 + 参数。map_baker 选 GPU 路径时只置位
# 并存参数（steps/step_px/max_horizon_angle/bias/height_world_scale/texel_x/texel_y），实际
# 烘焙由 HexRenderer.set_map 在场景树内用 SubViewport + canvas shader 延迟完成后回填上面的 tex。
var terrain_horizon_gpu_pending: bool = false
var terrain_horizon_gpu_params: Dictionary = {}
# 兼容旧调试/数据通道的海冰 R8 纹理。主地图海冰视觉不采样它；
# sea_ice_atlas_upload 默认不再注册。
var sea_ice_tex: ImageTexture
# Per-pixel weather field for WeatherLayer. Updated only after weather ticks.
var weather_field_tex: ImageTexture
# 主地图动态状态 atlas。低频/dirty 更新，shader 用它替代纯纬度派生温度/雪盖。
var dynamic_cell_atlas_tex: ImageTexture
# Ecology visual atlas, updated with the same low-frequency dirty path as
# dynamic_cell_atlas_tex.
var ecology_visual_atlas_tex: ImageTexture
# ─── map-visual-overhaul-v1：地图视觉重构新增 ImageTexture ───
# 主地图 fragment 严格 ≤8 sample 的"邻域平滑 / 海冰生命化"全部接到这里。
# 任何"看起来需要邻域"的视觉都由 baker 端预烘到这些 atlas，shader 单点采样。
var dyn_atlas_smooth_tex: ImageTexture     # RGBA8 LINEAR, derived_size（与 dynamic_cell_atlas 同尺寸）
var ice_state_tex: ImageTexture             # R8 LINEAR, derived_size（每像素 = sea_ice_frac × 255）
# Systemic Ocean Currents：独立的上升流 R8 纹理。仅调试可视化（F6 扩展）消费；
# 主视觉路径不需要它。bake_world 与 rebake_ocean_currents 都会同步更新。
var upwelling_tex: ImageTexture
# v10.noise-pack：共享 tileable 噪声包（256×256 RGBA8，filter_linear_mipmap + repeat_enable）。
# R=raw value noise；G/B/A=2/3/4 octave fBM 预积分。world_map 的 fbm(p,N)
# 全局降为 1 次 texture fetch，由 MapBaker lazy 生成，跨 world 实例共享同一张 ImageTexture。
var noise_tex: ImageTexture

# [terrain-material-tiles] Transient shared Texture2DArray for HIGH terrain
# material sampling. It is deliberately not part of map/save state.
var terrain_material_tex: Texture2DArray
var terrain_material_tex_bound: bool = false
var terrain_material_deferred: bool = false

# ─── Cell-index indirection（province-ID 间接寻址，feature-flag 可回退）───────
# 把"hex 内恒定"的视觉 atlas 改为"静态 cell 索引图 + per-cell LUT"间接寻址，
# 让 shader 自己做 pixel→cell 解析，把 fan-out 目标从 n_pix 压到 n_cells。
#
# map_index_atlas（复用 enum_atlas_tex 字段）：RGBA8 NEAREST，derived_size。
#   R=biome，G/B=cell.index 低/高字节，A=landform；map 外像素写哨兵 0xFFFF。

# enum_lut / dyn_lut / eco_lut：per-cell LUT 纹理（lut_dims 网格，NEAREST）。
#   enum_lut(RGBA8)=biome/veg/cover/迷雾知识度 k；
#     A 通道搭车在 enum_lut 上，是因为主地形已经无条件采样这张 LUT——
#     迷雾灰化与未探索早退因此是**零新增 texture sample**，只多读一个分量。
#     代价是迷雾值被绑进 LUT 的日刷节奏，encode_cell_luts（C++）与
#     _bake_cell_luts_gd（GDScript fallback）两条打包路径都必须带上当前值。
#   dyn_lut(RGBA8)=temp/wet/snow/(ice|vitality)；
#   eco_lut(RGBA8)=foliage/stress/transition/growth。更新=写 n_cells texel + 一次 update。
# lut_dims：(lut_w, lut_h)，lut_w=min(n_cells, 2048)，lut_h=ceil(n_cells/lut_w)。
var enum_lut_tex: ImageTexture
var dyn_lut_tex: ImageTexture
# 动态 LUT 双缓冲：更新时写入非当前采样纹理，完成后交换引用，避免高频
# ImageTexture.update 与渲染帧竞争；固定两张纹理，避免长期运行持续分配 GPU 资源。
var dyn_lut_tex_back: ImageTexture
var eco_lut_tex: ImageTexture
# [terrain-gi 2026-07-31] bounce_lut（RGBA8 NEAREST，同 lut_dims 网格）：per-cell 弹射代表色。
#   RGB=该 cell 当前地表代表色（sRGB 域），A=有效性/强度缩放（0=水体或 map 外，不参与弹射）。
#   与 enum/dyn/eco 同一次 refresh_cell_luts_daily 产出，因此雪盖/物候/枯荣变化会自动
#   反映到弹射色上，不需要重烘任何几何。刻意是近似量而非 fragment albedo 的精确镜像——
#   弹射项乘了 (1-V_sky) 与 ≤0.3 的增益，能量占比极低，不值得再维护一份 CPU/GPU 双实现。
var bounce_lut_tex: ImageTexture
# [terrain-gi 2026-07-31 / terrain-web-baked-surface-B 2026-11-01] 全局遮挡源图
# （RGBA8，hm_size）：RG=主导遮挡源 cell id 低/高字节，BA=次遮挡源，0xFFFF=无有效遮挡源。
#   - tiled 桌面：visual_tiles.gi_occluder（compute 产出）；
#   - Web 全档位（B 方案）：由 horizon CPU bundle 同一次 marching 顺带产出（emit_occluder_cells），
#     再 resize NEAREST 进非 tiled surface array 的 layer3，shader 用 texelFetch 读取，
#     GI 弹射颜色改由 enum_lut 的 biome 近似（不再需要 bounce_lut）；
#   - 桌面 legacy 非 tiled：GPU horizon 路径不产出 → 该层为 0xFFFF 中性（无弹射）。
var gi_occluder_tex: ImageTexture
# weather_lut（cloud-from-field 2026-06-20）：per-cell 天气场 LUT，RGBA8 NEAREST，lut_dims。
#   R=weather_type，G=intensity，B=cloud，A=vapor。由 encode_cell_luts 与 enum/dyn/eco 同批
#   产出（C++ 优先，GDScript fallback），weather_overlay.gdshader 经 cell-index 间接寻址逐格
#   采样驱动云分布——天气云不再用 fronts 椭圆摘要，而是精确对应 HexCell.weather_*。
var weather_lut_tex: ImageTexture
var weather_lut_prev_tex: ImageTexture  # 上一仿真帧 LUT(渲染帧间插值减两次更新间横跳)
# Native worker commits stage pixel bytes until this world's renderer presents them.
var staged_cell_lut_upload: Dictionary = {}
var weather_lut_update_usec: int = 0  # LUT 上次更新时刻(weather_layer 据此与 LUT 节奏对齐推进 weather_lerp)
var valley_fog := preload("res://scripts/rendering/bakers/valley_fog_publication.gd").new()
var lut_dims: Vector2i = Vector2i.ZERO
# This world's last weather publication, in cell.index order.
var _weather_wind_publication: Dictionary = {}
# ─── [cell-field-overlays 2026-11-18] 天气/风的 offset 空间表（方案 §3.3）─────────────
# weather_table：Texture2DArray（RGBA8，**4 层**，map_w × map_h，1 texel = 1 格，
# **offset 空间**，texel 线性下标 = row * map_w + col）。存在的理由只有一个：让天气
# overlay 的场函数（`pk_hex_tri` 给出的是 offset 坐标）能用 **texelFetch** 直接三格取值，
# 不再经 `map_index_atlas` 的 `cell.index` 间接寻址（那段是依赖读 + 每张表都多一次）。
#
#   layer 0 / 1  ：天气 A / B —— R=type G=intensity B=cloud A=vapor，
#                  与 `weather_lut_tex` **逐字节同源**（同一份 index 空间字节按 o2i 重排）
#   layer 2 / 3  ：风 A / B   —— 与 `cloud_shadow_field` 的 `wind_lut` 同编码
#                  （RG = 单位风向 *0.5+0.5，B = speed/20，A = 1；
#                   编码器唯一实现是 `weather_wind_source.encode_wind()`）
#
# **双缓冲靠层号，不拷贝数据**：每次天气提交只用 `Texture2DArray.update_layer()` 写
# 「当前没在当 cur 的那一层」（旧层），然后翻转一个 int uniform。所以
#   cur  = weather_table_cur        （0 或 1，-1 = 还没有任何一次成功提交）
#   prev = 1 - weather_table_cur
#   wind_cur = 2 + cur / wind_prev = 2 + prev
# 翻转语义等价于今天 weather_lut_tex / weather_lut_prev_tex 两张独立纹理，但少一次整图上传。
# `weather_table_valid == false` 时 shader 必须退化成旧 LUT 路径（不得读未初始化纹理）。
# 只由 `cell_lut_baker._publish_weather_table()` 写，其它模块只读。
var weather_table_tex: Texture2DArray = null
var weather_table_dims: Vector2i = Vector2i.ZERO   # (map_w, map_h)，与 cell_table_dims 同源
var weather_table_cur: int = -1                    # 当前天气层号 0/1；-1 = 未提交
var weather_table_valid: bool = false              # 成败标志（失败时 shader 走旧路径）
# ─── [cell-field 2026-11-18] per-cell 属性表（方案 §3.4 / 契约 §3、§5.1）───────────
# cell_table：Texture2DArray（RGBA8，**4 层**，map_w × map_h，1 texel = 1 格）。
# layer0/1/2 是 **offset 空间**（texel 线性下标 = row * map_w + col，**不是** cell.index
# 空间——cell.index 是 _cells 字典的插入顺序，shader 由 hex 坐标推不出来）；
# layer3 是 **cell.index 空间**（Web 方案 §3.1：第 i 格放在 (i % map_w, i / map_w)）。
#   由 cell_lut_baker 在发布 enum_lut / dyn_lut 的同一次 refresh 里**追加**产出
#   （不改三张 LUT 的字节与时机），层布局见契约 §3 + Web 方案 §3.1：
#     layer0 class          = biome / vegetation / cover / landform（生成期或地形改变时重写）
#     layer1 state          = temp / wet / snow / vitality|sea_ice（与 dyn_lut 逐字节同源，每日）
#     layer2 aux            = fog_k / water_depth / exact visibility / 0（探索或水深变化时）
#     layer3 class_by_index = 同 layer0 的四个通道，**不重排**（与 layer0 同一次判定刷新；
#                             前提 n_cells ≤ map_w × map_h，装不下时整层占位、不对外承诺）
#   cell_table_tex == null 或 cell_table_bound == false ⇒ shader 必须按"无表"退化
#   （不得读未初始化纹理）。cell_table_dims 是 shader 推 offset 的模数（回绕列走
#   posmod），必须与实际纹理尺寸一致；上面这几个字段只由发布器写，其它模块只读。
var cell_table_tex: Texture2DArray          # 4 层 RGBA8，map_w × map_h
var cell_table_dims: Vector2i = Vector2i.ZERO
var cell_table_bound: bool = false
var land_base_revision := 0
## Changes on upload, including updates to an existing enum texture or cell-table mask.
var fog_texture_revision := 0
## Display-only coverage derived lazily from the published auxiliary layer.
var cell_table_fog_coverage_source: Image
var cell_table_fog_coverage: FogTerrainCoverage
# [cell-field-web 2026-11-18] cell_table **实际可读**的层数（0 = 未发布）：
#   0 = 没有可用的表（发布失败 / 旧存档 / 旧图）；
#   3 = 只有 offset 空间的三层（layer3 因 n_cells > map_w*map_h 不可发布，第 4 层是占位）；
#   4 = 含 layer3 class_by_index，shader 可以按 cell.index 查 biome（GI 弹射色）。
# 语义是"这一版数据里 shader 允许读哪些层"，**不是** 纹理的 get_layers()——降级时纹理
# 仍然是 4 层，只是第 4 层没人能读。唯一写点：cell_lut_baker._publish_cell_table；
# 消费点：渲染推送的 `cell_class_index_bound = cell_table_layers >= 4`（陆地 + 水面两片
# program 各推一次，必须同值）。初始化就是 0，所以旧存档天然"不读 layer3"。
var cell_table_layers: int = 0

func publish_weather_wind(map: MapData, dims: Vector2i, stamp: int, bytes: PackedByteArray,
		reset_previous: bool = false) -> void:
	_weather_wind_publication = {
		"map_id": map.get_instance_id() if map != null else 0,
		"dims": dims,
		"stamp": stamp,
		"bytes": PackedByteArray(bytes),
		"reset_previous": reset_previous,
	}
	weather_lut_update_usec = stamp


func published_weather_wind_bytes(map: MapData) -> Variant:
	var publication := _weather_wind_publication
	if publication.is_empty() or map == null or publication.map_id != map.get_instance_id() \
			or publication.dims != lut_dims or publication.stamp != weather_lut_update_usec:
		return null
	# The packed-array constructor shares storage until a caller writes to it.
	# An empty array is a published result too, meaning there is no valid local wind.
	return PackedByteArray(publication.bytes)


func weather_wind_resets_previous() -> bool:
	return bool(_weather_wind_publication.get("reset_previous", false))


func fog_covers_surface(world_samples: Rect2, hex_size: float) -> bool:
	if cell_table_fog_coverage == null:
		if cell_table_fog_coverage_source == null:
			return false
		cell_table_fog_coverage = FogTerrainCoverage.new(
			cell_table_fog_coverage_source.get_data(), cell_table_dims)
		cell_table_fog_coverage_source = null
	return cell_table_fog_coverage.covers(world_samples, hex_size)
# [cell-field 2026-11-18] 边界扭曲场（方案 §3.5 / 契约 §2、§5.1）：C++ 的
# run_bake_terrain_index_pass 顺手输出的 RG8 逐像素场（W*H*2，R=x/G=y，
# v = clamp((warp+hi)/range, -1, 1)，byte = round((v*0.5+0.5)*255)）。
# terrain_index_baker 只做尺寸校验 + 暂存（_stash_boundary_warp），真正的消费者是
# 非 tiled 的 surface_baker（扩进 terrain_surface_tex.layer6）与 tiled 的 visual_tile_set
# （warp kind）。渲染器把 range 推成 shader 的 terrain_warp_range uniform，**不在 shader 里硬编码**。
var boundary_warp_buf: PackedByteArray = PackedByteArray()
const BORDER_WARP_SETTINGS = preload("res://data/rendering/border_warp.tres")
# 同一张地图的整图、分块、材质和拾取共享烘焙开始时的参数。
var border_warp: Dictionary = BORDER_WARP_SETTINGS.snapshot()
var boundary_warp_range: float = 1.6        # C++ PK_WARP_RANGE
var boundary_warp_clamped: int = 0
# [cell-field 2026-11-18] terrain_surface_tex 的 layer6（boundary_warp）是否真的烘出来了。
# 层数不足 7 / 该层被中性化时为 false，shader 的 VT_USE_BOUNDARY_WARP 退化成直边六边形
# （仍与 CPU cube_round 逐点一致，只是没有弯曲格界）。
var terrain_warp_layer_bound: bool = false
var terrain_gi_sky_layer_bound: bool = false
var terrain_horizon_dir_layers_bound: bool = false

# ─── [ptt-gi] 轻量化预计算辐射传输全局光照（Precomputed Terrain Transfer GI）───
# ptt_transfer_idx_tex : 4 层 RGBA8 Texture2DArray（ptt_gi_size），每层每像素存 2 个来源 GI
#                        texel 坐标 (R=x0, G=y0, B=x1, A=y1)，共 K=8 共享权重重采样索引。
# ptt_coupling_tex     : RGBA8 ImageTexture（ptt_gi_size）：
#                        R = round(C_i * 255)，G/B = round((n.xy * 0.5 + 0.5) * 255)，
#                        A = round(clamp(n.z, 0, 1) * 255)。
# ptt_albedo_tex       : RGBA8 ImageTexture（ptt_gi_size）：RGB = 地表代表色，A = 255 陆地 / 0 水体。
var ptt_transfer_idx_tex: Texture2DArray = null
var ptt_coupling_tex: ImageTexture = null
signal ptt_albedo_changed
var ptt_albedo_tex: ImageTexture = null
var ptt_albedo_bytes := PackedByteArray()
var ptt_gi_size: Vector2i = Vector2i.ZERO
var ptt_gi_ready: bool = false
var ptt_bake_deferred := false
var ptt_albedo_refresh_suspended := false
# Latest published cell colors, also used when PTT starts or resumes after mobile LOW.
var bounce_lut_bytes := PackedByteArray()

# Rebuild at bake time whenever hex_size changes. Rows align with derived_size.
# Dense Web owners share the native raster. Exposing either mutable legacy
# column makes both columns authoritative, including null versus signed IDs.
var _owner_slots := PackedInt32Array()
var _owner_indices := PackedInt64Array()
var _owner_present := PackedByteArray()
var _gi_owner_shape := Vector4i.ZERO
var _gi_owners: Array = []
var pixel_owner_indices: PackedInt64Array:
	get:
		_expand_owner_columns()
		return _owner_indices
	set(value):
		_expand_owner_columns()
		_owner_indices = value
var pixel_owner_present: PackedByteArray:
	get:
		_expand_owner_columns()
		return _owner_present
	set(value):
		_expand_owner_columns()
		_owner_present = value
# Web keeps the native raster and one reference per cell until renderer binding.
# Only callers that actually require the editable object array expand those rows.
var _pixel_slots := PackedInt32Array()
var _pixel_cells: Array = []
var _pixel_objects: Array = []
var pixel_to_cell_lookup: Array:
	get:
		_expand_pixel_objects()
		return _pixel_objects
	set(value):
		_drop_pixel_slots()
		_pixel_objects = value
		invalidate_pixel_owner_snapshot()


func compact_owner_slots() -> PackedInt32Array:
	return PackedInt32Array(_owner_slots)


func _clear_owner_slots() -> void:
	_owner_slots = PackedInt32Array()
	_gi_owner_shape = Vector4i.ZERO
	_gi_owners = []


func _expand_owner_columns() -> void:
	if _owner_slots.is_empty():
		return
	_owner_indices.resize(_owner_slots.size())
	_owner_present.resize(_owner_slots.size())
	for i in _owner_slots.size():
		var slot := _owner_slots[i]
		if slot >= 0:
			_owner_indices[i] = slot
			_owner_present[i] = 1
	_clear_owner_slots()


# Sample once at GI resolution. Daily albedo updates still use the native packer.
func gi_owner_columns(source: Vector2i, target: Vector2i) -> Array:
	if _owner_slots.is_empty() or source.x * source.y != _owner_slots.size() \
			or source.x <= 0 or source.y <= 0 or target.x <= 0 or target.y <= 0:
		return []
	var shape := Vector4i(source.x, source.y, target.x, target.y)
	if shape == _gi_owner_shape:
		return _gi_owners
	var indices := PackedInt64Array()
	var present := PackedByteArray()
	indices.resize(target.x * target.y)
	present.resize(indices.size())
	for y in target.y:
		var row := int((y + 0.5) / target.y * source.y) * source.x
		for x in target.x:
			var slot := _owner_slots[row + int((x + 0.5) / target.x * source.x)]
			if slot >= 0:
				var i := y * target.x + x
				indices[i] = slot
				present[i] = 1
	_gi_owner_shape = shape
	_gi_owners = [indices, present]
	return _gi_owners


func pixel_lookup_size() -> int:
	return _pixel_slots.size() if not _pixel_slots.is_empty() else _pixel_objects.size()


# Consumers read these together only before retirement. Empty means object fallback.
func compact_pixel_slots() -> PackedInt32Array:
	return _pixel_slots


func compact_pixel_cells() -> Array:
	return _pixel_cells


func _drop_pixel_slots() -> void:
	_pixel_slots = PackedInt32Array()
	_pixel_cells = []


func _expand_pixel_objects() -> void:
	if _pixel_slots.is_empty():
		return
	_pixel_objects.resize(_pixel_slots.size())
	for i in _pixel_slots.size():
		var slot := _pixel_slots[i]
		if slot >= 0:
			_pixel_objects[i] = _pixel_cells[slot]
	_drop_pixel_slots()


# Direct replacement remains supported by the script sampler. It disables the
# native snapshot until a bake publishes matching arrays. A caller editing an
# existing Array element or a referenced HexCell.index must invalidate explicitly.
func invalidate_pixel_owner_snapshot() -> void:
	_expand_pixel_objects()
	_clear_owner_slots()
	_owner_indices = PackedInt64Array()
	_owner_present = PackedByteArray()


func publish_pixel_lookup(lookup: Array, indices: PackedInt64Array,
		present: PackedByteArray) -> void:
	pixel_to_cell_lookup = lookup
	pixel_owner_indices = indices
	pixel_owner_present = present


## Keep the numeric snapshot, without ever expanding deferred rows on retirement.
func retire_pixel_object_lookup() -> void:
	if _owner_slots.is_empty() and _owner_indices.is_empty():
		return
	_drop_pixel_slots()
	_pixel_objects.clear()


# Only dense, identity-indexed rows are interchangeable with native raster slots.
# Custom cells retain their signed 64-bit index, distinct from an absent owner.
func _publish_compact_slots(slots: PackedInt32Array, cells: Array, count: int) -> bool:
	if slots.size() != count or count <= 0 or cells.is_empty():
		return false
	var limit := cells.size()
	for ci in limit:
		var cell: HexCell = cells[ci]
		if cell == null or cell.index != ci:
			return false
	for slot in slots:
		if slot < -1 or slot >= limit:
			return false
	pixel_to_cell_lookup = []
	_owner_slots = PackedInt32Array(slots)
	# The packed copy constructor shares backing storage until the input is edited.
	_pixel_slots = PackedInt32Array(slots)
	_pixel_cells = cells.duplicate()
	return true


func publish_pixel_lookup_indices(p2c: PackedInt32Array, cells_by_index: Array,
		pixel_count: int, n_cells: int = -1, compact: bool = OS.has_feature("web")) -> void:
	if not compact or not _publish_compact_slots(p2c, cells_by_index, pixel_count):
		_publish_pixel_objects(p2c, cells_by_index, pixel_count)
	var count_cells: int = cells_by_index.size() if n_cells < 0 else n_cells
	var defer_lists := compact and not _pixel_slots.is_empty()
	var lists: Dictionary = {}
	if cell_first_px_arr.size() >= count_cells and cell_px_count_arr.size() >= count_cells:
		var flat_n: int = flat_px_indices_arr.size()
		for ci in range(count_cells):
			var count: int = cell_px_count_arr[ci]
			if count <= 0:
				continue
			var start: int = cell_first_px_arr[ci]
			if start < 0 or start + count > flat_n:
				continue
			var cell: HexCell = cells_by_index[ci] if ci < cells_by_index.size() else null
			if cell == null:
				continue
			if defer_lists:
				lists[cell] = Vector2i(start, start + count)
			else:
				lists[cell] = flat_px_indices_arr.slice(start, start + count)
	cell_pixel_lists = {} if defer_lists else lists
	if defer_lists and not lists.is_empty():
		_pixel_ranges = lists
		_range_pixels = PackedInt32Array(flat_px_indices_arr)


func _publish_pixel_objects(p2c: PackedInt32Array, cells_by_index: Array, pixel_count: int) -> void:
	var lookup: Array = []
	lookup.resize(pixel_count)
	var indices := PackedInt64Array()
	indices.resize(pixel_count)
	var present := PackedByteArray()
	present.resize(pixel_count)
	if p2c.size() == pixel_count:
		for i in range(pixel_count):
			var ci: int = p2c[i]
			var cell: HexCell = cells_by_index[ci] if ci >= 0 and ci < cells_by_index.size() else null
			lookup[i] = cell
			if cell != null:
				indices[i] = int(cell.index)
				present[i] = 1
	publish_pixel_lookup(lookup, indices, present)


# Daily-sim perf opt：water cell → PackedInt32Array(像素 index 列表) 反向索引。
# 在 _bake_height_biome_moisture 的同一次循环里，pixel_to_cell_lookup 写入时
# 顺带按 cell 分桶。`bake_sea_ice_fraction_only` 据此**只遍历水格像素**，把
# 全图 620k 像素循环降到 ~180k（水占 ~30%）；同时按 cell 量化字节后批量写入，
# 而不是每像素重新读取 sea_ice_fraction → clampf → round。
# - key   : HexCell 引用（仅 _is_water(terrain) 的格子；陆地恒 0 不需要写入像素）
# - value : PackedInt32Array，元素是该 cell 在 derived buffer 中覆盖的像素 1D index
# 当 bake_world 重跑时连同 pixel_to_cell_lookup 一起重建；其它路径只读。
var water_cell_pixel_lists: Dictionary = {}

# Daily-sim perf opt 阶段 P：**所有 cell**（含陆地） → PackedInt32Array 反向索引。
# 与 water_cell_pixel_lists 同源构建（_bake_height_biome_moisture 的同一桶式分发），
# 但覆盖整图所有非空 cell。给 rebake_cover_tex_only / rebake_vegetation_tex_only 用——
# weather_system 每日翻 cover 的 cell 一般 < 30 个，而当前 fast path 仍需扫 614k 像素
# 拷贝所有 byte。改造后逐 cell 比对 byte 缓存，只写真正变化的 cell 像素列表，典型日
# 像素操作量从 614k 降到 < 5k（命中率 ~99% 跳过），与 ice_bake 完全同构。
# - key   : HexCell 引用（包括陆地）
# - value : PackedInt32Array，该 cell 在 derived buffer 中覆盖的像素 1D index
# bake_world 重跑时与 pixel_to_cell_lookup 同步重建。
# Native Web consumers already use flat CSR. Preserve its publication by COW
# until a legacy consumer actually requests independently editable slices.
var _pixel_ranges: Dictionary = {}
var _range_pixels := PackedInt32Array()
var cell_pixel_lists: Dictionary = {}:
	get:
		if not _pixel_ranges.is_empty():
			print("[pixel-lists] expanding %d legacy pixel indices" % _range_pixels.size())
			for cell in _pixel_ranges:
				var span: Vector2i = _pixel_ranges[cell]
				cell_pixel_lists[cell] = _range_pixels.slice(span.x, span.y)
			_pixel_ranges = {}
			_range_pixels = PackedInt32Array()
		return cell_pixel_lists
	set(value):
		_pixel_ranges = {}
		_range_pixels = PackedInt32Array()
		cell_pixel_lists = value

# P1：cell_pixel_lists 的 SoA 形态（CSR 布局）。
# 给 dynamic_visual_atlas 4 个 phase 的 _pack_csr_for_cells 走 fast path 用，
# 消除 Dictionary[HexCell→PackedInt32Array] 的 K 次 has() + get() 哈希查找。
#
# 布局（与 cell.index 严格对齐，长度 = map.cell_count()）：
#   cell_first_px_arr[cell_idx]    : 该 cell 在 flat_px_indices_arr 里的起始偏移
#                                    (-1 = 该 cell 无像素 / map 外)
#   cell_px_count_arr[cell_idx]    : 该 cell 拥有的像素数量（0 = 无像素）
#   flat_px_indices_arr            : 所有 cell 的像素 idx 串接（按 cell_idx 顺序）
#
# 与 Dictionary 版本同源构建（_bake_height_biome_moisture 同一桶分发）；
# Dict 版本仍保留——给 finalize / rebake_cover_tex_only 等仍按 cell_key 查的
# 旧路径继续跑。water_cell_pixel_lists 在 production 代码里始终为空（仅测试用），
# 因此不为它构建 SoA 镜像。
var cell_first_px_arr: PackedInt32Array = PackedInt32Array()
var cell_px_count_arr: PackedInt32Array = PackedInt32Array()
var flat_px_indices_arr: PackedInt32Array = PackedInt32Array()

# ─── 采样接口（给 MapGenerator 在 hex 中心采样用） ────────────────────────

func sample_height(world_pos: Vector2) -> float:
	return _bilinear_float(height_buffer, hm_size, world_pos)

func sample_flow(world_pos: Vector2) -> float:
	return _bilinear_float(flow_buffer, derived_size, world_pos)

func sample_moisture(world_pos: Vector2) -> float:
	return _bilinear_float(moisture_buffer, derived_size, world_pos)

func sample_biome(world_pos: Vector2) -> int:
	return _sample_byte(biome_buffer, world_pos)

# Milestone 2：植被 / 覆盖物采样接口，调用方语义与 sample_biome 完全一致。
func sample_vegetation(world_pos: Vector2) -> int:
	return _sample_byte(vegetation_buffer, world_pos)

func sample_cover(world_pos: Vector2) -> int:
	return _sample_byte(cover_buffer, world_pos)

# Milestone 3：盛行风采样（RG8 解码回 [-1, 1]）。给 WeatherSystem 推进锋面用。
func sample_wind(world_pos: Vector2) -> Vector2:
	if wind_field_buffer.is_empty():
		return Vector2.ZERO
	var uv := _world_to_uv(world_pos)
	var W := derived_size.x
	var H := derived_size.y
	var x := clampi(int(round(uv.x * float(W - 1))), 0, W - 1)
	var y := clampi(int(round(uv.y * float(H - 1))), 0, H - 1)
	var idx := (y * W + x) * 2
	if idx + 1 >= wind_field_buffer.size():
		return Vector2.ZERO
	var r: float = float(wind_field_buffer[idx]) / 255.0 * 2.0 - 1.0
	var g: float = float(wind_field_buffer[idx + 1]) / 255.0 * 2.0 - 1.0
	return Vector2(r, g)

# 任务 7：洋流采样（RG8 解码回 [-1, 1]）。给 MapGenerator._compute_ocean_currents 将
# per-pixel 场折返到 per-cell（HexCell.ocean_current）。也可给将来的逻辑系统直读。
func sample_ocean_current(world_pos: Vector2) -> Vector2:
	if ocean_current_buffer.is_empty():
		return Vector2.ZERO
	var uv := _world_to_uv(world_pos)
	var W := derived_size.x
	var H := derived_size.y
	var x := clampi(int(round(uv.x * float(W - 1))), 0, W - 1)
	var y := clampi(int(round(uv.y * float(H - 1))), 0, H - 1)
	var idx := (y * W + x) * 2
	if idx + 1 >= ocean_current_buffer.size():
		return Vector2.ZERO
	var r: float = float(ocean_current_buffer[idx]) / 255.0 * 2.0 - 1.0
	var g: float = float(ocean_current_buffer[idx + 1]) / 255.0 * 2.0 - 1.0
	return Vector2(r, g)

# Systemic Ocean Currents：上升/下沉流采样（R8 解码回 [-1, 1]）。
# 语义与 ocean_upwelling_buffer 字段注释一致。
func sample_upwelling(world_pos: Vector2) -> float:
	if ocean_upwelling_buffer.is_empty():
		return 0.0
	var uv := _world_to_uv(world_pos)
	var W := derived_size.x
	var H := derived_size.y
	var x := clampi(int(round(uv.x * float(W - 1))), 0, W - 1)
	var y := clampi(int(round(uv.y * float(H - 1))), 0, H - 1)
	var idx := y * W + x
	if idx >= ocean_upwelling_buffer.size():
		return 0.0
	return (float(ocean_upwelling_buffer[idx]) / 255.0) * 2.0 - 1.0

# 任务 7：打包所有 is_water cell 的 ocean_current 为 PackedVector2Array（按主存储遥历顺序）。
# 供渲染层纹理化（编码为 RG16F）上传给 water shader 做流线 scroll 使用。
#
# 结果顺序与 map.all_cells() 一致；陆地 cell 对应的项为 Vector2.ZERO。
func get_ocean_current_field(map) -> PackedVector2Array:
	var arr := PackedVector2Array()
	if map == null:
		return arr
	var cells: Array = map.all_cells()
	arr.resize(cells.size())
	for i in range(cells.size()):
		var cell = cells[i]
		arr[i] = cell.ocean_current if cell != null else Vector2.ZERO
	return arr

func _sample_byte(buf: PackedByteArray, world_pos: Vector2) -> int:
	if buf.is_empty():
		return 0
	var uv := _world_to_uv(world_pos)
	var W := derived_size.x
	var H := derived_size.y
	var x := clampi(int(round(uv.x * float(W - 1))), 0, W - 1)
	var y := clampi(int(round(uv.y * float(H - 1))), 0, H - 1)
	return int(buf[y * W + x])

# ─── 内部 ─────────────────────────────────────────────────────────────────

func _world_to_uv(world_pos: Vector2) -> Vector2:
	if world_bounds.size.x < 0.001 or world_bounds.size.y < 0.001:
		return Vector2(0.5, 0.5)
	var sample_x := world_pos.x
	if wrap_period_x > 0.0001:
		sample_x = fposmod(sample_x, wrap_period_x)
	var u := (sample_x - world_bounds.position.x) / world_bounds.size.x
	var v := (world_pos.y - world_bounds.position.y) / world_bounds.size.y
	return Vector2(clampf(u, 0.0, 1.0), clampf(v, 0.0, 1.0))

func _bilinear_float(buf: PackedFloat32Array, size: Vector2i, world_pos: Vector2) -> float:
	if buf.is_empty() or size.x <= 0 or size.y <= 0:
		return 0.0
	var uv := _world_to_uv(world_pos)
	var W := size.x
	var H := size.y
	var fx := uv.x * float(W - 1)
	var fy := uv.y * float(H - 1)
	var x0 := clampi(int(floor(fx)), 0, W - 1)
	var y0 := clampi(int(floor(fy)), 0, H - 1)
	var x1 := mini(x0 + 1, W - 1)
	var y1 := mini(y0 + 1, H - 1)
	var tx := fx - float(x0)
	var ty := fy - float(y0)
	var v00 := buf[y0 * W + x0]
	var v10 := buf[y0 * W + x1]
	var v01 := buf[y1 * W + x0]
	var v11 := buf[y1 * W + x1]
	var v0 := lerpf(v00, v10, tx)
	var v1 := lerpf(v01, v11, tx)
	return lerpf(v0, v1, ty)


# Only for run_bake_latitude_field_pass output, never arbitrary overlay data.
func compact_native_latitude_rows() -> void:
	var width := derived_size.x
	var height := derived_size.y
	if width <= 1 or height <= 0 or latitude_buffer.size() != width * height:
		return
	var rows := PackedFloat32Array()
	rows.resize(height)
	for y in height:
		rows[y] = latitude_buffer[y * width]
	latitude_buffer = rows
	latitude_pixels_per_value = width


func first_cell_pixel(cell: HexCell) -> int:
	if not _pixel_ranges.is_empty():
		var span: Vector2i = _pixel_ranges.get(cell, Vector2i.ZERO)
		return _range_pixels[span.x] if span.y > span.x else -1
	var pixels: PackedInt32Array = cell_pixel_lists.get(cell, PackedInt32Array())
	return pixels[0] if not pixels.is_empty() else -1


func has_cell_pixel_lists() -> bool:
	return not _pixel_ranges.is_empty() or not cell_pixel_lists.is_empty()
