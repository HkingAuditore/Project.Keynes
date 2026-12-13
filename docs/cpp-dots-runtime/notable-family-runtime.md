# 显赫家族原生运行时

> 人口归属、成员归属账与产业分配的公式、参数与实现取舍见
> [家族人口、归属账与决策器](./family-demography-ledger-design.md)。本页只保留运行时契约摘要。

## 目标与边界

家族系统只模拟对城市经济有可见影响的“显赫家族”，不为全部人口创建对象。未加入家族的人口仍
留在原有 `PopulationCohort` 中，称为匿名人口。`NativeEconomyRuntime` 是家族、成员关系和
建筑所有权的唯一可变权威；GDScript 只编译姓氏目录与策略、提交经济 bootstrap，并执行只读查询。

家族层包含形成、分支迁移、远程开拓、产业扩张、特性与行为偏好、地块威望、城市效果、衰退和消亡。
分支迁移可进入本国已有人口格：同 signature 合并进既有 cohort，本家族已在目标有成员则加强该分支，
否则长出新分支。远程开拓的
冻结路线、在途守恒载荷与跨域领土事务见[家族远程开拓运行时](./family-colonization-runtime.md)，家族内部的重要人物稀疏层见
[家族重要人物原生运行时](./notable-person-runtime.md)。系统仍不包含谱系树、婚姻、继承份额、家族合并、
经理代理或跨国汇款。跨国影响只能通过现有人口迁移和本地投资产生；收入、消费和企业税仍按交易
发生地与 cohort/building 所属地的冻结国家映射结算。

家族文化身份由民族显式映射到稳定文化组。姓氏在文化组目录内按权重确定性抽取；城市家族名只在
Facade 查询边界组合当前 `origin_cell` 的聚落显示名、文化组格式和姓氏文本，因此改城市名只改展示，
不改 FamilyStore 或 state hash。非起源地块分支达到 100 人时，`FAMILY_COMMIT` 按父 stable ID、目标
cell 顺序执行一次整支分裂；membership、cash claim、建筑 ownership 与重要人物只改归属，不复制账本。
玩家地块的分裂先进入下述 v56「分支立族」三选一队列，确认前仍属于母族，不创建子家族。
分裂候选的特性混合采用“去一增一至二”：从父家族稳定排序后的特性中确定性移除一个，再按权重和稳定
hash 从满足前置、排斥、科技/起源门和强度规则的合法池中加入 1–2 个新特性。保留特性保留原强度；新增特性从其
合法 Q16 最小强度开始。子家族 Modifier/Trigger 只依据最终特性和新分支威望重新计算。

## 权威数据模型

`FamilyStore` 是 generation-safe SoA：

- `stable_id`：存档和确定性身份；运行时引用使用 `(generation,index)` 句柄。
- `surname_id + surname_disambiguator`：指向稳定排序的姓氏包，不把显示文本作为身份。
- `founded_day`、可变运营归属 `home_cell`、不可变 `origin_cell`、`origin_ethnicity`、
  `culture_group_id`、`split_sequence`、`decline_reviews`、`flags`。

关系使用两个稀疏边表：

- `FamilyMembershipEdge(family_handle, cohort_handle, people, cash_claim, ...)`。
- `FamilyBuildingOwnership(family_handle, building_handle, owned_count, filled_owner)`。

成员边只表示 cohort 的一个子集，因此对每个 cohort 恒有：

```text
sum(family.people) <= cohort.population
sum(family.cash_claim) <= cohort.funds
```

`cash_claim` 是 cohort 资金中的守恒归属，不是第二个钱包。生产收入、工资、税、消费、补贴和迁移
仍只改原有 cohort/merchant/country 账本；`FAMILY_COMMIT` 对每个 cohort 做一次归属账结算：
`Δ = funds − funds_basis`，其中自家建筑的业主净收入按家族实际占用的业主岗归给该家族，其余
`Δ` 按人数分摊，然后把 `funds_basis` 设为当前资金。结构性移动（迁移、开拓、商人拆分、投资
资本划拨、施工支出）显式平移 `funds_basis` 或直接记到 sponsor 家族的 claim，不会被误记为收支。
`Σ claim > funds` 时按比例压缩并记 `family_ledger_clamps`。因此家族财产查询不会重复计入
money audit，也不会绕过税务。成员人数只经由出生/死亡归属、按比例外流、立族吸收与依附招募
事件变化，提交阶段只做向下兜底（`family_reconcile_corrections`）。

建筑组仍按 `(cell, building_type, owner_signature)` 聚合。家族所有权是附着于稳定
`BuildingIdentityStore` handle 的 `owned_count`，不会把 `family_id` 放入建筑组 key，从而避免
家族数量放大生产热循环、市场信号和建筑 CSR。

## 特性、偏好与地块威望

恢复校验中的核心特性数量只执行 catalog 上限，不把初始抽取下限当成终身不变量。
分家可以移除一个继承核心特性，新增项标为附加特性，因此后代可低于初始下限，
连续分家或 replace policy 也可使核心数量为零。恢复保留原 trait ID、强度与 core 标记，
不补抽特性；资格、顺序/重复、强度、前置与互斥检查继续执行。

`FamilyTraitCatalog` 在冷启动将 stable ID、产业部门、类别、替代类别和语义标签选择器展开为
dense ID CSR。建筑、职业、需求、商品和自然资源 profile 可提供 `semantic_tags`；native 热循环
只读取 exact dense edge。家族成立时按 `world_seed + family_stable_id + trait_catalog_version`
确定性无放回抽取 2–4 个核心特性及 Q16 强度；核心特性不可删除。附加特性只通过按
`effective_day/priority/sequence/submit_order` 排序的命令授予、移除或调强度。

