# Market V2 / Price V6 定点数、需求曲线与守恒账本

## 当前实现覆盖说明（2026-11-08）

2026-11-10 上游冷启动修复：`economy_runtime_derived_demand.cpp` 中的
`refresh_derived_business_demand` 将每次推导的投入继续
放入当前格的确定性队列，直至抵达原材料；已展开商品不再接受回边，避免
“采集品 → 石器 → 燧石 → 石器”自我放大。此前实现只写出一层投入，没有继续展开。
既有建筑同一投入槽的替代品需求在取样时由真实企业需求 EMA 重建，按候选效率换算，
并由该槽的已提交购买意愿和建筑数量限制日量；同槽多个候选取最大观测而非相加。
扣除候选现有库存及供给后才作为派生种子，不能依赖生产后临时替代需求列跨 epoch 存活。
这些量只参与既有价格压力与第一座生产者的启动报价，不记为成交、提款、实物或现金。
资金、利润、生计、实际投入、建材与资源门槛继续约束投资。C++ 权威、Price V6、
ECP2/schema60、N/P/I 节奏和正式内容参数均不变。

定向验证入口为 `tests/building/building_runtime_test.gd -- --supply-chain-only`：
覆盖零生产者的多层传导、循环配方、空货架替代品、首座采掘场和工坊的真实产出、
逐日三账守恒、scalar/worker 全哈希、ECP2 已提交往返及十二日续跑。

2026-11-06 起，Leontief 派生需求的播种不要求下游建筑已经拥有市场信号 lane。只要
商品有真实的 household/business/inventory 缺口且存在可用的编译生产者，就按该生产者
的硬投入 BOM 向上游形成 shadow demand。该列只进入价格压力与启动排序，不代表已成交
订单、库存扣减或现金流；真实投入仍须由建筑生产阶段按商人库存与 owner 现金结算。

本文较早章节中的 cell-level bullion shared quota、冻结发行池和按配额削减贵金属产出属于历史设计记录。当前 native runtime 已退役该机制：贵金属不受铸币配额限制，商人不采购贵金属，产出由 producer support 按 `monetary_issue_value` 结算并计入显式货币发行审计。旧 quota report 字段只为兼容保留并恒为零。

建筑产出统一按“业主自用 -> 商人收购 -> producer support -> 真实 discard”的顺序结算。
普通物资的 support 目前也没有执行月度发行上限：`producer_support_monthly_cap_q16`
只保留配置和存档校验，不参与可卖余量的接受量或付款量计算。普通产出按冻结本地零售价
的 5%（受默认基准价封顶）结算；金银按法定面值结算，两者都记入显式货币发行。只调旧 cap 参数不会改变发行。

本轮正式内容把 `building_output_efficiency_q16` 设为 `98304`（1.5x），只放大商品产出，
不放大投入、资源用量和工资；黄金 `monetary_issue_value=80000`（每完整商品单位8货币），
白银为5000（每完整商品单位0.5货币）。默认派生维护成本因子为 `131072`（2x），只影响由建造配方推导的维护，
不放大显式维护配方。开局现金为每人60货币；40人口、15日食物桥不变。
这些是内容参数，不能据此推断当前地图的实际利润、工资、开工率或资源可持续性。

软投入当前采用基础100%加额外生产率，而不是缺货减半。开局规划使用相同的产出倍率，
并以没有软投入加成的基础产量维持130%粮食保障；硬投入仍须闭合，资源消耗不因缺工具打折。

投资报价统一使用 `EconomicOpportunityQuote`，投资触发原因统一封装在 `InvestmentRequestContext`。

## Price V5 库存压力与参考价值积分

令 `p` 为当前价格、`a_up=max(default_price,cost_anchor_price)`、`a_down=max(1,p)`，
`x` 为供需、库存、短缺和成本压力经弹性及 `price_adjust_q16` 调整后的日变化率。
对冻结的 `N` 日周期：

`r = clamp(x, -max_fall, max_rise) * N`

`p_market = p + (a_up if r >= 0 else a_down) * r`

上涨刻意不使用 `p` 作为乘数，因此相同短缺压力不会随当前价格复利放大；下跌改用当前价格，
使每期降幅受商品自身价格尺度约束，较高的生产成本锚不会把清仓压力放大成越过当前价格的跳水。
若需求、供给和库存全为零，再独立执行
`p_next = p_market + (default_price-p_market)*min(1, alpha*N)`。
Price V5 移除商品 `min_price`，下界仅为 1 个价格子单位（0.0001/物资单位）。
V6 将原 `max_price` 数值保留为 `reference_max_price`（内容/UI 诊断列），
定价路径不再用它做经济上限。当前唯一硬夹紧是 `INT32_MAX` 数值护栏；
上涨仍受日速率限制与 default/cost 增量锚约束，下跌以当前价为基准。
稀疏上限确认/扩张状态机仍保留存档 ABI，但在基础上限恒为数值护栏时不会被触发。
非零调价被截断为零且仍有空间时保留一个子单位（仅在贴近数值护栏时相关）。
量化修正最多一个价格子单位，极低价时可以超过相对限速。完整公式见下方动态上限段。

库存压力为负时，只削弱正成本压力并保留 40% 底线支撑：
`cost_positive *= 0.40 + 0.60 * max(0, 1 + inventory_pressure)`。
库存处于健康带（`0.5x ~ 1.25x` 目标库存）时 `inventory_pressure = 0`（保留 100% 成本支撑），
满额过剩（`>= 4x` 目标库存，`inventory_pressure = -1`）时仍保留 40% 成本向上阻力；负成本压力不变。
当价格已低于有效成本锚且处于下跌压力时，跌幅再按 `clamp(price / cost_anchor, 0.25, 1.0)` 平滑阻尼。
非储存物资不使用库存项。原有居民预算需求、企业需求、EMA 和冻结周期保持不变。

### Price V5 小额费用

`GoodsBill` 在当前计费组内累计精确的 `quantity*price/1000`，以整数商及 0..999 的
余数表示，累计费用向上取整；每条明细只支付新旧累计费用的差。零数量为零费用，
正数量／正价格的整组至少收费一资金子单位。不保存跨期余数，也不增加人口×商品矩阵。
单笔国内／跨境贸易、科研采购用同一 `goods_cost` 向上取整；现有有符号税费取整保持不变。
居民按买方／市场／需求优先级／消费税率分组，初次清算和替代清算是独立批次。
生产投入按交易税率分组，最后一次预检的账单直接用于实际结算；建造材料按建造批次合并。
生产者收购沿已有排序按商品累计结算，金额不超过商人预留预算；金银及生产扶持发行保留原有算法。
居民预算使用向上取整的保守报价，实际费用使用实际成交组件数量；不得靠截断实际扣款制造免费交付。
存在消费税时，预算还预留不同税率分组分别取整的上界差额。该保守预留可能使只有一两个
资金子单位的居民暂时买不到本可负担的微量商品；它不改变商品价格，也不是额外扣款。
实际扣款若超过可支用资金，整期以 `household_invoice_exceeds_reserved_cash` 拒绝提交。

