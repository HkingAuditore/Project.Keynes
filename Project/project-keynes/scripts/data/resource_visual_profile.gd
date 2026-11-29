class_name ResourceVisualProfile
extends Resource

@export var enabled := true
@export_range(0.0, 2.0) var density_scale := 1.0
@export var desktop_instance_caps := PackedInt32Array([6000, 12000, 20000])
@export var mobile_instance_caps := PackedInt32Array([1000, 2000, 4000])
@export var per_cell_caps := PackedInt32Array([2, 4, 6])
@export var resource_types_per_cell := PackedInt32Array([1, 2, 3])
@export var resident_chunks_desktop := 128
@export var resident_chunks_mobile := 48
@export_range(0.05, 1.0) var observation_budget_ms := 0.30
@export_range(0.05, 1.0) var build_budget_ms := 0.45
## Combined CPU allowance: observation, cover, geometry and the later upload call.
## Existing phase budgets remain upper bounds within this shared allowance.
@export_range(0.05, 1.0) var frame_budget_ms := 0.8
@export_storage var river_clear_threshold := 0.54
# 实景是美术点缀而非识别标志：小件主体（碎石/兽群/作物丛）直径，单位为格。
# 确切种类由资源透镜徽章承担。
@export_range(0.05, 1.0) var patch_diameter_hex := 0.40
# 植物/地力承担地表覆盖；矿物和动物只在较高门槛下作局部点缀。
@export_range(0.1, 1.5) var plant_diameter_hex := 0.78
@export_range(0.1, 1.5) var fertility_diameter_hex := 1.20
@export_range(1.0, 2.0) var plant_cluster_density := 1.30
@export_range(1, 4) var mineral_min_abundance_band := 3
@export_range(0.0, 1.0) var mineral_presence := 0.32
@export_range(0.0, 1.0) var animal_presence := 0.40
# 地面贴花（土壤/裸露矿斑/水下资源）直径；边缘为软噪声，视觉面积约为该值的 70%。
@export_range(0.1, 1.5) var decal_diameter_hex := 0.80
@export_storage var decal_opacity := 0.60
@export_storage var submerged_opacity := 0.50
# [decal-ground-fit 2026-11-18] 贴花贴合地表。俯视正交投影下坡面的面积压缩是
# 1/nz，沿坡向把贴花 UV 除以 nz 才有"铺在斜面上"的读感。0 = 退回屏幕平面贴纸。
@export_storage var decal_slope_fit := 1.0
# 贴花色温向脚下地表（hypsometric）靠拢的比例；只取相对色偏，不动明度。
@export_storage var decal_ground_tint := 0.45
# 水下：深水按 exp(-depth * falloff) 透光衰减；鱼群只在少数格子出现。
@export_range(0.0, 8.0) var water_depth_falloff := 2.6
@export_range(0.0, 1.0) var shoal_density := 0.30
# 小件主体的描边、接地阴影、投影强度。默认无描边无投影，避免“贴纸浮在地上”。
@export_storage var outline_strength := 0.0
@export_storage var contact_shadow := 0.45
@export_storage var cast_shadow := 0.0
# 明度压缩：把纯黑煤、纯白盐拉回地表明度区间，避免成为全图最高对比的元素。
@export_storage var luma_compress := 0.75
# 植株/晶体群落的外沿羽化与扰动；实体之间直接露出原地表，不再铺裸土底板。
@export_storage var area_feather := 0.55
@export_storage var area_edge_noise := 0.35
# 生成材质的高度层边缘融合。solid 用于盐矿/矿石露头，decal 用于土壤、
# 水下渗漏等贴地资源；0 保持原贴图剪影，1 完全按高度场羽化。
@export_storage var solid_edge_softness := 0.72
@export_storage var decal_edge_softness := 1.0
@export_storage var decal_edge_noise := 0.65
@export_storage var luma_range := Vector2(0.24, 0.64)
@export_range(0.0, 1.0) var cluster_spread := 0.55
@export_range(0.0, 1.0) var patch_noise_strength := 0.55
@export_storage var vitality_dead_threshold := 0.04
@export_storage var vitality_power := 0.65
@export_storage var climate_response := 0.7
@export_storage var snow_response := 0.85
@export_storage var wind_strength := 0.35
@export_storage var animal_motion := 0.55
# 屏幕半径像素阈值：小件主体低于 simple 只保留主资源，低于 fade 消失（贴花更大，留得更久）。
@export_storage var detailed_pixels := 9.0
@export_storage var simple_pixels := 4.0
@export_storage var fade_pixels := 1.5
# 压低饱和度以融入地图；资源透镜徽章的屏幕像素直径与淡入速度。
@export_storage var palette_saturation := 0.80
@export_storage var badge_px := 34.0
@export var lens_fade_seconds := 0.25
# 野生植物群落地被（ResourceGroundCover）：植物不再是单个小件，而是跨格连续的
# 世界空间位图群落。尺度单位为格（hex 半径）。
@export_group("Ground Cover · General")
@export var ground_cover_enabled := true
@export_storage var ground_cover_opacity := 1.0
# 世界空间贴图平铺周期：一张 512px 群落图覆盖的格数（越小植株越小）。
@export_storage var ground_cover_tile_hex := 1.6
# 群落边界的噪声扭曲幅度，避免六边形硬边。
@export_storage var ground_cover_edge_warp_hex := 0.35
# 群落内部成丛/空隙的噪声尺度与强度（0 = 均匀铺满）。
@export_subgroup("Plant distribution")
@export_storage var ground_cover_clump_scale_hex := 2.5
@export_storage var ground_cover_clump_strength := 0.45
# 每档质量的边缘采样数（1 = 无软边，3 = 桌面高档软边）。
@export var ground_cover_taps := PackedInt32Array([1, 1, 3])
# Continuous fade strength at cells whose cover community differs from a neighbour.
@export_storage var ground_cover_edge_blend_strength := 0.85
# 贴图 alpha 的边缘过渡范围，内部超过高阈值后保持不透明。
@export_storage var ground_cover_plant_alpha_low := 0.20
@export_storage var ground_cover_plant_alpha_high := 0.58
@export_storage var ground_cover_plant_clump_low := 0.25
@export_storage var ground_cover_plant_clump_high := 0.52
# 桌面高档：群落法线与冠层自阴影。
@export_subgroup("Plant silhouette and shading")
@export_storage var ground_cover_normal_strength := 0.8
@export_storage var ground_cover_shadow := 0.45
# 资源透镜开启时群落保留的不透明度（徽章承担识别）。
@export_storage var ground_cover_lens_dim := 0.35
# 远景（每格屏幕像素 < 8）时的不透明度倍率，远看只留色块分布。
@export_storage var ground_cover_far_opacity := 1.0
# 聚落核心对野生地被的清除程度。
@export_range(0.0, 1.0) var ground_cover_settlement_clear := 0.7
# [cover-ground-fit 2026-11-18] 地被贴合地表。地面色继承只用已绑定的 height 推
# hypsometric 色偏，不改明度，所以不会把深色群落洗灰。
@export_subgroup("Plant terrain blend")
@export_storage var ground_cover_ground_tint := 0.35
# 低频世界噪声把连片覆盖物拆成斑块，露出下方地表颜色与细节。
@export_storage var ground_cover_noise_strength := 0.78:
	set(value):
		if is_equal_approx(value, ground_cover_noise_strength):
			return
		ground_cover_noise_strength = value
		emit_changed()
