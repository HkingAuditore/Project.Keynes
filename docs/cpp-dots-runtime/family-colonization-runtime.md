# 家族远程开拓与领土扩张运行时

## 在途要人不是孤儿（2026-11-19）

载荷抽人时把随行要人的 `cohort_handle` 和职业 lane 清零（`extract_family_expedition_payload`），
人在途期间由载荷持有，**不参与本地市场、就业或日常人口循环**（见下文「在途载荷」）。
`PERSON_COMMIT` 第 1 阶段原先只看「家族有效 + cohort 有效 + 成员边存在」，于是这些人在
出发后的第一个 epoch 就被判为孤儿 `retire_person`：要人凭空消失，载荷留下死句柄，
PKEC 写出后读档在 `save_family_expedition_person_invalid` 处整份拒绝（玩家侧
`ecp2_restore_failed`，2026-11-19 三名玩家上报）。

约束：

- `cohort_handle == 0` 且出现在 `family_expedition_person_handles()` 里的人是在途，不是孤儿。
  `PERSON_COMMIT` 必须用 `person_in_expedition_transit` 放过他们，不得 retire。
- 其他权威仍可能 retire 在途要人（家族解散、家族零人口）。`retire_person` 必须先调
  `drop_expedition_transit_person`：把该句柄从扁平 person lane 摘掉、递减所属载荷的
  `person_count`、并把其后所有载荷的 `person_begin` 左移一位，然后才释放 slot。
  句柄一旦过期就不可能再被 restore 接受，这是「死句柄 = 存档全灭」的唯一根治点。
- PKEC 写 `SAVE_SECTION_FAMILY_EXPEDITIONS` 时按实际 lane 长度夹紧 `person_count`，
  不信任缓存计数（旧实现越界读 `family_expedition_person_handles()`）。
- 读取侧对**已经写成死句柄**的旧存档降级：丢掉这条人物 lane 并在回执里回报
  `dropped_transit_persons`，因为载荷的 `people` / `funds` / 归因 lane 才是权威；
  `cohort_handle != 0` 或 `family_handle` 不匹配仍是硬错误（真不一致）。

验证：`family_colonization_runtime_test.gd -- --transit-person-only`
（出发 1 名要人 → 跑一天 → 要人 `get_notable_person_snapshot` 仍有效、
`get_family_notable_people` 仍给 `cell_indices == -1` → PKCN+PKEC 回读成功且 hash 相等）。

## 无家族移民队（2026-11-17）

开拓/迁移有两条互斥的派遣路：**家族分支**（原有）和**无家族移民队**（新增）。
两者共用报价、路线、开工包、载荷与抵达流程，区别只在"谁走"。

- 报价：`family_colonization_quotes` 以 `family_handle = 0` 表示移民队，`source_filter`
  之外每个可达出发城各一行，`maximum_population` = `anonymous_dispatchable_in_cell(source)`，
  另带 `caravan_populations`（该城全部无家族人口）供面板写「当地平民 X · 可移 Y」。
  指定了 `family_filter` 时不返回移民队行（家族入口不知道也不需要它）。
- 上限：**当地无家族人口可以整批迁走**（不再限制一半）。只有"还有人留下"时
  （`pool < cell_people`）才给商人队列保留最后一人——空格不需要商人，
  见 `rebuild_merchant_ranges` 的 `population > 0` 判断；军人
  （`profession_is_state_service_only`）不参与。移民队不做族裔筛选——族裔份额只对
  家族有意义，每条载荷自带原 cohort 的签名。抽离时非商人队列先抽、商人队列留到最后，
  才能精确控制剩余人数。
- 身份：队伍人数记在 `FamilyExpeditionStore.anonymous`，`population`（家族）为 0；
  `family_expedition_displayed_population` 与开工包/业主槽闸门一律用两者之和。
  落地**不建成员边**，移民只能是目标格的无家族人口，也不可能登记进 `family_ownerships`。
- 家族队不再自动随行平民：两条路彻底分开，家族行只搬族人。
- 目标格限容（`_family_max_per_cell`）只约束家族分支；移民队不占家族坑位，因此
  一座城可以先由移民队落脚、后由家族迁入。
- 存档：PKEC v65 的 `anonymous` 列承载移民队，`population` 允许为 0；
  `family_handle = 0` 通过 `save_family_expedition_family_handle_invalid` 校验，
  命令入口（`command_entry_valid`、存档 pending 校验）同样接受 `target_handle = 0`。
  玩家命令 `family.colonization.start` 要求显式提供整数 `family_handle`，其中 0
  代表无家族移民队。来源、目标、人数与报价令牌均为必填，报价匹配由原生 Economy 验证。
- 验证：`family_colonization_runtime_test.gd -- --caravan-only` 覆盖报价行、
  出发守恒、落地无家族、账本闭合。

## 派遣来源与筹备缩编（2026-11-10）

目标地块进入面板后，来源列表直接按出发地分组，再列当地家族；行身份是
`(source_cell, family_handle)`，同一家族的不同分支不能合并。读取全国报价的所有分页，
每个来源只补读当地家族摘要；家风与效果仍按实际悬停/选择懒加载。每日刷新复用行、
保留选择与滚动位置，不能用家族句柄单独恢复选择。紧凑视口为两栏保留至少 560
逻辑像素，极窄视口再上下排列；出发城市卡片不再作为选择家族的前置步骤。

PlayerTopBar 的派遣入口显示全国活动队伍数，经既有日刷新、命令回执和控制器绑定
更新。入口直接打开全国进行中列表；普通地块入口仍只看该目标。队伍详情自动选择
首队并保留玩家选择，直接显示状态、人数、物资总进度、旅途补给、开工建材、采购阻碍、
出发地/目的地与在途预计抵达日。PREPARING 的 due_day 是下次检查日，不作为抵达日期。
列表不再用固定比例伪造进度；阶段编号不进入玩家采购文案。

