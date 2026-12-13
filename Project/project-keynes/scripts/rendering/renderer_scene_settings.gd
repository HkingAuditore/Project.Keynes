extends "res://scripts/rendering/renderer_detail_settings.gd"

## Owns the renderer scene's serialized settings and their live material setters.

const RendererSceneServices = preload("res://scripts/rendering/renderer_scene_services.gd")
const RendererDetailLayers = preload("res://scripts/rendering/renderer_detail_layers.gd")
const RendererShaderWater = preload("res://scripts/rendering/renderer_shader_water.gd")
const RendererTerrainHorizon = preload("res://scripts/rendering/renderer_terrain_horizon.gd")
const LightingBindings = preload("res://scripts/rendering/renderer_lighting_bindings.gd")

@export var hex_size: float = 22.0:
	set(v):
		hex_size = maxf(4.0, v)
		RendererSceneServices._after_hex_size(self)

@export var shader_path: String = "res://shaders/world_map.gdshader"
var world_material: ShaderMaterial:
	get:
		return MaterialSyncHub.load_source_material(&"world_map")

@export_storage var world_lighting_profile: WorldLightingProfile:
	set(value):
		world_lighting_profile = value
		RendererSceneServices._after_world_lighting_profile(self)

@export_group("Shader Hot Reload")
@export var shader_hot_reload_enabled: bool = true
@export_range(0.1, 5.0, 0.1) var shader_hot_reload_interval: float = 0.35

# ─── Hypsometric 色阶（海陆双向，从深到浅） ──────────────────────────────
var parchment_tint: Color:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"parchment_tint", Color(0.96, 0.88, 0.74))
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"parchment_tint", value)

var parchment_strength: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"parchment_strength", 0.10)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"parchment_strength", value)

var terrain_materials_enabled: bool:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"terrain_materials_enabled", true)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"terrain_materials_enabled", value)

var water_flow_advection: float:
	get:
		return MaterialSyncHub.get_param(&"world_water", &"water_flow_advection", 1.15)
	set(value):
		MaterialSyncHub.push_param(&"world_water", &"water_flow_advection", value)

@export_range(1, 8, 1) var dyn_atlas_upload_stride: int = 2
# 调试用：true 时雪盖跳过 fbm cosmetic 抖动，直接拿 dyn_snow（CPU snow_cover）上屏。
# 用于验证"info_panel 显示的 snow_cover 是否真的体现在屏幕像素上"。
var debug_force_dyn_snow_only: bool = false

var axial_tilt_deg: float = 23.5

# ─── Milestone 2：植被 / 覆盖物双通道（与 biome_tex 同分辨率，NEAREST 采样） ──
# vegetation_axis_strength：HILL/MOUNTAIN/PLAIN 等"主色单一"的地形上，按真实
# 植被 id 给 col 做轻度色相调制。0 关闭、1.0 完全替换成植被 tint × 原色。
# cover_axis_strength：FLOODING/PERMAFROST/GLACIER 等覆盖物在 fragment 末尾的
# 叠加强度（SNOW 仍走原 dynamic_snow 路径，避免与 snow_factor 双叠）。
var ecology_visual_quality: int = 2

# ─── Milestone 3：天气 overlay 总强度（0 关闭，1 全力） ─────────────────
@export_group("Weather (Milestone 3)")
@export_range(0.0, 1.0, 0.01) var weather_strength: float = 1.0

## 开启后显示黑白云影 Mask：黑=无云影，白=云影区域。
var cloud_shadow_debug_view: bool = false:
	set(value):
		cloud_shadow_debug_view = RendererShaderWater._assign_cloud_shadow_debug_view(self, value)

## 云影实际采样诊断：0 正常，1 field，2 云影量，3 local_day，4/5 可见度，6/7 遮蔽量。
@export_range(0, 7, 1) var cloud_shadow_debug_mode: int = 0:
	set(value):
		cloud_shadow_debug_mode = clampi(value, 0, 7)
		RendererShaderWater._push_cloud_shadow_material_inputs(self)

# [parallax-rain] 俯视雨幕参数：camera_pitch 控制雨滴侧投影长度收缩
var camera_pitch_deg: float = 75.0
var wind_dir: Vector2 = Vector2(0.3, 1.0)
var wind_strength: float = 0.15

