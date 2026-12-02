# 视野迷雾与国界线

本文是「三态视野迷雾 + 国界线渲染」的权威契约。数据流、存档边界与渲染层次
以本文为准；`docs/architecture/current-state.md`、`docs/architecture/development-guide.md`、
`docs/architecture/development-guide.md` 只保留各自视角的交叉引用。

## 三态语义

`VisionSolver` 维护三个 per-cell 状态，`fog_state()` 把它们折成 UI 与视觉都认的
三态枚举：

| 态 | 枚举 | 判据 | 地形表现 | 玩家可得信息 |
| --- | --- | --- | --- | --- |
| 未探索 | `FOG_UNEXPLORED = 0` | `explored == 0` | 厚云完全不透明 | 无。Inspector 只给一张「未探索」占位卡 |
| 已探索、当前不可见 | `FOG_EXPLORED = 1` | `explored != 0 && visible == 0` | 薄云 + 地形去饱和灰化 | 仅地理页签 |
| 可见 | `FOG_VISIBLE = 2` | `visible != 0` | 无遮挡 | 全部页签 + 经济追踪 |

`visible ⊆ explored` 恒成立，这是把两态压进单通道的前提（见「知识度 k」）。

## 数据流

```mermaid
flowchart LR
  bake["bake_world post_base<br/>bake_static_fields()"] --> solve
  inputs["领土、玩家部队位置和探索轨迹<br/>境外观察资格"] --> solve["C++ 物理视野<br/>多源 Dijkstra + 迷雾柔化"]
  solve --> vis["提交可见性、探索与迷雾<br/>physical_visible / explored_arr / fog_k_arr"]
  solve --> research["科研发现<br/>按 D+1 提交"]
  vis --> lut["enum_lut.a @ lut_dims<br/>RGBA8"]
  lut --> fog["FogOfWarLayer<br/>fog_of_war.gdshader"]
  lut --> wm["world_map.gdshader<br/>灰化 + 可选早退<br/>零新增采样"]
lut --> wx["weather overlay / curtain<br/>按可见性屏蔽"]
  vis --> ui["Inspector 页签门控"]
  vis --> trade["Economy sample freeze<br/>玩家参与贸易端点"]
  vis --> save["PKFG 存 explored"]
```

在 tiled 渲染变体中，FogOfWar 与 Weather overlay 的静态 `map_index + edge`
从共享 `Texture2DArray` 读取，world-position 寻址和主地形完全相同；`enum_lut.a`、
`weather_lut/current/prev` 仍是全局 per-cell LUT。雨雪 curtain 继续携带 cell id，
不做 Tile 空间采样。这样改变 Tile 数只改变静态边界采样精度，不改变知识度、天气状态或存档。
详见 [Visual Tile Rendering](./visual-tile-rendering.md)。

开局和读档先建立物理视野。整日后台模式在当天军务结算后处理领土变化、玩家军队视野源变化、
新探索格和境外观察资格变化。主线程冻结输入，日执行线程计算结果，主线程安装后安排地图刷新。
无变化且已有视野时跳过全图解算。同步模式运行同一原生算法。

每天继续安装已发布的视野和探索副本。实际可见性、迷雾知识度或开关变化时，
地图更新在本帧提交迷雾贴图，并通知国界、建筑情报、资源和聚落标签使用这份视野。
陆地和水面裁剪在绘制前读取同一份贴图。资源实例继续按既有预算补齐。

## 军事探路 trail 与日边界（2026-11-10）

玩家自动探路需要记录“一日内实际走过、但不再是最终落点”的格。Military 只返回
explored-only trail，Host 拥有 explored 的写入权：

```text
MilitaryCore.run_movement
  -> 玩家部队每实际进入一格
  -> dense uint32 stamp 去重
  -> get_military_vision_trail(player_slot)
  -> WorldRuntimeHost._drain_military_exploration_trail()
  -> MapData.explored_arr |= trail
  -> clear_military_vision_trail()
  -> 标记物理视野待更新
  -> 当天军务完成后解算物理视野，发布后刷新迷雾 LUT
```

