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

### 为什么不做 raymarch

试过，撤了。俯视地图能看见的本来就只有云海的**顶面**；沿视线积分算出来的云内部
光路，屏幕上一点都体现不出来。而这个层在开局几乎铺满全屏，每像素几百次噪声换不到
对应的观感收益——实测出来的画面反而更差，因为步数被压到 9～16 之后到处是欠采样。

结论写在这里免得再走一遍：**全屏俯视云层使用分层 2.5D 密度场 + 少量质量探针，
不要做低步数体积积分。** 散射模型该给的东西，不积分也拿得到。

### 云影的世界空间连续性

`CloudShadowField` 的云形采样坐标必须由 `world_origin + world_uv * world_size` 得到，
不能在每个 cell 的局部 UV 上重新起算。云影场仍从当前 cell 的天气 LUT 读取覆盖度，
但天气 LUT 的云量和水汽不再直接按当前 cell 取整格值，而是根据世界坐标到当前及六个
hex 中心的距离做连续核插值；天气类型仍使用中心 cell，避免离散天气枚举在边界闪烁。
这样噪声纹理与云量遮罩都跨 cell 连续，圆柱东西向仍由同一套 wrap 坐标处理。

运行中的 `HexRenderer` 仍允许远程 Inspector 修改数值调参项；运行期会持续变化的材质、
光照配置和装饰资源引用使用 `@export_storage` 保存但不暴露给 Inspector。Godot Remote
Inspector 对这类资源内 Packed 数组的序列化存在已知 Variant 解码问题，隐藏资源引用可
避免调试连接被动态 shader 参数刷坏，同时不影响运行期材质复制和绑定。

水面云影使用独立响应：直射遮蔽和天光遮蔽都按 `cloud_shadow_water_scale` 缩放，当前
生产默认值为 `0.58`；云影部分不再重复进入水面 `shadow floor`。陆地继续使用完整云影响应，
避免为了修海面而把陆地云影一起洗淡。

云影 field 的 `world_time` 每帧推进，field 重绘频率保持在显示刷新节奏；如果降到 20Hz，
形状噪声会出现“停住—跳一下”，即使 mask 数值本身没有刷新问题。

天气 LUT 的显示端点使用固定显示过渡时长，风 LUT 使用独立的 `wind_lerp` 过渡。天气云、
云影和谷雾的风向只负责有界平流，形态扭曲使用稳定世界空间轴，避免天气提交同时重置
云形、雾形和大气密度。

天气云的强弱由三层共同决定：天气场 `w.cloud` 控制云形覆盖和 alpha 增益，
`CloudLayerSample.density` 控制云体内部厚薄，WeatherProfile 的 `overlay_base_alpha`
提供天气类型的底幕。三者都经过显示端 remap；强云提高密度增益，弱云保持薄透，
`clear` 不产生底幕。

云影场的噪声采样和天气量遮罩都使用全局 `world_pos`。天气 LUT 的 cell id 只在由世界
坐标反算出的候选 hex 中心处读取，用于查表；最终云量由世界距离插值，不把最近 cell 的
离散边界直接作为云影边界。

云影形状拆成离线底图和运行时动态层：`cloud_shadow_base_rgba.res` 由
`tools/prebake_cloud_shadow_base.gd` 生成，只保存跨 cell 连续的宏观云团分布；
`cloud_noise_rgba.res` 作为动态细节，通过 `world_time` 驱动的 UV 平流叠加在底图上。
运行时不重新烘焙或上传底图，只重绘 field 的合成结果。

噪声相位由独立的 `world_time` 推进，不以 LUT 的 cell id 作为噪声种子；但 field 输出
仍是 `weather_mask × noise_shape`，所以 LUT 提交时最终云影会随 mask 重新组合。Y 轴噪声
坐标使用相对 `world_origin.y` 的世界距离，避免绝对世界 Y 穿过 0 时让 repeat UV 在赤道
折返，形成横向断裂。

`CloudShadowField` 的 `world_time` 由 HexRenderer 统一推送，与地形和天气 shader 共用同一
时间相位；云影 shader 直接按世界空间局地风 LUT 做平流，复用洋流的双相位方法：
24 秒周期、两相位错开半周期，以三角权重混合密度，在零权重时重置相位。风只乘
当前周期的有界时长，不能乘总运行时间，否则换风跳变会随运行时间放大。
不再维护全图共享的累计位移。新旧风 LUT 以 `weather_lerp` 在显示端混合，
不改变每日仿真的风场。这样不同风带可以显示不同方向，暂停/倍速仍与标准时间同步。