Economy 仍是唯一可变所有者。报价上限与筹备重验共用
`family_dispatchable_population_in_cell`：只计可抽离平民，并保留最后一名当地族人
与最后一名商人。筹备推进使用 `min(当前计划人数, 当前当地可派人数)`；人数减少时
重算开工包和采购缺口，并更新原有进度分母。只有可派人数为零才因人口原因终止。
已发出的采购先按既有续接完成；已成交物资保留托管，后续只补缩编后的缺口。
人口载荷始终按实际派出人数入账，不改变存档布局、国家财政通道、每日调度或所有权。

验证：`colonization_planner_context_test.gd`、`colonization_workbench_ui_test.gd`；
人数缩减定向用 `family_colonization_runtime_test.gd -- --population-shrink-only`。
完整旧套件的基线差异与渲染证据记录在架构 current-state 中。

## 权威边界

玩家只通过 `PlayerController` 的 `family.colonization.start/cancel` 提交意图。
`NativeEconomyRuntime` 拥有家族开拓队、冻结路线和在途人口载荷；
`NativeCountryRuntime` 只拥有领土；`EffectRuntime` 负责把抵达结算编排成
原生事务。无主目标仍是 Country priority 255 与 Economy priority 260 的双域
事务；本国目标只发 Economy `SETTLE_FAMILY_EXPEDITION`。UI 和 facade
均不直接写任何领域状态。

```text
ColonizationPlannerPanel
  -> PlayerController allowlist
  -> EconomyFacade
  -> FamilyExpeditionStore (PKEC)
  -> due min-heap
  -> Effect transaction (PKEF)
       -> 无主: CLAIM_UNOWNED_TERRITORY (PKCN) + SETTLE_FAMILY_EXPEDITION (PKEC)
       -> 本国: SETTLE_FAMILY_EXPEDITION (PKEC)
```

## 路线与报价

`start/cancel` 在空闲边界立即占用目标。开工包已完整时同一次调用抽离守恒人口与源地货物进入 `OUTBOUND`；绿地 `N >= 3` 且开工包不完整则写入 `EXPEDITION_PREPARING`，**不抽人、不抽货**，人留在源地继续生产缺货。冻结周期内改为写入 `_pending_commands`，由下一轮 `LEDGER_APPLY` 再占用或抽离。报价仍是只读预览。排队与筹备都占用 `(country,target)`，避免同一目标被点两次。若命令结算时人口不足、目标易主或路线失效，命令被拒绝并写回执，不让经济 fatal；已进入筹备的队伍在人口减少后先缩编，只有当地可派人数为零才因人口原因释放筹备。
报价直接消费经济运行时现有 packed 六邻接、逐格陆地 `passable`/`enter_cost`，以及同一套
水运门户 CSR。合法目标是当前可见、可通行的无主或本国陆地，且 `source != target`；外国格
与水体格返回 `colonization_target_invalid`，Country claim 仍拒绝 `_is_water`。报价字典带
`kind`：`colonize`（无主）或 `relocate`（本国）。目标查询只执行一次反向整数 Dijkstra，
然后遍历本国领土 cell CSR 与 cell-family CSR；不会扫描全体家族。距离、parent 和 heap
scratch 长期复用，generation stamp 避免每次清空全图数组，单次搜索最多扩展 8192 格。
本家族已在目标有成员时允许加强该分支；否则新分支受 `_family_max_per_cell`
（默认 8，一城只有几家）限制。

陆地路段必须可见，并且只经过本国或无主地块。海/湖走廊按开拓国 live 科技能力跳跃，
水体格不要求可见、不进入搜索堆；还原路线时再展开走廊格子供 UI 与累计成本使用。进入下一格的
成本计入总成本，默认速度为每日至少一点成本。河运把两端 `has_river` 的陆地边成本减半。
报价 token 绑定国家、家族、
源地、目标、拓扑 generation、国家 generation、视野 hash、路线 hash 与
目标侧开工包 identity。确认时 revision 改变会重算；路线 hash 相同可接受，
否则返回 `colonization_requote_required`。目标资源/科技变化返回
`colonization_kit_requote_required`。出发后路线、许可与开工建筑计划冻结，
抵达前不重寻路。

筹备期的本地采购按两条规则规划：建材按每个开工材料组的候选物资逐组配齐，
口粮、衣物和软工具则可以直接购买源地市场已有的现货。现货不因源地尚未具备
对应生产科技而被过滤；只有没有现货时，候选物资才要求源地具备生产能力。这样
市场中已经存在的野味、采集植物等库存可以进入远征队托管，而不会把“有货”误报
成“口粮 0%”。

## 筹备缺口的市场需求传导（2026-10-17）

`EPOCH_BEGIN` 在财政预算准备、研究采购需求冻结以及市场临时数组初始化后，
调用 `refresh_epoch_colonization_demand()`。只扫描活动 `PREPARING` 队伍，
以 `(country_handle, stable_id)` 稳定顺序分配同一国家的只读预算上限。
预算来自剩余国库现金，扣除本周期研究预算及尚未完成的 phase-1 采购金额；
这不是资金托管，不提交国家资产事务，真实采购仍需正常校验与付款。

需求预估复用开工包规划器的只读 `forecast_missing` 模式：按完整建筑意图、
食品池、衣着和工具组选择具体可达商品，先使用现货与已托管替代品，再把
每组剩余等效量分配给一个可达候选。不会把同一缺口复制到所有替代品。
完整目标账单减去已经付费托管及本队在途采购的物资，再按本地报价和共享
国库预算钳制；源地零库存也能产生需求。预估货物严禁写入真实 cargo 或用于出发。