- trail **不写** `visible_arr`、`fog_k_arr`、fog dirty 或 LUT，也不入 PKMI。
- 无新增 explored 且地图已解算时不运行 O(n) vision；仅把当前 explored 冻结副本推给
  Military 用于下一次目标判定。
- 多格日行军会记录全部实际进入格；最终落点仍是普通 `military_source_cells` 低预算源。
- `GameSaveCoordinator._save()` 在安全边界后 flush trail；合并/清空失败拒绝保存，
  避免 PKFG 静默丢失已探索格。
- 整日模式按每个结算日分别冻结 explored 给军务，并在该日军务完成后合并新增轨迹。
  旧 SUS 路径在准备军务输入时按需同步解算。

自动探路永远不主动进入他国控制格；它不会改变控制者、宣战或占领，也不会在 Military
内另写迷雾。

## 静态预烘焙

`bake_static_fields()` 在 `MapBaker.bake_world` 的 post_base 阶段产出两个
`WorldData` 上的 `PackedByteArray`，地形不变则永不重算：

- `cell_view_height`：观察者视高，由 landform 派生（`PEAK` 30 / `MOUNTAIN` 22 /
  `HILL` 12 / `PLAIN` 0 / `CANYON` -4，钳到 `[0, MAX_VIEW_HEIGHT=32]`）。
- `cell_view_block`：视线穿透代价，landform 基值加 vegetation 附加值
  （`TROPICAL_RAINFOREST` +14 / `TEMPERATE_CONIFER` +10 / 草本 +1 / 水面 0），
  钳到 `[3, 60]`。

两张 256 项查找表先展开、再逐格查表，避免在 per-cell 循环里做 Dictionary 查找
（与 `map_data` 的 `passable_sea_lut` 同套路）。

该函数**必须**同时支持从 AoS（`HexCell`）和 SoA（`PackedByteArray`）读取：它在
`bake_world` 末尾被调用，而 `map.init_soa_from_bake()` 要到 `bake_world` 返回之后
才跑，此时 SoA 仍是空的。后续从 `solve()` 懒补烘时 SoA 已就位，走更快的一路。

## 解算模型

多源 Dijkstra，整数代价：

- 源 = 玩家国家的全部领土格（`country_slot_arr[i] == player_slot`），初始预算
  `BASE_BUDGET(42) + cell_view_height[src]`。
- 源还包括玩家自己的活动部队格（来自已提交的 Military render snapshot），初始预算
  `MILITARY_BASE_BUDGET(24) + floor(cell_view_height[src] / 2)`。该预算上限低于城市源，
  所以部队能提供移动的小范围视野，却不会替代城市的远距观察。
- 扩散到邻格扣 `cell_view_block[nb]`，预算仍 ≥ 0 则该格可见。取「剩余预算最大」
  的路径，于是站在山上看得远、穿密林看得近。平原 `view_block = 10`，所以平地上
  大约看 4 格。
- **领土一环保底**：Dijkstra 之后，每个源的六邻接强制 `visible = 1`。
  开拓后邻格「只被柔边照亮、Inspector 仍未探索」的主因是 `country_slot`
  镜像时序：native CLAIM 已生效，但 `MapData.country_slot_arr` 仍是 CoW 旧
  缓冲时视野源集会缺新领土。`sync_country_territory_to_map` 必须在
  `country_committed` → `refresh_country_visuals` 之前把权威刷进 MapData；
  一环保底再兜共边硬状态。
- 邻接用现有的 `map.neighbor_indices_packed()`（`idx*6+dir` 布局，东西 wrap、
  南北硬边界）。
- 预算是有界小整数（≤ `BASE_BUDGET + MAX_VIEW_HEIGHT`），所以用 **bucket queue**
  从高预算向低预算扫描，不需要二叉堆。

**bucket 必须用 `Array` 而不是 `PackedInt32Array`。** `PackedInt32Array` 是
写时复制的，`buckets[b].append(i)` 会改到一份临时副本、原桶保持为空，可见集会
恒为空且不报任何错。`vision_solver_test.gd` 覆盖了这个回归。

