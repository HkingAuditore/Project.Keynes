# 世界与气候系统 · 专项开发约束

> 所属域：[docs/systems/world/README.md](README.md) ｜ 总索引：[docs/architecture/feature-guides.md](../../architecture/feature-guides.md)
> 只在改到本域对应功能时阅读；跨模块通用规则见 [development-guide.md](../../architecture/development-guide.md)。

## 山地起伏调参与验收

生成高程归 `gdext/src/world_ext_generate_base.cpp`；山脊增量必须读冻结基底，
先用统一高度预算再收尾尖峰，不恢复按格逐点压缩或读已写邻格。
预算诊断通过 base/full 结果包的 `ridge_*` 字段检查；正常软收尾应不超过
陆地约 1%，高海平面也须保留正的山脊预算。初始 elevation 改动必须重新生成地图。

视觉地形参数归 `terrain_index_baker.gd::DEM_DEFAULTS` 与 `world_ext_bake.cpp`
对应 native 默认值；`project_keynes/rendering/dem/*` 可覆盖。
主脊振幅、波长、尖化指数分别使用 `ridge_amp_per_relief`、
`ridge_wavelength_hex`、`ridge_crest_exp`；谷深和谷壁使用
`valley_depth_per_relief`、`valley_wall_per_relief`，谷壁系数越大则同深度谷壁越窄陡。
`mountain_relief_floor`/`peak_relief_floor` 只对相应地貌提供最小起伏。
standalone、fused geometry、visual tile 都传 `cell_landform`，不得只修分块路径。
镜像项目的脚本和 Windows DLL 加载路径同时维护。

验证运行 `tests/world/mountain_relief_bake_test.gd`、
`tests/world/terrain_index_edge_bake_test.gd`、
`tests/runtime/native_generation_equivalence_test.gd`，
并检查 `tests/ui/visual_tile_native_bake_test.gd`。
验收需重启 Godot 后新生成地图，检查中远景主脊、近景谷壁、高原内部与海岸。
DLL 可通过 `DOTS_EXT_OUTPUT_BASENAME` 使用新文件名构建，避开现有编辑器锁定，
构建完成后再切换 `.gdextension` 的 debug/release 映射；不要结束用户编辑器进程。

粗法线的空间柔化由 `hillshade_coarse_softness` 控制：0 保持单点采样，1 使用最大
0.6 hex 间隔的中心加权 4 邻点柔化。它只改变过渡宽度，明暗幅度仍由
`hillshade_coarse_strength` 控制。桌面中/高、Web 高档与移动高档启用；其余低/中档
在编译期保持单点路径，避免为低预算增加额外采样。高档实时侵蚀细节由
`terrain_erosion_rt_softness` 独立柔化：采样时选择更高的预过滤 mip，再在基础法线与
增强法线之间连续混合，1 时仍保留约 30% 沟壑核心。每个坡向轴仍只做一次
`textureGrad`，不增加实时层纹理 tap。实时层**不得**进入坡向贴图、
坡度 tint 或 landform 分类，否则细微法线变化会触发大块材质硬切换；这些分类统一
读取 `terrain_baked_normal()` 的 `material_normal` 输出。若柔化后觉得起伏变弱，
优先提高 `terrain_erosion_rt_strength`（可到 2.0），不要关闭实时层。

### 烘焙期侵蚀 knobs（2026-11-18，19 项 + 1 诊断项）

默认值的**唯一来源**是 `terrain_index_baker.gd::DEM_DEFAULTS`（经 `dem_landform_knobs()` 并入融合几何 pass 的
knobs），可用 `project_keynes/rendering/dem/<去 dem_ 前缀>` 逐项覆盖。C++ 侧另有一套缺省值，
两边原值一致；**改默认只改 GDScript 表**。