当前默认目录由 `data/economy/family_official_buffs.json` 冷启动 hydrate 进
`default_family_traits.tres` / `default_family_effects.tres`（薄包装，traits/effects 数组为空）。
正式内容为 98 条偏好（C/I/J）加 69 条效果（`E001`–`E069`，含邻格空间联动 `E050`–`E055`、同行政区划/共同市场联动 `E056`–`E062` 与行为转化飞轮 `E063`–`E069`）。互斥组覆盖暴食/节俭、肉食/菜食、进步/守旧、
精明/老实、多子/少子、百业/一业、抱残/兼收/破旧、城乡互哺/虹吸都会、商帮共治/世族倾轧、首府总商会/强干弱枝/离城坞堡等轴；同轴多条消费偏好可以共存，靠 4× 乘积帽
限制极端叠乘。编译器会把设计表的 X 取值范围同步到实际 Q16 抽取范围，避免玩家看到的数值与运行时强度不一致。选择器依赖建筑/职业 `semantic_tags`；城市制造/能源/知识产出走
`economy.city.building.*_output_factor`。改目录身份会改 `family_trait_catalog_hash`，
旧存档按 catalog mismatch 拒绝，不做隐式迁移。

`FamilyCellInfluenceStore` 为 `(family, settlement cell)` 保存 generation-safe 分支。只要本地仍有
成员、现金 claim 或建筑所有权，分支就存在。威望分固定为：

```text
25% * population_share + 35% * cash_share + 40% * building_asset_share
```

三个分母分别包含地块全部人口、资金和已建建筑重置资本估值；零分母维度贡献 0，不重新归一化。
建筑估值使用冻结本地价格的建材成本加标准运营资本，包含暂停建筑，不含待建队列。每 30 日按
稳定分支相位错峰评审，I–V 升级阈值为 2/5/10/20/40%，降级阈值为对应 80%；连续两次同向后
直接切换到计算出的目标等级。

分支另存 `satisfaction_q16`：成员 cohort 的
[综合满意度](./satisfaction-runtime.md) composite 按 membership 人口加权。
**威望公式一字未改**；满意度只作为**晋升**的否决条件——成员满意度低于社会压力阈值 1 的分支
无论掌握多少现金与土地都不得上升。降级永不被阻塞，因此这只会减慢晋升。
`get_family_branches` 与 `family_branches` 字典同时发布 `satisfaction_q16` /
`satisfactions_q16`，该列进 family state hash 与 PKEC v41。

行为偏好不随威望缩放，只在合法投资、职业迁移和 cohort 消费候选中调整 Q16 分数，不能绕过
科技、资本、建材、资源、岗位或盈利门槛。`FamilyBehaviorPreference` 复用 `EffectCondition` IR；
条件只在 `FAMILY_COMMIT`（以及随后的 CSR 重建）对 `(family, cell)` 求值，失败则该边本轮因子为 1。
通过的边冻成 family→`(cell, score_term, axis, dense_id)` CSR + Q16，投资/招工/消费热循环只读这张
表，禁止按候选重跑条件或扫描全部 trait roll。`score_term` 冷编译为 packed 列：候选权重、税率敏感度、
本地储量分位、`upgrade_tier`、本地热门、职业流动率；这些标量在候选循环里几次 `mul_div_sat`，负向
流动率必须降低实际迁出人数。乘积帽默认 4×。商品偏好按家族人口占 cohort 的份额合成，并同时影响
variant 份额和普通需求量；生存需求下限不下降。投资建设持久保存 sponsor family。

成员、所有权和 cell 反向索引是权威 CSR；产业统计、影响力、行为因子和 owned-output 是派生缓存。
`FAMILY_COMMIT` 先完成所有权威 CSR 与生命周期变更，再按“产业统计 → 影响力 → 行为因子 →
owned-output”发布派生层。产业统计 / 影响力 / owned-output 与 `_family_indices_dirty` /
`structure_changed` 以及 `FAMILY_INFLUENCE_REFRESH_EPOCHS` 同门，禁止每个 epoch 无条件全表重建。
禁止每次 `rebuild_family_indices()` 顺带重建整张行为表。行为缓存用
traits / effect bindings / influences / condition metrics / home-cell dirty reason 驱动；存在动态行为条件时
每个日界最多重建一次，无变化的中间调用直接跳过。一次重建为首次遇到动态条件的
`(family, cell)` 惰性构造一个 `FamilyCellContext` 指标 slab，后续条件 trait edge 复用该 slab；禁止每条 edge 重复扫描人口、建筑、
资源和影响力表。`family_learning` 对职业的逐项复制压成一个
profession-class selector，查询时以 `_profession_class_index` 匹配，精确职业 selector 语义保持不变。
报告字段 `family_behavior_cache_rebuilds/skips/ms/last_dirty_reasons` 与
`family_behavior_class_row_count` 用于检查是否回退到重复全量物化；
`family_behavior_metric_contexts_built` 应随 family-cell 数增长，
`family_behavior_condition_edges_evaluated` 则记录复用这些上下文的条件边次数。

2026-10-15 hotloop v23：上述惰性 slab 原先仍无条件计算全部 37 项；Effect
发布虽已过滤 metric mask，helper 也仍计算全量。现从条件 IR 的比较操作数冷编译
每 trait mask，在重建时按实际家族 traits 求并集。`fill_family_behavior_metrics`
按 mask 门控依赖扫描；Effect 发布传既有 mask，冻结直接政策只请求实际读取的
失业率、异地分支数、人均现金比或部门信息。不改变日界时效、trait 顺序、阈值、
整数舍入和行为 CSR。`PK_ECONOMY_FAMILY_METRIC_MASK_DISABLE=1` 选全量参考路径，
`PK_ECONOMY_MEMO_VERIFY=1` 核对全部被用到的指标和条件结果。
`family.behavior_cache` 记录重建耗时，`family.behavior_metrics` 记录实际指标数。