`explored |= visible` 单调累积，永不清零。

比逐格 LOS 光线步进便宜两个数量级，视觉上足够。真需要精确遮挡时，后续可以离线
预烘每格可视集 CSR，`VisionSolver` 的对外接口不变。

## 知识度 k 与 enum_lut.a

`fog_k = 0.5 * blur(explored) + 0.5 * blur(visible)`，量化到 `0..255`：

```
k = 0    未探索
k = 128  已探索、当前不可见
k = 255  完全可见
中间值   blur 产生的柔化过渡带
```

blur 是 hex 邻域 box blur（自身权重 2、六邻各 1，图边缺失的邻居不计入分母，
避免南北极行被虚假拉向 0），迭代 `BLUR_ITERATIONS = 2`。**迭代数不能降到 2 以下**：
迷雾 shader 的噪声域扭曲最多位移 1 个 hex，而主地形早退要求「完全未探索」，
靠这 2 环柔化留出安全边界。

k 存进 **`enum_lut` 的 A 通道**，而不是新开一张 `fog_lut`。主地形本就无条件采样
`enum_lut` 且只用了 rgb，所以灰化与早退是**零新增 texture sample**——`_cell_id` 和
`cell_lut_uv()` 都已经算过，只是多读一个已有采样的第四分量。

渲染时 `FogOfWarLayer` 还会复用 terrain-index bake 的 RG8 邻格索引与 R8 边界距离，
只在边界带读取一次副格 `enum_lut.a` 并混合显示用的 `k`。距离场在 `0.90 hex`
中心距差饱和，默认宽度 `0.84`，并按桌面/移动 LOW、MID、HIGH 使用与地表一致的
质量缩放和 `fwidth()` 内层抗锯齿。它不回写 `fog_k_arr`，不改变 Inspector/交互的
主格知识状态；纹理缺失时直接恢复硬主格。

天气云使用同一边界权重混合 `weather_lut` 的 intensity/cloud/vapor，并用同一平滑
`k` 屏蔽实时天气；离散 weather type 与降水类别仍取主格。边界数据包含水陆邻格，
因此云和战争迷雾可跨海岸连续；地表 Shader 另做水陆域拒绝，海岸材质不会互相渗漏。

代价是迷雾值被绑进了 `enum_lut` 的日刷节奏：`encode_cell_luts()`（C++）和
`map_baker.gd` 的 GDScript fallback **两条打包路径都必须带上当前 `fog_k`**，
漏一条就会在该路径生效时闪回全亮。缓解办法是两条路径读同一个
`map.fog_k_arr`，不存在第二份真源。

反过来，**解算之前必须一个字节都不传**。`fog_k_arr` 的长度不能当"有值"的判据：
`init_soa_from_bake()` 会把它分配成 n 个 0，而 0 正是"未探索"的合法取值，两种状态
在字节层面无法区分。所以判据是显式的 `MapData.fog_solved`（`VisionSolver.solve()` /
`mark_all_visible()` 置位，`rebuild_soa_from_cells()` 清位）；为假时 `bake_cell_luts`
传空数组，两条路径都落到"A 恒为 255"的全知默认。这与 `fog_state()` 在数组未初始化时
返回 `FOG_VISIBLE` 是同一条原则——**没解算过就当全知，绝不当全黑**，否则任何早于首次
solve 的 LUT 重烘都会把整张地图刷成未探索。LUT 首烘推迟到 `bind_map_data` 之后
（见 `docs/architecture/current-state.md`）时就踩过这个坑：`enum_lut.a` 均值从 255 掉到 0。

视野变化时不能等 `DynamicVisualAtlasUploadSystem` 的日刷——它在 `dirty_count == 0`
时会 early-return，而视野变化不体现在 climate/weather 的 dirty mask 上。所以
宿主优先将视野变格并入待绘制的每日地图。单独的视野变化由 `refresh_country_visuals()`
调用 `MapBaker.refresh_cell_luts_daily()` 重烘。保存时由宿主同步已发布视野和建筑情报，
再由存档服务采集建筑情报。

