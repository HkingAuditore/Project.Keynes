# 行政区划与共同市场运行时（Administrative Districts & Shared Markets）

## 目标与权威分层

国家领土由若干**行政区划（共同市场）**划分，将地理可达性、运河、河海运科技、时代演进、分区税制与国民经济统一到单一数据流：

1. **国家层权威（`NativeCountryRuntime` / PKCN v22）**：
   - 文件：`gdext/src/country_admin_district_solver.{h,cpp}`、`gdext/src/country_runtime_districts.cpp`、`gdext/src/country_runtime_state.h`、`gdext/src/country_runtime_persistence.cpp`、`gdext/src/country_ai_runtime.cpp`。
   - 每个国家持有 `AdminDistrict` 权威表（`district_id`、`country_slot`、`center_cell`、`tax_policy_id`、`name_override`）；首都自动作为受保护的第 1 个行政中心（不可手动撤销，也不可单独迁治）。玩家用 `COMMAND_MOVE_CAPITAL`（opcode 40，`country.capital.move`）把首都改到另一块本国陆地；该区保留编号、名称、税率及旧治所与原下属地块，仅裁剪超出新治所治理半径或与新治所失联的格子。目标格若已是其他治所，整条拒绝。
   - 国家上限 `district_limit` 与通行代价半径 `district_radius_cost` 随时代基础值 + Modifier 统计量（`country.admin.district_limit_bonus` / `country.admin.district_radius_bonus`）成长。
   - **持久化归属模型（Sticky Ownership）**：单源有界 Dijkstra 使用**静态基线地形（排除季节雪与洪泛）+ 互反运河减半 + 当前河运/海运科技解锁的水体走廊**，仅允许穿行本国陆地与已解锁水体走廊（禁止借道外国或中立陆地）。日常推进、科技/时代/运河更新、领土微调或读档时**绝不自动重算洗牌或抢占既有行政区地块**；仅按每个区治所的单源可达掩码裁剪硬失效成员（易主、所属区解散、超出本区治所治理半径或失联）。
   - **有效治理半径上升**：每日按已冻结的 Modifier 与科研后时代计算有效半径，并与每国上次处理值比较。只有数值实际上升时，才用多源 Dijkstra 把半径内尚未划区、未被玩家标记“保持独立”的本国非治所陆地并入最近既有行政区；不改写已有成员，不碰外国地、无主地、水体和治所，不扣国库。旧档首次只建立基线，不追认历史扩张；相同半径和缩圈不触发。日中使用 `max(有效半径, 上次已处理半径)` 作为粘性成员裁剪半径，命令或科研的临时重算不会提前裁掉成员；只有日终 `processed` 比较才决定扩张或缩圈。
   - **新设行政区首府**：自动吸收该新首府治理半径内尚未归属任何区的独立散地（`-1`），但**绝不抢占**已有行政区或玩家明确保持独立的地块。
   - **AI 国家**：由 `country_ai_core_districts.inc` 在思考周期自动将治理半径内的无主散地划入已有行政区（绝不抢占已有区或玩家明确保持独立的地块），剩余超出所有现有治所半径的散地达到阈值后再择优设新治所。
   - **迁治 / 迁都**：保留原行政区的下属地块（含旧治所格本身），仅裁剪超出新治所治理半径或与新治所失联的格子。
   - 治所地块失守或易主时自动解散对应区划，原下属地块退回独立单格本地市场（`_cell_district_id[cell] == -1`），不影响其他既有行政区。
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
   - 玩家命令白名单：`country.capital.move`，以及 `country.admin.district.{add,remove,move,rename,assign_cells,clear_cells,tax.set_default,tax.clear_default,tax.set_override,tax.clear_override,tax.clear_policy}`。
   - 政务面板：`AdminDistrictsWorkspace`（`politics -> districts`）管理全部区划与区划税制。
   - 地块详情：支持设/撤行政中心（悬停调用 `preview_admin_district` 地图实时高亮覆盖预览）与「前往政务编辑区划税收」跳转。
   - 地图叠加层：`OverlayMode.MODE.ADMIN_DISTRICTS` 按区划着色、标识治所、灰度区分未覆盖散地。
   - 经济卷宗：顶部 Scope 支持「全国 / 行政区划 / 单一地块」，「行政区划」章提供一级区划汇总 + 二级下属地块展开；税收页签「区划税率」替代原逐格地方特区视图。

