// land_pipeline.gdshaderinc
// ─────────────────────────────────────────────────────────────────────────
// 职责（What）
//   陆地渲染管线。按 Stylized 半 PBR SurfaceParams 组织：
//     base surface → modifier (4 stage) → color overlay → material overlay → BRDF
//
// 调用方（Who）
//   - world_map.gdshader::fragment 在 !is_water 分支调用 render_land_pipeline
//
// 依赖（Why）
//   uniforms / common_noise / height / biome_color / vegetation / weather_front /
//   snow_cover / biome_detail / hillshade_tod / surface_params / shore_common /
//   brdf / material_constants
//
// 性能（Cost）
//   集中陆地侧 basecolor / 海岸邻域 / 雪盖 / cover / TOD 的全部计算。
//   shore 邻域采样已抽到 shore_common（一次 8-fetch / 4-fetch）；BRDF 走单点
//   evaluate_brdf 调度，按 USE_PBR_BRDF 编译期分支。
// ─────────────────────────────────────────────────────────────────────────

// ═══════════════════════════════════════════════════════════════════════
// LAND 0：变色层输入容器（取代旧 13 参函数签名）
// ═══════════════════════════════════════════════════════════════════════
struct LandModInputs {
	int biome;
	int veg;
	float elev;
	float moist;
	float lat_signed;
	float current_temp;
	vec2 wind_v;
	float dyn_snow;
	float dyn_valid;
	float dyn_vitality;
	vec4 pixel_noise;
	vec2 wp;
	float volcano_w;
};