## 渲染层次

国界材质、开拓路径及落地／人口／扩建的瞬态反馈见
[地图活动美术](../map-activity-art.md)。它们只消费已提交回执与可见情报，
不改变本文件的视野语义、国界拓扑或 PKFG 保存契约。

完整 z 序（`top_level = true` 的 `Node2D` 挂在 `WorldRoot` 下）：

| z_index | 层 | 说明 |
| --- | --- | --- |
| 0 | `WorldQuad` / `SeasonTransitionQuad` | 主地形 `world_map.gdshader` |
| 4 | `WeatherLayer` | 云层、雨雪幕、云影、粒子 |
| 5 | `DataOverlayLayer` | 玩家信息遮罩 |
| 6 | `CountryBorderLayer` | 国界 ribbon mesh |
| 10 | `CellHighlight` | 选中框 |
| 12 | `FogOfWarLayer` | 迷雾厚云 |

迷雾必须在最上层：未探索区要连天气云、国界线和选中框一起盖住。

军事图层（`MilitaryMapLayers`，`z_as_relative=false`）插在其间，全部低于迷雾 z12：
5 `MilitaryOccupationLayer`（占领斜纹，与 `DataOverlayLayer` 同 z）、6 `MilitaryAreaLayer`（与国界同 z）、
8 `MilitaryFrontLayer`、9 `MilitaryBattleLayer` / `MilitaryConvoyLayer`、10 `MilitaryArmyTokenLayer`（与
`CellHighlight` 同 z）、11 `MilitaryRouteLayer`。迷雾门控在 `MilitaryRenderFeed.apply_fog()` 与各层：迷雾开启
（`is_fog_of_war_enabled()` 且 `visible_arr` 非空）时外国部队、交战标记、车队只在 `visible` 格显示，己方部队
总显示；占领斜纹与战线不按迷雾过滤。军事图层只消费 `get_military_render_snapshot`，不写视野数组；
玩家自己的活动部队格已作为低预算移动源进入 `VisionSolver`。详见
[military-runtime.md](./military-runtime.md) §9 与 §7.1。

## 迷雾云的着色模型

迷雾层使用两张所有地图共用的 512×512、8 位图，在世界坐标里重复平铺。
它不做逐像素程序噪声，也不沿视线做体积积分。

| 图 | 通道 | 内容 |
| --- | --- | --- |
| `fog_cloud_shape.png` | R | 厚云覆盖。未探索区使用它，内部保持连续 |
| `fog_cloud_shape.png` | G | 浅云覆盖。已探索但没有视野的区域用它形成云块和云缝 |
| `fog_cloud_shape.png` | B | 高度，和厚云的云顶一致 |
| `fog_cloud_shape.png` | A | 边缘遮罩。厚云内部接近 0，只允许边缘被细节打断 |
| `fog_cloud_detail.png` | RGB | 可平铺的高频云纹 |

合成仍读取知识度 `k`：

- `k = 0`：未探索厚云，alpha 精确为 1。地形提前跳过的像素继续强制不透明。
- `k = 0.5`：浅云。云缝透出的是地形、植被和资源原有的灰色记忆。
- `k = 1`：当前可见，迷雾完全透明。

`fog_tileable_scale()` 把东西向一圈对齐到整数张图，避免环绕接缝错开。
细节滚动只移动云纹，不移动迷雾洞。战争迷雾不读取天气场。

除桌面 `visual_quality = 2` 外，每个像素只额外采样一次细节图。
桌面高画质再读取第二相位、一次边缘扰动和一次沿太阳方向的高度。
边缘扰动乘边缘遮罩，厚云内部不会被打穿。暗部随早晨转到黄昏。
手机、Web、桌面低档和中档只有昼夜颜色，没有自阴影。

`FogOfWarLayer._desktop_high_detail()` 只在非手机、非 Web 且画质为 2 时定义
`PK_FOG_DESKTOP_HIGH`。不能用 `fog_quality >= 3` 代替，移动高档也可能得到较高的内部档。
`cloud_scale`、`cloud_exposure` 等旧参数不再决定云形。