| knob | 默认 | 单位 | 作用 |
|---|---|---|---|
| `dem_erosion_mode` | `"spl"` | — | `carve`/`spl`/`spl+carve`/`droplet`；C++ 缺省恒 `carve` |
| `dem_erosion_max_dim` | 1024 | px（长边） | 侵蚀计算栅格上限；基线长边超过它时按整数因子盒式下采样 |
| `dem_spl_iters` | 6 | 轮 | 把总侵蚀时间切成几步；只影响离散误差，不改宏观强度 |
| `dem_spl_k` | 0.50 | 无量纲（总侵蚀时间） | 下切总量；以 `spl_p99_drop ∈ [0.01, 0.08]` 标定 |
| `dem_spl_m` | 0.45 | — | 汇水面积指数（地貌学区间 0.4–0.6） |
| `dem_spl_min_area_hex` | 0.03 | hex² | 汇水面积低于它不下切（坡面交给限坡） |
| `dem_slope_limit_per_relief` | 5.0 | 高度/hex（× 局地起伏） | 坡限系数；默认与 carve 谷壁 `dem_valley_wall_per_relief` 相同 |
| `dem_slope_limit_relief_floor` | 0.04 | 高度 | 起伏下限，避免平原区坡限趋 0 |
| `dem_slope_limit_cap_per_relief` | 1.4 | 高度（× 局地起伏） | 单像素最大削减（= carve `dem_valley_depth_per_relief`） |
| `dem_crest_round` | 0.0 | 强度 | 凸脊磨圆；只取负值 Laplacian，不填谷 |
| `dem_dep_enabled` | `false` | — | P3a 输运受限沉积开关（默认关，等 A/B 裁决） |
| `dem_dep_kc` | 0.02 | — | 搬运能力系数（与 SPL 同面积指数） |
| `dem_dep_rate` | 0.5 | 比例/像素 | 超载部分每像素填回比例 |
| `dem_dep_min_area_hex` | 0.5 | hex² | 只在成形河道上沉积 |
| `dem_floor_widen` | `false` | — | P3b 谷底展宽开关（默认关） |
| `dem_floor_width_hex` | 0.04 | hex | 展宽半宽系数：半宽 = 它 · `A_hex^0.5` |
| `dem_floor_slope` | 0.002 | 高度/hex | 谷底横坡 |
| `dem_floor_min_area_hex` | 2.0 | hex² | 展宽起点汇水面积 |
| `dem_spl_carve_scale` | 0.40 | 比例 | 仅 `spl+carve`：叠加的浅刻谷按此比例缩放谷深 |
| `dem_erosion_pit_audit` | `false` | — | 诊断：让合并管线额外算 `pits_out`；不改地形，但会多一次填洼（约 60 ms） |

三条硬约束（动这些值之前先读）：

1. **长度 / 面积参数一律以 hex 为单位**（不是像素、不是归一化高度）：像素量由 C++ 乘 `hex_px` 换算，
   分辨率 / 平台（desktop 1024、Web 512–2048）变化时不改 knob。
2. **迭代次数（`dem_spl_iters`）只按分辨率分档，禁止按耗时自适应或提前退出**：同一 seed 必须逐位复现，
   机器负载只能改变耗时，不能改变地形结果。
3. **C++ 缺省永远是 `carve`**（逐位回退基线）；`spl` 只能由 GDScript `DEM_DEFAULTS` 显式开启，不改 C++。
   旧 `dem_valley_*` 在所有模式下语义不变；`dem_valley_river_outlet_flow` 在所有模式下都决定河心出口。

**回退方法**：把 `dem_erosion_mode` 改为 `"carve"`——改一行、**无需重编**（C++ 缺省本就是 `carve`）；
也可临时用 ProjectSettings 覆盖 `project_keynes/rendering/dem/erosion_mode = "carve"`。
`carve` 输出由 FNV-1a 32-bit hash 门禁守逐位一致（三组基线用例见
[terrain-erosion-spl-plan.md §6 P0](../plans/terrain-erosion-spl-plan.md)）。

侵蚀相关验收：`tests/world/erosion_spl_bake_test.gd` 的 A1–A11（不变量 / 确定性 / 分辨率无关 / 回退 / 沉积）、
A12（叠加验证：真实地图河心落谷率，当前实测 0.83 未达 0.95 门禁，属已知 FAIL），
加六个既有回归（`mountain_relief_bake_test`、`terrain_index_edge_bake_test`、`terrain_detail_continuity_test`、
`bake_encoder_cpp_parity_test`、`native_generation_equivalence_test`、`visual_tile_native_bake_test`）；
性能看「同图同次运行的 carve vs spl 成对对照」，不要只看单模式绝对值
（desktop `spl` 约 233–265 ms，同机多次运行波动约 ±15%；**全部是 `template_debug`，release 未测**）。

### 结构指标阈值与地图指纹基线（2026-11-18）

地形两计划跟进时，结构指标（M1 / M2b / M5）的三个阈值先后作废、而世界漂移当时没有任何门禁。由此固化两条规矩：

