# 税收与财政结算运行时

## 当前经济运行时覆盖说明（2026-09）

金银铸币配额已退役。财政 reserve 不再建立 cell-level bullion issuance pool，投资预测也不再读取配额上限；贵金属由 producer support 按 `monetary_issue_value` 产生显式货币，继续进入营业税与货币审计路径。本文后续 quota 段落属于历史税务设计记录。

建筑工资与投资候选均使用动态岗位报价：生活成本、同职业市场工资 EMA、已付工资和建筑机会利润共同决定可接受工资。建筑内容不再提供工资金额。

税收不是独立运行时。政策、国家级 Modifier 和现金国库归
`NativeCountryRuntime`；应税事件、冻结有效税率、财政托管与结算归
`NativeEconomyRuntime`。GDScript 只负责 stable ID 校验、命令打包和玩家界面。

国民经济总览的国库收支展示最近一次结算：`fiscal_snapshot.has_settlement`
根据本国地块已提交结算日期判定，无结算且无实际现金事件的日子沿用上一份展示快照，
数字、明细和趋势保持同一口径，日期标注“上次结算”。真实零结算仍更新为零；
非结算日的采购和跨格税款仍按实际事件更新。沿用仅存在于会话内 UI 缓存，
切换国家或重设上下文时清空，不改变原生流水、累计值、国库余额或存档。
趋势表示最近结算水平，不能逐点求和作为累计财政流水。

## 政策模型

五类税种的 dense 编号固定为所得税、交易税（兼容名 `consumption`）、营业税、进口关税、出口关税。
每个政策槽位（全国默认、全国细项、地块默认、地块细项）同时保存 **评估模式** 与 **有符号取值**：

| Mode | 取值含义 | 税额 |
|---|---|---|
| `PERCENT_BP`（默认） | 有符号基点 `[-100000,10000]`（补贴最高 1000%，正税最高 100%） | `mul_div_sat(money_base, \|bp\|, 10000)` |
| `ABSOLUTE` | 有符号货币额 `[-1e9,1e9]`（负=补贴） | 见下表计数单位 |

绝对值计数单位：

- 所得税：`|X| × profession 的 cohort.population × epoch_days`
- 营业税：`|X| × building_type 的 BuildingGroup.count × epoch_days`
- 交易税：`|X| × 最终吸收成交数量`（每单位定额）
- 进口/出口关税：`|X| × 外贸成交数量`（国内事件仍为 0）

覆盖项：

- 所得税：`profession_id`，即工匠、采集者、学徒、企业家等职业 cohort。
- 交易税（兼容字段名 `consumption`）：`good_id`。
- 营业税：`building_type_id`。
- 进口/出口关税：各自按 `good_id`。

负值表示补贴，覆盖清除后立即恢复继承当前默认（mode+value）。`CountryFacade` 把 stable ID
转为 dense ID，提交 `SET_TAX_DEFAULT`、`SET_TAX_OVERRIDE` 或
`CLEAR_TAX_OVERRIDE`（命令携带 `tax_assessment_mode`）；`country_daily` 在命令的 effective day 原子提交，经济图随后
冻结本轮到期 cell 使用的政策。

地块级政策使用 `CellTaxPolicyStore` 的稀疏驻留行：每格只有一个 `u32` policy ID，
`0` 表示完全继承全国；驻留行保存五个可继承默认率/模式和按 `(kind,item)` 排序的细项覆盖。
继承固定为“地块细项 → 地块税种默认 → 全国细项 → 全国税种默认”，最后仅对 **百分比模式**
应用 Country Modifier（绝对值槽位冻结政策原值）。显式本地值即使等于父级也不会自动消失，只有 clear/reset 命令恢复继承。
领土易主在同一原子提交中把该格 policy ID 置零。

Modifier stat key 由同一份排序后的 economy catalog 生成：

```text
country.tax.income.<profession>.rate_bp
country.tax.consumption.<good>.rate_bp
country.tax.business.<building>.rate_bp
country.tax.import.<good>.rate_bp
country.tax.export.<good>.rate_bp
```