噪声 UV 的滚动速度由 `cloud_shadow_motion_speed` 和独立的
`cloud_shadow_uv_scroll_gain` 共同决定。后者用于抵消世界坐标归一化后过小的 UV 位移，
避免 field 每帧虽重绘、屏幕上却只在 LUT 提交时看见一次跳变。生产场景的
`motion_speed=0.03`、`world_scale=0.04` 使用 `uv_scroll_gain=16`，以保证 1× 时仍
能在几秒内观察到云影平流。

动态细节还会对主形状做实时域扭曲和中高频调制，并复用局地风方向做低幅度连续剪切，
效果类似洋流的平滑拉伸。边缘羽化参数范围为 `0..2`，超过 1 后仍会继续扩大密度
过渡区，而不是被归一化截断。
field 按质量等级读取世界空间局地风 LUT，并在低分辨率场上完成平流采样；额外成本只发生
在 512×256（移动端更低分辨率）的 field 上，不会在地形和水面每个屏幕像素重复执行。

天气云的中云、卷云和低雾也使用双相位局地风平流，速度倍率分别为 1.45、2.2、0.8。
卷云的拉丝方向保持固定，运动方向由局地风决定，避免换风时旋转整张世界坐标。
`CloudShadowField.wind_lut_changed` 经 HexRenderer 接到 `WeatherLayer.set_wind_luts`，
共享已上传的当前/上一份风 LUT，不重复扫描 MapData 或创建 GPU 纹理。天气云只读
当前和边界副格的风，并沿用天气量的显示插值权重；Web 裁剪分支也移除固定总时间漂移。
两套显示均不拥有仿真继续态或累计位移；仅缓存上一份已发布风纹理用于过渡。

云形和图层按 LOW/MID/HIGH 编译裁剪，切档重建材质并恢复 LUT 绑定。云影桌面
field 分辨率为128×64、256×128、512×256；移动/Web为128×64、192×96、256×128。
天气云低档主云、中档主云+卷云、高档三层云；移动/Web始终使用轻量梯度噪声。
高档光照用已有密度的屏幕导数，避免双相位下再重复四次云密度求值。预算与验证见
[云Shader分档验证](cloud-weather-shader-quality-2026-11-09.md)。

### deck / body / top 分层模型

`fog_sample_shape()` 从同一个连续宏观场派生三层，避免多张独立噪声贴片互相滑动：

| 层/环节 | 作用 | 实现 |
| --- | --- | --- |
| deck | 满迷雾区的低层托底，保证 `alpha=1` 时云缝仍是层云而非黑洞 | `veil + deck` |
| body | 中层主云体，负责大部分团块轮廓和明暗 | `body` |
| top | 高层云塔，提供受光白顶与晨昏暖色重点 | `top` |
| 自阴影 | 沿主光方向 2~3 次采前方云体质量，积分柔和光学厚度 | `fog_shadow_mass()` |
| 直射消光 | 双指数 Beer。单指数把阴影压成死黑，那是烟不是云 | `cloud_beer_ms()` |
| 多重散射回填 | 暗部的主要亮度来源，使用有理式厚尾衰减 | 主循环 |
| Powder | 迎光薄边因多重散射不足反而偏暗；纯 Beer 会把云缘算得过亮 | `cloud_powder()` |
| 银边 | 前向散射的**结果**，不是手动加的边缘亮度 | `cloud_phase()` |
| 3S 透射 | 薄云被背后的太阳点亮，云才「通透」而不是一块石膏 | `exp(-density·k)` |
| 色调映射 | 压缩 HDR 云顶，避免大面积直接 clamp 成纯白 | `fog_soft_tonemap()` |

原语在 `shaders/include/cloud_volume.gdshaderinc`（保留这个文件名：它装的是体积
散射模型，只是不含 march）。

**未探索区的遮挡由 deck 保证，视觉层次由 body/top、天空补光和多重散射共同承担。**
法线只负责有限的方向明暗，不能再主导整片云海。