1. **结构指标必须先量基线再定阈值。** 判据要同时满足三件事：**同一版本内可对照**、**口径可测**、**方向已知**。
   反例都在本轮发生：`M1` 的门禁「Spearman ≤ −0.3」基于「基线预计 ≈ 0」的假设，实测基线是 −0.2863 / −0.3485；
   `M2b` 的「≤ 旧基线 ×2」拿旧实现的数字比新实现，而两版 `ridge_add` 根本不是一个场（幅值差 3–5 倍、
   高脊格集合 Jaccard 只有 0.31–0.43）；`M5` 的「`land_h > 0.6` 且局地起伏小」在本工程永远不成立
   （`sea_level = 0.64` 且 `E ≤ 1` ⇒ `land_h ≤ 0.36`），而换成 `M5_p90` 后又把「扩散磨小起伏」误判成「变平」。
   所以：**先在同一版本上把指标的分布跑出来、确认口径可测，再定阈值**；跨版本只能做同版本内对照
   （vs 零假设、vs 关 knob）或换 DLL 法并同时报告判据集合一致度，否则数字不可引用。
   结构指标新增/改口径时，判据先进测试的 `GATES` 表（`ridge_drainage_metrics_test.gd`，逐项 `hard` / `record`），
   不要用一个全局严格开关；未定口径的指标先记 `record`，定了再转 `hard`。
2. **改世界的 PR 必须重写指纹基线。** 世界指纹测试由 `tests/world/world_fingerprint.gd`（共用实现）+
   `tests/world/world_fingerprint_test.gd`（用例）+ `tests/world/baselines/world_fingerprint.json`（基线）组成，
   已挂在 `golden_day_hash_test` / `golden_external_advancers_test` / `native_generation_equivalence_test` 开头
   （世界不一致时直接报「世界指纹漂移」，而不是继续跑出一组无法比对的经济 hash）。
   有意改动生成结果（高程、地形、地貌、河流、`hydro_parent`）的 PR 必须在**同一提交**里用 `FINGERPRINT_WRITE=1`
   重写基线，并在提交说明附**分布差异摘要**（`land_h` p10/p50/p90/p99、terrain / landform 直方图、
   `river_count` / `lake_count` / `highland_river_count` / `peak_count` / `plateau_count` 的新旧值），
   否则下一个 PR 会看到一团无法归因的 drift。hash 严格、分布统计 5% 容差；精确 hash 只在**同平台同编译配置**下比，
   其他配置用 `FINGERPRINT_HASH=0` 只比统计。**覆盖边界（2026-11-18 S7 T2 已补）**：指纹现在盖 **cell 级 5 条数组
   + bake 的 `height_buffer`**（`SCHEMA_VERSION` 1→2，新增 `hashes.bake_height`（FNV-1a-64）、
   `stats.bake_h_p50/p90/p99`（陆地像素）与 `meta.bake`；分辨率由**常量** `BAKE_HM_MAX_DIM=1024` + bounds 长宽比推出，
   不依赖 `OS.has_feature()`，60×40 → **1024×606 = 620,544 px**、`wrap_period_x = 2286.307`；只对 **1 个种子**
   `BAKE_SEEDS=[20260718]` 烘）。验收实测：`dem_slope_limit_per_relief` 5.0→5.1 ⇒
   `hash DRIFT bake_height: baseline=14ff4f58e6917976 actual=0270977fe8927095`、exit 1，**其余 5 行 PASS 不受影响**，
   恢复后 hash 一致；指纹测试实测 **693–782 ms**（≤ 1.5 s 预算）。⇒ **改烘焙期侵蚀 / 限坡参数现在也会被这把锁抓到**。

诊断输出按需要临时导出即可，但一律用 **raw profile 键**（`ridge_debug_dump` → `ridge_add_arr`、
`dem_erosion_area_dump` → `area_hex_buffer`、`debug_dump_ridge_e0` → `e0_arr` / `ridge_e0_arr`、
`spl_steepest_receiver` 作消融键），**不要加进 `DEM_DEFAULTS` / `ClimateProfile` export**：
纯诊断、不改任何输出数组，避免把测试开关放进玩家可见的 profile。**默认零行为变化要用指纹证明**，见下一条。

### 同参照场比较与诊断开关（2026-11-18）

地形 S7 复核（同口径新旧对比 + 收益消融）又固化两条规矩，改判据 / 加诊断前先读：