核心特性抽取、分家新增特性与 FamilyEffect 随机池共用科技前列：`FamilyTraitDefinition.prerequisite_technology_keys`
与 `FamilyEffectDefinition.prerequisite_technology_keys`。空前列通过；默认 AND
（`cell_has_all_requirements`）。设计表「或」条件把 `prerequisite_technology_any` 编成 ANY
（`cell_has_requirements`）。核心抽取与分家合法池用 origin/home cell 求值。官方 Buff 表的
「随机出现条件」编译进该前列；点名作物、产业、知识或贸易的随机池效果同样写入进池门。未解锁特性
仍可通过附加特性命令授予。改 catalog hash 会拒绝旧档，与现有约定一致。

## 家族效果目录与执行

`FamilyEffectDefinition` 是纯 authoring resource，只在冷启动编译为共享 `EffectDefinition` IR。
它声明六类来源（Trait、随机池、事件、玩家命令、科技、国家状态）、六类目标（家族、分支、
聚落格、国家、气候格、格内建筑/商品/资源）、五类运算、三类生命周期、五类 stack policy 和
空间 target selector（`0..7` 含 `NEIGHBORS_R1` / `NEIGHBORS_R2`，以及 `18..20`：`NEIGHBORS_R1_ONLY` 仅一环邻格不含源格、`SAME_ADMIN_DISTRICT` 同行政区划全部格、`SAME_DISTRICT_HINTERLAND` 同行政区划非治所下属格；区划拓扑变更通过 `_lineage_district_fanout_dirty` 动态协调增退绑定）。`default_family_effects.tres` 是指向官方 JSON 的薄包装；玩家新立族（含首都）按 `_build_policy.dual_percent` 指定数量，默认单/双 80%/20%，配对不足保留单项，空池不伪造效果。普通自动路径按 `15% 无效果 / 65% 单效果 / 20% 双效果` 确定性抽取独立效果（未指定数量的自动 `starter_floor` 路径保底 `>= 1` 条，分布为 `75% 单效果 / 25% 双效果`；`absorb_all` 分家可在继承母族效果后再叠抽 1 条，单家族硬上限 `FAMILY_MAX_EFFECTS_PER_FAMILY = 3`，严格校验双向 `exclusion_keys`）。小型测试目录保留原有确定性抽取语义。官方 69 条效果的威望倍率由 `tools/generate_family_official_buffs.py` 的 `FAMILY_DEF_BASE` / `mag_abs()` 从“绝对档位增量 ÷ 定义基础增量”算出，定义值取该效果的最高档增量，因此“定义增量 × 档位倍率”必须等于 `family_official_buffs.md` 的文案；档次、触发门槛、扩散范围、持续时间与堆叠上限随档位变化的有无取决于运行期是否支持（知识扩散按威望切 本地/距离1/距离2；时代鼓舞为固定持续时间；共用水利按Ⅰ至Ⅴ持续 1/1/2/2/3 日，与联渠共耕的当日加成分开；百年老店为固定 6 层）。改档位数值时同步改设计表、定义值与触发目录三处。威望缩放的投资/出生/降雨门槛/抗寒容量在
`FAMILY_COMMIT` 冻成 `_family_investment_factor_q16` / `_family_birth_factor_q16` /
`_epoch_cell_rain_event_threshold_q16` / `_epoch_cell_cold_capacity_factor_q16`，热循环只读。
「开枝散叶」按 membership 人口加权出生，禁止写 `economy.city.birth_factor`。后续内容包只需
追加 JSON/资源，不需要扩展热循环分支。

Trait 引用在 `EconomyCatalog` 冷编译为稳定 effect ID CSR。Economy 按实际 family/branch/cell
稀疏建立 `FamilyEffectBinding`，并只发布效果程序声明使用的 metric mask。dense metric 0–9 已占用
且不得重排：家族强度/人口/现金 claim、分支威望/人口、格温度/降水/短缺/贸易事件/人口。追加 id 只能
接在末尾：10 `cell.landform`、11 `cell.essentials_shortage_q16`、12 `branch.is_local_prestige_max`、
13 `cell.rain_event`、14 `cell.resource_abundance_q16`、15–21 家族自有产业统计、22–36 格级/家族
政策信号（失业、资源类数、制造建筑数、格级部门/全链、采掘、合法建筑种类、空缺职业、分支数、
异地分支、人均现金比、知识建筑、可产玉米）。只对有家族绑定的格子填这些 metric，禁止
`cell × catalog`。发布走既有 branch/cell 反向索引，缺 metric
读 0。EffectRuntime 按
`(target_domain,target_handle,target_generation,stack_key_hash)` 建组，确定性执行
`REPLACE / REFRESH / ADD_STACK / MAX / MIN` 仲裁；同一权威 upsert 幂等，不会把每日协调误当成
新增 stack 或刷新 duration。

目标路由固定如下：Family/Branch 使用 Economy `ENTITY`，SettlementCell 与
BuildingResource 使用 Economy `GROUP`，Country 与 Climate 使用各自 `ENTITY`。producer `161`
的 Family/Branch handle 在 Modifier safe commit 前再次向 Economy 校验 generation；陈旧目标返回
`modifier_family_effect_handle_stale`。精确 selector 在冷边界强制绑定对应 stat：

```text
good     -> economy.city.good.<id>.output_factor
building -> economy.city.building.<id>.output_factor
resource -> economy.city.resource.<id>.regen_factor
```

商品输出采用 shared-per-good 加稀疏 `(cell,good)` CSR override；建筑类型复用现有按 type cache，
资源复用冻结 regen cache。不存在 `cell_count * good_count` 新矩阵。所有 cache、binding 反向索引和
stack group 都是 transient；权威实例/事务由 PKEF 保存，家族/分支与环境 lane 由 PKEC 保存。

永久、限时与 EVENT_ONCE 都由 ACK 决定已应用/更新/回收状态。领域拒绝不是生命周期决定：实例保留
最后一次 ACK 状态并排到下一日重试；EVENT_ONCE 只在完整 ACK 后回收，显式 retire 的 REMOVE 被拒绝
后也保持可重试。