// ─── LAND 1.0：Slope-aware Texture Mapping（陡坡岩石暴露 / 层理 / 法线与粗糙度增强）─
// 不移动像素世界坐标，利用烘焙宏观法线（macro_normal）与沟谷（crease）在陡坡上
// 混入岩石材质（复用 terrain_material_tex layer 2，零新增 sampler）并强化岩层明暗与
// 法线凹凸；平缓地形（slope_rock_w <= 0.001）或低画质完全跳过纹理采样。
void apply_slope_aware_texture_mapping(
		inout vec3 col,
		inout vec2 mat_normal_xy,
		inout float roughness,
		inout float mixed_micro_strength,
		inout vec3 shading_normal,
		int biome,
		float elev,
		float dry_rock,
		vec2 wp,
		vec3 macro_normal,
		float crease) {
	if (!slope_mapping_enabled || slope_rock_strength <= 0.001) {
		return;
	}
	float slope_mag = clamp(length(macro_normal.xy), 0.0, 1.0);
	float slope_end = max(slope_rock_end, slope_rock_start + 0.01);
	float slope_rock_w = smoothstep(slope_rock_start, slope_end, slope_mag);
	if (slope_rock_w <= 0.001) {
		return;
	}
	// 取材于连续高程，拉远到每层不足数像素或崖面过陡时去掉细层，避免等高线闪烁。
	// 只在真正露岩的像素执行 fwidth，平地和缓坡不承担岩层开销。
	float bedding = (elev - sea_level) / (4.0 * TERRAIN_STRATA_THICKNESS);
	float bed_visibility = 1.0 - smoothstep(0.10, 0.36, fwidth(bedding));

	float biome_rock_gain = 1.0;
	if (biome == B_GLACIER || biome == B_SNOW) {
		biome_rock_gain = 0.55;
	} else if (biome == B_DESERT || biome == B_COLD_DESERT || biome == B_SALT_FLAT) {
		biome_rock_gain = 0.70;
	}
	float rock_blend = clamp(slope_rock_w * biome_rock_gain * slope_rock_strength, 0.0, 1.0);
	bool already_rock_layer = (terrain_material_layer(biome) == 2);
	float stone_grain = 0.0;

#if !defined(PK_MOBILE_HIGH_SLIM)
	if (terrain_materials_active()) {
		vec2 rock_uv = terrain_periodic_world_uv(wp, terrain_material_world_size);
		// 沿高程做轻微层理偏移，保持 cylindrical wrap_period_x 周期连续性
		rock_uv += vec2(0.0, elev * slope_strata_uv_shift);
		vec4 rock_mat = texture(terrain_material_tex, vec3(rock_uv, 2.0));
		stone_grain = rock_mat.r - 0.5;
		if (!already_rock_layer) {
			vec3 rock_detail = terrain_material_albedo_detail(rock_mat);
			vec3 rock_base = biome_hue_modulate(hypsometric_tint(elev, false), B_MOUNTAIN);
			col = mix(col, rock_base * rock_detail, rock_blend);
			roughness = mix(roughness, terrain_material_roughness(0.86, rock_mat), rock_blend);
			mixed_micro_strength = mix(mixed_micro_strength, 0.72, rock_blend);
		}
		vec2 rock_normal_xy = terrain_material_normal_detail(rock_mat);
		mat_normal_xy = mix(
				mat_normal_xy,
				rock_normal_xy,
				already_rock_layer ? clamp(slope_rock_w * slope_rock_strength, 0.0, 1.0) : rock_blend);
		// 陡坡微法线增益，增强正交俯视下岩面的斜向受光对比
		mat_normal_xy *= 1.0 + slope_rock_w * slope_rock_strength * slope_rock_normal_boost;
	} else if (!already_rock_layer) {
#else
	if (!already_rock_layer) {
#endif
		// 低画质/无材质贴图回退：零额外采样，纯 ALU 混合陡坡岩色与粗糙度
		vec3 rock_fallback = biome_hue_modulate(hypsometric_tint(elev, false), B_MOUNTAIN);
		col = mix(col, rock_fallback, rock_blend * 0.82);
		roughness = mix(roughness, 0.86, rock_blend);
		mixed_micro_strength = mix(mixed_micro_strength, 0.72, rock_blend);
	}

	// 层面随山体缓倾，沟槽切断层理。隆起的岩唇较浅，下面是短而陡的背光面。
	// 横向只使用已周期化的岩石纹理，东西向接缝两侧的相位一致。
	float hollow = smoothstep(0.035, 0.68, crease);
	float wall = smoothstep(0.15, 0.60, slope_mag);
	float face = rock_blend * dry_rock;
	float phase = fract(bedding + wp.y * 0.0035 + stone_grain * 0.18 - crease * 0.18);
	float lip = smoothstep(0.07, 0.27, phase) * (1.0 - smoothstep(0.36, 0.56, phase));
	float riser = smoothstep(0.48, 0.61, phase) * (1.0 - smoothstep(0.67, 0.93, phase));
	float ledges = face * wall * bed_visibility * clamp(slope_strata_contrast, 0.0, 1.0)
			* (1.0 - 0.72 * hollow);
	// 地形起伏由宏观法线参与日照；材质分类仍用原烘焙法线，不能让岩层反过来放大自己的覆盖面。
	float facet = 1.0 + ledges * (riser * 0.94 - lip * 0.57);
	shading_normal = normalize(vec3(shading_normal.xy * facet, shading_normal.z));
	float talus = dry_rock * (1.0 - wall) * smoothstep(0.0, 0.44, rock_blend);
	vec3 mineral = vec3(1.0) + vec3(0.28, 0.24, 0.18) * lip - vec3(0.12, 0.105, 0.075) * riser;
	col *= mix(vec3(1.0), mineral, ledges) * (1.0 + ledges * stone_grain * 0.16);
	// 岩唇受风化较平滑，陡坎断面更粗糙；低角度光照下会读成真正转折的岩面。
	roughness = clamp(roughness + ledges * (riser * 0.11 - lip * 0.09), 0.62, 0.98);
	col = mix(col, col * vec3(1.04, 1.0, 0.95) + vec3(0.035, 0.027, 0.016), talus);
	// 凹槽已在共享光照与局部 AO 中遮蔽。限制材质压暗，并给凸脊保留漫反射。
	float gully = clamp(slope_gully_ao_strength, 0.0, 1.0) * hollow;
	col *= 1.0 + face * (0.13 * (1.0 - hollow) - 0.22 * gully);
}

// ═══════════════════════════════════════════════════════════════════════
// LAND 1：Base Surface（basecolor / normal / roughness / AO / metallic）
// ═══════════════════════════════════════════════════════════════════════
SurfaceParams compute_land_base_surface(
		int biome,
		int geo_biome,
		int landform,
		float volcano_w,
		float elev,
		vec2 wp,
		vec2 uv,
		vec4 scals,
		vec2 shore_frac,
		vec2 river_profile,
		float bank_noise,
		TerrainStaticMaterial static_mat,
		out float river_glint,
		out float mixed_micro_strength) {
	river_glint = 0.0;
	vec3 col = static_mat.color;
	mixed_micro_strength = static_mat.micro_strength;
	vec2 mat_normal_xy = static_mat.material_normal_xy;
	float roughness = static_mat.roughness;

	// 提前采样烘焙几何法线与沟谷（macro_normal），供 Slope-aware Texture Mapping 使用，
	// 再叠加河流/运河/等高线（保证水系与边界线覆盖在岩壁之上）。
	vec3 material_normal;
	vec4 erosion = terrain_baked_normal(uv, visual_quality, scals.a, material_normal);
	vec3 macro_normal = erosion.xyz;
	float dry_rock = smoothstep(0.012, 0.070, elev - sea_level)
			* (1.0 - smoothstep(0.10, 0.45, max(scals.g, scals.b)));
	apply_slope_aware_texture_mapping(
			col, mat_normal_xy, roughness, mixed_micro_strength, macro_normal,
			biome, elev, dry_rock, wp, material_normal, erosion.w);

	// [river-render-restore 2026-06-19] 河流 SDF 视觉层重新接回：flow 来自 scals.g
	//（height*.B：Legacy=height_tex，Tiled=visual_height_tiles）。
	float flow = scals.g;
	float shore_water_w = smoothstep(0.06, 0.56, shore_frac.x);
	float shore_lake_ratio = clamp(shore_frac.y / max(shore_frac.x, 1e-4), 0.0, 1.0);
	float river_t_raw = smoothstep(river_threshold_low, river_threshold_high, flow);
	float river_t = river_t_raw;
	float outline_t = smoothstep(river_threshold_low * 0.78, river_threshold_low, flow)
			* (1.0 - smoothstep(river_threshold_high, min(river_threshold_high + 0.22, 1.0), flow));
	// [river-hierarchy 2026-07-31] 河心浓度决定深浅：窄支流河心 peak 较低 → 偏浅青；
	// 宽干流河心长时间停在 1.0 → 偏深蓝。阈值带收紧后 depth 更跟 stamp 半径挂钩。
	float river_depth_w = smoothstep(0.35, 1.0, river_t_raw);
	vec3 river_surface = mix(river_color * vec3(1.10, 1.08, 1.02), color_mid_ocean, 0.18);
	vec3 river_deep = mix(river_color * vec3(0.66, 0.80, 0.98), color_deep_ocean, 0.30);
	vec3 river_body = mix(river_surface, river_deep, river_depth_w * 0.60);
	vec3 river_edge_col = mix(river_outline_color, river_color * vec3(0.82, 0.95, 1.05), 0.32);
	if (flow > river_threshold_low * 0.48 && river_strength > 0.001) {
		// 与烘焙端共用极坐标契约。相位用圆上的向量表示，插值跨过 2π 也连续。
		// 普通海岸和旧图的 A<=B，离圆心至少 89 个字节单位，自动退回中性岸带。
		vec2 phase_xy = river_profile * 255.0 - vec2(64.0, 191.0);
		float radius = length(phase_xy);
		float valid = smoothstep(5.0, 12.0, radius) * (1.0 - smoothstep(50.0, 55.0, radius));
		float close_view = smoothstep(9.0, 36.0, pk_hex_px());
		float bend = clamp((radius - 31.0) / 19.0, -1.0, 1.0);
		float inner_bend = smoothstep(0.08, 0.88, bend) * valid;
		float outer_bend = smoothstep(0.14, 0.94, -bend) * valid;
		float grain = (bank_noise - 0.5) * close_view;
		float bank = smoothstep(river_threshold_low * 0.48, max(river_threshold_low, 0.001),
				flow) * (1.0 - river_t_raw) * (0.92 + grain * 0.16)
				* (1.0 - shore_water_w * 0.85);
		// 湿岸先压暗本地土色，内弯砂砾向河心渐没，外弯冲刷处露出深槽。
		vec3 damp = col * vec3(0.70, 0.79, 0.76);
		vec3 sand = mix(color_beach, vec3(0.69, 0.56, 0.36), 0.47) * (0.95 + grain * 0.20);
		float bar = inner_bend * (0.35 + 0.53 * close_view) * (1.0 - shore_water_w * 0.80);
		float exposed = bar * (1.0 - 0.82 * smoothstep(0.45, 1.0, river_t_raw + grain * 0.22));
		col = mix(col, mix(damp, sand, bar), bank * river_strength);
		col = mix(col, sand, exposed * river_t_raw * river_strength);
		outline_t *= 1.0 - 0.92 * bar;
		river_t *= 1.0 - exposed;
		river_body = mix(river_body, mix(sand, river_surface, 0.58), bar * 0.78);
		river_body = mix(river_body, river_deep * 0.86, outer_bend * 0.84);
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
		if (river_flow_enabled && river_flow_speed > 0.001 && visual_quality >= 1
				&& close_view > 0.0 && valid * river_t > 0.001) {
			// 双尺度二维噪声打破 1D 弧长相位的等距条纹：保留顺流推进感，
			// 让波纹在沿河与横跨河道方向上呈现错落断续的自然碎波。
			vec4 n_macro = textureLod(noise_tex, terrain_periodic_world_uv(wp, 240.0), 0.0);
			vec4 n_micro = textureLod(noise_tex, terrain_periodic_world_uv(wp + vec2(41.0, -67.0), 84.0), 0.0);
			float warp_a = (n_macro.g - 0.5) * 3.4 + (n_micro.g - 0.5) * 2.2 + grain * 1.1;
			float warp_b = (n_macro.b - 0.5) * 4.2 - (n_micro.b - 0.5) * 2.6 + bend * 0.9;
			float flow_t = world_time * river_flow_speed;
			float channel_drag = (1.0 - river_t) * 1.15;
			float travel_a = flow_t * 0.86 + warp_a + bend * 0.45 - channel_drag;
			float travel_b = flow_t * 1.29 + warp_b - channel_drag * 1.35;
			vec2 wave = phase_xy / max(radius, 1.0);
			float c1 = dot(wave, vec2(cos(travel_a), sin(travel_a)));
			float c2 = 2.0 * c1 * c1 - 1.0;
			float cb = dot(wave, vec2(cos(travel_b), sin(travel_b)));
			float c3 = cb * (4.0 * cb * cb - 3.0);
			float freq_w = clamp(sqrt(clamp(river_flow_freq, 0.0, 1.0)), 0.0, 1.0);
			float wave_mix = mix(c1 * 0.55 + c2 * 0.45, c2 * 0.58 + c3 * 0.42, freq_w);
			float patch_mask = smoothstep(0.24, 0.78, n_macro.g * 0.55 + n_micro.r * 0.45);
			float break_mask = smoothstep(0.28, 0.82, n_micro.g * 0.62 + n_macro.a * 0.38);
			float glint = smoothstep(0.18, 0.94, wave_mix * 0.72 + (n_micro.b - 0.5) * 0.65 + grain * 0.25);
			float mouth_fade = 1.0 - shore_water_w * 0.78;
			river_glint = glint * patch_mask * (0.28 + 0.72 * break_mask)
					* valid * river_t * river_strength * close_view * mouth_fade;
		}
#endif
	}
	// 入海/入湖口：淡出河岸描边并让河水颜色提前向近岸浅水色过渡，消除跨岸线色差硬切。
	outline_t *= 1.0 - shore_water_w * 0.92;
	vec3 mouth_water_col = mix(color_coast_water, lake_water_color, shore_lake_ratio);
	river_body = mix(river_body, mouth_water_col, shore_water_w * 0.62);
	col = mix(col, river_edge_col, outline_t * 0.50 * river_strength);
	col = mix(col, river_body, river_t * river_strength);

	// Engineered canal: height.A carries its SDF, while B remains the natural
	// river channel. The narrow mineral bank separates canals visually without
	// a new sampler or a daily texture rebake.
	float canal_raw = clamp(scals.b, 0.0, 1.0);
	float canal_t = smoothstep(0.16, 0.52, canal_raw);
	float canal_bank = smoothstep(0.04, 0.18, canal_raw)
			* (1.0 - smoothstep(0.30, 0.52, canal_raw));
	vec3 canal_bank_col = mix(river_outline_color, vec3(0.40, 0.35, 0.28), 0.58);
	vec3 canal_water_col = mix(river_surface, river_color, 0.45);
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	if (canal_t > 0.001 && visual_quality >= 1) {
		float engineered_flow = 0.96 + 0.04 * sin(dot(wp, vec2(0.52, -0.31))
				- world_time * 0.38);
		canal_t *= engineered_flow;
	}
#endif
	col = mix(col, canal_bank_col, canal_bank * 0.72);
	col = mix(col, canal_water_col, canal_t * 0.92);

	// LAND 1.4：等高线 basecolor（仅 contour_enabled）
	if (contour_enabled) {
		float contour_phase = fract(elev / max(contour_step, 0.001));
		float dist = abs(contour_phase - 0.5);
		float contour_t = smoothstep(0.50, 0.42, dist);
		col = mix(col, contour_color, contour_t * contour_strength);
	}
	// LAND 1.5：Normal / roughness / AO / metallic
	// macro_normal = 烘焙几何法线（粗法线 + 近景细节 + 分地形 relief），不再有运行期
	// 高度差分分支；材质贴图法线只进 BRDF 的 normal。
	vec3 normal = macro_normal;
	if (terrain_materials_active()) {
		normal = normalize(vec3(
				macro_normal.xy + mat_normal_xy,
				max(macro_normal.z, 0.12)));
	}
	// [terrain-gi 2026-07-31] 地形级环境遮蔽已由 horizon 派生的 sky visibility 接管
	//（brdf.gi_ambient_occlusion）。这条法线 z 启发式与遮挡几何无关，继续保留会与真 AO
	// 双重压暗，因此只在 GI 未绑定（旧 renderer / LUT 未推送）时作为回退。
	// s.ao 此后的语义收窄为"材质自身的局部遮蔽"，由下方 cover/river 分支按需微调。
	float ao = gi_lut_bound
		? DEFAULT_AO_LAND
		: mix(0.92, DEFAULT_AO_LAND, clamp(macro_normal.z, 0.0, 1.0));
	// 沟谷底部的局部遮蔽：horizon 烘焙分辨率远粗于侵蚀细节，看不到这一层凹陷。
	// 火山口中心已受环形山脊遮挡，限制侵蚀折痕二次压暗以免坑底塌成死黑。
	ao *= 1.0 - TERRAIN_EROSION_CREASE_AO * erosion.w * (1.0 - volcano_w * 0.65);
	float metallic = DEFAULT_METALLIC_LAND;

	// LAND 1.5b：[河流独立法线 2026-08-03] 河心法线必须从水平水面构造，不能把 terrain normal
	// 当作基底，否则河流只是带水色/高光的地表。river_normal_w 在河岸窄带平滑接回地形；进入
	// 河心后完全采用独立水面法线。river_strength 只作为河流总开关，不再让默认 0.85 永久残留
	// 15% 地形法线。桌面保留较缓的水波，移动端退化为水平水面，不增加任何采样。
	if (river_t > 0.001) {
		float river_w = clamp(river_t * river_strength, 0.0, 1.0);
		float river_enabled_w = smoothstep(0.001, 0.20, river_strength);
		float river_normal_w = smoothstep(
				RIVER_NORMAL_BLEND_START, RIVER_NORMAL_BLEND_END, river_t)
				* river_enabled_w;
		// [baked-surface 2026-11-01] Web 陆地程序（PK_WEB_LAND_ONLY）不 include
		// water.gdshaderinc，河道水波法线退化为水平面，不新增采样。
#if defined(PK_MOBILE_ANY) || defined(PK_WEB_LAND_ONLY) || defined(PK_MOBILE_HIGH_SLIM)
		vec3 river_surface_normal = vec3(0.0, 0.0, 1.0);
#else
		vec3 river_surface_normal = vec3(0.0, 0.0, 1.0);
		if (visual_quality >= 1 && water_waves_enabled) {
			vec3 river_wn = sample_water_normal(wp, world_time, 0.40, 1.15, 1, true);
			river_surface_normal = normalize(mix(
					vec3(0.0, 0.0, 1.0), river_wn, RIVER_NORMAL_WAVE_WEIGHT));
		}
#endif
		normal = normalize(mix(normal, river_surface_normal, river_normal_w));
		macro_normal = normalize(mix(macro_normal, vec3(0.0, 0.0, 1.0), river_normal_w));
		roughness = mix(roughness, 0.16, river_w);
		metallic = mix(metallic, DEFAULT_METALLIC_WATER, river_w);
		ao = mix(ao, 0.98, river_w * 0.5);
	}

	// LAND 1.6：[landform 轴可视化] 给 terrain 表达不了的地貌（火山/高原/峡谷/裂谷/高峰）
	// 叠加专属着色。火山已改为生成期高度场环形山 + 连续玄武岩色板表现，不再发光（lf_vis.a 恒 0）；
	// emission 通道保留作为未来地貌发光的通用接口。
	float slope_mag = clamp(length(material_normal.xy), 0.0, 1.0);
	vec4 lf_vis = landform_visual(landform, wp, col, slope_mag, flow, scals.r, volcano_w);
	col = lf_vis.rgb;
	if (volcano_w > 0.001) {
		roughness = mix(roughness, 0.94, smoothstep(0.10, 0.70, volcano_w) * 0.85);
	}
	SurfaceParams sp = make_surface_params(col, normal, roughness, metallic, ao);
	sp.macro_normal = normalize(macro_normal);
	sp.material_normal = material_normal;
	sp.emission = vec3(1.30, 0.42, 0.10) * lf_vis.a;
	return sp;
}

// ═══════════════════════════════════════════════════════════════════════
// LAND 2：变色层（material modifiers）
// ───────────────────────────────────────────────────────────────────────
//   气候物候与静态植被轴先建立底色；温度、湿度、生态和活力随后进入同一个
//   归一化环境调色器，避免多个乘性色层把中间色域压灰。海拔与坡度仍独立
//   塑形，积雪和 cover 在 LAND 3 最后覆盖。
// ═══════════════════════════════════════════════════════════════════════

// ─── LAND 2.1：温度/湿度/活力驱动的植被物候色 ──────────────────────────
SurfaceParams apply_climate_vegetation_tint(SurfaceParams surface, LandModInputs i) {
	int biome = i.biome;
	if (!(biome == B_FOREST || biome == B_GRASSLAND || biome == B_HILL || biome == B_PLAIN
			|| biome == B_TAIGA || biome == B_SAVANNA || biome == B_STEPPE)) {
		return surface;
	}
	vec3 col = surface.base_color;

	// 低活力植被不应像健康植被一样保持完整气候物候色。
	float vitality_w = mix(1.0, i.dyn_vitality, i.dyn_valid);
	float vitality_amp = mix(0.35, 1.25, smoothstep(0.12, 0.92, vitality_w));
	float amp_jitter   = mix(0.75, 1.18, i.pixel_noise.g);
	// 内联在调用方，避免运行时只热重载 land_pipeline、却继续命中旧 vegetation
	// include 缓存时出现“找不到 vegetation_climate_tint_lut”的混合版本编译失败。
	int v = clamp(i.veg, 0, V_COUNT - 1);
	float climate_jitter = (i.pixel_noise.r * 0.70 + i.pixel_noise.a * 0.30 - 0.5) * 0.10;
	float climate_temp = clamp(i.current_temp + climate_jitter, 0.0, 1.0);
	float climate_moist = clamp(i.moist + climate_jitter * 0.55, 0.0, 1.0);
	// 陆地湿度多数落在 0.65–0.95。旧曲线在 0.68 就饱和，日常漂移看不出深浅。
	float climate_wet = smoothstep(0.42, 0.98, climate_moist);
	float climate_dry = 1.0 - smoothstep(0.20, 0.52, climate_moist);
	float growth_warmth = smoothstep(0.30, 0.56, climate_temp)
			* (1.0 - smoothstep(0.82, 0.97, climate_temp));
	float cool_transition = smoothstep(0.16, 0.34, climate_temp)
			* (1.0 - smoothstep(0.38, 0.58, climate_temp));
	float cold_decline = 1.0 - smoothstep(0.16, 0.38, climate_temp);
	float low_vitality = 1.0 - smoothstep(0.30, 0.72, vitality_w);
	float sprout_w = growth_warmth * climate_wet
			* (1.0 - smoothstep(0.62, 0.82, climate_temp));
	float lush_w = growth_warmth * mix(0.35, 1.0, climate_wet)
			* (1.0 - climate_dry * 0.82);
	float gold_w = max(cool_transition * mix(0.55, 1.0, climate_wet),
			climate_dry * mix(0.42, 0.78,
					1.0 - smoothstep(0.52, 0.80, climate_temp)));
	float dormant_w = clamp(max(cold_decline, climate_dry * 0.92)
			+ low_vitality * 0.82, 0.0, 1.0);
	vec4 climate_weights = pow(
			max(vec4(sprout_w, lush_w, gold_w, dormant_w), vec4(0.001)),
			vec4(1.35));
	climate_weights /= max(dot(climate_weights, vec4(1.0)), 0.001);
	vec3 veg_tint = vegetation_season_lut[v * 4].rgb * climate_weights.x
			+ vegetation_season_lut[v * 4 + 1].rgb * climate_weights.y
			+ vegetation_season_lut[v * 4 + 2].rgb * climate_weights.z
			+ vegetation_season_lut[v * 4 + 3].rgb * climate_weights.w;
	veg_tint += vegetation_anomaly_shift[v].rgb * climate_anomaly;
	veg_tint = max(veg_tint, vec3(0.0));
	// LAND 2.4 已统一负责活力 / stress 的明度衰减；物候 LUT 在此只改变色相，
	// 避免同一气候信号连续乘暗后形成随 tick 移动的深色软斑。
	float tint_luma = dot(veg_tint, vec3(0.299, 0.587, 0.114));
	veg_tint = clamp(veg_tint / max(tint_luma, 0.001), vec3(0.72), vec3(1.35));

	float strength = clamp(vegetation_season_strength * vitality_amp * amp_jitter, 0.0, 1.0);
	if (biome == B_SAVANNA || biome == B_STEPPE) {
		// 草原 / 稀树草原：振幅减半（干湿季对比远不如温带森林明显）
		strength *= 0.5;
	}
	col = mix(col, col * veg_tint, strength);
	surface.base_color = col;
	return surface;
}

// ─── LAND 2.2：海拔 / 坡度 / 风塑形；纯 ALU，无额外纹理采样 ────────────
SurfaceParams apply_relief_tint(SurfaceParams surface, LandModInputs i) {
	float land_h = clamp((i.elev - sea_level) / max(1.0 - sea_level, 0.001), 0.0, 1.0);
	float slope_mag = clamp(length(surface.material_normal.xy), 0.0, 1.0);
	float foothill_w = smoothstep(0.10, 0.38, land_h);
	float highland_w = smoothstep(0.34, 0.78, land_h);
	float alpine_w = smoothstep(0.66, 0.96, land_h);
	float ridge_w = smoothstep(0.10, 0.48, slope_mag);
	float basin_w = 1.0 - ridge_w;

	// [需求3 2026-06-25] 海拔不只改色相，也顺着坡度把山肩 / 山脊 / 谷地分出来，避免整片
	// 高地像一块硬贴上去。本轮把幅度整体提高（让连续高程起伏在地图上"读得出"，山脚丘陵
	// 不再像平原；山体周围有渐变的明暗过渡而非硬边界）。
	float volcano_keep = 1.0 - smoothstep(0.15, 0.70, i.volcano_w) * 0.75;
	surface.base_color *= mix(vec3(1.0), vec3(1.05, 1.01, 0.93), foothill_w * 0.14);
	surface.base_color *= mix(vec3(1.0), vec3(0.92, 0.96, 1.03), highland_w * (0.14 + ridge_w * 0.18) * volcano_keep);
	surface.base_color *= mix(vec3(1.0), vec3(1.08, 1.04, 0.99), alpine_w * basin_w * 0.13);
	surface.base_color *= mix(vec3(1.0), vec3(0.84, 0.88, 0.94), alpine_w * ridge_w * 0.26 * volcano_keep);
	// 广域起伏：低/中海拔也按坡度做轻微明暗，让平原—丘陵—山脚的地形呼吸感连续过渡。
	float relief_shade = (ridge_w - basin_w) * smoothstep(0.04, 0.50, land_h) * 0.10;
	surface.base_color *= clamp(1.0 - relief_shade, 0.85, 1.12);

	float wind_mag = clamp(length(i.wind_v), 0.0, 1.4);
	float wind_dry = wind_mag * (1.0 - smoothstep(0.36, 0.84, i.moist));
	surface.base_color *= mix(vec3(1.0), vec3(1.10, 0.98, 0.86), wind_dry * 0.10);
	return surface;
}

// ─── LAND 2.3：植被轴 tint ──────────────────────────────────────────────
SurfaceParams apply_vegetation_axis_tint(SurfaceParams surface, LandModInputs i) {
	if (vegetation_axis_strength <= 0.001
			|| i.veg == V_NONE
			|| !biome_accepts_vegetation_tint(i.biome)) {
		return surface;
	}
	vec3 v_tint = vegetation_tint(i.veg);
	surface.base_color = mix(surface.base_color, surface.base_color * v_tint, vegetation_axis_strength);
	return surface;
}

// ─── LAND 2.4：统一环境调色 ────────────────────────────────────────────
// 温度、湿度、生态与活力先求权重，再一次性混合色相。干热、湿润和衰退
// 因而可以拉开战略辨识度，同时不会因连续乘色丢失饱和度与明度。
SurfaceParams apply_environment_color_grade(SurfaceParams surface, LandModInputs i) {
	if (i.dyn_valid <= 0.5) {
		return surface;
	}

	float temp_cold_n = 1.0 - smoothstep(0.32, 0.58, i.current_temp);
	float snow_cold_n = smoothstep(0.04, 0.42, i.dyn_snow * i.dyn_valid) * 0.88;
	float cold_n = max(temp_cold_n, snow_cold_n);
	float cold_w = cold_n * temperature_visual_strength;
	float hot_n = smoothstep(0.55, 0.78, i.current_temp);
	float hot_w = hot_n * temperature_visual_strength;
	float dry_n = 1.0 - smoothstep(0.22, 0.52, i.moist);
	float dry_w = dry_n * moisture_visual_strength;
	float wet_n = smoothstep(0.55, 0.98, i.moist);
	float wet_w = wet_n * moisture_visual_strength;

	float healthy_w = 0.0;
	float decline_w = 0.0;
	float dieback_w = 0.0;
	float foliage_w = 0.0;
	float stress_w = 0.0;
	if (i.veg != V_NONE) {
		float vitality = clamp(i.dyn_vitality, 0.0, 1.0);
		healthy_w = smoothstep(0.60, 0.90, vitality) * vitality_visual_strength;
		decline_w = (1.0 - smoothstep(0.35, 0.70, vitality)) * vitality_visual_strength;
		dieback_w = (1.0 - smoothstep(0.10, 0.35, vitality)) * vitality_visual_strength;
	}
	// eco_lut 已从主地形移除：叶量/胁迫/物候调制原先与 dyn_vitality 高度重叠，
	// 现统一走 vitality 权重（mobile 路径早已如此）。
	// 活力表示生态状态良好，不等于地表必然翠绿。健康绿必须同时获得水分支持；
	// 荒漠、盐碱地、寒漠和旱生植被始终保留沙黄/赭褐的生态身份。
	bool arid_identity = i.biome == B_DESERT || i.biome == B_SALT_FLAT
			|| i.biome == B_COLD_DESERT || i.veg == V_DESERT_SCRUB
			|| i.veg == V_XERIC_DESERT || i.veg == V_POLAR_DESERT;
	float green_water_support = smoothstep(0.30, 0.62, i.moist)
			* (arid_identity ? 0.0 : 1.0);
	wet_w *= green_water_support;
	healthy_w *= green_water_support;
	foliage_w *= mix(0.04, 1.0, green_water_support);
	// 冻原与林线不能被湿润、高活力和高叶量重新推回鲜绿。温度约 0.2 时
	// 这些绿色权重几乎退出，只留下地形纹理与后续雪盖。
	float cold_green_retention = mix(1.0, 0.08, cold_n);
	wet_w *= mix(1.0, 0.12, cold_n);
	healthy_w *= cold_green_retention;
	foliage_w *= cold_green_retention;

	dry_w *= mix(0.84, 1.16, i.pixel_noise.r);
	wet_w *= mix(0.86, 1.14, i.pixel_noise.b);
	healthy_w *= mix(0.88, 1.12, i.pixel_noise.g);
	decline_w += stress_w * 0.82;
	dieback_w += stress_w * decline_w * 0.24;

	vec3 weighted_tint =
			vec3(0.96, 1.00, 1.04) * cold_w
			+ vec3(1.10, 0.92, 0.78) * hot_w
			+ vec3(1.12, 1.04, 0.74) * dry_w
			+ vec3(0.86, 1.02, 0.88) * wet_w
			+ vec3(0.87, 1.03, 0.82) * (healthy_w + foliage_w)
			+ vec3(1.10, 0.90, 0.68) * decline_w
			+ vec3(0.56, 0.50, 0.42) * dieback_w;
	float total_w = cold_w + hot_w + dry_w + wet_w + healthy_w + foliage_w
			+ decline_w + dieback_w;
	if (total_w <= 0.001) {
		return surface;
	}

	weighted_tint /= total_w;
	float dominant_w = max(max(max(cold_w, hot_w), max(dry_w, wet_w)),
			max(max(healthy_w + foliage_w, decline_w), dieback_w));
	// 热旱同时拉满时保留更多地形底色，避免高温、干旱和衰退叠成整片橙红。
	float hot_dry_n = hot_n * dry_n;
	float coverage_cap = mix(0.85, 0.66, hot_dry_n);
	float coverage = min(clamp(dominant_w * 0.64, 0.0, 0.85), coverage_cap);
	vec3 graded = surface.base_color * mix(vec3(1.0), weighted_tint, coverage);

	// 色相强、明度稳：常温区展开色度，严寒区则转为灰蓝白。
	float value_shift = dry_w * 0.03 + hot_w * 0.01 + wet_w * 0.005
			+ (healthy_w + foliage_w) * 0.005 - cold_w * 0.03
			- decline_w * 0.04 - dieback_w * 0.12;
	value_shift = clamp(value_shift / max(total_w, 0.001), -0.12, 0.12) * coverage;
	float luma = dot(graded, vec3(0.299, 0.587, 0.114));
	float saturation_gain = 1.0 + 0.06 * coverage;
	float warm_chroma_control = clamp(hot_n * 0.85 + dry_n * 0.20, 0.0, 1.0);
	saturation_gain = mix(saturation_gain, 0.98, warm_chroma_control * 0.78);
	saturation_gain = mix(saturation_gain, 0.30, cold_n * 0.96);
	// 高活力和高湿度可以保持绿色语义，但禁止绿色通道获得额外的荧光式展开。
	// 该限制只收敛绿色主导色，不影响金黄、赭褐、岩灰和雪色。
	float green_axis = max(graded.g - max(graded.r, graded.b), 0.0);
	float green_chroma_w = smoothstep(0.08, 0.28, green_axis)
			* clamp((wet_w + healthy_w + foliage_w) / max(total_w, 0.001), 0.0, 1.0);
	saturation_gain = mix(saturation_gain, min(saturation_gain, 0.90),
			green_chroma_w * 0.92);
	graded = mix(vec3(luma), graded, saturation_gain);
	graded *= 1.0 + value_shift;
	// 乘性色无法从高饱和草地中真正移除绿色，因此极冷区再做一次受控的
	// 绝对中性色混合。目标仍由当前明度派生，山脊、坡面和地形类型不会被抹平。
	float frost_neutral_w = smoothstep(0.62, 0.96, cold_n)
			* mix(0.58, 0.70, snow_cold_n)
			* (1.0 - smoothstep(0.20, 0.75, i.volcano_w) * 0.85);
	float cold_luma = dot(graded, vec3(0.299, 0.587, 0.114));
	vec3 cold_neutral = mix(
			vec3(cold_luma) * vec3(0.96, 1.0, 1.04),
			vec3(0.70, 0.76, 0.80), 0.48);
	graded = mix(graded, cold_neutral, frost_neutral_w);
	surface.base_color = clamp(graded, vec3(0.0), vec3(1.0));
	surface.roughness = mix(surface.roughness, 0.92,
			clamp(dieback_w / max(total_w, 0.001), 0.0, 1.0) * 0.55);
	return surface;
}

// ─── LAND 2：调度器 ────────────────────────────────────────────────────
SurfaceParams apply_land_material_modifiers(SurfaceParams surface, LandModInputs i) {
	surface = apply_climate_vegetation_tint(surface, i);
	surface = apply_vegetation_axis_tint(surface, i);
	surface = apply_environment_color_grade(surface, i);
	surface = apply_relief_tint(surface, i);
	return surface;
}

// ═══════════════════════════════════════════════════════════════════════
// LAND 3：覆盖层 —— 拆为 color overlay 与 material overlay 两个语义清晰的函数
// ───────────────────────────────────────────────────────────────────────
//   3.1  apply_land_color_overlays    仅修改 base_color：海岸 halo / 雪盖色 / cover 色
//   3.2  apply_land_material_overlays 仅修改 N/R/AO/metallic：雪 / 冰川 / 永冻土 / 洪水
// ═══════════════════════════════════════════════════════════════════════

// ─── LAND 3.0：积雪权重估算（color/material overlay 共享） ─────────────
float estimate_land_snow_material_weight(
		int biome,
		float current_temp,
		float elev,
		float moisture,
		float dyn_snow,
		float dyn_valid) {
	float snow_w = dyn_snow * dyn_valid;
	if (biome == B_SNOW) {
		snow_w = max(snow_w, (1.0 - smoothstep(0.28, 0.58, current_temp)) * 0.70);
	}
	if (biome == B_GLACIER) {
		snow_w = max(snow_w, 0.80);
	}
	float wet_snow = mix(0.55, 1.0, smoothstep(0.18, 0.72, moisture));
	snow_w = max(snow_w, (1.0 - smoothstep(0.26, 0.52, current_temp)) * 0.50 * wet_snow);
	float land_h = (elev - sea_level) / max(1.0 - sea_level, 0.001);
	float altitude_w = smoothstep(0.22, 0.90, land_h);
	float alpine_temp_w = 1.0 - smoothstep(0.28, 0.72, current_temp);
	snow_w = max(snow_w, altitude_w * alpine_temp_w * 0.92);
	return clamp(snow_w * dynamic_snow_strength, 0.0, 1.0);
}

// ─── LAND 3.1：颜色覆盖层（base_color 修改） ────────────────────────────
SurfaceParams apply_land_color_overlays(
		SurfaceParams surface,
		int biome,
		int veg,
		vec3 cover_w,
		float volcano_w,
		float elev,
		float moist,
		vec2 wp,
		vec2 uv,
		vec4 scals,
		float current_temp,
		float dyn_snow,
		float dyn_valid,
		vec4 pixel_noise,
		vec2 shore_frac) {
	vec3 col = surface.base_color;

	// LAND 3.1.a：海岸 / 湖岸 / 河口柔和过渡（shore_common 共享）
	// 60 FPS 优化：mobile 全档位跳过 shore neighborhood 邻域 sample
#if defined(PK_MOBILE_ANY) || defined(PK_MOBILE_HIGH_SLIM)
	// 无 halo
#else
	ShoreSamples shore_samp = sample_shore_neighborhood(uv, shore_frac);
	ShoreHaloResult shore_halo_r = compute_shore_halo(shore_samp, elev, scals.g, 0);
	float river_channel_w = smoothstep(river_threshold_low * 0.82, river_threshold_high, scals.g)
			* clamp(river_strength, 0.0, 1.0);
	col = mix(col, shore_halo_r.halo_color, shore_halo_r.halo_weight * (1.0 - river_channel_w * 0.45));
	// [coast-smooth 2026-06-26] 海岸过渡带（陆侧）：在贴水的一圈把陆色混向"水色与陆色的中间色"，柔化
	// 六边形硬边。粗细 = shore_w(贴水接触度,已 smoothstep)×coast_smooth_width；内陆/远岸 shore_w=0 不染。
	// 颜色 = mix(color_coast_water, color_lowland, coast_shore_land_bias) → 水色+陆色混合(非灰褐)。
	// [shore-feather 2026-12-01] 岸边陆地湿润过渡带：按近水接触度自然浸湿压暗并微降粗糙度，
	// 保留草地/沙滩/岩石/雪地各自原本纹理，避免死板纯色覆盖。河口水流部分豁免陆地压暗与陆色混合。
	if (water_shore_wet_strength > 0.001) {
		float wet_band = smoothstep(0.08, 0.78, shore_halo_r.shore_w)
				* (1.0 - clamp(dyn_snow * 0.65, 0.0, 0.65))
				* (1.0 - river_channel_w * 0.90);
		col *= mix(1.0, 0.78, wet_band * water_shore_wet_strength);
		surface.roughness = mix(surface.roughness, 0.28, wet_band * water_shore_wet_strength * 0.55);
	}
	if (coast_smooth_strength > 0.001) {
		float band = smoothstep(0.0, 1.0, clamp(shore_halo_r.shore_w * coast_smooth_width, 0.0, 1.0))
				* (1.0 - river_channel_w * 0.88);
		vec3 shore_mix = mix(color_coast_water, color_lowland, coast_shore_land_bias);
		col = mix(col, shore_mix, band * coast_smooth_strength);
	}
#endif

	// LAND 3.1.b：统一雪盖色（季节性雪线 / 真实积雪 / BLIZZARD 新雪）
	// 火山核心与陡壁地热融雪：按平滑 volcano_w 退让积雪，避免玄武岩与半透雪混合变脏灰。
	float volcano_melt = smoothstep(0.18, 0.80, volcano_w);
	float snow_for_land = dyn_snow * (1.0 - volcano_melt * 0.88);
	col = apply_snow_cover(
		col, biome, veg, current_temp, elev, false, moist, wp, uv,
		snow_for_land, dyn_valid, scals.g, pixel_noise);

	// LAND 3.1.c：覆盖物轴（FLOODING / PERMAFROST / GLACIER）
	// SNOW / SEA_ICE 已由雪盖 / 海面主路径处理，cover_overlay 内部返回 0 跳过。
	// [cover-blend-continuous 2026-12-18] 改用三格同域连续权重 cover_w（flood/permafrost/glacier），
	// 消除洪泛等覆盖物在六边形格界上的离散硬边。
	if (cover_axis_strength > 0.001) {
		vec4 ov_flood = cover_overlay(CV_FLOODING);
		vec4 ov_perm  = cover_overlay(CV_PERMAFROST);
		vec4 ov_glac  = cover_overlay(CV_GLACIER);
		float a_flood = ov_flood.a * cover_w.x;
		float a_perm  = ov_perm.a  * cover_w.y;
		float a_glac  = ov_glac.a  * cover_w.z;
		float a_sum   = a_flood + a_perm + a_glac;
		if (a_sum > 0.001) {
			vec3 base_ov_rgb = (ov_flood.rgb * a_flood + ov_perm.rgb * a_perm + ov_glac.rgb * a_glac) / a_sum;
#if defined(PK_MOBILE_ANY) || defined(PK_MOBILE_HIGH_SLIM)
			float cov_amp = 1.0;
			vec3  cov_rgb = base_ov_rgb;
#else
			float cov_low = fbm(wp * 0.055 + vec2(-13.0, 41.0), 2);
			float cov_hi  = fbm(wp * 0.26  + vec2(73.0, -19.0), 1);
			float cov_amp = mix(0.55, 1.20, cov_low);
			vec3  cov_rgb = base_ov_rgb * mix(0.94, 1.06, cov_hi);
#endif
			float cov_a   = clamp(a_sum * cov_amp, 0.0, 1.0);
			col = mix(col, cov_rgb, cov_a * cover_axis_strength);
		}
	}
	surface.base_color = col;
	return surface;
}

// ─── LAND 3.2：材质覆盖层（N/R/AO/metallic 修改） ──────────────────────
SurfaceParams apply_land_material_overlays(
		SurfaceParams surface,
		int biome,
		vec3 cover_w,
		float volcano_w,
		float current_temp,
		float elev,
		float moist,
		float dyn_snow,
		float dyn_valid,
		float river_flow) {
	float volcano_melt = smoothstep(0.18, 0.80, volcano_w);
	float snow_w = estimate_land_snow_material_weight(
			biome, current_temp, elev, moist, dyn_snow * (1.0 - volcano_melt * 0.88), dyn_valid);
	snow_w *= (1.0 - volcano_melt * 0.88);
	float river_mask = smoothstep(river_threshold_low * 0.84, river_threshold_high, river_flow);
	float river_freeze_w = river_mask * clamp(max(snow_w, (1.0 - smoothstep(0.24, 0.46, current_temp)) * dyn_valid * 0.55), 0.0, 1.0);
	if (snow_w > 0.001) {
		// [岩石去高光 2026-06-25] 岩石型山地（MOUNTAIN/HILL/BADLANDS）即便覆雪也应保留岩面
		// 粗糙与起伏：法线压平减半（0.35→0.18），雪面粗糙目标从 0.52 抬到 0.74，避免覆雪山脊
		// 在低角度太阳下变成湿滑反光面。平坦地表的雪仍走原来的较光滑值。
		// [海冰反射 2026-06-25] 冰川 biome 是结晶冰，覆雪权重不应把它磨成哑光雪：单独走 0.14 冰目标。
		bool rocky = (biome == B_MOUNTAIN || biome == B_HILL || biome == B_BADLANDS);
		bool icy = (biome == B_GLACIER);
		float snow_normal_flatten = rocky ? 0.18 : 0.35;
		float snow_material_w = snow_w * (1.0 - river_freeze_w * 0.82);
		surface.normal    = normalize(mix(surface.normal, vec3(0.0, 0.0, 1.0), snow_material_w * snow_normal_flatten));
		surface.macro_normal = normalize(mix(surface.macro_normal, vec3(0.0, 0.0, 1.0), snow_material_w * snow_normal_flatten));
		float snow_rough_target = rocky ? 0.74 : (icy ? 0.14 : 0.34);
		surface.roughness = mix(surface.roughness, snow_rough_target, snow_material_w);
		surface.ao        = mix(surface.ao, 0.96, snow_material_w);
		// 岩石覆雪不给金属感；冰川覆雪保留冰的微金属菲涅尔；平坦雪面给微镜面。
		float snow_metal_target = rocky ? 0.0 : (icy ? DEFAULT_METALLIC_ICE : DEFAULT_METALLIC_SNOW);
		surface.metallic  = mix(surface.metallic, snow_metal_target, snow_material_w);
	}
	if (river_freeze_w > 0.001) {
		surface.normal = normalize(mix(surface.normal, vec3(0.0, 0.0, 1.0), river_freeze_w * 0.55));
		surface.macro_normal = normalize(mix(surface.macro_normal, vec3(0.0, 0.0, 1.0), river_freeze_w * 0.55));
		surface.roughness = mix(surface.roughness, 0.18, river_freeze_w);
		surface.metallic = mix(surface.metallic, DEFAULT_METALLIC_ICE, river_freeze_w * 0.65);
		surface.ao = mix(surface.ao, 0.99, river_freeze_w * 0.55);
	}
	if (cover_w.z > 0.001) {
		// [海冰反射 2026-06-25] 冰川覆盖压到更低粗糙（0.26→0.14）+ 抬金属感，体现冰面镜面/菲涅尔反射。
		float gw = cover_w.z;
		surface.roughness = mix(surface.roughness, min(surface.roughness, 0.14), gw);
		surface.ao        = mix(surface.ao, min(surface.ao, 0.98), gw);
		surface.metallic  = mix(surface.metallic, max(surface.metallic, DEFAULT_METALLIC_ICE * cover_axis_strength), gw);
	}
	if (cover_w.x > 0.001) {
		surface.roughness = mix(surface.roughness, 0.18, cover_axis_strength * cover_w.x);
	}
	if (cover_w.y > 0.001) {
		surface.roughness = mix(surface.roughness, 0.48, cover_axis_strength * 0.5 * cover_w.y);
	}
	return surface;
}

// ═══════════════════════════════════════════════════════════════════════
// LAND 4：BRDF Shading —— 走 brdf.gdshaderinc 的统一 evaluate_brdf
// ═══════════════════════════════════════════════════════════════════════
vec3 shade_land_surface(SurfaceParams surface, vec2 uv, float lat_signed, float river_glint, float volcano_w) {
	// [cylindrical-earth-daylight] 传 uv+lat_signed 进光照上下文 → 逐像素经纬度日照。
	LightingContext lc = make_lighting_context(AMBIENT_FLOOR_LAND, uv, lat_signed);
	vec2 cloud_visibility = cloud_shadow_land_visibility(uv, lc.local_day);
	lc.direct_shadow *= cloud_visibility.x;
	lc.cloud_ambient = cloud_visibility.y;
	if (cloud_shadow_debug_mode > 0) {
		float debug_value = cloud_shadow_debug_value(uv, lc.local_day);
		return vec3(clamp(debug_value, 0.0, 1.0));
	}
	// 5 = 白模光照：底色换成中性灰、其余光照全保留，只看地形明暗本身。
	if (gi_debug_view == 5) {
		surface.base_color = vec3(0.55);
	}
	if (gi_debug_view == 6) {
		surface.base_color = vec3(0.55);
		surface.roughness = max(surface.roughness, 0.8);
	}
	if (terrain_horizon_debug_view == 1) {
		return vec3(clamp((1.0 - lc.direct_shadow) * lc.local_day, 0.0, 1.0));
	}
	if (terrain_horizon_debug_view == 2) {
		return vec3(lc.direct_shadow);
	}
	// [terrain-gi 2026-07-31] GI 调试视图：1=天空可见度 2=bent normal 3=遮挡源 cell id
	// 4=仅弹射项。3 号视图把 cell id 散列成伪彩，用于肉眼确认烘焙层的遮挡源命中是否合理。
	if (gi_debug_view == 1) {
		return vec3(gi_ambient_occlusion(lc, normalize(surface.normal)));
	}
	if (gi_debug_view == 2) {
		return lc.bent_normal * 0.5 + vec3(0.5);
	}
#ifdef VT_USE_GI_OCCLUDER
	if (gi_debug_view == 3) {
		vec4 occ_texel = visual_sample_gi_occluder(uv);
		float cid0 = occ_texel.r * 255.0 + occ_texel.g * 255.0 * 256.0;
		if (occ_texel.g * 255.0 >= 254.5 && occ_texel.r * 255.0 >= 254.5) {
			return vec3(0.0);
		}
		return fract(vec3(cid0 * 0.0173, cid0 * 0.0411, cid0 * 0.0929));
	}
#endif
	if (gi_debug_view == 4) {
		return lc.bounce;
	}
	// 7 = 最终法线晕渲（含材质贴图法线）；8 = 只看地形几何法线（高度场 + 分地形细节）。
	//   固定西北光源、无 GI / 阴影 / 底色，专门用来检查细节法线的形态与强度。
	if (gi_debug_view == 7 || gi_debug_view == 8) {
		vec3 Nd = normalize(gi_debug_view == 7 ? surface.normal : surface.macro_normal);
		float shade = clamp(0.5 + 1.6 * (dot(Nd, vec3(-0.5, -0.5, 0.70710678)) - 0.70710678), 0.0, 1.0);
		return vec3(pow(shade, 2.2));
	}
#ifdef PK_PROBE_NO_BRDF
	vec3 lit = surface.base_color * (0.55 + 0.45 * lc.local_day);   // [probe] BRDF
#else
	vec3 lit = evaluate_brdf(surface, lc, SPEC_MAX_LAND_LEGACY, SPEC_MIN_LAND_LEGACY);
#endif // PK_PROBE_NO_BRDF
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	// 河面反光在地表调色之后参与光照，随当地昼夜和云影衰减，保留后面的山影。
	lit += (min(lit * 0.95, vec3(0.060)) + vec3(0.016, 0.032, 0.042))
			* (river_glint * mix(0.56, 1.0, lc.local_day) * lc.cloud_ambient);
#endif

	// [tod 地形方向性 2026-06-25 / 加强 2026-06-25b] 在 BRDF 之上叠一层 terrain-only 的方向性
	// 明暗，让"太阳南北移动"在地形起伏上清晰可读。仅陆地调用，不污染水面反射；夜侧按昼夜系数淡出。
	//
	// 明暗量 = soft(dot(N.xy, Ln) × slope_gain)：坡度 × 朝向余弦，缓坡近线性、陡坡趋饱和。
	//   不能把 N.xy 归一化成纯坡向——那样 3° 缓坡与陡崖同为满幅，平原被切成黑白色块，
	//   坡向一转就硬翻转。也不能直接用原始量级（缓坡只有 ~2% 差），slope_gain 负责放大。
#ifndef PK_PROBE_NO_TOD_RELIEF
	if (tod_terrain_relief_strength > 0.001) {
		vec3 N = normalize(surface.macro_normal);
		vec2 Nh = N.xy;
		vec2 Lh = lc.L.xy;
		float Lh_len = length(Lh);
		if (Lh_len > 1e-3) {
			vec2 Ln = Lh / Lh_len;
			float facing = dot(Nh, Ln) * tod_terrain_relief_slope_gain;
			float aspect = facing / (1.0 + abs(facing)); // (-1, 1)，缓坡近线性，陡坡趋饱和
			float day_w = lc.local_day;                 // 昼夜开启时夜侧淡出；关闭时永昼=1
			// 永昼没有晨昏线作为运动参照，因此适度加强坡向明暗，让全局光方位旋转可被玩家识别。
			// 只放大已有 terrain relief，不新增光照通路；上限避免山地出现过曝/死黑翻转。
			float eternal_relief_gain = day_night_enabled ? 1.0 : 1.45;
			float relief_strength = min(tod_terrain_relief_strength * eternal_relief_gain, 0.55);
			// 永昼使用不对称坡向塑形：迎光面保留强响应，背光面限制在约 70% 以上，
			// 避免低角度平行光与环境 AO / horizon shadow 叠乘成死黑。
			float back_strength = day_night_enabled
				? relief_strength
				: min(tod_terrain_relief_strength * 0.85, 0.30);
			float signed_strength = (aspect >= 0.0) ? relief_strength : back_strength;
			float relief = aspect * signed_strength * day_w;
			float relief_floor = day_night_enabled ? 0.58 : 0.70;
			lit *= clamp(1.0 + relief, relief_floor, 1.50);
		}
	}
#endif // PK_PROBE_NO_TOD_RELIEF
	// [terrain-horizon 2026-07-03] BRDF 内只遮蔽 direct lighting，物理上正确但在当前强环境光/
	// 方向性 relief 叠层下肉眼偏弱；这里给陆地追加一层温和的 cartographic cast-shadow，仍按
	// lc.direct_shadow 与 local_day 门控，不影响水面和 emission，保证“投影”可读。
	float cast_shadow = clamp((1.0 - lc.direct_shadow) * lc.local_day, 0.0, 1.0);
#ifndef PK_PROBE_NO_CAST_SHADOW
	if (cast_shadow > 0.001) {
		float cast_floor = day_night_enabled
			? terrain_horizon_cast_floor
			: max(terrain_horizon_cast_floor, 0.56);
		// [terrain-gi 2026-07-31] 双重压暗防护。真 AO 接入后谷底已经被 sky visibility
		// 压暗一次，若这层制图学投影仍按原强度叠加，封闭地形会被压两遍变死黑。
		// 用 sky visibility 自适应地把 cast floor 向 1.0 抬：开阔地保持原有投影可读性，
		// 越封闭的地方投影的额外贡献越小。这样不需要改 terrain_horizon_cast_floor 的
		// 艺术默认值，也不会因为 gi_ao_strength 调档而需要重新配平。
		if (gi_lut_bound) {
			cast_floor = mix(1.0, cast_floor, mix(1.0, lc.sky_visibility, gi_ao_strength));
		}
		// 火山口中心已被环形山脊与 macro irradiance 遮蔽，适度抬高附加投影下限防止坑底死黑。
		cast_floor = mix(cast_floor, max(cast_floor, 0.84), smoothstep(0.15, 0.75, volcano_w));
		lit *= mix(1.0, cast_floor, cast_shadow);
	}
#endif // PK_PROBE_NO_CAST_SHADOW
	return lit;
}

// ═══════════════════════════════════════════════════════════════════════
// LAND 5：顶层调度
// ═══════════════════════════════════════════════════════════════════════
vec3 render_land_pipeline(
		int biome,
		int geo_biome,
		int veg,
		int cover,
		int landform,
		float elev,
		float moist,
		vec2 wp,
		vec2 uv,
		vec4 scals,
		float lat_signed,
		float current_temp,
		vec2 wind_v,
		float dyn_snow,
		float dyn_valid,
		float dyn_vitality,
		vec4 pixel_noise,
		vec2 shore_frac,
		vec2 river_profile,
		TerrainEdgeSample terrain_edge
// [cell-field 2026-11-18] 解析格界数据包（world_map SETUP 算一次后传入）。
// 关闭 PK_CELL_FIELD 时这几行被预处理剔除 ⇒ 函数原型与今日逐字相同。
#ifdef PK_CELL_FIELD
	, HexCellField field, vec4 fcls0, vec4 fcls1, vec4 fcls2
#endif
#ifdef PK_READ_LAND_BASE
	, vec2 land_base_uv
#endif
	) {
	// 15 显示叠加河流前的实时底色。普通路径共用同一个静态材质调用点，
	// 避免驱动为调试出口再次内联三格混合。读缓存时仍让 15 显示未量化的原色。
	TerrainStaticMaterial static_mat;
#ifdef PK_PROBE_NO_LAND_BASE
	if (terrain_surface_debug_view == 15) {
#elif defined(PK_READ_LAND_BASE)
	if (terrain_surface_debug_view != 15) {
		vec4 cached_color = texture(land_base_color, land_base_uv);
		vec4 cached_normal = texture(land_base_normal, land_base_uv);
		static_mat.color = cached_color.rgb * 2.0;
		static_mat.micro_strength = cached_color.a * 2.0;
		static_mat.material_normal_xy = cached_normal.xy * 2.0 - 1.0;
		static_mat.roughness = cached_normal.z;
		static_mat.edge_factor = 0.0;
		static_mat.secondary_biome = biome;
	} else {
#endif
#ifdef PK_CELL_FIELD
		static_mat = compute_terrain_static_material_field(
				field, fcls0, fcls1, fcls2, biome, elev, wp, uv);
#else
		static_mat = compute_terrain_static_material(biome, elev, wp, uv, terrain_edge);
#endif
#if defined(PK_PROBE_NO_LAND_BASE) || defined(PK_READ_LAND_BASE)
	}
#endif
	if (terrain_surface_debug_view == 15) {
		return static_mat.color;
	}
	float volcano_w = 0.0;
#ifdef PK_CELL_FIELD
	volcano_w = dot(
			vec3(
				(pk_cell_landform_of(fcls0) == LF_VOLCANO) ? 1.0 : 0.0,
				(pk_cell_landform_of(fcls1) == LF_VOLCANO) ? 1.0 : 0.0,
				(pk_cell_landform_of(fcls2) == LF_VOLCANO) ? 1.0 : 0.0),
			field.w_raw);
#else
	if (landform == LF_VOLCANO) {
		volcano_w = smoothstep(0.0, 0.28, clamp(scals.r, 0.0, 1.0));
	}
#endif

	float mixed_micro_strength = terrain_biome_micro_strength(biome);
	float river_glint = 0.0;
#ifdef PK_PROBE_NO_LAND_BASE
	// [probe] 整段 LAND 1（静态材质采样 + 河流/运河 + 法线/侵蚀 + landform 着色）
	mixed_micro_strength = 0.5;
	SurfaceParams surface = 		make_surface_params(vec3(0.34, 0.42, 0.26), vec3(0.0, 0.0, 1.0), 0.90, 0.0, 1.0);
#else
	SurfaceParams surface = compute_land_base_surface(
			biome, geo_biome, landform, volcano_w, elev, wp, uv, scals, shore_frac, river_profile,
			pixel_noise.g, static_mat, river_glint, mixed_micro_strength);
#endif // PK_PROBE_NO_LAND_BASE

	LandModInputs mi;
	mi.biome = biome;
	mi.veg = veg;
	mi.elev = elev;
	mi.moist = moist;
	mi.lat_signed = lat_signed;
	mi.current_temp = current_temp;
	mi.wind_v = wind_v;
	mi.dyn_snow = dyn_snow;
	mi.dyn_valid = dyn_valid;
	mi.dyn_vitality = dyn_vitality;
	mi.pixel_noise = pixel_noise;
	mi.wp = wp;
	mi.volcano_w = volcano_w;
	float micro_vitality = mix(1.0, dyn_vitality, dyn_valid);
	float micro_snow = mix(0.0, dyn_snow * (1.0 - smoothstep(0.18, 0.80, volcano_w) * 0.88), dyn_valid);
#ifndef PK_PROBE_NO_MICRO
	surface = apply_terrain_micro_surface(
			surface, biome, mixed_micro_strength, wp, moist, micro_vitality, micro_snow);
#endif // PK_PROBE_NO_MICRO
#ifndef PK_PROBE_NO_MODIF
	surface = apply_land_material_modifiers(surface, mi);
#endif // PK_PROBE_NO_MODIF
	vec3 cover_w = vec3(
		(cover == CV_FLOODING) ? 1.0 : 0.0,
		(cover == CV_PERMAFROST) ? 1.0 : 0.0,
		(cover == CV_GLACIER) ? 1.0 : 0.0);
#ifdef PK_CELL_FIELD
	{
		vec3 cover_land_mask = vec3(
			(!terrain_static_biome_is_water(pk_byte_of(fcls0.r))) ? 1.0 : 0.0,
			(!terrain_static_biome_is_water(pk_byte_of(fcls1.r))) ? 1.0 : 0.0,
			(!terrain_static_biome_is_water(pk_byte_of(fcls2.r))) ? 1.0 : 0.0);
		vec3 cover_cell_w = field.w_raw * cover_land_mask;
		float cover_wsum = cover_cell_w.x + cover_cell_w.y + cover_cell_w.z;
		if (cover_wsum > 1e-5) {
			cover_cell_w /= cover_wsum;
			int c0 = pk_byte_of(fcls0.b);
			int c1 = pk_byte_of(fcls1.b);
			int c2 = pk_byte_of(fcls2.b);
			vec3 raw_cover_w = vec3(
				dot(vec3((c0 == CV_FLOODING) ? 1.0 : 0.0, (c1 == CV_FLOODING) ? 1.0 : 0.0, (c2 == CV_FLOODING) ? 1.0 : 0.0), cover_cell_w),
				dot(vec3((c0 == CV_PERMAFROST) ? 1.0 : 0.0, (c1 == CV_PERMAFROST) ? 1.0 : 0.0, (c2 == CV_PERMAFROST) ? 1.0 : 0.0), cover_cell_w),
				dot(vec3((c0 == CV_GLACIER) ? 1.0 : 0.0, (c1 == CV_GLACIER) ? 1.0 : 0.0, (c2 == CV_GLACIER) ? 1.0 : 0.0), cover_cell_w));
			cover_w = smoothstep(vec3(0.08), vec3(0.92), raw_cover_w);
		}
	}
#endif
#ifndef PK_PROBE_NO_COLOR_OVL
	surface = apply_land_color_overlays(
		surface, biome, veg, cover_w, volcano_w, elev, moist, wp, uv, scals, current_temp,
		dyn_snow, dyn_valid, pixel_noise, shore_frac);
#endif // PK_PROBE_NO_COLOR_OVL
#ifndef PK_PROBE_NO_MAT_OVL
	surface = apply_land_material_overlays(
		surface, biome, cover_w, volcano_w, current_temp, elev, moist, dyn_snow, dyn_valid, scals.g);
#endif // PK_PROBE_NO_MAT_OVL

	float albedo_luma = dot(surface.base_color, vec3(0.299, 0.587, 0.114));
	surface.base_color = max(mix(vec3(albedo_luma), surface.base_color, land_albedo_saturation),
			vec3(0.0));

	// 12 = 光照前的地表底色。与 11（光照后、全局调整前）配合把陆地管线切成
	// 「底色 / 光照 / 全局调整」三段，一次导出定位到其中一段。
	if (terrain_surface_debug_view == 12) {
		return surface.base_color;
	}
#ifdef PK_PROBE_NO_SHADE
	return surface.base_color;   // [probe] 整段 BRDF/hillshade/投影
#else
	return shade_land_surface(surface, uv, lat_signed, river_glint * (1.0 - micro_snow), volcano_w);
#endif // PK_PROBE_NO_SHADE
}