每个 economy epoch 只编译实际出现的 `(country, policy)`。本地默认率按
`(country, kind, base_rate, base_mode)` 共享连续有效率行，细项覆盖只编译自身条目；worker 查询为
逐格 bitmask → 短有序细项切片 → 共享默认率行 → 全国连续率。百分比最终值按半值远离零量化为整数，
再 clamp 到 `[-100000,10000]`；worker 热路径只读连续数组，不做字符串、Variant、Godot API
调用或共享国库写入。

五类冻结税表同时生成 epoch active-tax bitmask（任一 mode 下 `|value|!=0` 即激活）。对应税种全零时，家庭订单、工资、商人所得、
建筑生产、招聘价值、投资价值和财政提交均走原有零税快路，不建立逐交易税务草案；因此默认
`0%` / `0` 定额政策不应为 worker 热路径引入字符串、分配或无意义的逐项税额计算。

冻结税表另生成逐 cell 和 epoch 的 negative/absolute mask，包含全国与地块覆盖后的有效率。
正百分比所得税不进入负所得税 cohort 扫描或定额税 cohort/building 扫描；
最低生活补贴预算仅在该 cell 存在负所得税时计算。这些 mask 是可重建缓存，不改变存档、税额或周期。

所得税/营业税绝对值在 `settle_absolute_daily_taxes_for_cell` 按人口/栋数×天总评；正税从 cohort/业主现金饱和征收（assessed 可大于 collected），补贴走既有 escrow。交易税/关税绝对值在成交点按数量计税。

PKCN **v13** 保存 mode 稠密数组与地块稀疏 mode，以及 pending 命令的 `tax_assessment_mode`；
v12/v11 恢复时全部填 `PERCENT_BP`（v11 仍先做 percent→bp 迁移）。内部
policy ID 不进入存档或确定性 hash。PKEC v47 保存交易订单税转移和建筑事实/报价诊断，
并在恢复后从 PKCN 重新编译缓存；v45 订单按零交易税迁移。

## 行为价值判断

- 家庭购买直接使用交易税后的预算报价。正税压低同一预算可购买数量；负税只有在本 cell
  已取得财政预留后才降低报价。
- 建筑招聘和职业转换统一比较税后、扣生活成本后的可支配收入；雇员为税后工资减目标签名
  生活成本，业主沿用已扣经营投入、工资、维护、营业税、所得税和业主生活成本的预测收入。
  失业来源的劳动/经营收益按零处理，但其失业职业对应的负所得税补贴按冻结
  `survival_household` 日生活成本和当前财政履约率通过 `expected_fiscal_transfer` 计入保留收益；
  迁移继承的存款、`epoch_income/expense` 和 `income_ema` 不充当当前失业收入。消费补贴只进入
  税后生活成本报价，不能再作为现金收入重复相加。收入改善率只相对来源保留收益计算；目标值
  已经扣过生活成本，不得再以来源或目标生活成本作分母重复施加生存门槛。无补贴失业者因此接受
  任何严格为正的税后净岗位收益，有补贴时仍须达到既有相对改善阈值。
  岗位吸引力还乘既有 labor pay ratio 与 planned utilization，有限 mobility budget 按
  ethnicity 比例分配，避免税后名义高薪岗位在一个周期集中吸收全部人口。
  生存、短缺、满意度和卖出率不再作为经营偏好键，物理执行约束仍然有效。
- 业主转岗使用扣除预期营业税和所得税后的日收入；内生投资使用税后经营收入计算生存门槛、
  目标利润率、回本期和创业者收入改善，因此高税率可以阻止税前可行但税后不可行的项目。