威望分档效果在 `FAMILY_COMMIT` 协调到 settlement-cell Economy Modifier bucket 和动态 Trigger
binding。分支/特性/等级无变化时不更新；降级、特性移除或分支消失立即解绑并清 Trigger 累计。
建筑完工与跨 cell 国内贸易事实只发布一次，按 `(event_type, cell)` 扇出。免费建筑不扣资金或
材料但遵守工期、科技、地块和资源预算；`i32_1` 非法时回退施工 fact / payload 的 `type_id`
（好事成双）。人口奖励写显式 `POPULATION_SOURCE` 账本事件。奖励建筑使用负 sequence，不能递归
计入自己的完成触发。守恒型独立效果走 Economy `EVENT_COMMAND`，禁止把现金/人口/商品注册成
Modifier stat，也禁止家族第二钱包：

- `family.absorb_anonymous`（opcode 21）：把匿名人口吸收进本家族 membership，总量不变；或 SET
  吸收加成，后者现在把分支目标占比 `s*` 上调 `加成 × 5%`（不超过 `S_max`），通过出生权重与依附
  招募慢慢兑现，不再每日直接吸人。「开枝散叶」出生因子同时放大 cohort 出生率并乘进家族出生权重。
- `family.purchase_discount`（opcode 22）：只对该家族在 cohort 内的需求份额套买方折扣，价差走
  现有消费补贴/财政 escrow（国库封顶）。无预算则折扣为 0。
- `SETTLE_FAMILY_EXPEDITION.i32_1>0`：开拓 ACK 后打一条可选 `population_reward`。内置开拓事务把
  该值放在 Effect payload[3]，避免改 payload[0] 破坏 CLAIM/SETTLE 的 PKEF 相等校验。
  `family.population_reward` 的 `i32_0=-1` 只把人数冻进家族开拓奖励，不立即铸造人口。

## 形成与消亡

### 人口里程碑与三选一扶持（PKEC v55，v56 扩展见下）

新家族只在地块人口跨过 `family_milestone_populations`（默认
`100, 200, 500, 1000, 2000, 5000, 10000, 20000`，严格升序，至多 255 项）时出现，每个里程碑
至多立一族，每格最多 `family_max_per_cell`（默认 4）族。`_family_milestones_reached[cell]`
记录已兑现的里程碑数；只有成功立族才前进，候选不足时下一次评审重试。普通新家族至少需要
`family_min_founder_people`（默认 30）名创始成员；正式开局首都的 Starter 家族是唯一例外。
`FAMILY_MIN_ACTIVE_PEOPLE=20` 只保留为既有家族的衰退下限。里程碑列表 hash 与创始下限写进
PKEC family policy header，改动会使旧存档 `save_family_policy_profile_mismatch`。

`FAMILY_COMMIT` phase 1 每次提交都扫描全部地块（`review_family_milestone`）。候选建筑必须：

1. 正常营业，存在稳定 building identity；
2. 至少一栋尚属匿名所有，且一栋所需业主岗位已实际填满；
3. 业主 signature 的匿名人口足以提供 `family_min_founder_people` 名创始人。

创始人数 = `min(家庭规模目标, 业主 signature 剩余匿名人口, max(创始下限, 家族余量))`，
家族余量 = 地块人口 × `S_total`(70%) − 地块所有家族人口。利润率、收入、类型、signature 只用于确定性排序，
不再是硬门槛。排序后按 `(建筑类型, 业主 signature)` 去重取至多 3 个产业，生成 3 张卡；产业
不足 3 个时循环复用，但每张卡的 stable_id、姓氏（同文化组内去重）、核心特性
（`roll_core_family_traits`）与随机池效果（`roll_random_pool_family_effect`，卡间去重）都
独立抽取，种子为 `(seed, cell, milestone_index, card, next_offer_id)`。

- **玩家地块**（`family_founding_choice_mode=PLAYER` 且本 epoch 该格属于 `starting_country_slot`）：
  卡组存为 `FamilyFoundingOffer(status=OPEN)`，同格同时至多一组。玩家通过
  `submit_family_founding_choice(offer_id, generation, choice_index, effective_day, sequence)`
  排队；phase 0 `apply_due_family_founding_choices` 按 `(effective_day, sequence, submit_order)`
  校验 generation/状态后置为 SELECTED，phase 1 立族。
- **AI/无主地块或 `AUTO` 模式**：按 `(seed, offer_id, cell, milestone)` 确定性选卡，当场立族，不
  留下待决卡组。玩家地块转手后，遗留 OPEN 卡组在下一次评审自动结算。
- **Country AI 国家地块**：如果该格所属国家有 Country AI 下发的冻结偏好行，phase 1 改用
  `family_founding_ai_choice` 打分选卡。打分项是建筑的已实现利润率、营收、创始人数和
  `(seed, "AIFO", offer_id, index)` hash 抖动，按偏好加权。没有偏好行时（无主地块、AI 关闭、
  非 AI 国家）仍走上面的随机规则。结果完全确定，没有往返交互，也没有模态锁。见
  [Country AI 运行时](./country-ai-runtime.md)。

立族沿用被选卡的 stable_id、姓氏、核心特性；卡上的随机池效果写入
`_family_founding_effects`（按 stable_id 排序的侧表），`grant_random_pool_family_effect`
优先授予它（若与已有效果互斥则回退正常抽取），家族消亡后在 phase 2 修剪。所选建筑失效时
改绑到该格当前最优的合格建筑（身份不变）；连续 `FAMILY_FOUNDING_MAX_FAILED_REVIEWS=6` 次
仍无法立族则作废该卡组（`family_offers_voided`），里程碑不前进，下次重新出卡。未选中的两户
永不出现。

报告计数：`family_offers_opened / family_offers_auto_resolved / family_offer_choice_rejected /
family_offers_voided / family_offers_pending`。查询 `get_family_founding_offers(offset, limit)`
返回卡组、候选的 trait/effect/building/profession 稳定键与 `player_choice`；有排队选择时状态
显示 `SELECTED_PENDING`。`EconomyFacade.family_founding_offers()` 附加家族显示名、建筑/职业
中文名、特性描述与效果当前档文案。