@export_storage var ground_cover_noise_scale_hex := 2.8
@export_storage var ground_cover_noise_threshold := 0.60
@export_storage var ground_cover_noise_feather := 0.06
@export_storage var ground_cover_noise_power := 1.2
# 依据高度图一格邻域的起伏做覆盖物高度融合，坡折处更容易露出地表。
@export_storage var ground_cover_height_blend := 0.55
@export_storage var ground_cover_height_probe_hex := 0.42
@export_storage var ground_cover_height_relief_low := 0.003
@export_storage var ground_cover_height_relief_high := 0.028
@export_subgroup("Animal trace distribution")
@export_storage var ground_cover_trace_noise_strength := 0.82
@export_storage var ground_cover_trace_noise_scale_hex := 2.0
@export_storage var ground_cover_trace_noise_threshold := 0.60
@export_storage var ground_cover_trace_noise_feather := 0.05
@export_storage var ground_cover_trace_noise_power := 1.2
@export_storage var ground_cover_trace_height_blend := 0.80
@export_storage var ground_cover_trace_alpha_low := 0.20
@export_storage var ground_cover_trace_alpha_high := 0.62
@export_storage var ground_cover_trace_clump_low := 0.05
@export_storage var ground_cover_trace_clump_high := 0.40
@export_subgroup("Animal trace shading")
@export_storage var ground_cover_trace_light_gain := 1.0
# 地被颜色和照明可分别校准，痕迹只额外乘自己的地面光照增益。
@export_subgroup("Color and lighting")
@export_storage var ground_cover_saturation := 1.45
@export_storage var ground_cover_gain := 1.22
@export_storage var ground_cover_grade := Vector3(1.05, 1.0, 0.72)
@export_storage var ground_cover_light_gain := 1.32
@export_storage var ground_cover_light_neutralize := 0.55
@export_storage var ground_cover_sky_gain := 0.62
@export_storage var ground_cover_sun_gain := 1.0
# 坡面面积变形的增益（保留字段：world 空间 wrap 平铺下任意方向的各向异性变换
# 会在东西缝跳变，当前实现未启用，恒为 0）。
@export_storage var ground_cover_slope_fit := 0.0
# 地被 LUT 的 GPU 上传频率上限（仅在观测变化时上传）。
@export_range(0.5, 30.0) var ground_cover_upload_hz := 4.0
# 写实、小比例动物：每群只数，单只体长（格），低于此像素数淡出。
@export_storage var herd_size_min := 3
@export_storage var herd_size_max := 9
@export_storage var animal_length_hex := 0.11
@export_storage var animal_min_pixels := 3.0
# 兽群踩踏痕迹（牧场小径/野猪拱土/驼队蹄印）的不透明度。
@export_storage var animal_trace_opacity := 1.0
@export_subgroup("Runtime")
# Stable resource/signal IDs, never catalog indices. Supported keys: color,
# priority, size_scale. This table is presentation only.
@export var style_overrides: Dictionary = {}

func instance_cap(quality: int, mobile: bool) -> int:
	var caps := mobile_instance_caps if mobile else desktop_instance_caps
	return maxi(0, caps[clampi(quality, 0, caps.size() - 1)]) if not caps.is_empty() else 0

func cell_cap(quality: int) -> int:
	return maxi(1, per_cell_caps[clampi(quality, 0, per_cell_caps.size() - 1)])

func type_cap(quality: int) -> int:
	return clampi(resource_types_per_cell[clampi(quality, 0, resource_types_per_cell.size() - 1)], 1, 3)