### 形状：连续宏观场 + 高频侵蚀

主场使用 1/2、1、2、4 倍频的可平铺梯度噪声。低/中频形成连续宏观场；2/4 倍频以
小权重侵蚀阈值边缘，并另走低振幅细节法线，不能主导宏观坡向。`cover` 决定统一阈值：
满迷雾区阈值较低，形成连续 deck；边界处阈值升高，只留下破碎 body/top 云团。

q2 使用一层低幅域扭曲，q3 叠第二层。域扭曲只改变采样位置，不参与法线链式导数；
默认 `warp_amount=0.28`，q3 第二层系数 1.6。幅度再高会把云团拉成长卷曲流线，即使
法线很软也仍像液体大理石。默认 `cloud_scale=3.2`，在旧高度场 5.5 的巨型明暗墙与
2.5 的满屏细纹之间取中间尺度。

各频段使用不同线性漂移；2/4 倍频再叠小幅周期 wobble，使 octave 干涉关系随时间改变，
云团会缓慢翻卷、合并和分裂，而不是整张纹理刚性平移。wobble 不进入主法线。

### 走过的弯路：胞状噪声（已回退）

曾经判断「连续高度场从上方看永远是大理石纹，做不出云海那种一朵一朵的离散感」，于是
把形状换成胞状噪声试了两轮，最后按实际观感回退到连续梯度 FBM。**当前形状是低频
宏观 FBM + 小权重高频侵蚀，下面只是留个记录，免得再走一遍。**

两轮的结果：

- **Worley F1 —— 明确失败，别再回去。** 直觉上 F1（到最近特征点的距离）正好是
  「鼓包 + 缝网」，但 `F1 = min(各候选距离)` 在「哪个特征点最近」发生切换的 locus 上
  **梯度不连续**。每个胞边界都是一道折痕，整屏显出一张 Voronoi 多边形网：直线硬棱 +
  发光胞心，像裂冰或彩绘玻璃，比连续 FBM 更难看。
  换光滑的鼓包剖面**救不了** —— 折痕来自 `min()` 本身，不在剖面里。
- **metaball 求和 —— 数学上成立，观感上没被采纳。** 把每个特征点的光滑核
  `k(q)=(1-q)³`（`q=|p-c|²/R²`）**相加**而不是取 min：在 `q=1` 处值与一阶导同时为 0，
  于是处处 C1 连续、没有任何折痕，圆包重叠处柔和融合，且全程只用 `q=|v|²` 不需要
  sqrt。折痕问题确实解决了，但整体观感仍不如 FBM，遂回退。

如果以后再动这个方向，几条附带结论仍然有效：

- **胞状噪声的哈希不能用 `fract(sin(·))`。** 它相关性很强：用在**梯度**噪声里误差会被
  插值掩盖，但胞状噪声的哈希输出直接就是特征点**位置**，相关性会变成肉眼可见的成排
  鼓包和对角条纹。`sin()` 的精度还依赖 GPU 厂商。
- **层权重要强烈偏向第一层。** 各层等权会糊成一片均匀泡沫，一朵一朵的形就没了。
- **域扭曲幅度必须远小于一个胞。** 一格约等于一个包，位移超过一格就把胞结构打散，
  得到的又是流体涡纹。（FBM 则相反，需要接近一格的强扭曲才有走向。）
- **要垫底噪。** 胞场只负责"高低"，但未探索区必须完全不透明；没有底噪，包间低谷会
  被 `density` 阈值判成透明，迷雾上出现一个个窟窿。
- **层级阈值与 `shadow_absorb` 必须随场分布重调。** 胞场的高度差比 FBM 大得多，
  沿用窄窗口会让包心饱和成发光白核、把缝压成死黑。

### 坑一：高频梯度不能与宏观坡向等权进入法线

FBM 第 i 层贡献 `amp_i · noise(freq_i · p)`，斜率是 `amp_i · freq_i · dn`。标准参数
下 `amp = 0.5^(i+1)`、`freq = 2^i`，**`amp · freq` 是常数** —— 每个 octave 对梯度的
贡献一模一样，于是梯度被最高频完全主导，本质上就是白噪声。

直接拿它当法线，云会变成**一团揉皱的锡纸**：满屏硬边高光，暗面断崖式掉黑。