PlayerController 把玩家 OPEN 卡组当作强制模态：锁定其他玩家命令
（`family_founding_choice_required`），暂停时钟并记住原速度，逐个出示队列；时代奖励优先，
二者同时存在时家族卡组隐藏等待。选择提交后状态转 `SELECTED_PENDING`，控制器解锁并恢复原速度，
家族在下一次经济结算出现。锁定状态随 view state 存读。UI 为
`scenes/ui/family/family_founding_dialog.tscn`（ModalLayer，左侧档案纸面板，三户纵排摘要，
一次展开一户的完整家风与五档效果；扶持按钮与详情按钮分离，键盘焦点导航）。家风数值
以文案展示，不绘制强度进度条。镜头安全区域避让展开面板；右侧大档案打开时临时收起为
待决入口，关闭后恢复详情与滚动位置，手动收起优先。展开/收起均不解除扶持时钟锁。

### 家庭规模与吸收

家庭规模按该家族在该格
**全部业主槽**乘以 `family_household_people_per_owner_slot`（默认 256，上限
`family_household_max_people` 默认 1024）计算，因此一槽作坊约 256 人、两槽营地约 512 人，
四槽起碰到 1024 封顶。创始人口只从业主 signature 的剩余匿名人口吸收，并把 `filled_owner`
记为业主槽位数。当日 `FAMILY_COMMIT` 只对**当日新立**的家族再吸收一次：只吸收业主职业的
匿名人口，每个 cohort 至少留 1 名匿名者，并且同一地块所有家族合计不超过 `S_total`(70%)，其余
保持匿名。开局 40 人首都因此仍由采集业主与匿名多数组成。初始 cash claim 按匿名人均资金取得；
首栋建筑的 `owned_count=1`。既有家族不再每日吸收：它们的规模由出生/死亡归属和分支评审时的
依附招募（`recruit_family_dependents`，目标占比 `s*` 高于当前占比时每次评审补 2% 差距）决定，
不新增人口、不改账本总量。`family_max_per_cell` 写进 PKEC family policy header，
改这个值会使旧存档在 restore 时返回 `save_family_policy_profile_mismatch`；
`family_household_*` 不在该 header 里。

正式新游戏是唯一显式例外：`StarterSettlementBootstrap v3` 为每个首都声明一栋采集营地，原生
bootstrap 将其两个实际采集者业主直接建立为一个创始家族，并立即重建全部家族 CSR 与
`FamilyCellInfluence`。`get_family_branches` 因此在第一日 `FAMILY_COMMIT` 之前就有
generation-safe handle；账本命令（含 `family.population_reward` 的 `i32_0=-1` 开拓冻结）
不能等 4 个 epoch 才出现分支句柄。`FAMILY_COMMIT` 在存在 membership 但没有活跃 influence
行时也会补建。该操作不降低全局形成门槛，不增加人口、资金、商品或建筑数量；测试夹具和普通
经济 bootstrap 未提供声明时仍从空家族状态开始。

为防止长驻编辑器仍发出 v2 packet，原生 bootstrap 还会从“`forced_named_cells` 中的首都 +
该地块真实存在的 `gathering_ground`”派生同一声明。仅强制命名、但没有采集营地的测试/普通
bootstrap 不触发。v56 取消日常 FAMILY_COMMIT 的 0..30 天补建入口：原首都家族迁走或消亡后，
后续家族必须走正常扶持，不再静默创建替代 Starter。开局 v2/v3 bootstrap 兼容仍保留。

每个家族按 `stable_id % family_review_days` 分摊生命周期复核。人口归零立即消亡；非 Starter 家族
无产业且人口低于 20 人，连续达到 `family_decline_reviews` 次后消亡；拥有资产的小家族保留，避免
未经设计的家族合并。home cell 取成员最多的分支，同人口时取
较小 cell。空槽采用最低 index 确定性复用，并递增 generation，旧句柄不能指向新家族。

## 业主岗位与职业统计

家族拥有某建筑不等于自动填满业主岗。岗位总数仍由职业钳制决定（家族成员身份只是归因，不是
准入门槛）；每轮 `building_employment` 之后 `attribute_family_owner_employment_for_cell` 确定由谁
占用这些已填岗位：

- 家族持有单元的业主岗优先由同格同 owner signature 的本家族成员占用，上限为持有单元的岗位数；
- 同一 cohort 中已在其他组占岗的成员不重复计入；
- 余下的已填岗位视为匿名单元的业主岗，在 `FAMILY_COMMIT` 按“未占自家岗位的人数”比例分给
  家族成员与匿名人口；
- 分支评审时，若家族在某持有组的业主 cohort 中已无成员，该组的所有权释放给匿名
  （`family_units_released`），避免“有产无人”的所有权。

`FAMILY_COMMIT` 将上述归因回写到成员边，并按剩余成员容量确定性分摊 employee employment。业主归因会钳到 `people`，避免 `owner_employed + employee_employed > people`。
PKEC 恢复对已写出的越界就业/滞后 `population_basis`/`funds_basis` 做同样钳位修复，而不是
一律 `save_family_membership_invalid`。建筑 ownership 同理：清算与拆除会在份额授予之后缩小
`count`，因此 CSR 重建与 PKEC 恢复都按当前 `count` 与业主槽容量钳 `owned_count` /
`filled_owner`，并丢弃归零边，而不是一律 `restore_family_ownership_exceeds_building`。因此 `get_family_snapshot()` 可按 profession 汇总家族人口、业主就业和雇员就业；
这些是 cohort 与建筑岗位的派生归因，不是独立劳动力账本。

## 迁移、投资与经济结算

