# 科技树、科技值与科研经济运行时

本文记录完整科技树的当前权威边界、数据契约、日结算顺序与存档版本。实现不包含独立
`TechnologyRuntime`。

## 全国市场下的揭示与研究路线路径（2026-12-17，2026-12-30 补充）

2026-12-17 对 16 个仅靠实际贸易信号揭示的节点，在贸易条件子树加入全国市场产出选项（此后另补 4 个节点：`tech.waxed_packaging`、`tech.corrugated_packaging`、`tech.hazardous_tanker_logistics`、`tech.intermodal_containerization`）。2026-12-30 补充 `tech.maritime_dunnage` 揭示条件（`development.national_output.100_180d`，累计 21 个揭示节点，一并解除其对 `tech.corrugated_packaging` 与 `tech.intermodal_containerization` 的级联锁定），并为全部 8 个唯一 `research_routes` 仅依赖外贸/海运指标的节点补齐全国市场产出替代项（保留原有非贸易工业条件与原贸易分支）：
- `100_180d`：`tech.oasis_craft_guilds`、`tech.caravan_water_rights`、`tech.steppe_caravan_corridor`、`tech.steppe_soil_lease`、`tech.oasis_caravan_junction`、`tech.entrepot_port`；
- `1000_360d`：`tech.export_led_industry`、`tech.port_hinterland_grid`。

科技完成、时代及原有贸易分支原样保留，定义仍由 `technology_network.json` 编译；`ADMIN_DISTRICT` 行政区市场不积累 `NATIONAL_OUTPUT（19）`，在 `foreign_count == 0` 下依赖 `TRADE_LINE_FOREIGN` 的节点仍维持原门槛。DevelopmentAchievementCatalog 的 NATIONAL_OUTPUT（19）使用 ANY 主体，按国家累加实际建筑产出除以生产周期，Trigger 按连续达标日数产生永久证据。探索、启蒙采用 100 单位持续 180 日，电气、原子采用 1,000 单位持续 360 日，信息、智能采用 10,000 单位持续 720 日。阈值复用产业产出量级，尚待平衡验证。

## 多路线替代前置、贸易接触信号、思考启动项与科技/建筑数值重标定（2026-12-06）

- **开局首研项恢复**：`tech.early_knowledge_institution`（「思考」）恢复为全树唯一根节点的非赠送首研项（`cost_points = 3000`、`is_starting = false`、`is_starter_eligible = false`），精确消耗开局国库预存 `STARTER_TREASURY_TECHNOLOGY_POINTS`（`3000 × GOODS_SCALE`），研究完成后即解锁早期知识机构并在后续研究入队时拉动科研物资储备与建设；全树 467 个节点均自「思考」可达，非开局零成本科技全部补齐三档时代成本。
- **主干多路线替代与跨国贸易接触信号**：放宽纺纱织造/造纸印刷（棉、麻、芦苇、毛皮多路替代）、永久聚落/砌筑（黏土、石材、木材多路替代）、机械计时/矿井排水/高炉（风力、畜力、水力多路替代）、现代精准/自动农牧与冷链罐藏的单一地域硬前置；`ResearchSignalCatalog`、`TriggerResearchDefinitions` 与 `economy_runtime_trade_settlement.cpp` 新增 `contact.copper`、`contact.iron`、`contact.coal`、`contact.horse`、`contact.clay`、`contact.salt`、`contact.oil`（规则 `12..18`），跨国进口对应矿产、燃料或马匹即可触发揭示与路线证据。
- **科技增幅重标定与现代科研/建筑产出跃迁**：修正 23 项正负号写反的投入/建造成本惩罚及名实倒挂词条（下调石器早期追踪/辨识的超模产出增幅，大幅提升道路工程、运河工程、地图学、远洋导航、铁路物流、蒸汽动力、电网、半导体、自动物流与机器学习等文明基础设施和通用目的技术增幅）；`research_institution` 升级链拉升至指数阶梯（最高级人工智能研究院单座日产 `90,300` 点），并重配全时代倒挂与停滞建筑产出，保证各时代人均净增加值与单位面积粮食承载力严格单调递增。

## 早期知识机构的研究基础（2026-11-10）

铁矿辨识、露头煤辨识、市场制度以 `tech.early_knowledge_institution` 为硬前置；铁矿另需
打制石器与自然观察，露头煤另需打制石器与火种控制。资源目击只揭示对象，不能替代工具
与专业基础。知识基础与静态硬连线同步维护。开局生存技能仍可赠送，
研究费用、资源揭示条件及普通科技不依赖时代里程碑的规则不变。内容身份变化沿用旧存档
`catalog_hash_mismatch` 拒绝策略。回归入口：
`tests/technology/technology_knowledge_foundation_test.gd`，覆盖目击后锁定、拒绝入队及
掌握机构及必要工具后解锁入队，并逐项验证缺少任一专业基础时全部路线均无法入队。
本轮还修复铜退火、铜锡配比与铸造、炉火保存、独木舟与桨舟、玉米选育、旱作农业的前置，
玉米选育实践证据改为既有农业信号。完整审计、保留候选与验证边界见
[科技前置审计](technology-prerequisite-audit-2026-11-10.md)。

## 科技树 polytech 参照重构（2026-09-28）

只改作者数据与展示层，不改运行时、谓词或存档字段；目录身份变化，旧存档按既有策略返回
`catalog_hash_mismatch`。批量修订脚本与离线闭包模型见 `tools/technology_tree/README.md`。

- **建筑挂在定义性科技下**：`technology_tags` 是使建筑真正可建的那项科技（门槛中最晚、且名称
  对应的科技）。`required_technology_tags` 只保留运行闭包需要的最小先验知识（硬投入、资源、
  以及产出物资的先验生产知识）；可交易建材不再写成隐藏研究门槛。附加标签总数由 3990 降到约
  380，不再有建筑挂在早于其真实门槛的科技名下；应用交汇卡的时代等于其门槛中最晚科技的时代。
- **硬前置按不可替代知识重写**：参照 polytech-tree 年代与前置修订约 140 个节点（例如风力机械
  ← 水力机械、电气化 ← 发电机、数值天气预报 ← 数字计算、智能电网 ← 电网 + 网络计算），最大
  硬入度 12 → 3，跨 4 个时代以上的硬边 38 → 9。
- **节点集**：删除错放的 `tech.method.pastoral_council_tent`（牧群路线议事帐回到石器时代
  `tech.pastoral_route_memory`）；新增 `tech.reinforced_concrete`（混凝土从原子时代回到蒸汽时代）、
  `tech.industrial_canning`、`tech.manufactory_system`，以及商业金融链（商品货币与集市、汇票与票据、
  保险与精算、有限责任公司、中央银行体系、消费信贷）和自然史链（微生物学、遗传学、分子生物学）。
  稀土另可由 `tech.deep_geophysics` 发现，核电站、核燃料与不锈钢回到原子时代。
- **摘要去重**：物资解锁若已由硬前置链或更早时代的科技许可，内容效果带 `summary_visible: false`，
  仍参与绑定与生产许可，但不再出现在 `effect_summary`；“作为必要支撑”只列一个时代内的直接下游。

## 全目录内容节奏审计（2026-11-08）

`technology_network.json` 仍是唯一科技作者源，运行时科技/国家/经济权属、条件谓词与存档协议均未改变。全量审计基于416个稳定研究科技、301个应用交汇、459个建筑、167种物资和31种自然资源：石器/农耕研究数从75/67调整为56/51，王国/帝国为57/43；为避免把拥挤从开局简单搬到农耕，研究和建筑在所有时代重新分布。建筑科技按真实工艺重绑，重复同时开放的资源点/加工建筑分期，货物生产许可按实际生产者重建，连续升级的前序时代倒置归零。研究路线中被硬前置祖先必然满足的重复条件被省略并记录豁免说明，不再把“祖先出现过的信号集合”误当作全部必需发现。

理论供应闭包与 pooled construction BOM 的全目录检查为零缺口；软投入仍是互补投入而非许可。11时代建筑分布为37/43/64/45/25/18/52/42/39/42/52，满足既有目录自检的每时代12–64区间。逐科技绑定/原因见 `tools/technology_tree/technology_content_pacing_audit.md`，审计及反例工具见 `tools/technology_tree/rebalance_content_pacing.py`、`test_content_pacing_audit.py`。时代闸只放行一代：时代 N（N≥2）的节点要求持有 eras[N-1] 里程碑，时代 0/1 不设闸；实际地图、现金、岗位、物流和产能仍不在静态闭包保证范围内。

## 已达成条件的科研证据交付与未知节点详情（2026-10-18）

