# 地图生成与渲染数据交接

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