消费补贴与家族购买折扣写进订单报价时，必须按 cell 的 `TAX_CONSUMPTION` 车道剩余托管
预算逐单递减配额，顺序与结算调用 `apply_fiscal_tax` 的顺序一致；配额耗尽的订单按原价
报价。家族折扣的申请基数是不含消费税的组件基价，与结算侧一致。每张带折扣报价的订单
另预留一个资金子单位，覆盖「报价按意向量向下取整、结算按实际成交组件基数重算」的
亚单位差。报价承诺的折扣因此始终不高于结算实际兑现的折扣。

小额合并不跨税补贴规则、买方或结算阶段。极小交易存在最多不足一个资金子单位的基础账单溢价，
这是选定的离散货币规则；不能把它解释为物资的最低售价。

PKEC v50 仅接受同版本存档；旧版仍通过统一的
`economy_save_price_v6_requires_new_game` 兼容错误码显式拒绝。

## 数值 ABI

人口为整数 `i64`；资金尺度 10,000；物资尺度 1,000；价格是每完整物资单位的
10,000 资金尺度；比例/满足度为 Q16；率/余数 ABI 为 Q32。尺度写入 schema V2 存档，
改变尺度必须显式迁移。权威状态不保存浮点数。

## v16 企业现金流

提款溢价为 `ceil(principal * 3277 / 65536)`，仅在提款时计算一次；新提款与旧债合并并把期限
重置为六个本格周期。每期应偿额为 `ceil((principal + premium) / terms_left)`，先本金后溢价。
结算顺序为实物投入、产出销售、基础工资、债务、本期奖金、家庭消费。经济收益为现金收入加
实际自产生活价值；现金自由流不含实物收入，因而实物价值不能产生偿债现金。贷款和投入购买是
两笔相反的资金转移，不计铸币或销毁；坏账只移除债权状态，不改变现存货币。

`mul_div_sat(a,b,d)` 在 MSVC 使用 `_umul128/_udiv128`，Clang/GCC 使用
`unsigned __int128`。符号与 magnitude 分离处理，朝零截断；除零或越界饱和并增加
`saturation_count`，不得依赖有符号溢出。

财富/价格弹性使用版本固定的整数 `pow_q16` 近似；环境曲线使用 17 个 Q16 样本线性
插值。不得在权威公式中调用平台 `pow()` 或运行时 GDScript Callable。

## 资金与商品账本

资金账户只有 cohort funds 和 treasury。市场库存属于该地块全部商人 cohort，市场本身
没有现金账户。购买执行：

```text
buyer funds -= actual cost
merchant cohort funds += population-weighted share(actual cost)
market stock -= actual component quantity
```

同一交易内扣款和收入严格相等。显式命令支持 treasury transfer、mint、burn、库存
增减、人口增减、迁移和换签名；V2 游戏行为只依赖显式库存增加，不生成商品或工资。

BUILDING_GRAPH 在居民清算前执行 role-level 自适应工资转账：

```text
living_floor = max(local_base_living_cost, local_profession_living_cost)
contract_wage = bounded_move(previous, max(living_floor, local_contract_wage_ema))
base_due = filled_employee_jobs * contract_wage * epoch_days
base_paid = proportional_post_sale_owner_cash_share(base_due)
owner funds/expense -=/+ base_paid
employee funds/income += stable_prefix_share(base_paid)
```

adaptive 的 living/local target 还受日口径企业可负担上限约束：

```text
daily_operating_budget = full_capacity_daily_revenue / (1 + target_margin)
daily_wage_pool = max(0, daily_operating_budget - full_capacity_daily_inputs)
affordable_wage_per_employee = daily_wage_pool / employee_slots * wage_income_cap_ratio
```

生活成本底线是最低岗位报价；该上限只防止 epoch 总收入被误当成单日收入，并为停产恢复提供同口径反事实报价。

生产只按业主现有资金购买物理投入，不预付工资；产出出售后，同一 owner 对全部 role 比例支付。
最终欠薪只形成诊断和取消奖金，不追溯停止本期生产。随后，
`25% * max(0, revenue - input - base_due - target_owner_profit)` 成为员工奖金池。
基础工资与奖金都是 cohort 间转账，既不改变总资金，也不进入 explicit mint/burn。

企业采购和实际生产使用采购意图与实际活动容量。以下 `input_floor` 公式为历史设计，
仅用于解释旧记录，不是当前软投入算法：

```text
hardness                = input_required_q16 / Q16_ONE
input_floor             = 1 - hardness
input_bound             = input_floor + hardness * local_input_stock_coverage
input_purchase_scale    = max(0, realized_capacity - input_floor) / hardness
purchase_intent_capacity = min(available, owner employment, each critical role employment,
                               owner input-cash coverage, natural-resource coverage)
realized_capacity        = min(purchase_intent_capacity, each input_bound)
business_demand          = unit input * building_days * input_purchase_scale(purchase_intent_capacity)
realized_profit_margin   = (sales - input cost - base wages due)
                           / max(input cost + base wages due, MONEY_SCALE)
```

当前 `input_required_q16=65536` 仍表示硬投入，缺料使相应活动容量为零。对于
`0 < input_required_q16 < 65536`，该值表示额外生产率的最大加成；多个软槽独立相加：

```text
activity_capacity = owners/employees/hard_inputs/resources/climate allowed activity
soft_productivity = 1 + sum(soft_slot_bonus * coverage_at_activity)
actual_output     = globally_scaled_output * activity_capacity * soft_productivity
```

例如 `32768` 的工具槽在无库存时保留100%基础产量，充足时为150%；叠正式1.5x倍率后
分别为原配方的1.5x和2.25x。额外生产率只放大产出，不同比例放大活动、资源和工资。
软输入未采购时不提供加成；其缺货不阻断基础生产。硬输入的采购意图仍可在本地缺货时保留，
而实际活动受库存、资金、人员、资源和状态约束。输入购买量使用 fixed-point 比例缩放，
但只要完整物理需求为正且购买比例为正，实际购买/成本数量至少为1；硬输入不会因低产能
向下截断成零投入免费生产。实现以 `economy_runtime_building_production.cpp` 为准，
历史的 `input_floor=1-hardness` 不再用于当前软投入和开局资源需求。
实际有经营成本的利润率连续三周期 `<= -25%` 后停产；无生产且无成本的纯缺货周期不累计。停产期用当前价格、最低有效输入成本和合同工资计算反事实利润，连续
两周期 `>= +10%` 且业主资金覆盖一栋一周期成本后恢复。

商人采购预算为：

```text
target_inventory_days = 60 days * good_inventory_target_ratio
smoothed_supply_floor = offered_daily_output * (1/2 if survival_good else 1/4)
protected_daily_demand = max(feasible_household_and_business_demand,
                             realized_withdrawal_ema,
                             smoothed_supply_floor)
if protected_daily_demand == 0 and export_ema == 0:
    protected_daily_demand = offered_daily_output  # 首周期供给探测
target = (protected_daily_demand + export_ema) * target_inventory_days
gap = max(target - current_stock, 0)
procurement_budget = opening_merchant_cash * 87.5%
priority = 1 + survival_priority + shortage_pressure + input_reserve_shortfall
good_budget_share = min(procurement_budget, sum(gap * buy_price))
                    * (gap * buy_price * priority)
                    / sum(gap * buy_price * priority)
```