# ─── Visual Overhaul（任务 1）：视觉总开关 ────────────────────────
# 这组变量由 main.gd 通过 set_*() 推进；shader 分支逐步在任务 3~9 中接入。
# 默认值与 main.gd 一致，保证 renderer 被单独调试时也有合理初值。
@export_group("Visual Overhaul")
@export_range(0, 2, 1) var visual_quality: int = 1
## A/B switch for the HIGH terrain material-array path. This is intentionally
## not exposed as a player-facing setting; false restores the legacy path.
## 地表诊断视图 id（0 = 正常画面）。0..17 为既有视图，18..23 是
## [cell-field 2026-11-18] 新增的六个解析格界对照视图（只在 PK_CELL_FIELD 变体里编得出来）：
##   18 = dom 一致性（解析格归属 vs 烘焙 map_index，不一致处标红）
##   19 = 三格权重 RGB（权重直接上屏，看对偶三角是否连续）
##   20 = gap 差值（解析 gap vs edge_distance.R）
##   21 = warp 可视化（扭曲场 rg → 屏幕向量）
##   22 = dom offset 编码（R,G=col 低/高字节，B=row 低字节，A=1.0；
##        tests/world/cell_field_gpu_parity_probe.gd 回读后逐像素与 DCHexCellField.dom_at 比对）
##   23 = 实际带宽 band 灰阶（band/0.86；经线接缝整列变白 = 导数取在已回绕坐标上的回归信号）
## 上限必须与 clampi、GM 面板条目、shader 里的 `terrain_surface_debug_view == 2x` 同步改。
@export_range(0, 23, 1) var terrain_surface_debug_view: int = 0:
	set(value):
		var was_split := RendererShaderWater._split_active(self)
		terrain_surface_debug_view = clampi(value, 0, 23)
		RendererShaderWater._apply_surface_debug_view(self, was_split)

## 陆地 / 水面双 program 总开关，可用于远程 inspector 的 A/B。
## 默认全平台启用；`terrain_surface_debug_view != 0` 或（Compatibility 后端 + tiled）时
## 自动回退单 program（见 _split_active()）。关掉即完全回到今天的单 program + 单 quad。
@export var split_land_water_passes: bool = true:
	set(value):
		if split_land_water_passes == value:
			return
		split_land_water_passes = value
		RendererShaderWater._apply_split_land_water_passes(self)

## 拆分时是否使用保守覆盖 mesh（TerrainCoverageMesh 模块）。
## 关掉 / 模块缺失 / 构建失败 ⇒ 两张 program 共享整张 quad（保底可运行，行为=今天）。
@export var terrain_coverage_mesh_enabled: bool = true:
	set(value):
		if terrain_coverage_mesh_enabled == value:
			return
		terrain_coverage_mesh_enabled = value
		RendererTerrainHorizon._apply_coverage_mesh_enabled(self)

## [cell-field 2026-11-18] 解析格界总开关（方案 §3.10「一个 define + 一个导出开关」）。
## **出货默认开**（2026-11-18 第二轮末尾打开；`project.godot` 里显式写 true）。
## 关闭时 shader 前缀一个字节都不变 ⇒ 与加这套功能之前逐像素一致，这是回退保证。
## 作用域 = 桌面 Vulkan / 移动 **+ Web / 桌面 Compatibility**：后者要先过 boot 自检
## （`cell_field_boot_allows()`），自检不过自动退回旧路径并在 `Engine` meta 里记 fail。
## 两个口：
##   · 项目设置 project_keynes/rendering/map_tiles/terrain_cell_field_enabled —— 部署期
##     默认值，_init() 读它作为本变量的初值（"setting + export" 惯例）；
##   · 本变量 —— 运行期权威，GM 面板 / 远程 inspector 可热切。
## 切换会重编 shader 变体（define 是编译期的）：见 RendererShaderWater._apply_cell_field_enabled()。
@export var terrain_cell_field_enabled: bool = true:
	set(value):
		if terrain_cell_field_enabled == value:
			return
		terrain_cell_field_enabled = value
		RendererShaderWater._apply_cell_field_enabled(self)

var terrain_ecotone_width: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"terrain_ecotone_width", 0.84)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"terrain_ecotone_width", value)
@export var day_night_enabled: bool = true
@export_group("永昼太阳")
## 每游戏年包含的 Shader 日数量；2 表示一年两轮，0.5 表示两年一轮。
@export_range(0.0, 32.0, 0.25, "or_greater") var shader_days_per_game_year: float = 2.0:
	set(value):
		shader_days_per_game_year = RendererShaderWater._assign_shader_days_per_game_year(self, maxf(value, 0.0))