完整 `0xFFF` ACTIVE 路径跳过旧的 `advance_runtime_pulse()`，但 Trigger 的效果交付仍由
主线程负责。`WorldRuntimeHost` 因此在既有 Trigger transport pump 中，每次最多交付 64 条连续的
科研信号命令或通知，复用 Trigger → Effect → Country 命令与真实 Country receipt。交付在暂停时
不主动启动；在途命令继续收取 receipt。Effect worker 快照暂缓覆盖正在交付的 facade 事务，
直到 Country receipt 完成且 Trigger 确认成功入队；确认队列背压时重试，不能把 admission
失败当作已完成。效果 ID 在 ingress 分配、交付顺序是业务规范序，因此交付确认按
`handoff_trigger_effects()` 返回的 `effect_ids` 逐 ID 发送 `ACK_EFFECT_IDS`（仅旧 DLL 回退
`last_effect_id` 游标）；Trigger admission 为确认命令保留一个位置，同日、同 observed
generation 的 `ACK_EFFECT_IDS` 合并去重，普通事件仍按既有背压协议重试，不丢弃已接收事件。
历史丢失证据可用 `replay_completed_research_signal(trigger_id, target, cell, day)` 补发：
只接受 `ONE_SHOT` + `development_metric_id >= 0` + 单条 opcode14/domain1/constant4 的成就，
事件日回填 `day-1`、`payload_i0 = (signal_index << 32) | cell`，重复调用由 Country 的
`(signal, cell)` 观测去重保证幂等。

科研交付不得与 Economy worker 写共享 Effect 事务 arena 并发。`handoff_trigger_effects()`
非阻塞获取既有 Economy boundary；忙时复用 `service_economy_boundary_inbox()` 在下一次输入
capture 的持锁区执行，并把结果交回同一调用入口。等待期间同样保护 Effect facade。
连续高速模拟下，worker 在完整模拟日之间响应显式的主线程边界服务请求，释放边界后等待
主线程完成收件箱服务；主线程始终使用非阻塞加锁。暂停后不新交付科研效果，避免存档边界
排入需要下一模拟日才能确认的新 Country 命令。
这没有新增模拟权威、存档字段、目录身份或科技门槛；旧存档的未交付效果可以继续交付。

科技树前沿节点仍遮罩名称、成本和效果，但点击未知或已揭示未就绪的节点时，详情展示发现
条件、缺失证据、核心前置状态和匿名可选路线。逻辑组合明确标注全部／任一／至少 N 项；
未知前置不泄露名称，未知路线不显示含目标名称的作者说明。时代节点同时展示候选完成数和
上一时代门槛。`pending` 不算已掌握，只有状态 5 能在详情中满足 TECH_COMPLETED。

回归入口：`technology_signal_delivery_test.gd`（按 ID 确认 + 旧 DLL 游标回退）、
`trigger_effect_id_ack_test.gd`（乱序部分交付 / PKTR 往返）、
`trigger_research_replay_test.gd`（补发语义与 pending 去重）、
`technology_workspace_smoke_test.gd`，以及
`runtime_trigger_pod_test.gd` / `runtime_trigger_save_roundtrip_test.gd` 中的满队列确认与存取回归。
manual_2 历史补发证据：`trigger_replay_manual2_audit.gd` → `tmp/trigger_replay_manual2_*.json`。

## 历史成就证据的会话对账（2026-10-19）

首次解除暂停后，既有 Trigger 交付泵调用 `reconcile_completed_research_signals()`，对账
Trigger 的已完成一次性发展成就与 `country_query_runtime()` 的当前国家永久证据。只对有效
国家 handle、已完成成就、缺失信号且无待交付效果的条目补发；分批上限 256，队列背压时
保留未完成标记重试，完成扫描后该会话不再逐日扫描。暂停时不启动对账。

补发使用现有 `REPLAY_COMPLETED_RESEARCH_SIGNAL` POD 命令与 Trigger → Effect → Country
边界，不直接设置发现位或授予科技。完成标记不重置，不要求历史条件在当前仍满足；当前
所属地块仅作恢复边界的代表性来源，不伪造原始观测日期和位置。已存在证据或在途效果不重复
补发，失效代次的国家不恢复。目录身份、科技门槛和存档字段保持不变。

`technology_development_delivery_test.gd` 同时验证逆序 ID 分批交付及自动对账；
`trigger_replay_manual2_audit.gd` 用隔离的 manual_2 验证历史 8 条漏记证据恢复。

## 首座科研机构的建材启动（2026-09-20）

有冻结的、国库现金支持的科研采购需求且当地没有科研建筑时，Economy 在建筑计划的
reserve 阶段复用启动生产者选择，选择一个已解锁的科研类型，为一座建筑的完整建材
建立 `construction_material_reserve`。数量采用国家建设成本系数及候选材料转换效率；
既有商人采购目标、家庭可用库存和贸易保护量共同消费该保留量，不直接创建商品或支出。
每个 epoch 重新计算，关闭采购、清空需求或建成科研机构后不再额外保留启动材料。

科研候选不再因同格其他行业的业主空缺而被统一阻止进入新行业评估；实际投资仍需通过
材料、业主生计、资金、人口、收益及最终批量分配检查。材料不足必须报告
`INVESTMENT_REJECTION_MATERIALS` (12) 和失败材料组，不能清空材料计划后报告成功或
按零建材费用报价。`investment_candidate` 是最近一次评估诊断，不是已建成建筑。

回归入口：`building_runtime_test.gd -- --research-only`，覆盖充足库存、分批补货、采购
关闭释放、缺料拒绝、实际建设/产出以及三项守恒；完整建筑测试同样包含这些用例。
权威、命令与存档字节布局不变，保留量使用既有 transient lane。

## 权威边界

| 状态 | 唯一权威 |
| --- | --- |
| 科技领域、时代、节点、成本、前置、布局和效果引用 | `TechnologyCatalog` |
| 已揭示、已完成、待生效、稀疏进度、四领域队列、权重和采购政策 | `NativeCountryRuntime` |
| 科技值生产、市场库存、私人购买、国内贸易和国家采购 | `NativeEconomyRuntime` |
| 科技提供的数值效果 | Country domain `ModifierRuntime` |
| 科技界面显示和交互 | `TechnologyWorkspace`（全屏），只读快照；正式写操作经 `PlayerController.request_command()` 白名单网关提交 |
| 科技树静态几何 | `TechnologyTreeLayout` 纯函数，一次性烘焙 |

`EconomyCatalog` 只接受权威科技目录，并验证所有 `tech.*` 标签。科技 dense ID 采用目录
拓扑顺序；经济编译期把字符串标签解析成 dense ID，运行热循环不查找字符串。

唯一作者数据是 `data/technology/technology_network.json`。`TechnologyCatalog` 在冷启动时
严格解析该文件并继续作为编译与运行时唯一权威；旧的 `TECHNOLOGY_ROWS`、条件字典和按
`effect_profile + route_tags` 推断 Modifier 的路径不再参与目录生成。作者辅助脚本
`tools/build_technology_network_authoring.gd` 只用于确定性重建与校验 JSON，连续运行必须得到
相同 SHA-256。

## Research prerequisites and discovery signals (PKCN v12)

`ResearchSignalCatalog` is static content, not another runtime. It compiles stable signal IDs for
Bio, resource, landform, weather and breakthrough observations. `TechnologyCatalog` compiles
technology reveal conditions and the unified research condition (hard prerequisites,
milestone candidates, alternative authored routes, and previous-era entry only on
era-milestone nodes) to postfix dense IR and
includes that IR, the signal catalog, unique Effect recipe identity and explicit Modifier term IR in
the technology catalog identity. `EconomyCatalog` adds the complete content-binding summary and
Trigger definition identity before native country configuration. Research eligibility is evaluated as:
the compiled unified research condition (hard prerequisites or milestone candidate
threshold, any authored alternative route, and previous-era milestone **only for
era-milestone nodes**). Player, AI and low-level enqueue commands share this native
check.

Country POD 与同步路径都只执行这份统一条件；兼容用 prerequisite CSR 不再另加一层 ALL
门槛。里程碑可放入四个领域中的任一承载队列，普通节点仍只允许自己的领域。

The active reveal subset is `TECH_COMPLETED`, `SIGNAL_PRESENT`, `SIGNAL_COUNT`, `ALL_OF`, `ANY_OF`,
`AT_LEAST`, and `NOT`. Signal predicates only discover/reveal nodes. Missing hard prerequisites keep
the node non-researchable; signals cannot bypass them. Deferred domain points do not spill to another
domain, and `pending` activation does not re-evaluate a gate. `COUNTRY_FLAG`, statistics, buildings,
transient event sequences and `WITHIN_DAYS` remain unsupported authoring extensions.