权重只改变有限现金的购买顺序，总预算仍由真实缺口价值封顶；配置库存天数和目标量级不因本轮调整缩小。

默认比例分为：生存必需品 1.50（90 日）、重要民生/医疗能源 1.25（75 日）、
普通原料与工业品 1.00（60 日）、奢侈品约 0.667（40 日）；`cycle_flow` 为 0。
比例在目录加载时一次性编译成 Q16 有效天数，市场热循环仍只读取 dense 整数列。

预算余数按稳定 good ID 和 building group 顺序落位；金银铸币结算不受普通采购预算限制。

普通商人采购完成后，对未售出的可卖余量按冻结本地零售价（受默认基准价封顶）的 5% 托底应收尽收，
不再按目标库存缺口截断，也没有当前生效的 support 月度发行预算。`cycle_flow` 余货
同样在周期内先清算，但不会跨周期留存在市场库存：

```text
supported_qty = max(0, offer_sellable - normal_merchant_purchase)
support_unit_value = floor(min(frozen_retail_price, default_price) / 20)
support_money = max(1, floor(supported_qty * support_unit_value / GOODS_SCALE))
                if supported_qty > 0 else 0
if storage_mode != cycle_flow:
    market_stock += supported_qty
owner_funds += support_money
explicit_money_mint += support_money
```

托底不扣商人资金。`production_output_supported` 和 `producer_support_money_issued` 分别报告接受量
和发行额；当前不能用“预算用尽”解释普通商品丢弃。周期流边界剩余量仍进入真实 discard
sink。金银走全量可卖产出接受与面值发行，`bullion_money_issued` 是
`producer_support_money_issued` 中的子集，分析时不能把两列相加作为总增发。

每次提交严格校验：

```text
country_research_goods_consumed = max(0,
    research_consumed_total_at_close - research_consumed_total_at_epoch_begin)
```

```text
closing_population = opening_population + explicit_population_delta
closing_money      = opening_money + explicit_mint - explicit_burn
closing_stock      = opening_stock + explicit_stock_delta - consumed_goods
                     - country_research_goods_consumed
```

任何误差非零或内部不变量破坏都进入 fatal；不为千万 cohort 创建回滚副本。

不存在按建筑数量无条件发行的商站铸币行为。金银内生发行来自实际接受的金银产出，
受建筑到岗、投入、真实矿藏和实际产量约束；普通产出托底也是独立的显式发行来源。
两者都不能解释为商人支出或政府税收转移。

类别生产投入使用 good-level 效率换算物理消耗：

```text
effective_unit_cost = price * Q16 / efficiency_q16
physical_required   = ceil(effective_required * Q16 / efficiency_q16)
```

候选先受冻结科技与最低质量门控，再按有效单位成本、good stable index 排序选择。goods 守恒扣除
`physical_required`，不会把低等级工具先转换为通用工具。

## 编译后的需求 ABI

V2 hot loop 不使用旧的逐 rule formula registry。资源在 bootstrap 编译为：

```text
plan_need_offsets
need(priority, base_qty, wealth elasticity/min/max,
     price_quantity_elasticity/floor, quantity_env_curve)
need_variant_offsets
variant(preference, price elasticity, preference_env_curve)
variant_component_offsets
component(good_id, qty_per_need)
```

平均按 16 needs 设计，plan 硬上限 32；每 need 最多 8 variants，每 variant 最多 4
components。`fixed_per_capita` 等旧 FormulaDefinition 仅保留 ABI/数学回归兼容，不在
Market V2 household hot loop 调用。新增 V2 行为应扩展版本化 native kernel 和 catalog
schema，而不是注册 GDScript 公式。

## 数量、替代和互补

需求量由人口、人均财富幂函数、民族 need factor、sample-day 环境曲线、周期天数和 need 总量价格
因子相乘。variant 权重由基础偏好、价格弹性和偏好环境曲线决定，再以稳定整数份额拆分 need；其
归一化 composite 价格分数再按 `price_quantity_elasticity_q16` 求幂并应用
`price_quantity_floor_q16`。这一因子按 market×need 预计算，不在 cohort hot loop 重复求幂。
主食与衣着使用较低弹性和正下限，仍随市场价与人均存款缩量；蛋白质及非刚需没有刚性购买下限，
当所有替代品都昂贵时可以接近零。一个 variant 的
多个 components 是互补 bundle，实际 bundle 数取各 component 可供量的最小值；同一
need 的 variants 是替代品，首选不足只允许一次 fallback，防止组合搜索爆炸。

主食、蛋白质、蔬果和衣着另算冻结生存量：

```text
survival_required = population * survival_household.base_qty * N
survival_required *= ethnicity_factor * sample_day_environment_factor
clearing_desired   = max(elastic_desired, survival_required)
```

它不乘财富或价格 composite。生产者自留和死亡分母读取同一结果，避免销售收入改变最低生存标准。

三类生存食物是互相替代的子篮子（任一完整即可活命），因此 `survival_required` 下限只给
接近最便宜在库价格水平的食物 need。每个市场按 need 取在库 variant 的最低
`price_index = unit_price / reference_unit_price`，记最便宜者为 `cheapest`：

```text
index == 0 (无在库) 且别的食物在库      -> floor = 0
index > 4 * cheapest                    -> floor = 0,
                                           elastic_desired *= 4 * cheapest / index
否则                                     -> floor = survival_required
```

这样某一食物价格失控（如猎物打光后肉价涨到上限）时，家庭转买便宜的采集物/主食，该 need 的
支出被限制在 4 倍便宜价格水平内，不会把整格存款吸进商人账户。`cohort_food_required`、
饥饿满足度和死亡分母仍用原始 `survival_required`。

资金和库存短缺使用累计前缀商：

```text
allocation_i = floor(prefix_i * available / total)
             - floor(prefix_(i-1) * available / total)
```

顺序固定为 market、cohort slot、need priority、variant、component。该方法精确耗尽可用
额度且无逐单位余数循环。

## 生存、出生、劳动与死亡

目录仍保留主食、蛋白质和蔬果三个内部子 need，以表达营养、价格和技术替代；生存判定把它们
按实际 desired/filled 数量合并为一个食品篮子。衣着单独计算，数量先乘 17 点温度曲线；最热端
允许曲线为零，因此无需衣着也视为满足。权威 Q16 值为：

```text
balanced_food_sat = sum(food_filled) / sum(food_desired)
best_food_sat = max(staple_sat, protein_sat, produce_sat)
food_sat     = max(best_food_sat, balanced_food_sat)
clothing_sat = clothing_desired == 0 ? 1 : clothing_filled / clothing_desired
cold_exposure = max(clamp((0.5 - temperature) * 2, 0, 1), snow_cover)
cold_clothing_ceiling = 1 - cold_exposure * (1 - clothing_sat)
survival_sat = min(food_sat, cold_clothing_ceiling)
starvation_deficit = max(0, starvation_satisfaction_threshold - survival_sat)
```

