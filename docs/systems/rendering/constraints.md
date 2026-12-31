# 渲染与视觉系统 · 专项开发约束

> 所属域：[docs/systems/rendering/README.md](README.md) ｜ 总索引：[docs/architecture/feature-guides.md](../../architecture/feature-guides.md)
> 只在改到本域对应功能时阅读；跨模块通用规则见 [development-guide.md](../../architecture/development-guide.md)。

## 聚落与行政区道路

道路只影响显示。建筑情报用 `observed_era_index` 表示已知时代，缺失时代按 0 处理。
建筑可视快照的 `market_anchor_cells` 列沿用原名，内容为本区治所，未划区取本格。归属变化时没有建筑的格也要刷新。
仅沿已观测且同属一个中心的可通行陆地接入治所。起点和中心至少一方时代大于 0。
区内道路优先复用已有道路与桥梁，不创建贸易订单。相邻聚落道路与可见陆路贸易仍可跨区。
读档后从可见快照重建道路，不把道路写进模拟存档。

道路、城门、临街地块和陆路载具使用同一条最终折线。城镇先校验中心可建性，再沿路段切线排临街地块，并给实际弯道和桥头留出空间。相同地形下按区块比较有向道路链、等级和时代，复用已上传的网格。渲染视野取道路像素所在六边格，避免跨行和环绕边插值得到无关格号。桥面、建筑、植被重新上传时通知画布刷新裁剪范围。

路段增删和宽度变化由 `changed_road_cells` 标记两端，植被层扩展一圈并走原有分帧队列。明确指定的显示刷新用负代数，避免被生态演替的较新代数跳过。仅改变时代外观时可复用中心线。地形散布参数、河弯纹理通道见[地图生成与渲染数据交接](../cpp-dots-runtime/computation-pipelines.md)。

## 近景氛围

- 只在桌面和 Web-PC 最高档开启。建筑上传时从已有 16 浮点实例数据分层抽样，不回读 GPU；烟和货物沿用所属建筑的真实 odd-r 位置，不能用内部编号直接索引 `cell_table`。每块最多看 96 个建筑和 64 个地面实例；渔场码头船只还须同时检查源格和邻接水格，区块边界要保留单点和跨经线情形。水面活动从发布表读取水深和冰，所有实例按精确可见位裁剪，无表不画。只读表现，不写每日状态、存档、航线或资源。
- 屋顶只负责烟源，不在屋旁随机摆货。地面点取自 `encode_ground` 的街道、广场、院落、林场、菜园与码头；每块最多 16 个装饰点。`w` 整数部分为种类，小数为沿街方向的圈数；每格两个方向各最多一名行人，火塘、泥地和池塘留空。`PK_LIVING_CITY_QA=1` 给测试场景注入仅供表现的密集聚落快照，隐藏国界线，输出到 `res://tmp/living_city_qa/`，不表示模拟发展结果。
- 贴图遵守 `assets/vfx/trade/README.md` 的垂直正交俯视、向东、无侧墙和烘焙投影约定。`python tools/art/build_living_atlas.py` 从现有载具、烟尘生成图集。不要给地形或水面全屏路径加氛围计算。当前相机信号可能早于 SubViewport 同步，近景门槛使用视口宽与本帧世界可见宽的比值。
- 运行 `tests/rendering/{building_ambient_anchors,fish_school_motion,living_world}_test.gd`；后者需在 Forward+ 和 GL Compatibility 另跑有画面版本检查 GPU 像素。`living_world_map_qa.gd` 用固定种子新游戏测地图视口 A/B 及降档回收，图存 `res://tmp/living_qa/`。GL 桌面结果不能当作浏览器数据。
- 平移或建筑块更新时，鸟群间距只能依赖视野尺寸和平台预算，不跟随已上传的烟源数或两侧残格变化。完整 Web 导出用 `tools/serve_web.py` 启动后，安装 Playwright、设置 `PK_EDGE_PATH`，执行 `node tools/web/check_living_world.js http://127.0.0.1:8060/ProjectKeynes.html Build/living_web_qa/verified high`，再测 `medium`。脚本识别 Godot 4.6 生成的顶点程序，统计实际实例绘制而非预热编译次数；开局探索范围会锁住缩放，故远景测量使用 `fog=off`，另跑带雾像素测试。
- 浏览器测试若能取得 `EXT_disjoint_timer_query_webgl2` 则异步采样，按提交编号归属近、远景；无可用扩展、读数为零、样本不足或发生时钟中断时不报告 GPU 耗时。暂停只停止动画时间，迷雾、风向、共享光照就绪状态和后备光色仍须同步；未变值不重复提交。

## 海岸平移性能复测

改地图绘制后，用 [海岸平移标准场景](../../tools/perf/coast_pan/README.md) 优先在同一台电脑、同画质下复测。真机采样按具体问题安排。场景版本固定地图、逐帧路线与水面开关顺序；改变协议时保留旧基准的版本标识。

## 地图自然点缀

- `world_decoration_manifest.tres` 的散布、实例布局、气候和画质由既有植被层管理。主体轮廓取
  `crown_atlas.png` 的 alpha，所有外形和视距共用该图集，近景按画质采样匹配的法线图。
  风摆、物候、雪、光照和投影仍由渲染材质计算。
- 新贴图从 `assets/textures/resource_art/source/crown/` 经 `tools/resource_art/build.py`
  打包。修改图集顺序时同步 `vf_bitmap_cell()` 和导入层数。用
  `tests/world/vegetation_pixel_normal_render_test.gd` 实际渲染全部外形，
  另跑 `vegetation_form_scatter_test.gd`、`vegetation_family_layer_test.gd`
  和 `tests/rendering/veg_variant_parity_probe.gd`。

## 天气与光照 Shader

- Horizon 的 8 个方向角统一按 1.309 rad（约 75°）编码和解码。单图 GPU 开关只控制离屏烘焙，
  瓦片 compute 仍接收世界海平面、遮蔽偏差、世界高度比例和最大射程。