Static signal discovery is country-local. The native vision/research pass submits landform/resource
CSR plus the cell's **current** `bio.*` occupancy bits for player-owned territory.
The military movement trail also contributes species on cells actually entered that day,
including intermediate steps. This does not grant landform/resource evidence or persistent
remote observation. Observations are sorted and deduplicated before next-day submission. After
`tech.magnetic_navigation` grants `research.observe_visible_foreign`, the same pass also accepts
currently visible foreign or unowned cells; historical exploration alone never supplies research
evidence. A cell is submitted when it first becomes eligible, and occupancy 0→1 on an eligible cell
submits `DISCOVER` again. Local extinction does not delete country evidence. The first native
generation pass builds landform CSR only; after natural-resource reserves exist, `run_bio_seed_pass`
writes `cell.bio_occupancy_bits` (carrier-gated origin stands filling the
origin landmass envelope; vacant habitat-class niches packed on other continents;
cosmopolitan reed may
span continents; continent-scale landmasses keep a food + fiber/livestock floor; satellite
islets skipped unless they are the unique argmax). A later native
pass appends every `resource.*` fact to the same sorted CSR. GDScript only assembles the returned
arrays. `NativeCountryRuntime` owns whether a country has observed them. Goods stock and cross-border
trade never imply Bio occupancy; trade still yields matching `contact.*` knowledge. Identification
nodes may consume only the matching `contact.*` atom for that same object. Agricultural
production of mapped goods can introduce occupancy on the producing cell if the climate envelope and
carrier reserve still hold.

Inspector 认矿与科技树揭示分开：可见格（含无主地）只按观察者国家**已掌握**科技的
`discovery_technology_tags` 列出储量；开局视野证据可以揭示石器时代节点，但不会因此把邻格
写成「尚未配置自然资源类型」，也不会用已揭示未完成的识别科技打开对应矿种。开局视野里的
铜矿储量只揭示自然铜辨识；自然铜辨识、自然铜冷锤、铜退火、锡矿辨识与铜矿焙烧均从
农耕时代开始。自然铜冷锤在本时代提供可用铜，浅层锡矿与土法炼锡炉提供锡，铜锡配比与
露天青铜作坊由此在农耕时代形成第一条完整青铜工具闭环；王国时代的青铜工具工坊负责规模化。
稳定 ID 为 `tech.copper_metallurgy` 的“木炭坩埚炼铜”是探索时代的高温扩产方法，不再承担
青铜时代的首条铜供给。帝国铜矿和蒸汽浅层铜矿是后续采掘升级，不会反向阻塞早期用铜。打制石器、
土建筑、野生块茎挖掘、野生韧皮采集、芦苇收割和粗陶淘金同样先要求本对象辨识，目击只
揭示辨识节点。块茎保存、野生香料采集、野生割胶和手制陶器也先要求本对象辨识（陶器还
要求黏土调制）。
亚麻/香料/橡胶辨识不再挂在后续处理上；铁矿与露头煤辨识以农耕时代门为硬前置，不再要求
先炼铁或先拣铁。非石器专业科技硬前置已经没有数量槽位或入度上限；时代入口注入**全部节点**的研究 IR
（`entry_milestone_id` / `technology_entry_milestone_indices`），但只放行一代：时代 N（N≥2）的节点要求
持有 `eras[N-1]` 的里程碑，时代 0/1 不设闸。已晋升到 N-1 的国家可以直接入队 N 代科技，不必逐代补齐更早的里程碑。块炼铁、地表用煤等复合节点可以同时保留
材料、燃料、炉温、测量与组织基础。棉花园圃以定居知识和野生棉铃采集为硬前置，不再要求
先完成香料栽培。同泳道按 layout 串起来的无关对象也已拆开：棉花去籽挂棉铃采集，乳胶烟熏
挂橡胶加工，乳品/鞣革/毛用畜牧/屠宰并行挂畜群管理，玻璃挂窑烧，垄作块茎挂块茎保存，
煤矿平硐挂地表煤采集，佃作谷物挂留种选育。捕鱼、枯枝采集、火种控制和季节历仍不挂辨识。

河流、湖泊和湿地发布 `landform.freshwater_access`（“河湖水系”）地貌证据，供淡水捕鱼、
淘金、芦苇和水利路线的揭示条件使用。它不是 `ResourceProfile`，也没有储量、采集或商品
配方；实际可采集的水生自然资源只有 `freshwater_fish` 等明确资源条目。

Temporary weather is only a fact. Economy publishes sparse committed practice facts; PKTR v6
persists their threshold accumulation, and Effect issues idempotent `DISCOVER_COUNTRY_SIGNAL`
commands for permanent `breakthrough.*` evidence while retaining the first practice cell.

实践规则按有效生产日分层：留种等基础处理为 120 日；雨养适应、水田控制和梯田维护为
240 日，并要求相应气候/地貌经验；矿井支护、排水、炉温、印刷校准、蒸汽密封、电机绕组、
流水线和数字控制为 360 日。就业率与产能利用率会折算事实值，空建筑不能刷取突破。玉米
选育、长期旱作、水利、金属加工、印刷、蒸汽、电气、工业组织、自动化和气候建模还保留
各自更高的专项阈值。重复事件、重试和恢复都沿用 Trigger fire sequence 与 Effect command
idempotency key，不会重复发现。

网状目录补充航运运营、流域治理、林业经营、化工过程控制和能源控制五类 360 日实践事实。
它们复用同一个建筑实践掩码、提交事实、Trigger 累计、Effect 发现和 ACK 链；目录编译期解析
建筑 ID/科技标签，日结算只遍历已有稠密掩码，不增加字符串、Dictionary、国家持久状态或调度节点。

## 目录

当前 schema v4 目录把研究科技与产业交汇严格分开。`nodes[]` 只能使用 `tech.*`，是唯一进入
dense technology ID、研究队列、进度、Effect、Modifier、里程碑与 PKCN 的集合；
`application_intersections[]` 只能使用 `app.*`，其要求全部完成后自动生效，成本恒为零，
仅编译为静态公开展示数据。最终 ID 集合、数量与内容 SHA-256 以
`tools/technology_tree/technology_industry_v2_stable_id_manifest.json` 为准，不在文档中固定总数。
目录覆盖 11 个时代和农业、工程、科学、社会四领域，不存在全球统一开局科技。各时代里程碑
达标数依次为 `4/4/4/4/5/5/5/6/6/7/7`；候选名单只从重构后的实质科技生成并只用于 UI。
里程碑不直接解锁 Good、Resource、建筑或
生产方式，只执行时代奖励 Effect，并作为下一时代**全部节点**的研究门槛：待在时代 N-1 才能研究 N 代科技。

拓扑由四条公共主干与 24 个动态主题家族组成，不再要求每个家族每时代占一个槽位。揭示条件、核心知识硬边、
里程碑候选阈值与替代路线统一编译为一条研究条件 IR；上一时代里程碑编译进该时代**所有**节点（只放行一代，普通节点拿到的是「上一代」而不是整条里程碑链）。实践、接触、资源
和地理证据负责揭示问题，路线内的 `ANY_OF` / `AT_LEAST` 负责不同解决能力，不能冒充核心知识。
边数量由 schema v4 目录与稳定 manifest 的目录身份共同守门，不再复制到文档；没有
authoring-side `research_condition`。王国时代以后的主干、制度和生产系统节点通常保留两到三条
类型不同的路线；不可替代知识已由可见硬前置完整表达时可以明确豁免，不得保留被硬前置传递闭包
完全蕴含的伪路线。研究路线可以引用同代已经完成的科技，但不得自引用或引用未来时代；最大硬入度只是当前
内容结果，运行时和 schema 均不设置上限。显式应用关系独立保存，
不再从数组相邻项或同车道自动生成。