`survival_sat` 即 `SAT_DIM_SUBSISTENCE`，也是 `needs_satisfaction` 的权威值。
它**只**参与 `starvation_deficit`；饿死是生理事实，税负、储蓄和聚落发展都不得致死。
出生率读取综合满意度；食物可及性只作为诊断，不再对出生率重复乘除。
未解锁的住房/卫生 need 不进物资族分母，也不另开拥挤死亡：

```text
local_net_food_eq = max(0, food_output_eq - food_input_eq)
effective_food_eq = max(0, local_net_food_eq + food_import_eq - food_export_eq)
local_food_capacity_persons = local_net_food_eq / period_days / per_person_food_eq
stock_food_eq = sum(max(0, household_available_food_stock - locked_reserve)
                     × food_equivalent)
stock_period_food_eq = stock_food_eq × period_days / carrying_stock_buffer_days
effective_food_capacity_persons =
    (effective_food_eq + stock_period_food_eq) / period_days / per_person_food_eq
load      = P / max(1, effective_food_capacity_persons)
fertility_land = 1                          if load ≤ soft_start
               lerp(1, death/birth, t)      otherwise
cohort_sat_residual = clamp(rescale(cohort) / sat_cell)
small_country_birth = lerp(1.5, 1.0, clamp((country_population - 40) / 160, 0, 1))
small_country_birth = lerp(1.0, small_country_birth, load_fade)
effective_birth_rate_q32 = birth_rate_q32 × fertility_land × city.birth_factor × small_country_birth × cohort_sat_residual
expected_births_q32 = population × effective_birth_rate_q32 × epoch_days
```

`rescale` 仍按 `satisfaction_birth_reference_q16` 重标定：composite 低于 0.70 时为 `composite/0.70`（下限
`carrying_sat_floor_q16`）；高于 0.70 后线性升到 `satisfaction_birth_bonus_reference_q16`（默认 `55706`，0.85）
处的 `carrying_sat_cap_q16`（默认 `75366`，1.15）。负载超过 `carrying_soft_start_q16` 后，超出 1 的部分按
`1 − t` 渐退，负载 1.0 时归零，因此奖励只加速 `P ≪ K_eff` 时的增长，不抬高承载力上的更替水平。
上述食物流量来自上一完整周期的实际结算；
资源生态储量、地形、气候和建筑加成通过真实产出结果生效；当地可用食品库存另按有限缓冲天数计入有效承载力。
家庭购买属于所有权转移，不得再次加到本地产出；
加工链按输出减投入计量。上一期流量快照进入 PKEC v45 与 `state_hash`。
饥饿死亡公式不变，只读 `SAT_DIM_SUBSISTENCE`。

小国出生扶持以周期开始时冻结的全国人口计算：人口不超过 40 时最高 1.5 倍，40 至 200
之间线性递减，达到 200 后归一；本地食物负载超过 soft start 后，扶持随 `load_fade` 线性退出，
达到有效承载力时归一。无国家归属的地块不领取此扶持。该规则不改变死亡率，也不会提高承载力。

`composite_sat` 的八维度定义、权重契约与生存闸门见
[综合满意度运行时](./satisfaction-runtime.md)。

实际生活消费（2026-10-18）：basic/comfort/luxury 使用 `actual_filled / living_target`。
`living_target = population × base_qty × elapsed_days × environment × ethnicity`，不随财富、
价格弹性和预算缩减；库存短缺不删除分母。类别权重预算为消费70%、财务20%、税负5%、
发展5%，职业权重在类别内部归一。综合分额外受 `basic + (1-basic)×0.20` 限制。
存款月数只评分储蓄，缺少成本估价不再自动给满分。未适用消费维度对外为-1，存储为0。
完整契约见[综合满意度运行时](./satisfaction-runtime.md)。

周期开始时仍存活人口先就业和生产，不用上周期满足度削减劳动力。
职业默认出生率为每日 Q32 `2353407`（约 20.0%/年），基础自然死亡率为 `882528`（约 7.5%/年）。
自然死亡率先乘所在国家冻结的 `country.population.death_factor`（科技 Modifier，`[1/3, 4]`；未解析的
stat 视为 1），所以科技可以把它压到 2.5%/年；

```text
base_death_rate_q32 = death_rate_q32 × modifier_factor_q16(country.population.death_factor) / Q16
```

`base_death_rate_q32` 同时用于更替生育率和饥饿死亡的叠加底数。石器开局综合满足度 0.85 时净增长约
`20%×1.15 − 7.5% ≈ 15.5%`/年；贴上格承载力后出生落到更替（`base_death_rate/birth_rate`）。库存按 `carrying_stock_buffer_days`（默认 30 天）折算为有限期食物流量，
并扣除生产/建设锁定量；`carrying_soft_start_q16` 默认值为 `58982`（约 90%），使人口接近有效承载力前保持更长的增长窗口。同一 cell
内按 ethnicity 汇总 `expected_births_q32`；整数部分直接出生，Q32 小数部分写入每格每民族的
`birth_residual_q32` 并跨周期累计，由 PKEC 持久化。
新生人口在结构提交末尾合并到 `unemployed|eth`，资金、收入和就业均为零。

默认饥饿满足度阈值是 50%；
低于阈值的缺口乘 `starvation_death_rate_q32`，与 cohort 的既有 Q32
死亡率及 `demography_residual` 合并后按周期天数确定性取整。死亡计入 `births/deaths` 和人口
守恒；每个仍有市场库存的地块至少保留一名人口，避免产生无所有者库存。

## 价格

每个商品以 `period_demand/N` 更新居民需求 EMA；effective alpha 为
`min(1, daily_alpha*N)`。Price V5 的总需求是居民需求 EMA 与稀疏企业投入需求 EMA 之和；
供给使用建筑实际 offer（含托底入库和周期流丢弃、排除业主留用）EMA。每个活跃 `(cell, good)` 只维护一条稀疏信号，
不存在 `market×good×building` 稠密矩阵。

资源容量单位边界：目录编译阶段的 `building_resource_ecology_capacity` 已经按
`GOODS_SCALE` 转为运行时整数单位。生产阶段用剩余储量计算开放获取密度时必须直接与该容量相除，
不得再次乘 `GOODS_SCALE`；重复换算会把满储量产能压低约千倍，并通过投入价格和维护费传播到整个经济。

```text
excess = (total_demand - offered_supply) / max(GOODS_SCALE, total_demand + offered_supply)
inventory = (target_inventory - stock) / max(GOODS_SCALE, target_inventory)
cost = confidence * (cost_anchor - price) / max(cost_anchor, price)
pressure = w_excess*excess + w_inventory*inventory + w_shortage*shortage
         + w_cost*cost + w_idle*inactive_reversion
elastic_pressure = pressure / demand_price_elasticity
```

成本锚来自实际原料成本、应付合同工资与 `target_operating_margin_q16` 目标利润，按显式 output
cost share 或参考产值份额分摊；`adaptive` 合同工资已由基础生活篮子、岗位生活篮子和当地工资
EMA 形成硬下限，因此生活成本通过工资进入成本锚，不再另加一个会重复计算的价格项。金银法定
发行品不使用零售成本锚。库存低于目标且仍有需求时，成本锚同时成为受单日最大涨幅约束的价格
下限；库存已经堆积时仍只保留软压力，不阻止降价清仓。供给不足时软成本项置信度随供给降低，
避免没有成交的理论成本无条件强推价格。
无需求、无供给、无库存的商品缓慢回归目录默认价。