纹理由 `tools/art/generate_fog_cloud_textures.py` 生成。大云团会在大地图上周期性重复。

## 国界线

**国界必须走几何，不能在 shader 里对 `map_index_atlas` 做邻域 edge detect。**
`map_index_atlas.GB` 现在保存无 Dither 的权威硬主索引，但它仍是逐像素栅格，
用邻域 edge detect 会继承图集分辨率、地形 warp 和边界场的视觉采样策略，不能作为
国家拓扑的真源。移动端的 Bayer DitherUV 仅在地形/迷雾/天气 shader 中根据独立
主/副边界纹理选择视觉 cell，不会写回 atlas。国界边数很少（60×40 地图最多 7200
条，实际通常几十到几百条），一次性烘一张 `ArrayMesh` 完全不是负担。

每个「归属与邻格不同」的 hex 边，由**拥有该格的一侧**生成一条朝本格内侧的 ribbon。
两个相邻国家各出一条，国界线上自然形成「深色分隔线 + 两侧国色带」；国家 vs
无主地/图边只出一条。这样既避免了去重时选哪一侧的歧义，也免费得到双色国界。

ribbon 按 `RIBBON_WIDTH_RATIO(0.62) × hex_size` 烘死，实际线宽由 shader 的
`border_world_width` uniform 裁出，因此**相机缩放只推 uniform、不重建 mesh**。
wrap 时复制 `-period / 0 / +period` 三份，与 `_build_quad_mesh` 一致。

### ribbon 几何：内缩梯形，不是平行四边形

凸多边形向内偏移 `d` 时每条边会**变短**——六边形每端缩 `d·tan30°`。所以：

- 外侧两点落在偏移后的外轮廓上：沿边各**加长** `bleed·tan30°`；
- 内侧两点沿边各**收短** `ribbon_width·tan30°`。

两侧都是凸多边形的正确偏移，于是相邻两条 ribbon 在角点处顶点重合，围成的环
既没有缝也没有交叉。

> 早期版本把四个顶点**全部沿边向外延伸**（本意是 miter，方向反了），每条边都越过
> 两端角点，相邻两条在角外交叉——放大后是肉眼可见的 X。原有断言只数边数和顶点数，
> 全部照过。`country_border_mesh_test.gd` 现在直接检查外缘端点：6 条边共 12 个端点，
> 去重后必须正好剩 6 个。

外侧额外留 `OUTER_BLEED_RATIO(0.18) × ribbon_width` 的余量，纯粹是为了让线的
**外缘**也落在三角形内部、能被 `fwidth` 抗锯齿。没有这条余量时外缘正好压在三角形
边界上，拉近后是一条硬锯齿。

### 顶点属性用世界单位

`UV.x` = 沿边距起点角的距离，`UV.y` = 距国界线的垂距（外侧为负）。**存世界单位而
不是归一化 0..1**：两者都是位置的线性函数，在梯形拆成的两个三角形里插值都精确；
归一化后的 `UV.x` 在梯形里会沿对角线出现折痕。`COLOR.rgb` 是国色，`COLOR.a` 是
per-edge 噪声种子（不是透明度）。

### 线宽策略

屏幕线宽**不做恒定**：恒定宽度在拉近后是一根压在巨大 hex 上的发丝，显得廉价。

```
screen = clamp(border_screen_width × zoom^border_width_zoom_exp, min, max)
world  = screen / zoom
```

默认 `3.6 px × zoom^0.42`，夹在 `[2.0, 9.0]` px。指数 0 退化为屏幕恒定、1 为世界
恒定。`ribbon_world_width` 必须能容纳最小 zoom 下换算出的世界线宽，否则线会被
ribbon 的内边界截断。

### 断面结构

从国界线往本格内侧：`[深色外套 casing] [国色带] [向内柔化收尾]`。相邻两国各画一条，
共享边上就是「色A | 双份深色 | 色B」。**深色外套是这条线能压住任何地形底色的原因**
——没有它，金色线落在黄绿色地表上会糊掉。默认外套占线宽 42%，国色带带 1.12 的
亮度增益。