区域开局只完成生存核心：`tech.gathering`、`tech.hunting`、`tech.early_trade`、金淘或银拣、
`tech.deadwood_collection`，寒冷另加 `tech.hide_scraping`。知识机构不作为第八项开局科技，也不
直接预建：开局求解器统一揭示 `tech.early_knowledge_institution`，并根据海岸、洪泛平原、
牧场/草原、森林或一般生存观察生成五条替代研究路线。国库只预存该科技的 3000 作者点科技值，
并按 `early_knowledge_institution` 配方预存建材；科技完成后才解锁待建知识机构并开始产出科技点。
五个区域知识科技保留为后续分支，不再各自解锁建筑。沿岸捕鱼与淡水捕鱼均以统一知识机构为入口；
渔舟移至农耕时代，并以完成二者任一项作为显式替代路线。辨识节点维持有成本、
需目击/储量信号，开局不赠送。芦苇、草皮、湿地、洪泛、旱作、水田、高地、河运与风力等节点
使用科技级精确证据，避免从宽泛路线继承无关信号。国内水运能力由四个硬编码科技门控，不走
Modifier、也不另开 capability 子系统，一档一个时代：`tech.river_transport`（农耕）开河运与湖泊，
`tech.military.coastal_transport`（王国）开浅海（`tech.fishing_boats` 只解锁渔舟生产建筑，不开放
航区），`tech.celestial_navigation`（帝国）开远海，`tech.oceanic_ship_design`（探索）开深海。
海事等级嵌套，河运独立；`tech.oceanic_navigation` 不再单独发放航道，它只保留远洋船舶、远洋造船厂
与「海上作业」产出加成。
`node_role == identification` 的 18 个辨识节点只允许本对象自身的 `bio.*` 目击、
`resource.*` 储量，或匹配的 `contact.*` 样本接触作为揭示条件。栖息地、地貌、天气、
发展成就、`breakthrough.*` 以及跨物种/跨矿种信号均不得替代对象本身；目录测试维护完整的
辨识节点—专属信号清单，新辨识节点若未经过审核会直接失败。王国铁矿、王国露头煤和
启蒙煤层地质仍把各自知识路线编入研究资格，但节点首次揭示必须来自对应矿产。
采集、沤麻、冷锤、地表采矿等处理节点不再继承辨识的第三条代理证据；纤维捻制/织造仍可
同时看见亚麻与棉花，但沤麻只认亚麻。铁矿与煤炭拆开；高炉冶炼由铁矿、煤炭和金属加工
揭示，不再误用皮革词元 `fur`。航海揭示去掉渔获代理，物流不再共用海事三元组。
处理与生产节点不得把地貌/承载力写成对象目击的 `ANY_OF` 旁路：羊毛毡制只认羊，狩猎只认
野生动物，韧皮采集只认亚麻/韧皮，毛用畜牧只认羊，乳品只认牛。芦苇与砂金辨识必须分别
目击芦苇和天然金，沼泽或河湖不再揭示这些辨识科技。亚麻辨识可由 `bio.flax` 或
`contact.flax` 揭示，但 `bio.bast_fiber` / `contact.bast_fiber` 不能替代。开局求解器不再预建韧皮衣物；寒冷路线
授予刮皮并预建生皮刮制棚，暖地不预建衣着。
通用采集与狩猎不依赖辨识，辨识只控制地图与 Inspector 是否点名；对象专属的第一处理
（打制石器、土建筑、块茎挖掘、韧皮采集、芦苇收割、粗陶淘金、银矿拣采以及玉米/麦/稻/
棉/香料/橡胶/铜等既有链）必须先完成辨识才能研究。
`ResourceProfile.discovery_technology_tags` 只决定储量在地图、地块详情和资源报告中是否可见
（探矿可见性），不等于采集许可；玩家界面统一写作「探明资源」（效果行「探明资源 · ××」并附悬停说明，
纯资源对照按钮写作「资源分布：××」），不再使用容易误解为可直接开采的「可利用资源」。同一资源的探明
效果在其硬前置祖先已探明时保留绑定但隐藏重复摘要（`summary_visible: false`）。石材链按“识石采石 →
打制加工”分层：`tech.flint_identification`（石材辨识，`node_role = "handling"`）直接解锁采石场
（`stone_collector`）与原石（`raw_stone`）并探明石料；`tech.stone_knapping`（打制石器）仍以石材辨识为
硬前置，只解锁石器打制工坊、石矛作坊、打制石器与石矛。
开局建筑的开工门只看生产/产出/资源科技。出生点由 `StartLocationProfile` 把木材补到保底，
因此生存核心授予并预建一座 `deadwood_gathering_camp`；土坑、芦苇、草皮、毛石、韧皮仍是
知识门槛后的可研发 leftover，其采集营零建材即可立营。其它建筑仍用这些货物作建造配方。
帝国制度不再共用「印刷 + 校准 + 航运」：农奴/庄园走土地与留种，行会走工艺实践，活字/大学走印刷，
航海商社才保留航运。原子与信息科学不再共用「自动化 + 稀土」：核裂变走电气与化工控制，
运筹学走工业组织，计算节点走数字控制，气候/遥感走气候建模。电气动力不再共用绕组与流水线：
电动机保留绕组，电网/发电走电气化本身，质量控制走流水线。王国文字、手稿和官僚用黏土与木材，
皮纸用兽皮，不再继承石器时代的季风/霜冻/河谷兜底。

`tech.early_trade`（“早期贸易”）是生存核心开局包中的贸易节点。它由出生地可见的天然金矿
或银矿揭示，解锁零建造成本的 `early_merchant_post`（“早期商栈”），并作为石器时代制度/
交换骨干的入口。每个正式新游戏国家都必须在本地路线闭包中获得该科技并预建一座早期商栈。

目录编译器为每项科技生成唯一 Effect recipe、唯一永久 Modifier definition、显式 Modifier
term CSR、路线标签、每路线独立 postfix IR 与总 `ANY_OF`、prerequisite CSR、milestone-candidate CSR、反向
解锁索引和拓扑序。`EconomyCatalog` 另外生成科技到 Good/生产方式/Resource 的反向绑定 CSR，
并验证全部 Good、生产方式、职业和 Resource 均有合法科技标签，职业不得直接持有
`tech.*` 门槛。任一内容缺绑定、引用未知科技，或科技没有内容/Modifier/Effect 消费者都会
导致冷启动编译失败。

每个节点都携带作者侧 `knowledge_basis`：`required_ids` 必须位于硬前置传递闭包，
`alternative_groups` 必须由可见研究路线表达，`exemption_reason` 只允许开局科技、时代里程碑和
纯观察辨识节点使用。该字段编译为 `technology_knowledge_basis_json` 并参与目录身份哈希，不新增
国家运行时状态、研究谓词或存档字段。

权威目录保存中文名称及结构化效果。`TechnologyCatalog.public_definitions()` 提供研究科技、中文路线标签，
并通过与详情行共用的格式化器生成中文效果摘要。`public_application_intersections()` 提供自动应用卡。玩家界面不显示
内部 `tech.*`/`app.*`/`route.*` ID。稳定 ID、dense 顺序、
Effect/Trigger/经济绑定与作者目录文本共同参与精确 catalog identity，因此本轮不迁移旧目录存档；
旧目录存档明确返回 `catalog_hash_mismatch`。

内容解锁审计验证每项绑定存在且确有消费者。建筑保留一个主 `technology_tags`（定义性科技），并可通过
`required_technology_tags` 表达零至多个 ALL 支撑知识——只限运行闭包确实需要、且不被主科技硬前置
闭包蕴含的知识，建材不计入；对应 `app.*` 的要求集合必须与建筑完整门槛
完全一致，否则目录编译失败。自动应用没有研究按钮、成本或进度，也不产生 Effect/Modifier/存档状态。
科技详情可以展示产业步骤、前驱、后续与专精分支；里程碑直接建筑绑定仍必须为 0。数值效果必须显式填写
作用类别、机制说明与原生消费者；生成器不得按名称、家族、首个建筑或数组位置补 Modifier。同一科技
不得解锁并立即固定加成同一物资、建筑、方法或自然资源。大气式
蒸汽机先解锁低产原型工坊，蒸汽动力再解锁通用蒸汽机工厂，蒸汽抽水单独解锁蒸汽矿井；
热力学不解锁新建筑，而是降低全社会生产链的动力煤投入；实验科学作为后续科学与研究机构的知识
消费者，不再借用造纸业填空。谷物脱粒显式作用于通用谷物、小麦、稻谷和玉米四种商品，不再把
“大田作物农业”家族当作伪商品。地产/租佃制度不再只加玉米庄园；其价值由庄园、稻作与种植园的
生产方法、岗位和后续土地制度共同消费。基础肥料加工与合成肥料、铜冶炼与青铜铸造、数字控制与
自主系统均保持“发明—扩散—标准化—规模化”的渐进职责。

数值层同时允许四种尺度：全社会产出/投入/居民消费，精确物资产出/投入/消费，自然资源回采与
经营性恢复，以及 `terrain|landform × sector` 地理适应。目录当前显式审查产生 358 条数值 term：
245 条社会/部门影响、53 条精确物资产出、9 条精确物资投入、5 条居民物资消费、16 条自然资源
影响和 30 条地理×产业影响。没有数值 term 的科技仍可通过解锁、硬前置、替代入口、标签或应用边
成为真实内容消费者；完成流程不得等待不存在的 Modifier ACK。