1. **新旧比较必须使用同一参照场。** 同一指标名在两次实现里可能落在**不同的格子集合**上，直接算「旧值 vs 新值」
   等于中途换了一把尺子。反例就发生在本工程：脊抬升两版的 `ridge_add` 一个在 SPL 之后用最终 `E` 算、
   一个在 SPL 之前用 `E0` 算，幅值差 **3–5 倍**、场相关仅 **0.40–0.52**、高脊格集合的 **Jaccard 只有 0.31–0.43**
   ⇒ 由它导出的 M1 / M2b「旧基线 vs 新值」全部不可引用（结论一度被误读成「M2b 变差 5 → 41」，
   同口径实测是 **0.6667 → 0.6667 不变**）。做法：**两版共用同一个参照场**——S7 用「以 E0 为输入的 `ridge_add`」
   造判据集合，两版只在自己的最终 `E` / `hydro_parent` 上算指标；并**用 Jaccard 量化判据集合一致度**。
   集合换了就声明不可比、只做同版本内对照（vs 零假设、vs 关 knob），或换 DLL 法并同时报 Jaccard。
2. **诊断字段必须 opt-in、默认零行为变化，并以指纹证明。** 只加输出、只加开关也必须证明「默认路径逐位不变」，
   否则「诊断」会变成第二个变量源。S7 的两个做法可直接照抄：
   - `debug_dump_ridge_e0`（raw profile 键，默认 `false`）导出 `e0_arr` / `ridge_e0_arr`，开启时 elevation hash
     与默认**完全一致**（`51a893b7a6b45835` / `22149fd9ffeee585`，两种子）；`spl_steepest_receiver`
     （raw profile 键，默认 `true`）作消融键，`= 0` 确实改变地形（`4c944a48e0f8cb69`）⇒ 开关有效且默认不变。
   - 改了实现结构（G2 的河心注入路径）时，用**双编译差分**自证等价：`dem_spl_inject_cell_area = false` 逐位复现
     改动前的数字（X1 **0.7669 / 0.7809** 完全相同），另用「旧 header vs 新 header」双编译自检 **4 组指纹全同**。
   指纹入口与重写规则沿用上一条（改世界就 `FINGERPRINT_WRITE=1` 重写基线并附分布差异摘要）。

## 季节输入日期与经济恢复周期

玩家场景在显示开局加载画面时冻结日历，正式开局从第 0 天开始。后台计算第 D 天的天气时，气温和海冰的经过天数、天气季节和慢层刷新统一使用该份输入的日历日期。普通时钟、重试、提前准备和年报补发都要先取得 D−1 日已经写回地图的气候状态。新世界按实际地图种子生成年度气候变化，读档从保存的随机状态继续。

后台负责整日结算时，音乐和剧情在当天提交后读取事件。每个订阅者都能读取同一份已完成的事件记录，按各自读到的编号确认进度。读取期间其他日期可以继续发布，已借出的记录须保留到最后一个读者用完。

自动时钟按帧继续当天未算完的物种更新。手动按日推进时，同一次调用须用原日期和输入完成全部地块，再允许提交下一天，确保地图物种分布和国家获得科研线索的日期一致。

无画面会话在 100 倍及以上快进时缩短主线程休眠间隔，以便及时处理每日结果。暂停、降速和结束会话时释放这项设置。测速按实际提交的连续游戏日计时，逐日校验另跑，避免把校验本身的开销算入快进速度。

待发送的输入保留原日期。帧处理先接收已提交结果，再重试该输入。原生宿主用等待方的锁发布输入队列和日期，避免后台错过唤醒。`worker_time_input_wait_us` 保留原来的合计，环境输入为空、输入已到后的日尾等待、日内输入重试分别记在 `worker_time_environment_wait_us`、`worker_time_main_tail_wait_us` 和 `worker_time_input_retry_wait_us`。输入和日尾同时未准备好时，先记作环境输入等待。

后台气候的海域编号和海岸缓存按邻接及海陆分类判断是否有效。同类地形互换仍用实际地形运行气候计算；读档与依赖变化时可重建。经济储量的已提交副本按发布游标检查发生写入的数据页，独立维护其他读取游标，仍按原字节顺序生成存档和校验值。