人口换职业、换 signature 或迁移时，`move_cohort_population()` 先用
`plan_family_membership_move()` 把移出的 `m` 人按人数比例分摊到匿名与各家族边（职业偏好家族
权重 ×2，`career_mobility` 作上限；投资转业与开拓包用 strict 模式先移 sponsor 方），再按
“家族边人均 claim + 匿名人均余额”计算随人移动的资金；由此自然形成家族分支。投资 sponsor
在同一 cohort 内同时考虑各家族（claim − 30 日生活储备）与匿名方（funds − Σclaim − 储备）；家族
sponsor 完工时新增建筑所有权归该家族，资本划拨、商人启动信贷与施工支出记到该家族的 claim。
匿名 sponsor 生成匿名建筑。

所有生产、销售、工资、消费和税务事件继续走原经济流水：

```text
building/market transaction
  -> cohort or merchant funds
  -> source-local tax withholding / fiscal escrow
  -> country treasury commit
  -> FAMILY_COMMIT settles the membership claim ledger and employment attribution
```

家族净资产 = 成员 `cash_claim` + 持有建筑的 `building_reset_capital_value()`；`get_family_snapshot`
（`building_asset_value` / `net_worth`）与 `get_family_branches`（`building_asset_values`）使用同一
口径，`productive_asset_value` 只作流水参考。资产估值不参与守恒账本。不存在家族钱包向 cohort
注资、跨境汇回或二次征税。

## 调度与性能

经济图在 `BUILDING_COMMIT` 后依次执行 `FAMILY_COMMIT=16`、`PERSON_COMMIT=17`，再进入
`AGGREGATE_PUBLISH`。家族阶段：

1. 重建 CSR，结算成员归属账并做人数向下兜底，对评审到期的分支执行依附招募，给当日新立家族
   吸收家庭人口，再更新职业就业归因；
2. 按确定 cell work budget 评审人口里程碑、出卡或按已选/自动选择立族；
3. 对当日新家族再吸收一次依附人口，复核衰退/消亡（到期时处理无人经营的所有权：有空业主岗且
   同格同民族失业池有本家族成员则延后，否则每次至多释放 `ceil(owned/4)`），压缩边表并
   重建索引。

出生与死亡不在本阶段：`EPOCH_BEGIN` 从持久化状态派生分支人口学行（占比、目标占比、困难度、
出生/死亡权重，`family_demography_weights_ms`）；市场 worker 对可能含家族成员的 cohort 只发出
`MarketResult.family_demography` 死亡事件，经济执行器合并时按死亡权重分摊到成员边与匿名；
`STRUCTURAL_COMMIT` 的出生命令按出生权重把新生儿记入家族在无业 cohort 的成员边。
出生归属的家族基准份额取 `min(实际占比, 目标占比)`，其余基准份额留给匿名新生儿；
超过目标的既有成员保持身份，因此纯家族开拓地通过后续出生逐步恢复匿名人口，而不会永久封闭立族来源。
同一重建还派生业主岗表 `_family_owner_seat_rows`：外流抽样先保留本家族业主岗，就业阶段为
家族持有组招业主时先取本家族失业成员。细节见 `family-demography-ledger-design.md`。

热循环只遍历当前建筑格和稀疏关系边。提交后重建以下 transient CSR：family→cohort、
cohort→membership、family→building、building→ownership、cell→family，以及冻结的
family→`(cell, score_term, axis, id)` 行为因子表。CSR 不进入存档或状态哈希，恢复后确定性重建。
`family_cells_per_slice` 控制形成扫描的 continuation 工作上限；成员与产业边受
`family_max_per_cell` 的稀疏上限约束，在冷路径提交点统一归一化和重建 CSR。
`OFF` 且无历史家族时为常数时间跳过。

玩家接口完全只读：

- `get_family_cell_snapshot(cell, offset, limit)`：地块家族分页摘要。`EconomyFacade` 再按当前 `origin_cell` 聚落显示名、文化组格式和姓氏文本附加 `family_names` / `origin_settlement_names`；格子详情与开拓面板只展示这组显示名，不把裸姓氏当成家族名。
- `get_family_snapshot(handle)`：身份、人口、财产和职业统计；`EconomyFacade` 同样组合 `family_name`。当前默认文化组是 `CITY_SURNAME_SUFFIX`（如「长安李氏」）；出生地未达聚落命名门槛时只显示「李氏」。姓氏目录目前只有 `default_zh` / 民族 `default`，所以全图都抽中文姓。
- `get_family_traits(handle)`：核心/附加特性、强度和已编译行为偏好；`EconomyFacade` 再附加中文 `descriptions`（把设计表 X/Y 占位符按已抽取强度填成数字）。格子详情只显示「核心特性 / 附加特性」，不把内部强度 Q16 百分比展示给玩家。绑定效果 `bound_effect_display_names`/`bound_effect_descriptions` 与 `effect_display_names` 不进入 native catalog hash 或 PKEC。格子详情「行为偏好」只列出当前地块已解锁或已存在建筑能雇佣的职业，以及该地块现有人口职业；未解锁建筑对应的职业（例如石器时代的 AI 研究员）不出现。职业科技位 `profession_technology_available` 若存在会再交叉过滤。
- `get_family_branches(handle, offset, limit)`：地理分支；附 `demography_shares_q16`（成员占同格同民族人口）、`target_shares_q16`（`s*`）与 `distress_q16`，`get_family_branch_effects` 另附单分支的出生/死亡权重；
- 诊断：`family_births_attributed`、`family_deaths_attributed`、`family_reconcile_corrections`、`family_ledger_clamps`、`family_people_recruited`、`family_units_released`、`family_release_deferred`、`family_owner_seats_guarded`、`family_demography_rows`、`family_demography_weights_ms`（每 epoch 清零）；
- `get_family_branch_effects(handle, cell)`：威望拆分、已绑定 FamilyEffect、Modifier 贡献和 Trigger 进度；`EconomyFacade` 再附加效果/modifier/trigger 的中文 `display_names` 与 `descriptions`。格子详情「家族效果」只显示当前威望档的完整表述；偏好把设计表里的 X/Y 占位符按已抽取强度填成具体数字，不把取值范围符号展示给玩家。显示文案不进入 native catalog hash 或 PKEC。
- `get_family_industries(handle, offset, limit)`：产业与业主占岗；
- `get_building_cell_snapshot(cell)`：附带所有权 CSR。