## 太阳最低高度（角度）；抬高会缩短最长阴影。
@export_range(0.0, 45.0, 1.0) var eternal_min_elevation_deg: float = 10.0:
	set(value):
		eternal_min_elevation_deg = clampf(value, 0.0, 45.0)
		RendererShaderWater._push_eternal_daylight_uniforms(self)
## 日内最大时角（角度）；增大会扩大高低浮动并拉长早晚阴影。
@export_range(0.0, 89.0, 1.0) var eternal_max_hour_angle_deg: float = 70.0:
	set(value):
		eternal_max_hour_angle_deg = clampf(value, 0.0, 89.0)
		RendererShaderWater._push_eternal_daylight_uniforms(self)
@export_group("")
@export var extreme_weather_ground_effect_enabled: bool = true
@export var perf_sampler_enabled: bool = false

var terrain_horizon_strength: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"terrain_horizon_strength", 1.20)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"terrain_horizon_strength", value)
var terrain_horizon_softness: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"terrain_horizon_softness", 0.30)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"terrain_horizon_softness", value)
# The texels store an angle normalized by the bake range.
const terrain_horizon_max_angle: float = MapBaker.TERRAIN_HORIZON_MAX_ANGLE
var terrain_horizon_cast_floor: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"terrain_horizon_cast_floor", 0.82)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"terrain_horizon_cast_floor", value)
var terrain_horizon_debug_view: int = 0:
	set(value):
		terrain_horizon_debug_view = clampi(value, 0, 2)
		RendererTerrainHorizon._push_terrain_horizon_uniforms(self)

## 天空遮蔽强度。0 保留全天空亮度，bent normal 的天光方向仍可独立调整。
var gi_ao_strength: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"gi_ao_strength", 0.95)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"gi_ao_strength", value)
		LightingBindings.sync_world_macro_lighting(self)
## V_sky 下限。峡谷底部仍有岩壁多次散射，纯几何遮蔽的 0 会压成死黑并放大地表 dither 对比。
var gi_ao_floor: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"gi_ao_floor", 0.38)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"gi_ao_floor", value)
		LightingBindings.sync_world_macro_lighting(self)
## 仅打包 Horizon 回退路径使用。0 为双线性，1 为 2×2 箱式权重。预烘天空图使用烘焙时的滤波。
var gi_ao_smoothing: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"gi_ao_smoothing", 0.75)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"gi_ao_smoothing", value)
		LightingBindings.sync_world_macro_lighting(self)
## 环境光法线向 bent normal 偏转的比例。1.0 会完全丢弃几何法线，导致块状跳变。
var gi_bent_strength: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"gi_bent_strength", 0.45)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"gi_bent_strength", value)
		LightingBindings.sync_world_macro_lighting(self)
## 天空遮蔽的法线修正下限。1 关闭这层修正。
var gi_normal_floor: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"gi_normal_floor", 0.80)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"gi_normal_floor", value)
		LightingBindings.sync_world_macro_lighting(self)
## PTT-GI 总增益。0 关闭贡献，1 使用原始反弹辐照度，超过 1 艺术化放大。
var gi_bounce_strength: float:
	get:
		return MaterialSyncHub.get_param(&"world_map", &"gi_bounce_strength", 0.18)
	set(value):
		MaterialSyncHub.push_param(&"world_map", &"gi_bounce_strength", value)
		LightingBindings.sync_world_macro_lighting(self)
## 仅在启用二次反弹的桌面高档生效。0 只保留一次反弹，1 为原始二次贡献。
var ptt_second_bounce_gain: float:
	get:
		return MaterialSyncHub.get_param(&"world_lighting_composite", &"ptt_second_bounce_gain", 1.0)
	set(value):
		MaterialSyncHub.push_param(&"world_lighting_composite", &"ptt_second_bounce_gain", clampf(value, 0.0, 4.0))
		LightingBindings.sync_world_macro_lighting(self)
## 反弹光的色彩饱和度。0 为灰度，1 为原色，大于 1 增强地表染色。
var ptt_bounce_saturation: float:
	get:
		return MaterialSyncHub.get_param(&"world_lighting_composite", &"ptt_bounce_saturation", 1.0)
	set(value):
		MaterialSyncHub.push_param(&"world_lighting_composite", &"ptt_bounce_saturation", clampf(value, 0.0, 3.0))
		LightingBindings.sync_world_macro_lighting(self)