完整后台会话的地图显示每个模拟日更新生态过渡与当前和上一份天气像素。渲染器把同一帧的数据合成一次纹理发布，并在天气插值更新之前完成。帧内未上传的数据属于当前显示世界，规则与事件仍在每日提交时接收。

`WorldClock.day_changed(d)` 的普通输入采集使用 `d-1`；CLM2 的季节完成日期保持
WorldClock 日期。因此输入31对应完成日期32，并非两个日期基准。提前准备输入时，
植被重复计算的判断必须使用该输入的日期，不能读可能领先或落后的显示时钟。
跨调用完成的季节轮也必须保存同一个输入日期；未完成时阻止发布，后续继续同一天，
不能跳到下一个输入日消费旧字段。4096只是单次调用已有切片上限，不是失败次数上限；
测试用有限4100次续算验证可继续、完成后不再启动同一轮。真正不收敛仍应停留并报告，
不靠任意重试次数或带旧数据推进来掩盖。

规划和投资周期及相位是存档模拟状态。profile 为新世界提供初始值，读档以保存值为准，
确保相同存档得到相同继续结果；调整现有世界须另设计明确的迁移或玩法命令。生产、消费、
价格逐日是固定计算规则，正常格式存档的市场周期为1，不受 profile 的慢周期更改影响。
PKEC62/63容忍仅用于直接分段解码的结构兼容检查，不代表历史PKSV可读；正式ECP2只收63。

Country `preserve_effective_days` 表示逐条保留提供的日期，并不让整批共享一个日期；
未指定的行打包为0，按入队边界移到最早可执行日。混排验证在
`country_late_command_reschedule_test.gd`；Country-only 不推进经济轮次的检查在财政续算用例。
`cell_tier` / `cell_next_review_day` 目前保留为存档及诊断列，不再决定每日结算参与范围；
删除每日维护需另做存档和状态摘要迁移，不在此轮改变。

## 物种出现保底（2026-11-20）

每个 `bio.*` 物种默认仍按目录包络（气候、湿度、海拔、植被掩码、地貌标志、载体资源）播种。播种结果里
`occupied=0` 的物种会走保底阶梯（`scripts/geography/map_generation/bio_occupancy_guarantee.gd`，
在融合 boot pass 与逐段 bootstrap 两条生成路径后都会检查）：逐级放宽只对该物种生效的播种输入，并向
原生 `run_bio_seed_pass` 重发请求，顺序固定为 ① 去掉植被掩码 ② 去掉地貌标志（河湖/湿地/高地/干旱等）
③ 去掉载体资源 ④ 气候带放宽到 persist 容差内（温度/湿度 0.11、海拔 0.075，必须小于
`gdext/src/world_ext_bio.cpp` 的 `kPersistClimateMargin = 0.12`）⑤ 气候全放开（`map_extremes`）。
被放宽的物种同时把 `fill_keep` 收到 ≤0.08、`max_cost` 收到 ≤3，只留小片残存种群。
小图上生态行会（食物/放牧/纤维/特产）仍可能把格位占满，此时最后一步 `manual_relict` 直接按
“离该物种气候中心最近、且未达每格 3 物种上限”的陆地格补一格，只放宽行会互斥、不突破格位上限。

保底残存格可能落在目录气候带外，而每日 pass 的 `persist_ok` 会按目录边界剔除植株。因此
`_bio_occupancy_base_knobs()` 建缓存时调用 `realize_bounds()`：把每个物种的气候边界放宽到覆盖它
**实际占领格**的气候值（纯函数于占领位集 + 地图气候数组，同存档在任何会话重算结果相同）。保底播种
成功后作废 knobs 缓存并重置原生 configure，使生成当次与读档后的日推进使用同一份地图本地边界，
读档前后逐日行为一致。日常推进的植被/地貌标志/载体仍用目录定义，扩散仍受原规则约束；阶梯只改播种
请求，已播上的物种结果不变。

日志新增 `[bio-occupancy]   relax <signal> level=<id>` 与
`[bio-occupancy] guarantee attempts=N relaxed=N by_level={...} unplaceable=[...]`。
`unplaceable` 只应出现在地图完全不含该物种气候带的极端世界（例如没有任何河流/湿地的全干旱图上的芦苇）；
正常 earth_like 世界不应出现。