待购量按 `(cell,good)` 与 `(market,good)` 两组排序稀疏行冻结，不创建全图商品矩阵。
一次性余额折为日需求：`ceil(待购量 / max(本周期天数, ceil(商品目标库存天数)))`。
每周期从当前队伍与托管重新计算，绝不把整包物资当成每日反复发生的消费。
出发、取消、可派人数为零或目标失效的队伍不再贡献下一周期需求；当前冻结周期的
观测遵守既有快照边界。恢复旧存档后同样在下次周期重建，不新增存档字段。

`epoch_procurement_demand_daily[_for_market]` 合并研究采购与上述开拓需求，
接入价格形成、商人库存/采购配额、进口目标与救济压力、建筑生产计划、
真实业主就业证据、投资缺口和上游派生需求传播。开拓需求本身不会写入
`business_demand_ema`、`realized_withdrawal_ema` 或实际销售/提货；真实成交
继续沿原有路径结算与审计。历史成交 EMA 仍按原规则衰减。

选中格的市场快照新增 `colonization_pending_demand`（一次性未购余额）与
`colonization_demand_daily`（折算日需求），按 `good_ids` 对齐，来自冻结周期。
`colonization_demand_runtime_test.gd` 验证零库存价格/库存/进口反馈、资金上限、
多队共用预算、替代品不重复、已购托管扣减、无虚构提货、取消清除、真实产出采购后
出发与待购量清零，以及 scalar/worker-task 一致性。
上游需求传播的 `seeded_good_stamp` 虽为 thread-local scratch，visit generation
却属于各 runtime；每次传播入口必须清零该 scratch，避免同进程新世界/恢复世界
复用 generation 后跳过真实需求种子。该重置不改变同一遍历内的按格去重。

## 守恒人口托管

`FamilyExpeditionStore` 是 generation-safe SoA，路线、累计成本、cohort 载荷和
重要人物句柄使用扁平 CSR。派遣人数满足 `1 <= population < branch_population`。
`PREPARING` 把意图人数记在 `population` 标量上，payload/cargo 保持为空，人不进开拓队 escrow。
抽取先按稳定顺序消费失业成员，不足部分按非失业 cohort 比例分配，最大余数
以 `(profession, ethnicity, cohort_handle)` 决定；不得抽走源地最后一个活着的
商人。商人保护若裁掉已分配名额，必须立即从剩余非商人成员回填，使实际抽离人数
仍等于命令人数；回填后仍不足则在改账本之前拒绝并写回执，不得把
`FamilyExpeditionStore.population` 留在请求人数、载荷 `people` 却更少。在途人口
审计与家族人口合计一律加总载荷 `people`，不信任可能过期的标量。抽离中途失败
必须把已扣的源地 cohort / 成员边 / 人物句柄滚回去，不能只 release 开拓队。
空闲出发会立即 `ensure_merchant_invariant` 并重建商人 CSR：抽离写入的
`_structural_touched_cells` 会在下一轮 `start_epoch` 被清空，不能再等到
`STRUCTURAL_COMMIT` 才补商人。同理，空闲边界的抽离、载荷还原和开工包配员都走
`clip_cell_employment_and_defer_reconcile(cell)`：先把该格每个 cohort 的
`owner_employed` / `employee_employed` 裁到 `owner + employee <= population`
（POD 账本导出 `validate_shape_and_values` 以 `cohort_employment_exceeds_population`
拒绝违例并让 worker fault），再把格子记入 `_deferred_population_reconcile_cells`；
`start_epoch`（`clear_epoch_metrics()`）把该列表**复制**进本轮 `_population_changed_cells`，
由 `STRUCTURAL_COMMIT` 按真实建筑填充重算就业，重算成功后才清空延迟列表；
这样 `start_epoch` 中途失败重试、再次清空 `_population_changed_cells` 时不会丢格子。`move_cohort_population` 不改来源 cohort 的就业 lane，
开工包配员从带着源地就业 lane 的载荷 cohort 抽人、并只抬高业主 lane，是 day 6885
worker fault 的来源。开工包落地按建筑转职时同样保留最后一名本地商人；
`rebuild_merchant_ranges` 若发现有人口格缺少活商人，先走同一套兜底修复，
只有修复失败才 fatal `merchant_invariant_broken:cell=`。所有比例运算复用原生
`mul_div_sat`，保留 population、funds、收入/支出 EMA、税与补贴归因、满意度、
残差、family cash claim 和就业归因；重要人物按 seed、expedition stable ID 与
person stable ID 确定性随行。

在途载荷计入经济人口、资金、货物和家族审计，但不参与本地市场、就业或日常人口
循环。空闲边界出发或返程会把 cohort 资金和开工包货物搬进/搬出开拓队 escrow。
下一轮 epoch 若仍复用上一收盘 totals 却 live 刷新 escrow，会把同一笔钱或货算两次或漏掉。
因此出发、落地、取消和返程会同时强制下一轮 opening/closing 全量审计；即使
漏设该标志，只要 live 开拓队人口、`expedition_funds` 或 `expedition_goods` 与上一收盘不一致，
opening 也会自动改走全量 scan。落地和返程只把同一载荷合并回真实 cohort / 源地市场，
不生成现金、物资、建筑或人口；绿地到达额外消耗 construction cargo 并插入已冻结的
家族建筑计划；只有 `_epoch_active` 时才把 construction sink 记入
`construction_goods_consumed`。开盘前的立即落地已经包含在下一次 opening baseline，不能
再从该轮 flow ledger 扣一次。冻结周期内落地只把新建筑组
追加到 `_buildings` 尾部，不得调用 `rebuild_building_role_storage` /
`rebuild_market_signals`：epoch 初冻结的 group 下标、生产 reserve 和市场信号 CSR
按 `(cell, good)` 排序，中途插入中间格会平移后续信号，活地图上货物守恒失败并把
日历钉在 `economy_day_barrier`。拓扑重建推迟到同轮 `BUILDING_COMMIT`（与
`commit_ready_construction` 同一边界）；空闲边界落地仍立即重建，供 Inspector
与下一轮工作集看见新组。冻结周期内落地只 `audit_touch` 目标 lane，不得重建增量审计影子，否则会丢掉
`+people / -transit` 差额。每个 epoch 开端会从当前 live 状态重拍增量影子；全量收盘
把在途开拓队人口计入 closing population，把开拓队资金记入
`AuditTotals.expedition_funds` 后再并入 `escrow_cash`，并把开拓队货物记入
`AuditTotals.expedition_goods` 后再并入 `goods_stock`。目标被抢时完整路线返程并把货物退回源地市场；玩家取消按当前日期推导已行进成本；返程写回
原源地且不要求源地仍属原国家。SETTLING 一旦消耗落成，不可取消。