企业在 ACTIVE 状态下按上一周期 `sold / (sold + discarded)` 调整下一周期计划利用率，并使用
`supply_price_elasticity_q16` 作为响应增益。丢弃率不超过 1% 时视为定点舍入噪声并向满产恢复；
任一产出的 `max(0, stock - production_input_reserve)` 低于 `max(1 商品单位, max(realized_withdrawal_ema, demand_ema) × N)` 且短缺率至少 12.5% 时也主动向满产恢复。真实丢弃或托底后仍高于正常目标的
库存会按市场吸收能力收缩利用率。耐储商品保留 1/32 的探测产能，易腐/周期流商品保留 1/6；生存食物组再按同一业主人口跨过饥饿阈值所需的自留量计算动态利用率下限，并取较高者。只有连续严重亏损状态机能完全停产。最低生存自留按业主实际生产的单组分食物/衣物重新归一化，不向无法自产的替代品分摊配额。

利用率的可负担需求为居民 `demand_ema + business_demand_ema`。短缺恢复比较该总需求与
`realized_withdrawal_ema`，而不是只读取居民 `last_shortage_q16`；企业专用工具和中间品即使没有
家庭需求，也会按真实下游采购缺口恢复供给。已实现利润的成本分母包含实际到岗业主在本周期的
最低生活费，以及输入成本和应付基础工资；奖金仍是利润分配，不在奖金计算前重复扣除。

生产投入预留先对同组互补投入求共同可执行比例，按该比例同步缩放每项预留；同一商品被多个槽位选中时先合并需求，防止超额锁库。非生存产出若消耗生存食物，则整套投入不在家庭清算前预留，家庭先满足生存需求，建筑生产阶段再使用余量。`production_input_reserve_shortfall` 累计期望预留未能组成完整配方的差额，以及本期生产消耗后实际库存低于既定预留的差额。

价格变化先应用 good-specific `price_adjust_q16` 与单日 max rise/fall，再以
`daily_change*N` 做确定性一阶冻结积分，最后应用绝对 min/max。该算法避免对每个
market-good 做 N 次反馈或幂运算；误差由版本化 `production_income_consumption_v12`
近似契约显式控制。

cohort income EMA 同样读取周期净收入日均值，effective alpha 为
`min(1, N/8)`。`epoch_income/expense` 保存周期总额。

## 新内容 SOP

- 新 good：新增 `GoodProfile`，配置默认价、上下限、EMA、目标库存、压力权重与日涨跌幅。
- 新职业：新增 `ProfessionProfile` 并指定默认 consumption plan。
- 新民族：新增 `EthnicityProfile` 与稀疏 need modifiers。
- 新 need/bundle：编辑 `NeedProfile`/`ConsumptionPlanProfile`，保证稳定 ID 与上限。
- 新环境影响：新增 17 点 `EnvironmentDemandCurveProfile`，选择四种已捕获 signal。
- 新 native 数学：增加 schema/version、golden、scalar/batch 等价和 microbench，并重编 DLL。

`GoodProfile` 还必须校准需求价格弹性、超额需求/成本锚/闲置回归权重以及企业需求、供给、
成本 EMA alpha。`BuildingProfile` 必须配置目标营业利润率与供给价格弹性；多产出配方只有在
默认参考产值分摊不合适时才填写 `output_cost_shares_q16`，其总和必须严格等于 Q16_ONE。

## 贵金属发行与周期流账本

金银 producer offer 使用目录固定面值，而不是本地价格或 merchant funds：

```text
issued = floor(accepted_goods * monetary_issue_value / GOODS_SCALE)
owner_funds += issued
explicit_money_mint += issued
market_stock += accepted_goods
```

只有 stable ID `gold`、`silver` 可配置正发行值。`bullion_money_issued` 等于金银分项发行额之和；
早期 merchant 矿点因此把发行额直接交给矿点业主，后期 industrialist 矿山同样遵循此公式。
金银后续交易是普通 cohort 间转账，不再次 mint。周期流物资在 utility prepass 进入 MarketStore，同周期工业输入照常计入
`production_inputs_consumed`；周期末剩余量计入 `cycle_flow_discarded`，因此 goods 守恒为：

```text
closing_stock = opening_stock + explicit_stock_delta + accepted_output
                 - household_consumption - construction_inputs
                 - production_inputs - maintenance_goods
                 - production_output_discarded
                 - cycle_flow_discarded - country_research_goods_consumed
```

所有生产业主按本 cohort 的普通 desired need quantity 和正常 variant 得分份额留用自产物资；
多组件 variant 按组件分别判定：业主自家产出的组件自留，未产出的组件仍走市场购买。食物额外留足饥饿阈值热量，并先匹配原消费计划的
精确 variant；剩余自产食物可跨三类食品计入紧急生存热量，但不改变各 need 的普通满足度或
最差 need。衣物另按冻结温度/积雪造成的寒冷暴露反推最低比例。
剩余商品进入本地市场，与其他 cohort 共同清算。
留用仍是同一周期内的生产 source 与 owner consumption sink：实际消费量同时计入
`production_output_retained` 和 `owner_output_consumed`，两项在 goods audit 中对消；未消费留用品
直接进入 `production_output_discarded`，不进入 closing stock。自用不产生现金支出或商人结算，
但按冻结零售价计入业主 `epoch_in_kind_income`，并按商品加入 `realized_withdrawal_ema` 的实际吸收量。

居民预算清算前，运行时按每个 ACTIVE owner-lot 的建筑数、周期天数、已到岗业主比例、计划利用率
和冻结单位投入成本计算下一周期营运资金。该金额仍属于 owner cohort，只从本期家庭下单预算和
最终支出上限中扣除，不产生资金转移；`owner_working_capital_reserved` 报告本周期受保护总额。

生产投入另有商品侧预留。运行时按建筑数、周期天数、计划利用率和每槽 `input_required_q16`
向上取整下一周期实际需要购买的物理投入；当计划利用率低于软输入的无货产能底线时，该槽不预留。
对每个 input slot 优先选择库存覆盖率最高、再按冻结有效价格和 stable ID 决胜的可用候选；同组互补输入按共同可执行比例缩放后聚合为稀疏 `(cell, good)` 预留。同一建筑 CSR 遍历还写入维护/建造预留：作者日量 × count × epoch_days，并与一座建造 BOM 取 max；空维护配方按部门地平线摊首选建造货。日维护现金进入投资 `daily_operating_cost` 与实现利润率。业主在工资后向商人购买，买不起只记 unmet。

可存非铸币品在库存低于 1.2×目标时保持 continuity 收购配额，不再只覆盖生存品。

```text
household_available_stock = max(0, stock - max(production_input_reserve, construction_material_reserve))
merchant_inventory_target = max(normal_target, production_input_reserve, construction_material_reserve)
exportable_stock           = max(0, stock - max(production_input_reserve, construction_material_reserve))
```