- 建筑预测先读取同一冻结 epoch 的事实锚：安装组按实际 owner/role fill 的最小容量缩放，
  上期实际市场回款优先于名义配方回款；绿地候选才使用结构化价格/需求反事实。金银铸币
  （历史设计）预测受 cell-level monetary shared 发行配额约束：额度在财政 reserve 后以可支配 cohort/国库
  现金计算，fiscal/trade/expedition escrow 不进入基数；同格既有、在建和有界绿地候选共同分摊，
  因而 gold/silver 不会分别把完整额度写入预期收入。科研采购需求也在财政 reserve 后计算。
  上期回款先按 `last_observed_capacity_days_q16` 归一为满能力日流量，再只应用一次当前
  `min(workforce, planned, climate)` 执行比例，避免把周期总额或到岗能力重复放大；现金类回款
  还要除以上期自选开工份额 `min(1, 上期计划/上期到岗)`（下限 1/32，上期计划为 0 时不放大），
  业主实物自用不缩放，避免停在生存下限的组把自己的限产误读为低价而永久锁死；实际零回款
  不回退到名义报价，生存品仅可在冻结生存下限内获得有界现金独立执行探针。
- 负税率不按名义全额进入预期。预期补贴按“本批财政预算 / 上批申请”确定性折算；首次启用
  交易税或营业税且没有历史申请时预期兑现为零。负所得税例外：已冻结的人口最低生活申请
  可在本批直接建立预留，因此零收入 cohort 不必等待一个历史批次。

## 税基和资金方向

百分比税额公式为：

```text
floor(tax_base * abs(rate_basis_points) / 10000)
```

绝对值税额公式为 `abs(X) * countable_units`（所得/营业再乘 `epoch_days`；交易/关税用成交数量）。

计算使用 checked/saturating `int64` 定点助手。

- 正所得税的工资在入账时按 cohort 职业源头扣缴。建筑业主按实际经营回款减实际投入、工资和
  正营业税后的正向净所得计税；商人按家庭销售回款减经营流出后的正向净所得计税。亏损不
  跨批结转，补贴、转账、铸币、投资和资本本金不形成所得税税基。
- 负所得税改在全部应税来源完成后按 cohort 汇总结算。每个 cohort 的最低生活税基为
  `survival_household` 生存篮子的冻结本地每日成本乘人口和批次天数；补贴税基为
  `max(工资 + 正向业主净经营所得 + 正向商人家庭销售净所得, 最低生活税基)`。因此零收入
  cohort 仍按最低生活税基申请，高收入 cohort 继续按实际应税收入申请。最低生活税基仅用于
  负税，正税绝不对推定收入征收。
- 交易税作用于最终吸收点的家庭订单（以及生产投入的最终购买报价）。正税进入买方报价，
  商人仍只取得商品基准成交价；
  负税按本 cell 已预留额度和稳定订单顺序降低预算价，实际成交才扣用托管额度。
- 营业税正税按建筑本批实际取得的生产者总回款计税，包含商人购买回款与 producer support；
  金银按 `monetary_issue_value` 取得的铸币发行回款同样属于营业税税基，但仍不属于所得税税基。
  负税只按未税投入、实际支付工资和维护费补贴，不含业主生活成本、奖金、债务和税费。正税源头扣除并可从业主
  经营所得税基扣除；负税付给业主且不形成新的应税所得。
- 跨格贸易中的交易税正税计入买方最终到价；负交易税不在库存循环中兑现，只在家庭或企业最终
  吸收时从相应财政 lane 支付。
- 当前国内贸易不产生关税事件。进口、出口政策和 Modifier 已可配置、保存和查询，财政快照
  的关税事件与金额保持零，等待未来外贸结算明确 importer/exporter。

税款在财政提交阶段进入征税 cell 所属国家国库，且只能参与下一批补贴预算。所有税和补贴
都是主体间转移；货币审计包含财政托管，因此 population/money/goods 三项误差必须始终为零。

## 财政托管

`commit_fiscal()` 在各 cell lane 完成后、Country RETURN/COLLECT 事务开始前，
将国家托管余额一次性汇总为“未用补贴 + 本轮实收税款”（含关税 lane）。worker 热循环
仍只写本格 lane，不写共享国家余额。不能直接沿用 epoch-open 的预留余额：正税已从居民
扣款但尚未入库时，该旧余额可能为零，会错误触发 `country_fiscal_peer_escrow_insufficient`。
财政 settlement continuation 还记录 RETURN 是否已经收到终态；RETURN 完成后即使
COLLECT 需要异步续跑，也不会用 COLLECT 请求 ID 重试 RETURN。这样混合“未用补贴 +
实收所得税”的批次不会因跨 slice 的 operation identity 错配而进入
`country_economy_asset_host_terminal_rejected`。
续跑只扣减汇总后的余额，不重新汇总。所得税单独启用的百分比/定额回归见
`income_tax_settlement_regression_test.gd`；正式玩家 ACTIVE 路径运行中调税并继续 50 个提交日
见 `income_tax_player_regression.tscn`。