## 调度与事务

开拓列表复用行节点时，刷新 identity 同时包含 `due_days`。筹备采购的阶段可以在
缺货标识和 `PREPARING` 状态不变时推进；下一次筹备处理日期变化必须刷新进度与
采购 tooltip，避免界面一直保留已经完成的采购等待状态。这个日期只用于只读 UI 刷新，
不改变原生采购、到期堆或出发条件。

活动目标索引以 `(country_handle,target_cell)` 哈希 O(1) 判重。没有到期项时，
日调度只检查最小堆顶；进度由日期计算，不逐日扫描队伍。抵达时按当时归属三分叉：
外国或丢失切换 `RETURNING`；无主则 enqueue CLAIM+SETTLE；本国则只 enqueue
SETTLE。Country 只接受 `owner == neutral` 的 `CLAIM_UNOWNED_TERRITORY`，
Economy 只接受匹配 expedition 句柄与幂等键的 `SETTLE_FAMILY_EXPEDITION`。
CLAIM 路径在 Country priority 255 ACK 之后，空闲经济周期可在 `EPOCH_BEGIN`
前立即落地；本国迁徙没有 Country 前置，Economy 可在同一切片消费 SETTLE。
空闲入口必须先 `process_due` 把到达队伍 enqueue，再 `dispatch_native_economy`：
到达当日的 SETTLE 在第一次 dispatch 时还不存在，若只在 `process_due` 之前派发，
本国迁徙会停在 `SETTLING`（面板「落地结算中」）直到下一次空闲周期。生产 ACTIVE
下 Effect POD 评估可归 worker，但开拓 CLAIM+SETTLE 仍挂在主线程 `EffectRuntime`；
runtime graph / Economy idle 边界必须始终 `dispatch_native_country` +
`dispatch_native_economy`（不得因 EFFECT worker 权威 skip），否则 CLAIM 永不提交、
开拓队永久停在 `SETTLING`。

COUNTRY worker 权威下 CLAIM 在 worker 自己的边界提交，`country_asset_snapshot()`
要到 worker 发布后才带上新归属。因此 `apply_settle_family_expedition` 看到目标仍为
无主（`owner == 0`）时，必须按 backpressure 让出：返回
`country_economy_asset_territory_claim_pending`（`runtime_country_asset_pending_reason()`
成员），命令原样重排、Effect 请求保持未完成，等快照带上 CLAIM 后重放。把这个时序窗口
当成 `TARGET_LOST_RETURNING` 会让领土归玩家、移民却被遣返，玩家看到的就是
「国家变成我的、人口是 0」。只有 `owner` 是**别的国家**才是真正的目标易主。
Country worker 发布带有领土变化的快照时还必须递增 `_country_peer_signal` 并唤醒
`_control_cv`，否则 Economy 已经停在上述 pending 状态，却要等下一条无关命令才会重放。
与此对应，`settle_orphaned_native_country_acks()` 不得为同时含 Country 与 Economy
命令的事务伪造 ACK——那正是 `dispatch_native_economy` 的排序前置；只有不跨这两域的
事务才继续 soft-settle，以保留它防止 Country 卡死时钟的原意。
`country_economy_asset_protocol_self_test()` 守护这条原因分类不被合并回 fatal。

同理，`process_due_family_expeditions` 查询到 `EffectRuntime` 的 `status == 0`
时不得立即转返程；worker 事务可能尚未进入 legacy 状态表。该状态保留
`SETTLING` 并推迟到下一次 due pulse，避免事务短暂不可见时丢失移民人口。

若冻结周期
已开始且阶段仍在 `BUILDING_PLAN` / `TRADE_SETTLE` / `LEDGER_APPLY`，SETTLE
追加进本轮 `_epoch_commands`，由本轮 `LEDGER_APPLY` 消费；更晚的阶段才进入
pending，等下一轮 epoch。`EPOCH_BEGIN` 预检不得把 expedition 句柄当成 cohort
句柄丢弃。若旧存档已经把 SETTLE 丢掉但仍停在 `SETTLING`，下一轮空闲周期会按
同一幂等键把未完成的 Effect 请求重新排入 pending。Country 拒绝时载荷不消费并
返程；无主开拓在两域 ACK 完整后才对外发布，本国迁徙在 Economy ACK 后发布。
PKEF v10 restore 接受旧的 2-command CLAIM+SETTLE 以及新的 1-command SETTLE。
SETTLE 的 `i32_1` 来自 Effect payload[3]（可选守恒 `population_reward`），不得改 payload[0]
的格子字，否则会破坏 CLAIM/SETTLE 的 PKEF 相等校验。`i32_1>0` 时落地 ACK 后走显式
`POPULATION_SOURCE` 账本，不凭空加人口。`family.population_reward` 的 `i32_0=-1`
把人数冻进家族标量，目标是合法 `FamilyCellInfluence` 句柄；创始家族 bootstrap 必须立即
重建 influence，不能等 4 个 epoch。