建筑 ID、时代分布与内容指纹由稳定 manifest 和目录结构不变量守门，不在文档里复制固定配额。
每个生产建筑以 `industry_chain_id`、`progression_step`、七级 `maturity_rank`、成熟度显示名、
产业角色、前驱建筑和终端原因描述其真实产业位置；这些字段只进入冷目录、UI 和审计，不进入
Native 可变状态或 PKEC。高阶知识不会淘汰、删除或禁止建设低阶设施；新旧方式以配方、投入、岗位、
资本、地理与利润竞争。`upgrade_family_id/tier` 只用于真正可比较的生产方式，不能用近似重复建筑
填充时代或伪造产业阶段。完成石材辨识后直接解锁采石场并实际生产原石（开采已探明的石料储量）；
完成打制石器后解锁石器打制工坊与石矛作坊，消耗原石加工打制石器与石矛；
野生韧皮采集先提供韧皮纤维与采集营，纤维捻制再消费该知识并解锁基础衣物与韧皮裹衣棚。
狩猎营在 committed economy cycle 实际产出生皮后，通过既有
`Economy → technology.practice.hide_working → Trigger → Effect → Country` 路径授予永久
`breakthrough.hide_working` 证据；它与野生动物目击二选一揭示生皮刮制。狩猎营与生皮刮制棚施工
均只使用原木，不再反向依赖尚未解锁的韧皮纤维。石器狩猎营每劳动日副产 `75` 生皮与 `45` 毛皮
（毛皮是有毛的优质皮，约为生皮六成；两者不得 1:1，否则同一张皮被重复计量，营地附赠的毛皮会顶掉
全村衣着需求而使生皮失去买家）。刮制棚按 `5231 生皮 → 3487 衣物` 折算，一座营地在中性衣着需求下
约能支撑 25 人的生皮衣物链或 22 人的直接毛皮衣着，两者合计约 47 人、略高于 40 人开局人口——
刮制棚因此是前期必建而非可选；它仍按实际生皮库存部分开工，不凭空生成衣物。
相邻核心产业步骤按时代间隔和生产闭包审计，不以固定建筑数量迫使某个时代膨胀。

Good 的 `tech.*` 标签是生产许可，不再只是可见性标签：每个 Good 的标签集合必须精确等于全部
实际生产者的直接科技集合，每个标签都必须有同科技直接解锁的活动生产者。
目录测试从七项开局科技和预建产出开始，对每个首次解锁商品的硬前置闭包做固定点推演；替代知识入口
逐路线单独推演。建筑只有在科技、建材候选、必需投入候选和资源辨识全部满足后才算可运行。首个生产者
不得依赖自己的首次产出；同投入同产出只有在硬前置闭包内已有更早生产者时才合法。`required_q16 <= 0`
的软投入仍会形成市场需求，但不会编译为隐藏科技门。操作闭包与包含建材的施工闭包分别守门；开局预建
建筑的建材组只在施工闭包中豁免。跨目录产业审计还要求每种实际产出 Good 都有居民、生产、建设或
硬编码运行时消费渠道，且首个有效需求最晚不超过首产出一个时代；每项非辨识知识也必须在本时代或
下一时代进入解锁、Modifier 或硬编码运行时消费者。远洋船舶、铁路设备等资本品进入后续船运、港口、
铁路、钢铁、油井和矿山升级的建设清单，避免只生产不投资。生成器使用同一供给拓扑分配时代名额，
连续运行两次必须保持网络、建筑、商品资源及组合 SHA-256 不变。

本轮增加 11 个纯内容生产方式：蒸汽航运、自动化港口、自主航运、水力发电、流域治理、智能
水网、森林遥感、自主林业、高地精准农业、智能牧业和专用商品作物。每项生产方式只绑定自己的
显式应用科技；例如蒸汽航运应用科技硬前置吸收蒸汽密封、远洋航海、蒸汽动力与海岸船厂知识，
再单独解锁蒸汽船坞。它们只使用现有岗位、商品、
资源、配方、气候与 postfix 建设条件。自动化方法把对应普通岗位减少 20%-50%，同时把机械、
电力、计算、自治系统或科技值投入价值提高至少 15%；河流、森林、高地、牧场和种植园方法在
目标条件下的基础产出至少高于对照方法 20%，不满足条件时不可建设。

## 天气研究经验

全量 ACTIVE 在日结算末尾读取同日已提交的 Climate 与 Country 领土快照。台风、大洪水、干旱、
季风、霜冻、风暴潮、热浪、冻融与连续湿季按国家和天气种类聚合为 `WEATHER_OBSERVED`。
已掌握的经验通常停止产生新观测。干旱仍逐日供「旱年储备」累计。连续歉收继续由 Economy 发布。

冻融使用上一提交日与当日温度跨过 0.18 的升温过程。台风和风暴潮以当天真实作用的气旋覆盖格为准，
气旋计算采用世界气候配置。干旱与热浪的分类使用天气计算所读温度相对当日 30 日均温的距平。
连续湿季要求季风强度至少 0.62，并把土壤湿度异常加 0.5 转成 0–1
湿度尺度后与 0.55 比较。手动推进使用相同的湿度换算。

观测日期保留为当天。待提交命令复用现有存档段，下一日由 Events 提交，再经 Trigger → Effect →
Country 授予经验。事件源与 V1 载荷沿用原契约。`runtime_weather_research_test.gd` 用正式 Trigger
目录校验九种观测各自生成对应的发现命令，覆盖中性领土、低于门槛的观测以及存档保留待提交事件。

## 发展成就与连续资格

`DevelopmentAchievementCatalog` 是静态目录，不拥有独立运行时。它定义稳定
`development.*` 信号、时代、目标文案、指标类型、主体、阈值与持续日数。Economy 在现有
实践事实扫描中按国家聚合人口、聚落等级、建筑装机/活跃规模、产业就业与产出、人口加权满意度
以及贸易量、基础价值、订单、商品和伙伴数；只遍历活跃聚落、建筑组和贸易聚合行。

提交事实使用 `EVENT_COUNTRY_DEVELOPMENT_METRIC = 17` 与
`PAYLOAD_COUNTRY_DEVELOPMENT_V1 = 10`。Trigger protocol v3 的
`CONSECUTIVE_DURATION` 每个提交日最多推进一次，跌破阈值清零，同日重复不累计，采样日空洞
重新起算。Economy 只在三种情况下发布某国某指标的事实（国家已持有该信号的不再发布）：
达到资格阈值时每个 epoch 都发；从达标跌回不达标时立即发一次以清零；一直不达标时最多每
30 天发一次（`DEVELOPMENT_IDLE_FACT_INTERVAL_DAYS`），只为刷新 UI 当前值。被跳过的不达标
采样对 Trigger 等价于清零：下一次达标采样落在覆盖期空洞之后，从本期覆盖日数重新起算。
此前每个 epoch 发布全部未持有指标（8 国约 730 条/日），ACTIVE 吞吐从约 33 降到 21 日/秒。达标后沿 Effect/Country ACK 路径授予永久 `development.*` 信号；Economy 不直接
写国家研究状态。科技 UI 不在左侧研究队列栏展示总体国家发展目标；发展成就仅在选中科技的详情中，
按该科技实际引用的发现条件或研究路线展示门槛、当前值与连续天数。核心知识与各研究路线
分别解释，未知科技名称、效果和路线名称保持遮蔽。

## 国家研究状态与日结算

PKCN v12 为每个国家保存：

- discovered/completed/pending 三个 bitset；
- 仅保存非零项的排序稀疏进度表；
  进度可以超过目录基础花费：当 `country.research.cost_factor` > 1 时，有效花费
  按 Modifier 上浮，结题进度以有效花费为准。PKCN 恢复校验接受不超过
  `base_cost × cost_factor_clamp_max`（目录上限，默认 4.0）的进度，避免把合法存档
  误判为 `country_save_research_progress_invalid`；
- 四个固定领域、每领域最多八项的队列；
- 合计严格为 10,000 的四个 basis-point 权重；
- 自动采购开关、每日预算、暂缓库存与累计审计计数。

研究日使用整数最大余数法分配科技值。10 点在 70%/30% 下严格产生 7/3；领域内完成后的
溢出进入同领域下一项目。阻塞队列（队列头无法推进）的剩余份额进入
`deferred_unallocated_points`，不会泄漏到其他领域。空队列拿不到份额：它的分配会按
仍有队列的领域权重并回去，因此只排一项时，默认 25/25/25/25 也会把当天国库存量全部
投进这一项。否则空领域会按最大余数拿走最后几个点且永不消耗，进度停在成本之下、
存量显示为 0。调整权重或入队后会释放已暂缓库存。移出队列不删除已投入进度。