Country 的实际 worker grant 决定跨域转账路由，不能只依赖主线程更新的兼容写禁令。
Economy worker 消费财政终态后通过 `finish_worker_country_asset()` 提交 Country 侧资产
并发布国库只读快照，再进入本轮守恒审计；只有 Economy peer 终态而没有 Country 入库
可见性时，审计会把已扣所得税误报为货币损失。同步路径与 Country-only worker 的
异步续跑入口保留，存档格式和税额算法不变。

每个五日滚动桶开始时，经济运行时读取同一 `(generation-safe country, tax kind, cell)`
上一批的补贴申请。交易税和营业税使用上一批申请作为权重；所得税 lane 使用
`max(previous_request, current_minimum_living_request)`，其中当前最低生活申请可由冻结人口和
生存篮子在批次开始时确定。国家先预留
`min(max(0, cash - research_floor), reservation_request)` 到 fiscal escrow，
再执行科研采购；开启自动采购时 `research_floor = daily_budget × epoch_days`。
额度按国家内原始申请权重总额比例分配，整数余数通过“税种、cell、进口、出口”稳定前缀分配。
分摊分母始终是未截断的申请总额，不能换成现金上限后的转账申请，否则各 lane 预算合计
会超过真实托管现金。异步预留请求沿用首次送出的金额，等待终态时不根据已扣款的国库余额
重算请求。`fiscal_reservation_cash_cap_regression_test.gd` 覆盖国库不足、科研现金保留与零可用额度，
并检查预算合计、实付和货币守恒。

工资、业主经营所得和商人家庭销售净所得先写入各自 slot 的临时应税收入列；全部 household
market 完成后，`household_market/income_subsidy` 子阶段按 cohort 汇总申请。同一 cell 的负
所得税在预算不足时按申请额同比例分配，稳定前缀处理整数余数。交易税和营业税仍由 worker
只修改自己 cell 的申请、预算和实付 lane；这两类补贴首次启用且没有历史申请时本批实付为零。提交时
未用托管款退回国库、正税统一入库、托管清零；领土转移导致 generation-safe 国家 handle
不匹配时，旧 cell 权重自动失效，但当前最低生活申请仍可建立新的所得补贴预留。

`fiscal_snapshot()` 按五类税种返回上批税基、应征、实收、补贴申请、预留、实付、未满足额、
兑现率及累计值。进口/出口项当前固定为零。

同一次返回还带一条非税支出通道：`non_tax_outflow_kinds` + `non_tax_outflow`，按
`NativeEconomyRuntime::NonTaxOutflow` 顺序给出本批四种**不是税种、却真实减少国库现金**的支出：

| slot | id | 含义 |
|---|---|---|
| 0 | `research_purchase` | 政府科研采购按市价付给本地商人的科技值货款 |
| 1 | `expedition_procurement` | 开拓/殖民商队向本地商人购入随行货物的货款 |
| 2 | `construction` | 工程缺料由国库按市价补足时付给商人的现金 |
| 3 | `canal` | 运河缺料同样由国库按市价补足的现金 |

这四项在支出口径里与补贴实付并列：国库收支的支出侧、净额和日序列都必须把它们算进去，
否则国库现金在下降而账面净额不变。

记账走一个**跨越批次边界的待发布缓冲** `_pending_non_tax_outflow`，按 generation-safe
国家 handle 键控，在结算点累加（科研在 `GOVERNMENT_RESEARCH_PROCUREMENT`、开拓在采购
终态、工程/运河在 `coordinate_country_treasury_spend` 成功之后），由下一次
`commit_fiscal` 一次排空并与税种 lane 一起发布；未发生的项为 0。