事件回执为 `STARTED`、`CANCELLED_RETURNING`、`TARGET_LOST_RETURNING`、
`CLAIMED`、`RELOCATED`、`RETURNED`。UI 在日期边界消费增量回执，不轮询或每日重建列表。

外国 AI 开拓走同一条命令路径。Country AI 提交的开拓意图（目标格 + 当时可见格列表）在经济周期
开启时由 `process_country_ai_colonization_intents` 处理：先用可见格掩码调用
`family_colonization_quotes` 预检，再为第一个合格家族生成普通的
`COMMAND_START_FAMILY_EXPEDITION`。生成的命令 `sequence` 带
`COUNTRY_AI_COLONIZATION_SEQUENCE_TAG`（`1 << 62`），所以执行期拒绝回执（kind 7）会计入该国的
AI 开拓失败数，AI 据此进入冷却。目标已被占用、报价失败或人口不足的意图直接计为失败，不入队。
待处理意图、统计和回执游标随 PKSV `pkai` 保存。见
[Country AI 运行时](./country-ai-runtime.md)。

## 玩家 UI

`ColonizationPlannerPanel` 是两条入口共用的派遣工作区：

- 目的地入口：可见无主／本国陆地的「开拓／迁徙」→ 出发城市 → 当地家族 → 人数与确认。
- 出发入口：城市家族摘要行「派遣」、家族分支详情「从此城派遣」→ 立即打开工作区，
  预选真实 source cell 与 family handle → 地图选目的地 → 直接确认；不要求第二次选家族。

工作区位于左侧，宽度是逻辑视口的 45%，高度填满顶栏下至国家操作栏上方的安全区。
打开时暂时隐藏普通 Inspector 与地图工具栏；关闭恢复它们之前的可见状态。
`GameUIManager.map_safe_area()` 扣除工作区覆盖宽度。工作区打开期间，地图左键始终交给派发界面，
按当前步骤解释，不打开普通 Inspector，也不需要先按面板上的「选点」按钮进入模式：青绿环标出
可派遣城市，白环标出已选出发城，黄环标出目的地。

- 尚未选定出发城：点到可派遣城市即换出发城；点到其他格子视为改目的地（误选后不必先按按钮
  再点地图）；两者都不成立的格子只提示，不改变已有选择。
- 已选定出发城：点到任意地块即改目的地；若该点不是合法目的地但本身是候选出发城，则改回出发城。
- 出发入口（家族档案）锁定出发城，地图点击恒为目的地。
- 只有一座城能派人时直接锁定该城，不再要求点一次。

步骤按钮仍保留：它的作用从「进入选点模式」变成「显式重选这一步」，点击后 Esc 可退出该层。
选点失败保留来源与已选家族，继续等待有效目标；有效目标保留人数并按新报价钳制。
重新选点保留来源、人数与旧目标。Esc 先退出显式选点，再关闭面板；右键是 `MapCamera.pan_button`，
派发界面不再消费它，否则拖动视角就会把面板关掉。
来源切换清空家族、旧报价与路线。

顶部用出发城市→家族→目的地三步显示当前选择。出发城由地图点选或城市卡片选定；
`SourceCity` OptionButton 仍作为内部与测试用的城市列表，玩家界面不展示下拉框。
重选目的地、搜索与排序保留。人数用滑条、数字框和「满员」一起编辑，确认逻辑不变。
摘要列表与固定详情区并排，窄视口（工作区逻辑宽度 < 560）改为上下布局；两者独立滚动，
人数与确认始终固定在底部。每条摘要高 48，显示 canonical 家族名、当地人口、可派人数、
当地威望与产业数；完整特性和效果不进入列表。默认按可派人数降序，也可按威望或名称排序。
新行按当前排序加入；日刷新保留原顺序、搜索、已选对象、人数编辑与控件实例，不持续跳动。

悬停或键盘聚焦延迟 180ms 后临时预览，点击才固定家族。移开恢复已选对象。
悬停不改变派遣人数、真实报价、确认对象或地图路线；悬停路线／物资详情使用被预览分支自己的
token 与人数，缓存与选中报价分开。详情按需读取，只显示当地分支人口、资金归属、产业、
威望、家族特性、行为偏好与当地当前生效效果；路线与开工包放在特性之前，优先支持决策。
行为偏好只列已解锁且偏离中性权重最大的 5 项，并标明被折叠的项数——门风用通配 `"*"` 展开
到全部建筑时，逐条铺开既没有决策价值，也会把家族效果挤出视野。特性逐条附完整说明与强度条，
效果按家族拥有的名单列出：已生效的标当前档位，未达档位的标出解锁档位与Ⅰ档说明，只绑在
其他分支的标「当地未生效」。
资金归属仍是 cohort 资金内的 cash claim，UI 不创建家族钱包，也不展示全族资金冒充当地资金。

出发入口在没有目的地时使用真实当地分支摘要，`quote_token=0` 是 UI 的未报价状态，确认禁用。
`PlayerController.get_family_dispatch_candidates(source_cell, offset, limit)` 先校验本国归属，再
委托 `EconomyFacade.family_cell_snapshot`；`get_family_dispatch_preview(family_handle, source_cell)`
仅在该城确有该家族分支时返回当地摘要、特性和分支效果。`can_family_colonize_from` 检查
本国当地分支人数 > 1；实际路线、目的地容量、物资与提交资格仍归原生报价／命令验证。
`dispatch_cell_display_name` 对非本国格先做实时可见性门控再查询聚落名。