开拓/迁徙面板的 `get_family_dispatch_preview` 附加 `behavior_rows`，复用
`CellInspectorViewModel.family_behavior_rows_for_cell` 按源城市的建筑、商品、职业和需求
解锁状态过滤。文字详情与「经营与消费偏好」标签都只读取这些行，不直接展示原始选择器名称；
每日刷新清除预览缓存，已完成科技随后正常显示。原始特性/偏好列、运行时分数与存档不变。

查询只允许在 native slice 间读取，不复制全图、不产生命令、不进入 state hash。

## PKEC v41

当前 writer/reader 均严格要求 PKEC v41。FamilyStore 记录包含 `origin_cell`、`culture_group_id` 和
`split_sequence`，family policy header 固定 `family_split_population_threshold=100`；section 15–17 保存 FamilyStore、membership 与 ownership，
section 18–19 保存人物与人物需求，section 20–22 保存 trait rolls、cell influences 和 pending trait
commands，section 23 为 END。v41 的 cell record 将降水加入环境快照，七条环境 lane 按固定顺序
进入 restore hash；旧 schema 不做隐式迁移。cell influence 记录自 v30 起包含分支
`satisfaction_q16`。
恢复校验 generation handle、目录 hash、强度步长、核心数量、唯一
分支 stable ID、威望范围、连续评审状态和全部引用，再重建 CSR、selector cache、Modifier/Trigger
binding 与冻结消费/资源因子。FamilyEffect binding 由 trait CSR 和当前权威分支重新协调，不在 PKEC
复制 EffectRuntime 的实例权威。派生缓存不进入 PKEC 或 state hash。当前 reader 只接受 v41。

v55 增补：family policy header 原 `min_settlement_tier` / `min_population_per_active` 两个字段
改存 `family_min_founder_people` 与里程碑列表 hash。扩展 section 35 `FAMILY_FOUNDING`（ECP2
归入 family domain，位于 D7 peer 扩展之后、END 之前）按记录保存：kind 0 头（next_offer_id 与
各类计数，reader 据此校验总记录数）、kind 1 非零里程碑计数、kind 2 待决卡组（含三张候选完整
身份）、kind 3 排队选择、kind 4 立族效果侧表。恢复后校验 offer id 唯一且小于 next、每格至多
一组、状态/选择下标/目录引用合法、排队选择无孤儿。上述状态同时进入 economy state hash。

## 验证要求

最低验收包括：家族形成门槛（`tests/family_founding_offer_runtime_test.gd`：里程碑出卡、30 人下限、
陈旧 generation 拒绝、未选两户不出现、AUTO 当场立族、卡组存读 hash；
`tests/family_founding_dialog_ui_test.gd`：卡面、焦点、模态锁与时钟恢复）、实际业主占岗、职业统计、所有权 CSR、人口/货币/商品守恒、PKEC
v41 hash round-trip、旧 schema 明确拒绝、特性抽取/命令排序、分支威望滞回、分支满意度门控只挡晋升不挡降级、
六类目标路由、八类 selector、五类 stack policy、EVENT_ONCE/retire 拒绝重试、精确 selector/stat 校验、
稀疏 exact-good override、奖励防递归、generation 旧句柄拒绝、行为条件冻结 CSR、打分轴、
科技门、匿名吸收/买方折扣守恒、payload 复制免费建筑，以及家族/人物关闭与
开启的目标规模性能对比。

## 维护入口

2026-10-15：FAMILY_COMMIT 里程碑评审不再遍历整个地图。工作集为既有
`_economy_live_cells`、当前人口页、活跃建筑格、未结束 founding offer 所在格的
有序去重并集。新迁入人口、新建建筑以及已无居民但尚需收尾的 offer 都被纳入，
评审顺序仍按 cell id，里程碑状态数组仍按完整地图初始化。已有家族 CSR、
影响力 dirty gate 和人物处理规则保持原契约。`family.review_cells` 提供工作量证据，
`PK_ECONOMY_ACTIVE_WORKSET_DISABLE=1` 可恢复全图参照路径。

2026-10-15：行为 factor 查询沿用现有已排序 CSR，对全局/本格、exact/class 的至多
四个完整键做二分查找；按原 CSR 行号重放乘法，保留定点截断顺序。score term 查询
只遍历对应 cell/term 范围。`PK_ECONOMY_FAMILY_LOOKUP_LINEAR=1` 走旧全扫描，
`PK_ECONOMY_FAMILY_LOOKUP_VERIFY=1` 同时计算旧结果并逐次比对。

- 后续开发先加载仓库 Skill：
  [project-keynes-family-runtime](../../.codex/skills/project-keynes-family-runtime/SKILL.md)。
- 家族行为、重要人物、守恒、职业统计、所有权 CSR 与当前 PKEC 的最小回归入口是
  `Project/project-keynes/tests/family/family_runtime_test.gd`；行为条件、打分轴、科技门与守恒命令
  见 `family_behavior_effect_runtime_test.gd`、`family_effect_*_test.gd`、
  `trigger_family_branch_test.gd`。
- 影响通用经济、税务、国家或调度时，同时加载相应 Economy、Tax、Country 与 Runtime
Architecture Skill；本页仍是家族模型的项目文档单一事实源。

## Effect Runtime 接入

旧的 Trait 威望档 Modifier 继续通过 `family.modifier.*` 程序兼容执行；新
`family.effect.*` 程序使用独立 catalog identity、typed target resolver 和 producer `161`。
两者都不改变 FamilyStore、分支 generation、Trigger binding 或人口/现金/建筑守恒边界；
grant/remove/set-strength 仍只走家族命令。EffectRuntime 从不拥有家族、成员、建筑所有权或环境
状态，Economy 也不直接写 Effect transaction/ACK。

