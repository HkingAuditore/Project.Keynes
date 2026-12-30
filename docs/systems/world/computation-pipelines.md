# 地图生成与渲染数据交接

静态地理科研信号在地图 SoA 装配后生成。`terrain_gen.gd` 将逐格 `terrain_arr` 作为 `terrain` 传给 `run_research_signal_generation_pass`，长度必须等于格数。陆格的 `landform.oasis` 以生成时的 `TerrainType.TERRAIN.OASIS`（23）为准，包含无河的湖畔绿洲。资源追加阶段沿用已有信号。

河谷和可见水面使用同一河网、两套尺度。地形基线 `hm_size` 仍按原笔宽计算侵蚀和地形高度。分块地表按每层的世界范围和纹素密度重新栅格化河道，水面基准半径为 `max(0.14, 0.014 × hex_size / step_x)`，再乘逐段流量系数与端点渐隐。岸带截断距离为目标纹理的 2.8 个纹素，不随基线与分块的分辨率比放大。单图路径在编码 `height_tex.B` 前用相同水面尺度计算显示层。实际分块数和有效密度见启动日志 `visual tile layout`，合并后的纹理尺寸见 `visual tiles.logical_size`。

PKAUTH v3 的标定水系模式先识别海洋连通区，将隔离的底图水格作为湖泊排水根。Priority-Flood 只从指定下游进入受约束的格子，遍历不完整表示存在环路，整次生成失败。河源信号沿父图逆序汇集，径流量、河宽、河岸生态仍由原生汇水计算产生。该模式跳过自动洼地成湖、额外支流生成和邻湖改接。未传 `river_guides` 的地图沿用原有判定。

作者地图指定的内流终点是 Priority-Flood 的附加排水根，不参与海洋连通性播种。原生 post_base 沿父图传播内流归属，内流格采用干流与源头汇水阈值的较小值，到达终点的连续河段至少两格。终点的 `hydro_parent_arr` 和 `river_downstream_arr` 均为 -1。生成和读包回填时，烘焙缓存把内陆河格的这种双终止记为 `PK_INLAND_RIVER_END`，河流距离场在此收尾，跳过邻河搜索和河口延伸。文件契约见[作者地图管线](authored-map-pipeline.md)。

本页记录像素归属数据的生成与消费。地图生成入口和相关测试见[模块地图](../architecture/module-map.md)，地形光照见[地形 GI 烘焙](terrain-gi-bake.md)。

| 阶段 | 产出与所有者 | 释放时机 |
|---|---|---|
| 原生地形索引 | `world_ext_bake_section_terrain_index.inc` 提供 `pixel_to_cell_index` 和按格反查的 CSR | 原生报告由烘焙调用方持有至解包结束 |
| 像素归属发布 | `WorldData.publish_pixel_lookup_indices()` 发布有符号 64 位格号与存在位。Web 标准输入额外保留一份写时复制的 32 位索引和逐格对象引用 | `retire_pixel_object_lookup()` 释放对象引用和临时索引，保留数值列 |
| 地表纹理 | `MapBaker.bake_world()` 等待单块地表或兜底上传 | Web 非瓦片路径释放程序高度基线和原始扭曲字节。瓦片增量重烘仍保留基线 |
| 风与洋流 | `physical_solve_baker.gd` 在首次光栅化时按地图、世界和尺寸缓存 32 位索引 | 同一次烘焙的后续光栅化共用，重新烘焙时清空 |
| 海陆覆盖 | `terrain_coverage_mesh.gd` 用当前格子地形建立逐格水域标记，再以像素索引展开 | 构造网格后释放临时掩码 |

只有输入长度等于像素数、各格对象存在且 `cell.index` 等于槽位、每个像素为 `-1` 或有效槽位时，才使用紧凑路径。`-1` 在此处表示无归属，覆盖网格按水域处理。非标准输入继续按对象发布，保留空格和非空但编号无效的区别，不把大编号截成 32 位。反向 CSR 列表在两条路径共用发布逻辑。