回归：`tests/world/bio_coverage_guarantee_test.gd` 在 10×8（玩家可选最小尺寸）与 14×10 上断言
每个物种至少一格、单格不超过三个物种、保底残存格连续三日 persist 后仍在、同 seed 两次生成逐字节一致；
`tests/world/bio_guarantee_ladder_test.gd` 用假的 `run_seed` 回调覆盖“只放宽失败物种、原 knobs 不被污染、
阶梯用尽时报告 unplaceable”的纯逻辑。

## 天气场分类与降水频率（2026-11-20）

围绕「降水极其频繁」的治理，天气场的四个环节改了口径并在生产 profile 里标定。
改动的入口全部在 `gdext/src/runtime_climate_pass_math.h` / `runtime_climate_passes_weather.cpp`
与 GDScript 镜像 `scripts/weather/{field_solver_physics,field_solver,feedback,weather_system}.gd`。

### 1. `convergence` 是「有符号净流入」，不是「风向一致度」

旧实现是半波整流均值 `mean_d max(0, cos(self→nb, wind_nb))`：六角格 6 个等间隔方向上
它恒在 0.29–1.25，**与风场有没有辐合无关** —— 均匀流（零辐散）实测读 0.3333。
证据与回归：`tests/world/weather_convergence_metric_test.gd`（均匀风必须读 0、辐合中心 1.0、辐散中心 0）。

新口径（`wf_wind_convergence_net_idx_{xy,cached}`）：

```
w_d     = clamp(|v_nb| / 1.2, 0, 1.25)
inflow  = Σ_d max(0,  cos_in_d) · w_d
outflow = Σ_d max(0, -cos_in_d) · w_d
conv    = clamp((inflow - outflow) / (inflow + outflow), 0, 1)
```

均匀流 ⇒ 0；辐合中心 ⇒ 1；辐散 ⇒ 钳 0。**没有引入 gain 系数**（`weather_convergence_gain`
仍是 dead，别拿它当缩放）；分布整体左移：p50 0.376 → **0.016**、p90 0.537 → 0.458、p95 0.612 → 0.636。

口径由 `PK_CLIMATE_CONVERGENCE_LEGACY` 选择：未设置 = net（生产默认）；`1` = 旧口径（仅诊断回退）。
解析在 knob 构造处完成（`weather_convergence_metric_from_switch`），进 kernel 的只有
`WeatherFieldKnobs.convergence_metric`，保证 slice / thread / native-daily 同口径。

**四份镜像必须同步**：`wf_wind_convergence_net_idx_xy`、`wf_wind_convergence_net_idx_cached`、
`field_solver_physics.gd::wind_convergence_for_cell`、`::wind_convergence_idx`。
注意 GDScript 的 legacy 分支**刻意保留**了旧缺陷（没有 speed 权重），只有 net 分支与 C++ 对齐；
这个镜像差异在退役 legacy 时消失。

### 2. 六个消费者阈值按新分位标定

net 的 p50 只有 0.016，旧阈值是按 0.376 的假基线定的 —— 不重标定会让「锋生门几乎永远关着、
海面释放门永远为 0」，真实辐合完全传不出去。现行值：

| 消费者 | 现值 | 依据 |
|---|---|---|
| `frontal_convergence = smoothstep(a,b,conv)` | **(0.02, 0.46)** | 新 p50 处闭合、p90 处全开 |
| `drv_cv = (conv−c)/d`（海面释放门） | **(0.02, 0.44)** | (p50, p90−p50) |
| `strat_drive += conv*k` | **0.70** | 保持旧 p90 处贡献 0.60×0.537/0.458 |
| `river_forcing_proxy` / `up_forcing_proxy` | **0.76** | 同比归一 |
| `dynamic_forcing = conv*0.65` | **0.76** | 同上 |
| `wf_apply_frontal_convergence_boost_idx::CONVERGENCE_THRESHOLD` | **0.64** | 新 p95 |

这些是**物理常数**，两种口径共用；W9 退役 legacy 后不存在混用问题。

### 3. RAIN 判定是四项合取，不是单阈值

旧实现 `precip > 0.040`（陆）/`0.032`（水）**无条件**通过，等于「下一点就报雨」。
现在四项同时满足才算降水：

```
precip > gate && effective_cloud > mp_cloud_gate
       && precip_cloud_mass > 0.35·mp_cloud_gate && vapor > mp_vapor_gate
```

- `gate`：`ClimateProfile.weather_precip_classify_gate_land/water`（生产 **0.095 / 0.076**，
  取自新口径下陆地降水率的 p80）。改这个 profile 就能改行为，不用重编。