预留本身不改变库存所有权，也不是 goods sink；居民和国内贸易只能清算预留以上的库存。缓存由建筑
与周期计划确定性重建，不进入 PKEC 字节布局。报告和 CSV v10 发布预留总量、期望与结算末受保护库存之差及逐商品家庭
可用库存。

## 2026-07-20 endogenous owner investment

价格驱动的资本评估只允许已满员 industrial owner-lot 扩建。collector 的容量由自然资源
可行性和显式建设策略决定，service 由人口/贸易拓扑策略决定。industrial 候选门槛为：

```text
margin_gap_q16 >= 0                         # 已达到建筑自身 target margin
planned_utilization_q16 >= 0.75
demand_pressure_q16 >= 0.125
demand_ema - offered_supply_ema >= unit_output / 2
projected_owner_income >= owner_living_cost * 1.10
target_income >= source_income_per_capita * 1.125
required_capital = construction_cost_at_local_prices
                 + input_cost * operating_cycles
                 + one_cycle_base_wages
                 + owner_living_cost * 30
source_funds_per_capita >= required_capital
```

`demand_pressure_q16` 取成交短缺率与正需求缺口比例的较大值。出资人口按 cohort 人口比例携带
资金转入目标业主 signature，随后复用 BUILD：建材从 merchant-owned stock 扣除，建设款从业主
cohort 转给本地商人。每地块每个评估窗口至多一座；service 不参与。零建材适用于 service 商栈，以及
带 `starter.construction`、无日常货物投入的石器建材采集营；industrial 仍必须有显式建材配方。goods audit 继续为：

```text
closing_stock = opening_stock + explicit_stock_delta + accepted_output
                - household_consumption - construction_inputs
                - production_inputs - production_output_discarded
                - cycle_flow_discarded - country_research_goods_consumed
```
## 2026-07-18 owner livelihood and capped procurement formulas

For an owner signature in one cell, the business cash buffer is:

```text
required_household = base_living_cost_per_owner_day * filled_owner * epoch_days
owner_cash_reserve = min(required_household, owner_cohort_cash / 2)
input_cash_available = max(0, owner_cohort_cash - owner_cash_reserve)
```

Employee base payroll is paid before this buffer is applied. Profit bonuses use
the buffered balance. The viability anchor for an owner lot is:

```text
owner_livelihood = base_living_cost_per_owner_day * filled_owner * epoch_days
viability_operating_cost = paid_input_cost + employee_wage_due + owner_livelihood
viability_income_gap = realized_revenue - viability_operating_cost
```

For each offered good, `purchase_cap` is the value of the remaining unchanged
inventory-target gap at its effective bid. The merchant budget is allocated in
priority-weight proportion, but each allocation is capped at `purchase_cap`.
Cash released by a cap is deterministically redistributed among the remaining
positive gaps. Every debit remains a merchant-to-producer transfer; the existing
bounded producer-support branch is the only mint in this path.
## PKEC v14 capital and demand identities

The production demand identity is
`desired_input = recipe * building_count * epoch_days * planned_utilization`,
`funded_input <= desired_input`, and
`unfunded_input = desired_input - funded_input`. Desired quantities are signals;
only funded quantities can debit merchant inventory and owner cash.

Owner working capital is a deterministic allocation of existing cohort cash.
The allocator protects `min(livelihood, owner_cash / 2)` and the base-payroll
cash gap not covered by frozen expected sales. Input debits, output sales, and
post-sale proportional payroll preserve the existing money ledger.

Entrepreneurship moves one population unit and exactly `required_capital` from
one non-merchant cohort to the target owner cohort. Any proportional cash carried
by population movement is corrected by an explicit transfer or refund before
construction. Construction then debits real goods, pays real merchant cohorts,
and records every population, funds, stock, expense, and income event leg.

## PKEC v15 rolling audit boundary

Each due cell still applies the same fixed-point five-day formulas. Staggering
changes only which cells transact on a simulation day. Trade escrow and transit
goods remain part of global money/goods totals and daily arrivals transfer those
stocks without waiting for a local settlement. Population, money, and goods
errors must be exactly zero after every daily publish, not only after all five
phases have run.

## PKEC v15 production parallel reduction

Parallel building production does not change any Q16, money, goods, resource,
wage, merchant, support-mint, or bullion formula. Each due cell owns disjoint
authoritative lanes, so workers apply real transfers directly without atomics.
Only cell-local saturation counters, additive diagnostics, retained-output rows,
cashflow drafts, and trace drafts enter `ProductionResult`. Native then reduces
results in stable cursor order with the existing saturating operators; the
working-capital error bound remains a maximum rather than a sum.

Consequently the audit identities are unchanged:

```text
population_error == 0
money_error == 0
goods_error == 0
explicit_money_mint == producer_support_money_issued + bullion_money_issued
```

Worker dispatch is not permission to approximate cash, goods, population, or
resource conservation. Controlled approximation remains limited to the already
documented fixed-point planning bounds and rolling observation latency.

## 2026-07-20 investment viability and rolling employment diagnostics

Employment totals are derived per cell and per rolling epoch. Recomputing one
cell first removes that cell's cached contribution only when the cache belongs
to the current epoch, then adds the replacement. Structural reconciliation may
therefore run on a non-due cell without subtracting a contribution that has not
yet been published; global owner jobs, employee jobs, and unemployment remain
nonnegative derived diagnostics and do not enter PKEC or the state hash.

Endogenous investment reviews each `(cell, building_type)` as one aggregate.
For each output, installed daily capacity is:

```text
installed_capacity = unit_output_per_day * installed_building_count
ordinary expansion requires demand > installed_capacity * 1.10
survival expansion requires demand > installed_capacity * 1.05
```

Any positive marginal output deficit with positive projected utilization may
enter economic viability evaluation. Historical sell-through is an absorption
estimate for projected cash revenue, not an independent 80% entry gate;
discard is a production/utilization diagnostic, not an independent 10% veto.
Pending construction, suspended capacity, owner vacancies, materials,
resources, input chains, sponsor cash, and installed-capacity sufficiency retain
distinct rejection codes. A suspended owner lot retains no production claim,
hires no employees, and produces nothing. An active owner vacancy is resolved
only by the employment pass and cannot reserve or transfer investment capital.

For one proposed building at planned utilization `u`:

```text
variable_cost = (daily_inputs + daily_employee_wages) * u
owner_livelihood = owner_daily_living_cost * owner_slots
operating_cost = variable_cost + owner_livelihood
required_revenue = operating_cost * (1 + target_operating_margin)
profit = revenue - operating_cost
payback_days = ceil(required_capital / profit)
required_capital = construction_cost
                 + daily_inputs * operating_cycles * epoch_days
                 + daily_employee_wages * epoch_days
                 + owner_livelihood * 30
```

Revenue must cover owner livelihood and the target markup over operating cost;
the former `profit / revenue` comparison is not used. For each cash-qualified
same-ethnicity cohort:

```text
current_income = max(income_ema, 0) / cohort_population
income_gain = projected_owner_income - current_income
investment_probability_q16 = clamp(income_gain / projected_owner_income, 1, 65536)
```