正确做法是把两个空间尺度拆开：

- `broad_grad` 只取 1/2、1 倍频，限制最大梯度后乘 `cloud_relief=0.28`，形成宽缓云丘；
- `detail_grad` 只取 2、4 倍频，保留较高空间频率但乘很小的
  `cloud_detail_relief=0.08`，形成低振幅锐利绒面；
- 禁止再乘 deck/body/top 三条窄 `smoothstep` 的解析坡度。三条导数会在每条层级
  等高线上造出尖脊，正是“大轮廓法线过锐”的来源。

最终 `N = normalize(vec3(-(broad_grad·cloud_relief +
detail_grad·cloud_detail_relief), 1))`。高频不是完全删除，而是与宏观坡向解耦。

法线只描述坡向，体积来自分层辐射：deck 以天光和多重散射为主、body 接受柔和直射并
带局部深度衰减、top 获得更强直射与更白反照率，最后按嵌套密度从下往上合成。三层共用
一套光照再只换 albedo，会退化成没有深度的浮雕纹，禁止恢复。

### 坑二：把云当不透明漫反射面 = 没有 GI

云的单次散射反照率≈1，光子在云里弹几十次才出来。所以：

- **背光面不会掉黑。** `light_wrap` 要给足（默认 1.0），硬 `N·L` 是固体的行为。
- **暗部亮度主要来自多重散射回填**（`bounce`），不是环境光。这一项刻意**不吃
  `N·L`** —— 邻近云体的二次照明与局部法线基本无关。少了它就是「仿佛没有 GI」的
  石头感。
- **低层不是黑的。** `valley_sky` 是天空遮蔽的下限（默认 0.68）；压太低缝隙就全黑，而真实云谷
  还被四周的云壁照着。

三项（`direct + bounce + ambient`）之和调到让塔顶**刚好逼近白**：再低整片发灰，
再高会削平顶部的形状细节。

### 坑三：多重散射不服从指数衰减

这是「暗部 GI 对不上现实」的根因。指数衰减是 **Beer 定律**，描述的是单次散射的
直接透射。但云的单次散射反照率≈1，光子要弹几十次才出来 —— 这属于**扩散输运**，
衰减尾巴比指数厚得多。

用 `exp(-d)` 做多重散射回填，云会被画成不透光的石头；现实中云的暗面是**通透发亮**
的。改用有理式 `1/(1 + k·d)` 近似扩散衰减，暗部立刻透起来：

| 深度 d | `exp(-1.1·d)` | `1/(1+1.1·d)` |
|---|---|---|
| 0.5 | 0.58 | 0.65 |
| 1.0 | 0.33 | 0.48 |
| 1.5 | 0.19 | 0.38 |
| 2.0 | 0.11 | 0.31 |

差距随深度拉开 —— 越深的地方越是「石头 vs 云」的分野。

（`cloud_beer_ms` 的双指数是同一件事的另一种拟合：两个不同速率的指数叠加，就是在
用有限项去逼近这条厚尾。直射透射沿用它，MS 回填用有理式。）

### 坑三点五：暗部必须偏蓝

现实中云的暗面是**冷蓝**的，不是中性灰。原因是照明主导权随深度转移：

- 受光面：太阳直射，暖白。
- 深处：直射被挡光，剩下的主要照明是**天光** —— Rayleigh 散射，强烈偏蓝。

水滴本身是 Mie 散射，几乎不分波长，所以在云里弹来弹去的光不会变蓝；变蓝是因为它
随深度衰减后，天光的比重上来了。

所以 MS 回填的**颜色**要随 `ms_depth` 从主光色漂向天光色。整条 MS 都用主光色，
暗部就一路暖灰 —— 立刻假。

受光面暖白 + 暗面冷蓝的这一组冷暖对比，是云「看起来真」的一大半。

实现上 `shadow_tint` 先归一化到亮度 1，于是它**只改色相不改明度**；调色时不会一改
颜色就顺带把暗部整体压暗，两个自由度独立。

### 夜侧必须消费月光，但不能硬切整套光照

`EarthDaylight` 已经提供 `moon_dir` / `moon_col` / `moon_strength`，地形、水面、
植被全都经 `brdf.make_lighting_context` 消费。**雾层也必须消费**，否则会出现
「地形有月光、云一片漆黑」的割裂。