完成节点先进入 pending，并在同一研究日登记稳定 Effect instance。生产调度里
`effect_runtime`（priority 85）早于 `country_daily`（255），若等到下一个国家激活循环
才 upsert，当天 Effect 已经跑完，ACK 会对不上，节点会一直停在待生效。国家 slice 在
Effect 仍有到期工作时会升起 `country_day_barrier`（研究日结束后 `country_should_run`
已为假），让 continuation **循环**抽干 Effect→Modifier→gameplay ACK。Trigger/Ideology
的 `should_run` 不算硬 ACK，不能单独钉死日历。经济 epoch 仍在进行时，即使硬 ACK
尚未空闲也要继续 catchup；硬 ACK 仍到期但经济已抽干时，放下 `country_day_barrier`，
让下一渲染帧能进入下一个国家日。下一个国家日先确认 Effect 事务已 ACK，或确认该科技的 `UNIQUE_SOURCE`
Modifier 已经落地；若 instance 仍未 ACK，则在该国家日直接套用同一 UNIQUE_SOURCE
（幂等替换），避免漏掉 Effect 早晨、抽干一轮不够、或 Effect 跨日切片卡死时永远待生效。
研究分配本身仍严格按国家日执行一次；但同一国家日的 continuation 允许再次进入
`run_research_day`，只处理已经 ACK 的 `pending` 激活，不重复消耗科技值或推进研究进度。
因此单项队列在达到成本后不会因为没有下一项或没有新的入队命令而停留在“研发中”。
已登记但未 ACK 的 instance 每个国家日会被重新排入 Effect 队列。GM “揭示全部未来科技”只写 discovered bit。

Country ACTIVE（worker 唯一写者）下这条链走 Host peer：`run_research_day` 每个国家日发一条
`ENSURE_TECHNOLOGY_EFFECT` intent，主线程 peer 适配器把 `technology.<id>` instance 登记到
**Effect POD**（F8 下同步 `EffectRuntime` 只是回灌目标，往它 upsert 不会让 worker 看到），
并按 POD 快照里的 fire/ACK 判定 READY。适配器答 PENDING 时该 intent **不再重新入队**：
`poll_country_worker_intent` 已经把它取走，塞回去会让同一次 pump 的抽干循环把同一个探测
重复执行到上限，并在持有 `_country_transport_mutex` 的情况下把主线程读快照拖到每帧数十毫秒。
与之相邻的一个坑（开拓落地结算踩过）：`DCWorldExt::effect_should_run` 在 EFFECT 归 worker 时
恒为 false，于是 `effect_runtime` 这个 SUS job 整体不跑。但 `dispatch_effect_native_country` /
`dispatch_effect_native_economy` 是**特意不抑制**的——家族开拓的 CLAIM+SETTLE 事务由 Economy
挂在同步 `EffectRuntime` 上，不在 worker 的 Effect POD 计划里。适配器留着却没有调用方，等于没修：
CLAIM 永远送不到 Country、拿不到 ACK，而 `dispatch_native_economy` 又显式跳过尚未拿到 Country
ACK 的开拓事务，远征就永远停在 `EXPEDITION_SETTLING`。因此 EFFECT 归 worker 时该 job 仍需跑一遍
**精简通道**：只调这两个适配器加 `ack_effect_native_country`，不跑 `run_effect_daily`、不碰
Modifier 适配器、不走 `dispatch_transactions` 兜底路径。

Host 侧构造 `CountryPeerIntent` 时，`effect_instance_id` 必须与同步
`NativeCountryRuntime::make_peer_intent` 用同一条派生式，即
`((target_handle & 0x00007fffffffffff) << 16) | (technology + 1)`，`effect_generation`
取 `target_handle >> 32`。若改用每日变化的 `request_id`，每个 worker 日都会新建一个 Effect
实例，fire ACK 永远无法跨日被观察到：科技一直停在 pending，每天新增一批 intent 反过来拖慢
worker 与依赖国家日的其它结算（例如开拓落地）。

正确节奏是每个国家日一次探测——当天 Country 以「保留 pending」方式收尾日历（与 peer 拒绝
共用 `commit_rejected_day`，不重复消耗科技值），次日发新 intent 重试。但这条软提交必须传
`advance_generation=true`：peer 拒绝冻结 generation 是为了让重试保留身份，而 pending 软提交
当天的命令与研究进度是真实状态，`country_committed` 与 UI section cache 只在读视图 generation
变化时才刷新——冻结它会让研究队列面板一直停在命令提交前的画面。

## 科技值经济

`technology_points` 是可库存、可国内贸易的普通 Good，数量缩放使用 `GOODS_SCALE=1000`。
科研机构沿用工业建筑结算：真实就业和普通投入满足后生产，产出先进入当地市场并由商人
收购。开局五座观察建筑仍是两人传知者作坊、无日常原料，但按路线分化：口述记忆圈日产
`1000` 且无地理/气候门；物候观察棚日产 `1500` 并走 `phenology_observation` 气候；牧群
议事帐日产 `1600`，要求本地 `pasture` 承载力并用草皮建造；潮汐观察屋/洪水历法祭所分别
日产 `1700`/`1800`，优先消耗芦苇，祭所还要求 `paddy_land`。它们不进
`research_institution` 升级族，只吃知识部门产出因子。现代技术知识家庭在教育文化 bundle
中少量消费；启蒙以后的指定产业把科技值列为
显式软投入，完全缺货只降低 5%–15% 产量。

经济周期的采购顺序为：

1. 建筑预留生产投入；
2. 家庭与企业完成私人购买；
3. `government_research_procurement` 按 `(price, cell_id)` 扫描国家属地剩余库存；只向
   `population > 0` 的活商人付款。家庭人口结算可以当场把商人 cohort 清零，但
   `STRUCTURAL_REMOVE_EMPTY` 与商人修复要等到结构提交之后才发生，因此过期 CSR
   巷不是做市商：该市场本周期跳过采购，不扣国库、不把整张经济图打成 FATAL。
4. 国家现金减少、市场库存减少、当地活商人按人口获得同额现金、国家商品国库增加；
   Country ACTIVE（unique-writer）时上述国库侧经 Host `RESEARCH_PURCHASE` peer 落地，
   且 `COMPLETED` 终态只在 Economy 政府采购 continuation 结算时 flush（通用
   Country/Economy stage flush 跳过）；若 Country plan 仍打开，flush 同时写入
   `next_state` 与 authority，保证审计/UI 立刻看见扣款与科技值入账；
5. 剩余库存再进入国内贸易。

采购受每日预算、国库现金、市场库存与队列剩余成本限制，并计入需求 EMA、价格形成及现金/
商品守恒。国家研究在下一日消费国库科技值，形成明确的一日经济边界延迟。v1 不允许跨国采购。

这笔钱在支出侧可见：采购结算时按付款国累加进非税支出通道的第 0 槽
（`non_tax_outflow` 的 `research_purchase`），由同一次 `commit_fiscal` 随五类税种一起
发布（见 `tax-fiscal-runtime.md`），国库收支的支出构成、净额与日序列都包含它。采购按
epoch 开冻结的市价成交，同时压低市场库存、抬高 `business_demand_ema` /
`realized_withdrawal_ema`，所以涨价压力落在后续批次而不是本次成交价上。

epoch 内重读实时采购策略（某国 `remaining` 归零或整轮结束时唤醒新需求）只在购买阶段
（phase 0）或整轮结束后进行。phase 1 只把价格上限信号记到 `remaining` 上，不发生购买；
2026-10-13 之前在 phase 1 也会重读，`remaining` 被信号扣到 0 就被当成“买完了”，实时需求未变
于是判定新需求出现、游标归零。候选不超过一个切片（32）时整轮一次走完不会触发；后期属地
市场超过 32 个后每次调用都从头开始，排空循环耗尽 2^20 次守卫，以
`government_research_guard_exhausted` 致命停机。

## Modifier 消费者

科技目录生成永久 Country definition，source type 为 `TECH`，source ID 为科技 dense ID + 1。
已接入消费者包括四领域研究效率、研究成本、科研机构产出、五类经济部门产出、施工成本/
时间、国内贸易容量/速度、全部 Building upgrade family 产出、按稳定建筑类型生成的精确产出
因子，以及旱灾、洪灾、寒冷和热害损失。Economy 在 epoch capture 一次性冻结国家×生产家族、
国家×建筑类型和四类气候适应 Q16 因子；生产热循环只读连续 POD，不查询字符串或
ModifierStore，也不会为每个建筑实例创建 Country Modifier。

Modifier 不再是非开局科技的强制模板；当前有 90 个可研究节点采用纯解锁/纯内容效果，空
Modifier key 不发送 Modifier 命令、不等待 Modifier ACK，但仍发送 `technology.adopted`。
数值效果只保留给已有建筑、方法或领域消费者，专业路线用真实投入、岗位、配方、地理与制度差异
形成 build 身份。作者合计上限为家族/建筑
+400%、全国部门/研究/贸易 +400%；目录把家族/建筑/五部门/贸易钳在 `[0, 8]`，四领域研究
效率 `[0, 6]`，气候损失 `[0.20, 1]`，建设成本/时间 `[0.40, 4]`。不存在只有全国泛化效果的科技。
结构化内容摘要使用资源自身的中文名称，覆盖建筑、物资、阶层、资源、地块、地形、
地貌和气候条件，不向玩家显示内部稳定 ID。

Modifier 只改变配方结果、科技值到进度的转换、施工参数和贸易能力，不直接增删现金或商品。

## UI