目的地入口打开时分页读取合法报价、按 `source_cells` 去重城市，选城后只查询该城的报价；
当地摘要和报价都处理分页，不限于第一页。`EconomyFacade` 附加 `source_settlement_names`、
开工包 `kit_building_display_names`；显示文本不进入 hash 或存档。未命名来源用聚落／地块编号。
确认保留准确的 `source_cell`、family handle、target cell、人数与原生 token，不替换为 origin/home。
默认人数为当地可派上限，至少留下一人；目标重选保留原人数、超出新上限时钳制。
原分支消失、资格失效或详情 token 过期时禁用确认，不继续提交旧选择。

完整开工包按钮为「派遣 N 人并安家」；不完整绿地为「开始筹备 N 人」，成功后显示筹备状态。
本国迁徙的部分物资仍可「派遣 N 人」，提示只携带可用基础物资。结算中只读报价保留，
真实报价可「排队派遣 N 人」；取消同样排队。`economy_paused` 必须清空可点报价并明确说明。
在途列表继续展示筹备 blocker、口粮／建材分项进度、采购续接与拒绝原因，返程不能重复取消。
`ColonizationRouteLayer` 仍是轻量 Node2D，路线和进度沿用现有原生生命周期。
规划态额外绘制候选出发城、已选出发城和目的地环；`clear_route()` 只清折线，关闭工作区才清环。

`colonization_workbench_ui_test.gd` 覆盖双入口、无目标分支预览、延迟 hover 不误选、
不按按钮的连续地图点选（出发城→目的地、误点改目的地、单城市自动锁定、右键不关面板）、
搜索排序／控件复用、无效选点、重选保留人数、token 过期、结算排队、来源消失、
Controller 本国权限门控和 UI 恢复／地图安全区。UI 夹具 8／40／100 家族不改变游戏默认上限。
1280×720 默认缩放可同时显示至少 6 条摘要；1280×720／1920×1080 的 100%／125% 缩放均检验
工作区、底部确认和独立滚动，截图入口为 `PK_COLONIZATION_UI_CAPTURE=1`（需要图形渲染器）。

## 开工包

无主或本国空地（已提交建筑组 = 0 且无在建）携带完整开工包：口粮采集营、可选衣物链、
枯枝营（若资源允许）、早期商栈，以及 `max(1, travel_days) + 15` 日食品/衣物桥接。
食品桥接把主食、蛋白质和蔬果的候选合并为一个总食品池，任一食品候选都可以填充这份总量；
它们不再分别作为开拓或迁徙的出发门槛。衣物桥接仍按衣着 need 单独计算。
衣物桥接与口粮相同，按衣着 need 的 `base_qty_per_person` × 日数计（生存方案为每人每日 2 毫单位），
而不是每人每日 1 整件衣物。采集营 `tools` 类投入按 `max(旅行日+15, 开工包建筑数)` 记入 `EXPEDITION_CARGO_BUFFER`。
`input_required_q16 < 65536` 的软工具按现货尽量携带，缺口不计入必需桥接量、
`kit_partial` 或缺货候选，也不阻塞出发；解锁工具科技不改变这一规则。
`input_required_q16 >= 65536` 的硬投入仍需配齐。修复前，源地只零星供应打制石器时，
软工具会让食品与建材早已齐备的队伍在约 97% 无限筹备。
已有筹备存档在下一次到期重规划时应用此规则；已付费托管物资继续保留，无需迁移存档。
桥接食品按合并食品池的候选顺序从源地市场混装，衣着仍按衣着 need 的单组件 variant 顺序混装；工具先取 preferred good，
再按已编译输入候选顺序混装；开拓建材同样在每个 construction candidate group 内按效率折算后
混装。cargo 始终记录各具体物资的实际物理量，不允许跨食品池、衣着、输入组或建材组抵扣。普通 BUILD 与
投资仍要求单个候选独自满足一组，并按现有低成本规则选择，不启用开拓专用 split policy。
已有建筑或在建的目标只带桥接库存，不落成新建筑。`N < 3` 标记 `kit_partial`，
只带桥接。绿地 `N >= 3` **不允许带着空建筑列表出发**：库存不够就留在 `PREPARING`。
初始报价已经齐套时也必须先通过 `reserve_preparing_family_expedition_cargo` 完成本地市场购买，
再把实际买到的货物与建筑计划登记到远征队；Country worker 请求待处理时先留在 `PREPARING`，
等采购完成后再抽人口出发。报价中的可用库存只是规划输入，不能直接当作已购买 cargo。

开工包规模由 `COLONIZATION_KIT_FOOD_COVERAGE_Q16` 封顶，不再把剩余业主槽全部填成采集营；
派遣人数上升不会让建材需求线性膨胀，也就不会把筹备拖成看不到头的囤积。

`PREPARING` 是**逐日囤积**，不是逐日重试。每个到期日 `advance_preparing_family_expedition`
必定重跑一次 `plan_colonization_kit`（不再用缺货库存哈希跳过，因为余量可能出现在上次并不缺的
物资上），然后 `reserve_preparing_family_expedition_cargo` 把当天买得起的差额从源地市场划入队伍
托管 cargo。规划把已托管量当作可用库存（`ColonizationReserveContext::reserved`），所以每条
`kit.cargo` 表示"必须持有的总量"，只搬差额；计划缩小时超额先退回源地市场。`prefer_reserved_candidates`
让已囤积的替代品排在候选前面，避免新到货的首选候选把已付出的货搁死。
每笔成功购买都立即并入托管 cargo；后续商品暂时无法购买时，已完成的交易不能从账本中丢失。