`pixel_lookup_size()` 可用于只检查行数。`compact_pixel_slots()` 与 `compact_pixel_cells()` 只供读取。兼容调用方访问 `pixel_to_cell_lookup` 时才展开对象表。整表替换会使数值快照失效。修改对象表元素或 `HexCell.index` 后仍须显式调用 `invalidate_pixel_owner_snapshot()`。不要用读取对象表的方式检查是否已释放，读取动作本身可能产生整张表。

这些数组属于渲染派生数据，不写入存档。回归入口为 `tests/rendering/terrain_draw_coverage_test.gd`、`tests/economy/resource_visual_native_test.gd`、`tests/world/terrain_index_edge_bake_test.gd` 与 `tests/rendering/ptt_gi_baker_test.gd`。日期和运行实测见[功能状态](../architecture/feature-status.md)。

## 地块描边与指针拾取

地形地表/水面/迷雾的边界扭曲场 `boundary_warp` 保持固定常量（`WARP_AMP = 0.4`、`WARP_HIGH_AMP_RATIO = 0.55`），与疆界/交互解耦。在 Godot 检查器中打开 `res://data/rendering/border_warp.tres`，可独立调整疆界、行政区、选中框与鼠标拾取的整体幅度、基础频率、细节频率倍数和细节幅度比；保存后重新启动游戏并生成地图生效。`WorldData.border_warp` 在创建时保存本次烘焙的只读参数，整图和分块共享这份快照；幅度为零时跳过疆界位移噪声和连通性修复，但地形 `boundary_warp` 保持不变。

地形索引 pass 分别烘焙地形 `boundary_warp_buffer`（固定参数）与疆界 `border_warp_buffer`（由 `border_warp_*` knobs 控制），仅对 `border_warp_buffer` 执行拓扑连通性修复：先将双频位移量化为 RG8，再以纹素中心的轴坐标为准，并行扫描每行的连续区段，按行序用并查集合并相邻区段（`gdext/src/bake_border_connectivity.h`）。当两个地块在四个角上交错时，用双线性插值的鞍点判断哪条对角线实际相连，保留细颈。同格保留最大分量，孤立纹素沿四邻逐层接回相邻主体，写回前校验量化后的实际归属。整圈栅格首尾相连，分块在含 halo 的工作区上按展开坐标处理，碰到工作区外沿的分量可能在区外相连，保守保留。修复以地块为单位，不合并不同地块，也不读取国家或行政区。诊断字段 `border_repaired_texels`、`border_unresolved_texels`、`border_repair_ms` 统计整个工作区（含 halo），不同块的数字不能直接作为去重后的地图面积。回归见 `terrain_index_edge_bake_test.gd` 和 `visual_tile_native_bake_test.gd`。

国界、选中和悬停共用独立的原分辨率 `border_warp`（由 `border_field.gd` 上传为独立 RG8 `Texture2DArray`：分块按地形 tile 布局寻址，整图取第 0 层）。地表上传时，`border_field.gd` 同步保留各层原始字节，每个物理纹素占 2 字节（GPU 显存与 CPU 拾取缓存各 2 字节）。鼠标事件按同一纹素中心和双线性权重采样，不回读 GPU。`HexUtils.display_cell_at` 将偏移加到世界坐标后再折回圆柱网格。缺少有效烘焙场时，拾取和描边一起退回规则网格。该映射只用于显示与玩家指针，模拟邻接、领土归属和存档不变。跨缝与凹角测试见 `tests/country/country_border_mesh_test.gd`。

国界将 offset 坐标划成 12×12 格的块。地图、拓扑、玩家颜色和烘焙场不变时，先比较已发布的归属数组，只有易主格及六邻格所在块需要重建。三个圆柱副本共用各块网格。烘焙模式下每个有主格提交一个四边形，两组六位掩码分别指示有效边和与他国共享的边。零掩码腹地只绘制随缩放渐隐的国色。边缘复用中心位移和周围四个采样近似局部距离，不维护全图距离纹理。每国从腹地格最多的块中选取靠近腹地中心的实格落字，视觉刷新时通过已发布的视野与国家摘要过滤国名。专题图显示时隐藏国名和填色。行政区常驻省界、悬停抬升与规划预览使用同一掩码和采样规则，抬升动画仅改变绘制变换。