基础方向与色板仍与 brdf 同源，但雾层按高空散射需要做平滑合成：

- `moon_dir = -sun_dir`，仰角压到 `z ≤ 0.72`，午夜才读得出云脊的法线差。
- 日月方向近乎相反，不能直接向量插值；太阳与月亮分别计算法线漫反射和银边，再按各自
  连续强度相加。
- 只有阴影探针轴仍选一个主光方向；切换发生在方向性阴影几乎被暮光权重消隐的区域。
- 天空 SH 色板按 `sun_share` 连续混合月色/日色，午夜不会拿白昼太阳色染云。

#### 晨昏线使用高空云专属的宽过渡

地表 `EarthDaylight.local_day` 的过渡围绕几何日落，适合地面，却会把高空云的昼夜
边界画得过硬。雾层因此从同一个 `sun_dir.z` 派生更宽的 `cloud_day` 与
`sun_strength`：太阳落到地平线以下后，高空云仍继续收到散射光。

太阳和月亮分别计算 `N·L`、颜色和银边后再相加，不再用 `step()` 瞬间翻转整套光照。
阴影仍只选一个主轴，但在 `twilight` 区把光学厚度衰减到 28%，使轴切换不可见。该区
额外按 deck/body/top 权重加入 HDR 金橙散射并在最后统一 tone map：云塔与软边最暖，
低层只吃少量反射，避免形成整堵橙墙。

### 探针积分质量，不比较高度差

旧版用「前方高度 - 本地高度」制造投影，低频差值会放大成黑色沟槽。现在
`fog_shadow_mass()` 只返回前方 body/top 云体质量，2~3 点加权平均后形成光学厚度；
本地高层质量只用于软化遮挡，最终再经 `cloud_beer_ms()`。探针不计算导数，q2 每点
2 个频段，q3 每点 3 个频段。

### 覆盖度当阈值

覆盖度 `cover` 直接当噪声阈值用：未探索区阈值压到底 → 连成整片云甲板；过渡带阈值
抬高 → 只有噪声峰值冒得出来 → 破碎的孤立云团。**迷雾边界因此是参差的云缘而不是
一条渐变带**，且不需要额外的边缘处理。

### 明暗直接进颜色，不要归一化

曾经的写法是累积 premultiplied 辐射再除回覆盖度。**未探索区覆盖度恒为 1，除回去
等于把所有明暗变化一起除掉，屏幕上就是一整片灰。** 现在直接算颜色，alpha 单独走。

同理，`cloud_albedo` 必须接近白（0.97）。云是高反照率介质，暗部要由光照和自阴影
拉出来；把 albedo 压暗只会得到一块死板。`sun_gain` 调到让塔顶**刚好逼近白**——
再低整片发灰，再高会削平顶部的形状细节。

### 东西向环绕：所有噪声必须可平铺

地图东西向无限滚动，`fog_wrap_world_x()` 会把采样点折回一个周期内。普通噪声在周期
两端对不上，接缝处就是**一条肉眼可见的竖线**。

`cloud_grad_noise_tiled*()` 把晶格的 x 坐标对周期取模，于是噪声本身以该周期为周期。
前提是周期必须是**整数**格数，所以域缩放要先过 `fog_tileable_scale()`：把周期四舍
五入到 4 的整数倍格，再反解出修正后的缩放（改动幅度 < 1%，云团大小看不出变化）。
取 4 的倍数是为了让 1/2、1/4 频率的域扭曲层也落在整数格上——**域扭曲的子频率只能
取 2 的负幂**，否则接缝会从扭曲层回来。

代价：octave 之间不能再旋转（旋转破坏周期性），只能轴对齐倍频 + 每层常量偏移。
可能出现轻微的网格走向，靠域扭曲补偿。

`edge_warp`（打散 hex 轮廓的那层）同样要走可平铺噪声，否则接缝上的迷雾边界会错开。

### LOD 截断：噪声必须按屏幕足迹降频