## 自动化验证入口

- `Project/project-keynes/tests/country/country_admin_district_test.gd`
- `Project/project-keynes/tests/economy/economy_shared_market_test.gd`
- `Project/project-keynes/tests/economy/economy_trade_runtime_test.gd`
- `Project/project-keynes/tests/ui/tax_control_optimization_test.gd`

## 手动划界与独立意图(持久化成员表,PKCN v22+)

- **权威数据**:`NativeCountryRuntime::_cell_district_override`(非治所地块 → district_id,有序映射)、`_cell_admin_manual_release`(地块 → 当前主权国家槽,有序映射)、`_country_district_radii`(各国有效半径)、`_country_processed_district_radii` 与 `_admin_cash_spent_total`(兼容历史存档的行政支出累计)。后台执行器侧镜像为 `RuntimeCountryPodSnapshot` 的同名字段；状态哈希在存在成员、独立意图或已处理半径时混入。地块易主会清除旧主权上的独立意图；手动划回行政区也会清除它。
- **求解**:`solve_country_admin_districts_with_overrides` 为幂等的持久化归属调和（Sticky Reconcile）：每个行政区治所直属其区，其余成员按所属区治所的单源有界 Dijkstra 可达掩码（含已解锁水体走廊与互反运河）裁剪硬失效项；除有效半径严格上升触发的自动吸收外，未入表的本国非治所陆地保持独立散地（`-1`），不自动填满或抢占。所有命令与科研期间的临时重算均使用 `max(有效半径, 上次已处理半径)`，避免把当天尚未到日终比较的粘性成员误裁掉。
- **命令**:opcode `38` 划入一格(`cell`、`aux = district_id`),opcode `39` 将一格登记为独立散地(`cell`)。合法性由 `admin_district_check_assignment` / `admin_district_check_release` 判定（己方陆地、非治所；划入还要求目标区存在且在**目标首府**单源治理半径内，不要求陆地相邻，天然支持跨已解锁水域）。尚未划区的合法本国陆地在首次 CLEAR 时登记独立意图，重复 CLEAR 返回 NOOP；水体、外国地、治所和无效锁定拒绝。参考路径与后台执行器路径共用。`ADMIN_DISTRICT_BOUNDARY_CHANGE_COST = 0`（免费调整）。
- **失效**:领土易主、所属区撤销、地块成为治所、日终确认超出所属区治所治理半径或与治所失联（含跨水/运河变化导致超界）；迁治/迁都时保留原区成员（含旧治所）并仅裁剪超出新治所半径或失联的格子。独立意图随领土易主、成为治所或成为水体而清除；已失效的独立意图不阻挡后续合法划入。
- **存档与检查点**:PKCN v22 保存有序 `manual_release` 映射、有效半径向量和已处理半径向量。生产 PKSR 外层仍使用 `CountryCoreCheckpoint` / CPD2 ABI 2（schema 22），其内部携带 canonical PKCN v22；Worker 的 `RuntimeCountryPodSaveSection` 为 ABI 4，兼容 ABI 3。读档校验完整后才安装；旧档首次日结只建立 `processed` 基线，不追认历史扩张。
- **Economy 守恒**:`CountryReadView::audit_total_cash()` = `total_cash()` + 行政支出累计,货币审计用它采样开账与结账现金，兼容历史存档与未来费用配置。
- **前台读取**:`get_country_districts_snapshot` 每区 `locked_cells`,`get_world_district_overlay_snapshot.locked_cells` / `manual_release_cells`,以及只读预览 `preview_cell_assignment` 的 `legal_frontier` / `legal_release_cells` / `manual_release_cells`。边界栏的“保持独立”模式只按后台候选着色和提示，不自行判断归属。
- **自动化验证**:`gdext/tests/country_admin_district_assignment_test.cpp`、`gdext/tests/country_admin_district_auto_expand_test.cpp`、`tests/country/country_district_assignment_test.gd`、`tests/country/country_district_assignment_worker_test.gd`、`tests/economy/economy_shared_market_test.gd`、`tests/ui/district_boundary_routes_test.gd`。