国色：`NativeCountryRuntime` 不存颜色，由 slot 经黄金比 hue 派生（与
`data_overlay.gdshader` 的 `categorical_color` 同思路），玩家国家固定为一个高辨识
度色。`country_color()` 是 slot 的纯函数，`country_border_mesh_test.gd` 对此有断言。

## 主地形早退（默认关闭的性能实验）

`fog_early_out_enabled` 默认 **false**。开启时，`fog_k` 低于阈值的像素直接输出
`fog_unexplored_color` 并跳过整条陆地/水体/BRDF/hillshade 管线。

### 烘焙云下固定关闭

早退要求迷雾在该处输出与位置无关的常量色。现在每个画质都采样同一张有空间变化的
烘焙云，并乘昼夜颜色，所以 `FogOfWarLayer.supports_terrain_early_out()` 固定返回 false。
`HexRenderer._effective_fog_early_out()` 仍与地形请求取与，但结果恒为关闭。

### 其余约束

- **净收益取决于厚云是否真的比被跳过的地形便宜。** 省下的屏幕面积现在由迷雾层
  来画。当前烘焙云仍按位置和昼夜变化，不能用一块常量色代替，所以早退保持关闭。
- **`canvas_item` 的 fragment 禁用 `return`**，只能把整个 fragment 体包进 `if` 块。
- **编译器可能把分支内的无副作用采样提升到分支外**做延迟隐藏。分支体足够大时
  不会全提，但这属于不能假设、必须实测的范畴。

因此开关仍保留在地形材质上，但迷雾层当前拒绝放行。重新开启前，必须先让未探索
迷雾在早退区域内输出常量色，并用 GPU A/B 覆盖开局和后期两种画面。无头环境测不出这一项。

## 动态信息屏蔽

`weather_overlay.gdshader` 与 `weather_cell_curtain.gdshader` 采 `enum_lut.a` 得到
可见度，把 alpha / intensity / cloud / precip / shadow / edge 全部乘上去，并对
完全不可见的格做 early-out。已探索但看不见的地方不该显示实时天气——这个信号对
「这是记忆中的旧信息」的表达力其实强于灰化本身。由 `fog_mask_enabled` uniform
统一开关，`HexRenderer._push_fog_uniforms()` 推送。

## UI 门控

`cell_inspector_view_model.build()` 按 `fog_state` 过滤页签并**跳过被过滤页签的
数据构建**（顺带省掉一次经济查询）：未探索返回占位模型；已探索只留 `geography`；
可见给全套。`game_ui_manager.show_cell_panel()` 据此决定是否调
`_set_inspector_trace_cell`——不可见格不该开经济追踪。

`InspectorPanel` 用页签集合的**签名比对**决定是否重建页签栏。早期的一次性
`_tabs_ready` 闩锁在这里是错的：同一个面板会在三态之间切换，页签集合会变。

## 玩家贸易门控

`fog_solved` 之前仍按全知处理，贸易不读 `visible`。解算之后，经济周期在 sample
日从 `MapData.visible_arr` 冻结一份 mask（与殖民报价同一真源，不写回视野）。
玩家开局国（`starting_country_slot`，生产路径为 slot 0）作为源或目的时，两端都
必须当前 `FOG_VISIBLE`；AI↔AI 不受玩家视野限制。已发运订单仍按出发契约完成。
未解算、调试关迷雾（`mark_all_visible`）或测试未调用
`capture_economy_trade_visibility(..., true)` 时保持旧行为。

## 存档

`cell_explored` 是单调累积的玩家进度，必须持久化，落在 PKSV 的 `pkfg` section
（`PKFogOfWar v1`）。`visible` 与 `fog_k` 是领土与地形的纯函数，不存，恢复后重算。
恢复顺序必须排在 PKCN 之后（解算读领土），细节见 `docs/architecture/development-guide.md`。

单调进度只能靠两道闸守住，因为一次视野解算失效就会被下一次自动存档写死：