缩小地图时高频 octave 的特征尺寸会掉到像素以下，直接采样等于对噪声做点采样，
屏幕上就是一片**沙砾状闪烁噪点**。`cloud_cumulus_fbm*()` 接一个 `lod_px`（一个屏幕
像素在噪声域里跨越的距离 = `fwidth(world) × 域缩放`），按 Nyquist 把跨不过一个像素
的 octave 平滑淡出，并同步缩小归一化分母。于是缩小时云自然收敛成柔和大团，而不是
锐化成噪点。

全部 octave 都被砍掉时（极端缩小）要收敛到噪声均值而不是 0，否则整层会突然跳成
另一种颜色。

**任何新增的程序化噪声层都要照做**，这是缩放地图上程序化噪声的通用约束，不是
迷雾特有的。

### 相函数必须掺各向同性底

单瓣 HG 在侧光 / 背光方向会掉到前向峰值的 1/30。俯视时视线近似朝上，散射角基本就
跟着太阳高度角走，直接用单瓣会让云在太阳一低的时候整片发黑。`cloud_phase()` 掺了
42% 的各向同性底——这不是为了好看作弊，而是**单次散射相函数本来就不该单独代表整朵
云**，真云的高阶散射早把方向性抹平了。

### TOD 光照

走 `earth_daylight.gdshaderinc` 的逐像素太阳/月亮方向和基础色板，与地形 / 水面 /
植被 / 天气云同源；雾层只针对高空可见性拓宽过渡。正午是冷白顶配蓝灰缝隙，晨昏是
柔和金橙散射，夜里回到冷蓝月光。

永昼（`day_night_enabled=false`）高度取当地当日正午：时角以 day_phase 驱动，太阳正午高度基线为
`max(8°, 90° - abs(当地纬度 - 当日赤纬))`，同纬度各经度高度相同，day_phase=0.25 为正午，0.0/0.5 为东西向低太阳；永昼不进入夜晚。
Shader 日相位默认为 `fract(0.25 + 2 × 年进度)`，每游戏年两轮，随日历倍速与暂停。
比例由 HexRenderer 的“永昼太阳”分组 `shader_days_per_game_year` 调整（默认2）；时钟使用累计年进度，支持小数比例跨年连续。
日内时角在 ±70° 内随 `day_phase` 浮动，太阳从偏东低位经过正午到偏西低位；其水平长度为
`cos(太阳高度)`，因此影子会在每个视觉日内扫过地图，影长仍由当地纬度与季节决定。
直射纬度上太阳竖直，极夜地区仍由 8° 下限保持永昼。地形、建筑、植被、云层和
调参入口为 HexRenderer 的“永昼太阳”Inspector 分组：`eternal_max_hour_angle_deg`（0–89°，默认70°）
和 `eternal_min_elevation_deg`（0–45°，默认10°）。renderer 转为弧度并同步主地形、拆分水面、
建筑、天气/迷雾、植被及其阴影和活动实例；shader include 内 uniform 默认值仅作未绑定时回退。
水面高光复用 `compute_eternal_visual_sun_dir`；GM 的显式 `tod_sun_dir` 覆盖优先，
开启昼夜时继续使用原有逐像素经纬度/时角计算。

include 要求调用方**在 include 之前**声明 `season_phase` / `day_phase` /
`axial_tilt_rad` / `tod_debug_*` / `tod_sun_dir`。漏掉任何一个都是 shader 编译期
失败，而 `--headless` 不建渲染设备、根本不编译 shader，所以这类错误只能在真实
渲染驱动下暴露。

夜侧由 deck 天光填充和多重散射保持可读，不再使用逐像素 `max()` 硬地板；后者会沿
晨昏线产生亮度折点。

深夜不能复用白昼级方向光：太阳消失后，质量自阴影只保留 16% 的厚度提示；月光漫反射
只有 18% 响应局部法线，直射增益为日光的 30%，月光银边也降为 16%。q3 天空 SH 只读
低频 `broad_grad`，不读细节法线，再用无方向性的冷灰月光填充补回可读性。夜间环境色
本身已经偏蓝，`shadow_tint` 只以 30% 权重叠加，避免双重染蓝成水下色。晨昏金色散射
继续保留，但密度权重与强度均低于旧版，不能在夜区外圈形成橙色硬环。

### 云体表现时钟