## 共享宏观光照中的天空辐照度增益。
var macro_sky_gain: float:
	get:
		return MaterialSyncHub.get_param(&"world_lighting_composite", &"macro_sky_gain", 1.05)
	set(value):
		MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sky_gain", clampf(value, 0.0, 3.0))
		LightingBindings.sync_world_macro_lighting(self)
## 共享宏观光照中的太阳直射增益。地形 horizon 可见度仍由 terrain_horizon_strength 控制。
var macro_sun_gain: float:
	get:
		return MaterialSyncHub.get_param(&"world_lighting_composite", &"macro_sun_gain", 0.85)
	set(value):
		MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sun_gain", clampf(value, 0.0, 3.0))
		LightingBindings.sync_world_macro_lighting(self)
## 共享宏观光照中的月光增益。
var macro_moon_gain: float:
	get:
		return MaterialSyncHub.get_param(&"world_lighting_composite", &"macro_moon_gain", 0.30)
	set(value):
		MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_moon_gain", clampf(value, 0.0, 3.0))
		LightingBindings.sync_world_macro_lighting(self)
## 0=off 1=sky visibility 2=bent normal 3=occluder cell id 4=bounce only 5=clay (gray albedo, full lighting)
## 6=clay rough 7=normal shade (all normals, fixed light) 8=normal shade (terrain geometry only)
var gi_debug_view: int = 0:
	set(value):
		gi_debug_view = clampi(value, 0, 8)
		RendererTerrainHorizon._push_terrain_horizon_uniforms(self)

@export_group("Visual Overhaul")
@export_storage var shrub_visual_profile: Resource = preload("res://data/visual/shrub_default.tres"):
	set(value):
		shrub_visual_profile = value
		RendererDetailLayers._after_visual_profile(self)
@export_storage var tree_visual_profile: Resource = preload("res://data/visual/tree_default.tres"):
	set(value):
		tree_visual_profile = value
		RendererDetailLayers._after_visual_profile(self)
@export_storage var grass_visual_profile: Resource = preload("res://data/visual/grass_default.tres"):
	set(value):
		grass_visual_profile = value
		RendererDetailLayers._after_visual_profile(self)
# 数据驱动点缀清单。留空时回退到上面 grass/shrub/tree 三个 profile（行为 1:1）。
# 配置后，hex_renderer 在 _ready 按 manifest.layers 生成对应数量的散布层。
#
# 此前默认是 null 而且没有任何场景 / 脚本给它赋值，所以 21 层清单（针叶、棕榈、
# 季风林、云雾林、红树、芦苇、仙人掌、苔原地衣、海草……）从未被实例化，全图植被
# 实际上只由 grass/shrub/tree 三层表达，专属生物群系自然长不出对味的植被。
@export_storage var decoration_manifest: Resource = preload("res://data/visual/world_decoration_manifest.tres"):
	set(value):
		decoration_manifest = value
		RendererDetailLayers._after_decoration_manifest(self)
# ─── Visual Pass 2：TOD 消费端开关 ─────────────────────────────────────
# 这三个开关由 main.gd 的同名 @export 推进，到达 shader 内同名 uniform。
# rain_density_boost_enabled：粒子数量提升（renderer 仅转发到 WeatherLayer）
# cloud_tod_tint_enabled：云层 TOD 染色
@export_group("Pass 2")
@export var rain_density_boost_enabled: bool = true

# ═══════════════════════════════════════════════════════════════════════════
# 【水面参数】全部水面参数的唯一来源（main.gd 不再保留副本；以前两处都有、后写的覆盖先写的，
# 在这里改了没效果）。每个参数都带内联 setter：运行中在检视器里拖动滑条即时刷新画面。
# 参数名对应着色器 uniform（shaders/include/uniforms.gdshaderinc），悬停可看中文说明。
var water_effect_enabled: bool = true:
	set(v):
		water_effect_enabled = RendererShaderWater._assign_water_param(self, &"water_effect_enabled", v)
## 【洋流可视化】关闭后浪向不再跟随洋流，洋流染色也消失。
var ocean_current_enabled: bool = true:
	set(v):
		ocean_current_enabled = RendererShaderWater._assign_water_param(self, &"ocean_current_enabled", v)