采购由国库出钱，按源地零售价走 `goods_cost(quantity, price)`（与玩家建造、投资同一口径，
数量按 `GOODS_SCALE` 折算）；不得写成 `quantity * price`，那会多收 1000 倍并让国家侧现金校验拒单。
同一时刻全局只有一笔在途采购（`FamilyExpeditionProcurementContinuation`）。在途时当日停止；
某一行被国家侧或经济侧**终态拒绝**时，记入运行时诊断 `FamilyExpeditionProcurementRejection`
（不入存档、不入 hash），当日跳过该行继续尝试后面的托管行，次日再重试。只要有任一行未买到，
就不得把规划目标量当作托管写入，也不得出发。旧实现在第一行被拒时直接返回，后续行（口粮、工具）
永远轮不到，表现为"源地有货、国库有钱、进度永远 0%"。

### 派遣储备额度与逐日部分成交（2026-11-20）

有国家购买政策的国家，筹备期国库采购受 `colonization_procurement_allowance` 约束：
`colonization_daily` 在周期开端由 `national_daily - research_daily` 再按时代收购／派遣储备的份额
规则冻结，额度按日补充、上限 1 个周期（`colonization_daily × epoch_days`）；从未下发政策的国家
返回 `-1`，不设上限。额度不足时**不再整行终态拒绝**：`reserve_preparing_family_expedition_cargo`
按「当天剩余额度 ÷ 源地零售价」把该行裁成部分成交（`goods_cost` 向上取整，裁到刚好装得下），
买到的量立即并入托管 cargo，剩余缺口由次日重规划继续补买，与"逐日囤积"的既有语义一致。
修复前这里直接返回 `colonization_procurement_budget_exhausted`，而出发闸门要求每一行都买齐，
所以只要一条缺口的价钱超过本周期额度上限，队伍就会带着"开工包已齐套 / 进度 100%"永久卡在筹备中；
40 天限额夹具里连续 39 次整行拒单、托管 0 增长即为该路径的复现证据。

`colonization_daily` 只在周期开端按「当时已处于 PREPARING 的队伍」决定是否给国家分配该通道预算
（`freeze_epoch_procurement_budgets`）。周期中途新建的队伍因而拿到 0 额度，整个周期每次采购都判超额；
`ensure_epoch_colonization_budget` 在该国第一次采购时按冻结的 `national_daily`／`other_daily`／
`era_daily` 与三条份额规则补出同样的通道预算并发放当天额度。玩家侧没有 AI 的"周期冻结前登记意图"
补偿（见 `country-ai-runtime.md` §2），这条补发就是它的对应物。

当天一行都没买到时（额度连一个单位都不够、或该国根本没有该通道预算）才会留下拒单记录；当天已经
买到货、只是后面的行在等额度补充，不写拒单。记录只在这一行真正成交、或队伍出发／取消时清除，
不再把昨天的拒单一直挂在今天的面板上。

规划与划账只看 `市场库存 + 已托管`，不再设开拓专用的源地口粮底线；源地家户生存仍由正常市场结算负责。

齐套后 `launch_preparing_family_expedition` 只抽人口（cargo 已在托管里），并在此刻才写入
`kit_building_*`；抽人失败保留托管、次日重试。`abort_preparing_family_expedition`（取消、
目标易主、源地可派人数为零）必须先把托管 cargo 退回源地市场，否则取消筹备会凭空销毁货物。若此时
采购续接还有在途的 Country 请求（`GOOD_FROM_MARKET` 或 `TREASURY_SPEND`），续接转为孤儿结算，
等终态到达后再补商人入账或把货退回市场，不能直接丢弃（见 `docs/architecture/current-state.md`）。

`kit_partial` 的建材位只反映**最终**规划与原始意图的差距，不再被"历史上砍过一栋建筑"永久锁定；
`missing_good_ids` 同样只收录最后一次 `materials_fit` 的缺口，并与 `plan_construction_materials`
统一用 `good_market_available` 判定可得（先前用更窄的 `good_production_available`，会写出空清单）。
开工包的建材组走全库统一的时代分池（`primitive_construction` / `primitive_lashing` 等，
见 docs/architecture/current-state.md），所以源地缺某一种具体材料不再等于开不了工；
`kit_unbuildable` 只在整组候选都不可得时才会触发。
若某个建造组的全部候选在源地市场都不可得，规划置 `kit_unbuildable`，
`advance_preparing_family_expedition` 立即 abort 并写 `PREPARING_UNBUILDABLE` 回执、退还托管、
释放目标占用——这种缺口不会随时间消失，继续逐日囤积就是永久卡死。

规划复杂度仍是 `O(unlocked_types)`，禁止把 GDScript `StarterEconomyPlanner` 的 40 人穷举
搬进报价热路径，也不扫全图、不跑投资周期 I。
物资只从源地市场划走；`N < 3` 抽货失败仍可回执 `colonization_kit_materials_short`。
到达仍一次性插入冻结开工计划；若 BUFFER 里还有建材，落地当天对目标再 `plan_colonization_kit` 一次
（`ignore_existing=true`，用剩余业主槽封顶），用剩余建材补插。

## 存档与诊断