- `mp_cloud_gate`：**0.18（水）/ 0.10（陆）**。原 0.22/0.12 是「弱分支」的门，变硬条件后需要下调，
  否则 20% 可见云量的暖湿海面会被判无云（`weather_field_solver_test` 的 marine 用例就是这条）。
- **STORM 与 MONSOON 也必须先过 `meaningful_precip`**。否则它们的判据（`precip>0.065/0.053` + 云门）
  比 RAIN 更松，会出现「RAIN 2.6% / MONSOON 13.8%」的排序倒挂。

分类口径用 `weather_target_type`（分类器原始输出）；`weather_type` 要过类型过渡状态机，
headless 短窗口里会停在 prev，不能拿来当验收读数。

### 4. 温度距平是分类输入，与 distribute 的温度扰动上限是两件事

- `wx->temp_anomaly = cell_temp − cell_temp_30d`（`world_ext_simulation_host_save.cpp`）。
  在此之前这条 lane 从未赋值 ⇒ 分类器距平恒 0 ⇒ DROUGHT/HEATWAVE 结构性不可达。
- `weather_classify_anomaly_cap`（**0.12**）只钳分类输入；
  `weather_temp_anomaly_cap`（**0.025**）是 distribute 阶段改温度幅度的上限。**不可互换**，
  混用会把天气对温度的扰动放大 5 倍。

### 5. 降水空间平滑与「面积 = 1/集中度」

`weather_field_precip_spatial_smooth` 现在由 `ClimateProfile` 显式下发（此前 C++ 吃默认 0.30、
GDScript 硬编码 0.30/0.09，两边从未同步）。生产保持 **0.30**。

反直觉但已被实测确认：**在硬降水率门下，平滑会压缩降水面积**（0.30→24.76%、0→32.46%），
因为它削峰摊薄、让更多格子跌回门下。不要用「关平滑」来降面积。

面积不是自由参数：`area = mean_P / P̄_rainy = 1/conc`，且 `P̄_rainy ≤ soft_cap(0.16)` ⇒
**`area ≥ mean_P / 0.16`**。任何面积目标都必须附 `ΣP / mean_P / P̄_rainy / conc / 下界` 五个数，
单独一个百分比不构成验收（`tests/world/weather_frequency_probe.gd` 会判这三条自洽性）。

另外：`soft_cap` 本身**在压缩总降水**，抬它会让雨更猛也更多（0.16→0.20 使陆地降水格 24.76%→30.80%），
不是「同量水重新分配」。

## 土地承载力

土地资源目录只登记旱地、水田、牧场和种植园四种承载力。土壤肥力潜势是生成期输入，影响土地承载力的分布。采集营地、野生作物和旱作建筑共用本格旱地额度。水稻、放牧和种植园分别读取各自的资源。轮垦建筑仍可带有单独的木材抽取。

日推使用原有资源恢复流程。建筑的养地效果写入它使用的土地承载力，容量型建筑在生产时按本格资源比例限产，建设审核按已建和待建需求扣除可用额度。开局采集路线使用旱地信号和采集营地配方，开局规划器据此核对食物供给。人口地理容量按主食物产出资源估算。

### 外交面板的双边贸易明细

经济模块在实际接受跨国发货时按两国槽位共同保存最近 20 条货物记录，同日多笔按接受顺序倒排。已发布的 `country_trade_snapshot` 的 `partner_goods` 视图按查询方显示方向、关税或补贴，并按商品汇总开局或读档以来的发货。当天结算后仍可查看。历史只供显示，重置和读档时清空，不参与模拟、存档或国家累计值的计算。验证见 `tests/economy/bilateral_trade_history_test.gd` 和 `tests/ui/diplomacy_workspace_test.gd`。

## 视野中的生物发现

国家领土和军队提供的当前实际视野都能发现生物。首次可见时采样该格全部现存物种，持续可见期间接收新增物种。已探索但当前不可见的格子、关闭迷雾后的全图显示均不提供远程生物证据。部队实际途经格仍按当日物种采样。静态地貌和资源仍只在本国领土或完成磁针导航后的可见范围内勘察。

视野求解和生物更新共用原生视野资格位，发现经次日国家命令写入永久信号。读档重建视野时保留当前物种候选，首日先执行存档已有命令，只对仍缺失的生物信号补交发现。候选从视野和占领位重建，不新增存档字段。