- 写档（`_write_vision_provider`）：迷雾开启且玩家已有领土时 `explored` 必然非空
  （首都及其邻格一定被揭开）。全 0 只可能是本局视野从未解算成功，此时先重解一次，
  仍为空就以 `pkfg_vision_unsolved` 拒绝落盘，把上一份存档的进度留在磁盘上。
- 读档收尾（`finalize_save_restore_visuals`）：先按**存档的**
  `player_context.start_cell` 绑定玩家国家（读档重建世界重跑的新开局选点只作兜底），
  并把 native 领土重新 sync 进 `MapData.country_slot_arr` 再判定；两者不一致说明
  重建世界 ≠ 存档世界，以 `start_cell_drift` 失败。迷雾开启却绑不到玩家国家 slot 时
  直接失败，而不是交出一张「全部未探索」的地图继续跑；失败详情带
  `start_cell / mirror_slot / saved_start_cell / native`，用于区分世界漂移与镜像同步失败。

## 关闭路径

`fog_of_war_enabled` 总开关之外，还要求本局有 gameplay start context
（`_resolve_fog_of_war_enabled()` 检查 `gameplay_start_report().ok`）。调试 /
沙盒路径没有玩家国家、`country.default` 铺满全部陆地，若不豁免整张地图会被云盖死。

关闭时走 `VisionSolver.mark_all_visible()`：三个数组全部填满、`fog_k = 255`。
**消费点因此不需要各自再判一次总开关**——UI 门控与 `enum_lut.a` 只认这三个数组。

运行期开关统一走 `WorldRuntimeHost.set_fog_of_war_enabled()`：它改总开关、重跑
上下文门控、推渲染器 uniform，再触发一次 `refresh_country_visuals()`。GM 面板的
`visual.fog_of_war` 就挂在这个入口上，回读的是门控后的实际状态而不是请求值——
在没有正式对局上下文时打开它不会有任何效果，这是预期行为。

## 验证

- `tests/vision_solver_test.gd`：地形感知半径、`explored` 单调性、三态
  `fog_state`、迷雾关闭直通路径、bucket 回归。
- `tests/country_border_mesh_test.gd`：边数与拓扑、四顶点 ribbon、wrap 三份、
  国色纯函数性、无主地全透明，以及**相邻 ribbon 在角点重合**（X 伪影回归）。
- `tests/game_save_roundtrip_test.gd`：`explored_arr` 的存档往返哈希。
- shader 改动**无法用 `--headless` 验证**（dummy renderer 不编译 shader），必须在
  真实渲染驱动下加载一次材质。缺 uniform 声明、include 依赖不全这类错误只有这样
  才会暴露——`fog_of_war.gdshader` 接 `earth_daylight` 时漏声明 `tod_sun_dir`
  就是一个实例，headless 全绿而真机直接编译失败。
- `terrain_shader_variant_test.gd`、`overlay_edge_transition_shader_test.gd` 同时覆盖
  legacy 与 `MAP_VISUAL_TILED` 源码变体；真实渲染仍需检查普通 Tile 边、首尾 X 环绕边和
  Fog/Weather 连续性。
- 仿真侧回归看 `bd_dynamic_visual_atlas_lut_refresh_ms`（含整个 `encode_cell_luts`）
  与 `t_sus_ms` 的比值；迷雾层的全屏 fragment 成本只能在 GPU 侧量。

## 物理视野与科研资格（2026-08-25）

生产路径由 `configure_vision_research()` / `run_vision_research_pass()` 在 C++
执行 bucket-Dijkstra 和两轮六边形 blur；`VisionSolver` 保留一个验证周期作为
逐格 parity 回滚。物理视野是独立瞬态数组。关闭迷雾只把渲染
`visible/fog_k` 直通为全图，不改变物理视野、科研资格或 `explored`。