`CountryPanel` 只是全屏 shell：一条 section 标题条加内容区，不再叠加国家档案、摘要卡或
section tab；section 切换只由底栏 `CountryActionBar` 驱动。经济 section 挂载只读
`EconomyWorkspace`，经 `CountryFacade.treasury_snapshot()` 展示国家现金与全部非零国库物资；
政治/军事/外交暂用统一 `SectionPlaceholderScreen`。科技 section 挂载全屏
`TechnologyWorkspace`：顶部状态条与紧凑导航工具栏，中央默认「可研究」清单，可切换聚焦科技树
与网络总览；左侧研究管理栏与右侧科技详情均为常驻列并参与中央排版；窄屏分别收至抽屉。右栏内容
在固定宽度内换行并纵向滚动，不允许横向裁切。搜索框保持紧凑固定宽度，工具栏剩余空间由 Spacer
吸收。

科技树与总览画布使用剪纸 / 卷轴位图（`assets/ui/technology_tree_v1/`，经
`TechnologyTreeArt` 缓存访问）：宣纸平铺底纹、时代手卷标题、领域燕尾签与纸章、知识卡底板
（已知 / 未知折纸 / 选中朱砂 / 里程碑铜框）及状态印章。全部在既有 `_draw()` 中即时绘制，
不新增节点、着色器或重绘触发；贴图缺失时回退原 StyleBoxFlat / 图标字体。未知与已揭示未可研究
节点只使用未知底板与印章，不泄露语义。

工作区不持有 `CountryFacade`、玩家国家句柄或命令序列。权重、预算和队列操作只发出结构化玩家意图，由 `PlayerController` 解析正式会话、分配下一日生效日与单调 sequence，再委托 `NativeCountryRuntime`。

打开科技 section 时只装配拓扑（`TechnologyTreeLayout.build_topology`）与 soft-edge 索引，
不立刻对全图数千条 visual edge 做贝塞尔烘焙；完整 `build()` 仅在 `layout_report()` /
审计路径按需触发。工作区外壳是卷宗样式：顶部 `DossierChapterNav` 切换「可研究 / 科技树 /
总览」（固定宽度，选中签条按页签序号插值，布局变化中途不会错位），时代步进只在科技树模式出现；
其下 KPI 条（`DossierKpiCard`）显示当前时代、科技值库存、日研究投入、在研项目、国库现金，
库存/投入/国库带最近 30 个研究日的迷你曲线（工作区按 `last_research_day` 自采样，不新增
runtime 字段）。工作区高度低于 480 时 KPI 条切为单行 `dense` 模式，窄宽下隐藏投入与国库两张。