当前写出为 PKCN v11、PKEC v54；PKEF 当前为 v11。reader 只接受同版本。
v51 的 `EXPEDITION_PREPARING` 记录要求 `payload_count == 0` 且 `kit_count == 0`，
但 `cargo_count` **可以非零**——那是筹备期逐日囤积的托管货物，已计入在途货物守恒总量与
authoritative state hash。v42 曾要求 PREPARING 的 cargo 也为 0，该约束在 v51 解除。
科技目录、研究信号、Effect recipe、Trigger 定义或内容绑定摘要变化时，
PKCN 以 `catalog_hash_mismatch` 拒绝旧存档。完整恢复必须先恢复 PKCN 与 PKEF，再恢复 PKEC，
使 PKEC 能交叉验证所有 `SETTLING` 事务。恢复后重建到期堆和活动目标索引；筹备队保留保存时的
缺货 identity；revision 4 把不足组的全部候选纳入监听，并将食品缺口统一为合并食品池。
revision 5 起 identity 不再用于跳过重规划（每日必重规划），只用于让 UI 感知筹备进度变化，
因此把桥接需求/缺口与当前托管 cargo 一起混入。
`kit_missing_good_ids` 表示不足组的库存监听候选，而非每种物资都必须分别齐套。
筹备进度另由 `kit_bridge_required_units` / `kit_bridge_missing_units`（未被库存钳制的
原始桥接需求与剩余缺口）与 `kit_material_required_units` / `kit_material_missing_units`
（完整开工意图的建造需求，以及源地当前仍供不起的那部分）暴露，`kit_blocker` 再给出
`READY` / `BRIDGE` / `MATERIALS` / `INCOMPLETE` / `NO_BUILDINGS` / `UNBUILDABLE` 之一说明真正卡在哪。
`READY` 只在每日出发闸门 `preparing_kit_launchable(kit, people)` 为真时出现；该闸门与
`apply_start_family_expedition` 同一规则：只有放置开工建筑且 `N >= 3` 的队伍才要求
`kit_partial == 0 && !buildings.empty()`，筹备期间目标已出现建筑（`place_buildings == 0`）
的队伍直接出发。托管合计把口粮、衣物、工具各组物理量加在一起，可能盖住某一组缺口；
闸门不通过时快照会把规划器的 `kit.*_missing_units` 并入缺口，不再显示 100%，
两项都为 0 仍不能出发则报 `INCOMPLETE`。
两类总量都达标、但逐项仍有差额时（替代品换过，或实时规划比冻结分母大），报告 `TOPUP` 而不是
`READY`：进度分母按固定口径不倒退，出发闸门却按逐项差额买货，口径不同就必须让面板明说
"总量已达标、仍在补买个别物资"。快照新增 `kit_topup_missing_units`（逐项差额合计，`GOODS_SCALE`）
供 UI 与测试读取；`READY` 只在逐项差额也为 0 时出现。
UI 的"已囤积 N%"必须按桥接 + 建材合计口径算：只看桥接会在建材还差一大截时显示 100%。
桥接项显示为“补给”，包含食品、衣物与必需工具，不能全部标成“口粮”。
快照另带只读采购诊断：`kit_procurement_pending` / `kit_procurement_phase` /
`kit_procurement_good_id` / `kit_procurement_quantity` / `kit_procurement_started_day`
描述本队在途的国库采购；`kit_procurement_blocked_by_peer` 表示被另一支队伍的在途采购占用；
`kit_procurement_rejected_good_id` / `kit_procurement_rejected_day` / `kit_procurement_rejection`
给出最近一次被拒的物资与原因码。面板在缺货说明里显示"正在用国库采购…"或"第 N 日采购…被拒：原因"。
面板 `open_target` 必须通过 `_clear_list()` 释放旧行；只清行引用字典会让每次重开都再追加一组重复行。
桥接/建材总需求在进入 PREPARING 时固定并随远征存档；缺口仍按当前权威托管货物计算，市场重规划只用于更新 blocker 和待购候选，通常不改变进度分母；实际派遣人数缩减时按较小人数重设分母。已有建筑的本国地块迁徙仍只携带桥接库存，不落成新建筑，也不额外抽取建材。
v36 在途队伍 cargo 为空，到达后不落成开工包。

`get_economy_report()` 暴露活动队数、到期堆大小、在途人口、路线查询、载荷拆分
和跨域提交耗时。核心回归在 `tests/family_colonization_runtime_test.gd`，覆盖冻结
路线、revision 重验、真实人口/货物托管、O(1) 判重、进度返程、回执、PKEC v42
中途恢复，零库存绿地 N=3 进入 PREPARING、人不离开源地、补库存后下一 idle 日 OUTBOUND，
砍过建筑的开工包在建材补足后仍必须能出发、建造组按 substitution category 接受替代建材、
结构性不可得触发 `PREPARING_UNBUILDABLE` abort 且不凭空增减货物，
绿地 N≥3 落成采集+商栈、返程退货、已开发格不落成，
冻结周期内排队的 `SETTLE_FAMILY_EXPEDITION` 能通过 epoch 预检并落地，
在更高序号格已有建筑时把开工包插入中间格不得打乱守恒，
冻结周期内报价仍可读，`start/cancel` 在 `economy_busy` 时改为 `colonization_queued` /
`colonization_cancel_queued` 并在下一轮 ledger 抽离或返程，
以及本国已有人口格的 SETTLE-only 迁徙、`source == target` 无报价和外国目标拒绝。
`tests/country/colonization_procurement_budget_test.gd` 锁定本节的额度规则：单条缺口大于一天额度时
必须部分成交并在额度攒够后出发（旧实现 40 天内 39 次整行拒单、0 增长、永不出发），
周期中途建立的队伍必须在第一次采购与建队时补发本周期额度。
`player_controller_contract_test.gd` 覆盖开拓面板在结算中仍显示家族卡片，确认按钮可点并显示排队，以及按城市分组直接选择当地家族、只显示当地分支人口、默认填满当地可派遣人数、完整开工包「安家」文案、不完整绿地「开始筹备」、物资不够不再锁按钮。
`colonization_planner_context_test.gd` 覆盖多页城市、同一家族从不同城市提交各自 token、
切城清空旧选择、日刷新控件复用、来源消失失效、分支上下文预选和左侧响应式布局。
缺 `maximum_population` 的选中字典不得崩溃；`economy_paused` 必须显示暂停说明而不是保留旧卡。