缓冲不能按 epoch 清零，原因是时序：`process_due_family_expeditions` 在**两批之间的空闲
边界**（`!_epoch_active`）推进开拓采购，那时若用 epoch 作用域计数器，epoch 开头一清就把
这笔真实扣款弄丢了。同理由 handle 而非 epoch 国家下标记账——空闲期国家集合可能已经变化，
排空时才映射到当前批次的索引。无法映射的付款方留在缓冲里等下一批，绝不静默丢弃国库扣款。

零值的非税项不出现在 UI 明细里——它们不是税种，列一行零值只会被读成漏税。

经济 UI 同时显示本批实付、累计实付与预留；零预留只表示等待预算，不承诺下一批必定到账。
消费/营业补贴首批无历史申请的延迟与国库不足都可能导致零实付，需要结合预留及累计值判断。

## 存档与迁移

- PKCN v12 保存五类默认率、稀疏覆盖、政策版本和 Country Modifier domain。
- PKEC v47 保存逐 cell 上批补贴权重、generation-safe 国家 handle、财政累计值、确定性 hash、
  交易订单的交易税转移列，以及建筑市场/铸币/托底回执、维护应付、实际容量和冻结报价字段。
- PKCN v3/PKEC v22 有且只有一条显式迁移：基础税率全零、覆盖为空、补贴历史为空。新增税率
  stat 的 Modifier catalog 扩展仅在这条迁移中接受，并逐项验证旧 definition version、
  stat key 和 term payload；其他 catalog mismatch 仍拒绝。
- 保存只允许在既有 committed safe boundary；PKCN 必须先于 PKEC 恢复。
- PKEC v58 在财政段每国记录之后追加「本批非税支出」四个槽位（科研采购 / 开拓采购 /
  工程 / 运河，各 8 字节）；v55/v56/v57 存档仍可恢复，该通道按零迁移（与字段存在前的
  显示一致）。恢复时逐国读回，越界或负值按 `save_fiscal_record_invalid` 拒绝。

## UI 与验证

国家事务的“国民经济”页是 `EconomyDossier`（`scenes/ui/economy_dossier.tscn`）：章节
索引为总览、阶层民生、产业建筑、投资风向、物资市场、贸易、城市、财政，顶部可切换全国或
单个城市范围。前七章只读 `EconomyFacade.country_economy_overview`；“财政”章原样承载
`EconomyWorkspace`（嵌入模式隐藏其页头和贸易分页，贸易统一在“贸易”章），因此下述税务
编辑逻辑与命令路径不变。章节节点全部来自 .tscn，每日刷新只更新当前可见章节，章节节点、
滚动位置与选中项在快进中保持；城市章可切换范围或关闭面板并在地图上定位该格。

总览页不再重复已经有专章的居民收支、阶层满意度与卡点，只留一块「国库收支」和三个
读数仪表。收支块由两部分组成，各管一件事：左侧两条堆叠条是**占比**——五类税种的实收
与同一批税种的实付补贴（外加非税支出：科研采购、开拓采购、工程、运河各自成段，只有本批
真的付过才出现），各自按金额降序、颜色越深段越大；右侧折线是**方向**——国库进项
与出项两条线共用一根纵轴，两线之间的带子按当日净额正负着色，右端压着当日净额。
「明细 ▾」展开逐税种账簿（税基 / 实收 / 补贴申请 / 补贴实付），零值写作短横线；本批
发生的非税支出各占一行，只在补贴实付列给金额——它们不是税种，把金额塞进
税基或申请列会读成一种税。
收支数据只来自 shell 模型里的 `fiscal` 快照与 `EconomyFiscalHistory`。历史与产值账本
同一节拍，由 `GameUIManager.notify_committed_day` 按已提交日采样，不写存档、不做逐格聚合；
它同时保存逐日国库现金和按财政 `sample_day` 去重的真实结算事件，不能把未结算日沿用的
上次结算值重复求和。总览默认显示近 30 日日均，可切换近 7 日；顶栏悬停卡使用同一份近
30 日结果。窗口内税种、补贴与非税支出按真实事件汇总，净额再用国库现金首尾差校准；
未细分差额单列为「其他国库变动」，保证净额与国库实际变化一致。历史不足时按实际覆盖
天数折算，少于两个现金样本则回退到最近一次结算。堆叠条和明细显示日均，折线保留
逐日结算读数（未结算日沿用上次）用于观察波动；快照缺席（`ok=false`）时整块隐藏。