## 分支立族与领土交互边界（2026-10-17，PKEC v56）

当前 writer 为 PKEC v56，并显式兼容读取 v55；以上 v41/v55 章节保留历史格式说明。
开局创始家族只由 bootstrap 创建，已取消日常首都补建，以免原家族迁出或消亡后跳过扶持再造新族。

玩家异地分支达到 100 人时先生成三套家风／效果方案。每套保留母族姓氏，沿用原来的
去一增一至二及特效分家策略，提前冻结 stable_id、特性和随机池效果。确认前整支仍属于母族；
确认后本地全部 membership、cash claim、建筑 ownership 和重要人物统一转入所选子族，
母族在其他城市继续存在。未选方案不创建家族，不吸收匿名人口或建筑，不推进普通立族里程碑。

`FamilyFoundingOffer.source_family_handle=0` 表示普通立族，非零表示分家。查询附加
`kind=FOUNDING/SPLIT` 与源家族句柄。两者复用同格至多一组的队列、generation 检查、
SELECTED_PENDING、时钟锁、地图定位与六次失败作废机制。UI 以「分支立族／择定家风」
提醒玩家，展示分支人数、家风、效果及整支转移范围。AI 与显式 AUTO 仍自动选择。

玩家选择门同时尊重日初冻结归属和 Country 当前已提交归属，避免周期开始后转归玩家的
地块按原外国／无主归属自动立族。该读取只控制交互资格；经济、科技和税务输入继续冻结。

`_family_split_parents` 仅保存按子族 stable_id 排序的真实母子稳定 ID 对，不参与迁入归属。
A 在乙地的分支独立为 A1 后，后续从 A 迁入乙地的成员仍属于 A；乙地可同时有 A 与 A1。
这批 A 成员达到分家条件时，再独立进入三选一，不并入 A1，也不覆盖 A1 的身份或家风。
同姓或母子关系均不触发自动合并。旧档中的 lineage 继续读取和保存，存档格式及哈希规则不变。

section 35 kind 0 追加 lineage 计数；kind 2 在 failed_reviews 后追加
`u64 source_family_handle`；kind 5 保存 `(i64 child_stable_id, i64 parent_stable_id)`。
v55 显式解码补零源句柄与空 lineage，不补抽家风、效果或历史母子关系；普通待决卡组保留
原哈希。v56 待决分家与完成 lineage 均参与 state hash，支持完整 round-trip。其他旧版本
拒绝规则保持原状。ECP2 外层格式不变，内层 PKEC 按对应版本解码。

回归入口 `tests/family_split_choice_runtime_test.gd`：真实人口迁入、等待不自动分家、同姓
三套方案、选择后整支替换与母族保留、冻结特性兑现、后续母族迁入保持身份、母子同格共存、待决／完成存读档哈希、
EPOCH_BEGIN 后转归玩家地块的普通立族等待扶持。`family_founding_dialog_ui_test.gd` 覆盖
分家提示、分支人数与专用选择文案。

## 多效果家族、空间区划联动与行为飞轮状态（2026-12-08，PKEC v68 / ECP2 v67）

当前 writer 升至 PKEC v68（ECP2 v67），并兼容读取 v65–v67：

- **多效果持久化（Section 35 `SAVE_SECTION_FAMILY_FOUNDING` kind 4）**：`_family_founding_effects` 允许同一 `stable_id` 按 `(stable_id, effect_id)` 升序存储最多 `FAMILY_MAX_EFFECTS_PER_FAMILY = 3` 条合法兼容效果；无效果家族写入单行 `(stable_id, -1)` 哨兵。读档校验拒绝超过 3 条、`-1` 与非负效果混存、重复效果或违反双向 `exclusion_keys` 的损坏存档（`restore_family_founding_effect_invalid`）。`FamilyFoundingOffer` 候选卡片携带 `effect_ids[3]` 与 `effect_count`，前端 `FamilyFoundingCard` 与 `FamilyFoundingDossierContent` 支持「传世奇门 · 双效果/三效果」徽标与多组五档威望阶梯并排展示。
- **空间与行政区划联动指标（metrics `108..118`）**：`gdext/src/economy_runtime_lineage_synergy.cpp` 在 `FAMILY_COMMIT` 按需采样邻格人口比（`108`）、短缺邻格数（`109`）、治所判定（`110`）、同区划格数（`111`）、下属有人口格数（`112`）、跨城凑齐完整升级链数（`113`）、同区分支数（`114`）、同区家族主导部门数（`115`）、本族同区分支数（`116`）、母城判定（`117`）与采掘/制造活跃建筑标志（`118`）。
- **行为转化飞轮（metrics `119..125` + Section 35 kind 6 `LineageFlywheelState`）**：为分支持久化 `(branch_stable_id, flywheel_slot, active_stacks, accumulator, expiry_day)`，由贸易到港、建筑完工、人口净增长与开拓/异地晋升在确定性提交点驱动叠层与到期清零，并参与 economy state hash；读档拒绝 `active_stacks > max_stacks` 或 `active_stacks == 0 && expiry_day >= 0` 的非法记录（`save_family_flywheel_state_invalid`）。
- **定向回归入口**：`Project/project-keynes/tests/family/family_synergy_and_multi_effect_test.gd`。

### PKEC75：独立一次性事件订阅

Section 35 的头部在 flywheel 数量后增加 `i32 subscription_count`。kind 7 依触发遍历顺序保存 `(u64 branch_handle, i32 effect_id, i64 instance_id, u32 generation, i32 strength_q16)`。只覆盖当前随机池独立、家族目标、无选择器的 EVENT_ONCE。由目录重取指标掩码，从有效分支导出目标家族与代次；拒绝无效代次、错误身份形状、非目录强度、重复分支效果或实例。PKEF 负责已经触发的事务及 ACK，不负责恢复休眠订阅。回归：`tests/family/family_event_subscription_restore_test.gd`。