整日后台模式仍由主线程从已提交状态准备并复制输入，安装物理视野、探索与科研资格，
将新发现排入 D+1，再放行次日。画面使用已安装结果更新迷雾和国界。开局和读档即使没有
渲染器也会建立物理视野。读档重建可见性和科研资格，已入队的发现由存档继续交付。
后台交接的逐日对照见 [验证记录](../architecture/feature-status.md#每日计算后台交接与读档一致性2026-11-18)。

```text
eligible = owned_by_player
        OR (research.observe_visible_foreign AND physically_visible)
```

资格 mask 常驻原生内存。只有 0→1 的格扫描静态 CSR 与当前生物占领；
1→0 只清资格，不撤销证据。历史 `explored` 从不构成境外证据。完成
`tech.magnetic_navigation` 时，O(1) 完成位查询检测 capability 跃迁，只回填
当前物理视野中的境外格。

国家的 `country_committed` 有实际领土变化（`changed_cells > 0`）时，标记视野和国界待更新。
纯证据、税务或国库提交本身不触发全图工作。境外观察资格变化只更新视野。军队视野源或新探索格
变化也可触发视野解算。日常增量发布按 vision pass 给出的变化格更新地图 LUT。
Worker read-view 在 `full_snapshot_required` 时仍会整图修复 `country_slot_arr`，
但广播的 `changed_cells` 是真实 diff；主线程用帧预算执行
`refresh_country_visuals`，避免一次 CLAIM 把 `day_changed` / 50× 时钟拖死。

Country worker 读视图使用独立递增的发布游标，正式提交接续上一次发布，
包括研究预览或财政发布。仍在等待 peer 的领土计划只保留上一份已提交的
归属平面。正式提交按两份已提交的归属求差；主线程首读或后续轮询错过领土
补丁时，以完整归属平面补齐，再由同一条 `country_committed` 驱动国界刷新。

生产路径默认 `native_runtime_graph_mode=ACTIVE` 时，国家提交发生在
`advance_runtime_pulse()` 内，不经过 `CountryDailySystem`。此时必须由
`MapGenerator._dispatch_runtime_graph_country_committed()` 按 generation
watermark 补发同一条 `country_committed`，否则 Inspector 已显示归属、
`country_slot_arr` 已写入，国界 ribbon 却停在开拓前的 mesh。
广播前必须先 `sync_country_territory_to_map()`：native CLAIM 权威与
MapData CoW 镜像之间存在窗口，视野若读到旧 `country_slot_arr`，新领土
不会进源集，邻格只被迷雾柔边照亮却保持 `explored=0`。
`refresh_country_visuals` 入口再次 sync，作为第二道闸。

这道闸的取数必须与查询路径同源。COUNTRY worker 权威下同步 Country store 被冻结在
交接前的内容，`cell_country_snapshot()` 若直接拷贝它，既丢掉 worker 此后提交的每一次
CLAIM，又会把 Host read-view 刚打进 `country_slot_arr` 的正确平面整片覆盖回去。所以
它和 `country_slot_for_cell()` 一样 pin `country_asset_snapshot()`。否则 Inspector
（读 `country_query_runtime()` 的 committed 副本）显示新归属，而国界 ribbon 与视野源集
永远停在开局领土——开局之后新增的每一格都画不出边界。
`country_worker_territory_mirror_test.gd` 覆盖这个回归。
一次 pulse 可能跨过多个 country slice，所以最后一份 report 的
`changed_cells` 可能已被后续纯研究/税表提交覆盖为 0。
MapGenerator 在 generation 变化时不得用该字段提前拦截；`CountryFacade`
必须先消费原生事件流，并从 `CREATE_COUNTRY` / `TRANSFER_TERRITORY` /
`CLAIM_UNOWNED_TERRITORY` 事件归一化出非零 `changed_cells`，再决定是否广播。

## Save adapter boundary (2026-11-04)

PKFG v4 encoding/restoration now lives in `scripts/game/save_modules/vision_state.gd`.
The composition supplies only MapData, the intel cache/type bound, player slot, fog
setting and a refresh callback. The adapter still validates the entire intel payload
before assigning exploration; Country/Economy restore dependencies and final visibility
recalculation are unchanged. `resource_visual_layer_test.gd` exercises the registered
provider rather than private coordinator methods.