拾取缓存上限默认桌面 24 MiB、移动 4 MiB、Web 2 MiB，可用 `--map-tile-pick-cache-mb=` 覆盖。分块布局按照含 gutter 的实际纹素数核算 `pick_cache_bytes`，同时计入峰值。超过 `pick_cache_cap` 时与地形一起降密度，整图回退也限制最长边。测试见 `tests/ui/visual_tile_layout_test.gd` 与 `tests/rendering/district_hover_geometry_test.gd`。

## 河道与弯岸

地表静态烘焙用 `emit_river_surface` 请求两字节临时像素。沿有向曲线累积世界弧长，插值顶点转角并乘横向有符号距离。河流几何种子的范围保持独立，表面相位额外覆盖湿岸和过滤足迹。单独刷新运河时跳过这份数据。

地表沿用 `edge_distance`。RG 储存次生格距离与沟谷深度。通常 BA 是水、湖邻域占比，满足 A ≤ B。内陆河段只在原占比均为零且两纹素内没有水域时使用 A > B 的保留范围。以字节坐标 (64, 191) 为圆心，极角随下游里程递增，半径大于 31 表示内弯，小于 31 表示外弯。海岸读取统一经 `visual_shore_fraction` 还原占比。旧图和无相位区域沿用中性岸带。桌面中高档在近景按时间推进顺流亮纹，移动精简档保留静态弯岸。

## 岩层、山崖与侵蚀沟壑

岩层继续复用陡坡感知的岩石材质，不增加采样器。着色器按连续高程生成岩唇与陡坎相位，陡坎使宏观法线更陡、粗糙度更高，岩唇则压平并轻提矿物色；相位受周期岩石纹理颗粒与沟槽扰动，距离使层厚不足数像素时整体淡出。该段位于陡坡 early-out 之后，平地和缓坡不执行 `fwidth`。法线扰动只进入实际着色法线，材质分类仍读取原烘焙法线，避免岩层反向扩大裸岩覆盖。

原生视觉瓦片烘焙在既有四向高程曲率上区分谷底与凸脊：内陆且有足够高差时，凹处增强 `edge_distance.g` 的沟谷遮蔽，凸脊削弱程序沟纹。几何法与分地形 relief 仍来自原有 `terrain_normal` / `terrain_relief` 字段，不写新纹理或存档，也不在运行期读取高度邻域。`tests/world/terrain_shader_variant_test.gd` 锁定陡坡 early-out、法线与粗糙度接线及全平台采样预算，`tests/ui/visual_tile_native_bake_test.gd` 锁定谷地遮蔽高于山脊和平原及烘焙确定性。

## 地物散布与道路占地

全图、协作加载和分块刷新通过 `shrub/cell_suitability.gd` 传入各形态的 `surface_response`。草、灌木、芦苇、岩块和碎石在候选点及四向 0.22 格处采样烘焙高度，根据坡度、凸凹、河岸距离改变接受率、簇大小和排序。地表输入缺失时沿用原散布规则。陆生石块与碎石独立于植被死亡阈值和阵风。位置评分和道路留白在原生与脚本两端使用相同公式。

`RoadNetworkLayer.road_geometry()` 每次发布完整的可见路网。成对的 `edge_cells`、`edge_offsets`、`edge_points` 和 `edge_half_widths` 给出带方向的世界坐标折线及路基半宽。折线两端恰好在格内道路中心，接缝上各点保持连续。按格反查的 `road_cell_offsets` 和 `road_cell_edges` 每行至多六条边。建筑规划在线程内使用所涉格的折线副本，植被依据候选点实际所在格与最近水平副本留白，商队按运输方向读取。无道路时允许省略反查列。由 `geometry_changed` 触发显示刷新，所有派生量均可由地图与已知情报重建。