Only a positive `income_gain` is eligible. The probability roll is a stateless
deterministic hash of `seed/day/cell/building_type/source_signature`, so replay,
save/restore, and worker/scalar behavior remain identical. Same-profession
owners may reinvest directly. Cross-profession winners move one person to the
configured owner signature; the final local merchant cannot move. All arithmetic
remains saturating fixed point and every approved build still performs real
cash, construction-stock, and merchant-income transfers.

### Marginal-output investment signal (v6)

For every building output `g`, investment derives persistent pressure `P_g`,
single-building utilization `U_g`, current sellable output `Q_g`, merchant cash
purchases `M_g`, and discarded output `D_g` on the same sparse `(cell, good)` lane:

```text
driver_strength_g = max(P_g, U_g)
sell_through_g = M_g / Q_g
discard_g = D_g / Q_g
```

The driver is ordered by strength, pressure, utilization, then stable good ID.
The driver must have a positive marginal deficit and positive utilization.
Producer support and owner retention never enter `M_g`. Expected revenue sums
each output after applying its own historical merchant absorption, or its
persistent deficit when no history exists. Thus weak sell-through can still
make the margin or payback calculation fail without being treated as proof of
unprofitability by itself. Discard remains visible to utilization feedback and
diagnostics. `investment_min_shortage_q16` and
`investment_min_utilization_q16` remain serialized policy fields for PKEC
compatibility but no longer gate candidate entry or normalize ranking.

## ACTIVE owner job income reallocation

After unemployed-pool hiring, remaining ACTIVE non-service owner vacancies use
the same relative-income probability without creating construction or capital flow:

```text
projected_owner_income_per_day =
    max(0, frozen_expected_revenue - frozen_inputs - full_employee_wages)
    / (full_owner_slots * epoch_days)

owner_job_probability_q16 = clamp(
    (target_income - source_income) / target_income, 1, 65536)
```

Targets require positive projected income; sources must be ACTIVE, available,
non-service, same-ethnicity groups with at least one owner. The deterministic roll hashes
`seed/day/cell/target_group/source_group`. A group can participate in at most one
successful movement per epoch. Same-profession movement changes only group fill;
cross-profession movement transfers one cohort member and its proportional funds,
income EMA and slow income baseline EMA, current income/expense/in-kind income,
epoch tax paid and subsidy received, demography residual, and every satisfaction
column (composite, the eight dimensions, and the worst dimension). No money or
goods are created, consumed, or transferred between accounts by the job decision
itself. When two employers are equally profitable, hire order breaks the tie on
the owner cohort's previous-epoch composite satisfaction; employment runs before
the market pass, so that value is always last epoch's and never introduces a
same-epoch cycle.

## CSV v12 derived balance formulas

The opening-cash ceiling is not a procurement demand measure. CSV v12 reports:

```text
procurement_opportunity = sum(inventory_gap_good * producer_buy_price_good)
procurement_allocated = min(merchant_cash_after_reserve, procurement_opportunity)
procurement_unspent_allocated = max(0, procurement_allocated - procurement_spent)

in_kind_value = retained_quantity_consumed * committed_retail_price / GOODS_SCALE
cash_expense_coverage = cash_income / cash_expense
livelihood_coverage = (cash_income + in_kind_value) /
                      (cash_expense + in_kind_value)
```

In-kind value is a welfare diagnostic, not a monetary transfer. It does not change
cohort funds, merchant funds, the money audit, PKEC v15 bytes, or the state hash.

Utilization still follows realized sell-through, but high discard accelerates the
existing response. A discard rate of at least 25% applies a response floor of 0.75;
at least 50% applies a response of 1.0 when no active shortage recovery is required.
A real shortage recovery signal retains priority, and the existing survival
utilization floor remains authoritative.

## Healthy subsistence and effective-supply investment

```text
healthy_retention = survival_required * survival_production_target_q16 / Q16
livelihood_cash_charge = max(0, owner_livelihood - consumed_retained_frozen_value)
production_input_budget = owner_cash - uncovered_wage_commitment

output_deficit = max(0, household_demand_ema + business_demand_ema
                        - offered_supply_ema)
entry_output_utilization = min(1, output_deficit / candidate_daily_output)
input_period_supply = max(0, stock - existing_input_reserve)
                    + offered_supply_ema * epoch_days
input_coverage = min(1, input_period_supply / candidate_period_input)
soft_efficiency = 1 - required_share + input_coverage * required_share
entry_utilization = entry_output_utilization   # hard inputs only may bind below
throughput = entry_utilization * every soft_efficiency
```

Soft tools are optional productivity: they scale expected throughput, they do not
ceiling the objective activity / entry utilization band. Hard-required inputs may
still bind utilization by one-period stock coverage.

The frozen-value credit is assigned only when retained goods are physically consumed.
It is capped by owner livelihood when computing realized margin and never changes cohort
funds, merchant funds, cash income/expense, or the money audit. Household settlement
already preserves the production input float, so production no longer subtracts a second
livelihood reserve from that same cash.

## Price inventory and numeric guards

```text
price_inventory_days_q16 = max(0, good_target_inventory_days_q16)  # cadence-independent
demand = max(demand_ema, signal_business_demand_ema) + procurement_demand
price_inventory_target = price_inventory_demand * price_inventory_days_q16 / Q16
ratio = stock / max(GOODS_SCALE, price_inventory_target)
inventory_pressure_q16 =
    ratio < 0.50  ->  +(0.50 - ratio) / 0.50           # low-stock warning (+1 -> 0)
    ratio <= 1.25 ->  0                                 # healthy buffer deadband
    ratio <= 2.50 -> -(ratio - 1.25) / 1.25 * 0.50      # mild overstock (0 -> -0.5)
    ratio > 2.50  -> -min(1.0, 0.50 + (ratio - 2.50) / 1.50 * 0.50) # deep glut (-0.5 -> -1)

merchant_inventory_target = protected_daily_flow
                            * good_target_inventory_days_q16 / Q16
base_ceiling = INT32_MAX                      # numeric guard only; ignores reference_max
cap = max(base_ceiling, sparse_state.limit)   # sparse rows are ABI-legacy / inert
soft_start = floor(cap * 4 / 5)
headroom = price < soft_start ? 1 : max(0, cap-price)/(cap-soft_start)
shaped_price = price + (rate_limited_price-price)*headroom # rises only; near INT32 only
final_price = clamp(shaped_price, 1, max(cap, current_price))
```

Catalog `reference_max_price` remains a compiled content column for UI/diagnostics and
legacy catalog validation (`>= default_price`); it does not bind settlement or trade
projection. Price V6 removes the quadratic rise fade. Rises retain the default/cost
adjustment anchor; falls retain the current-price reference and their existing daily
rate limit. Soft headroom damping only matters near the numeric guard.

The sparse cap state machine (30-day confirm / 50bp expand / 10bp recover) remains in
save/hash ABI for compatibility but is not reached while `base_ceiling = INT32_MAX`.
Query and trade forecasts never advance that state.
See [V6 validation](price-v6-validation.md) for funding rules and test results.


## Flow replacement procurement and producer settlement