- 启用 WorldLightingField 时，原生和 Web 高档水陆共同读取其直射可见度。共享场和逐片元回退使用同一套主光方向，
  包括太阳仰角限制、全局太阳方向覆盖和夜侧月光。Web 中高档逐片元路径使用地表数组第 8、9 层的方向角，
  缺层时用无遮挡值。Web 低档关闭山体直射阴影。
- PTT 的 RGB 是带光源颜色的线性间接辐照度。每次地表代表色 LUT 发布把积雪和植被活力
  折算后的颜色更新到 PTT 粗网格。粗网格颜色变化时，照明场安排重算并复用静态传输索引。
  树冠和普通资源道具使用同一次锚点采样的 RGB 与 A。高档贴地分支使用地表位置的采样值。
- PTT 静态传输烘焙首选 `DCWorldExt.run_bake_ptt_gi_pass`。C++ 只返回 RGBA8 payload，
  GDScript 保留纹理创建、WorldData 发布和缺失扩展时的参考回退。`PttGiComputeBaker`
  提供 Forward+/Mobile 的显式 opt-in compute bake，Compatibility/WebGL2 继续使用 CPU 路径。
- 宏观漫反射迁移后，WorldLightingField 的 composite pass 将 PTT-GI、天空可见度、bent normal、
  共享地形粗法线和动态地形直射合成为 RGB 宏观入射光照。共享场与地形 BRDF 使用同一份
  `visual_terrain_normal` / `terrain_surface_tex` 粗法线。horizon 中间量只在共享场内部解析，
  消费者的细节法线只负责材质局部响应。资源地被、植被、资源物体、建筑和地形 BRDF 已接入该 RGB，
  `macro_irradiance_enabled` 默认开启。光图未绑定时，各材质沿用逐片元回退。
- 运行时从 Godot 的 Remote 场景树选择 `MapViewport/WorldRoot/HexRenderer`。在
  `Terrain GI` 下可调反弹、AO 强度和下限、bent normal、法线修正下限，以及天光、太阳和月光增益。
  `Terrain Horizon Shadow` 控制直射遮蔽强度和软边。共享场按现有的 12 Hz 上限刷新。
  AO 平滑只影响打包 Horizon 回退，预烘天空图沿用烘焙滤波。共享图是 RGBA8，过高的合成增益会裁切高亮。
- `Terrain GI` 的 `gi_bounce_strength` 控制 PTT-GI 总增益（0–8，默认 0.18），
  `ptt_bounce_saturation` 调节反弹色彩（0–3，默认 1），`ptt_second_bounce_gain` 只调二次反弹
  （0–4，默认 1，仅运行二次 gather 的档位生效）。合成前对反弹光调色，天光、太阳和月光使用各自增益。
  逐片元 Horizon 反弹的增益上限仍为 0.5。
- 天光、太阳、月光增益以及二次反弹增益、反弹饱和度的唯一材质入口是
  `world_lighting_composite_material.tres`，Material Studio 直接修改这五个参数。HexRenderer
  的同名属性只作为兼容转发，材质刷新时不会用旧 Profile 值覆盖它们。
- PC 高档在 Forward+/Mobile 桌面渲染器上执行两次 GI gather，第二次从第一阶段的辐亮度
  纹理取样并用源地表代表色反射后与第一阶段结果累加。桌面低、中档、Web、Compatibility
  和原生移动中高档使用一次 gather。第二次 gather 复用 PTT 粗网格与传输索引。
- 原生移动低档停用共享照明场和每日粗反照率上传。低档开图把静态 PTT 推迟到首次升中高档，
  已烘好的世界降档后保留传输索引，升档时从最新发布的代表色恢复粗网格。

- 每个水面像素共用一次太阳方向来算主光和水面高光。夜色仍按原来的太阳高度计算，
  保留调试高度缩放的口径。每个陆地或水面像素的直射光和环境光共用一次云影取样，
  仍使用各自的遮蔽强度。

- 天气雨雪幕的天气/视野 LUT 在实例内恒定，放在顶点读取后用 flat varying 传递；
  完全不可见的实例收成退化三角形，透明边缘不进入雨雪计算。雪花候选可按最大
  晕圈、投影短轴和完整摆动范围提前排除，但必须保留原来的位置、摆动、形状计算
  顺序。用 `tests/rendering/weather_curtain_culling_test.gd` 在真实图形环境逐像素
  对照未裁剪的 5×5 邻域；`-- --reference=<改前 shader 绝对路径>` 另对照完整改前效果。

- 降雪散点归 weather_cell_curtain.gdshader：全格位置随机与独立摆动必须配合
  邻格补画，不能把随机偏移再次乘小系数缩回格心。查找坐标的旋转不应旋转
  雪花投影形状；桌面与移动/Web 使用同一散点算法，保留天气 LUT、视野门控、
  三层视差。修改时检查五种宏变体的三层空间分布、连续帧和跨格完整性，
  以更大邻域逐像素对照验证查找范围；同步性能验证项目的 shader。

