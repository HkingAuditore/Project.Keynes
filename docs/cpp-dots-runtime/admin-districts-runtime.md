# 行政区划与共同市场运行时（Administrative Districts & Shared Markets）

## 目标与权威分层

国家领土由若干**行政区划（共同市场）**划分，将地理可达性、运河、河海运科技、时代演进、分区税制与国民经济统一到单一数据流：

1. **国家层权威（`NativeCountryRuntime` / PKCN v17）**：
   - 文件：`gdext/src/country_admin_district_solver.{h,cpp}`、`gdext/src/country_runtime_districts.cpp`、`gdext/src/country_runtime_state.h`、`gdext/src/country_runtime_persistence.cpp`、`gdext/src/country_ai_runtime.cpp`。
   - 每个国家持有 `AdminDistrict` 权威表（`district_id`、`country_slot`、`center_cell`、`tax_policy_id`、`name_override`）；首都自动作为受保护的第 1 个行政中心（不可手动撤销，迁都时自动跟随）。
   - 国家上限 `district_limit` 与通行代价半径 `district_radius_cost` 随时代基础值 + Modifier 统计量（`country.admin.district_limit_bonus` / `country.admin.district_radius_bonus`）成长。
   - 多源有界 Dijkstra 求解器使用**静态基线地形（排除季节雪与洪泛）+ 互反运河减半 + 当前河运/海运科技解锁的水体走廊**，仅允许穿行本国陆地与已解锁水体走廊（禁止借道外国或中立陆地）。重叠格按最短通行代价归属（谁近归谁），等距按 `district_id` 升序打破平手；超界或无覆盖领土保持为独立单格本地市场（`_cell_district_id[cell] == -1`）。
   - 治所地块失守或易主时自动解散对应区划并在当次重算中将残余本国地块就近并入其他可达区划或退回单格本地市场。
   - 区划税率复用现有 `_cell_tax_policies` intern 池，并在每次区划重算后确定性同步 `_cell_tax_policy_ids[cell] = district.tax_policy_id`（未覆盖格置 `0` 沿用国家默认税率）。
   - 冻结读视图 `CountryReadView::Snapshot` 向下游发布 `cell_district_id`、`district_center_cells`、`district_country_slots` 与 `district_topology_hash`。

2. **经济层 N:1 共同市场（`NativeEconomyRuntime` / PKEC v67 / ECP2 v66）**：
   - 文件：`gdext/src/economy_runtime_market_topology.cpp`、`gdext/src/economy_runtime_configuration_bootstrap.cpp`、`gdext/src/economy_runtime_country_epoch_capture.cpp`、`gdext/src/economy_runtime_population_audit.cpp`、`gdext/src/economy_runtime_production_queries.cpp`。
   - 同一行政区下属地块共享单一 `MarketStore` 槽位（`stock`、`price`、`demand_ema`、`last_shortage_q16`），而人口、建筑、岗位、自然资源储量、气候灾情与家族分支保持按地块（Cell）独立。
   - 当 `district_topology_hash` 发生变化时，`reconcile_market_topology()` 以确定性整数前缀差（人口权重优先、零人口均分）将旧市场库存精确拆到 cell 再合入新市场，保证任意合/拆迁移满足 `goods_error == 0`、`money_error == 0`、`population_error == 0`。
   - 共同市场内所有存活商人按 `_market_merchant_offsets[market]` CSR 共同持股经营：零售收入与出口货款按商人人口权重分摊，原料采购与进口扣款按商人资金权重分摊。
   - `building_production` 与 `household_preparation` 在存在 N:1 共同市场时按 `market` 分组切片并行执行，消除共享 `MarketStore` 写竞争并保持 worker 与 scalar state hash 逐位一致。

3. **跨市场多门户贸易（Trade V2）**：
   - 文件：`gdext/src/economy_runtime_water.cpp`、`gdext/src/economy_runtime_trade_planning.cpp`、`gdext/src/economy_runtime_trade_scheduling.cpp`、`gdext/src/economy_runtime_trade_settlement.cpp`。
   - 同一共同市场内部不产生贸易信号与订单。
   - 跨市场寻路使用多源多目标门户 Dijkstra：起点集合为 `{source_anchor} U source_water_portals`，终点集合为 `{dest_anchor} U dest_water_portals`（零内陆换装成本），使内陆治所可直接借助同区沿海/沿河成员地块开展水路贸易；在途订单保留物理门户格，到货按当前 `cell_to_market[destination]` 入库并按 `cell_to_market[source]` 结款，跨拆合严格守恒。

4. **前台展示与玩家操作（只读已发布帧 + 命令白名单）**：
   - 玩家命令白名单：`country.admin.district.{add,remove,set_tax_default,set_tax_override,clear_tax_override,clear_tax_policy}`。
   - 政务面板：`AdminDistrictsWorkspace`（`politics -> districts`）管理全部区划与区划税制。
   - 地块详情：支持设/撤行政中心（悬停调用 `preview_admin_district` 地图实时高亮覆盖预览）与「前往政务编辑区划税收」跳转。
   - 地图叠加层：`OverlayMode.MODE.ADMIN_DISTRICTS` 按区划着色、标识治所、灰度区分未覆盖散地。
   - 经济卷宗：顶部 Scope 支持「全国 / 行政区划 / 单一地块」，「行政区划」章提供一级区划汇总 + 二级下属地块展开；税收页签「区划税率」替代原逐格地方特区视图。

## 自动化验证入口

- `Project/project-keynes/tests/country/country_admin_district_test.gd`
- `Project/project-keynes/tests/economy/economy_shared_market_test.gd`
- `Project/project-keynes/tests/economy/economy_trade_runtime_test.gd`
- `Project/project-keynes/tests/ui/tax_control_optimization_test.gd`