噪声演化不只移动采样 UV：`fog_grad_noise_tiled_evolve*()` 会让每个可平铺晶格角点的
梯度按不同速率和方向随时间旋转，主形状、域扭曲和自阴影读取同一演化场，因此云团会
原地生成、消散与重组；各 octave 的线性 drift 只负责其上的整体平流。

`FogOfWarLayer` 与 `WeatherLayer` 使用相同的 `_clock_speed_multiplier` /
`_clock_running` 接口。运行时 `_world_time += delta * speed_multiplier`，所以 x5/x20
会同步加快 octave 相对漂移和内部翻卷；暂停时按天气层既有语义保留 1x 真实时间的缓慢
大气运动，不让画面完全冻结。正式玩家路径由 `PlayerController ->
WorldRuntimeHost.on_speed_changed/on_clock_running_changed` 同时推给两层，debug
`main.gd` 也同步两层。禁止让迷雾层退回独立的真实时间计时。

### 质量分档

有效档 = `min(编译期 tier 上限, 运行时 fog_quality)`。编译期宏砍掉低端机的整段
代码，运行时 uniform 让桌面端低配也能降档。

| 档 | 内容 | 每像素噪声 octave |
| --- | --- | --- |
| q0 | 1 octave，无光照。纯色 + 一点起伏，最便宜 | 1 |
| q1 | 3 频段分层密度 + 平滑法线 + TOD。无域扭曲、无阴影探针 | 3 |
| q2 | 4 频段 + 1 层域扭曲 + 2 个质量探针 + Powder/银边/3S | 4 + 2 + 2×2 = 10 |
| q3 | 4 频段 + 2 层域扭曲 + 3 个质量探针 + 天空 SH | 4 + 4 + 3×3 = 17 |

LOD 截断会在缩小时进一步砍掉高频 octave，所以上表是放大时的上限。

q1 的存在意义只是给移动端中档兜底（编译期 tier 把上限卡在 q1）。
`FogOfWarLayer.set_visual_quality()` 把 `visual_quality` 的 0/1/2 映射到 q0/q2/q3：
桌面端要么便宜到 q0，要么就该拿到完整着色的 q2/q3，中间那档没有意义。编译期档位切换
（`set_mobile_quality_tier`）必须**重载 shader** 让 `#define` 生效，与 `WeatherLayer`
同套：只在 `OS.has_feature("mobile")` 时给源码前置 `#define`，桌面端拿未修改的源码
走 `PK_QUALITY_DESKTOP`。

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

### 只有 q0 才真的放行

早退的前提是迷雾层在该处输出一个**与地形无关的常量色**——地形被完全盖住，跳过才
不可见。q0 满足（纯色 + 起伏）；**q1 以上一旦接入 TOD 光照，颜色随位置和时间变化，
早退分支那块常量色就会露成一块死斑。** q1+ 更是连基础反照率都换成了 `cloud_albedo`
（接近白），与 `unexplored_color`（板岩灰）根本不是同一个量。

所以请求的 `early_out` 还要与迷雾层的实际档位取与：
`HexRenderer._effective_fog_early_out()` 调 `FogOfWarLayer.supports_terrain_early_out()`
（`effective_quality() <= 0`）。质量档或编译期 tier 一变就要重推这个 uniform。

这也意味着**早退与体积云是互斥的两条路线**：想要早退的性能收益，就得接受 q0 的
观感。默认配置选了观感。

### 其余约束

- **净收益取决于厚云是否真的比被跳过的地形便宜。** 省下的屏幕面积现在由迷雾层
  来画，如果厚云照抄 `weather_overlay` 那套三层云 + TOD 光照 + 4-tap 梯度，就是
  拆东墙补西墙。q0 刻意只用 1 octave FBM + 缓慢时间推进 + 一个冷灰色带。
  （q2+ 的 12~18 个 octave 大概率比被跳过的地形还贵，这是它不许早退的另一重理由。）
- **`canvas_item` 的 fragment 禁用 `return`**，只能把整个 fragment 体包进 `if` 块。
- **编译器可能把分支内的无副作用采样提升到分支外**做延迟隐藏。分支体足够大时
  不会全提，但这属于不能假设、必须实测的范畴。

因此它是可开关的独立开关，**必须靠 GPU 侧 A/B 实测决定是否开启**，覆盖开局
（约 99% 未探索）与后期（大部分已探索）两种极端。无头环境测不出这一项。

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