- 云影和天气云平流沿用局地风 LUT + 双相位有界位移，禁止直接用当前风乘总运行时间。
  LOW/MID/HIGH 必须编译期裁剪并在切档时重建材质、重绑 LUT；云影按档缩小 field，
  天气云低/中与移动/Web 使用轻量梯度噪声，高档光照复用屏幕导数，不重复求云密度。
  修改时运行 `tests/rendering/cloud_weather_quality_test.gd`；预算与 GPU 证据见
  [云 Shader 分档验证](../cpp-dots-runtime/cloud-weather-shader-quality-2026-11-09.md)。
  云影场在天气发布边界上传风 LUT，经 `wind_lut_changed` 共享给天气云；天气 LUT 使用
  固定显示过渡时长，风场使用独立的 `wind_lerp`。云影和天气云的风向不再参与云形侧向
  扭曲，只通过有界平流位移影响云团移动；谷雾噪声也使用独立风场过渡，避免一次提交
  同时重建云形、雾形和大气密度。机制与验证见
  [云影的世界空间连续性](../cpp-dots-runtime/vision-fog-and-borders.md#云影的世界空间连续性)。
- 天气 LUT 与谷雾 payload 允许相邻 presentation 调用到达。缺少新谷雾 payload 时，发布器
  保留上一份有效 fog endpoint 并只更新其显示时间戳，不得调用 `invalidate()` 让 fog layer
  在等待窗口整层关闭；新 generation 到达后再原子替换当前端点。
- 云影参数的单一编辑入口为 `cloud_shadow_field_material.tres`（云形、覆盖与运动，配套的
  `cloud_shadow_field.gdshader` 仅保留纯作者参数声明，不含 7 格邻域循环或运行期采样器；
  实际平流由 C++ `NativeCloudShadowField` 输出紧凑 R8 `ImageTexture`）
  和 `cloud_shadow_composite_material.tres`（遮挡强度及光照比例）。运行材质重建时从这两份资源按 uniform 名同步，
  渲染器不再接受另一组同名调参字段。两条光照路径共用合成资源中的强度值；档位只选择渲染路径和场分辨率。
- 云影参数面板按 Shader 声明的类型与范围编辑。环绕平铺次数限定整数，调参后同步到原生场并重置平流历史；
  Reset 恢复打开材质时的资源值，Save 后更新基准值。环境光和水面比例只影响直射光路径，整屏合成路径只使用强度。
- 地形、水面、树冠材质中重复的云影消费者字段隐藏于参数面板。它们由上述两份资源集中同步，
  纹理、绑定状态、天气 LUT、时间和环绕参数由运行时拥有。
- 云影场材质参数变化即时标脏并刷新场。天气 LUT 延迟发布后会发出 `weather_source_changed`，重新绑定地形、
  水面和植被；实际 Shader 变体未编译 `PK_CLOUD_SHADOW_DIRECT` 时退回合成 pass。
- 森林树冠的 `contact_ao_strength` 由 `forest_canopy_material.tres` 持有。树冠层只在日照、
  积雪和共享光照输入真正变化时重推动态 uniform，静态材质参数归 Material Studio。
- 普通植被散点的 `ground_ao_strength`、`ground_ao_radius`、`floor_shadow_strength` 和
  `contact_ao_strength` 由 `vegetation_ao_material.tres` 持有，植被 Profile 不再覆盖这些材质值。
  该资源使用 `vegetation_ao_authoring.gdshader` 作为面板参数声明，运行时仍由
  `vegetation_impostor` 批次 Shader 消费同名 uniform。PC 中档和高档都执行普通植被的
  贴地 AO 与软影；中档保留 `elem_px < 3.0` 的近景阈值，高档继续用 `0.75` 在远视距保留
  AO，移动中档仍由 `PK_MOBILE_ANY` 在编译期裁掉这条路径。
- 森林冠层投影阴影也读取同一份 `dyn_lut.a` 活力值，按 `smoothstep(0.12, 0.72, vitality)`
  衰减投影密度，枯树不会继续按静态满覆盖量投下完整黑影。
- 天气云的全局显示参数归 `CloudMaterialProfile` Resource，默认资源为
  `data/visual/cloud_material_default.tres`，由 `HexRenderer.cloud_material_profile`
  转发给运行时创建的 WeatherLayer，在 Inspector 直接编辑。它提供云层不透明度、天气形态扭曲频率/幅度、日夜染色开关和
  日照曝光倍率。材质重建时会重新推送这些参数，运行时 `WeatherProfile` 仍负责各天气的
  颜色、降水粒子和地面云影差异；不把模拟云量或天气强度写入该资源。

- 永昼视觉日照统一使用 `earth_daylight.gdshaderinc::compute_eternal_visual_sun_dir`，高度以当地当日正午为基线，日内时角在 ±70° 浮动并保留 10° 下限；默认一个游戏年完成两个 Shader 日，按实际游戏日历进度映射。水面 specials 和各实例层不能另算全局光向。修改时运行 `tests/ui/dynamic_eternal_day_direction_test.gd`（`-- --render-noon` 验证实际 shader）及地被光照测试，GM 覆盖仍优先。
  Shader 日/游戏年的比例在 HexRenderer 的 `shader_days_per_game_year` 调整，默认2，允许0和小数；renderer 经窄 Callable 配置 WorldClock，默认相位按累计年进度映射，跨年不重置小数比例。
  永昼最大时角和最低高度在 HexRenderer 的“永昼太阳”分组通过 `eternal_max_hour_angle_deg` / `eternal_min_elevation_deg` 调整（默认 70°/10°）；setter 统一换算弧度并推送各材质，初始化/重建时重放，不随日相位重复推送。

- 谷雾随后台天气提交发布逐格 RGBA 原始物理量（相对湿度、局部谷底高度、凹陷度/水域标记 `-1`、
  地表风速）、`has_land` 摘要与地形版本，地形邻域参考在开局和冷重建时计算。
  渲染层用天气的插值端点配对格点风和雾，跳代时将前后端点对齐到最新帧；并在不增加采样器或
  渲染目标的前提下，按相同地面高度与凹陷度/湿度数据在谷雾下方叠加内陆大气纵深层，最终在
  同一绘制内把内陆大气与谷雾合成到主云和卷云下方。视野打开时，`cell_table` aux 的 B 通道
  存逐格实际可见性，各插值格按该通道过滤。
  桌面可用 `project_keynes/rendering/weather/valley_fog_enabled` 或 `WeatherLayer.valley_fog_enabled`
  切换旧低雾与谷雾。低、中和 Web 变体编译掉谷雾，移动设备需显式启用待验证的高档变体。
  编辑器运行游戏后，在 Remote 场景树选择 WeatherLayer，展开 Valley Fog 即可实时调整
  `Range & Thresholds`（湿度起止/曲线、风速静风/吹散/下限、凹陷权重、保底潜势、平地/谷地厚度、
  海拔带、海陆边缘羽化起止）、`Shading & Motion`（消光、透明度、雾顶偏移、噪声、风动、侧光与 6 项诊断视图）以及
  `Inland Atmosphere`（内陆大气透明度、强度、高度起止/衰减、盆地增益、湿度调制、日照散射、
  远景保留与色调）。动态活跃门控随参数调整即时生效，参数随当前节点保留并在画质重建材质后重放。

## 电脑和手机画质设置

- 主菜单与暂停菜单共用 `GraphicsQualityOptions`。预设位于
  `graphics_quality_settings.gd`，单项修改从当前预设复制显示值并切到自定义。
  `GameSettings` 保存预设及自定义选项到 `user://settings.cfg`，用同一份解析结果
  应用帧率上限。地图贴图烘焙仍读取原预设，地图清晰度单独决定陆地/水面绘制尺寸。
- 移动端整张地图按长边 1600 和 144 万像素封顶，再使用自动 85% 或低/中/高 65%/90%/100%。
  桌面地图清晰度低于 100% 时，`terrain_render_scale.gd` 只缩放陆地和水面平面，
  合成图放回地图原绘制位置。选区与地图标记按地图区域的原始分辨率绘制，相机和普通界面留在窗口。切回
  100% 归还两个平面；水面材质重建后也放入当前绘制目标。渲染验证使用
  `tests/rendering/terrain_render_scale_test.gd`，检查图层顺序、缩放、平移和调整窗口。
- 迷雾清晰度、天气表现、植被与点缀密度、水面、云影分别由各渲染层应用；
  关闭云影仍保留天气云的风场输入。Web 端通过 `DCFeatureFlags.is_mobile_web()`
  区分 PC 浏览器与移动浏览器。PC Web 自动选中档，移动浏览器自动选低档，DPR 最多 2 倍。
  手机与移动浏览器共用 5000/8000/12000 动态植被预算，最远景减半。移动端自动档静止时
  上限 30 FPS，交互时 60 FPS，模拟推进独立于镜头。切档与平台分流验证入口为
  `tests/game/game_settings_service_test.gd`、`tests/rendering/cloud_weather_quality_test.gd`
  和 `tests/rendering/web_pc_quality_policy_test.gd`。
- `rendering/gl_compatibility/item_buffer_size.web` 仅调整 Web 画布流式缓冲区。评估时记录 `bufferData` 申请量和 `bufferSubData` 最高写入位置，并在缩放后对照帧间隔与绘制次数。缓冲区个数随运行变化，申请容量、进程工作集和 WASM 容量分开统计。
- Web 菜单预热沿用 `DEFAULT_FAMILY_RENDERER` 和实际画质档。默认场景跳过植被合批程序，低档跳过植被阴影。保留完整变体目录供切档使用。关闭合批配置时只保留源图层与分组，首次启用时构建资源。回归见 `web_pc_quality_policy_test.gd` 和 `vegetation_family_layer_test.gd`。
- Web 低中档地形共用 `PK_WEB_LAND_LOW_MID`。预热与运行期均从 `web_land_horizon_prefix()` 取得该宏。进入高画质必须恢复完整地平线回退，包括未启用 PC 高档的移动浏览器。切档验证见 `tests/rendering/web_terrain_horizon_tier_test.gd`。
- Web 地形仅按完整源码复用每个渲染器的两档 Shader，材质参数保持独立。Web、Android、iOS 导出只精简项目着色器的整行注释，保留行号与许可声明。回归入口为 `tests/rendering/web_land_quality_switch_test.gd` 和 `tests/tools/shader_export_test.gd`。
- 每次天气发布编码一次逐格风图。天气表按地图行列重排，云影和天气云按格编号使用同一份
  字节。显示世界按地图、尺寸和发布时间交付这份数据。各贴图保留自己的过渡端点，云影
  在尺寸与字节相同时复用当前风纹理。单独预览可以直接从地图编码。
  `tests/world/weather_table_layout_test.gd` 检查首读、换图和字节，
  `tests/ui/cell_lut_incremental_test.gd` 检查同帧合批。

- `MapViewport` 在主画布 z=4 使用 Bloom 材质读取屏幕。Bloom 是该视口第一个读取屏幕的绘制项，
  Godot 在此处复制画面并生成 mipmap。PC 中档、原生移动高档和 Web 高档用四个偏移采样，
  PC 高档再加入四个更远的采样。光晕为零的像素按原色输出，遮挡地图时暂停目标更新。
  国界、城镇名牌和格子选框从 z=5 起绘制。z=12 的战争迷雾继续遮盖地形光晕和更低的标注。
  `map_post_process_test.gd` 验证档位、同帧光晕、标注排除、迷雾遮挡、相机及尺寸变化，
  以及关闭效果后的逐像素一致性。
  `player_game.tscn` 的 `MapViewport` 检查器在 `Bloom` 分组提供强度、起始阈值、完全触发
  阈值和范围倍率。运行中可在 Remote 场景树调整，参数变化在下一次地图出图时应用。
- `tests/game/player_scene_handoff_probe.gd` 通过 `GameFlow` 进入正式场景。场景切换失败和
  会话配置失败由 `player_start_failed` 报告，世界生成失败读宿主已记录的原因。探针将
  开局失败写入记录并以失败退出。性能对照要求起止结算日都有逐帧样本。真实窗口测量在
  探针及分析器上使用 `--require-rendered`，并检查实际画面设置及绘制完成间隔。

## 逐格弹射色 LUT

- `MapBaker` 的颜色表、枯黄/积雪/备用色和水面枚举是唯一参数来源。原生 `encode_cell_luts` 的 `bounce_only` 请求只接收 enum/dyn 字节和这些值，不读取或写入模拟状态。
- 两次颜色插值通过 builtin ptrcall 调用引擎的 `Color.lerp`，与脚本使用同一实现，避免 godot-cpp 本地内联因编译器融合乘加而差 1 字节。权重按脚本 double 计算，由引擎转 float；颜色分量最后转 double 做 clamp、乘 255 和整数截断。逐字节测试以保留的 `_publish_bounce_lut_gd` 原实现为准。
- 完整重建包含 `lut_w * lut_h` 的全部槽位与尾部填充，仍要发布同值完整重建；局部更新只处理原 dirty 列表，重复允许、越界忽略，未请求位置不变。短输入不得改变 cache 或 texture。
- 原生主 LUT 编码失败或扩展不可用时仍走完整 GDScript 路径。贴图上传位置、对象原地更新和天气发布顺序不变；`bounce_lut_ms` 包含实际编码与上传，不以 headless 或测试模式跳过工作。
- `tests/ui/bounce_lut_native_test.gd` 覆盖实际 dispatcher、完整 GDScript 路径、全部地形字节、雪/活力组合、padding、局部更新、缓存/贴图恢复和短输入。

## 地图显示更新

`WorldRuntimeHost.publication_reader` 决定何时领取已发布的批次。零间隔表示每个处理帧检查。
固定间隔使用单调时钟，迟到时一次读取积累的结果，下次检查继续沿原定时间。年报和军事状态也在到期时检查。
普通面板首次刷新前保留开局或存档日期。普通面板和地图分别记录待显示的日期。
领取日记录时安装气候、视野与界面共用的地块分类。原生显示桥为贴图保留最近已领取的一份只读发布，
前台积累上次贴图应用后所有变化格、分类格及整图标记。只带日期的批次保留原有待显示内容。
帧预算允许更新时，显示桥先核对本局地图、日期、提交编号和格数，再复制生态贴图专用的过渡年龄
和上日活力。连续推迟贴图期间继续领取日记录和回执。宿主负责连接帧信号、发布贴图和记录耗时。
合并后用已安装的最新气候、视野、风场和分类数据编码，提交前一张与最新一张天气图，
天气表和云影共用该批风图。每日地图数据必须为每格提供过渡年龄和上日活力。
读取失败会返回具体原因，例如日期、提交编号或格数不匹配、贴图列长度错误、分配缓冲区失败。
宿主在首次失败时记录日期和原因，保留当前贴图和待处理数据，下次可提交时按整图重画。
暂停日期期间也能恢复，普通面板继续显示已领取的日期。
玩家场景在独立的 `MapViewport` 中绘制地图，窗口叠加最近一次画出的地图和原尺寸界面。
`draw_enabled` 控制地图出图，`ui_refresh_enabled` 控制普通面板接收合并更新。两者默认开启。
国家面板和顶栏状态的定时刷新也遵守界面开关。暂停刷新时积累变化，恢复后即使游戏日期没动也能更新。
地图窗口拥有最近画出的视野、选格坐标和日期，随换局解除绑定。宿主通过信号通知领取日期和贴图提交结果。
地图图层判断可见范围前先同步相机和窗口尺寸。画面落后时，地块面板先显示所点击的位置，相应画面画出后才读取详细资料。
换局、读档和关闭都丢弃上一个世界的待显示数据和缓存画面。同一世界重启执行器时保留积压，
用日期判定地图发布先后，并使用与该日期一起交付的编号取数。

桌面和移动设备的 30 / 60 帧档使用实际生效的上限，自适应档随现有设置在两者之间切换。
绘制间隔连续超出档位时，地图更新逐步拉开到每四帧一次。帧内已用时间和最近贴图开销
共同决定本帧是否可以应用，预留一成帧时间。每三次按时绘制缩短一帧间距。
跟随屏幕和不限档由原有同步设置控制。
视野实际变化时优先提交贴图，并在同次绘制前刷新边界、建筑情报及标签。
保存通过宿主的视野同步入口，在采集建筑情报前处理已发布的视野变化。

### 无界面性能记录

`tests/game/headless_perf_record.gd` 从 `simulation_day_records` 导出逐日 CSV，
每个结算日写一行。`commit_interval_ms` 由连续两日的后台提交时刻相减得出，
包括两次提交之间的等待。零预热时第 1 天没有前一日的提交时刻，因此该格留空。
逐日文件的 `t_sus_ms` 留空，因为后台发布记录没有逐日的前台 SUS 样本。
同目录的 `publications_*.csv` 保留实际读取批次的前台耗时与当时的运行诊断，
缺少完整前台样本的批次仍记录最后结算日及其版本号，未测耗时留空。逐日统计只使用结算日文件。
需要逐阶段耗时时可用性能工具的 `full` 档记录后台分段耗时。

性能结果声明 `recorder_method`。有预热的运行使用后台提交时刻计算吞吐率，零预热运行
使用从开跑到前台收到最后一日的时长。改变计时边界或样本定义时更新方法标识。
`tools/perf/perf_change_check.py` 只对同一记录方法计算性能差异，并单独校验逐日结果。
未声明方法的旧脚本通过文件内容判断是否相同。

回归入口 `tests/game/perf_recorder_publication_test.gd` 让第 6、7 天在同一批交付，
固定检查第 6 至 55 天都有一行。

## 海拔和风向专题图

`WorldRuntimeOverlay` 合并刷新请求，并在原有间隔到期后检查当前图。海拔图读 `MapData` 的海拔列，
风向图读风的两个方向分量和风速。原生显示桥保留上次贴图对应的数组引用和内容标记。
海拔在地图绑定和原生整列写回时登记内容标记。气候在已有的逐格校验中登记最终风值的标记，
并在三列都写回后一起发布。同一组值即使分属不同求解或写回也有相同标记。
图层到期时只比对固定数量的数组存储和标记。脚本直接编辑或替换数组后，旧标记会因存储
不同而失效。没有原生显示桥、列形状不符，或存储已变而缺少可比标记时，沿用原刷新路径，
诊断记录 `inputs_unavailable`。

切换图层、地图或显示资源，或者格子编号、索引贴图的绑定、输出尺寸或纹理有效性发生变化时，
重新生成共享纹理。跳过刷新时保留当前纹理和统计。读档从新会话第一次打开的图层开始建立基准，
内容标记和贴图检查均属于显示，存档与模拟摘要不包含它们。其他专题图继续按原有刷新规则处理。

## 开拓适宜度专题图

在地图工具栏「地理与气候」选择「开拓适宜度」。图层读取已发布的温度、湿度、植被健康度、海拔和视野，使用与地块勘察相同的展示评分。只给当前可见、可通行的无主陆地着色，已探索但不在当前视野内的地块保持透明。实际可派遣性、路线和筹备信息仍来自后台报价。

## 资源视觉的变化通知与逐帧工作

`MapData.resource_visual_inputs_changed(flags, cells)` 在数据数组安装后发布；空 `cells` 表示整图。`BANDS=1` 对应资源储量、生物占领和适生区，`CLIMATE=2` 对应温度、湿度、积雪和活力记忆，`GEOMETRY=4` 对应水陆和海拔。原生 slot→MapData 发布统一经过 `resource_visual_publication.h`；原生及脚本视野只通知新可见格，生成/GM 的生物占领发布也通知。通知只入队，接收者在下一帧读取完整批次，不在发布调用中采样。

`resource_visual_work_queue.gd` 合并整图请求并保留扫描位置，扫描中再次发布会安排补扫；稀疏变化去重，连续稀疏变化仍给整图扫描四分之一的取项机会。初始化、配置、视野模式或资源记忆替换安排一次完整扫描，扫描结束后无变化不再采样。隐藏格不读现值，再次可见时补采；气候独立发布只刷新已有记忆的气候值，不重建 51 项丰度，也不触发实例重建。

## 大图每日计算与地表绘制

- 陆地与水面的覆盖网格用每行连续的小块组成矩形。保留原分类、边缘外扩、
  边界裁切与环绕副本，三角形统计取实际生成数量。
- 使用解析格界的迷雾层在提交绘制前跳过被完全遮住的地表。先判断整屏，再检查
  镜头内的地图块。判断读取与迷雾贴图同批发布的知识度字节，把扭曲、相邻格混合
  和屏幕取样范围计入。剩下的区域各合成一份陆地和水面网格，利用原来的材质与
  绘制顺序；画面范围或视野更新时，在当帧提交新的绘制区域。用
  `tests/rendering/terrain_draw_coverage_test.gd` 验证覆盖范围，再在真实图形
  环境对照雾边、横向环绕、移动镜头和视野揭开的首帧。
- 同一遮挡判断覆盖雾层下方的植被、资源道具和建筑批次。植被和建筑在上传时记录实例的位置
  和尺寸，绘制前把叶片缩放、投影外伸、屋顶和地面贴花计入。资源道具复用引擎的
  绘制范围，透镜放大的徽章保留。只有本帧在
  画面内的整个范围被不透明雾挡住才跳过该批次。地被和建筑底图用同一批可见矩形
  裁剪绘制范围，保留原材质、贴图坐标和绘制顺序。图层自身的可见状态、细节档和
  实例数据由原图层继续维护。定向测试见 `tests/rendering/detail_fog_culling_test.gd`。

- 资源恢复先按输入顺序加入有经济活动的格子，再按当天荒地批次的步长递增访问。已处理日和本日步数仍由每格的日历游标决定，只有资源发布成功才记日。
- 宿主完整验证日输入，再把数组移入只读队列。逐日计划核对这份输入的日期和版本，读档重启用同样验证过的帧重建队列。校验仍拒绝非有限值、非法邻接及水路环。水路的每条下游路径只需证明一次。`runtime_climate_input_hash.cpp` 按 64 位字归并现有参与校验的数组，含数组长度和末尾字节。后台和独立重算走同一摘要定义，CLM2 的状态校验由 ClimateStore 负责。
- 同一轮中相同纬度复用日照和昼长计算。天气邻接几何按坐标、邻接和环绕宽度的精确值复用。空气输送、天气场与大尺度天气推进只分配互不重叠的格子，等一轮结果齐全才开始下一步。
- 后台天气求解使用冻结的温度、位置与边界计算热赤道。启用物理环流时优先使用后台当日的场，其他情况下保留原脚本采样的温度来源与计算精度。物理场以只读数据随日提交发布，风轨迹只在日期和输入版本相符时复用。CLM2 继续保存完整物理状态。
- 纯地形或纯地貌的标签在每次冻结时按类别预先求值。其他标签按实际需要采样，线程按完整的 64 位标签组分工，所有组算完再按原顺序合计国家结果。测试覆盖值归到同一份输入，格子级覆盖仍在写入标签时应用。日末按请求的指标编号汇总，每格的主产商品供所有相邻格复用。资源等数值列按块比较，仍以原来的连续变化段登记。
- 地表贴图制作按横坐标复用环绕噪声的位置。高度计算可分行，各行写入独立区域，全部行完成后才计算河流和海岸并交付贴图。
- 地形主 shader 共用同一像素的次生地块资料，供迷雾、陆地和水面使用。半分辨率迷雾只在对应纹理可见时更新。画面验证覆盖迷雾早退、远近缩放和陆水分开绘制。

`ResourceVisualLayer.prepare_frame` 与 `drain_one_upload` 合用 `ResourceVisualProfile.frame_budget_ms`（默认 0.8 ms）。原有 observation/build 各自预算仍为上限；只为本帧真实到期的纹理上传预留时间，预算用完保留游标/队列。构建在样式之间、五个批次打包之间可续接；单次 GPU 上传不可中断。地表、记忆和几何上传按轮次取得机会，各自频率上限与几何批次 FIFO 不变，持续到期的地表不能饿死几何。性能验收仍为每帧 prepare+upload 的 p95 ≤1 ms，并核对固定帧数内的实际完工量。

样式选择、密度、位置、实例内容和画质规则不变。固定目录的类型、形态和默认优先级在配置时整理；profile 标量与嵌套覆盖每个同步片段重读，非空覆盖先复制小数组，不污染共用目录。候选分数有限且互不相等时用数值排序；精确同分、NaN 或 Inf 保留原排序算法及其取舍。

丰度观察的字段名、生物位、适生区及参考储量在配置时整理成只读列，重新配置必须全部
清空重建；实际储量数组只在同步观察调用内借用，隐藏地块仍不读现值。

`NativeResourceVisualBuilder` 仅计算样式选择和单样式布局，输入为值和数组，不持有地图、
世界、节点或回调。`resource_visual_native_slice.gd` 在单个同步构建片段内创建它，大数组
引用随片段结束释放，跨帧只留原单格进度。向量与数学内置函数走引擎同源运算，标量保持
原逐步舍入，整数哈希显式回绕；最终实例浮点数组按字节对照。扩展缺失、旧版或自定义
输入不受支持时仍走完整 GDScript 算法；原生入口拒绝前不得部分追加输出。

[像素归属表交接](../cpp-dots-runtime/computation-pipelines.md)由 `WorldData` 负责。Web 烘焙时优先复用原生的 32 位像素索引和逐格对象引用。查询行数使用 `pixel_lookup_size()`，直接读取 `pixel_to_cell_lookup` 会展开对象表。风场、洋流与海陆覆盖按只读索引消费；非标准编号回到原有对象路径。

Web 只对原生 `run_bake_latitude_field_pass` 产生的行内恒定纬度场按行保留首个 F32。气候带叠层用 `latitude_pixels_per_value` 将格子首像素映射到对应行。若纬度场改为随横坐标变化，须同步停用按行压缩。Web 默认导出排除两张实验树冠图集，启用 `forest_canopy_prototype_enabled` 前要同时移除 Web 预设的两项 `forest_canopy_*_tiles.png` 过滤并更新导出测试。缺任一图集时保留常规植被层。

桌面 Web 的建筑主体、地面贴花和远景共用首次光照合成。加载器在已有相机等待帧前调用 `prepare_web_lighting()`，仅对有效的 Web 共享光照输入发起一次绘制。绘制回调检查当前代次后才能发布。普通隐藏地图保持暂停。绑定有效纹理时启用 `PK_BUILDING_SHARED_ONLY`，解绑则恢复本地地平线计算。移动 Web 仍走原有低档路径。验证时检查实际链接程序和光照发布时序，首次材质创建日志可能记录尚未绘制的备用变体。测试入口为 `building_light_variants_test.gd`、`building_light_pixel_test.gd` 与 `world_lighting_field_test.gd`，后两项 GPU 验证使用 `gl_compatibility`。

Web 的原生逐格像素反向索引使用 `flat_px_indices_arr`，按格保存起止区间和写时复制快照。只判断有无数据用 `has_cell_pixel_lists()`，气候带取格子首像素用 `first_cell_pixel(cell)`。读 `cell_pixel_lists` 会一次性展开所有独立数组，随后由该字典承接旧接口的编辑。预热每个 Canvas 程序等 `RenderingServer.frame_post_draw` 再换项，验证时对照预热前后真实 GL 链接顺序和运行期首次绘制，不能仅检查源码标签。

Web 连续编号的地图通过 `compact_owner_slots()` 共享只读像素索引，-1 表示空。对象表退役后仍保留数值快照。
`gi_owner_columns()` 按像素中心采样，缓存随重烘、失效和尺寸变化更新。资源采样有 biome 时跳过归属列。
兼容接口 `WorldData.pixel_owner_indices/pixel_owner_present` 首次读写时一起展开，每像素额外 9 字节，
此后两列为准，不入存档。null 像素与非 null 但编号无效的对象必须区分；原 biome
数据优先级不变。整数组替换自动使数值列失效；显式原地修改像素对象表或对象 index 时须
调用 `invalidate_pixel_owner_snapshot()`，直到重烘后才恢复原生路径。生产路径仅在三处
烘焙发布点写表，其余只读；不能声称能自动检测任意 Array 原地改写。

`resource_visual_chunk_inputs.gd` 在现有相机遍历中统计当前区域首次未知的可见格。只在
该区域输入齐备后创建新构建任务，不越过相机/全局上限顺序，不等待整张地图。取出观察
任务时先完成计数再检查隐藏，避免中途隐藏留下永久等待；已知隐藏记忆立即可用。
切换视角不取消已有任务，重配、恢复与 GM 边界重建派生计数，持续变化仍沿用公平重做队列。

构建中再次变化只合并重做请求，允许已完成前缀继续；每轮按当前相机顺序处理尚未做过的脏块，避免一个持续变化块独占构建。第一批安装时推进该块的已发布版本（即使是空批），后续拒绝比它旧的批，接受同版本其余批。隐藏格仍不采集现值，几何只读取已观察的记忆；上传轮次不放开迷雾显示约束。

验证入口为 `tests/economy/resource_visual_layer_test.gd`、`resource_ground_cover_test.gd`、`resource_visual_update_test.gd`、`resource_visual_perf_test.gd`（常规及 `--large`）；更新测试检查完整实例数组、记忆/地表纹理、空闲停止、定点变化、隐藏/重新可见及恢复。`resource_visual_trace.gd` 可原样放进改前与改后目录，输出六个变化阶段的完整实例/样式/记忆/纹理字节作前后对照。CPU 测试不能替代图形环境下的 shader/画面检查。
`resource_visual_native_test.gd` 对照原生与脚本的选择、占位和实例字节；
`resource_visual_observation_reference_test.gd` 对照原观察算法；
`resource_visual_chunk_inputs_test.gd` 检查初次输入就绪、隐藏和生命周期。显式 release 库
检查同时运行原生资源布局与 bounce 字节用例，普通 headless 测试默认加载的是 debug 库。

## 地图绘制中的共享计算

水面、迷雾和天气各自管理一张用于显示的数值纹理。共用的 `render_data_table.gd` 在独立画布中绘制一次，调用者按输入变化刷新。只有回归测试需要把结果读回 CPU。

- 水波查找表初次分配或重新挂入场景时填满三页。之后一次绘制只覆盖周期变化的一页或连续两页，固定页保留原值。水面从同一张纹理取角点，按当前时间算波形与斜率。移动低档与纹理数量受限的水面程序直接计算角点。
- 迷雾每 0.25 个云形演变秒预先算好前后两个时刻，绘制时连续混合。切到最低档会释放纹理。半分辨率迷雾把数值纹理挂在实际使用它的子视口内。地表材质启用浓雾遮挡时，迷雾必须完全盖住它省略的像素。
- 天气在 `WorldData` 发布天气或切换地图时准备两份相邻数据。天气类型取当前值，风先解码为带方向的分量，再混合空间与时间。兼容模式沿用直接取值。
- 陆地保留三格底色，细纹取主材质，在两种材质交界处渐淡。植被复用已经选出的树冠轮廓，并让同株云影在顶点间过渡。建筑在顶点读取同栋共用的雨雪、可见状态与夜灯，地形光照仍按像素计算。

比较性能时固定镜头、动画时间、分辨率和各项画质。把水波换周期、天气发布和云雾更新计入帧时间。主要回归入口为 `tests/rendering/render_data_tables_test.gd`、`tests/world/fog_cell_field_test.gd` 和 `tests/world/vegetation_pixel_normal_render_test.gd`。

## 贴图导入形态与运行时读取

导出包只带**导入产物**，不带已导入文件的源文本，而且 `export_presets.cfg` 的
`include_filter` 对已导入文件无效（实测：给 `shaders/compute/*.glsl` 加了过滤器，导出日志里
仍然只有 `.glsl.import`，源文件没进包）。所以：

- 运行时读 `res://…` 文本前，先确认该扩展名没有 importer。`.json` / `.txt` / `.gdshader`
  这类没有 importer 的文件会按原样打包；`.glsl` 有 glsl importer（产出 `RDShaderFile`），
  源文本不打包。
- 计算着色器走 `load()` 拿导入后的 `RDShaderFile.get_spirv()`；需要现场编译时才回退到
  `FileAccess.get_file_as_string`（仅编辑器/未导入环境可用）。现实现见
  `scripts/rendering/visual_tile_horizon_baker.gd::_create_shader_bundle`。
- 纸贴图集按 VRAM 压缩导入（`compress/mode=1`），任何 `Image.convert/resize/blend_rect`
  之前必须 `is_compressed() → decompress()`，否则 release 下图层被静默丢弃。现实现见
  `scripts/ui/icon_catalog.gd::_paper_building_texture`。
- 用 `MultiMesh` 打包 instance buffer 的临时对象也必须先赋 `.mesh` 再设 `instance_count`，
  否则引擎每次都报 `multimesh->mesh.is_null()`。现实现见
  `scripts/rendering/shrub/chunk_refresh.gd` 的 GDScript fallback 路径。

## 电脑和手机画质设置

- 主菜单与暂停菜单共用 `GraphicsQualityOptions`。预设位于
  `graphics_quality_settings.gd`，单项修改从当前预设复制显示值并切到自定义。
  `GameSettings` 保存预设及自定义选项到 `user://settings.cfg`，用同一份解析结果
  应用帧率上限。地图贴图烘焙仍读取原预设，地图清晰度单独决定陆地/水面绘制尺寸。
- 移动端整张地图按长边 1600 和 144 万像素封顶，再使用自动 85% 或低/中/高 65%/90%/100%。
  桌面地图清晰度低于 100% 时，`terrain_render_scale.gd` 只缩放陆地和水面平面，
  合成图放回地图原绘制位置。选区与地图标记按地图区域的原始分辨率绘制，相机和普通界面留在窗口。切回
  100% 归还两个平面；水面材质重建后也放入当前绘制目标。渲染验证使用
  `tests/rendering/terrain_render_scale_test.gd`，检查图层顺序、缩放、平移和调整窗口。
- 半屏浓雾按地表最终显示在主画布上的位置裁剪。低清晰度地表额外保留线性放大可能采到的一圈像素。地被和建筑底图复用同一组可见区域。水波和迷雾各自的数值纹理跟随使用它的绘制节点，切换清晰度时会在新视口里先于地表或雾层更新。
- 迷雾清晰度、天气表现、植被与点缀密度、水面、云影分别由各渲染层应用；
  关闭云影仍保留天气云的风场输入。Web 端通过 `DCFeatureFlags.is_mobile_web()`
  区分 PC 浏览器与移动浏览器。PC Web 自动选中档，移动浏览器自动选低档，DPR 最多 2 倍。
  手机与移动浏览器共用 5000/8000/12000 动态植被预算，最远景减半。移动端自动档静止时
  上限 30 FPS，交互时 60 FPS，模拟推进独立于镜头。切档与平台分流验证入口为
  `tests/game/game_settings_service_test.gd`、`tests/rendering/cloud_weather_quality_test.gd`
  和 `tests/rendering/web_pc_quality_policy_test.gd`。

- 画质/省电开关只能关**动画与强度**，不能关**静态数据**。`has_flow_tex` 是静态河网的总闸
  （height 贴图 B 通道 = 河流 SDF；`scals.g = has_flow_tex ? height.b : 0`），只能由
  `RendererMaterialPublish.flow_channel_ready()` 按「height 就绪 + flow_buffer 覆盖全图」
  判定；`DCFeatureFlags.water_flowmap_enabled()`（移动端默认关）只允许影响流速蠕动与海洋
  环流漂移。同类开关接入共享通道前，先确认该通道的**所有消费者**只是装饰动画。回归入口：
  `tests/rendering/terrain_river_flow_gate_test.gd`。

- 雨雪幕按当前天气类型的绘制标记及插值后的强度判断是否完全透明。雾和闪电按
  各自的阈值跳过；雨雪在低强度时仍可能有可见贡献，保留原形状计算。两个项目的
  雨雪 Shader 一起更新。高档水面的细碎闪光随屏幕上尺寸平滑淡出，保留较宽的反光。

## 生物分布图标

生物覆盖层的条目由 `ResearchSignalCatalog.BIO_OCCUPANCY_BY_ID` 定义，图标键直接保留 `bio.*` 物种身份；具体纸贴只在 `IconCatalog` 映射。已有作物图标复用商品纸贴，动物和蚕使用 `species_01.png` 的独立裁切。禁止将具体物种统一映射到作物、牲畜或植被类别图标。缺失映射须通过 `IconCatalog.has_icon()` 发出诊断。

新增图集须在 `assets/icons/paper/manifest.json` 记录语义、裁切与参考图，以支持 `tools/art/build_paper_icon_atlases.py` 重建。回归入口为 `tests/ui/icon_catalog_audit_test.gd`，同时检查全部物种的覆盖、独立图标身份及像素重复。

- 顶栏悬停卡须单独检查 `hud_status_view_model.gd`，不能只查经济总览。统计窗口已在页头、
  净额标签中标明时，不再附“按最近 N 日折算”“多日结算不会堆在一天”等计算说明。
  有效收支无需空态脚注，未发布快照的错误原因仍保留；价格指数保留成本基准，删除加权公式。