同排的三块读数按数据形状选形：人均 GDP 是可逐日波动的流量，用读数配迷你走势
（`EconomyGdpLedger.per_capita_trend`，与产值账本共用采样点），标题写「人均 GDP / 日」、
副行写「年度人均 X」，因为页头横幅的「人均累计」是年初至今累计除人口，两者差一个量级，
口径必须在词上就分开；生活水平是原生的 0..6 有序台阶（`living_standard_level_q16`），
画成六段格梯而不是进度条；物价是相对成本锚（=100）的偏离量，CPI / PPI 两根指针落在
同一根轴上，指针间距就是消费端与出厂端的价格裂口，半轴宽度按当前偏离自动张开（下限 ±10%），
物价真的跑远时不会两根针都顶在端点。

税务页位于“财政”章的经济工作区内部，包含国库、所得税、物资税和营业税分页；物资税
页按物资合并展示交易税、进口关税、出口关税三档独立税率，不可贸易物资只展示交易税。
默认物资税卡片同时提供三档默认值，各档独立提交、重置并显示次日 pending 状态。
分页以卡片网格渲染：页签带税种图标与
“已解锁 X/Y”提示，卡片内名称与税率输入相邻。CountryViewModel 的 `present_tax_policy`
按国家已完成科技过滤条目：profile `technology_tags` 中的可执行 `tech.*` 要求满足任一，
`required_technology_tags` 要求全部满足，并应用原生经济快照的可用性过滤。
所得税职业来自人口大于零的现存群体及已解锁建筑的业主/雇员岗位，零人口残留行不解锁职业。
所得税页打开时按岗位分组：只出现在建筑业主列的职业归「业主」，只出现在雇员列的归「雇员」，失业者单独成组。下拉还可以改回按阶层或按产业。分组只改变卡片怎么叠，每个职业仍是一条所得税率。
缺少职业可用性快照时，按已完成科技和建筑可用性推导岗位，禁止回退到完整职业目录。
关税的进口、出口共用物资解锁过滤，且只列出可贸易的库存物资；可贸易属性不能绕过解锁。
未解锁的职业、物资和建筑不渲染；显示名来自各 profile 的中文 `display_name`，
图标来自 IconCatalog 语义键。输入即覆盖：输入与默认不同的税率即提交次日生效的覆盖命
令，输回默认值或点重置按钮则清除覆盖；继承默认的输入暗色显示，覆盖项黄铜高亮。修正
后有效率与基础率不同时卡片附注“修正后 X%”。卡片节点复用，每日刷新不重建树。
合并仅改变界面布局；交易税、进口关税、出口关税仍使用原有五税种中的独立 policy lane，
保持计税、命令、生效日与存档格式不变。

地块档案的税种默认与对象详情细项共用 `TaxLaneEditor`。SpinBox 箭头、拖动与回车/
失焦一样提交次日命令；回车和失焦提交 LineEdit 文本，不能用尚未解析的旧 `SpinBox.value`。
Godot 4.6 SpinBox 的 `text_submitted` / `editing_toggled` 是延迟信号，提交后可能按旧
Range 值把输入刷回继承 0%；pending 期间每次 live patch 必须把已确认税率写回 SpinBox。
草稿和 pending 值在 Inspector live patch 中保留。pending 要等到有效日、更新的
`policy_version`、以及快照里已出现提交税率（或已清除覆盖）才结束，不能只凭跨日/版本号
把仍为继承默认（常见 0%）的权威值写回。国家经济页的税种默认仍是预览后确认；职业、物资、
建筑和关税细项覆盖同样保留箭头/拖动草稿，live refresh 不得写回继承默认。

最低验证集为 country、economy rolling、building、modifier、game-save 和玩家国家 UI
focused suites，加 debug/release 构建及 50 日 production-path benchmark。确定性测试必须
覆盖 worker 数、slice budget、continuation、保存恢复和财政 hash。