The merchant inventory target remains the long-horizon stock authority. Procurement now
uses projected post-cycle stock so recurring withdrawals can be replaced before current
stock falls below the target:

```text
forecast_daily = max(realized_withdrawal_ema,
                     household_demand_ema + business_demand_ema)
                 + export_ema
cycle_withdrawal = forecast_daily * epoch_days
projected_stock = max(0, current_stock - cycle_withdrawal)
restock_quota = max(0, merchant_inventory_target - projected_stock)

survival_high_water = merchant_inventory_target * 1.20
continuity_quota = min(sellable, cycle_withdrawal,
                       max(0, survival_high_water - projected_stock))
procurement_quota = min(sellable, max(restock_quota, continuity_quota))
```

`continuity_quota` applies only to survival food and clothing. Stock above the high-water
band receives no continuity purchase, so the mechanism replaces genuine flow without
creating unlimited inventory accumulation.

Existing merchant cash is allocated in strict transient tiers: survival replacement,
production-input reserve gaps, then ordinary inventory. Each tier retains the existing
priority-weighted capped redistribution. After each good receives a quantity and cash cap,
that good's merchant purchase and bounded producer support are distributed among offers in
proportion to sellable quantity using stable prefix rounding. Total quantity, cash, stock,
and mint values remain unchanged by the split and deterministic across worker/scalar paths.

For owner-signature working capital, survival producers receive the full input cost of the
currently executable, expected-to-sell scale before ordinary score filling. Executable scale
is capped by the existing renewable harvest/standing-resource availability and by the same
forecast procurement quota. A physically blocked or overstocked producer therefore cannot
consume pooled owner cash merely because its output is classified as survival.

## Suspended producer restart and liquidation gate

```text
settled = last_output > 0 or last_input > 0 or last_resource > 0
          or last_resource_generated > 0
advance_suspension = (settled and realized_margin <= severe_loss_threshold)
                     or (filled_owner > 0 and not settled)

restart_executable = physical_inputs_available
                     and natural_resources_available
                     and financing_available
advance_liquidation_review = restart_executable
                             and expected_margin < restart_margin
```

Suspension sets production, owner demand, employment, and input demand to zero but does not
remove the building. A profitable, executable restart records `pending=ACTIVE` and becomes
active at the next frozen settlement boundary. Non-executable reviews reset the consecutive
failure count. A permanently unprofitable suspended group is liquidated only after 73 failed
five-day reviews (approximately 365 days); service buildings do not evaluate these formulas.

## Production climate capacity

All profile inputs and results use Q16 and truncate toward zero through the
shared saturating fixed-point helpers:

```text
fit(signal, optimum, tolerance)
  = clamp(Q16_ONE - abs(signal - optimum) * Q16_ONE / tolerance,
          0, Q16_ONE)

temp_fit = fit(cell_temp_30d, temperature_opt, temperature_tolerance)
water_fit = fit(cell_plant_available_water, water_opt, water_tolerance)
raw_fit = min(temp_fit, water_fit)
bounded_fit = max(profile_floor, raw_fit)
climate_capacity = Q16_ONE
                   - exposure * (Q16_ONE - bounded_fit) / Q16_ONE

total_capacity = min(labor_capacity,
                     input_capacity,
                     capital_capacity,
                     resource_capacity,
                     climate_capacity)
```

Tolerance must be positive; optimum, floor, exposure, signals, fits, and
capacity remain in `[0,Q16_ONE]`. A missing profile is exactly `Q16_ONE`.
`climate_lost_output` is the nonnegative output difference between the feasible
pre-climate capacity and total capacity, after the existing output and Modifier
factors. Climate creates no goods or money and cannot increase baseline output.

## Open-access renewable extraction and optional harvest policy

PKEC v50 defaults renewable extraction to open access. For an extract edge,
the Gordon-Schaefer stock-density term is:

```text
runtime_fit = lerp(1, climate_fit, runtime_climate_fit_weight)
local_capacity = ecology_capacity * runtime_fit
cpue = clamp(frozen_or_remaining_stock / local_capacity, 0, 1)
resource_capacity = min(physical_stock / requested_extraction, cpue)
```

The building recipe represents catchability and full-density effort. Falling
stock therefore lowers extraction, output, revenue, affordable wages, labor
demand, and owner opportunity without an administrative cap. Extraction can
still exceed natural growth and deplete the stock.

`resource_safe_harvest_q16` is an optional managed-harvest policy. Zero
disables it. When positive, all quantities below use resource fixed units and
the shared daily production and investment budget is:

```text
reserve_floor = frozen_reserve[c,r] * resource_min_reserve_q16 / Q16_ONE
harvestable = max(0, reserve[c,r] - reserve_floor)
yield_biomass = min(ecology_capacity[r] / 8, harvestable)
safe_yield_daily = yield_biomass * ecology_growth_q16[r] / Q16_ONE
                   * resource_safe_harvest_q16 / Q16_ONE
epoch_extract_budget = safe_yield_daily * epoch_days
```

All `extract` edges in the same `(cell,resource)` lane share the epoch budget;
`capacity` edges use standing reserve and do not spend it. Investment subtracts
peak daily extraction committed by installed buildings, pending construction,
and candidates already allocated in the same portfolio. Non-renewable entry uses
`reserve / resource_min_horizon_days` as its daily budget. A zero safe-harvest
factor disables the renewable production budget and investment runway gates,
but does not disable CPUE.

## Collectible wage expectation and incumbent mobility

Before employment, each output receives a conservative daily absorption quote:

```text
absorbable = max(household_demand_ema,
                 realized_withdrawal_ema,
                 business_demand_ema,
                 local_or_remote_startup_demand,
                 export_ema,
                 inventory_target_without_candidate_supply - current_stock)
quoted_output = min(planned_output, max(0, absorbable))
quoted_market_receipt = min(quoted_output * merchant_buy_price,
                            current_merchant_cash / epoch_days)
funded_pay_ratio = clamp(
    ((quoted_receipt / (1 + target_margin) - daily_inputs) / employee_slots)
    * wage_income_cap_ratio / contract_wage, 0, 1)
```

Monetary-issue outputs remain governed by their issue value instead of merchant
cash. Candidate output is deliberately excluded from the inventory-target
input, so a newly unlocked recipe cannot create demand for itself.

For an employee role with payment history:

```text
role_expected = contract_wage * last_role_pay_ratio
history_expected = min(contract_wage,
                       (role_expected + min(contract_wage,
                                            cell_profession_paid_wage_ema)) / 2)
expected_paid = min(contract_wage * funded_pay_ratio, history_expected)
```

A role without its own payment history uses
`contract_wage * funded_pay_ratio`; it neither assumes full payment nor inherits
another employer's arrears. Only unemployed hiring receives a one-eighth
contract low-confidence prior, allowing a seed building to establish evidence.
Incumbent vacancy ranking, employee-to-owner comparison, inspector output, and
job-to-job comparison never use that prior. A job-to-job move requires the
relative disposable-income gain to clear the existing profession transition
hurdle and is capped by the cadence-invariant compounded mobility share.
Same-profession moves only rebalance role fill; cross-profession moves preserve
ethnicity and use the existing cohort-signature transfer.