玩家日常默认视图是 `TechnologyAvailableView`：单个自绘 `TechnologyAvailableList`（无逐行节点），
分「研究中（state 3，按领域与队列序）/ 可立即研究（state 2，按领域）/ 待生效（state 4）」三组
卡片网格，卡片显示时代、成本、路线、队列位次、进度与预计天数，带「加入 / 移出」按钮和
「在科技树中查看」入口，只绘制可见滚动区；`app.*` 不进清单。需要纵览时再进入自绘 `TechnologyTreeView`：农业、工程、科学、社会四个权威
领域同图展示。每次取前一、当前、下一可见时代；时代内按硬前置深度分层，同深度同领域的兄弟在本泳道
内向下叠放，避免横向溢出。列宽随中央画布均分，节点不超出画布；内容较短时垂直居中，较高时只
允许纵向平移。时代里程碑已退出玩家研究（见
[时代晋升](era-advancement-runtime.md#4-科技数据与科技-ui-b1-数据b3-ui)）：它们仍是目录中的内部
时代令牌，但玩家科技 UI 全面隐藏——可研究清单、聚焦树（不再有底部「时代里程碑关隘」与候选进度条）、
总览计数、搜索、详情前后置与研究条件都跳过 `is_milestone` 节点；`TechnologyTreeLayout` 以
`retire_milestones = true` 构建时丢弃其全部入/出边且不占行（作者编辑器仍按默认 false 排出里程碑）。
旧存档若队列里仍有里程碑，队列行照常显示但只能移出（不可拖动，详情只给「移出研究队列」）。
KPI「当前时代」仍按已生效（state 5）的里程碑推导。
细分 `main_lane` 只保留为节点路线信息和同层排序依据，不再为每条路线单独留出整张画布。
窗口内跨领域硬前置画实线；窗口外时代关系由时代翻页承接，选中节点时才显示其真正的相邻时代可点击入口；
应用交汇只在选中端点时显示细线（`index_soft_edges` 预索引，避免每次 focus 扫描全部 application 边）。


独立自绘 `TechnologyOverviewView` 以四领域为行、可见时代为列，是掌握度账表：行首显示领域
「已掌握 a / b」，单元格显示「已掌握 n / m」与已掌握/研究中/可研究堆叠条，只统计已呈现
（state ≥ 2）的科技；行高随画布自适应，四行在 1280×720 下完整可见。它不显示完整卡片或连线，
点击单元格返回聚焦视图；状态未变时跳过重算，揭示集合不变时只重新计数不重建格子。
聚焦树卡片较窄（< 150px）时省去与泳道表头重复的领域图标，把宽度留给科技名称，仍放不下才截断。初次打开优先选中最高权重领域的队列首项，
没有队列则选中最深可研究前沿，但仍停留在可研究清单；搜索、队列行、相邻时代入口和总览单元格
统一跳转到同一聚焦路径。

研究完成反馈：当玩家国某项科技从低于 4 进入待生效（state ≥ 4）时，`GameUIManager` 对
`technology_states` 做差分，经 HUD `ResearchToast` 提示「某某科技研究完成 · 次日生效」。
面板关闭时同样弹出；不新建 TechnologyRuntime，也不依赖 gameplay journal 消费。`ResearchToast`
是 `research_toast.tscn` 实例化的自绘卷宗便笺（最多两条，无运行时子节点），空闲时停止 `_process`。

时代 HUD：顶部中央纸徽默认只露下半，hover 快速下探并略放大，点击才完整展开与打开国家概况。
纸徽只是 HUD：它和日期栏同级挂在 `HUDLayer`，画在顶栏之上、所有面板之下，打开的国家卷宗、
检视面板与暂停菜单都会把它盖住。
时代晋升自 2026-11-08 起要求本时代科技 80% 必达，另满足人口、建筑、贸易中的两项；经济门槛与物资
成本按拥有的地块数增长，建筑与物资门槛大幅提高。完整数值与冻结订单语义见
[时代晋升领土规模规则](era-advancement-runtime.md#32-领土规模与高成本曲线2026-11-08-已实现)。

图标下方无重复时代名/晋升提示。国家概况是七项指标格（年度 GDP、人均 GDP、CPI、PPI、地块、
人民平均满意度、人民生活水平），指标下方隔一条笺线接续国家问题；问题条目是「纸贴图标 +
短标签」，与指标格同列对齐、同用纸面排版，不再单独包长条卡片，图标也不叠加染色。
奖励候选在概况下方用三张撕边纸片展示，移除全屏界面。`EraIndicatorViewModel` 依据
目录里程碑索引读取已提交研究快照，state 5 才切换时代；state 3 的队列进度按原生定点成本
计算，state 4 以 100% 等待 ACK。研究期间自顶向下覆盖 50% 不透明度金色，保持图标 alpha 轮廓。
纸徽共用图标轮廓作轻柔影。会话内晋升播放金环、纸屑与光扫，光点从纸徽飞至日历旁时代名，
抵达后文字才切换并闪亮；读档/新世界仅建立显示基线，不重播晋升。每日/国家/奖励事件通过
单个 100ms 定时器合并刷新，不增加逐帧模拟轮询。

时代奖励仍由原生 `era_reward_offer()` 持有候选与事务。`OPEN/ERROR` 只高亮纸徽边缘，
玩家点击才暂停并打开三选一，未选择时 Esc 可留待稍后领取。`SELECTED_PENDING` 保持既有
锁定与 ACK 排空，完成后恢复原时钟；完整会话与读档规则见
[玩家会话运行时](player-controller-runtime.md#时代纸徽与待领奖励)。回归入口：
`tests/ui/era_indicator_ui_test.gd`、`tests/technology/era_reward_notification_regression_test.gd`。

迷雾按「可研究集合 ∪ 其直接未知后继」裁剪聚焦视图。只有揭示条件已满足且全部硬前置已完成
的节点才显示名称；已揭示但前置未完成的节点与未发现节点一样只画暗轮廓。总览固定显示四个领域，但只列出至少一个
可研究节点的时代列，不显示未发现路线、未来时代名称或节点数量。未知前沿只画暗轮廓，不显示名称、成本、
效果、搜索文本或辅助文字。hover 或选中节点会高亮完整前置链与直接后继，无关节点降低对比度。

两种视图永远 1:1 绘制，没有缩放。聚焦视图依靠有界节点集保持文字清晰，必要时可拖动背景；
总览使用固定密度刻度，不把缩小文字当成信息压缩手段。

所有政策控件改完即生效，界面上没有任何提交按钮：`ResearchAllocationBars` 是四行横条
（领域 icon + 名称 + 「队列 n/8 / 空队列」+ 份额条 + 百分比）。拖动按「按下点到当前点的
水平位移」做相对调整，误点不会让权重跳变，按下未移动则一条命令都不发；拖动一行时其余三域
按原比例缩放，最大余数法保证 `sum == 10000`，松手提交一次 `SET_RESEARCH_WEIGHTS`；
「均衡分配」恢复各 25%。空队列行淡化并注明「空队列的份额并入其他领域」，与运行时把空领域份额
并回非空领域的规则一致。拖动中实时预览各队列项的预计天数。

科技投入份额（`research_share_bp` 0..10000）不再在科技面板里调整：政策面板里的
`ResearchBudgetNotice` 是一张只读「预算指引」撕纸便笺，显示当前占比与折算后的每日科技预算，
并提供「前往预算调配」直达国民经济 · 国库。写入口统一到国库页的预算卷宗
（`FiscalBudgetPage`）：科技 / 时代收购 / 开拓三条 `ChannelShareSlider` 共享同一个 100% 池，
可拖上限互相收窄；`NationalProcurementSlider` 管国库总额 0–10%/日；军事是独立信封。
提交仍走 `PlayerController.request_command(&"procurement.set_policy", {...})`，四项份额一次带齐，
`era`/`colonization` 为 -1 时沿用原生自动分配。政策读取顺序：
`PlayerController.get_procurement_policy()` → 本地已提交值 → 原生快照 → 默认 2%/50%。
队列排序完全依赖拖放，队列行（自绘 `TechnologyQueueRow`）显示位次、
名称、预计天数与进度微条，悬停出现移出按钮。

预计天数只在 UI 估算：取最近至多 8 个研究日 `progress_total` 的日均增量为研究速率，按
「本领域权重 / 非空领域权重和」得到领域速率，再按同领域队列前方剩余成本累加求天数
（显示「约 N 日 / 超过 999 日 / 暂无投入」，样本不足两天时留空）。详情卡用事实表展示时代、
领域、完整研究成本、类型与路线，进度块下方显示「队列第 n 位 · 约 N 日」。

刷新链：`country_committed` → `GameUIManager` 标记 TECH 脏（面板关闭时也失效缓存，重开即最新）
→ 延迟 flush（科技页 50ms 节流，计时器回调统一清除节流标志，不会因计时器提前触发而永久吞掉
后续提交）→ `CountryViewModel.build("technology")` → `TechnologyWorkspace.refresh_research()`。
工作区不持有、不修改 view model 缓存字典；科技页打开时经济事件批次也会以 500ms 节流补一次刷新。

日 tick 只走 `TechnologyWorkspace.refresh_research()`：整份研究快照签名不变时直接返回（p95 约
5µs）；变化时树只在可见进度条节点的 progress 变化时 `queue_redraw()`，不重算局部几何或迷雾；
隐藏总览不刷新单元格；可研究清单只修补状态与进度并重绘；队列行仅在队列构成签名变化时重建；
KPI 卡各自按输入签名更新（时代标签按状态数组哈希缓存）；详情卡仅在选中项或相关状态变化时
重建前后置行，状态未变时不再重设主题色。研究日刷新 p95 约 0.25ms（冒烟测试门槛 1ms）。
可研究节点显示路线标签、当前阻塞谓词、证据数量、首次发现日和第一证据格；
未知节点仍不读取或显示名称、效果、前置、路线或辅助文字。

可研究科技的名称、效果摘要、路线徽章、前置科技名称和发现证据均显示中文；内部稳定 ID 只用于
索引与命令提交。未可研究的前置仍显示为“未知科技”，不会通过条件详情泄露名称。

## 启动、存档与兼容性

- `NewGameConfig v3` 保存外国数量、起始国家现金、每日科研采购预算、四领域权重和自动采购开关；
  v2 迁移时外国数量为 0。
- PKCN v12 保存完整研究/信号状态，并把科技与研究信号、揭示条件 IR、Effect recipe/Modifier term IR、
  Trigger 定义摘要和全部内容绑定摘要混入 catalog identity。
- PKEF v11 保存 Effect program hash、实例、事务/ACK 和时代奖励冻结计划；PKTR v6 保存突破
  与发展成就阈值累计、最后采样日、连续进度、来源游标和未派发效果。
- PKEC v52 保存采购累计、科技值市场/在途状态、实践发布所需的经济权威、联合审计基线，
  以及 D7 M1 的 Economy-owned fiscal peer escrow；PKEC v58 起财政段还为每国保存本批科研
  采购现金（`research_purchase_cash`），用于国库支出侧与净额。
- PKSV 恢复顺序保持 PKCN 在 PKEC 之前。
- provider manifest 保存 `technology_industry_revision = 2`；缺失按 revision 1 预览，但禁止载入。
  PKCN/PKEF/PKTR 的旧 schema 或任何相关 catalog identity 变化统一返回
  `catalog_hash_mismatch`，不做 ID 映射、默认补齐或静默迁移。

## 聚焦验证

- 分布排查工具：`tools/export_technology_tree.gd`（headless 运行）生成 Civ 式交互报告页
  `tools/technology_tree/technology_tree_report.html`。报告直接消费 `public_visual_edges()`，
  区分硬前置、替代说明、应用交汇和里程碑候选，并展示结构化内容效果与机会成本；
  `-- --check` 只读模式用于拒绝陈旧 HTML/Markdown，详见该目录 README。
- `technology_catalog_test.gd`
- `technology_network_design_test.gd`
- `technology_content_binding_audit_test.gd`
- `technology_unlock_closure_audit_test.gd`（普通与 `--construction` 两种闭包）
- `technology_industry_chain_balance_test.gd`
- `technology_research_runtime_test.gd`
- `technology_breakthrough_trigger_test.gd`
- `technology_procurement_runtime_test.gd`
- `technology_procurement_country_worker_test.gd`
- `country_late_command_reschedule_test.gd`（UI 时钟落后或超前于 ACTIVE worker 时，研究命令都必须排到 `simulation_committed_day+1` 执行，而不是按 `country_command_day_already_committed` 丢弃，也不得排到未来 UI 日导致左侧队列长期为空）
- `technology_cheap_node_cost_display_test.gd`（`country_effective_research_cost` 对 `base_cost < 1`
  取下限 1 缩放单位，因此 `cost_points` 为 0 的节点仍需付费；UI 必须用
  `cost_points_scaled` 而不是整数除法得到的 `cost_points`，否则会显示成「0% · 还需 0」）
- `technology_modifier_activation_test.gd`
- `technology_workspace_smoke_test.gd`（含份额条交互、可研究卡片、KPI、总览计数、研究日刷新 p95 门槛）
- `technology_refresh_latency_test.gd`（真实开局 20×/5×/1× 下面板跟随提交的最大滞后、暂停收敛、关闭后重开即最新）
- `technology_workspace_screenshot_qa.gd`（需带渲染运行；1280×720 / 1366×768 / 1920×1080 三视图截图到 `tmp/technology_workspace_qa/`）
- `country_runtime_test.gd`
- `economy_rolling_runtime_test.gd`
- `economy_trade_runtime_test.gd`

## Effect Runtime 接入

科技研究、发现、前置条件和完成位仍归 `NativeCountryRuntime` 所有。完成
科技后，原生运行时建立稳定的 `(country_handle, technology_dense_id)`
Effect instance；其专属 recipe 至少生成永久 `technology.modifier` 和
`technology.adopted` 事件，必要的 Country/Economy 命令与它们共享一个事务。Modifier
definition key 和 term IR 继续由科技目录编译，未在 Effect 目录中复制数值配置。PKCN v12
仍只保存科技权威状态，PKEF v11 保存 Effect instance/transaction。正常路径仍等 adapter ACK
到齐；若下一国家日 UNIQUE_SOURCE 仍未落地，Country 直接套用同一 UNIQUE_SOURCE 后才把
pending 转成 completed。

## 运行时 capability（2026-08-25）

`TechnologyCatalog` 将 `runtime_capability_tags` 编译为扁平 offsets/tags；稳定
字符串只在配置期解析。当前远程观察能力
`research.observe_visible_foreign` 由 `tech.magnetic_navigation` 提供，效果为
“当前物理视野内的境外地块可以提供研究证据”。国家完成位仍是唯一权威，
`CountryFacade.has_completed_technology(handle, dense_id)` 做 O(1) bit 查询；不新增
Modifier、第二 TechnologyRuntime 或存档字段。catalog identity 因内容变化而改变，
旧 PKCN 按现有 `catalog_hash_mismatch` 策略拒绝。

