# 专项开发约束

## 跨市场路线和每日多商品结算

- 全国按国家、行政区模式按行政区划分市场。同一市场内的地块不能互相买卖共享库存。两个方向各按出口方运输能力、实际起讫口岸、通行条件和当天报价处理，无返程折扣。
- Economy 按起点市场、终点市场和运输能力层保存有向路线。探索按来源市场合并商品，首轮优先低成本可达目标，后续轮换紧缺目标和普通机会。目标数只约束一次发现，不裁掉已有贸易伙伴。无交易和报价变化不触发重新寻路。市场编号变化时只迁移成员与锚点不变的两端，交通图变更会重建路线。
- 每日派单从活跃市场商品构造供需位图，逐条筛选已知路线并重报价格。统一排序后检查存货、买方剩余需求、商人资金、两国运力和财政余额。补贴请求保留财政意图，次日重新报价。同日起讫格相同的订单每 16 行占一个名额，耗尽名额后其他未装满的订单仍可加行。当天交割，距离影响实物损耗。
- 贸易续跑在原字段后写 TLN1。旧档首次结算校验缓存端点后接入，已被覆盖的旧路径靠探索补齐。新档保留有序路线与未完成的搜索，读完并校验整段后安装。前台仅使用发布结果。
- 经济记录 v26 的 trade_known_routes 是已知方向数，trade_routes_checked 是当天运输能力匹配的方向数，trade_lane_quotes 是商品交集中的报价尝试数，trade_multi_good_orders 是当天多明细订单数。trade_candidates_accepted、trade_route_expansions 取窗口差值，trade_orders_dispatched 逐日求和。不要用前台缓存的 sample_day 代替后台提交日。

## 黄金采购与铸币

矿场先按商人库存目标、可用预算和折后收购价出售黄金。折后报价达到铸币面值时优先成交，只有剩余量按面值铸币。市场买入量进入实物库存，铸币量进入商品消耗审计。建筑的 `last_bullion_mint_receipt` 是 `last_producer_support_receipt` 的子项，工资、经营和业主收益预测只能计入一次。

黄金不能仅凭矿产供给生成采购需求。国内不同市场首次交易前，按同国、同一贸易连通区域的已提交供需和库存计算一周期缺口，按矿区供给分配备货目标。该目标每期重算，实际运输仍受现有贸易规则约束。投资评估可考虑商人资金能覆盖的后续产出，生产只能消耗实物库存。回归见 `tests/economy/gold_chain_test.gd`。

## 外交档案的条约国

军事外交视图按当前发布日用 treaty_in_force 筛选双方生效的条约。每份档案的 treaty_partners 按签约国槽位列出条约类型，包含观察国。外交页按 DiplomacyProjection.TREATIES 的顺序分组，每种条约列出所有签约国，标题按国家去重计数。缺失字段时隐藏本栏，空表显示「暂无条约国」。参战预览另按求援规则生成。

## 宣战确认

军事外交视图与正式求援共用 MilitaryCore::war_call_candidates。按视图次日的宣战资格筛选，ally_slots 为防守方候选（含防御协定），attacking_ally_slots 为进攻方候选。界面只排版已发布的国名。候选国可能拒绝求援，最终参战以命令生效后的战况为准。

只在改到对应功能时读本页；通用规则在 [development-guide.md](development-guide.md)。

## 军事摘要的市场报价和国有建筑清单

- 军事采购摘要通过 economy_api::military_read_markets 一次传入已排序去重的商品序列。经济模块在单次读取内按市场编号收集有活商人的市场和锚点，输出按请求商品顺序、再按市场编号排序。名册只在本次调用内复用，同日再次读取也要反映人口变动。
- 保留商人营运库存下限。有货时允许出售已有库存，即使本地无法生产。空库存且满足生产条件时仍输出零可售量与价格，供缺货预测使用。装备库存归属按报价行的锚点判断。

- Economy 的 military_read_state_buildings 按提交顺序读取建筑类型列，仅对有效的 kind 3 行读取数量，并对正数量行输出地块、类型、角色及数量。保持 64 位数量，不去重或重排。
- 未初始化、正在存档或正在读档时清空输出并返回 false，军事端保留原清单。已就绪但无有效行时返回 true 和空清单。回归见 economy_runtime_building_metrics_tests.cpp。
- 分析每日发布耗时时单列 PK_SIM_DAY_TRACE 状态。该开关会额外逐字节计算人口、库存等数组的追踪哈希。比较时保持开关相同，另外用关闭追踪的样本检查整日收益。

## 启动生产者的原料与建设材料

- 候选的市场与商品索引有效后，可复用本次读取的正库存。零库存仍须检查供给与生产资格，建设材料还要保留本地启动生产者的递归路径。
- 建设数量按效率向上取整。覆盖率严格低于当前最佳时才可提前淘汰，平局仍按折算价格与商品编号裁决。该处饱和计数只在函数内使用。
- 激活前的建设材料检查仅在绑定国家运行时且当前线程持有本实例 DerivedTechnologyScope 时请求冻结科技查询。保留科技覆盖输入、未绑定国家及作用域外的原有查询。变更时用 PK_ECONOMY_MEMO_VERIFY 对照已提交视图，另跑关闭核验的计时组。

## 生产者选择计时与报价对照

- `PK_ECONOMY_STARTUP_TRACE=1` 下，`startup.in_edges`、`startup.in_wages`、`startup.in_construct` 按相邻时间点统计成功完成成本评估的候选，三项合计为 `startup.sec_inputs`。递归选择的子调用仍包含在父调用耗时内，不能将跨层合计直接当作整日耗时。
- `owner_opportunity_quote` 也计入建筑详情查询。检查工作量时保留相同模拟日、相同调用次数的对照，另核对招聘、业主转岗、缓存命中及守恒。若高速回放的调用次数不一致，保留该差异，另用低速回放交叉检查。

## 就业匹配的建筑引用

- 地格就业期间建筑行区间和建筑列地址固定。招聘、岗位流动和业主转岗按全局组号减地格首行取 `cell_groups` 中的只读引用。空缺门槛直接使用调用方已选定的目标建筑。该引用可读到前一次转岗写入的新值，不能改成复制岗位数的快照。人口迁移会改变人口行，不能把建筑引用的生命周期套到人口行上。

## 市场重建时的单地格迁移

- 以地格连接新旧市场，禁止按市场编号是否相同判断能否直接迁移。只有两侧都恰含该地格、库存价格和人口短缺率的加权乘积可证明不会饱和，才能省去分配与加权。仍需对库存及需求取非负值、应用固定价格和价格上下界。拆分、合并及可能饱和的行保留完整计算和计数。
- `economy_runtime_market_topology.cpp` 中临时加权数组使用压缩行号，最终市场列仍按完整市场编号写入。`country_capture.technology_metrics` 耗时包含市场地理刷新，解释尖峰时应分开测量。

## 经济变更登记与分页

- `ChangeRegistry` 的列索引只引用本登记表中稳定的条目。命中时核对完整域和列号，未命中按完整字段查找。若引入注销或迁移条目，必须同步处理索引和写句柄的生命周期。
- 同一页重复写入仍要递增变更版本。仅在本批次已登记且哈希、审计、发布均未读取该页时，才能跳过重复入队。任一消费者读取后再次写入需重新通知该消费者，新批次也要独立记录。`gdext/tests/economy_paged_state_test.cpp` 覆盖跨批次、跨域同列号和所有合法字段宽度。

## 贸易续跑记录与经济状态校验

- 贸易记录使用 CheckpointWriter::fields 按参数顺序一次扩展写入空间。每项仍按原有 field 的类型宽度写入小端字节，不能插入结构体填充、额外的行长度或对齐字节。非小端平台逐字段写入。独立对照和截断输入测试见 gdext/tests/runtime_checkpoint_wire_test.cpp。
- 建筑岗位存储可能存在空洞。经济状态校验沿用先列、再建筑、最后岗位的顺序，各段按建筑类型的雇员岗位数量和该建筑的 employee_fill_begin 访问。不可直接对整列底层存储求值。

## 业主收入报价的缓存依赖

- 普通生产建筑按冻结市场信号和本组业主、岗位状态报价。销售给商人的数量取决于库存、历史成交和收购规则，不需要遍历同一市场每个商人的资金与人口。若以后引入按商人实时购买力限额的规则，须同步修改报价缓存键。
- 商人服务站报价与缓存键共用 merchant_retail_basis。已结算的正零售额与配套人数优先，否则先取市场商人名册，名册为空时取本地名册。键中保留零售额、总人数和累加溢出次数。报价作用域内商品价格、库存与需求须固定。测试见 `economy_runtime_building_metrics_tests_merchant.inc`，开启 `PK_ECONOMY_MEMO_VERIFY=1` 可在命中时校验完整报价与饱和计数。
- 汇总 `PK_ECONOMY_COST_CSV` 时按天和阶段合并所有线程行。线程切换日期才刷新计数，退出时可能丢失尾日。采样应跑过比较窗口，再核对窗口内逐日工作量。

## 家庭消费后的建筑利润结算

市场结算和合并结束后，地块可共享只读库存与价格。每个任务只写分配给它的临时结果和地块溢出计数，不能在工作线程更新建筑列或变更记录。所有任务结束后，执行器按原地块、建筑组顺序写回。生活成本缓存限定在本次任务内，键包含地块、消费计划与族群。设置 `PK_ECONOMY_MEMO_VERIFY=1` 可逐组重算实物收入与利润率并按格核对溢出计数。回归见 `tests/economy/household_shared_margin_test.gd`。

## 国库建设候选报价

AI 评估同一地块的独立方案时，每次从相同的市场与国库合计库存出发。传入可写试算库存时仍须提供国库库存，保留国库替代材料规则。实际下单、连续预占和跨地块报价各自使用原有库存路径。只判断业主是否存在时，有职业签名即可通过人口回退条件，缺少签名仍须检查当地在业业主。设置 `PK_ECONOMY_MEMO_VERIFY=1` 对照逐项重算，检查业主资格、可行性、失败组、费用、材料及数量。

## 建筑就业行引用

在 `run_building_employment_cell` 内，地块对应的建筑组区间及各建筑列地址必须保持稳定。工资准备后只绑定一次只读行引用，原位写入在岗人数后，后续招聘仍读取当前值。人口移动可以重排人口槽位，不能在这段作用域内重排建筑或扩容建筑列。退出地块时清除引用，包括提前返回。

## 国家业务快照列校验

科研信号地格列表也按完整字节和长度复用。每项的高 32 位是信号编号，低 32 位是地格编号，任一半变化都要使旧值失效。复用上限沿用 CountryColumnMemo 的 64 KiB，超出直接按原算法校验。科研证据是另一种编码，不可按结构体内存字节代替五个字段的顺序编码。

科研证据按每块 256 行、每行五个 64 位字段构造比较键。只有字段和块长度相同才允许复用。每块以上一块输出为初值，不混入额外的块长或行数。每线程最多缓存 16 块，剩余部分和不足 1 KiB 的尾块按原字段顺序直接计算。测试见 `gdext/tests/country_research_column_hash_test.cpp`。

财政交割会多次改变校验初值。复用地块、领土或税务列的校验计算前须核对完整原始字节与长度，列长仍按原顺序单独混入。缓存只属于当前线程，不进入存档或发布帧。设置 `PK_RUNTIME_INPUT_HASH_VERIFY=1` 可逐次与原算法核对。

## 双边条约谈判

- 条约列表和交易桌都使用 MilitaryCore 的 `evaluate_trade_offer`。列表直接提议按单项条约估值，谈判和续签按整份清单估值。UI 只把已发布的 `renew`、`negotiable`、`lift_embargo` 和 `cash_to_balance` 排成按钮及可编辑草案。补款按原生货币单位发布，交给交易桌时转换为整金币。玩家确认前不得提交。
- 每缺 2 点签约意愿需 1 点交易价值，向上取整，再按好感与信誉倍率计算所需筹码。意愿低于 −60 或好感低于 −60 时 AI 拒绝交易。解除全部相关禁运的提议按解除后意愿估值，保留交战、毁约冷却和付款检查。只有互不侵犯与互惠通商能在到期前 90 日续签。
- 执行交易前从已保存的税收窗口读取上次年化收入，避免当天新增的税收改变上一日的现金折算率。没有可用历史时按当天收入计算。国库、条约资格和外交关系在执行时重新检查。交易付款全额确认后才签约。旧存档的待执行 79 号指令转成条约加现金，禁止新提交该指令。已在途的旧付款仍按原约定处理。

## 军团人员、训练和交割

- 军事界面的主视图保留目标、对比、异常与可执行命令。单场战争只显示一处战争名，未改调配时隐藏确认按钮。状态用项目图标与数值，进度用标尺，交战双方用双色对比条。敌情不全标下限与斜纹，未知时不画比例。说明和低频规则放在提示或详情。复用同一批控件，刷新后保留焦点与草稿。
- 战线页的当前修正按发布的作用方和符号显示，拥挤项表示预备兵力占比。胜率仅在完整情报且有预估时显示，不能从有效战力条反推。已结束会战只用当时发布的结果、推进和双方伤亡。验证见 military_ui_test.gd 的完整情报切换到部分情报、伤亡对比、方向键和军需比例断言。
- 军团编制里的集结地在地图点选，使用军事发布帧的完整 `rally_cells` 按地块索引高亮和拾取。选点期间军旗和战线让出点击。改选、取消只影响编制草稿，保存才提交 `rally_cell`，跟随首都传 -1。选点和保存前同步待显示的发布帧，指定聚落不可用时保留草稿并阻止提交。验证见 military_ui_test.gd。
- 一个有兵军团只有一个行动实体。全灭后保留番号、名称、集结地和编制，首批补员入团才重新生成实体。集结地依次选择指定聚落、首都和按编号找到的合法本国聚落。现役军团在当前位置补员。
- 兵营名额抵扣目标军团对应兵种的缺额。训练时平民照常就业，满进度才从训练地发起入伍请求。按优先级和军团编号共享可用居民，已发请求不得重复下单。按经济回执核销实际入伍数，剩余名额保留满进度。后续合账回执只改变经济侧人员账，不再增加现役人数。
- 临时被占时冻结训练和入伍，收复后继续。正式易主以已提交的地块归属为准，取消原国订单。地块仓储只保管物资。缩编或解散按集结地办理复员，确认前保留原有人员账。
- 停战等待领土回执。签约国在境外的军团直接回到最近的己方控制陆地，按六角格距离、格号排序。未找到合法落点则保留待遣返标记。完全吞并后撤销原军团、移交库存并向经济模块发出幸存人员复员请求。
- 人口视图使用已发布的 `serving_population`。地块只纳入与主权归属一致的军团，全国按所属国统计。兵营的 `present` 为使用中的训练名额。正式游戏存档要求 PKMI v17 与 CRP6，解码时拒绝无归属人员、断裂的入伍请求和旧版本。

## 战争指挥与军团调度

- 战局总览提交 `military.corps.assign_war`，参数为本方正在参与的 `war_id` 和严格递增的 `corps_ids`。批量最多 256 个，后台在受理和执行时校验整批，跨战争指派须先撤回。再次指派同一战争解除军团锁定。撤回、解散或停战解除归属。
- 后台在战线继承后、当日行军前按战争和参战方分配军团。优先补无人战线和劣势方向，防止重复开辟同一边境段。每周允许驻守的多余军团补防空线。无路时保留战争任务，按模拟日重新评估。战线消失后解除军团锁定，保留战争归属。
- `military.war.set_strategy` 的 0 至 3 对应全面防御、稳健推进（默认）、积极进攻、全力进攻。手动派往战线锁定军团，手动攻防锁定该战线的本方命令。重新选择战争策略恢复自动攻防，军团锁定独立保留。界面只显示已发布状态和提交反馈。
- PKMI v17 写入 CRP6 军团归属、双方策略和战线手动命令。验证见 `military_core_open_front_selftest.inc`、`military_war_dispatch_test.gd` 与 `military_ui_test.gd`。

## 军事 3.0：军团、战线与评估（2026-12-23）

- 地图部队标记重建时批量清空全部实例映射，缩小编制、切换远近景后不留旧槽。纸质旗标无需解析编队兵种。攻击和受击序号可以独立于位置变化，只有部队数、按行排列的部队句柄及两列序号都与上次相同，才可跳过逐行对比。前台保留独立副本，空序号列按零处理，迷雾可见性与动画播放继续逐帧更新。测试见 tests/military/military_formation_token_layer_test.gd。

- 军事权威只在 `pk::MilitaryCore` 后台执行；界面与投影只读已发布帧，显示用的敌情按观察国过滤：`enemy_known` 为完整/部分/未知，未知不显示数字也不当作 0。隐藏敌军变化时发布内容逐字节不变，评估不写状态哈希。
- 只保留军团编制，兵种配比随军团定额走；全国份额、旧模板、预留名额与旧后勤面板已删除。`corps.create/template/edit/remove` 与 `corps.assign_front` 不改条令；战时只允许战线级命令（`front.set_order` 0 固守 / 1 推进 / 2 强攻、增派/减少军团、`corps.open_front`），地块级移动/拆并在战时被拒绝并回传 `front_command_required`。
- 边境按可达性分段；`open_front_options` 只给空闲且能走到该段的军团，途中地块丢失或道路失效时命令被拒绝并说明原因。补给按需分配，不存在战线后勤优先级。
- 战斗宽度来自目录（时代 0～10：10～1800 人）。上阵顺序固定：步兵守线，机动兵少量并产生夺格后的突破口加成，炮兵不超过 30% 并加权破城；两面夹击只计一次。地方守备为地块人口的 0.8% × 最强线列兵种防御 × 筑城/民兵科技；居民抵抗不产生独立士兵。军团无路可退时按 40% 结算阵亡，幸存者复员。
- `assess_front` 是战前和战时唯一的评估函数：给出 `share_bp`、`verdict`（`strong` ≥ 0.67、`ahead` ≥ 0.55、`even` > 0.45、`behind` > 0.33，其余 `weak`）、因素与 `days_min/days_max`（含最前一支军团的抵达天数）。`invasion_odds_bp` 用同一函数在宣战前比较己方全军与**可见**敌军全军在最易突破边境格上的优势。
- AI 日程：各国错峰 30 日主决策、战时每 7 日、开战/失地/新战线次日紧急响应；和平与战时都只靠军团定额训练正规军；兵营选能一次容纳缺口的最小可用类型，放不下时选最大；收入不足以养 1 名士兵但国库够付 5 年两名守军军饷时保留守军；宣战门槛 42%，战局无望且半年无进展（180 日）时主动白和。所有阈值集中在 `military_core_ai.cpp` 顶部常量，改一组后用 `tools/ci/military_seed_sweep.py` 对比。
- 界面三页：战局 `military_situation_page.gd`（战线卡 `military_front_card.gd` + 详情 `military_front_details.gd`、开辟战线 `military_open_front_panel.gd`、邻国 `military_neighbors_panel.gd`）、军团 `military_corps_page.gd` + `military_corps_editor.gd`、军备 `military_readiness_page.gd`；公共零件在 `military_kit.gd` 系列，禁止用术语、空态套话和裸数字。页签由 `country_navigation.gd::place_military_tabs` 并入国家页眉。
- 战局默认进入战争总览，按已发布的观察国视角显示诉求、进度、双方兵力及分项。战线行可进入详细指挥页，未提交的调配按战线保存，战线消失时清除。地图点击己方活动战线打开左侧指挥栏。军团可拖到战线，或先选中军团、Shift 点选其他军团、右键战线，按同一发布帧逐支核对调动报价后一次提交部署命令。任一军团无有效报价时整组不发送。相关验证见 `military_ui_test.gd`、`military_front_card_map_test.gd` 和 `military_front_publication_test.gd`。
- 会战对照只用战线发布的 last_battle，事件日志只展示已发布的败方损失和计分标记，不混入当前兵力和修正。战后档案以观察国的 war_summaries 为准，诉求达成与条约交割分别展示。议和地图使用全部候选格，列表仅截断普通候选，额外列出超出上限的已选格和失效要求。失效项必须移除才可递交，报价等待期间不沿用此前估价。验证见 military_peace_window_test.gd、military_campaign_summary_test.gd、military_postwar_accounts_test.gd。
- 验证入口：原生自测 `gdext/tests/military_core_selftest_main.cpp`（3738 项）；`tests/military/military_ui_test.gd`（真实鼠标/键盘/触摸、1280/1600/1920/手机横屏、60 天不重建节点）；多种子统计 `tools/ci/military_seed_sweep.py`。

## 世界难度、共同市场与行政区

- 后台创建国家时，同步追加一个科研成本系数和各领域的科研效率，初值与国家快照的中性值 1.0 一致。已有国家的修正值保持不变。科研按国家槽位读取，不能等到下次刷新修正时再扩列。

新游戏以 `WorldDifficulty` 为唯一预设，普通为默认。五档需求依次为 1、1.5、3、6、6 倍，AI 依次为 easy、normal、hard、extreme、extreme。游戏中不切换档位。正式配置必须携带难度、需求与范围，独立经济夹具可指定模式。

- 简单至极难按主权每国一个市场，包括未划区、飞地和岛屿。有效首都是逻辑锚点，缺失时取最小成员格。地狱按国家和行政区分组，治所为锚点，区外逐格独立。无主地块逐格独立。临时控制不改变主权。手动转为无主不能注销仅剩最后一格的国家。Host 依据已提交人口判定的无人地块回收使用独立来源，保留先回收再接受同日认领的顺序。
- Country 的已提交快照给出主权、区划、治所及税制。Economy 分别派生行政区和市场成员索引。全国模式单独改区只更新行政索引和道路，不拆合库存。主权或区域市场成员变化才做守恒重分配。贸易按真实订单统计，共享不产生运输收入。实际边境、海岸接入点与逻辑锚点分离。
- 经济冻结使用当日主权成员索引编译区划税制和全国税率。当天安置人口、开拓落地和营造可能发生在冻结之后，不能用上次结算的活跃地块筛掉这些地点。已有领土上的无人地块不因此发生纳税。
- 家族选择提交时由 Host 在命令入队的控制锁内记录日历是否暂停。手动暂停和零倍速下受理的合法答复可以放行到生效日。运行中受理的答复遵从原日历，随后存档的临时暂停不提供额外日期。该标志只用于未处理的边界请求。进入已冻结存档后由 PKEC 的已选命令和 PKSR 的既有放行状态负责继续运行。
- PKEC 第 35 段的候选身份在全部待选卡片和现存家族中唯一。待提交选择必须引用开放候选、匹配代次和合法卡号，同一候选只能有一条选择。请求入队时和实际生效时分别核验。分家来源分支消失时释放预占并清理待选，读档在成员索引重建后复核分支。立族提示优先使用已发布的区名，缺少名称时保留区号。
- 建筑产出缓存的两条复用路径都要核对实际国家产出系数 country_factor_q16。AI 控制状态会改变该系数，即使修正桶版本未变。直接推进和冷恢复须使用同一倍率。
- 开拓进度、按钮和队伍列表须区分“名单未发布”与“已发布且无人出发”。读档后等待完整名单，不能用第一份空缓存关闭进度页或切换操作。
- 设区与迁治预览将变更格、目标区和完整管辖格列表一起交给经济后台。管辖人口取变更后的全部成员格，转移人口仅取改变归属的格子。两项读同一份已提交结果，不能用单格异步摘要补算零值。
- 区划预览中的市场数只统计涉及的来源和去向。地狱模式的散地逐格计数，原区未移动成员仍计入原市场。一个来源分往多个去向算一次拆分，多个来源并入一个去向算一次合并。全国模式的四项调整计数均为零。预览未就绪不能确认，提交时受影响地块、家族或报价变化须展示更新。仅刷新帧号不要求重复确认。
- 投资审查按市场和商品读取营业、供给、提款、在途、闲置和在建产能，同轮已确认新增产能抵扣同一市场的剩余需求。零售建筑即使不生产商品也须按营业收入进入审查。
- 市场拓扑重建会清空增量审计的变更记录。没有有效的审计代次时，下一次期初以实际持仓重算，避免丢失重建前已到账的现金。禁止沿用重建前的期末合计再叠加新的增量。
- 非国库商品的跨日核对涵盖市场、在途贸易和开拓载货。上次期末合计扣除国库，加上 post_audit_stock_delta 和本次期初前的国库交付，扣除同期市场转入国库的商品及落地建材，应等于本次期初合计扣除国库。交接只按实际成功数量记录。落地建材同时覆盖携带的建筑材料与落地追加采购。期初交接列只用于对账，不作为继续态、库存或贸易量。
- 审核、统计和详细账本使用同一发布日、同一版本的期初、期末及命令变动。结算后已成交的商品变动单列 post_audit_stock_delta，次日期初核对，禁止重复扣减或把采购点当成独立库存。
- 市场库存、价格及预留按市场和商品读取一次。全国市场中有活跃商人的聚落可交接，多个地点引用同一来源库存与可售额度。地狱沿用原采购地点。地方产出、居民实耗、生产投入与净供给属于结算周期展示值，不能反推库存。生存粮食缓冲按有人口的实际需求权重分配，余量按稳定格序处理。已确认投资和在建、闲置产能抵扣市场缺口。
- 行政区按本区正成员家族身份去重，跨区分别计算，资产、在途队伍不占名额。剩余名额为 max(0, 4 − 实有 − 预占)。未划区、满额或超额禁止创建新身份，包括独立分家。已有分支迁入、开拓不受此限。区级效果依据实际治所和成员格，要求分支数的效果仍按分支计数。
- 已展示及已选择的有效候选预占名额，等待效果池的候选不预占、不阻塞。按创建日、编号、格号稳定保留候选。失效选择返回过期回执，未完成的里程碑留待下次正常审查，每次每格最多推进一个。UI 仅读取已发布数量、受限原因、预览和待答信息。
- 科技揭示只认贸易信号的 16 个节点在全国模式增加持续生产路径，原有核心前置和实际贸易路径保留。三个门槛按时代分别为 100 × 180 日、1,000 × 360 日、10,000 × 720 日。计量来自建筑实际产出按结算周期折算的日值，不生成贸易量。地狱模式不积累全国生产信号。
- 全档 PKSV 3、经济 PKEC 76、ECP2 schema 75。拒绝旧完整存档，不自动覆盖旧档。恢复时核验配置及市场映射，重建行政区家族索引并验证预占，不持久化可派生的成员索引。水文跨日状态包括 discharge30 与 canal_water，CLM2 ABI 11。
- PKEC 的地块记录保存前次结算的人均生活成本及财富篮子价格指数，二者在下次重算前参与需求预估，纳入经济摘要。第 38 段按连续地块区间和非零商品记录保存最近发布的地方产耗及统计天数，恢复后的首帧可直接显示。该段仅用于显示，不得二次计入库存与贸易。
- PKEC 第 39 段与 ECP2 贸易域共享跨日计划，保留扫描位置、报价候选、实际交易端点、正在搜索的路径、活跃商品及其等待时间。载入后重绑地图，相同地理内容才允许继续搜索。跨市场订单的货物与托管金额仍由订单记录持有。跨日搜索可早于当日需求刷新，必须恢复上一期按格冻结的开拓、时代、采购和研究需求，再按市场汇总。路径缓存记录原槽位。独立恢复后尚未绑定水陆数据时拒绝需要该数据的主权命令。
- Country 冷启动时从本局地图传入水陆掩码。独立恢复工具可补交行政地理的地貌列。未获得水陆数据时，后台拒绝需要陆地的命令。热恢复只在执行器停止时整体替换，失败须恢复原提交日、状态摘要、库存、地方流量和可继续运行的交易状态。
- PKEF 15 校验整段内容。一次推进跨越多个时代时，按通知顺序冻结后续奖励选择，前项确认并收到回执后才发布下一项。已展示及等待的选择均参与恢复与摘要。

## 聚落与行政区道路

道路只影响显示。建筑情报用 `observed_era_index` 表示已知时代，缺失时代按 0 处理。
建筑可视快照的 `market_anchor_cells` 列沿用原名，内容为本区治所，未划区取本格。归属变化时没有建筑的格也要刷新。
仅沿已观测且同属一个中心的可通行陆地接入治所。起点和中心至少一方时代大于 0。
区内道路优先复用已有道路与桥梁，不创建贸易订单。相邻聚落道路与可见陆路贸易仍可跨区。
读档后从可见快照重建道路，不把道路写进模拟存档。

道路、城门、临街地块和陆路载具使用同一条最终折线。城镇先校验中心可建性，再沿路段切线排临街地块，并给实际弯道和桥头留出空间。相同地形下按区块比较有向道路链、等级和时代，复用已上传的网格。渲染视野取道路像素所在六边格，避免跨行和环绕边插值得到无关格号。桥面、建筑、植被重新上传时通知画布刷新裁剪范围。

路段增删和宽度变化由 `changed_road_cells` 标记两端，植被层扩展一圈并走原有分帧队列。明确指定的显示刷新用负代数，避免被生态演替的较新代数跳过。仅改变时代外观时可复用中心线。地形散布参数、河弯纹理通道见[地图生成与渲染数据交接](../cpp-dots-runtime/computation-pipelines.md)。

## 氏族纪事与新手引导

普通战役在 `apply_pending_view` 后挂载 `ClanGuideBook`。`clan_lessons.gd` 定义立族提示、14 节主线和三条面板见闻。`PlayerController.clan_guide` 记录阅读与操作进度。立族候选来自正式待答视图，优先显示，继续使用家族标记和原有候选弹窗。`clan_guide_routes.gd` 仅定位正式面板。阅读需到达对应页面，营造、全国默认调税、派遣和落户以玩家的正式回执推进。税收按请求编号关联后台回执，回访时展示已发布税制的变化。提前完成的操作可以抵扣后续实践。跳过派遣时略去尚无队伍或新地可看的步骤。

`player_view.clan_guide` v1 存储本局引导模式、收起状态、已读和跳过的章节、定位目标、税率对照和待确认请求。旧档默认收起。教程目录按已开放的面板显示见闻，跳过、回顾和自由经营都沿用正式面板权限。任务册留出纸框透明区和内边距，正文按可用宽度换行，超长内容纵向滚动。

派遣以 `expedition_handle` 跟踪，筹备和出发共用同一条记录。筹备取消、目标丢失、返程、迁入已有领土时移除对应队伍。仍有队伍在途时继续等待，最后一支退出后恢复派遣引导。首次成功落户记下目标地块并结束跟踪。

检查 `tests/game/clan_guide_test.gd`、`tests/game/clan_guide_journey_test.gd` 与 `tests/game/game_save_roundtrip_test.gd`。给旅程测试设置绝对路径 `PK_SAVE_DIR`，使用以 `journey-guide-` 开头的专用空目录可执行途中存读档。图形回归可设置 `PK_FAMILY_CAPTURE_DIR` 保存各章截图。

## 国家面板按进程开放

- 国家提交时必须立即检查选中格的已绘制视野、归属和可用页签。全量和稀疏领土差分都要保留转出、转入双方的槽位，以覆盖同国其他地块变化导致的行政区卡更新。缺少旧归属或选中格越界时保守重建，已随视野或操作上下文重建时避免重复执行。无关国家的变化仍要通知外交、边界等全局订阅者。
- 国家名与科研提示从当前开局报告读取有效的起始格，再查询已发布的归属。避免逐日深复制开局报告，也不跨会话缓存起始格或所属国家。专项见 `ui/inspector_territory_refresh_test.gd` 和 `ui/country_hud_context_test.gd`。

`scripts/game/country_panel_access.gd` 由 PlayerController 持有，记录本局已经开放的界面。玩家本人成功落户无主地的 `CLAIMED` 回执开放政务。筹备、出发、迁入已有领土和返程均不计。已提交科技 `tech.military.war_bands` 开放国家军事、地块军事页及相关入口。后台视野结算发现已探索格由其他国家持有时发布 `discovered_foreign_country`，同一玩家后续视野帧保留该信息，关闭迷雾显示不会伪造探索。

三个入口独立开放。`player_view.country_panel_access` v1 保存本局界面历史，读档静默恢复。缺少该字段的旧档仅在领土数大于一时推定曾开拓，其他两项依据已完成科技和已探索外领恢复。玩家主动打开 `ideology` 按政务检查，后台要求答复的理念候选可以临时进入理念页，结束后收起仍锁定的政务面板。教学和提示开关不授予权限。

检查 `tests/ui/country_panel_access_test.gd`、`tests/ui/vision_solver_test.gd`、`tests/runtime/vision_fog_command_runtime_test.gd` 和 `tests/runtime/military_early_start_test.gd`。

## 玩家操作反馈

地块检查器首次构建、换日补丁与切换到地理页均通过 cell_inspector_live_projection.gd 组装地理分区。物种和自然资源共用本次组装的观察者科技与建筑可用性，下一次组装重新读取。按已绘制帧确定可见性，已探索但当前不可见的地块不得请求当前资源储量。测试见 tests/ui/inspector_geography_semantics_test.gd。

普通地理页定期刷新时，在已绘制地图上只构建一次补丁，当帧更新页头、GDP 和操作项，下一次 process_frame 仅应用已构建的地理分类。不能再构建一次，资源日变化会在采样时更新前值。切换地块、地图、页签、视野或刷新代次后丢弃旧回调。强制刷新、打开详情、军事工作区和其他页签沿用同步路径。回归见 tests/ui/inspector_geography_frame_test.gd。

界面按命令结果和已发布的业务状态更新按钮、数字及列表。常规操作成功时收起旧错误，避免用提示条重复报告提交、排队或结算过程。保留二次确认、下一步操作、实际行程状态、失败原因和会影响决策的生效时间。状态判断使用结果码或状态字段，避免匹配显示文字。回归同时检查成功时提示行收起、失败时有具体原因以及连续操作可用。

## 地方议会与时代门槛

地方议会在晋升王国时代时解锁。政体目录的 `required_era_id` 供界面显示，`required_technology_id` 对应晋升授予的 `tech.kingdom_administration`，用于后台校验。晋升人口与建筑要求由 `EraAdvancementCatalog` 的全国基数和每格增量共同决定，后台与界面共用该目录。
每节写该功能的数据归属、不能破坏的约束和必跑的验证入口。新增专项约束写在这里，不写进通用开发指南。

## 建筑连续操作

民用和可叠加的官营建筑首次点击拆除进入确认，随后每次点击拆一栋并续期。同一目标的每日刷新须保留确认，地块、业主或拆除档位改变、移开指针、超时及失败时取消。官营建筑的建造目标与已建成的拆除目标分别取值。可叠加建筑可在施工期间继续使用空位，施工位满和建材不足只限制建造。验证入口含 `military_cell_ledger_test.gd`、`military_facility_ledger_test.gd` 和 `player_command_authority_test.gd`。

## 民用建筑的保留与拆除

建筑详情和营造目录收到对应建筑的入队回执即恢复建造按钮。结算结果由后台逐条返回，同帧回执合并刷新当前页、详情与打开的报价目录。连续点击及不同建筑回执隔离由 `inspector_live_patch_test.gd`、`building_workspace_test.gd` 覆盖。

王国时代的「民间资本特许」同时解锁国家投资槽的「不干预」和民间投资槽的「自由市场」。科技只解锁选项。切换到「不干预」前先实行「自由市场」，恢复「禁止投资」前先恢复「资助建造」。两项限制由同一个双向法律互斥关系执行。旧的「财政不干预」科技保留原编号和独立贸易修正。

Country 按生效法律提供国库营造能力与民间投资禁令，Economy 按本期冻结的地块归属使用。禁止民间投资时过滤常规投资、失业补建和跨期积压的评估，跳过新项目的预期营业补贴预留。已开工项目继续完工。

允许民间投资且国库退出民用建设时，投资意愿乘 1.3（最高 100%），每两个常规周期增设一次与市场结算对齐的评估，启动资本目标乘 0.85（不低于实际建材款），允许回本期限乘 1.2，单次清算比例上限乘 1.25（仍受确认过剩量限制）。建造成本与贸易容量由法律修正分别乘 0.9 和 1.15。混合经济保留常规投资参数。民用建筑清算豁免取决于民间投资禁令，军事建筑不参与自动清算。

PKCN v21 校验法律互斥。旧版 v19、v20 中冲突的「不干预＋禁止投资」在校验历史数据后恢复「资助建造」，不授予新科技。法律及科技目录、经济、修正和意识形态只接受明确识别的历史目录迁移。军事等其他模块仍独立校验版本。回归见 classical_liberalism_free_migration_test.gd、runtime_country_pod_test.gd 和 ideology_target_selector_test.gd。

建筑详情从已发布的地块营造权限、建筑类型和业主签名生成拆除入口。在建项目和官营建筑不走此入口。玩家确认后由 `construction.demolish` 送入经济命令 35，策略 3 的 `i64_0` 为业主签名加一，固定拆除一栋。结算重新校验领土、政体、类型、签名和数量，按比例核销商人债务并收回超额岗位。策略 1、2 仍按原有官营拆除数量解释。验证入口为 `building_runtime_test.gd -- --owner-vacancy-only`、`player_command_authority_test.gd` 和 `inspector_live_patch_test.gd`。

## 近景氛围

- 只在桌面和 Web-PC 最高档开启。建筑上传时从已有 16 浮点实例数据分层抽样，不回读 GPU；烟和货物沿用所属建筑的真实 odd-r 位置，不能用内部编号直接索引 `cell_table`。每块最多看 96 个建筑和 64 个地面实例；渔场码头船只还须同时检查源格和邻接水格，区块边界要保留单点和跨经线情形。水面活动从发布表读取水深和冰，所有实例按精确可见位裁剪，无表不画。只读表现，不写每日状态、存档、航线或资源。
- 屋顶只负责烟源，不在屋旁随机摆货。地面点取自 `encode_ground` 的街道、广场、院落、林场、菜园与码头；每块最多 16 个装饰点。`w` 整数部分为种类，小数为沿街方向的圈数；每格两个方向各最多一名行人，火塘、泥地和池塘留空。`PK_LIVING_CITY_QA=1` 给测试场景注入仅供表现的密集聚落快照，隐藏国界线，输出到 `res://tmp/living_city_qa/`，不表示模拟发展结果。
- 贴图遵守 `assets/vfx/trade/README.md` 的垂直正交俯视、向东、无侧墙和烘焙投影约定。`python tools/art/build_living_atlas.py` 从现有载具、烟尘生成图集。不要给地形或水面全屏路径加氛围计算。当前相机信号可能早于 SubViewport 同步，近景门槛使用视口宽与本帧世界可见宽的比值。
- 运行 `tests/rendering/{building_ambient_anchors,fish_school_motion,living_world}_test.gd`；后者需在 Forward+ 和 GL Compatibility 另跑有画面版本检查 GPU 像素。`living_world_map_qa.gd` 用固定种子新游戏测地图视口 A/B 及降档回收，图存 `res://tmp/living_qa/`。GL 桌面结果不能当作浏览器数据。
- 平移或建筑块更新时，鸟群间距只能依赖视野尺寸和平台预算，不跟随已上传的烟源数或两侧残格变化。完整 Web 导出用 `tools/serve_web.py` 启动后，安装 Playwright、设置 `PK_EDGE_PATH`，执行 `node tools/web/check_living_world.js http://127.0.0.1:8060/ProjectKeynes.html Build/living_web_qa/verified high`，再测 `medium`。脚本识别 Godot 4.6 生成的顶点程序，统计实际实例绘制而非预热编译次数；开局探索范围会锁住缩放，故远景测量使用 `fog=off`，另跑带雾像素测试。
- 浏览器测试若能取得 `EXT_disjoint_timer_query_webgl2` 则异步采样，按提交编号归属近、远景；无可用扩展、读数为零、样本不足或发生时钟中断时不报告 GPU 耗时。暂停只停止动画时间，迷雾、风向、共享光照就绪状态和后备光色仍须同步；未变值不重复提交。

## 海岸平移性能复测

改地图绘制后，用 [海岸平移标准场景](../../tools/perf/coast_pan/README.md) 优先在同一台电脑、同画质下复测。真机采样按具体问题安排。场景版本固定地图、逐帧路线与水面开关顺序；改变协议时保留旧基准的版本标识。

## 脚本原生访问边界

`world_ext_binding_modules.json` 的 `script_dirs` 为 15 个绑定模块登记允许直接访问的目录或单个文件，路径相对 `Project/project-keynes`。正式脚本访问其他模块须经该模块的 facade；现有越界只是待迁移记录，不是永久许可。

`check_script_native_access.py` import 同目录 `world_ext_bindings.py` 的清单解析，扫描项目内全部 `.gd`，排除路径分段为 `tests`、`addons`、`.godot` 的目录；`tmp`、`tools` 内的 `.gd` 也按此范围检查。先跳过注释，区分代码和字符串；每处 `.绑定名(` 或内容恰好为绑定名的字符串算一个候选，不把字符串中的代码当调用。

候选只在 a 或 b 成立时计入。a：接收者是本文件直接由 `ClassDB.instantiate("DCWorldExt")` 赋值的变量、类型标注为 `DCWorldExt` 的变量或参数，或变量名匹配 `(?:^|_)(?:data_core_)?world_ext$|^_?ext$|^ext_obj$|^world$|^dc$`。直接调用、`has_method/call/callv/call_deferred` 的首个字符串参数，以及 `Callable(receiver, "绑定名")` 可识别接收者；点链取末端变量名。b：所有正式脚本中均无同名 `func name(` 定义。其他绑定名字符串仍按 b 判断，每个出现位置只计一次。a、b 都不成立时排除，`--audit` 输出两条规则各自的数量、交集和计入/排除各 10 条样例。

普通文件按完整目录边界匹配，不能用目录名前缀绕过。`*_facade.gd` 只继承最深的登记目录所属模块（例如 bakers 不继承 rendering 的 visual 权限）；若最深目录由多个模块共享，按 `<module>_` 文件名前缀选定所属模块，无法选定时不允许直接访问任何模块。

`script_native_access_baseline.json` 是 `{仓库相对文件: {模块: 越界次数}}`。新增文件/模块组合或超过该组合原次数均失败；减少时普通检查通过并提示收紧。`--write-baseline` 只用于首次生成或收紧，已有基线时也拒绝增加；不要通过删基线重新生成来接受新增越界。`--report` 给出 15 模块各自的越界文件数、次数和前五文件，已接入本地回归和 PR 的 `architecture-guards`。验证入口为该护栏、`test_architecture_guards.py`、`world_ext_bindings.py` 和 `check_world_ext_bindings.py`。

这是按词法和局部变量线索检查，不追踪跨文件返回类型、变量别名、运行时拼接或从变量传入的方法名，也不按作用域区分同名变量；同名脚本函数新增或删除会影响 b 的判定。计数不等于精确的运行时调用图，迁移前用 `--audit` 与实际代码复核。

## 原生扩展握手

`Project/project-keynes/data/native_binding_manifest.json` 是提交到仓库的 `DCWorldExt` 方法清单。绑定新增或删除后，在仓库根目录运行 `python3 tools/ci/world_ext_bindings.py --write-manifest` 重新生成；`check_world_ext_bindings.py` 会检查清单与静态绑定解析结果完全一致。启动会话时由 `NativeWorld.create()` 一次性把清单与 Godot 的 `ClassDB` 方法列表比较；类不存在时仍沿用没有扩展的回退行为，类已注册但握手失败时会明确报错并阻止进入会话。

Windows 编辑器锁住 DLL 时，可以用新文件名构建并切换加载映射，但切换前仍要先更新并提交这份清单，避免脚本与新 DLL 的接口版本不一致。

## 山地起伏调参与验收

生成高程归 `gdext/src/world_ext_generate_base.cpp`；山脊增量必须读冻结基底，
先用统一高度预算再收尾尖峰，不恢复按格逐点压缩或读已写邻格。
预算诊断通过 base/full 结果包的 `ridge_*` 字段检查；正常软收尾应不超过
陆地约 1%，高海平面也须保留正的山脊预算。初始 elevation 改动必须重新生成地图。

视觉地形参数归 `terrain_index_baker.gd::DEM_DEFAULTS` 与 `world_ext_bake.cpp`
对应 native 默认值；`project_keynes/rendering/dem/*` 可覆盖。
主脊振幅、波长、尖化指数分别使用 `ridge_amp_per_relief`、
`ridge_wavelength_hex`、`ridge_crest_exp`；谷深和谷壁使用
`valley_depth_per_relief`、`valley_wall_per_relief`，谷壁系数越大则同深度谷壁越窄陡。
`mountain_relief_floor`/`peak_relief_floor` 只对相应地貌提供最小起伏。
standalone、fused geometry、visual tile 都传 `cell_landform`，不得只修分块路径。
镜像项目的脚本和 Windows DLL 加载路径同时维护。

验证运行 `tests/world/mountain_relief_bake_test.gd`、
`tests/world/terrain_index_edge_bake_test.gd`、
`tests/runtime/native_generation_equivalence_test.gd`，
并检查 `tests/ui/visual_tile_native_bake_test.gd`。
验收需重启 Godot 后新生成地图，检查中远景主脊、近景谷壁、高原内部与海岸。
DLL 可通过 `DOTS_EXT_OUTPUT_BASENAME` 使用新文件名构建，避开现有编辑器锁定，
构建完成后再切换 `.gdextension` 的 debug/release 映射；不要结束用户编辑器进程。

粗法线的空间柔化由 `hillshade_coarse_softness` 控制：0 保持单点采样，1 使用最大
0.6 hex 间隔的中心加权 4 邻点柔化。它只改变过渡宽度，明暗幅度仍由
`hillshade_coarse_strength` 控制。桌面中/高、Web 高档与移动高档启用；其余低/中档
在编译期保持单点路径，避免为低预算增加额外采样。高档实时侵蚀细节由
`terrain_erosion_rt_softness` 独立柔化：采样时选择更高的预过滤 mip，再在基础法线与
增强法线之间连续混合，1 时仍保留约 30% 沟壑核心。每个坡向轴仍只做一次
`textureGrad`，不增加实时层纹理 tap。实时层**不得**进入坡向贴图、
坡度 tint 或 landform 分类，否则细微法线变化会触发大块材质硬切换；这些分类统一
读取 `terrain_baked_normal()` 的 `material_normal` 输出。若柔化后觉得起伏变弱，
优先提高 `terrain_erosion_rt_strength`（可到 2.0），不要关闭实时层。

### 烘焙期侵蚀 knobs（2026-11-18，19 项 + 1 诊断项）

默认值的**唯一来源**是 `terrain_index_baker.gd::DEM_DEFAULTS`（经 `dem_landform_knobs()` 并入融合几何 pass 的
knobs），可用 `project_keynes/rendering/dem/<去 dem_ 前缀>` 逐项覆盖。C++ 侧另有一套缺省值，
两边原值一致；**改默认只改 GDScript 表**。

| knob | 默认 | 单位 | 作用 |
|---|---|---|---|
| `dem_erosion_mode` | `"spl"` | — | `carve`/`spl`/`spl+carve`/`droplet`；C++ 缺省恒 `carve` |
| `dem_erosion_max_dim` | 1024 | px（长边） | 侵蚀计算栅格上限；基线长边超过它时按整数因子盒式下采样 |
| `dem_spl_iters` | 6 | 轮 | 把总侵蚀时间切成几步；只影响离散误差，不改宏观强度 |
| `dem_spl_k` | 0.50 | 无量纲（总侵蚀时间） | 下切总量；以 `spl_p99_drop ∈ [0.01, 0.08]` 标定 |
| `dem_spl_m` | 0.45 | — | 汇水面积指数（地貌学区间 0.4–0.6） |
| `dem_spl_min_area_hex` | 0.03 | hex² | 汇水面积低于它不下切（坡面交给限坡） |
| `dem_slope_limit_per_relief` | 5.0 | 高度/hex（× 局地起伏） | 坡限系数；默认与 carve 谷壁 `dem_valley_wall_per_relief` 相同 |
| `dem_slope_limit_relief_floor` | 0.04 | 高度 | 起伏下限，避免平原区坡限趋 0 |
| `dem_slope_limit_cap_per_relief` | 1.4 | 高度（× 局地起伏） | 单像素最大削减（= carve `dem_valley_depth_per_relief`） |
| `dem_crest_round` | 0.0 | 强度 | 凸脊磨圆；只取负值 Laplacian，不填谷 |
| `dem_dep_enabled` | `false` | — | P3a 输运受限沉积开关（默认关，等 A/B 裁决） |
| `dem_dep_kc` | 0.02 | — | 搬运能力系数（与 SPL 同面积指数） |
| `dem_dep_rate` | 0.5 | 比例/像素 | 超载部分每像素填回比例 |
| `dem_dep_min_area_hex` | 0.5 | hex² | 只在成形河道上沉积 |
| `dem_floor_widen` | `false` | — | P3b 谷底展宽开关（默认关） |
| `dem_floor_width_hex` | 0.04 | hex | 展宽半宽系数：半宽 = 它 · `A_hex^0.5` |
| `dem_floor_slope` | 0.002 | 高度/hex | 谷底横坡 |
| `dem_floor_min_area_hex` | 2.0 | hex² | 展宽起点汇水面积 |
| `dem_spl_carve_scale` | 0.40 | 比例 | 仅 `spl+carve`：叠加的浅刻谷按此比例缩放谷深 |
| `dem_erosion_pit_audit` | `false` | — | 诊断：让合并管线额外算 `pits_out`；不改地形，但会多一次填洼（约 60 ms） |

三条硬约束（动这些值之前先读）：

1. **长度 / 面积参数一律以 hex 为单位**（不是像素、不是归一化高度）：像素量由 C++ 乘 `hex_px` 换算，
   分辨率 / 平台（desktop 1024、Web 512–2048）变化时不改 knob。
2. **迭代次数（`dem_spl_iters`）只按分辨率分档，禁止按耗时自适应或提前退出**：同一 seed 必须逐位复现，
   机器负载只能改变耗时，不能改变地形结果。
3. **C++ 缺省永远是 `carve`**（逐位回退基线）；`spl` 只能由 GDScript `DEM_DEFAULTS` 显式开启，不改 C++。
   旧 `dem_valley_*` 在所有模式下语义不变；`dem_valley_river_outlet_flow` 在所有模式下都决定河心出口。

**回退方法**：把 `dem_erosion_mode` 改为 `"carve"`——改一行、**无需重编**（C++ 缺省本就是 `carve`）；
也可临时用 ProjectSettings 覆盖 `project_keynes/rendering/dem/erosion_mode = "carve"`。
`carve` 输出由 FNV-1a 32-bit hash 门禁守逐位一致（三组基线用例见
[terrain-erosion-spl-plan.md §6 P0](../plans/terrain-erosion-spl-plan.md)）。

侵蚀相关验收：`tests/world/erosion_spl_bake_test.gd` 的 A1–A11（不变量 / 确定性 / 分辨率无关 / 回退 / 沉积）、
A12（叠加验证：真实地图河心落谷率，当前实测 0.83 未达 0.95 门禁，属已知 FAIL），
加六个既有回归（`mountain_relief_bake_test`、`terrain_index_edge_bake_test`、`terrain_detail_continuity_test`、
`bake_encoder_cpp_parity_test`、`native_generation_equivalence_test`、`visual_tile_native_bake_test`）；
性能看「同图同次运行的 carve vs spl 成对对照」，不要只看单模式绝对值
（desktop `spl` 约 233–265 ms，同机多次运行波动约 ±15%；**全部是 `template_debug`，release 未测**）。

### 结构指标阈值与地图指纹基线（2026-11-18）

地形两计划跟进时，结构指标（M1 / M2b / M5）的三个阈值先后作废、而世界漂移当时没有任何门禁。由此固化两条规矩：

1. **结构指标必须先量基线再定阈值。** 判据要同时满足三件事：**同一版本内可对照**、**口径可测**、**方向已知**。
   反例都在本轮发生：`M1` 的门禁「Spearman ≤ −0.3」基于「基线预计 ≈ 0」的假设，实测基线是 −0.2863 / −0.3485；
   `M2b` 的「≤ 旧基线 ×2」拿旧实现的数字比新实现，而两版 `ridge_add` 根本不是一个场（幅值差 3–5 倍、
   高脊格集合 Jaccard 只有 0.31–0.43）；`M5` 的「`land_h > 0.6` 且局地起伏小」在本工程永远不成立
   （`sea_level = 0.64` 且 `E ≤ 1` ⇒ `land_h ≤ 0.36`），而换成 `M5_p90` 后又把「扩散磨小起伏」误判成「变平」。
   所以：**先在同一版本上把指标的分布跑出来、确认口径可测，再定阈值**；跨版本只能做同版本内对照
   （vs 零假设、vs 关 knob）或换 DLL 法并同时报告判据集合一致度，否则数字不可引用。
   结构指标新增/改口径时，判据先进测试的 `GATES` 表（`ridge_drainage_metrics_test.gd`，逐项 `hard` / `record`），
   不要用一个全局严格开关；未定口径的指标先记 `record`，定了再转 `hard`。
2. **改世界的 PR 必须重写指纹基线。** 世界指纹测试由 `tests/world/world_fingerprint.gd`（共用实现）+
   `tests/world/world_fingerprint_test.gd`（用例）+ `tests/world/baselines/world_fingerprint.json`（基线）组成，
   已挂在 `golden_day_hash_test` / `golden_external_advancers_test` / `native_generation_equivalence_test` 开头
   （世界不一致时直接报「世界指纹漂移」，而不是继续跑出一组无法比对的经济 hash）。
   有意改动生成结果（高程、地形、地貌、河流、`hydro_parent`）的 PR 必须在**同一提交**里用 `FINGERPRINT_WRITE=1`
   重写基线，并在提交说明附**分布差异摘要**（`land_h` p10/p50/p90/p99、terrain / landform 直方图、
   `river_count` / `lake_count` / `highland_river_count` / `peak_count` / `plateau_count` 的新旧值），
   否则下一个 PR 会看到一团无法归因的 drift。hash 严格、分布统计 5% 容差；精确 hash 只在**同平台同编译配置**下比，
   其他配置用 `FINGERPRINT_HASH=0` 只比统计。**覆盖边界（2026-11-18 S7 T2 已补）**：指纹现在盖 **cell 级 5 条数组
   + bake 的 `height_buffer`**（`SCHEMA_VERSION` 1→2，新增 `hashes.bake_height`（FNV-1a-64）、
   `stats.bake_h_p50/p90/p99`（陆地像素）与 `meta.bake`；分辨率由**常量** `BAKE_HM_MAX_DIM=1024` + bounds 长宽比推出，
   不依赖 `OS.has_feature()`，60×40 → **1024×606 = 620,544 px**、`wrap_period_x = 2286.307`；只对 **1 个种子**
   `BAKE_SEEDS=[20260718]` 烘）。验收实测：`dem_slope_limit_per_relief` 5.0→5.1 ⇒
   `hash DRIFT bake_height: baseline=14ff4f58e6917976 actual=0270977fe8927095`、exit 1，**其余 5 行 PASS 不受影响**，
   恢复后 hash 一致；指纹测试实测 **693–782 ms**（≤ 1.5 s 预算）。⇒ **改烘焙期侵蚀 / 限坡参数现在也会被这把锁抓到**。

诊断输出按需要临时导出即可，但一律用 **raw profile 键**（`ridge_debug_dump` → `ridge_add_arr`、
`dem_erosion_area_dump` → `area_hex_buffer`、`debug_dump_ridge_e0` → `e0_arr` / `ridge_e0_arr`、
`spl_steepest_receiver` 作消融键），**不要加进 `DEM_DEFAULTS` / `ClimateProfile` export**：
纯诊断、不改任何输出数组，避免把测试开关放进玩家可见的 profile。**默认零行为变化要用指纹证明**，见下一条。

### 同参照场比较与诊断开关（2026-11-18）

地形 S7 复核（同口径新旧对比 + 收益消融）又固化两条规矩，改判据 / 加诊断前先读：

1. **新旧比较必须使用同一参照场。** 同一指标名在两次实现里可能落在**不同的格子集合**上，直接算「旧值 vs 新值」
   等于中途换了一把尺子。反例就发生在本工程：脊抬升两版的 `ridge_add` 一个在 SPL 之后用最终 `E` 算、
   一个在 SPL 之前用 `E0` 算，幅值差 **3–5 倍**、场相关仅 **0.40–0.52**、高脊格集合的 **Jaccard 只有 0.31–0.43**
   ⇒ 由它导出的 M1 / M2b「旧基线 vs 新值」全部不可引用（结论一度被误读成「M2b 变差 5 → 41」，
   同口径实测是 **0.6667 → 0.6667 不变**）。做法：**两版共用同一个参照场**——S7 用「以 E0 为输入的 `ridge_add`」
   造判据集合，两版只在自己的最终 `E` / `hydro_parent` 上算指标；并**用 Jaccard 量化判据集合一致度**。
   集合换了就声明不可比、只做同版本内对照（vs 零假设、vs 关 knob），或换 DLL 法并同时报 Jaccard。
2. **诊断字段必须 opt-in、默认零行为变化，并以指纹证明。** 只加输出、只加开关也必须证明「默认路径逐位不变」，
   否则「诊断」会变成第二个变量源。S7 的两个做法可直接照抄：
   - `debug_dump_ridge_e0`（raw profile 键，默认 `false`）导出 `e0_arr` / `ridge_e0_arr`，开启时 elevation hash
     与默认**完全一致**（`51a893b7a6b45835` / `22149fd9ffeee585`，两种子）；`spl_steepest_receiver`
     （raw profile 键，默认 `true`）作消融键，`= 0` 确实改变地形（`4c944a48e0f8cb69`）⇒ 开关有效且默认不变。
   - 改了实现结构（G2 的河心注入路径）时，用**双编译差分**自证等价：`dem_spl_inject_cell_area = false` 逐位复现
     改动前的数字（X1 **0.7669 / 0.7809** 完全相同），另用「旧 header vs 新 header」双编译自检 **4 组指纹全同**。
   指纹入口与重写规则沿用上一条（改世界就 `FINGERPRINT_WRITE=1` 重写基线并附分布差异摘要）。

## 经济平衡调参

经济平衡调整先用 `tests/economy/economy_balance_soak.gd` 跑固定种子的正式多国开局，
用 `tools/analysis/compare_economy_balance.py` 对齐同种子、同日和各国/职业分布。
现金日流量须除以真实结算天数，累计发行按 epoch 去重；未发布快照不得填零。
本轮产出默认1.5x、派生维护2x、开局60货币/人、黄金/白银发行8/0.5货币/单位；
开局规划须读取真实 profile，软投入按基础100%加额外增产处理。
满意度公式更改应提升 `EconomyCatalog.SATISFACTION_MODEL_VERSION`，由内容身份拒绝
旧模型存档；只有新增持久列时才改字节 schema。当前模型为2、保存布局仍为60。
满意度**内容幅度**（政体、理念、事件、家族、科技的 bp）不属于公式改动：不必提升模型版本，
但要同步 `tests/economy/satisfaction_sources_runtime_test.gd` 的出厂表，并按
[满意度幅度梯](../cpp-dots-runtime/satisfaction-runtime.md) 取级——政体这类无成本、
全民、永久的来源，核心受益阶层应落在 ±450~750 bp，受损阶层至少 −450 bp。
政体还可挂任意 COUNTRY 定义（`regime.*.charter`）：条目用 MULTIPLY，每组至少写一条代价，
幅度按 2~8% 给，不要按满意度点数直觉放大；卡面「国策」行由
`RegimePresenter.charter_for()` 自动列出，加新条目不需要改 UI。
验收与边界见 [经济平衡记录](../cpp-dots-runtime/economy-balance-2026-11-08.md)。

改建筑的产出、投入或效率须运行 `tests/building/building_resource_chain_test.gd`（同族单调与跨字段校验）。

石器时代建材组必须通过 `construction_category_ids` 声明可替代材料；`primitive_lashing`
当前由 `bast_fiber`（玩家显示名“亚麻杆”）、`reed_bundle` 与 `raw_hide` 共同组成。

**起始科技即可营造的建筑，不得把需要研究的材料列为必需建材。** 八个起始科技能产出的货物
只有原木、生皮、毛皮、野味、采集植物食物、衣物、黄金、白银和科技值；`bast_fiber`
（`tech.wild_flax_collection`，3800 点）与 `reed_bundle`（`tech.reed_harvesting`，6800 点）
都要先研究，所以在开局六件套之外给它们排建材槽等于锁死那一栋。`raw_hide`（`tech.hunting`）
因此是石器绑扎槽唯一开局可达的兜底，默认价约为亚麻杆的 3.4 倍——有纤维时按有效成本择优会
自然让位，只在没有纤维时顶上。采集营地已改为纯 `primitive_construction` 单槽，不再依赖绑扎
材料；新增石器建筑时按同一条规则自查 `technology_tags` 与 `construction_category_ids` 的交集。

开局规划器会把种子建筑的候选建材写入 bootstrap 库存，**那只是第一座建筑的一次性补贴，
不能拿来证明该类建筑在开局可反复营造**——判据是"起始科技能否持续产出该货物"，不是
"出生地有没有被塞过一份"。修改该类建材时运行
`tests/ui/modern_economy_catalog_test.gd` 与 `tests/family/family_colonization_runtime_test.gd`，
保留“仅有芦苇也能完成建材组”的替代回归。

官营军事建筑在经济 `BuildingProfile` 声明建材组，国库报价和下单使用同一组候选与替代效率。
战士营地、木栅兵营和夯土城垣解锁后，各建材组都可用原木支付。木栅兵营的木材槽可用原木以
75% 效率替代。后续建筑沿用普通建筑的古典、工业和金属建材组，对应的电气设备和计算机仍是
专用设备。军事目录的 `materials` 记录同一份基础配方的首选材料。

建筑详情的亏损成因属于显示域：数据只读建筑已提交快照，不能在 UI 重新计算经营结果或写回
经济状态。`last_revenue` 是营业税后的实收，`last_operating_cost` 是原料、工资应付与维护成本；
营业税从 `last_business_tax_paid` 单独读取。图表展示时须将正营业税加回收入并计入总支出，
使「税前收入 − 含税支出」与已发布利润相等；成本堆叠必须保留原料、工资、维护和营业税分段。
亏损卡只在当前经营期确有负利润时渲染，停产状态只显示停产原因，不用零流量伪造亏损。
验证入口为 `tests/building/building_inspector_state_test.gd`、`tests/ui/ui_scene_structure_test.gd`，
以及 `tests/qa/cell_inspector_screenshot_qa.gd` 的建筑详情截图。

营造目录逐项显示单栋报价的建材。国库供料、待市购量和市场缺口来自同一份报价。
营造悬停卡先显示费用、工期与建材，产出、所需投入、岗位和可选增产使用目录结构化数据逐项显示。
既有建筑详情展示目录中的单栋基础建材，实际下单以当前营造报价选定的建材及数量为准。
实际开工率显示为百分比和满量程进度条，和岗位到岗人数、每栋实际产量分开呈现。
基础产量来自目录，实际产量来自已发布的经营期流水。

上游经济需求修复须运行
`tests/building/building_runtime_test.gd -- --supply-chain-only`。
派生计算实现归 `gdext/src/economy_runtime_derived_demand.cpp`，仍是同一个
`NativeEconomyRuntime` 成员；派生需求必须继续展开投入队列并阻止已访问回边。
工具等替代品的临时列在 epoch
取样前会清空，须由已提交的企业需求 EMA 和原投入槽活动上限重建冻结种子，
不能将预测写成真实销量、提款或资金。保留资源、库存、利润与业主生计门槛，
验证缺少下游与上游建筑时仍能形成原料价格和首座生产者机会；细节见
[经济公式](../cpp-dots-runtime/economy-fixed-point-ledger-formulas.md)。

## 自动建筑投资的资金预检

按实际提交顺序预演整个地块的投资组合：先迁人、注资和放贷，再依次付建材款。
转职带走的资金按所选家族的现金份额，或按无家族人口的剩余资金计算，不能用整个职业
人口组的平均值替代。后续项目必须看到前序项目已经迁走的人口和资金，以及更新后的家族份额。
若选定群体已无法提供足够的转职人口，或某笔建材款付不起，则在写入前保留能通过预检的前缀；
实际提交的余额断言不放宽。

预检是**快照证书**，写入读的是 live 状态，两者必须共用同一条现金规则
（`gdext/src/economy_family_move_cash.h::cohort_move_cash()`）；不要再在预检里另写一套份额公式。
写入前必须在 `investment_commit_portfolio` 内用 live 状态复算本腿转移，不满足就裁剪候选
（`allocated_count = 0` + `_building_investment_capital_limited`），不能先写后断言。
裁剪判据按分支写：抽空 sponsor 的分支只有 `carried < required_capital`；普通分支因为 backstop
读的是**移动后**余额，`carried` 抵消，等价于 `funds_before < required_capital`——写成
`funds_before < required - carried` 会留下 `required - carried <= funds_before < required` 的窗口，
重新触发同一 fatal。回归入口 `tests/building/building_portfolio_funds_regression_test.gd`
（含 top-up 窗口反例与无裁剪聚合守恒）。

## 建筑最近一次投资评估

受阻原因、投资评分和回本天数按建筑组保留最近一次实际评估结果。新批次初始化、
未到评估日期、跨日续算和未进入类型评估的跳过路径不得全局清空这些列；只有建筑类型
真正进入地块候选评估时，才重置该地块同类型建筑组的旧结果并写回新结果，允许解除受阻。
新增建筑从未评估状态开始；结构重排沿用原有按行搬迁，新世界和读档候选清理时不得继承
另一世界的结果。上述列仍为非持久化的展示诊断，读档后等待实际评估重新生成，不改变
投资周期、候选选择、资金结算、业务状态 hash 或存档格式。

原生回归 `EconomyTargetSelectorTests::run_building_investment_review` 经
`tests/ideology/ideology_target_selector_test.gd` 进入，覆盖批次和续算保留、跳过保留、
重新评估替换、解除受阻及建筑清理后重建。

启用投资评审分日执行时，旧批次中尚未评审的地块优先，当天到期的地块按原有顺序追加。
同一地块在待审队列里仅保留一次。同一天的投资准备使用本次待审地块的成员关系，
评估按队列顺序执行。跨日待审队列继续使用存档中的原有地块序列。

## 经济冻结输入与标签采样

业主自留量按需求汇总全部候选的商品位。位冲突只触发完整计算。只有确知商品缺席，且业主槽数、基础需求量和候选数上界保证乘积及评分累加不饱和时才能跳过。手工构建的需求默认全量计算。

人口组预估的市场、国家、环境和价格相同，仍可能因地块的 household_use_factor 不同而产生不同篮子成本。刷新地方修正器时同步更新地块标记，冷恢复清空。带非中性家庭消费系数的地块独立缓存，其他地块可共用。PK_ECONOMY_MEMO_VERIFY 对照计算保持同一国家快照，分别核对每种商品的需求量、业主自留量及饱和计数。见 economy_runtime_demand_basis_tests.cpp。

人口身份查找按地块页链、页内槽号递增，返回首个活跃且签名相符的槽。预留槽不参与。仅在查找时整块跳过全零活跃标记，通用遍历仍逐项执行回调。并行生产使用任务私有扫描计数，归并时才写共享诊断。建筑组可能已追加但地块偏移尚未重建，按当前行序核对地块、类型和业主签名三列。

国家税率和计税模式列按原生 int32 字节顺序参与业务校验。继承值与显式税率可以在同一个 16 项块内交错出现。仅小端路径可按数值合并连续零字节，负税率、非整块尾部、显式零值均须与逐字节结果相同。对照测试见 gdext/tests/country_tax_column_hash_test.cpp。

国家财政交割发布快照时，科研证据依次按 signal、count、first_day、last_day、first_cell 五个 64 位小端整数更新业务校验值。小整数可以合并高位连续零字节的乘法，负值、超出 16 位的值必须保留完整编码。research_signal_cells 先写原长度，再按本机字节序处理打包键；仅在小端且格号、信号号都能放进 16 位时合并零字节。不得跳过发布或改变记录顺序。边界对照见 gdext/tests/country_research_column_hash_test.cpp。

- 家庭市场结算按 `market_anchor_cell(market)` 登记需求基底，和读取时使用同一中心格。其余市场成员继续逐格计算生活成本，无需为每个成员预分配整行。就业与生产仍按各自工作集登记建筑地块。两处无建筑聚落的 6400 格专项分别覆盖全国共享一行、未划区的分区模式各一行。

- 家庭需求预估只在派生需求计算和结算后价格归因的只读范围内复用替代品筛选结果。库存、报价、可生产条件在该范围内必须不变。旧价与现价分别计算，命中时重放筛选产生的饱和计数。家庭资金、偏好、人口和实际需求量仍按每个群体计算。用 `economy_preview_basis_parity_test.gd` 对照逐户重算和每日福利结果。

- 派生需求在 capture_country_epoch 之后、全局经济周期激活之前执行。只在各工作线程的 DerivedTechnologyScope 内，本世界的冻结科技查询可直接读取已捕获的地块归属和国家科技位图。显式科技指标覆盖时仍查已提交视图。不要提前激活整个周期。PK_ECONOMY_MEMO_VERIFY=1 逐次与已提交视图核对。任务数可按刷新规模和工作线程上限调整，地块刷新相位、投入遍历和归并顺序保持固定。

- 国家 AI 的国库建设候选在单次发布内按当前国家槽位复用建筑技术依赖判断。调用 `building_constructible` 已包含可用性检查。领土变更时以与 `cell_has_technology(..., false)` 一致的国家读视图为准，逐格检查资源、材料、营业状态和业主。行政区家族余量仅判断是否达上限，按有效家族去重。
- `building_commit.fiscal_drain` 属于建筑结算，`building_commit.fiscal_fold` 包含于 `building_commit.finalize`。`fiscal.finish_asset` 跨多个阶段统计，不能重复相加。国家 AI 摘要在 `commit` 发布阶段。国家税率和模式覆盖列保留原有长度与字节顺序，仅整块继承标志可走批量计算，混合列及尾部需与逐字节基准一致。

- 工资报价按地块内的劳动信号、建筑组顺序执行。同组多个岗位使用相同职业时，只计算一次报价，再分别写入所有匹配岗位。先筛除不可用建筑和军队薪饷，索引在每次地块处理时重建。打制石器作坊的冷启动需求、库存和业主检查只影响该类型。招聘排序按营业状态、雇员收入、业主收入、组编号依次比较。
- 实档回放用 `PK_SIM_DAY_TRACE` 核对逐日输入、经济哈希和 `[econ-data]` 的各列摘要，并对照每日工作量和结束审计。`publish_day` 给发布头写入的 `state_hash` 只混入前值和日期，单看它不能验证经济结果。

- 生产按冻结的市场编号分配任务。同市场共用库存和商人账户，地块必须保持原游标顺序，结果按原地块顺序合并。生产期间不能并行扩容市场信号表；替代品可能需要新信号时整批串行。查找和劳动统计由地块独立累计，不能由多个任务写全局计数。
- 检查生产调度时，读取 `PK_ECONOMY_COST_CSV` 中的 work 列。`production.tasks` 记录任务数，`production.nonidentity_market` 记录是否有市场编号不同于地块编号，`production.signal_growth_fallback` 记录信号扩容风险。显式设置 `PK_ECONOMY_PRODUCTION_TASKS=1` 可做串行对照。

- 国内税款对账按国家、税种、地块编号升序累计。只在领土索引对应本期冻结归属时使用它，冷恢复缺少索引时按原顺序遍历地块。跨区交易可能在本期轮转范围外缴税，核对托管金时必须包含这些地块，只有本期结算地块更新补贴请求历史。

- 建筑就业、采购和薪酬循环用 `building_view()` 读取列引用，少量字段通过对应列的 `write_scalar` 写入，并传入 `market_mutation_sink()` 记录变更。读视图随原列更新，跨结构变更时需重新取视图。复工、债务等多字段联动可在确定需要修改后再用 `building_at()`。

`capture_country_epoch()` 仍在原结算边界冻结 Country 输入。科技可用性表、领土索引
及其拓扑 hash 由 `gdext/src/economy_runtime_country_cache.cpp` 维护，状态归同一个
`NativeEconomyRuntime`，私有字段在 `economy_runtime_internal_country_cache.h`。
这里只复用派生结果，不延长输入的有效期，也不改变结算频率、采样顺序或保存格式。

- 科技可用性必须精确比较国家数量、每国科技位表宽度、完整国家句柄数组和实际科技
  位表；结果表的大小和建筑类型索引端点也须有效。国家综合 generation 会因现金、
  税务或研究进度变化而增长，不能代替这些输入；科技指标自己的缓存身份也不能借用，
  因为科技测试入口可先更新那份指标。命中时复用物资、市场、职业、需求变体和建筑表。
- 领土索引必须精确比较国家数量、地块数量、完整国家句柄数组和完整归属数组，
  并检查索引形状。各国地块保持升序；拓扑 hash 的字节顺序和算法不变，
  只复用其结果，不能凭 hash 相等判定输入相同。
- 目录在两次 `configure()` 之间保持不变；重新配置先 `reset()`，连同新世界一起
  清空缓存及计数。读档候选安装和失败回滚均经
  `economy_runtime_restore_scratch.cpp::prepare_restore_candidate_scratch()` 使缓存失效；
  国家槽复用、领土转移、科技授权或撤销由实际输入比较触发重建。缓存及其计数
  不写入存档、OwnedState 或业务状态 hash。其他动态指标沿用各自原有刷新契约。

标签及效果输入准备归 `gdext/src/economy_runtime_family_effect_inputs.cpp`。
`rebuild_epoch_tag_snapshot()` 从本轮实际使用且有条件行的标签收集指标集合，
只采样这些条件需要的指标；声明需要标签但未给出具体列表时，仍覆盖全部有条件的标签。
直接指标查询保持自己的请求集合，按国家统计的专业化物资数量也保持独立的需求开关。
标签覆盖值、国家标签计数与不可变快照的整体发布顺序不变。可复用的线程内工作数组
每次按当前世界尺寸准备并清空，不得把上一个地块或世界的数值带入下一次采样。

建筑完整升级链所需的等级集合属于固定目录：`configure()` 成功解析目录后，在
`rebuild_building_upgrade_requirements()` 中整理一次。地块采样只遍历当地现存建筑，
空地直接为 0；同一级的多个类型只计一个等级，至少两个不同等级且全部存在才算完整。
新世界或重新配置会清空并重建；读档沿用已验证的同一目录，不保存这份派生表。
建筑新增、拆除和数量变化仍在采样时读取，不能缓存成旧地块答案。

报告字段的口径如下；它们仅用于诊断，不驱动模拟。精确比较计数时应在准备完成后读取，
不把并发读取的多个独立字段当作同一份已提交快照。

| 字段 | 含义 |
|---|---|
| `country_availability_cache_hits` / `country_availability_cache_rebuilds` | 自最近一次 reset 起，科技可用性复用和重建次数 |
| `country_territory_cache_hits` / `country_territory_cache_rebuilds` | 自最近一次 reset 起，领土索引及拓扑 hash 复用和重建次数；读档失效本身不清零 |
| `tag_snapshot_sampled_cells` | 最近一次标签位表准备实际采样的地块数 |
| `tag_snapshot_requested_metrics` | 该次标签位表准备所需的不同指标数，不是逐格采样次数 |
| `tag_catalog_metrics` | 该次准备中全标签目录引用的不同指标数；未运行标签位表分支时为 0 |
| `building_upgrade_catalog_builds` / `building_upgrade_catalog_rows` | 自 reset 起，固定建筑升级目录的整理次数及读过的类型行数；地块采样不增加 |
| `building_upgrade_catalog_bytes` | 固定等级集合的已分配空间，字节 |

现有 `PK_ECONOMY_COST_CSV` 可记录 `country_capture.*` 分项：snapshot、
technology_metrics、derived_metrics（领土、地理和家族指标）、tags、tax_snapshot、
availability、population_and_defaults、city_modifiers、country_modifiers、reserves、
cell_tax、building_factors_and_development。它们测量本次准备各段的墙钟时间；
提前返回时只有已走过的分项，不能把它们当成整日耗时。比较前后结果须使用相同探针、
相同完整采样日和输入；默认 CSV 按线程和日期汇总，最后未刷新的一日不计入比较，
`PK_ECONOMY_COST_CSV_FULL` 逐样本模式不用于吞吐量结论。

### 逐日需求缓存

`gdext/src/economy_runtime_demand_basis.cpp` 为当日工资、生产留存和家庭市场共用的
需求计算结果分配紧凑行。建筑和市场按各自的结算顺序登记，重合格使用同一行。
就业后的预填仍重新计算建筑格，随后生产与家庭市场才能复用这份结果。直接执行到
工作集之外时，执行器按实际地块登记。工作线程只读索引、写自己负责的行。未登记或
无效格可用已有计算直接得到结果，由执行器负责增设行和扩容。

开始新的一日时清空格到行的对应关系，保留已分配空间供下一日复用。同日续算或更换
执行器沿用现有结果。重配、重新开局、读档安装和失败回滚释放缓存，随后按恢复的输入
重新计算。缓存属于经济内部的临时工作数据。

稳定边界的 `get_economy_report().demand_basis_cache` 给出 `sample_day`、
`allocated_slots`（已分配的整行容量）、`registered_cells`（当日已分行地块数）和
`valid_cells`（当日已写好结果的地块数）。`values_bytes` 是五类结果的容量字节数，
`index_bytes` 包括格号索引和行的有效标记，两项均计入 `memory_bytes`。

验证入口为 `tests/ideology/ideology_target_selector_test.gd`（调用
`economy_runtime_country_cache_tests.cpp`、`economy_runtime_building_metrics_tests.cpp`
和 `economy_runtime_effect_selector_tests.cpp`
中的原生用例）、`tests/ideology/ideology_tag_snapshot_stress_test.gd`、
`tests/runtime/runtime_inline_save_restore_test.gd` 及
`tests/runtime/runtime_large_ecp2_save_test.gd`；还须按开发指南完成失败回滚、
重复运行一致及与改前结果的对照。测试声明集中在 `economy_runtime_test_access.h`，
生产入口头只保留既有 friend，不增加脚本绑定。

当前 ECP2（ABI 4、schema 63）必须携带 PKEC 64 的动员段 37，归入人口域；
即使没有动员记录，writer 也写入零记录段。缺段不能证明空表，恢复必须在修改候选前
明确拒绝。候选准备先清空原对象的动员表，再安装保存的全部行，防止另一世界的数据
残留。已有直接 PKEC 62 读取路径无此段时初始化为空；这不是旧 PKSV 迁移许可。
`tests/economy/economy_stratum_save_restore_test.gd` 用正式捕获/恢复入口核对全部
13 个保存字段、完整状态 hash、冷热目标、合法空段、缺段拒绝和坏校验值拒绝。

生产者当期/上期可售数量与商人实际买入数量影响下一日投入购买和家族机会报价，属于
必须保存并参与完整状态摘要的计算输入。PKEC64 的 SIGNALS 每行增加四个 i64，恢复时
检查非负及买入量不超过可售量；空候选先清空四列，避免暖恢复掩盖漏项。已有62/63
结构读取默认这些列为0，仍须匹配当前目录；ECP263 严格要求当前格式。
`economy_runtime_producer_continuation_tests.cpp` 通过真实写入/解码入口核对冷恢复与暖清理。

Economy 与 Modifier 均由后台执行时，启动前按已验证的请求配置选择专用加成读取副本；
不能用尚未授予的旧权限判断，否则冷启动会误读主线程显示副本。普通实例由 Modifier
每日阶段发布；Ideology 的地块派生加成不在实例快照内，必须在既有经济输入边界内
完成生成后一并复制到同一读取副本，包括清空结果和版本。复制不重新计算、不生成
新的权威结果。`get_effective_stat_value` 检查实际计算副本并报告来源，日内忙时返回
pending；`ideology_worker_derived_pump_test.gd` 比较每格实际数值与主线程参考。

安装 Modifier 快照时，句柄低 32 位是槽索引，高 32 位是代次。活跃条数和最后一条记录都不能推断列宽。预检按域统计有效槽的最大索引及桶数，仅对变化域一次分配临时列，保留空槽默认值。重复槽或无效代次导致重建失败时，已安装的域和快照代次保持不变。覆盖见 `runtime_modifier_pod_test.gd`。

变化域复用来源索引时，先保证槽位无重复、来源键数相同，再逐个核对来源键对应的槽号。聚合桶复用要求数量相同、输入按域内 (scope, stat_id, scope_id) 严格递增且每个键都命中。键替换、乱序或重复键走完整重建，按输入顺序计算摘要。暂存的桶指针只能在本次安装期间使用，所有可能拒绝输入的检查结束后才能写入，写入前不得修改对应散列表。

黄金诊断读取必须位于完整每日边界内，并从当前公式数据的所有者获取完整人口和市场列。
开局接管前的 POD 账本镜像只包含部分人口列，不能用它代替完整列做散列；是否恰好完成
接管不应改变当天诊断。`economy_golden.cpp` 保持原字段、顺序及 POD 日戳，仅统一
真实数据来源；无生产运行时的纯 POD 用例仍读取自身状态。此诊断不推进或修改模拟。

财政回执的 `terminal_requests` 是尚未消费的终态队列长度，不是累计完成次数。
Country 在后台、Economy 在主线程执行时，财政请求完成后必须先通过宿主应用
Country 账目并发布不可变读视图，再确认消费回执；确认会同时删除请求与终态，
不能让它早于国家落账。此路径沿用 `run_economy_slice_internal()` 持有的执行边界，
不得从未持锁的入口直接调用。`economy_fiscal_reservation_continuation_test.gd`
核对已预留金额、国家现金的精确扣减、请求清空和重复脉冲不重复扣款；
不依赖观察一个可能在同次调用内消失的终态队列项。

## 移动端帧预算与分块显示

- Android/iOS 默认由现有 native worker 执行十二域日计划，主线程负责输入和已提交
  结果的显示。`RuntimeClockBinding` 在启动后立即同步暂停/速度，后续订阅控制变化；
  不用 UI 刷新或等待时长唤醒。`PK_MOBILE_NATIVE_WORKER=0` 显式诊断旧 inline 路径，
  `=1` 或未设置走后台；通用 `PK_NATIVE_DAILY_INLINE=1` 仍可显式选 inline。
  执行方式不能改变日序、输入、命令日期、存档边界或结果。验证：
  `tests/runtime/mobile_runtime_worker_test.gd` 比较 Android/iOS 平台选择、实际执行器、
  暂停恢复及 30 日全部已有摘要；`-- --reference-inline` 生成同输入的 inline 对照。
  完整对照命令：`python3 tools/ci/check_mobile_runtime_consistency.py --godot /opt/homebrew/bin/godot --log-dir <新目录> --workers 2`，同时核对原生库/源码身份、观察覆盖和实际压力。

- Android/iOS 的 `WorldClock.sim_budget_ms()` 与桌面一样使用配置的帧预算，不按
  快进倍速放大。倍速仍是目标天数，过载时实际推进放慢；不跳过游戏日，不改变
  同日继续、命令日期或结算屏障。单个同步日调用不能被这个预算中断。Web 保留
  原来的独立预算策略。验证：`tests/runtime/mobile_clock_budget_test.gd`、
  `tests/runtime/runtime_clock_overload_recovery_test.gd` 及 game 下的时钟绑定/事件测试。
- 植被初次补齐只走现有分块队列。原生散布不可用时，在同一个块内用脚本生成；
  没有植被也是有效且可缓存的结果，不能按等待时长或零实例数触发整图重建。
  验证：`tests/ui/detail_scatter_budget_slice_test.gd`、`detail_scatter_visibility_test.gd`。
- 触摸端显式低画质关闭 2D MSAA；自动、中、高档保留 2×，避免默认视图的边缘
  闪烁回归。地图纹理密度仍为低/中/高 12/16/20、自动 16，界面缩放和实际绘制
  分辨率不是同一件事。验证：`tests/rendering/mobile_msaa_policy_test.gd` 和
  `tests/ui/visual_tile_layout_test.gd`。

## 移动端滚动窗口

- 所有触摸档 UI 的滚动容器由 `scripts/ui/touch_ui.gd` 的 `TouchUI.watch()` 统一接入。
  Godot `ScrollContainer` 原生处理触摸拖动，但内容里的 Button、OptionButton、滑条和
  其他 Control 默认会用 `MOUSE_FILTER_STOP` 截断按下事件。`TouchUI` 在可滚动内容内将
  这些控件改为 `MOUSE_FILTER_PASS`，控件仍可点击，拖动会继续交给最近一层
  `ScrollContainer`。嵌套滚动容器保留各自的事件边界，运行期新增列表项由
  `child_entered_tree` 继续套用同一策略。桌面档不执行这条改动。
- 主菜单、世界设置和游戏内面板都必须在根节点调用 `TouchUI.watch()`。新增可滚动窗口时
  复用这个入口，不要逐个控件自行实现触摸拖动。`tests/ui/mobile_touch_targets_qa.gd`
  在移动档检查滚动内容没有留下会拦截拖动的 `MOUSE_FILTER_STOP` 控件。

## 地图自然点缀

- `world_decoration_manifest.tres` 的散布、实例布局、气候和画质由既有植被层管理。主体轮廓取
  `crown_atlas.png` 的 alpha，所有外形和视距共用该图集，近景按画质采样匹配的法线图。
  风摆、物候、雪、光照和投影仍由渲染材质计算。
- 新贴图从 `assets/textures/resource_art/source/crown/` 经 `tools/resource_art/build.py`
  打包。修改图集顺序时同步 `vf_bitmap_cell()` 和导入层数。用
  `tests/world/vegetation_pixel_normal_render_test.gd` 实际渲染全部外形，
  另跑 `vegetation_form_scatter_test.gd`、`vegetation_family_layer_test.gd`
  和 `tests/rendering/veg_variant_parity_probe.gd`。

## 天气与光照 Shader

- Horizon 的 8 个方向角统一按 1.309 rad（约 75°）编码和解码。单图 GPU 开关只控制离屏烘焙，
  瓦片 compute 仍接收世界海平面、遮蔽偏差、世界高度比例和最大射程。
- 启用 WorldLightingField 时，原生和 Web 高档水陆共同读取其直射可见度。共享场和逐片元回退使用同一套主光方向，
  包括太阳仰角限制、全局太阳方向覆盖和夜侧月光。Web 中高档逐片元路径使用地表数组第 8、9 层的方向角，
  缺层时用无遮挡值。Web 低档关闭山体直射阴影。
- PTT 的 RGB 是带光源颜色的线性间接辐照度。每次地表代表色 LUT 发布把积雪和植被活力
  折算后的颜色更新到 PTT 粗网格。粗网格颜色变化时，照明场安排重算并复用静态传输索引。
  树冠和普通资源道具使用同一次锚点采样的 RGB 与 A。高档贴地分支使用地表位置的采样值。
- PTT 静态传输烘焙首选 `DCWorldExt.run_bake_ptt_gi_pass`。C++ 只返回 RGBA8 payload，
  GDScript 保留纹理创建、WorldData 发布和缺失扩展时的参考回退。`PttGiComputeBaker`
  提供 Forward+/Mobile 的显式 opt-in compute bake，Compatibility/WebGL2 继续使用 CPU 路径。
- 宏观漫反射迁移后，WorldLightingField 的 composite pass 将 PTT-GI、天空可见度、bent normal、
  共享地形粗法线和动态地形直射合成为 RGB 宏观入射光照。共享场与地形 BRDF 使用同一份
  `visual_terrain_normal` / `terrain_surface_tex` 粗法线。horizon 中间量只在共享场内部解析，
  消费者的细节法线只负责材质局部响应。资源地被、植被、资源物体、建筑和地形 BRDF 已接入该 RGB，
  `macro_irradiance_enabled` 默认开启。光图未绑定时，各材质沿用逐片元回退。
- 运行时从 Godot 的 Remote 场景树选择 `MapViewport/WorldRoot/HexRenderer`。在
  `Terrain GI` 下可调反弹、AO 强度和下限、bent normal、法线修正下限，以及天光、太阳和月光增益。
  `Terrain Horizon Shadow` 控制直射遮蔽强度和软边。共享场按现有的 12 Hz 上限刷新。
  AO 平滑只影响打包 Horizon 回退，预烘天空图沿用烘焙滤波。共享图是 RGBA8，过高的合成增益会裁切高亮。
- `Terrain GI` 的 `gi_bounce_strength` 控制 PTT-GI 总增益（0–8，默认 0.18），
  `ptt_bounce_saturation` 调节反弹色彩（0–3，默认 1），`ptt_second_bounce_gain` 只调二次反弹
  （0–4，默认 1，仅运行二次 gather 的档位生效）。合成前对反弹光调色，天光、太阳和月光使用各自增益。
  逐片元 Horizon 反弹的增益上限仍为 0.5。
- 天光、太阳、月光增益以及二次反弹增益、反弹饱和度的唯一材质入口是
  `world_lighting_composite_material.tres`，Material Studio 直接修改这五个参数。HexRenderer
  的同名属性只作为兼容转发，材质刷新时不会用旧 Profile 值覆盖它们。
- PC 高档在 Forward+/Mobile 桌面渲染器上执行两次 GI gather，第二次从第一阶段的辐亮度
  纹理取样并用源地表代表色反射后与第一阶段结果累加。桌面低、中档、Web、Compatibility
  和原生移动中高档使用一次 gather。第二次 gather 复用 PTT 粗网格与传输索引。
- 原生移动低档停用共享照明场和每日粗反照率上传。低档开图把静态 PTT 推迟到首次升中高档，
  已烘好的世界降档后保留传输索引，升档时从最新发布的代表色恢复粗网格。

- 每个水面像素共用一次太阳方向来算主光和水面高光。夜色仍按原来的太阳高度计算，
  保留调试高度缩放的口径。每个陆地或水面像素的直射光和环境光共用一次云影取样，
  仍使用各自的遮蔽强度。

- 天气雨雪幕的天气/视野 LUT 在实例内恒定，放在顶点读取后用 flat varying 传递；
  完全不可见的实例收成退化三角形，透明边缘不进入雨雪计算。雪花候选可按最大
  晕圈、投影短轴和完整摆动范围提前排除，但必须保留原来的位置、摆动、形状计算
  顺序。用 `tests/rendering/weather_curtain_culling_test.gd` 在真实图形环境逐像素
  对照未裁剪的 5×5 邻域；`-- --reference=<改前 shader 绝对路径>` 另对照完整改前效果。

- 降雪散点归 weather_cell_curtain.gdshader：全格位置随机与独立摆动必须配合
  邻格补画，不能把随机偏移再次乘小系数缩回格心。查找坐标的旋转不应旋转
  雪花投影形状；桌面与移动/Web 使用同一散点算法，保留天气 LUT、视野门控、
  三层视差。修改时检查五种宏变体的三层空间分布、连续帧和跨格完整性，
  以更大邻域逐像素对照验证查找范围；同步性能验证项目的 shader。

- 云影和天气云平流沿用局地风 LUT + 双相位有界位移，禁止直接用当前风乘总运行时间。
  LOW/MID/HIGH 必须编译期裁剪并在切档时重建材质、重绑 LUT；云影按档缩小 field，
  天气云低/中与移动/Web 使用轻量梯度噪声，高档光照复用屏幕导数，不重复求云密度。
  修改时运行 `tests/rendering/cloud_weather_quality_test.gd`；预算与 GPU 证据见
  [云 Shader 分档验证](../cpp-dots-runtime/cloud-weather-shader-quality-2026-11-09.md)。
  云影场在天气发布边界上传风 LUT，经 `wind_lut_changed` 共享给天气云；天气 LUT 使用
  固定显示过渡时长，风场使用独立的 `wind_lerp`。云影和天气云的风向不再参与云形侧向
  扭曲，只通过有界平流位移影响云团移动；谷雾噪声也使用独立风场过渡，避免一次提交
  同时重建云形、雾形和大气密度。机制与验证见
  [云影的世界空间连续性](../cpp-dots-runtime/vision-fog-and-borders.md#云影的世界空间连续性)。
- 天气 LUT 与谷雾 payload 允许相邻 presentation 调用到达。缺少新谷雾 payload 时，发布器
  保留上一份有效 fog endpoint 并只更新其显示时间戳，不得调用 `invalidate()` 让 fog layer
  在等待窗口整层关闭；新 generation 到达后再原子替换当前端点。
- 云影参数的单一编辑入口为 `cloud_shadow_field_material.tres`（云形、覆盖与运动，配套的
  `cloud_shadow_field.gdshader` 仅保留纯作者参数声明，不含 7 格邻域循环或运行期采样器；
  实际平流由 C++ `NativeCloudShadowField` 输出紧凑 R8 `ImageTexture`）
  和 `cloud_shadow_composite_material.tres`（遮挡强度及光照比例）。运行材质重建时从这两份资源按 uniform 名同步，
  渲染器不再接受另一组同名调参字段。两条光照路径共用合成资源中的强度值；档位只选择渲染路径和场分辨率。
- 云影参数面板按 Shader 声明的类型与范围编辑。环绕平铺次数限定整数，调参后同步到原生场并重置平流历史；
  Reset 恢复打开材质时的资源值，Save 后更新基准值。环境光和水面比例只影响直射光路径，整屏合成路径只使用强度。
- 地形、水面、树冠材质中重复的云影消费者字段隐藏于参数面板。它们由上述两份资源集中同步，
  纹理、绑定状态、天气 LUT、时间和环绕参数由运行时拥有。
- 云影场材质参数变化即时标脏并刷新场。天气 LUT 延迟发布后会发出 `weather_source_changed`，重新绑定地形、
  水面和植被；实际 Shader 变体未编译 `PK_CLOUD_SHADOW_DIRECT` 时退回合成 pass。
- 森林树冠的 `contact_ao_strength` 由 `forest_canopy_material.tres` 持有。树冠层只在日照、
  积雪和共享光照输入真正变化时重推动态 uniform，静态材质参数归 Material Studio。
- 普通植被散点的 `ground_ao_strength`、`ground_ao_radius`、`floor_shadow_strength` 和
  `contact_ao_strength` 由 `vegetation_ao_material.tres` 持有，植被 Profile 不再覆盖这些材质值。
  该资源使用 `vegetation_ao_authoring.gdshader` 作为面板参数声明，运行时仍由
  `vegetation_impostor` 批次 Shader 消费同名 uniform。PC 中档和高档都执行普通植被的
  贴地 AO 与软影；中档保留 `elem_px < 3.0` 的近景阈值，高档继续用 `0.75` 在远视距保留
  AO，移动中档仍由 `PK_MOBILE_ANY` 在编译期裁掉这条路径。
- 森林冠层投影阴影也读取同一份 `dyn_lut.a` 活力值，按 `smoothstep(0.12, 0.72, vitality)`
  衰减投影密度，枯树不会继续按静态满覆盖量投下完整黑影。
- 天气云的全局显示参数归 `CloudMaterialProfile` Resource，默认资源为
  `data/visual/cloud_material_default.tres`，由 `HexRenderer.cloud_material_profile`
  转发给运行时创建的 WeatherLayer，在 Inspector 直接编辑。它提供云层不透明度、天气形态扭曲频率/幅度、日夜染色开关和
  日照曝光倍率。材质重建时会重新推送这些参数，运行时 `WeatherProfile` 仍负责各天气的
  颜色、降水粒子和地面云影差异；不把模拟云量或天气强度写入该资源。

- 永昼视觉日照统一使用 `earth_daylight.gdshaderinc::compute_eternal_visual_sun_dir`，高度以当地当日正午为基线，日内时角在 ±70° 浮动并保留 10° 下限；默认一个游戏年完成两个 Shader 日，按实际游戏日历进度映射。水面 specials 和各实例层不能另算全局光向。修改时运行 `tests/ui/dynamic_eternal_day_direction_test.gd`（`-- --render-noon` 验证实际 shader）及地被光照测试，GM 覆盖仍优先。
  Shader 日/游戏年的比例在 HexRenderer 的 `shader_days_per_game_year` 调整，默认2，允许0和小数；renderer 经窄 Callable 配置 WorldClock，默认相位按累计年进度映射，跨年不重置小数比例。
  永昼最大时角和最低高度在 HexRenderer 的“永昼太阳”分组通过 `eternal_max_hour_angle_deg` / `eternal_min_elevation_deg` 调整（默认 70°/10°）；setter 统一换算弧度并推送各材质，初始化/重建时重放，不随日相位重复推送。

- 谷雾随后台天气提交发布逐格 RGBA 原始物理量（相对湿度、局部谷底高度、凹陷度/水域标记 `-1`、
  地表风速）、`has_land` 摘要与地形版本，地形邻域参考在开局和冷重建时计算。
  渲染层用天气的插值端点配对格点风和雾，跳代时将前后端点对齐到最新帧；并在不增加采样器或
  渲染目标的前提下，按相同地面高度与凹陷度/湿度数据在谷雾下方叠加内陆大气纵深层，最终在
  同一绘制内把内陆大气与谷雾合成到主云和卷云下方。视野打开时，`cell_table` aux 的 B 通道
  存逐格实际可见性，各插值格按该通道过滤。
  桌面可用 `project_keynes/rendering/weather/valley_fog_enabled` 或 `WeatherLayer.valley_fog_enabled`
  切换旧低雾与谷雾。低、中和 Web 变体编译掉谷雾，移动设备需显式启用待验证的高档变体。
  编辑器运行游戏后，在 Remote 场景树选择 WeatherLayer，展开 Valley Fog 即可实时调整
  `Range & Thresholds`（湿度起止/曲线、风速静风/吹散/下限、凹陷权重、保底潜势、平地/谷地厚度、
  海拔带、海陆边缘羽化起止）、`Shading & Motion`（消光、透明度、雾顶偏移、噪声、风动、侧光与 6 项诊断视图）以及
  `Inland Atmosphere`（内陆大气透明度、强度、高度起止/衰减、盆地增益、湿度调制、日照散射、
  远景保留与色调）。动态活跃门控随参数调整即时生效，参数随当前节点保留并在画质重建材质后重放。

## 电脑和手机画质设置

- 主菜单与暂停菜单共用 `GraphicsQualityOptions`。预设位于
  `graphics_quality_settings.gd`，单项修改从当前预设复制显示值并切到自定义。
  `GameSettings` 保存预设及自定义选项到 `user://settings.cfg`，用同一份解析结果
  应用帧率上限。地图贴图烘焙仍读取原预设，地图清晰度单独决定陆地/水面绘制尺寸。
- 地图清晰度低于 100% 时，`terrain_render_scale.gd` 只缩放陆地和水面平面，
  合成图放回地图原绘制位置。选区与地图标记按地图区域的原始分辨率绘制，相机和普通界面留在窗口。切回
  100% 归还两个平面；水面材质重建后也放入当前绘制目标。渲染验证使用
  `tests/rendering/terrain_render_scale_test.gd`，检查图层顺序、缩放、平移和调整窗口。
- 迷雾清晰度、天气表现、植被与点缀密度、水面、云影分别由各渲染层应用；
  关闭云影仍保留天气云的风场输入。Web 端通过 `DCFeatureFlags.is_mobile_web()`
  区分 PC 浏览器与移动浏览器：PC-Web 默认启用最高画质（`PK_WEB_PC_HIGH`、1024 地面材质、
  全量植被层与桌面散布预算、建筑/军队/商队投影阴影、原生 HiDPI 上限 2.0× 及 UI 缩放补偿）
  并开放完整自定义画质选项；移动浏览器维持低画质默认与 DPR=1。切档与平台分流验证入口为
  `tests/game/game_settings_service_test.gd`、`tests/rendering/cloud_weather_quality_test.gd`
  和 `tests/rendering/web_pc_quality_policy_test.gd`。
- `rendering/gl_compatibility/item_buffer_size.web` 仅调整 Web 画布流式缓冲区。评估时记录 `bufferData` 申请量和 `bufferSubData` 最高写入位置，并在缩放后对照帧间隔与绘制次数。缓冲区个数随运行变化，申请容量、进程工作集和 WASM 容量分开统计。
- Web 菜单预热沿用 `DEFAULT_FAMILY_RENDERER` 和实际画质档。默认场景跳过植被合批程序，低档跳过植被阴影。保留完整变体目录供切档使用。关闭合批配置时只保留源图层与分组，首次启用时构建资源。回归见 `web_pc_quality_policy_test.gd` 和 `vegetation_family_layer_test.gd`。
- Web 低中档地形共用 `PK_WEB_LAND_LOW_MID`。预热与运行期均从 `web_land_horizon_prefix()` 取得该宏。进入高画质必须恢复完整地平线回退，包括未启用 PC 高档的移动浏览器。切档验证见 `tests/rendering/web_terrain_horizon_tier_test.gd`。
- Web 地形仅按完整源码复用每个渲染器的两档 Shader，材质参数保持独立。Web、Android、iOS 导出只精简项目着色器的整行注释，保留行号与许可声明。回归入口为 `tests/rendering/web_land_quality_switch_test.gd` 和 `tests/tools/shader_export_test.gd`。
- 每次天气发布编码一次逐格风图。天气表按地图行列重排，云影和天气云按格编号使用同一份
  字节。显示世界按地图、尺寸和发布时间交付这份数据。各贴图保留自己的过渡端点，云影
  在尺寸与字节相同时复用当前风纹理。单独预览可以直接从地图编码。
  `tests/world/weather_table_layout_test.gd` 检查首读、换图和字节，
  `tests/ui/cell_lut_incremental_test.gd` 检查同帧合批。

- `MapViewport` 在主画布 z=4 使用 Bloom 材质读取屏幕。Bloom 是该视口第一个读取屏幕的绘制项，
  Godot 在此处复制画面并生成 mipmap。PC 中档、原生移动高档和 Web 高档用四个偏移采样，
  PC 高档再加入四个更远的采样。光晕为零的像素按原色输出，遮挡地图时暂停目标更新。
  国界、城镇名牌和格子选框从 z=5 起绘制。z=12 的战争迷雾继续遮盖地形光晕和更低的标注。
  `map_post_process_test.gd` 验证档位、同帧光晕、标注排除、迷雾遮挡、相机及尺寸变化，
  以及关闭效果后的逐像素一致性。
  `player_game.tscn` 的 `MapViewport` 检查器在 `Bloom` 分组提供强度、起始阈值、完全触发
  阈值和范围倍率。运行中可在 Remote 场景树调整，参数变化在下一次地图出图时应用。
- `tests/game/player_scene_handoff_probe.gd` 通过 `GameFlow` 进入正式场景。场景切换失败和
  会话配置失败由 `player_start_failed` 报告，世界生成失败读宿主已记录的原因。探针将
  开局失败写入记录并以失败退出。性能对照要求起止结算日都有逐帧样本。真实窗口测量在
  探针及分析器上使用 `--require-rendered`，并检查实际画面设置及绘制完成间隔。

## 逐格弹射色 LUT

- `MapBaker` 的颜色表、枯黄/积雪/备用色和水面枚举是唯一参数来源。原生 `encode_cell_luts` 的 `bounce_only` 请求只接收 enum/dyn 字节和这些值，不读取或写入模拟状态。
- 两次颜色插值通过 builtin ptrcall 调用引擎的 `Color.lerp`，与脚本使用同一实现，避免 godot-cpp 本地内联因编译器融合乘加而差 1 字节。权重按脚本 double 计算，由引擎转 float；颜色分量最后转 double 做 clamp、乘 255 和整数截断。逐字节测试以保留的 `_publish_bounce_lut_gd` 原实现为准。
- 完整重建包含 `lut_w * lut_h` 的全部槽位与尾部填充，仍要发布同值完整重建；局部更新只处理原 dirty 列表，重复允许、越界忽略，未请求位置不变。短输入不得改变 cache 或 texture。
- 原生主 LUT 编码失败或扩展不可用时仍走完整 GDScript 路径。贴图上传位置、对象原地更新和天气发布顺序不变；`bounce_lut_ms` 包含实际编码与上传，不以 headless 或测试模式跳过工作。
- `tests/ui/bounce_lut_native_test.gd` 覆盖实际 dispatcher、完整 GDScript 路径、全部地形字节、雪/活力组合、padding、局部更新、缓存/贴图恢复和短输入。

## 国家名与城市名改名

玩家可以随时给本国改名（国家面板标题下的「改名」）和给本国城市改名（地块检查器标题下的「改名」）。前台只提交请求，判断和生效都在后台，下一个结算日生效；改名结果不依赖机器负载。

- **国家名**：命令 `country.rename`（`PlayerCommandValidation.COMMAND_COUNTRY_RENAME`）→ `CountryFacade.rename_country` → Country 的 `RENAME_COUNTRY`。名字去掉首尾空白后非空、少于 64 字节；界面输入框限 20 个汉字。入口控件是 `scripts/ui/components/country_rename.gd`。
- **城市（聚落）名**：命令 `economy.settlement.rename`（`COMMAND_SETTLEMENT_RENAME`）→ `EconomyFacade.rename_settlement` → `DCWorldExt.queue_settlement_rename(cell, country_handle, name, effective_day, sequence)`。入口只检查名字形状（非空、不超过 63 字节、无控制字符）和国家句柄是否有效，然后追加到经济运行时带互斥锁的待办列表；经济 owner 线程在生效日的 epoch 开头按 `(effective_day, sequence, order)` 顺序执行，所以同一天两条同名改名由 sequence 决定谁先生效，与到达先后和机器负载无关。
- **后台在生效日拒绝**（`settlement_rename_results()` 按 sequence 报告，检查器下一次刷新时读到并提示）：`settlement_rename_not_owner`（格子当天不属于提交请求的国家）、`settlement_rename_duplicate`（与任何现存聚落名重名，包括玩家起的名字和别的格子的自动名字）、`settlement_rename_no_settlement`（该格已不是有名字的城市）。改回该格自己的自动名字等于清除自定义名。
- **状态与存档**：自定义名存放在 `SettlementStore.custom_names`，自动生成的名字仍占着名字空间（保证存档里只存组件 id 时不会读出两个格子同名）。聚落降级失去名字时自定义名一并清掉，重新长成会拿新的自动名字。自定义名进入状态哈希，但只在存在时才混入，没改过名的世界哈希不变。自定义名和未到期的改名一起存在 ECP2 owned-state 的 `OWNED_SETTLEMENT_NAME_BLOCK`（块号 17，块内版本 1），只有存在改名时才写出；存档流程见 `economy_runtime_continuation_checkpoint.cpp`，owner 交接时晚于存档入队的请求按 `order` 带过去（`economy_authority_transfer.cpp`）。
- **验证**：`tests/country/settlement_rename_test.gd`（原生行为：被拒绝输入、生效日、重名、归属、降级清名、同日顺序、ECP2 往返与状态哈希）、`tests/ui/rename_controls_test.gd`（两个控件）、`tests/game/module_projection_boundaries_test.gd`（命令校验的拒绝输入）。

## 时代晋升

「织造饮油」的布料、酒饮、食用油分别保留纤维、发酵、畜牧发展路径。改动时用
`tests/technology/agrarian_research_routes_test.gd` 核对实际研究资格和间接硬前置，防止三者重新共用粮食驯化门槛。
开局与读档按真实生产许可编译候选商品的科技索引，后台按国家已掌握位发布 `production_knowledge`。
它只说明商品生产知识，不能据此推断建筑是否开工或市场是否有货。无此字段时界面不诊断短缺原因。
研究线索沿用科技详情的匿名条件，按商品或建筑检索时优先匹配解锁项。交互检查见
`tests/technology/agrarian_guidance_test.gd`。

- 时代晋升规则统一放在 `EraAdvancementCatalog`：科技 45% 必达（`TECH_COMPLETION_RATIO`，2026-11-19 由 60% 下调），人口/已落成建筑/本时代贸易三选二；经济门槛为目标时代基数加每地块要求。物资篮子按时代倍率放大，筹备基数与逐格量相加。`EraAdvancementService` 仅在开始时冻结物资订单，原生采购与 Country 原子消耗保持既有路径；条件投影运行 `tests/game/module_projection_boundaries_test.gd`，玩家界面运行 `tests/game/player_country_ui_smoke_test.gd`。已启动订单（含旧存档）沿用保存的冻结数量。

## 军事财政与工作区

军费基数只取 Economy 已结算五税种的累计实收，按国家代际句柄核对。后台每个日历日观察一次；军事空闲日仅取财政列，不触发全图扫描和地图修订。PKMI v11 §16 每国保留基点和最多 365 个日末计数，按时间顺序存取和哈希。新局首日从零计，后建国家或计数回退先建立基准；不足一年按实际观察日数年化。决策日引用该日窗口，次日应用预算。预算、目标人数、到队人数、实付军费不可混用。

§11 子版 3 的实物赔偿按战争及条款流水核销：来源低 32 位是战争号，高位 1–12 留给分期，实物从 13 递增。未决商品、数量、付款方须与 MILB 逐笔一致；回执序号变化不允许重复冲账。旧 PKMI 不推断历史，不转换为新局。

地图指挥以 `corps_id` 为身份。每个到员军团只维护一个行动实体、一处位置和一条当前路线。地图军旗、地块军事页和名册的「地图指挥」共用 `field` 档案。「编制与纪要」转到 `corps` 管理页，战时沿用战线部署。普通地图悬停 0.2 秒展开军旗信息卡，远景聚合相邻军团。左侧军事菜单可切换普通、军事和隐藏三种显示。

和平指令 `corps.move/hold/stop/explore/split/merge` 通过 PlayerController 封口。`corps.explore` 只接受军团、中心格和半径，附带人数时拒绝。整团完成后返回出发点。拆分按人数转移兵种定额、随军库存和人员归属，形成一个新军团。合并同格军团时合并库存、人员、近 30 日记录和编制，回收来源行动槽。交接期间禁止拆并。

PKMI v11 第 27 节 CRP3 将后续补员记录为在途交接，保存人员、装备、经济凭据、路线及移动进度。首批兵员等待经济确认时不发布地图单位。后续批次抵达时并入原军团，结算凭据不能解析为地图单位。CRP2 多队旧档保留一支行动主体，其余人员按原位置行进归并，异地人员抵达前计入在途。验证见 `military_corps_field_test.gd`、`military_map_pick_test.gd`。

总览只展示需关注的军团（最多三条）；选择异常保留军团身份。既有驻线直达，待派军团多线时由玩家选目的地，弹层不得提交指令。撤回只能作用于所选驻线。战线页解释实供与关键缺口，后勤页核对收发。部队档案在军团页，车队随库存运单展开，训练明细由动员页摘要展开；折叠不能藏起高风险或待装备提醒。

## 战后总结与结算边界

PKMI v11 §11 子版 3 保存双方战争账、停战日及累计交战天数。战斗减员按实际损失意图记账，行军损耗按当日先前的军团派遣归属，首次派遣不计补员。战前日的军饷、采购、维护回执在处理新命令之前分账，当日实物消耗在日末分账。国家共同开销按同时参战的战争均摊，余数按战争编号从小到大分配，不按每条战线重复计费。

多场战争逐场停战，不能因第一份和约提前全军复员。战后核账须区分返驻在途、经济已确认返驻、待转职与已退役，按职业人口与随军人口核对；采购订单不计作实供。冷载分别覆盖末次议和已封口未生效、返驻中、转职中和退役完成。

军事控制不是主权。签署条约只增加约定额与待结项；Country 的 3、23、24、27 按请求记录实际转移量，CPD2 payload 2 同时校验请求状态与终态。只按终态入账，吞并时剔除已逐格移交的格子，第三方占领不会因双边白和自动解除。后台在发布副本上按双方身份代际计算目标达成与最近 12 场排序，前台只翻页排字。诊断用 Country POD 的 ADM1 段独立于正式 CPD2，行政区、税制、首都、信号列不得在转移后丢失。

## 军事发布帧

全域 ACTIVE 的军事命令由 Host 封口。`stage_military` 负责推进，主线程不能调用同步日结或补跑。军事帧只在 `RuntimeCommit.military` 随全局提交交换后可见，初始挂接与同日命令更新也使用这一入口。不得在交换前单独发布军事帧。`military_atomic_publication_test.gd` 在准备完成和交换之间注入失败，核对上日帧、存档与事件进度。`MilitaryInspection` 在一次查询内固定 `Published`；无发布帧时返回不可用，不退读运行态。国家快照内的 `armies` 与战争、接触边同帧，空数组也是有效结果。格子主权和部队经济通道随帧复制。`published_day` 是发布日，`last_step_day` 是上次实际计算日，跳过日可不同。`published_revision` 不含本地地图选中版本。验证入口：`tests/runtime/military_front_publication_test.gd`、`tests/runtime/background_daily_military_replay_test.gd`。

全域 ACTIVE 中，Military 成功折算上一日结果并登记下一日意图后，通过 Host 交付仍在等待的经济请求号。采购按 sequence，其他军事经济意图按 request_id。Economy 在后台按原有顺序压紧终态表，保留跨日等待中的结果、未核销的实物或人员结果，以及未读通知引用的终态。ACK 入队不释放领取资格，只有执行成功才会清除标记。独立使用 POD 的调用方须显式调用 `finish_result_consumption` 并传入所有未消费的请求号。

EQC1 v5 在 v4 的三组记录之后写入小端 u32 区间数及若干对 u64 闭区间端点。区间按全局 request_id 递增，互不重叠且不相邻，仅合并确实已经回收的编号。采购与普通请求的编号之间可以留空。活跃请求仍返回原回执，已回收的请求返回 `economy_request_already_finalized`，调用方不得通过更换编号重做交易。恢复时拒绝在途或活跃记录与已回收区间重叠。v4 初始区间为空，待首次成功结算后再回收。独立 ECP1 无法表达已回收编号，存在此类状态时拒绝降级写出。稀疏外部编号的空间成本取决于不连续区间数，每组仍有 1,048,576 条编码上限。

军饷按支付回执记账。全域 ACTIVE 下，驻军发薪走 Economy 40（校验本国、本格、士兵职业并成对划转），军团走 34，均按请求 ID 读取终态。不得走仅增加居民余额的 Owned 1，也不得用军团余额净增反推实付。EQC1 v5 记录本次划转额；PKMI v11 §16 v2 保存最近 30 个结算日的军饷、采购和维护实付，空日也滚动。国家帧 `spend_*_30` 是这三项实付总额，`planned_payroll_30` 是平滑的计划量，两者不能混用。采购 ACK 39 的 payload0 为原单号，并非 ACK 自身的请求号。仅形成军事结果的已提交原单保留待核销类型（采购 38、人员 41），普通人口变更没有资格。每笔原单只允许一个同类型在途确认（载荷为采购 0、人员 41），成功后消费资格。轮询受理通知不释放在途请求号；确认沿用业务队列顺序，但不占用 256 个新业务名额。准入和恢复共同校验原单终态、类型和载荷，重复或错配确认不能借用名额。拒收的原交易无实物回执，不发确认。

军事采购以 Economy 扣款和市场出库的实际回执为入账依据。`MilitaryCore::settle_purchase` 路径将成交量移交给军事库存或在途运输，不入国库物资账。库存消耗产生 `MILITARY_INTENT_STOCK_CONSUMED` 供口粮视图统计，不得再提交 Country 21；该操作仍用于其他确实从国库取货的系统。

**恢复拒绝条件**：MILB v6 是桥接外层，PKMI v11 是军事核心，MDJ1 是事件转发进度，不是经济回执游标。按保存日 D 检查待结行，允许早于 D 的未决单，不允许日期非正或晚于 D+1。只应保存等待结果或明确失败的行；成功态属于归集过程，不能从档中认领。按结算方的身份空间核对原单、类型和唯一性，不能只核对金额。恢复拒绝时，原核心、待结表和事件进度均须保持不变。测试应对合法档逐项变异，并在拒绝后比较原状态和下一日结果。

**战损与返驻**：军事先扣名册的死亡请求与普通返驻共用经济操作 31，但只有符合 `economy_formation_loss` 的死亡请求和合法 ACK 不占普通业务名额。两类仍排在同一 FIFO，受续跑总行数限制。验收时分别核对军团减员、经济实扣、返驻人数和 ACK，不能把 `history.lost` 全算成交战死亡，也不能把新的补员归给战前已在途的人员。

**按需分配**：`military_core_procurement.inc` 每日分三轮采购。先补各部队当天缺的口粮，再补全部库存缺口，最后按先后下达顺序购置训练装备。前两轮中，同一货源或同一国库不够时，先收齐本轮全部申请，再按需求量比例分配，编入先后不影响结果。余数按稳定编号累进，分得总量不超过可用量。需求量随人数、地形和交战变化，途中损耗按线路折算。同一市场为同一部队分两轮供货时合并为一张订单。缺口原因只有补给线中断、军费不足和市场缺货。玩家通过增减军团决定供应重点，不设战线优先级。预测不扣款、不生成货物。

MILB v6 采购只保存待结或明确失败的请求，不接受自报已成交。序列为 `(1 << 40) + source_id`，订单与 PKMI v11 必须逐一对应，核对付款国、市场、商品、数量和金额后才交换临时状态。训练途中的负数品类编码只用于路由，截获和卸货必须按实际购买的商品入库；普通运输不得另指定退回商品。

战后在宣战列表前显示结算。无变化的方向、零损失和空条款不占行，欠款、分期和待确认不得因为到账为零而省略。历史选择按观察国与战争身份保持，切国或发布不可用时清空。

## 战斗宽度与兵种职责

每条进攻边的宽度取 `military_catalog.json` 的 `frontage`（11 个时代，正整数，不递减），再乘目标地块的地形宽度和进攻方的 `country.military.frontage_factor`。攻守双方用同一宽度。`military_core_combat.h::deploy_force` 决定谁能上阵：炮兵先占，最多三成，其余人填满剩下的位置。超出宽度的人当天不增加战力，也不承担当日伤亡基数，只分担组织度损失。地方守备不占宽度。

三类兵种各有一项职责。步兵防守时防御 +15%。炮兵按上阵人员加权削弱城防，占满三成位置时达到目录标称值。机动兵参与夺格后，在该格留下突破口：同一国家 5 天内从该格发起的下一次接战，初始进度按机动占比最多提高 15 个百分点，用一次即失效，该格易手也失效。突破口随接战段存档，恢复时校验地块、国家、加成上限和期限。

战力只在 `military_core_war.cpp::add_lot` 计算一次，野战部队与驻军共用。民兵的时代系数在此生效。等造价对照和拒绝用例见 `military_core_combat_roles_selftest.inc`。

## 国家动员与复员

尚未解锁兵营的 AI 若无军团、在途建团与兵员，可按常备预算申请首支民兵军团。岗位与实际征募共享首都、控制权、停招、征用及兵营限制，受人口比例、当地留民与最小兵营容量约束，预留一名驻地守备。定额不等于实员，经济终态回执前不得出兵。

国家 AI 用本国已控制市场、邻接抵近情报、本国财力与 §28 最近 7 日口粮样本决策，不读展示缓存。连续窗口内至少 3 个短缺日且占有效日一半以上时收缩推进、优先保障；预算目标先扣除动员放大系数。宣战仅选直接毗邻的目标地区。战时命令仍经 D+1 受理，不能由 AI 改写实配。

停战撤回不授予一般通行权。仅已解绑、自动返驻本国控制地的军团，在有效休战期可沿同一签约方的连续陆地撤出；寻路和逐步行军复核相同条件。保留真实地形消耗，不能借道第三国、重新入境、开战或占领；货运、侦察不共享撤离特例。

宣战可带 `aim` / `aim_value`；`military.war.set_objective`（MCMD59）以 `war_id` 定位己方诉求。0 恢复控制、1 对方所属已探索地区、2 吞并、3 一次赔款（显示金额，100–1 亿、步进 100）。PKMI v11 §11 中诉求只保存双方类型和参数；执行器在视野提交后派生候选、进度、相关活跃战线和议和建议。只有已授权的推进才使用腹地诉求，战线地标优先；控制不改变所有权。建议仅在开启议和时填入，后续帧不覆盖反提案。报价允许预览吞并，提交及签署另验全境占领。

军事时代取本国已完成的最高科技里程碑，不用发现记录、兵种解锁或玩家国家的时代。11 个里程碑索引必须唯一且在目录内，并纳入目录哈希。民兵强度随本国时代刷新，不依赖冷载前的派生镜像。

`military.set_mobilization` 的 `tier` 是整数 0–3。军事目录 `mobilization_bp` 每行是起始时代及四档目标基点；时代从 0 严格递增，首档固定 10000。人口、营房、征用、训练、工资、采购仍受既有制度约束。预算迟滞只作用于未放大的常备规模。首次宣战取当日命令前的档位，最后一战结束才恢复；返驻只约束实配，不写回编制。PKMI v11 §16 政策含动员子格式 v2；预览和待回执计数仅在发布副本派生，绝不回流到结算。

正式 ACTIVE 路径名册先记，职业按经济结构提交后才可见。固定驻地且无伤亡时，职业人数 + 待入伍 − 待退役 = 驻地名册；有登船、返驻、伤亡和迁移时需逐笔另计，不可用余额替代单笔结算。运行 `tests/runtime/military_mobilization_test.gd`、`military_front_publication_test.gd`、`military_corps_personnel_test.gd` 和 `military_supply_catalog_test.gd`，原生自检覆盖政策、部分回执和多场战争。

## 军事界面命令

建造目录统一发起民用 `construction.build` 和军事 `military.state.build`。民用受国库营造权控制，军事项目按已解锁科技开放。地块军事台账负责设施现状、维护和拆除。兵营和三类保障设施每批占一个施工位，城防与军校只允许单座升档。

建造数量只接受 1、10、100、1000，缺省为 1。整批共用一条命令和一个工期，经济侧按数量规划替代建材、复核并整批扣款。报价按命令顺序预占同一国家的现金与国库建材、相同市场的现货。发布帧带已建、在建、计划数量和序号，前端按序号替换刚受理的本地显示。卡片仅显示合计，明细放在悬停卡。受理和刷新保持静默，失败显示具体原因。暂停存档复用 ECP2 中的命令记录。

军事纯 C++ 热路径的行为约束见
[`military-performance-redesign-20261114.md`](../plans/military-performance-redesign-20261114.md)：
采购周边按中心首次访问计算，首次物流准备前的断供探测仍返回 false；普通采购保留前
19 个 BFS 项，维护和断供探测遍历完整半径三行。工资按国家、驻军格、部队槽升序付款，
缺钱时优先级不变；战争汇总使用交战之后的当日所有权、控制、人口和聚落等级。
交战反向索引必须随每次部队关联、销毁、槽位复用更新，成功读档后从权威字段重建。
这些派生索引和计数不进 PKMI v11，也不进哈希。

战线删除用反向位置表保持原 swap-pop 顺序，日末排序和每次修改的 revision 不变。
驻军人数查询只有在链表完整覆盖实际驻军位置时使用位置索引；旧档允许的不完整或错位链
保留原全量扫描。采购候选格按已验证链上的位置收集、排序去重，不按士兵是否活动或当前
位置另行筛除，确保包含旧档原先可见的非空 head；未准备或形状异常时走原遍历。

市场结构只在一次 `step_day` 的同一个冻结输入内复用，每个维护、采购、征用步骤仍分别
从原始可售量开始。步骤结束后公开临时列清空；缓存停放的列和输入引用不跨日存活。
不能将注释里的“每日上限”解释为允许合并原本独立的步骤额度。直接调用 `run_wars`
仍捕获自己的输入和国家收入；每日入口已捕获一次时才走复用内部体。

战斗 Plan 在单次调用内按部队分别复用原攻击、原防御、忽略防御工事比例，每项独立标记。
首次仍调用原函数，遍历与整数运算不变；不能替换成规则不同的显示用战力缓存。结果不供
Replay 使用、不跨调用存活，诊断计数在 Plan 后一次汇入报告。当前循环仍为串行；未来
并行化须先明确这个临时表的归属与同步。

在途采购量保留原四字段键与转换后的金额行，只对非负且总和可由 int64 表示的键建立
单次查询表。表的遍历顺序不参与需求或采购输出；负值或总和溢出风险仍走原排序与加法，
不裁剪输入、不修正旧算术规则。商品换算、训练排序、付款额度及需求发出顺序保持不变。
该表随既有 thread_local 暂存保留容量和旧内容，但每次有效采购计算先清空，不跨调用复用结果。

`MilitaryReport` 的 `supply_ring_requests/cache_hits/centers_built/cells_visited`
分别计实际行请求、缓存命中、新建中心和 BFS 取出格数；`payroll_lots_visited`、
`payroll_holders_visited` 计读取 lot 和有效付款对象组；`war_cells_visited` 计每日汇总扫描格数；
`engagement_index_slots_visited`、`engagement_members_cleared` 计重建所扫槽和关闭所清成员。
全部随 `step_day` 清零，直接调用内部步骤的测试可手动清报告。纯 C++ bench 输出累计/首日
两组计数；Godot 的既有报告映射尚未添加这些字段。验证要求逐日哈希、逐条意图顺序及完整
存档字节对照，不能只比较终态哈希或平均耗时。

- 军事兵种配比：只存在于军团定额（`corps.quota`）。没有全国份额；动员超出常备的人数按全部军团定额之和的比例训练并进入补员池。
- 军事部队编成：`army.create` 的合法性和实际调入由 `military_core_commands_validation.cpp` 与 `military_core_commands.cpp` 判定。前台只整理请求和显示结果，不直接改写驻军或部队。

- 军事部队视野：全域 ACTIVE 下 `world_ext_vision.cpp` 从后台 `vision_sources()` 取得本方部队位置，合并 `take_vision_trail()` 的实际经过格。移动后求解视野，`prepare_military_day` 再绑定当日探索结果。不得从地图渲染快照反推可见性。
- 玩家自动探路：任务、观察点、返程和战斗暂停归 `MilitaryCore`（`military_core_explore.cpp`，PKMI v11 的 `kSection_Exploration`）；`corps.explore` 和旧档 `army.explore` 只接受 Host 安装的玩家 observer。探路 passability 独立于普通 `find_path()`，战争状态也不进入他国控制格；每国每日 8 个规划槽、16 次 A*，并保留至少 16 次共享路径预算给区域控制。`run_movement()` 逐实际进入格产生 trail，经过格可保留探索记忆，不代表日末仍可见。验证入口：`tests/military/military_auto_exploration_test.gd`、`tests/military/military_dossier_test.gd`、`tests/runtime/military_index_continuation_test.gd`、`tests/qa/military_dossier_screenshot_qa.gd`。
- 家族开拓目的地：玩家开拓报价和路线校验使用单调的 `explored_arr` 作为可达知识边界，允许前往已探索但当前不在视野内的目标；未探索格仍被路线搜索拒绝。迷雾关闭时继续使用全图通行。视野修订仍参与报价身份与路线重报价校验。

### 开局初始家族选择

正式开局的 `StarterSettlementBootstrap` 只声明首都的创始建筑和人口，不直接创建初始家族。
经济 bootstrap 收尾时由既有 `review_family_milestone()` 生成一个 `kind=STARTER` 的
`FamilyFoundingOffer`，使用同一套三张候选卡、确定性家族身份、特性和随机效果抽取。
`family_founding_choice_mode=PLAYER` 时后台只发布 `family_offer`，**不停止日历、不弹窗**；
前台在所属地块上浮出位图提示，玩家点击提示才展开 `family_founding_dialog.tscn` 并转发
`family.founding.choose`；选择生效后才创建带 `FAMILY_FLAG_STARTER` 的家族。offer 在玩家作答前
一直保留（`player_family_founding_offer()` 跳过非 OPEN / 非玩家 / 已作答的 offer）。
`AUTO` 模式在同一评审边界确定性选择，不产生待决卡组。

Starter offer 用 `milestone_index=-1` 表示开局来源，PKEC section 35 沿用现有 offer 记录和哈希，
恢复校验允许该值，普通里程碑仍只接受非负索引。开局卡允许低于普通
`family_min_founder_people` 的实际开局人口，但仍要求至少一个已填充的创始业主岗位。验证入口为
`tests/family/family_founding_offer_runtime_test.gd` 和 `tests/family/family_founding_dialog_ui_test.gd`。

## GM 屏蔽与叙事弹窗

阶层动员由后台评价，选择与结果由后台按生效日结算。地图告警与弹窗读取同一份已发布事实。
第 1–3 阶行动失败分别增加 2、3、4 个百分点的组织度，10 个游戏日后复查组织度和动员力量门槛。
进入前三阶的首次复查间隔分别为 14、12、10 个游戏日。四阶组织度门槛分别为 30%、60%、90%、100%。
抗议、示威、叛乱还分别要求 45%、62%、80% 的动员力量。
让步和收买按原生报价计算，首都和仅余城市不能弃城。经济接受选择后写入叙事史册。相关回归入口为
`tests/game/narrative_event_runtime_test.gd`、`tests/game/narrative_popup_suppression_test.gd`
和 `tests/economy/economy_stratum_save_restore_test.gd`。

### 事件与家族抉择的地图提示（2026-12-11）

- 事件与家族抉择**不再暂停模拟**。后台发布 offer 后，`scripts/rendering/decision_marker_layer.gd`
  在所属地块上方浮出位图提示（事件=卷轴+火漆，家族=盾徽+王冠，均为剪纸/彩铅风格），
  玩家点击提示才展开原有面板；模拟照常推进。
- 事件 offer 自晋升日起带 `response_deadline_day = day + 60`，**60 个游戏日内未响应即消失**
  （`RuntimeNarrative::expire_active_offer()`，只读已封存状态，不读传输收件箱，保证同输入同结果）。
  剩余 ≤10 天时提示环改为急促朱红；提示气泡的 tooltip 显示「剩余 N 天后消失」。
  家族抉择**不会过期**，一直浮出直到玩家点击。
- 过期与选择都以 `_pending_choice` 为准；已封存的选择不会被过期清掉。
- 提示层只读已发布内容（`player_confirmation_view()` / `active_offer()`），不保存模拟状态。
  按钮 `focus_mode = FOCUS_NONE`，避免聚焦 Control 让 PlayerController 把直接输入判为被 UI 挡住。
- 动效：家族提示持续闪烁（冠冕金辉每 1.7 秒斜扫一次 + 更大的呼吸幅度），因为它不会过期；
  事件提示不闪，只在剩余 ≤10 天时把提示环改成急促朱红。点击任意提示都播「翻牌爆开」：
  气泡压扁、提亮、放大淡出，同时从点击处迸出纸屑与金箔（18 粒，约 0.6 秒落地淡出），
  家族提示额外播一次抽卡音效 `ideology_draw`。爆开后面板展开期间气泡保持隐藏；
  玩家不作答直接关掉面板时气泡重新浮出（家族 offer 仍在，事件仍在期限内）。
  全部动效遵守 `UIAnimation.reduced_motion()`；粒子步进独立于地图绑定，会话拆除时也能消散。
- **点击才暂停**：提示浮出时模拟照常推进（这是与旧「一有事件就停表」的根本区别）；
  玩家**点开面板时**才暂停模拟，面板关闭后恢复播放。暂停由 `DecisionMarkerLayer` 接管并记住
  暂停前的状态——玩家自己先按下的暂停不会被覆盖（`_held_was_paused`），关闭面板后仍然保持暂停。
  事件的「完成」包括结果页：结果页与选项页共用同一对话框，关闭时一并恢复。
- 验证入口：`tests/game/narrative_window_deferral_test.gd`、`tests/game/narrative_popup_suppression_test.gd`、
  `tests/family/family_founding_window_deferral_test.gd`、`tests/ideology/ideology_draw_flow_test.gd`。

### 叛乱弹窗节奏与同日危机摘要

- 第 1–3 阶只作为低频软干预候选。每个候选在后台按确定性随机数独立抽样，概率分别为
  1.5%、4%、8%；未命中时继续保留动员行，但不生成谈判弹窗。同日最多入队一条软干预，
  且在普通弹窗间隔内或队列中已有待展示软干预时不再追加。阶段 4 直接进入最终叛乱危机。
- 软干预弹窗使用独立的全局展示间隔，默认 540 个游戏日。间隔写入 `stratum_unrest` 存档段的
  `last_soft_popup_day`，读取旧档时缺省为未展示。最终危机不受该间隔阻塞。
- 同一游戏日的多个阶段 4 叛乱合并为一份 `rebellion_crisis` 事件（`rebellion_offer = true`）。
  **第 4 阶叛乱危机必须强制玩家处理**：在后台属于 `RuntimeNarrative::is_mandatory_offer()`，
  不受事件暂停类别掩码屏蔽、不会随 60 日响应窗口过期、可立即抢占当前未处理的普通地图提示事件，
  且在非 GM 隐藏模式下经 `narrative_input_block()` 返回 `narrative_choice_required` 暂停后台推进；
  前台 `NarrativeEventFlow` 收到该 offer 后直接强制弹出事件面板，不落到 `DecisionMarkerLayer` 气泡层。
  玩家提交一次整批政策，后台仍按城市分别掷骰并返回逐城结果。可选政策为「全面招安」「全面平叛」和没有首都时可用的
  「有序弃城」。失败、阶段变化和独立安排全部写入同一条叙事史册记录。
- 复合事件的经济结算由 `resolve_narrative_unrest_batch` 原子预检后统一应用，前台只读取已发布的
  `crisis_results`。结果页显示逐城结果，事件记录页显示城市数、成功数和独立安排数。

城市独立经 `CREATE_COUNTRY` 生效。国家提交时为新国家追加全零的研究信号位图行和两个空证据区间。
经济在同一天冻结国家快照，校验位图行数与国家槽位数一致。理念读取昨日提交的民意，民意可以只覆盖
当前国家槽位表的前缀，须逐槽校验国家身份。新国家按理念初始规则建行，收到首份实际民意时建立积分基线。
验证入口为 `tests/runtime/runtime_inline_coordinator_save_test.gd`。

- GM 的 `ui.suppress_popups` 由后台按生效日处理。后台为待答剧情选择可用的默认选项，年报奖励结算后
  跳过强制开卷，历史年报仍可查阅。时代大典只影响演出。时代奖励、家族创立和理念抽取沿用各自的确认规则。
  该设置与 `ui.hide_all_except_gm` 和正常剧情暂停选项独立，生效设置与待生效请求一起保存。
  确认段出现这份设置时写入版本 2，旧确认段仍可读。读档在接受整份运行存档前校验确认段。
  前台读取后台发布的状态，负责呈现和转交玩家选择。回归入口为 `tests/game/narrative_popup_suppression_test.gd`。

叙事事件额度统一为每格每游戏年**一次**，普通弹窗全国家间隔 180 日，脉冲抽样为每 45 日一次（约 3.125%）；
地块级事件触发时同时施加至少 365 日的全国同事件冷却，避免后期地块增多后同类事件跨城反复弹出；
事实触发同日同类型最多尝试一次且概率按 25% 缩放。周期抽样、事实触发、普通 AI 事件共用
`NarrativeEventService` 的入队检查和展示检查。队列出队时丢弃当年已超额的普通事件，
全局弹窗间隔未到则等待；定时后续事件可以越过等待项，且不消耗年度额度。
AI 定时后续请求携带 `scheduled_followup`，生成结果重新进入定时队列，
不得提前展示，也不得将普通 AI 预热结果当作定时后续豁免。

- **叙事事件气泡**：点击时用最新发布帧核对 `offer_id` 和 `offer_generation`，用该帧内容展示选项。
  选择受理后立即收起气泡和面板，等史册发布结果。后台驳回时只解除对应事件的等待并重查已发布事件。
  回归入口为 `tests/game/narrative_popup_suppression_test.gd`。

- **弹窗静置**：玩家开着国家卷宗、营造、家族或军务档案、派遣、议和、史册、年报、GM 面板或时代纸笺时，
  叙事事件与望族兴起（含分支立族 / 开局立族）都不强关当前窗口、不抢镜头，提示音各响一次，等当前窗口关闭
  （以及时代大典播完）后再显示后台发布的同一个选项。要求回应的事件与望族立族均由后台停在日末。
  窗口清单在 `GameUIManager.is_player_workspace_open()` 中维护。关窗通过 `notify_workspace_closed()`
  延后一拍重查，支持同一次操作关旧窗并开新窗。地块看板和暂停菜单沿用各自的显示规则。
  回归入口为 `tests/game/narrative_window_deferral_test.gd` 与 `tests/family/family_founding_window_deferral_test.gd`。

AI 事件有三个入口：脉冲预热、事实驱动（`GameplayEventBus` 白名单 `AI_FACT_HINTS`）
和定时后续预取，共用 `ai_min_request_gap_days`（默认 240 日）节流与单条在途；概率按
`situation_pressure_score()` 从基础值抬到上限。回执统一走
`NarrativeEventService.accept_ai_generation()`：超过 `ai_max_staleness_days` 或读档后
迟到一律丢弃，落地时重新采样地块上下文，避免文案与到达时的世界状态错位。
状态探针（`NarrativeStateProbe`，首批粮食紧缺/民生不满/连旱）在条件维持 `dwell_days`
后预取，回执复核失败则入 `_ai_event_pool`，等同一状态复现时出池；池子随 `pknr` 存读档。
AI 叙事文本只写处境与后果，不写气温/价格/库存/人口/百分比/日期这类读数（prompt 明确约束；
「三人」「三成」这类数量词照常写），validator 仅把温度读数改写成 `{temperature}` 占位符，不删句子；
`custom_label` 例外，仍写幅度与时长。
回归同上。

叙事事件触发扫描保留居民汇总查询；`NarrativeEventService.choose_option` 执行选项时，
须通过 `sample_cell_context(..., include_cohort_details=true)` 取得真实居民句柄，
现金效果经 EconomyFacade 向原生经济/国家权威提交守恒转账，在后续结算边界生效。
回归见 `tests/game/narrative_event_runtime_test.gd` 的寒潮 3% 国库援助用例；
汇总快照没有 `handles/populations`，不能据此选择转账收款人。

## 家族派遣面板

无家族移民队的报价与派遣命令都使用显式的整数 `family_handle = 0`。
玩家命令校验不能把 0 误判为缺参，也不能把省略句柄当作无家族移民。

派遣面板以 `(source_cell, family_handle)` 标识来源行。目的地能从多座城出发时，列表先按城收成一行，
可用人口、路程、可派人数排序（默认路程），点开一座城才列出该城家族；只有一座城时直接列出家族并预选。
全国进行中入口与详情都复用 PlayerController 查询，按日事件和回执更新；
不新增轮询或显示侧人口修改。筹备人数由 Economy 在推进时取计划人数与实际可派人数
的较小值，随后重新规划采购与进度分母；军人不可派遣，家族人口可全部迁走，仅在当地
仍有其他人留下时保留最后一名商人。既有家族迁入与开拓可突破四家，未划区也可接纳已有分支。
已成交物资及在途采购沿用原托管/续接，不从 UI 退货或补账。回归用
`tests/country/colonization_planner_context_test.gd`、`colonization_workbench_ui_test.gd`
及 `tests/family/family_colonization_runtime_test.gd -- --population-shrink-only`。
旧套件基线限制见 current-state；机制契约见家族开拓运行时文档。

工作区开着时地图左键归派发界面独占，这条对**所有页签**成立：`handle_map_cell` 不论当前停在
「开拓」还是「派遣进展」都必须消费这次点选，进展页先切回派发列表再按原有步骤规则解释
（`_show_quotes()` 后走 `map_stage()`），不得直接 `return false`。`game_ui_manager.show_cell_panel`
会把被面板接管的点击整口吞掉，返回 false 不会退回普通 Inspector，玩家看到的只是「点新目的地
毫无反应」。派遣/取消成功后 `set_command_result` 会自动切到「派遣进展」，旧实现只在该页吞掉
点击，于是连续派遣只有第一支成功（2026-11-21 玩家上报）。回归用
`tests/country/colonization_multi_dispatch_ui_test.gd`（目的地入口、排队结算回执、顶栏全国列表
三条路径各派两支）与 `tests/family/family_colonization_multi_dispatch_test.gd`（原生侧两个不同
目标各建一支队、同目标仍按设计返回 `colonization_duplicate_target`）。

在途载荷里的人不是孤儿：`cohort_handle == 0` 且登记在 `family_expedition_person_handles()`
中的要人由载荷持有，`PERSON_COMMIT` 不得按「cohort 无效」退场；任何权威真的要退场时必须走
`retire_person`，由它在释放 slot 前摘掉载荷引用并修正后续 `person_begin`。回归用
`family_colonization_runtime_test.gd -- --transit-person-only`；死句柄进存档会让整份 PKEC
读档失败（`save_family_expedition_person_invalid`），不允许再以「加校验拒存档」应对。

## 国库收支展示

玩家看到的国库收支默认是近 30 日日均，总览页可切换近 7 日/近 30 日。数据入口仍是
`CountryViewModel.sample_fiscal_history()`，每已提交日同时采样财政快照与国家摘要里的
国库现金；不要从 `EconomyFiscalHistory` 的逐日展示序列直接求和，未结算日会沿用上次
结算值。滚动窗口只汇总去重后的真实结算事件，并用现金首尾差校准净额，未细分差额
进入「其他国库变动」。历史不足时按实际覆盖天数折算，少于两个现金样本则回退到最近
一次结算。顶栏悬停与总览共用 `EconomyDossierViewModel.cashflow_from_history()`。
定向回归运行 `tests/economy/economy_fiscal_history_rolling_test.gd`、
`tests/ui/hud_status_card_test.gd` 和 `tests/economy/economy_dossier_view_model_test.gd`。

## 军事开局和生产回归

`StarterEconomyPlanner.plan` 和 `StartLocationRoutes` 的候选补储量只在一次同步搜索中有效，所有提前返回都要恢复调用前的覆盖表。冷载必须复现原来的首都和国家句柄；不得以回落到另一个国家来“修复”绑定。改动后跑 `starter_economy_planner_balance_test`、`gameplay_start_matrix_test` 和 `military_maintenance_conservation_test`。军需生产对照按正式建筑的业主职业建厂，区分满产开局的价格响应和后续生产计划期的实物变化。

## 军团批量操作

`corps.apply_template`（60）与 `corps.deploy_batch`（61）每批一条封口命令，`longs` 为递增、去重的 1–256 个军团 ID，`other` 为模板或战线。模板 `ints` 必须匹配确认时的完整定额。受理与执行都要检查全部目标，禁止循环提交单团命令；任一目标失效则整批不落地。执行不复制名称、补员优先级、人员或部署。满编日成本取后台人均费用估计，不能作为实际扣款。待处理命令沿用 PKMI v11 的向量编码，加载核验形状，执行复核时变资格。回归 `military_corps_batch_test`、`military_front_publication_test`。

## 军事展示与发布时间

卷宗、议和、战线与军团以国家快照的 `published_day` 和 `published_revision` 为准，后者不是地图选中修订号。空闲日复用几何仍须更新发布日期。附加查询不匹配时不展示异日详情或本地估价；节流只保留最新一整帧，切页消费，告警跳转前重新核对。变更须跑 `military_frame_consistency_test`、`military_map_pick_test` 和 `military_peace_window_test`。

## 军事人员与采购回执

保留历史编制只允许原对象原数量或缩减；复制、补充和训练按当前资格。职业转换 24 用请求编号和源签名跨日交接，结构执行后返回内部 41（含零成交），军事消费后由 39 确认。不得用整格职业人数差推断单笔成交，也不得从跟踪开关推断成功。采购按世界隔离：ACTIVE 用持久化终态，独立兼容入口保留最近 256 笔确认标记，标记不能二次入账。验证 `military_historical_quota_test`、`military_mobilization_test`、`military_purchase_isolation_test`。

交战战力按 Q16 汇总，地方抵抗与编队战力同量纲。保持日损 0.8% 乘暴露比例与国家系数、会战胜方 1.5–3% 及败方 4–8% 的基础规则；末端的不足一人部分由世界种子、规范边、结算日和独立的攻守/日损/会战键取样，不强制至少伤亡一人，不依赖遍历或运行耗时。会战损失不能超过扣除日损后的参战人数，无抵抗的接触不抽会战。守军只参加其绑定的接战，后来抵达的空闲守军按规范边序认领。按参战人数最大余数分摊编队损失，平局按代际句柄；批次内按人数最大余数，平局按批次索引。交战累计损失以实际移除为准，占领者必须是出发格存活的参战编队。验证见 `military_core_small_engagement_selftest.inc`、`military_core_loss_rounding_selftest.inc`。

战损不能先返驻再扣交战格人口。31 的 `payload1=1` 只按编队代际句柄扣在队人员，签名必须为 -1，`payload2=41`；0 仅返驻幸存者。部分损失保留共用余额，最后一人离世时遗产由原所属国通过同步资产事务接收，禁止按战损格所有者归属。整档预检与原生 MILB 包装版本必须一起变更。

货物验收读取 `supply_network.batches`，不能以维护缺口替代实付在途。取消或缩减训练后余货按原商品留在交付地，同国后续训练领用合格库存后才向市场采购差额。退回当地库存不算返还市场。恢复先校验批次身份、训练商品与品质、库存键及实物恒等式，再整体安装。跨进程长跑必须冻结脚本和二进制的同一版本。

军团履历按结算日保留最近 30 日非空记录；归队只计实际会合，伤亡按交战前编队归属，工资按国家及编队代际句柄匹配成功实收。PKMI v11 §27 `CRP2` 拒绝模板历史、越界日期、逆序或重复日、负数与空行。战备按在队人数加权；未确认交接、缺员或既有路线不能到会合地时不报满编日期。显示层不得为预报新寻路、以定额估价替代实收，或因逐日更新清空表单。

人员申请由军事侧按 POD 请求号、原始操作码取经济内部 41；只有当前世界、已提交、剩余来源片段为零的结果才可结算。30、31 在经济周期内按来源逐段回填实际人数，周期外同步结算；32 整团合并取来源实员，33 取实际拆出人数，6 负人口按实际扣减记正数。零实绩是终态，不是待处理。39 只确认对应类别，不能提前释放未交齐的记录。未发布的 MILB v6 拒绝缺失、越界、复用的人员请求号；ECP2 只在周期边界保存，不接受半笔调动。独立入口的 64 个近期成功键归世界持有，不允许在线程上跨世界复用。

逐日检查 `last_daily_report` 中 `settled_embarked`、`settled_disembarked`、`settled_lane_transfers`（内部转移）与 `settled_recruits`、`settled_discharges`、`settled_casualties`（外部增减）。它们是全局经济实绩，不等同于某国当日名册差，也不证明所有损失都已成功投递。原生 `runtime_economy_pod_self_test` 覆盖交错多族群争用、零实绩、拆并和随行现金，真实工作区回归 `military_corps_personnel_test`。

## 军事现金回执与审计

军事 D+1 `SPEND_CASH` 的现有 reserve/collect 适配器是现金中性的：reserve 扣国库，
collect 将同额加回国库，不能因回执非零就登记 Economy `explicit_money_burn`。
维护、工资和采购按实际终端回执登记，不能把在途订单当作已支出。审计窗口外已完成的资产变化也不能直接搬成下一
epoch 的 mint/burn；先判断 opening snapshot 是否已包含该变化。回归运行
`tests/economy/military_deferred_cash_conservation_test.gd`，同时验证真实待回执行恢复、
防重、后续经济结算与三项守恒；只观察军事回执成功不足以证明账目正确。

## 军事补给与库存边界

`supply_flow.reasons` 以需求单位按战线和类别拆分，合计必须等于 `remaining`。原因只有三种：`disconnected` 补给线中断、`funds` 军费不足、`market` 市场缺货。不得拿多日储备当单日需求。此诊断不分配货权。`supply_network` 为当日发布报告，只含 `inventory`、`batches`、`deliveries`，前端不根据价格、库存或建筑自行推定短缺。`inventory` 按千分之一实物记账，未结订单、在途与持有各自独立，市场意向不得计作实供。受阻和延误是互斥的在途子集，过期 ETA 不得当作未来承诺。

指挥跳转须按本国发布中的战争与持久战线双键匹配，不按地名或数组下标选择。行军天数只按当前条件预估，与实际移动共享每日预算及结余上限。

`front.set_objective`（MCMD57）仅在本方活跃战线的对侧接触中选取地标，-1 清除。目标不是路径，固守与撤回优先，有限推进只影响本地接触排序，全面推进优先寻找可达己方集结点。分裂时按可达实员、目标、距离、几何关联度、稳定编号排序；合并保留主身份的有效目标。PKMI v11 §28 同时保存双方目标与结果提示，国家视图只发布本方，界面不得另查敌方内陆状态。

战报延续数据在 PKMI v11 §28 战线行的日志子格式 v1。两期各 14 个日历日，最多 28 条，按日严格递增并进入状态哈希。补员只计算实际抵达归队的人员，伤亡只计行军与交战阶段本线在编部队的伤亡登记，不能把整支解散、调防、退驻或战斗预估算成伤亡。控制只计相应双方实际交战移交，不含条约。期末实员、加权组织度取最后样本，口粮日均仅含有需求日。无样本显示缺记录，不能当满额。分合只由相同 ID 继承；整场战争的最近纪要不能充作单线统计。

`military_prepare_briefing` 只写入待发布副本。每条现役战线、每一方至多一条编制与一条日需告警；无军团、口粮实供为零严重，已派无实员或不足半编、其他日需不满为警告。只统计已派遣实员，不代表已抵达。严重先展示，断开接触、解除条件即消失。刷新合并间隔内点击需复核当前国家、战争、战线及告警类型，不能触发命令或暂停。

地图以观察国隔离 `corps_map` 和 `front_map`；观察国切换或帧失效时丢弃私有列、选择和拾取。军团用 64 位 ID，成员 CSR 在旧棋子绘制上限之前校验；普通地图按位置和任务用紧凑军旗替换成员棋子，军事地图保留详细军团牌。`corps_map` 追加按人数加权的 `morale_q16` 与按成员句柄索引的 `routes`、`scouting_areas`、`scouting_targets`，仅从观察国同一不可变发布帧提取。选中时绘制任务范围和目标，军事地图可同时查看各军团的行军路线。缩放、选择、面板跳转不发送模拟指令。

观察国 `logistics_map` 复用调度阶段的区域归属和真实设施容量；运力分子为调度时原占用加本轮分配，区别于日末 `network.occupied`。虚线为设施归属，实线仅表示同国在途起讫关系，不表示路径。`supply_flow.daily_need/fulfilled` 是消耗阶段各战线按类统计的当日需求与满足，不用采购、发运或三日平滑补给率替代；无日需不显示百分比。展示摘要不进入 PKMI。

按本国可通行陆路连通域聚合申请，仓库各自持有实物、载运投入和空余仓容。最近仓仅用于设施归属，不能遮蔽其他可达仓库。先保一日口粮，再按优先级和缺口加权，逐级按战线、军团、持有者结算整数余量。`supply_flow` 为本方当日净申请，不含上日已承诺份额；仓库实发不等于军团实到。单因完整解释的缺口仅显示一次；多因或部分解释保留总额与归因。折叠库存和运单时仍须展示跨页断路与延误批数。交战进度属于局部攻方，战线只统计交战接触占比，不用任何一边的攻方进度表示整线位移。

## 分期赔款

一个战争同时只有一份分期计划。一次性赔偿只用战争号；分期在来源高 32 位记录含当前期的剩余期数。国家实收回执到达前保持未决，禁止按申请额冲账或发下一笔；无现金则当期全额逾期。最后一期同样判违约，累计逾期严格大于三期才撕毁停战。战后总结从发布副本展示下一期、未决和逾期，不把约定总额减已付直接称作逾期。PKMI v11 第 13 节 `REP2` 校验战争双方、金额与期数，整档安装前与 MILB 待处理项逐笔配对。验证 `military_core_selftest_section_war_peace_save.inc`、`military_campaign_summary_test`。

## 军事战报与受阻信息

`war_events`、`fronts`、`engagements` 必须来自同一国家发布帧。事件入环时写入 `war_id`，同日合并按世界、战争、事件类型、格与双方区分；合并刷新 ID 后按序分页。选定战争后再截断，不通过当前外交关系猜测历史事件归属。`order_blockers` 记录决策时的保障、口粮、组织度和士气缺口及恢复值，页面不以当日晚些时候的消耗结果重判。

## 军团、模板与整档边界

训练人数按驻地、国家和来源兵种预留；计算计划后结构时从来源扣除、向目标计入，实兵以完成和转移回执为准。部队槽位销毁前，库存必须先交接给存续方或卸回当前位置；交接不是退货，不得产生退款或重复记账。

封口指令先按已发布的战线身份生效。归属变化或断联宽限期推进时，在军团行动前按当天已提交归属匹配接替战线；脱离本线的旧接战不得继续占领。战后再同步当天控制权变化。接触重建先按规范边序把同战争相邻边并入较小根，再将临时边索引改写为正向/反向分量编号；旧边每端的六条边按分量去重，每端同向原边计 4，其余共同端点计 1。线程临时表仅当次有效，写过的双向边在匹配后清空，不作为续演状态。不得把同一顶点的不同战争合并。

PKMI v11 第 28 节持久化战线。实体边仅存宣战方实际控制侧，渲染发布双方向，国家帧发布规范单方向；`front_edge_ids` 必须与战争、边和动态双方对齐。不可从区名、主权颜色、数组下标推导身份。`front_side_a/b` 在交战时表示本段攻守方，进度 255 时表示有向边两侧控制方。指挥页按战争过滤，长期指令按参战方隔离。整团命令通过 `corps.assign_front`、`corps.recall` 和 `front.set_order`，不得直接给成员发移动命令。验证 `military_core_front_selftest.inc`、`military_map_pick_test.gd`、`military_front_publication_test.gd`。

`policy.set_reserve` 的 `count` 为 0–3，选择目录 `reserve_days` 中严格递增的四项之一。新开局默认第二档，保障期是采购目标，不是免费库存。`reserve_coverage` 是当日消耗后、就地征用前按种类统计的只读派生数据，不计待回执和在途量；冷载未再次日结时空数组不是满供给。战线 `uncovered` 只对当事方的有效接触判定；`merged_from` 记录与主线指令冲突的来源，重新下达本侧指令后清除。

正式入口使用军团和战线指挥，禁止 `scout.create`。旧档独立探路人员保留 `army.explore/stop/station` 兼容入口，返驻以经济回执为准。`test.scout.create` 与 `test.army.*` 仅供无界面编辑器运行 `res://tests/` 下的底层回归脚本，不接收玩家流水号。

民兵兵种、军团/模板创建（含空编）与本地民兵征集均受石器时代科技 `tech.military.war_bands`（战团组织）门控；该科技直接挂在 `tech.early_knowledge_institution`（思考）下，无地形或资源发现条件。未掌握该科技时，前台隐藏民兵配置并禁用军团/模板保存，原生拒绝建团、建模板与本地征募，即使地块已存在继承兵营也不征募民兵；空闲跳过日同步已提交国家科技解锁位，避免科技完成当日被旧摘要误拒。掌握 `tech.military.war_bands` 后，无本国兵营且未排定兵营建设时，已开启征召并有民兵定额的实体军团可在本国控制的首都征集本地民兵（AI 本地首团遵循同一科技门控并在尚未建成或排定兵营时启用）。全国上限取目录中最小正兵营容量与「所有未撤编军团民兵定额之和 + 1 留守」的较小者；扣除全军现员后再按国家目标、可用人口、留存底线和征召率计算。派往前线不腾出额度。模板、暂停驻地、被占或无首都不可招募；没有首都用 -1，不能默认为 0 号格。首都来自同一已提交国家帧。征集沿用经济转职、军团交接和付费补给，不生成永久岗位、训练设施、免费库存或额外科技。`local_muster_limit` 只用于动员页展示，不入档；各国兵营列表和兵额仅统计本国领地。

`corps.create/template/edit/remove` 通过玩家命令封口，`other` 为复制源或编辑目标，`int_pairs` 按兵种索引严格递增、人数为正；名称最多 48 个 Unicode 标量。军团与模板共享递增身份，复制后定额独立，不能把定额记为人员。UI 使用国家发布帧的 `corps` / `corps_templates`，不把受理回执当成已生效。军事 2.0 只支持新开局：PKMI v11 第 27 节为必备名册；整档先核验 MILB、核心版本、节边界和 MDJ1，原生临时对象校验通过才安装。国家末格割让与注销必须同批；不得对已转入军事库存的采购再扣国库。

## 军事预算份额与季节地形重推

后台保存总预算、军饷、维持和采购四项份额。季节仅改变地表覆盖时，`MilitaryFacade.set_terrain()`
向原生提交新地表数据，原生保留已生效的军事政策。地图形状或邻居表变化时才重置地图相关状态。
`tests/runtime/military_index_continuation_test.gd` 执行原生军务自检，覆盖同拓扑地表重推和 PKMI
读档后的预算一致性。

## 科技详情栏效果优先级

详情卡的 `DetailBlock` 顺序固定为：摘要 →【掌握后效果】→ 进度条 → 事实条（时代/领域/研究成本/
路线）→【研究条件】→ 前置 → 后继 → 应用 → 按钮。效果块必须排在进度条、事实条和条件区之前：
后期科技的条件区能顶到十几行（时代门槛 + 每条前置 + 每条研究路线），效果被推到滚动之外就是
玩家说的「压在后面」。摘要行保留作「一眼扫完」的合并行，但它和逐条效果必须走
`technology_network_presentation` 同一个格式化口径（`modifier_delta_fraction`：认 `operation`
乘算、`_bp` 基点量纲、`_add` 绝对加量），详情卡不许自己再写一份 `value * 100`——那样会与摘要行
自相矛盾（例如地主「+40000%」、训练时长「+90%」）。定向回归
`tests/technology/technology_detail_card_effect_priority_test.gd` 与
`tests/technology/technology_effect_text_units_test.gd`。

科技卡片从公开目录读取按结构化效果生成的摘要。摘要和详情共用中文名称解析，商品、建筑、职业
和资源名称取自内容目录，地理产出效果同时标明适用地理与产业。

## 科技前置

科技前置修改只写 `data/technology/technology_network.json`，同步知识基础、前置理由和静态连线；
开局赠送的生存技能除外，正式研究须依赖早期知识机构。资源或发展信号不能绕过这一基础，
也不能替代取样工具、用火、窑烧、繁育等不可替代知识；新增硬边后保留原有时代与稳定 ID，
只按真实前置做最小拓扑重排，不能以时代标签充当普通科技的统一研究锁。
运行 `tests/technology/technology_knowledge_foundation_test.gd` 验证铁矿辨识、露头煤辨识和市场制度的
锁定及入队；权威与内容身份规则见 [科技运行时](../cpp-dots-runtime/technology-tree-runtime.md)。
全树知识闭包、静态连线及玉米实践领域回归运行
`python tools/technology_tree/test_prerequisite_foundations.py`。

## 科技内容节奏审计（2026-11-08）

新建或再平衡科技解锁前，先阅读 `docs/architecture/design.md` 和本指南，明确目录仍归 `technology_network.json`、建筑/物资/自然资源仍归各自 Profile，科技路线只负责研究资格，建筑完整门槛由直接科技与 `required_technology_tags` 合并而成。不要以应用交汇卡、目录标注时代或软投入伪造硬解锁。

全量审计使用 `Project/project-keynes/tools/technology_tree/rebalance_content_pacing.py`，审查416个稳定科技ID与459建筑、167物资、31自然资源的绑定和理论生产闭包；完整逐项决策及变化前后时代计数见 `Project/project-keynes/tools/technology_tree/technology_content_pacing_audit.md` 与 `content_pacing_revision.json`。本轮石器/农耕研究从75/67调整到56/51，王国/帝国为57/43；没有加入运行时时代锁或新的运行时信号。

核查顺序：Godot `build_technology_network_authoring.gd` 规范化；`run_content_pacing_checks.py` 串行运行 design、binding、closure、construction、industry、catalog、research、activation、application 测试；运行离线9个负例测试；成功后用 `--refresh-manifest` 刷新稳定目录指纹，生成并 `--check` 科技树报告。每次修改科技绑定后都重做全量闭包；逐时代同代假设不足以证明直接先修祖先可达。

## 部队指挥 UI（2026-11-10）

预览草稿归 `PlayerController`，命令仍走军事 facade；`MilitaryDossier` 固定指挥区通过
`GameUIManager.update_military_arm_order` 事件更新。move/area 确认前重验路径，失败保留草稿；
探路草稿只生成中心 + 半径的 `cells`，不调用 `preview_path()`，中心不可直达仍可提交。每日只写值，
同身份刷新不重建节点。交互与验证边界见 `docs/ui/military-army-controls.md`。

军事 UI 的显示层改动保持同一边界：主军事卷宗、地块军事页、部队/战线档案只读
`MilitaryViewModel` / `CellInspectorViewModel`；地图工具条只切换 `MilitaryMapLayers` 的
单层可见性，不直接查询或写入 MilitaryCore。按钮使用语义纸贴图标、44px 以上热区和显式
焦点链；训练行只展示目标兵种、人数、进度和剩余天数，不把“源自某职业”当成玩家决策字段。

地图军事视觉也只在表现层扩展：部队纸旗、交战纸章和 frontier grain 位图由
`MilitaryArmyTokenLayer` / `MilitaryBattleLayer` / `MilitaryFrontLayer` /
`MilitaryOccupationLayer` 的 shader 消费，不改变快照字段、军事状态、迷雾判定或存档。
真实渲染必须用 `military_formation_map_visual_harness.gd` 验证；仅通过 headless 不代表 shader
在图形后端可用。

## 军需市场需求（2026-11-08）

军事缺货预测走 Military intent 17 → Economy opcode 36 的既有 D+1 命令桥。每批先 reset 再按真实 SKU/市场格写入缺口；不要伪造销售、消费、财政扣款或库存。Economy 在 epoch 冻结时核对国家句柄、归属与可用国库资金，扣除其他公共采购承诺，并按 10 天窗口折算到通用采购需求。最新快照复用已保存/哈希的 pending command 队列，派生日需求缓存不入档，不增加保存 schema。验证入口：`tests/runtime/military_procurement_demand_test.gd`、`military_procurement_pod_test.gd`。

## 库存命令与结算审计

OwnedState 已应用的 ADD_STOCK / REMOVE_STOCK 命令，在经济侧接回结果时必须通知
`audit_touch_market_lane`，再保留原有显式增减记账。通知只登记变化位置，不重新写库存或
再次计算成交量；同一轮同一位置去重。两轮之间的库存修改也必须进入下一轮期初总量，
不能在清空当轮计数后丢失。`economy_runtime_command_audit_tests.cpp` 使用真实命令应用与
结果接回路径检查闲置期、活动期、限量移除、下一轮与恢复后的派生状态。

## 主线程服务完成与工作线程唤醒

`complete_main_boundary_service` 清除自身请求位时持有工作线程等待使用的
`_control_mutex`，释放锁后通知。原子位操作不能替代这一互斥约束：完成操作若插进
“检查条件”与“进入等待”之间，通知会丢失。Trigger 和 Ideology 各清自己的位，重复完成
无副作用。Trigger 的界面侧队列为空且没有延期交付时，轮询不用抢经济日锁。资源、军事和
Trigger 收尾都完成后，主线程先用原请求日期重试已排队的 Ideology 刷新，再确认当天收尾。
正常帧继续服务尚未完成的请求。架构检查抽取生产唤醒方法验证线程交错，收尾重试由
`tests/runtime/ideology_day_continuation_test.gd` 验证。

分域洋流任务先从 `get_climate_physics_commit_info()` 取得已安装快照的地图标识、格数、日期和版本。
需要开始一轮绘制时才调用 `get_climate_physics_read_view()`，核对两次读取的提交身份，再校验绘制所需数组。
风场和洋流切片沿用同一份数组，最后一片之后才统一提交。`OceanCurrentsJob` 管理绘制轮次，
`MapBaker` 管理这份数组、待提交的像素和地图的像素索引。换图或更换来源时丢弃未提交的像素。
快照的地图或格数不匹配时保留上一次显示，恢复匹配后可在同一季重画。版本或数组的开画校验失败时，
保留已显示的结果和季节刷新位置。验证入口是
`tests/runtime/ocean_currents_visual_query_test.gd`。

## 地图显示更新

`WorldRuntimeHost.publication_reader` 决定何时领取已发布的批次。零间隔表示每个处理帧检查。
固定间隔使用单调时钟，迟到时一次读取积累的结果，下次检查继续沿原定时间。年报和军事状态也在到期时检查。
普通面板首次刷新前保留开局或存档日期。普通面板和地图分别记录待显示的日期。
领取日记录时安装气候、视野与界面共用的地块分类。原生显示桥为贴图保留最近已领取的一份只读发布，
前台积累上次贴图应用后所有变化格、分类格及整图标记。只带日期的批次保留原有待显示内容。
帧预算允许更新时，显示桥先核对本局地图、日期、提交编号和格数，再复制生态贴图专用的过渡年龄
和上日活力。连续推迟贴图期间继续领取日记录和回执。宿主负责连接帧信号、发布贴图和记录耗时。
合并后用已安装的最新气候、视野、风场和分类数据编码，提交前一张与最新一张天气图，
天气表和云影共用该批风图。每日地图数据必须为每格提供过渡年龄和上日活力。
读取失败会返回具体原因，例如日期、提交编号或格数不匹配、贴图列长度错误、分配缓冲区失败。
宿主在首次失败时记录日期和原因，保留当前贴图和待处理数据，下次可提交时按整图重画。
暂停日期期间也能恢复，普通面板继续显示已领取的日期。
玩家场景在独立的 `MapViewport` 中绘制地图，窗口叠加最近一次画出的地图和原尺寸界面。
`draw_enabled` 控制地图出图，`ui_refresh_enabled` 控制普通面板接收合并更新。两者默认开启。
国家面板和顶栏状态的定时刷新也遵守界面开关。暂停刷新时积累变化，恢复后即使游戏日期没动也能更新。
地图窗口拥有最近画出的视野、选格坐标和日期，随换局解除绑定。宿主通过信号通知领取日期和贴图提交结果。
地图图层判断可见范围前先同步相机和窗口尺寸。画面落后时，地块面板先显示所点击的位置，相应画面画出后才读取详细资料。
换局、读档和关闭都丢弃上一个世界的待显示数据和缓存画面。同一世界重启执行器时保留积压，
用日期判定地图发布先后，并使用与该日期一起交付的编号取数。

桌面和移动设备的 30 / 60 帧档使用实际生效的上限，自适应档随现有设置在两者之间切换。
绘制间隔连续超出档位时，地图更新逐步拉开到每四帧一次。帧内已用时间和最近贴图开销
共同决定本帧是否可以应用，预留一成帧时间。每三次按时绘制缩短一帧间距。
跟随屏幕和不限档由原有同步设置控制。
视野实际变化时优先提交贴图，并在同次绘制前刷新边界、建筑情报及标签。
保存通过宿主的视野同步入口，在采集建筑情报前处理已发布的视野变化。

### 无界面性能记录

`tests/game/headless_perf_record.gd` 从 `simulation_day_records` 导出逐日 CSV，
每个结算日写一行。`commit_interval_ms` 由连续两日的后台提交时刻相减得出，
包括两次提交之间的等待。零预热时第 1 天没有前一日的提交时刻，因此该格留空。
逐日文件的 `t_sus_ms` 留空，因为后台发布记录没有逐日的前台 SUS 样本。
同目录的 `publications_*.csv` 保留实际读取批次的前台耗时与当时的运行诊断，
缺少完整前台样本的批次仍记录最后结算日及其版本号，未测耗时留空。逐日统计只使用结算日文件。
需要逐阶段耗时时可用性能工具的 `full` 档记录后台分段耗时。

性能结果声明 `recorder_method`。有预热的运行使用后台提交时刻计算吞吐率，零预热运行
使用从开跑到前台收到最后一日的时长。改变计时边界或样本定义时更新方法标识。
`tools/perf/perf_change_check.py` 只对同一记录方法计算性能差异，并单独校验逐日结果。
未声明方法的旧脚本通过文件内容判断是否相同。

回归入口 `tests/game/perf_recorder_publication_test.gd` 让第 6、7 天在同一批交付，
固定检查第 6 至 55 天都有一行。

## 海拔和风向专题图

`WorldRuntimeOverlay` 合并刷新请求，并在原有间隔到期后检查当前图。海拔图读 `MapData` 的海拔列，
风向图读风的两个方向分量和风速。原生显示桥保留上次贴图对应的数组引用和内容标记。
海拔在地图绑定和原生整列写回时登记内容标记。气候在已有的逐格校验中登记最终风值的标记，
并在三列都写回后一起发布。同一组值即使分属不同求解或写回也有相同标记。
图层到期时只比对固定数量的数组存储和标记。脚本直接编辑或替换数组后，旧标记会因存储
不同而失效。没有原生显示桥、列形状不符，或存储已变而缺少可比标记时，沿用原刷新路径，
诊断记录 `inputs_unavailable`。

切换图层、地图或显示资源，或者格子编号、索引贴图的绑定、输出尺寸或纹理有效性发生变化时，
重新生成共享纹理。跳过刷新时保留当前纹理和统计。读档从新会话第一次打开的图层开始建立基准，
内容标记和贴图检查均属于显示，存档与模拟摘要不包含它们。其他专题图继续按原有刷新规则处理。

## 开拓适宜度专题图

在地图工具栏「地理与气候」选择「开拓适宜度」。图层读取已发布的温度、湿度、植被健康度、海拔和视野，使用与地块勘察相同的展示评分。只给当前可见、可通行的无主陆地着色，已探索但不在当前视野内的地块保持透明。实际可派遣性、路线和筹备信息仍来自后台报价。

## 资源视觉的变化通知与逐帧工作

`MapData.resource_visual_inputs_changed(flags, cells)` 在数据数组安装后发布；空 `cells` 表示整图。`BANDS=1` 对应资源储量、生物占领和适生区，`CLIMATE=2` 对应温度、湿度、积雪和活力记忆，`GEOMETRY=4` 对应水陆和海拔。原生 slot→MapData 发布统一经过 `resource_visual_publication.h`；原生及脚本视野只通知新可见格，生成/GM 的生物占领发布也通知。通知只入队，接收者在下一帧读取完整批次，不在发布调用中采样。

`resource_visual_work_queue.gd` 合并整图请求并保留扫描位置，扫描中再次发布会安排补扫；稀疏变化去重，连续稀疏变化仍给整图扫描四分之一的取项机会。初始化、配置、视野模式或资源记忆替换安排一次完整扫描，扫描结束后无变化不再采样。隐藏格不读现值，再次可见时补采；气候独立发布只刷新已有记忆的气候值，不重建 51 项丰度，也不触发实例重建。

## 大图每日计算与地表绘制

- 陆地与水面的覆盖网格用每行连续的小块组成矩形。保留原分类、边缘外扩、
  边界裁切与环绕副本，三角形统计取实际生成数量。
- 使用解析格界的迷雾层在提交绘制前跳过被完全遮住的地表。先判断整屏，再检查
  镜头内的地图块。判断读取与迷雾贴图同批发布的知识度字节，把扭曲、相邻格混合
  和屏幕取样范围计入。剩下的区域各合成一份陆地和水面网格，利用原来的材质与
  绘制顺序；画面范围或视野更新时，在当帧提交新的绘制区域。用
  `tests/rendering/terrain_draw_coverage_test.gd` 验证覆盖范围，再在真实图形
  环境对照雾边、横向环绕、移动镜头和视野揭开的首帧。
- 同一遮挡判断覆盖雾层下方的植被、资源道具和建筑批次。植被和建筑在上传时记录实例的位置
  和尺寸，绘制前把叶片缩放、投影外伸、屋顶和地面贴花计入。资源道具复用引擎的
  绘制范围，透镜放大的徽章保留。只有本帧在
  画面内的整个范围被不透明雾挡住才跳过该批次。地被和建筑底图用同一批可见矩形
  裁剪绘制范围，保留原材质、贴图坐标和绘制顺序。图层自身的可见状态、细节档和
  实例数据由原图层继续维护。定向测试见 `tests/rendering/detail_fog_culling_test.gd`。

- 资源恢复先按输入顺序加入有经济活动的格子，再按当天荒地批次的步长递增访问。已处理日和本日步数仍由每格的日历游标决定，只有资源发布成功才记日。
- 宿主完整验证日输入，再把数组移入只读队列。逐日计划核对这份输入的日期和版本，读档重启用同样验证过的帧重建队列。校验仍拒绝非有限值、非法邻接及水路环。水路的每条下游路径只需证明一次。`runtime_climate_input_hash.cpp` 按 64 位字归并现有参与校验的数组，含数组长度和末尾字节。后台和独立重算走同一摘要定义，CLM2 的状态校验由 ClimateStore 负责。
- 同一轮中相同纬度复用日照和昼长计算。天气邻接几何按坐标、邻接和环绕宽度的精确值复用。空气输送、天气场与大尺度天气推进只分配互不重叠的格子，等一轮结果齐全才开始下一步。
- 后台天气求解使用冻结的温度、位置与边界计算热赤道。启用物理环流时优先使用后台当日的场，其他情况下保留原脚本采样的温度来源与计算精度。物理场以只读数据随日提交发布，风轨迹只在日期和输入版本相符时复用。CLM2 继续保存完整物理状态。
- 纯地形或纯地貌的标签在每次冻结时按类别预先求值。其他标签按实际需要采样，线程按完整的 64 位标签组分工，所有组算完再按原顺序合计国家结果。测试覆盖值归到同一份输入，格子级覆盖仍在写入标签时应用。日末按请求的指标编号汇总，每格的主产商品供所有相邻格复用。资源等数值列按块比较，仍以原来的连续变化段登记。
- 地表贴图制作按横坐标复用环绕噪声的位置。高度计算可分行，各行写入独立区域，全部行完成后才计算河流和海岸并交付贴图。
- 地形主 shader 共用同一像素的次生地块资料，供迷雾、陆地和水面使用。半分辨率迷雾只在对应纹理可见时更新。画面验证覆盖迷雾早退、远近缩放和陆水分开绘制。

`ResourceVisualLayer.prepare_frame` 与 `drain_one_upload` 合用 `ResourceVisualProfile.frame_budget_ms`（默认 0.8 ms）。原有 observation/build 各自预算仍为上限；只为本帧真实到期的纹理上传预留时间，预算用完保留游标/队列。构建在样式之间、五个批次打包之间可续接；单次 GPU 上传不可中断。地表、记忆和几何上传按轮次取得机会，各自频率上限与几何批次 FIFO 不变，持续到期的地表不能饿死几何。性能验收仍为每帧 prepare+upload 的 p95 ≤1 ms，并核对固定帧数内的实际完工量。

样式选择、密度、位置、实例内容和画质规则不变。固定目录的类型、形态和默认优先级在配置时整理；profile 标量与嵌套覆盖每个同步片段重读，非空覆盖先复制小数组，不污染共用目录。候选分数有限且互不相等时用数值排序；精确同分、NaN 或 Inf 保留原排序算法及其取舍。

丰度观察的字段名、生物位、适生区及参考储量在配置时整理成只读列，重新配置必须全部
清空重建；实际储量数组只在同步观察调用内借用，隐藏地块仍不读现值。

`NativeResourceVisualBuilder` 仅计算样式选择和单样式布局，输入为值和数组，不持有地图、
世界、节点或回调。`resource_visual_native_slice.gd` 在单个同步构建片段内创建它，大数组
引用随片段结束释放，跨帧只留原单格进度。向量与数学内置函数走引擎同源运算，标量保持
原逐步舍入，整数哈希显式回绕；最终实例浮点数组按字节对照。扩展缺失、旧版或自定义
输入不受支持时仍走完整 GDScript 算法；原生入口拒绝前不得部分追加输出。

[像素归属表交接](../cpp-dots-runtime/computation-pipelines.md)由 `WorldData` 负责。Web 烘焙时优先复用原生的 32 位像素索引和逐格对象引用。查询行数使用 `pixel_lookup_size()`，直接读取 `pixel_to_cell_lookup` 会展开对象表。风场、洋流与海陆覆盖按只读索引消费；非标准编号回到原有对象路径。

Web 只对原生 `run_bake_latitude_field_pass` 产生的行内恒定纬度场按行保留首个 F32。气候带叠层用 `latitude_pixels_per_value` 将格子首像素映射到对应行。若纬度场改为随横坐标变化，须同步停用按行压缩。Web 默认导出排除两张实验树冠图集，启用 `forest_canopy_prototype_enabled` 前要同时移除 Web 预设的两项 `forest_canopy_*_tiles.png` 过滤并更新导出测试。缺任一图集时保留常规植被层。

桌面 Web 的建筑主体、地面贴花和远景共用首次光照合成。加载器在已有相机等待帧前调用 `prepare_web_lighting()`，仅对有效的 Web 共享光照输入发起一次绘制。绘制回调检查当前代次后才能发布。普通隐藏地图保持暂停。绑定有效纹理时启用 `PK_BUILDING_SHARED_ONLY`，解绑则恢复本地地平线计算。移动 Web 仍走原有低档路径。验证时检查实际链接程序和光照发布时序，首次材质创建日志可能记录尚未绘制的备用变体。测试入口为 `building_light_variants_test.gd`、`building_light_pixel_test.gd` 与 `world_lighting_field_test.gd`，后两项 GPU 验证使用 `gl_compatibility`。

Web 的原生逐格像素反向索引使用 `flat_px_indices_arr`，按格保存起止区间和写时复制快照。只判断有无数据用 `has_cell_pixel_lists()`，气候带取格子首像素用 `first_cell_pixel(cell)`。读 `cell_pixel_lists` 会一次性展开所有独立数组，随后由该字典承接旧接口的编辑。预热每个 Canvas 程序等 `RenderingServer.frame_post_draw` 再换项，验证时对照预热前后真实 GL 链接顺序和运行期首次绘制，不能仅检查源码标签。

Web 连续编号的地图通过 `compact_owner_slots()` 共享只读像素索引，-1 表示空。对象表退役后仍保留数值快照。
`gi_owner_columns()` 按像素中心采样，缓存随重烘、失效和尺寸变化更新。资源采样有 biome 时跳过归属列。
兼容接口 `WorldData.pixel_owner_indices/pixel_owner_present` 首次读写时一起展开，每像素额外 9 字节，
此后两列为准，不入存档。null 像素与非 null 但编号无效的对象必须区分；原 biome
数据优先级不变。整数组替换自动使数值列失效；显式原地修改像素对象表或对象 index 时须
调用 `invalidate_pixel_owner_snapshot()`，直到重烘后才恢复原生路径。生产路径仅在三处
烘焙发布点写表，其余只读；不能声称能自动检测任意 Array 原地改写。

`resource_visual_chunk_inputs.gd` 在现有相机遍历中统计当前区域首次未知的可见格。只在
该区域输入齐备后创建新构建任务，不越过相机/全局上限顺序，不等待整张地图。取出观察
任务时先完成计数再检查隐藏，避免中途隐藏留下永久等待；已知隐藏记忆立即可用。
切换视角不取消已有任务，重配、恢复与 GM 边界重建派生计数，持续变化仍沿用公平重做队列。

构建中再次变化只合并重做请求，允许已完成前缀继续；每轮按当前相机顺序处理尚未做过的脏块，避免一个持续变化块独占构建。第一批安装时推进该块的已发布版本（即使是空批），后续拒绝比它旧的批，接受同版本其余批。隐藏格仍不采集现值，几何只读取已观察的记忆；上传轮次不放开迷雾显示约束。

验证入口为 `tests/economy/resource_visual_layer_test.gd`、`resource_ground_cover_test.gd`、`resource_visual_update_test.gd`、`resource_visual_perf_test.gd`（常规及 `--large`）；更新测试检查完整实例数组、记忆/地表纹理、空闲停止、定点变化、隐藏/重新可见及恢复。`resource_visual_trace.gd` 可原样放进改前与改后目录，输出六个变化阶段的完整实例/样式/记忆/纹理字节作前后对照。CPU 测试不能替代图形环境下的 shader/画面检查。
`resource_visual_native_test.gd` 对照原生与脚本的选择、占位和实例字节；
`resource_visual_observation_reference_test.gd` 对照原观察算法；
`resource_visual_chunk_inputs_test.gd` 检查初次输入就绪、隐藏和生命周期。显式 release 库
检查同时运行原生资源布局与 bounce 字节用例，普通 headless 测试默认加载的是 debug 库。

## 加载期目录准备

`LoadingCatalogContext` 只属于一次 `MapGenerator.generate` 请求，以该请求的
`LoadingFrameGate` 区分下一次生成；不向后续世界保留源编译结果。Economy、Modifier、
Effect 的同步公开入口与协作入口共用一份编译实现。协作入口在实际资源/目录行循环中
按 4 ms 工作预算让出帧，取消返回失败且不保存半成品；预算只控制完成时间，不裁掉数据。

默认资源在一次生成请求内只读，生成期间不得热改默认目录；下一次生成建立新上下文。
默认经济目录在 Effect、Modifier、Country、Economy 配置之间复用。显式 FamilyEffect /
FamilyTrait / Modifier / Effect 资源在可让帧工作开始前用 `duplicate_deep(DEEP_DUPLICATE_ALL)` 取得独立副本（含外部 .tres 子资源），并按全部保存属性建立内容键；
同一资源实例被修改后必须重新编译。默认输入与显式覆盖各有独立身份，不能仅凭实例编号
或参数为空就把不同内容视为相同。缓存仅保存成功结果，每个消费者拿到独立 Dictionary。

Effect 源 Resource 在协作构建时也使用私有副本。目录构建完成后才调用原生安装接口。
Effect 每次等待结束都检查本次请求是否取消。取消时返回 `null`，由调用方读取
`context.canceled` 并回收上下文。目录校验失败时仍由 `_reject()` 记录具体原因。
国家开局准备在开始经济配置前、协作配置返回后检查同一请求的取消状态。主动退出沿世界关闭流程回收，
配置错误日志只用于仍在进行的请求。`runtime_loading_exit_test.gd` 覆盖配置期间关闭。
同步调用方仍使用原公开 API。`loading_catalog_cooperative_test.gd` 比较同步/协作全部
目录列、Effect 扩展与显示文字，并覆盖调用方修改返回值、同实例覆盖输入修改、
开始前取消与中途取消。大型理念源资源通过 ResourceLoader 自带的异步加载入口准备，
由请求上下文保留引用，避免同一请求多次解析；不在自建线程里访问共享资源或运行时。
取消时不等待文件读取。`loading_resource_request.gd` 在引擎报告完成后取走结果并释放请求，
其临时待回收表只持加载请求，不持生成器、世界或取消闸门。暖快照六个文件也走同一回收
入口：取消或任一失败立刻拒绝整批，其余请求自行完成后回收；齐备后才发布缓存。
显示目录准备也在真实行循环中让帧，原生安装保持原来的主线程顺序。所有规则安装完成
后即释放上下文的目录产物和源资源，不把它们保留到游戏运行期。

默认 Effect 的预编译列和扩展数据一起保存在 `effect_extensions.res`。来源校验通过后，每个默认会话拿到独立副本。仅含扩展数据的旧快照、缺失或过期快照、显式规则覆盖继续使用源编译器。

原生密集地图在生成时已算出六个方向的邻接格，脚本按原有地图顺序绑定编号时可直接使用这批数据。作者地图及读档仍经通用索引入口。分块地形的下一次原生烘焙可以在上一块上传后立即开始；主线程每帧最多上传一块，上传前检查取消和地图代数。

## 运行时诊断字段与主线程抑制门（2026-11-16）

- 诊断字段必须写入。只声明 + 导出、从不赋值的计数器比没有更坏：它把「这一步没跑」伪装成事实（`cell_layer_collect_count/_rows/_ideas` 就这样误导过一轮排查）。新增诊断要么在产生它的那一步写，要么不要导出。
- 主线程域门只认 `domain_main_thread_suppressed()`。外部读 `main_thread_suppressed_domain_mask` / `authority_window_domain_mask`（启动回复、`get_runtime_thread_report()`、`thread_report`、perf snapshot）；`authoritative_domain_mask` 只回答「worker 已证明拥有哪些域」，不能回答「主线程是否该跑」。请求了却拿不到的域会静默永久丢失，`authority_window_blocker` 是它的名字。
- `drain_derived_cell_layer(day)` 必须传在建的那一天。`reset:true` + `reason:"day_changed"` 表示这次调用丢弃了别的天的折叠，`error` 是被漏掉的 step 错误。
- reconcile 失败必须落 `last_error` 并计进 `effect_reconcile_failures`；不要用局部 `std::string ignored` 接住。
- 新增导出键时不要往 `runtime_pod_protocol.h` / `native_simulation_host.h` 里加字段（两者已超 `check_size_ratchet.py` 基线），放模块自己的内部头文件，见 `world_ext_simulation_host_internal.h`。

## 固定经济游戏日、预约命令与冷启动读档

- 正式经济每天对所有存活经济地块结算一次，开局首日及新出现人口的地块也只算一天。
  生产、消费、价格与按日平滑不以本机耗时选择 1/3/5 日近似。计时与工作量估计仅供诊断。
- 规划采用配置的固定 5—15 日周期，投资采用固定 10—30 日周期并长于规划；默认 10/30 日。
  日期、地块顺序和周期位置继续保存。旧周期强制键仅用于明确的历史近似夹具，不进入正式配置。
- Country 普通操作仍排到最早尚未封好的日期；明确预约的批次设置 `preserve_effective_days`，
  不能提前。入队在同一锁内回传实际日期，GM 回执使用该日期；已封好的日期只能向后调整。
- Country worker 的领土变更仅在正式提交后进入读视图，发布游标必须连续递增。
  领土补丁失配时补齐完整归属，再由 `country_committed` 刷新视野和国界。
  详见[视野迷雾与国界线](../cpp-dots-runtime/vision-fog-and-borders.md)。
- 开局两种国家创建路径均把开局国家放在第一个稳定槽位，吞并也不重排槽位。
  PKCN16 已保存这个顺序；冷启动恢复和只读副本安装须从它重建 `starting_country_slot`，
  配置及重置须清除旧值。不能依靠曾经执行过 bootstrap 的旧对象残留内存。
- Climate ACTIVE 的普通慢层刷新由输入采集按固定游戏日期触发，周期30日时为31、61……日。
  `SeasonRefreshSystem.run_due_round_for_capture` 复用 CLM2 已保存的完成边界，采用时钟的
  `输入日+1` 约定；同日重试不能重算。调度器探测次数、帧预算和冷启动不能改变到期日。
  刷新完整完成后才采集环境；非 worker 与显式 legacy-signal 对照路径仍沿用原入口。
- 一致性验收逐日比较正式周期下全部模块、完整经济状态、收支和命令实际效果；
  冷启动恢复至少跨过规划/投资及气候慢层边界，不能只测保存后的第一天或终值。

## 季节输入日期与经济恢复周期

玩家场景在显示开局加载画面时冻结日历，正式开局从第 0 天开始。后台计算第 D 天的天气时，气温和海冰的经过天数、天气季节和慢层刷新统一使用该份输入的日历日期。普通时钟、重试、提前准备和年报补发都要先取得 D−1 日已经写回地图的气候状态。新世界按实际地图种子生成年度气候变化，读档从保存的随机状态继续。

后台负责整日结算时，音乐和剧情在当天提交后读取事件。每个订阅者都能读取同一份已完成的事件记录，按各自读到的编号确认进度。读取期间其他日期可以继续发布，已借出的记录须保留到最后一个读者用完。

自动时钟按帧继续当天未算完的物种更新。手动按日推进时，同一次调用须用原日期和输入完成全部地块，再允许提交下一天，确保地图物种分布和国家获得科研线索的日期一致。

无画面会话在 100 倍及以上快进时缩短主线程休眠间隔，以便及时处理每日结果。暂停、降速和结束会话时释放这项设置。测速按实际提交的连续游戏日计时，逐日校验另跑，避免把校验本身的开销算入快进速度。

待发送的输入保留原日期。帧处理先接收已提交结果，再重试该输入。原生宿主用等待方的锁发布输入队列和日期，避免后台错过唤醒。`worker_time_input_wait_us` 保留原来的合计，环境输入为空、输入已到后的日尾等待、日内输入重试分别记在 `worker_time_environment_wait_us`、`worker_time_main_tail_wait_us` 和 `worker_time_input_retry_wait_us`。输入和日尾同时未准备好时，先记作环境输入等待。

后台气候的海域编号和海岸缓存按邻接及海陆分类判断是否有效。同类地形互换仍用实际地形运行气候计算；读档与依赖变化时可重建。经济储量的已提交副本按发布游标检查发生写入的数据页，独立维护其他读取游标，仍按原字节顺序生成存档和校验值。

完整后台会话的地图显示每个模拟日更新生态过渡与当前和上一份天气像素。渲染器把同一帧的数据合成一次纹理发布，并在天气插值更新之前完成。帧内未上传的数据属于当前显示世界，规则与事件仍在每日提交时接收。

`WorldClock.day_changed(d)` 的普通输入采集使用 `d-1`；CLM2 的季节完成日期保持
WorldClock 日期。因此输入31对应完成日期32，并非两个日期基准。提前准备输入时，
植被重复计算的判断必须使用该输入的日期，不能读可能领先或落后的显示时钟。
跨调用完成的季节轮也必须保存同一个输入日期；未完成时阻止发布，后续继续同一天，
不能跳到下一个输入日消费旧字段。4096只是单次调用已有切片上限，不是失败次数上限；
测试用有限4100次续算验证可继续、完成后不再启动同一轮。真正不收敛仍应停留并报告，
不靠任意重试次数或带旧数据推进来掩盖。

规划和投资周期及相位是存档模拟状态。profile 为新世界提供初始值，读档以保存值为准，
确保相同存档得到相同继续结果；调整现有世界须另设计明确的迁移或玩法命令。生产、消费、
价格逐日是固定计算规则，正常格式存档的市场周期为1，不受 profile 的慢周期更改影响。
PKEC62/63容忍仅用于直接分段解码的结构兼容检查，不代表历史PKSV可读；正式ECP2只收63。

Country `preserve_effective_days` 表示逐条保留提供的日期，并不让整批共享一个日期；
未指定的行打包为0，按入队边界移到最早可执行日。混排验证在
`country_late_command_reschedule_test.gd`；Country-only 不推进经济轮次的检查在财政续算用例。
`cell_tier` / `cell_next_review_day` 目前保留为存档及诊断列，不再决定每日结算参与范围；
删除每日维护需另做存档和状态摘要迁移，不在此轮改变。

## 地图绘制中的共享计算

水面、迷雾和天气各自管理一张用于显示的数值纹理。共用的 `render_data_table.gd` 在独立画布中绘制一次，调用者按输入变化刷新。只有回归测试需要把结果读回 CPU。

- 水波查找表初次分配或重新挂入场景时填满三页。之后一次绘制只覆盖周期变化的一页或连续两页，固定页保留原值。水面从同一张纹理取角点，按当前时间算波形与斜率。移动低档与纹理数量受限的水面程序直接计算角点。
- 迷雾每 0.25 个云形演变秒预先算好前后两个时刻，绘制时连续混合。切到最低档会释放纹理。半分辨率迷雾把数值纹理挂在实际使用它的子视口内。地表材质启用浓雾遮挡时，迷雾必须完全盖住它省略的像素。
- 天气在 `WorldData` 发布天气或切换地图时准备两份相邻数据。天气类型取当前值，风先解码为带方向的分量，再混合空间与时间。兼容模式沿用直接取值。
- 陆地保留三格底色，细纹取主材质，在两种材质交界处渐淡。植被复用已经选出的树冠轮廓，并让同株云影在顶点间过渡。建筑在顶点读取同栋共用的雨雪、可见状态与夜灯，地形光照仍按像素计算。

比较性能时固定镜头、动画时间、分辨率和各项画质。把水波换周期、天气发布和云雾更新计入帧时间。主要回归入口为 `tests/rendering/render_data_tables_test.gd`、`tests/world/fog_cell_field_test.gd` 和 `tests/world/vegetation_pixel_normal_render_test.gd`。

## 贴图导入形态与运行时读取

导出包只带**导入产物**，不带已导入文件的源文本，而且 `export_presets.cfg` 的
`include_filter` 对已导入文件无效（实测：给 `shaders/compute/*.glsl` 加了过滤器，导出日志里
仍然只有 `.glsl.import`，源文件没进包）。所以：

- 运行时读 `res://…` 文本前，先确认该扩展名没有 importer。`.json` / `.txt` / `.gdshader`
  这类没有 importer 的文件会按原样打包；`.glsl` 有 glsl importer（产出 `RDShaderFile`），
  源文本不打包。
- 计算着色器走 `load()` 拿导入后的 `RDShaderFile.get_spirv()`；需要现场编译时才回退到
  `FileAccess.get_file_as_string`（仅编辑器/未导入环境可用）。现实现见
  `scripts/rendering/visual_tile_horizon_baker.gd::_create_shader_bundle`。
- 纸贴图集按 VRAM 压缩导入（`compress/mode=1`），任何 `Image.convert/resize/blend_rect`
  之前必须 `is_compressed() → decompress()`，否则 release 下图层被静默丢弃。现实现见
  `scripts/ui/icon_catalog.gd::_paper_building_texture`。
- 用 `MultiMesh` 打包 instance buffer 的临时对象也必须先赋 `.mesh` 再设 `instance_count`，
  否则引擎每次都报 `multimesh->mesh.is_null()`。现实现见
  `scripts/rendering/shrub/chunk_refresh.gd` 的 GDScript fallback 路径。

## 电脑和手机画质设置

- 主菜单与暂停菜单共用 `GraphicsQualityOptions`。预设位于
  `graphics_quality_settings.gd`，单项修改从当前预设复制显示值并切到自定义。
  `GameSettings` 保存预设及自定义选项到 `user://settings.cfg`，用同一份解析结果
  应用帧率上限。地图贴图烘焙仍读取原预设，地图清晰度单独决定陆地/水面绘制尺寸。
- 地图清晰度低于 100% 时，`terrain_render_scale.gd` 只缩放陆地和水面平面，
  合成图放回地图原绘制位置。选区与地图标记按地图区域的原始分辨率绘制，相机和普通界面留在窗口。切回
  100% 归还两个平面；水面材质重建后也放入当前绘制目标。渲染验证使用
  `tests/rendering/terrain_render_scale_test.gd`，检查图层顺序、缩放、平移和调整窗口。
- 半屏浓雾按地表最终显示在主画布上的位置裁剪。低清晰度地表额外保留线性放大可能采到的一圈像素。地被和建筑底图复用同一组可见区域。水波和迷雾各自的数值纹理跟随使用它的绘制节点，切换清晰度时会在新视口里先于地表或雾层更新。
- 迷雾清晰度、天气表现、植被与点缀密度、水面、云影分别由各渲染层应用；
  关闭云影仍保留天气云的风场输入。Web 端通过 `DCFeatureFlags.is_mobile_web()`
  区分 PC 浏览器与移动浏览器：PC-Web 默认启用最高画质（`PK_WEB_PC_HIGH`、1024 地面材质、
  全量植被层与桌面散布预算、建筑/军队/商队投影阴影、原生 HiDPI 上限 2.0× 及 UI 缩放补偿）
  并开放完整自定义画质选项；移动浏览器维持低画质默认与 DPR=1。切档与平台分流验证入口为
  `tests/game/game_settings_service_test.gd`、`tests/rendering/cloud_weather_quality_test.gd`
  和 `tests/rendering/web_pc_quality_policy_test.gd`。

- 画质/省电开关只能关**动画与强度**，不能关**静态数据**。`has_flow_tex` 是静态河网的总闸
  （height 贴图 B 通道 = 河流 SDF；`scals.g = has_flow_tex ? height.b : 0`），只能由
  `RendererMaterialPublish.flow_channel_ready()` 按「height 就绪 + flow_buffer 覆盖全图」
  判定；`DCFeatureFlags.water_flowmap_enabled()`（移动端默认关）只允许影响流速蠕动与海洋
  环流漂移。同类开关接入共享通道前，先确认该通道的**所有消费者**只是装饰动画。回归入口：
  `tests/rendering/terrain_river_flow_gate_test.gd`。

- 雨雪幕按当前天气类型的绘制标记及插值后的强度判断是否完全透明。雾和闪电按
  各自的阈值跳过；雨雪在低强度时仍可能有可见贡献，保留原形状计算。两个项目的
  雨雪 Shader 一起更新。高档水面的细碎闪光随屏幕上尺寸平滑淡出，保留较宽的反光。

## 玩家可见时间文案（2026-11-19）

时间点与时长是两种口径，不要混用。

- 时间点（结算日、完工日、抵达日、创立日、信号首次记录日、停战与冷却到期日、事件与史册日期）
  一律走 `WorldClock.date_text_for_day(day, days_per_year)`；有时钟引用就传
  `clock.days_per_year()`，没有时钟的 view model 与 AI 提示词按默认 365 天换算。输出固定为
  `1年2月14日`；日索引是 0 起（第 0 日 = `1年1月1日`），不要把已加过 1 的显示日再传进去。
- 顶栏、GM 面板、年鉴这类已经拿到年/月/日字段的地方直接格式化成 `%d年%d月%d日`，不要再各写
  一套日索引换算；新增面板优先接 `WorldClock.date_text_for_day`。
- 时长保留 `N 日`：已战、剩余、工期、近 N 日、可支撑 N 日、N 日后触发。为了去掉“第”把时长
  改写成日期会读成错误的时间点；战争计数写成「已战 N 日」，不写「第 N 日」。
- 事件弹窗与史册的 `date_text` 由 `scripts/narrative/narrative_calendar.gd` 转交 WorldClock；
  无时钟路径也按默认年长换算，不再退回「第 N 日」。
- 回归入口：`tests/ui/player_top_bar_fit_test.gd`（顶栏日期不裁字）、
  `tests/ui/hud_status_card_test.gd` 与 `tests/economy/economy_dossier_view_model_test.gd`
  （结算日文案）、`tests/game/narrative_event_runtime_test.gd`（事件日期）。

## 近景地块告警与人口页

地图批次和单格人口快照共用原生阶层满意度聚合，按本格各政治阶层的人数加权，
以最低阶层的综合满意度判定告警。人口页可见时，地图同格的「阶层不满」取面板已呈现
的 `class_discontent`，并显示该人口快照的本地结算日。退出人口页后，地图保留同格较新的
阶层结果，直到收到更新代次的地图批次。地图批次按格拒绝回退，天气告警独立刷新。

悬停和点选共用浮标命中与视野检查。PlayerController 以浮标归属选格，议和、军令和军务
拾取优先级沿用正式会话。回归入口为 `cell_situation_snapshot_test.gd`、
`cell_situation_layer_test.gd` 和 `cell_situation_worker_test.gd`。

## 故障诊断基建（2026-11-19）

改动任何 `fail()` / `error = "..."` / 诊断上报前，先读这一节。台账是唯一真相，
代码是它的实现，不是反过来。

- **新增或改名一个 error 字符串 = 先登记台账**。`gdext/src/**/*.cpp` 里任何
  `error = "..."` / `fail("...")` / `set_restore_rejected_reason("...")` 都会被
  `tools/ci/check_fault_taxonomy.py --strict` 扫到；未登记就红。补登记用
  `--bootstrap-missing`（只增不改，先以 `kind=unknown` 入库），再人工补
  `kind/stage/witness/playbook`，最后 `--write-doc` 重生成 `docs/runtime/invariants.md`。
  **不要**靠放宽正则或加白名单前缀绕过。
- `kind=fatal` 的条目必须在 `gdext/src/fault_taxonomy.h` 里有 assert_id 绑定，
  `--check-cpp-ids` 会核。ID（`INV-<MODULE>-<NNNN>`）永不复用；合并断言时保留
  `status=retired` 的墓碑。
- `fatal_context_report()` 的 `witness` 只放 POD 标量，字段名与台账 `witness` schema
  一一对应。既有扁平键（`investment_row` / `construction_row` / `investment_legs`）
  是旧日志与旧 fixture 的契约，**只增不改**。
- `.pkinc` 是诊断产物：不进 PKEC/PKSV、不参与状态哈希、不可当存档加载。
  格式契约见 `docs/runtime/incident-bundle-schema.md`；生产者
  `scripts/game/incident_bundle.gd` + `incident_cell_slice.gd`（拆两文件是因为单文件
  会顶到 size ratchet 的 800 行上限），消费者 `tools/ci/inspect_incident.py` 与
  `tests/runtime/incident_replay.gd`。
- **现场里拿不到的字段如实记 `missing:`，不许造数**。当前如实记 missing 的有
  `commands.structural/ledger`、`pending_construction` 的物料需求、`hashes.economy_state_hash`、
  `hashes.ledger_hash`、`world.formal_start`。要给它们补数据，先在对应模块的 facade 上加
  薄包装（不要在 `scripts/game` 直调别的模块的原生绑定，`check_script_native_access` 会拦）。
- 全量 PKEC 现场**按需**：默认只写 `.pkinc`；要全量用 `PK_FORENSICS_FULL=1` 或调用方
  传 `extra.full_snapshot=true`（GM 手动导出走这条）。别再把「每次 fatal 一份 40 MB」
  写回默认路径。
- 重放的 `reproduced` 判据是「同一 reason + witness 关键字段逐一相等」。被排除的字段
  必须出现在 `uncompared` 里可审计；不许为了让自己绿而扩大排除列表。
- 提交前核验：`.\tools\ci\verify.ps1 -Quick`（static，约 20 s）。它里面有两条 `known-red`
  是本轮之前的既有漂移（`check_cpp_deps.py` / `check_size_ratchet.py`），`-Strict` 下才判失败；
  新引入的失败不许塞进 known-red。
- `tools/ci` 里读源码的脚本一律显式 `encoding="utf-8"`。中文 Windows 的 locale 默认是 GBK，
  不写编码就会在 UTF-8 源码上抛 `UnicodeDecodeError`（`check_module_contracts.py` 与
  `check_cpp_deps.py` 就是这么坏的，本轮已修）。
- `kind=fatal` 是**有硬性条件的登记**：`witness` 非空且值只能是 i32/i64/f64/bool/str，
  `playbook` ≥3 步且每步非空，`stage`/`owner` 非空；缺一项 `--strict` 就退出 1 并点名
  （`INV-XXX-0001 (reason): 缺什么`）。无历史豁免、无白名单，2026-11-19 起对每一条新登记生效。
- `--review` 是**审阅清单，不是门禁**：列出 `kind=unknown` 但名字像停机点的条目
  （含 `_fatal`/`_drift`/`_mismatch`/`_violat`/`_rejected`/`_must`/`_invalid`），给首次出现的
  `文件:行` 并按文件分组计数；它不参与 `--strict`、不改退出码。列表长是正常的，别为好看调窄。
- **抓不到的限制（如实记账）**：`--bootstrap-missing` 只会写 `kind=unknown`，所以"该标 fatal
  却标成 unknown"这条门禁看不见；也不做启发式猜测兜底——猜错会逼人瞎标，比诚实的 unknown 更贵。

## 地图悬停展板与地名层（2026-11-20）

改 `scripts/rendering/settlement_label_layer.gd`、`scripts/ui/cell_board*.gd`、
`scenes/ui/cell_board.tscn`、`CellHoverCard` 或任何「悬停某格显示什么」的功能时看这节。

- **指针语义只有一处**：`CellHoverCard` 的 `hover_cell_changed(cell_index)`（-1 = 无）是唯一
  的悬停格广播源。它已经处理了指针静止、速度抑制、指针是否落在 UI 上、相机平移/缩放、
  暂停、触摸、安全区与迷雾可见性。新增消费者只许订阅这条信号，不许自己再读
  `get_mouse_position()` 或复判这六件事——两套判定一定会互相打脸（卡片退场、纸签还在）。
- **停稳门槛分两级，第二级只负责压住一次往返**：地名纸签跟着卡片走（130ms 静止）；
  左侧展板在收到同一条悬停信号时就用 `CellBoardViewModel.prefetch()` 预约三份原生
  per-cell 快照（人口 / 市场 / 组织度），再等 `CellBoard.DWELL_SEC`（30ms）让这趟往返落地——
  不是等门槛到点才发第一次查询，那会把一次往返整段叠在延迟上。展板缓存键是 `cell:day`，
  命中时（同一格回访、刚看过的邻居格）直接出表，不再等 dwell。改这两个数之前先跑
  `tests/probes/hover_board_latency_probe.gd` 量一遍，并同步 `tests/ui/cell_board_test.gd`
  的「停稳即预约」「回访命中缓存」两条用例。
- **原生 read-view 是有限资源**：每个 `(query, cell)` 订阅占一条，上限 128 条、TTL 5s。
  逐格 hover 都去查会把它打满，进而拖慢经济线程。所以：只对已定居格查、按 `cell:day`
  缓存、未就绪时按 `pending` 重试而不是拿旧值冒充当日，订阅只发生在悬停卡停稳之后
  （`prefetch` 与 `build` 用的是同一组 key），扫图不会开表。
  新增 per-cell 读数接入展板前先确认它在 read-view 里、并且能容忍 `ok=false / busy=true`。
- **入场第一帧就要可读**：`UIAnimation.fade_slide_in()` 的 `from_alpha` 让纸面从
  `CellBoard.SLIDE_IN_ALPHA`(0.6) 落定到 1，两张表不再逐张淡入；从 0 淡入的那一段会被
  读成「展板还没出来」，即使渲染管线本身没慢。
- **地名 LOD 的口径**：繁荣等级就是人口档（2 乡村 / 3 小镇 / 4 县城 / 5 城市 / 6 都市），
  所以「远看只显示少数几个」与「远看只显示大城」是同一件事。缩放阈值四档被
  `tests/country/settlement_label_layer_test.gd` 锁住；要改档位就同时改测试与本节。
  首都通过 `set_player_capital_cell()` 豁免筛选，由
  `world_runtime_visual_adapter._player_capital_cell()` 从
  `country_facade.snapshot(handle)["capital_cell"]` 读取。标签绑定和每次模拟日提交各推一次，不进每帧路径。迁都后地名纸签跟着新首都走。
- **环向地图只画一份拷贝**：`nearest_display_world` 取最近拷贝后不要再叠加 ±period 的
  第二份，否则接缝上会出现两枚同名纸签（曾真实出现）。
- **展板内容不外溢**：纸片用 `PKPaperPopup`，内容放内层 `MarginContainer` 留出撕纸边的位置；
  绝不用 `add_theme_stylebox_override("panel", ...)` 覆盖——那会把撕纸边顶成圆角纯色板。
  表头写列名不写标题，空表整张纸片不渲染，行数按可用高度三段压缩（5 行 → 3 行 → 只留市价）。
- **展板展示口径（归类总览，2026-12-06）**：展板不展示单品物资与单职业明细，而是按
  `GoodCategoryTable`（`data/ui/good_categories.tres`，5+1 大类；`knowledge` 不在展板占行）
  汇总物资大类的供需净差（正负百分数 + 中轴双向平衡条，有效供给含 `offered_supply_ema + trade_import_ema`，
  内部单品严重短缺触发告警色）与加权物价偏离（相对成本锚的正负百分数），并按
  `SocialStrataTable`（`data/ui/social_strata.tres`）的严格父级大类汇总人口（人均存款/收入、
  人口加权生活水平与满意度、组织度取组内最高 `stage` 不稀释），两张表均按当地体量与异常度动态排序。
  国民经济卷宗的「阶层民生」与「市场」页共用同一份大类映射表。
- **展板可覆盖左侧工具栏**：展板靠 HUD 左边缘放置，不沿用地图安全区的工具栏横向留白；
  物资与阶层纸面宽 520、正文 18px，列宽与图标一起放大。垂直方向仍避开顶栏和底栏，
  可用高度不足 650 时阶层压到三行，不足 510 时只留物资；不通过整体缩小文字适配。
- **展板与图例工具栏互斥**：`game_ui/overlays.gd` 订阅展板实际 `visibility_changed`，
  调用 `MapOverlayToolbar.set_board_obscured()`。展板入场时工具栏纸片用 `UIAnimation`
  在 120ms 内淡出并立即禁用整棵子树的鼠标交互；展板 130ms 退场完成后才启动 180ms 恢复淡入。
  减少动效时立即切换，快速重入取消旧退场，暂停期间动画仍完成。不改工具栏根节点的可见性，
  避免覆盖派遣等工作区的显隐控制；保留当前分类和地图图层请求。
  回归入口：`tests/ui/cell_board_toolbar_transition_test.gd` 与带渲染的
  `tests/ui/cell_board_screenshot_qa.gd`。
- **悬停物种**：`CellHoverViewModel` 经 `CellInspectorViewModel.local_species_badges()` 复用地理档案的
  `bio_occupancy_bits_arr`、物种目录和玩家已完成科技识别规则，不把资源储量当成物种占据。
  图标集中在 `IconCatalog` 的 `bio.*` 语义映射；缺少专用动物位图时复用动物图标并配物种名称。
  卡片资源下方按图标与名称的自然宽度紧排全部已识别物种，放不下时换行，空集合整行隐藏；
  槽位复用，卡片高度、阴影、
  屏幕边缘翻转及展板避让随实际行数调整，不新增悬停查询或模拟写入。
- **数据口径**：市价表的五类物资是「五个角色各挑一个还没被选走的物资」，不是「同一物资
  重复五次」；未解锁物资（`good_technology_available == 0`）与本地尚无价格的物资不参与。
  民情表的影响力 = `population + owner_employed × opinion_owner_influence_weight(2)
  + funds / opinion_funds_per_influence(1000000)`，与理念系统同源；组织度按职业读，
  缺失时留空轨道，不写 0%。

## 物种出现保底（2026-11-20）

每个 `bio.*` 物种默认仍按目录包络（气候、湿度、海拔、植被掩码、地貌标志、载体资源）播种。播种结果里
`occupied=0` 的物种会走保底阶梯（`scripts/geography/map_generation/bio_occupancy_guarantee.gd`，
在融合 boot pass 与逐段 bootstrap 两条生成路径后都会检查）：逐级放宽只对该物种生效的播种输入，并向
原生 `run_bio_seed_pass` 重发请求，顺序固定为 ① 去掉植被掩码 ② 去掉地貌标志（河湖/湿地/高地/干旱等）
③ 去掉载体资源 ④ 气候带放宽到 persist 容差内（温度/湿度 0.11、海拔 0.075，必须小于
`gdext/src/world_ext_bio.cpp` 的 `kPersistClimateMargin = 0.12`）⑤ 气候全放开（`map_extremes`）。
被放宽的物种同时把 `fill_keep` 收到 ≤0.08、`max_cost` 收到 ≤3，只留小片残存种群。
小图上生态行会（食物/放牧/纤维/特产）仍可能把格位占满，此时最后一步 `manual_relict` 直接按
“离该物种气候中心最近、且未达每格 3 物种上限”的陆地格补一格，只放宽行会互斥、不突破格位上限。

保底残存格可能落在目录气候带外，而每日 pass 的 `persist_ok` 会按目录边界剔除植株。因此
`_bio_occupancy_base_knobs()` 建缓存时调用 `realize_bounds()`：把每个物种的气候边界放宽到覆盖它
**实际占领格**的气候值（纯函数于占领位集 + 地图气候数组，同存档在任何会话重算结果相同）。保底播种
成功后作废 knobs 缓存并重置原生 configure，使生成当次与读档后的日推进使用同一份地图本地边界，
读档前后逐日行为一致。日常推进的植被/地貌标志/载体仍用目录定义，扩散仍受原规则约束；阶梯只改播种
请求，已播上的物种结果不变。

日志新增 `[bio-occupancy]   relax <signal> level=<id>` 与
`[bio-occupancy] guarantee attempts=N relaxed=N by_level={...} unplaceable=[...]`。
`unplaceable` 只应出现在地图完全不含该物种气候带的极端世界（例如没有任何河流/湿地的全干旱图上的芦苇）；
正常 earth_like 世界不应出现。

回归：`tests/world/bio_coverage_guarantee_test.gd` 在 10×8（玩家可选最小尺寸）与 14×10 上断言
每个物种至少一格、单格不超过三个物种、保底残存格连续三日 persist 后仍在、同 seed 两次生成逐字节一致；
`tests/world/bio_guarantee_ladder_test.gd` 用假的 `run_seed` 回调覆盖“只放宽失败物种、原 knobs 不被污染、
阶梯用尽时报告 unplaceable”的纯逻辑。

## 天气场分类与降水频率（2026-11-20）

围绕「降水极其频繁」的治理，天气场的四个环节改了口径并在生产 profile 里标定。
改动的入口全部在 `gdext/src/runtime_climate_pass_math.h` / `runtime_climate_passes_weather.cpp`
与 GDScript 镜像 `scripts/weather/{field_solver_physics,field_solver,feedback,weather_system}.gd`。

### 1. `convergence` 是「有符号净流入」，不是「风向一致度」

旧实现是半波整流均值 `mean_d max(0, cos(self→nb, wind_nb))`：六角格 6 个等间隔方向上
它恒在 0.29–1.25，**与风场有没有辐合无关** —— 均匀流（零辐散）实测读 0.3333。
证据与回归：`tests/world/weather_convergence_metric_test.gd`（均匀风必须读 0、辐合中心 1.0、辐散中心 0）。

新口径（`wf_wind_convergence_net_idx_{xy,cached}`）：

```
w_d     = clamp(|v_nb| / 1.2, 0, 1.25)
inflow  = Σ_d max(0,  cos_in_d) · w_d
outflow = Σ_d max(0, -cos_in_d) · w_d
conv    = clamp((inflow - outflow) / (inflow + outflow), 0, 1)
```

均匀流 ⇒ 0；辐合中心 ⇒ 1；辐散 ⇒ 钳 0。**没有引入 gain 系数**（`weather_convergence_gain`
仍是 dead，别拿它当缩放）；分布整体左移：p50 0.376 → **0.016**、p90 0.537 → 0.458、p95 0.612 → 0.636。

口径由 `PK_CLIMATE_CONVERGENCE_LEGACY` 选择：未设置 = net（生产默认）；`1` = 旧口径（仅诊断回退）。
解析在 knob 构造处完成（`weather_convergence_metric_from_switch`），进 kernel 的只有
`WeatherFieldKnobs.convergence_metric`，保证 slice / thread / native-daily 同口径。

**四份镜像必须同步**：`wf_wind_convergence_net_idx_xy`、`wf_wind_convergence_net_idx_cached`、
`field_solver_physics.gd::wind_convergence_for_cell`、`::wind_convergence_idx`。
注意 GDScript 的 legacy 分支**刻意保留**了旧缺陷（没有 speed 权重），只有 net 分支与 C++ 对齐；
这个镜像差异在退役 legacy 时消失。

### 2. 六个消费者阈值按新分位标定

net 的 p50 只有 0.016，旧阈值是按 0.376 的假基线定的 —— 不重标定会让「锋生门几乎永远关着、
海面释放门永远为 0」，真实辐合完全传不出去。现行值：

| 消费者 | 现值 | 依据 |
|---|---|---|
| `frontal_convergence = smoothstep(a,b,conv)` | **(0.02, 0.46)** | 新 p50 处闭合、p90 处全开 |
| `drv_cv = (conv−c)/d`（海面释放门） | **(0.02, 0.44)** | (p50, p90−p50) |
| `strat_drive += conv*k` | **0.70** | 保持旧 p90 处贡献 0.60×0.537/0.458 |
| `river_forcing_proxy` / `up_forcing_proxy` | **0.76** | 同比归一 |
| `dynamic_forcing = conv*0.65` | **0.76** | 同上 |
| `wf_apply_frontal_convergence_boost_idx::CONVERGENCE_THRESHOLD` | **0.64** | 新 p95 |

这些是**物理常数**，两种口径共用；W9 退役 legacy 后不存在混用问题。

### 3. RAIN 判定是四项合取，不是单阈值

旧实现 `precip > 0.040`（陆）/`0.032`（水）**无条件**通过，等于「下一点就报雨」。
现在四项同时满足才算降水：

```
precip > gate && effective_cloud > mp_cloud_gate
       && precip_cloud_mass > 0.35·mp_cloud_gate && vapor > mp_vapor_gate
```

- `gate`：`ClimateProfile.weather_precip_classify_gate_land/water`（生产 **0.095 / 0.076**，
  取自新口径下陆地降水率的 p80）。改这个 profile 就能改行为，不用重编。
- `mp_cloud_gate`：**0.18（水）/ 0.10（陆）**。原 0.22/0.12 是「弱分支」的门，变硬条件后需要下调，
  否则 20% 可见云量的暖湿海面会被判无云（`weather_field_solver_test` 的 marine 用例就是这条）。
- **STORM 与 MONSOON 也必须先过 `meaningful_precip`**。否则它们的判据（`precip>0.065/0.053` + 云门）
  比 RAIN 更松，会出现「RAIN 2.6% / MONSOON 13.8%」的排序倒挂。

分类口径用 `weather_target_type`（分类器原始输出）；`weather_type` 要过类型过渡状态机，
headless 短窗口里会停在 prev，不能拿来当验收读数。

### 4. 温度距平是分类输入，与 distribute 的温度扰动上限是两件事

- `wx->temp_anomaly = cell_temp − cell_temp_30d`（`world_ext_simulation_host_save.cpp`）。
  在此之前这条 lane 从未赋值 ⇒ 分类器距平恒 0 ⇒ DROUGHT/HEATWAVE 结构性不可达。
- `weather_classify_anomaly_cap`（**0.12**）只钳分类输入；
  `weather_temp_anomaly_cap`（**0.025**）是 distribute 阶段改温度幅度的上限。**不可互换**，
  混用会把天气对温度的扰动放大 5 倍。

### 5. 降水空间平滑与「面积 = 1/集中度」

`weather_field_precip_spatial_smooth` 现在由 `ClimateProfile` 显式下发（此前 C++ 吃默认 0.30、
GDScript 硬编码 0.30/0.09，两边从未同步）。生产保持 **0.30**。

反直觉但已被实测确认：**在硬降水率门下，平滑会压缩降水面积**（0.30→24.76%、0→32.46%），
因为它削峰摊薄、让更多格子跌回门下。不要用「关平滑」来降面积。

面积不是自由参数：`area = mean_P / P̄_rainy = 1/conc`，且 `P̄_rainy ≤ soft_cap(0.16)` ⇒
**`area ≥ mean_P / 0.16`**。任何面积目标都必须附 `ΣP / mean_P / P̄_rainy / conc / 下界` 五个数，
单独一个百分比不构成验收（`tests/world/weather_frequency_probe.gd` 会判这三条自洽性）。

另外：`soft_cap` 本身**在压缩总降水**，抬它会让雨更猛也更多（0.16→0.20 使陆地降水格 24.76%→30.80%），
不是「同量水重新分配」。

## 玩家 UI 文案精简

- 状态标题已表达结论时，tooltip 不再附同义解释；干旱、洪泛只显示状态名。
- 数值告警保留具体对象、程度及数据日期；禁用原因、后果、量程和图例语义必须保留。
- 工具栏用短标题表达用途；风向/洋流保留颜色与强度映射，不重复“显示各地区当前……”；
  军需路线、区域任务等范围含义写入标题。
- 空资源不插入“自然资源”空节；未识别资源的科技限制仍显示。条件列表不再附“完成以下条件”引导。
- 删除说明时同步收缩提示框、隐藏空注脚。地块告警按内容尺寸贴边定位，不保留固定 270px 宽度。
- 年报复制全文使用展示单位；不附重复的原始整数账目和内部缩放因子。

## 生物分布图标

生物覆盖层的条目由 `ResearchSignalCatalog.BIO_OCCUPANCY_BY_ID` 定义，图标键直接保留 `bio.*` 物种身份；具体纸贴只在 `IconCatalog` 映射。已有作物图标复用商品纸贴，动物和蚕使用 `species_01.png` 的独立裁切。禁止将具体物种统一映射到作物、牲畜或植被类别图标。缺失映射须通过 `IconCatalog.has_icon()` 发出诊断。

新增图集须在 `assets/icons/paper/manifest.json` 记录语义、裁切与参考图，以支持 `tools/art/build_paper_icon_atlases.py` 重建。回归入口为 `tests/ui/icon_catalog_audit_test.gd`，同时检查全部物种的覆盖、独立图标身份及像素重复。

- 顶栏悬停卡须单独检查 `hud_status_view_model.gd`，不能只查经济总览。统计窗口已在页头、
  净额标签中标明时，不再附“按最近 N 日折算”“多日结算不会堆在一天”等计算说明。
  有效收支无需空态脚注，未发布快照的错误原因仍保留；价格指数保留成本基准，删除加权公式。

## 战争迷雾的连续遮罩

- `PK_CELL_FIELD` 迷雾显示用连续三格权重；坐标扰动在原始格心平滑归零以保护中心状态。禁止在格心附近局部切回锐化权重，这会在连续场上形成规则斑点。涉及极地 padding 的三角形仍沿用原有锐化，避免全可见地图边缘混入未知行。
- 三角形、权重与边缘起伏分别在 `shaders/include/cell_field_overlays.gdshaderinc` 的 `pk_overlay_fog_tri`、`pk_overlay_fog_weights`、`pk_overlay_fog_edge_k` 定义，迷雾和天气门控共用。复用原两次噪声给过渡带增加凹凸，保留不规则云缘；`k<=0.05` 和全可见端不受影响，以维持遮挡证明。噪声频率由 `FogOfWarLayer.FOG_WARP_FREQ` 推送，默认 `0.010`；不新增噪声采样、纹理采样或绘制通道。
- 保留原有扭曲长度上限与地形早退强制不透明约束；不改逐格玩法视野或存档。三格候选范围不变，既有浓雾裁剪的保守范围仍适用。
- 回归：真实渲染运行 `tests/world/fog_cell_field_test.gd`、`tests/world/weather_overlay_field_test.gd`、`tests/rendering/fog_continuous_mask_test.gd`、`tests/rendering/render_data_tables_test.gd`；覆盖证明运行 `tests/rendering/terrain_draw_coverage_test.gd`。
- 连续遮罩测试接受 `-- --baseline=<旧 shader 绝对路径> --output=<输出目录>`，在固定视野、时刻、画质和分辨率下输出前后图及 ABBA 顺序的 GPU 耗时；基线必须是修改前文件，不得从修改后的着色器构造弱化版替代。

## 建筑差异化与精简

- 矿业要区分地块资源、可交易矿石和加工品。核对最早采集许可时，同时检查该阶段能否加工、直接消费或替代使用产物。采集场开采地块，冷锤工坊只采购铜矿石。建筑的直接科技和附加科技由建筑配置编译，科技树应用交集须与实际条件一致。更改矿业配方或许可后运行 `res://tests/technology/mineral_supply_chain_test.gd` 并重建加载快照。

- 同代独立建筑须提供实际原料、能源、地理或经营组织选择，或被真实系统消费的独立服务。不同名字、单纯放大岗位/配方/产量、工具品质门槛及产业链标注不能单独构成新功能。
- 只有通用科技点产出的同代知识机构合并。研究效率、贸易速度、减灾等科技 Modifier 属于已完成科技，不能当成其解锁建筑的服务；删除建筑时保留有消费者的科技效果，移除只指向已删产业家族的空目标效果，不把专属大倍率叠到所有通用科研机构。
- 地理条件必须在建筑条件字节码或本地自然资源列中实际执行，不能仅靠 `geography.*` 标签。水力设施须真实检查河流；纺织必须消费纤维，不能用土地资源直接生产布。多产品路线须比较副产物比例，不能把不同产品组合误判为单纯规模变化。
- 删除的是作者目录中的独立类型，不是研究后自动退役旧建筑。保留的早期设施继续可建可营运。精简记录中的 `absorbed_by` 表示保留的玩法路线，不是旧存档建筑别名。
- 删除前逐项核对 BuildingProfile 的同链前驱、GoodProfile 的生产许可、科技 expected/content/support bindings 和应用交汇、Modifier 家族目标、发展成就主体、Trigger selector 及开局规划。前驱应接回原有较早阶段，不可产生自环、跨链或同阶前驱。删除最后一个生产者时同步撤掉该科技对商品的生产许可；不伪造另一个建筑的直接解锁。
- `data/technology/technology_network.json` 仍是科技唯一作者源；按当前存活资源同步受影响绑定，经 `tools/technology_tree/normalize_network.gd` 重建摘要。同步稳定 ID/内容清单并运行 `tools/prebake_loading_catalogs.gd`，不只删除 `.tres` 或修改 UI。目录身份变化沿用严格存档哈希拒绝，不静默套用新目录。
- 每次增加或恢复建筑须通过 `tests/building/building_distinction_test.gd`（同代科研、配方/产品组合/岗位/地理去重、已删 ID、发展成就主体、保留科技效果），以及受影响的作物链、开局、建筑运行、每日确定性和目录加载回归。旧生成脚本不得绕过精简记录把已删类型重新加入目录。

### 地形、水面与天气材质参数归属（2026-11-30）

材质参数按三个来源盘点。world_map_material.tres 是地形艺术参数的唯一可保存来源，world_water_material.tres 是水面艺术参数的唯一可保存来源，weather_overlay_material.tres 是天气云、谷雾与内陆大气的唯一可编辑来源。CloudMaterialProfile 只保留旧存档字段兼容。MaterialCatalog.TERRAIN_PARAMETERS 和 WATER_PARAMETERS 是逐项白名单，运行时材质只从对应资源复制同名且类型一致的值。组合地形程序和独立水面程序可读取各自白名单的交集，紧凑 Web 水面只声明其 shader 实际消费的子集。

运行时输入不再作为材质资产的第二份参数。时间、天气场、天气 LUT、纹理绑定、环绕、水面动态开关和画质档位由渲染器发布，云量、降水和地面云影差异由 WeatherProfile 与云影场发布。重复消费者字段在 Material Studio 中隐藏，调参入口通过 MaterialSyncHub 校验归属、Shader 类型和有限数值后同步到所有运行材质。保存也经过同一入口，过滤 Shader 自动生成的非白名单 null 槽，避免无效入口重新出现在资源中。

全量材质目录还包含天空、迷雾、树冠、树影、植被 AO、资源、建筑、贸易和后处理。只有有艺术参数的资源显示在 Material Studio 树中。纯运行时的 GI 直射、GI Gather 和数据覆盖资源保留注册 ID 供渲染层绑定，但不再作为可调入口。可运行 `tools/ci/check_material_catalog.py` 检查每个目录资源、Shader 路径、运行时注册和 materials 目录收录状态。

资源地被和资源物体的 Profile 保留启用开关、生成预算、资源分布/尺寸和生命周期设置。旧的 Shader 参数属性以隐藏存储形式保留，兼容已有 profile 资源，但不再作为调参入口。Material Studio 中的地表植物覆盖与动物痕迹参数从 `resource_ground_cover_material.tres` 读取，资源节点与动物参数从 `resource_impostor_material.tres` 读取，Profile 刷新不会覆盖材质源。画质档位仍只调整采样次数和运行路径。

## 行政区划交互、两级调税与地图悬停动效

- 行政区划名额在 Country 日计划校验命令前按已提交时代和执行器 Modifier 视图重算，AI 同日使用相同加成。区划列表和选址预览读取 Country 发布的有效上限。仅运行 Country 的测试宿主没有 Modifier 视图时沿用捕获的名额。
- AI 分配地块和命令校验共用 `country_district_policy.h`，按相同快照的零基时代索引、治理半径加成和通水能力判断可达性。拒绝回执立即撤销界面暂存的操作。页面隐藏时合并刷新请求，重新显示时按已发布数据刷新。

- **命令与数据归属**：行政区划权威由 Country 域持有（PKCN v17），支持设治（`COMMAND_ADD_ADMIN_DISTRICT = 29`）、撤治（`COMMAND_REMOVE_ADMIN_DISTRICT = 30`，首都直辖区受保护）、原子迁治（`COMMAND_MOVE_ADMIN_DISTRICT = 35`，保留原 `district_id`、`tax_policy_id` 与 `name_override`，无需先撤再建）、改名（`COMMAND_RENAME_ADMIN_DISTRICT = 36`，自定义名 UTF-8 字节数在 UI 网关限制 `< 64`、C++ 网关限制 `< RUNTIME_COUNTRY_DISPLAY_NAME_CAPACITY`）与区划税率策略（`31..34` 及单项恢复全国默认 `COMMAND_CLEAR_DISTRICT_TAX_DEFAULT = 37`）。所有从 C++ 返回 Godot 的 `name_override` 必须经 `String::utf8()` 解码。
- **两级调税与跨面板闭环**：政务区划工作区（`AdminDistrictsWorkspace`）和右侧地块检查器区划卡（`InspectorDistrictCard`）均提供五税种就地粗调抽屉（滑条、`±1%`/`±5%` 步进、单项恢复全国默认）以及跳转经济税务页细调单品覆盖的入口；从区划入口跳转经济卷宗时显示「← 政务区划」一键返回并恢复原选中区划。所有新增 UI 控件必须在 `.tscn` 场景中声明，禁止在 `scripts/ui/` 运行时 `Control.new()`。
- **统一图着色与外国省界压暗**：地图叠加层（`OverlayMode.MODE.ADMIN_DISTRICTS`）、政务区划列表、地块详情卡与经济地方税总览共用 `AdminDistrictPalette` 16 色剪纸水彩调色板与确定性贪心邻接图着色（相邻同国区划不同色）。在 `ADMIN_DISTRICTS` 叠加层下，本国区划保持低透明底洗以透出地形纹理，外国区划与省界在常态下大幅压暗并降饱和，仅当鼠标悬停于外国已探索区划时由 `DistrictHoverLayer` 淡显其原色、抬升轮廓与「国名 · 区名」横幅。
- **地图自解释、不设色标图例**：`ADMIN_DISTRICTS` 的区名纸签色点、治所印章、省界、散地斜纹、外国压暗与悬停抬升共同承担识别，图例不展示 16 色动态图着色的伪静态色块，也不显示旧「金星=治所」提示；图层开关与退出仍归 `MapOverlayToolbar`。其他需要数值色带或离散分类的叠加层继续使用 `OverlayLegend`。
- **侧停遮罩与全模式地图悬停双层动效**：`CountryPanel.set_docked(true)` 侧停选址/迁治时必须隐藏 `$Scrim` 并将根节点设为 `MOUSE_FILTER_IGNORE`，严禁遮挡左侧地图输入，同时注册 `UIScreenStack` 以支持 ESC 逐级退回。`DistrictHoverLayer`（`z_index = 8`，位于 `FogOfWarLayer` `z_index = 12` 之下以严格服从迷雾遮罩）在任意可见陆地格悬停时同步渲染当前六角格双线描边与所属行政区划整块剪纸向上抬升（`1.028×` 围绕重心微放大 + 底部投影）；尊重 `UIAnimation.reduced_motion()`。
- **必跑验证**：`tests/country/country_admin_district_test.gd`、`tests/economy/economy_shared_market_test.gd`、`tests/ui/admin_district_ui_flow_test.gd`、`tests/ui/ui_scene_structure_test.gd`、`tests/ui/tax_control_optimization_test.gd`、`tests/game/player_command_authority_test.gd`、`tools/ci/check_world_ext_bindings.py`、`tools/ci/check_script_native_access.py`、`tools/ci/check_save_contracts.py`。

## 宏观经济就地调控、智能左图右卷与科技禀赋罗盘

- **智能半屏停靠（`CountryDockRoutes` / `CountryPanel` / `GameHudLayout`）**：`CountryPanel` 默认全屏打开，仅在玩家点击「定位 / 地图分布 / 设治」或主动点击顶栏「对照地图」按钮时进入右侧半屏停靠（`set_docked(true)`）。空间强关联工作区（`economy`、`military`、`diplomacy`、`politics` 的 `ideology` 与 `districts` 页签）提供手动停靠并在跨页切换时保留停靠态；宽幅非空间画布（`technology`、`politics` 的 `regime` 页签）隐藏手动停靠按钮并在切入时自动归还全屏（科技详情卡点击「地图对照」时仍允许临时停靠高亮目标地块）。`GameHudLayout.map_safe_area()` 在停靠期收缩右边界至 `CountryPanel.docked_offset_left()` 左侧；自动联动图层（`ADMIN_DISTRICTS` / `SATISFACTION` / `CELL_GDP`）严禁覆盖玩家手动开启的地图叠加层，并在退出停靠或关窗时干净还原。
- **经济卷宗就地调控与单格税档去噪（`DossierInlinePolicy` / `IndustryPage` / `MarketPage`）**：产业章与市场章详情卡直接内嵌当前卷宗范围（全国或指定行政区划）的单项税补步进（`-5% / 免税 / +5% / 恢复默认`，负税率即为财政补贴），统一经 `PlayerController.request_command` 提交全国或区划级覆写命令；产业章「选址营造」必须保持「首次点击检索报价并在地图高亮可建格 → 二次点击确认下单 `COMMAND_CONSTRUCTION_BUILD`」的两步确认契约，严禁单次点击静默动用国库。`InspectorPanel` 的 `population / market / buildings` 页签底部不再渲染单格默认税档（`_page_tax_editors` 为空），仅在对象详情 `operations` 子页保留单项精细税档。
- **科技领土禀赋匹配与累计乘数罗盘（`TechnologySpecializationCompass`）**：纯只读消费 `MapData`（`country_slot_arr`、`terrain_arr`、`landform_arr`、`has_river_arr`、`res_*_reserve_arr`）与已提交 `technology_states`，严禁在 UI 层改写任何科技或修正器权威状态。无地理/资源专长的通用科技不得伪造 `0 格` 标签；具备地理/气候/资源专长的科技须精确区分本国领土与外国领土（`marine_fish` 与近岸航道仅计入本国沿海陆格或相邻近岸水格），0 格匹配时禁用地图跳转并明确提示无契合领土。
- **必跑验证**：`tests/ui/macro_ergonomics_ui_test.gd`、`tests/ui/admin_district_ui_flow_test.gd`、`tests/ui/inspector_tax_interaction_test.gd`、`tests/ui/tax_control_optimization_test.gd`、`tools/ci/check_size_ratchet.py`、`tools/ci/check_script_native_access.py`、`tools/ci/check_module_map.py`。

## 手动划界(行政区划地块锁定)

- **命令与数据归属**:地块锁定是 Country 域的权威数据 `cell_district_override`(地块 → district_id,有序映射),随 PKCN v18 持久化。新增两条命令:`COMMAND_ASSIGN_CELL_TO_DISTRICT = 38`(`cell` + `aux = district_id`)与 `COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT = 39`(`cell`)。前台的 `country.admin.district.assign_cells` / `clear_cells` 由 `CountryDistrictAssignmentBatch` 拆成逐格命令,按点击顺序提交到同一生效日。
- **合法性只在后台判定,且两条命令路径共用同一份纯函数**:`gdext/src/country_admin_district_solver.cpp` 的 `admin_district_check_assignment` / `admin_district_check_release`。参考路径(`country_runtime_slice_commands_preflight_districts.inc`)与后台执行器路径(`country_core_apply_districts_cases.inc` 的 `case 38/39`)都调用它,不得各写一份。规则:地块须是己方陆地;目标区须存在且属于本国;治所(含首都治所)不可划走;须在**治理范围**内(基线 Dijkstra 覆盖,与锁定无关);须与目标区**相邻**(以有效归属判断,治所也算成员)。
- **费用是行政支出,不是转账**:每划入或解除一格从国库扣 `ADMIN_DISTRICT_BOUNDARY_CHANGE_COST`(暂定 1 万,`country_api.h`),累计到 `admin_cash_spent_total`。Economy 的货币审计经 `CountryReadView::audit_total_cash()` 与 `sample_economy_goods_audit` 把该累计加回国库现金,所以扣款当天 `money_error == 0`。`total_cash()` 的语义不变(仍是可花现金)。参考路径与后台路径都不扣除 Economy 在途预留(与既有的国家间转账口径不同,两边必须一致)。
- **锁定的生命周期**:`solve_country_admin_districts_with_overrides` 在每次重算里清理失效锁定:领土易主、目标区消失、地块成为治所、出了治理范围、不再经同区地块与治所相连(解除中间一格会连带解除只靠它相连的外围锁定,连带解除不收费)。治所迁移(`MOVE_ADMIN_DISTRICT`)直接清除该区全部锁定。AI 不产生锁定。
- **新取得主权地块自动并入最近行政区**:`CLAIM_UNOWNED_TERRITORY` 使原先无主地块成为己方主权后,若该格没有有效区划锁定且不是治所,参考路径(`country_runtime_slice_commands_preflight_apply.inc`)与后台路径(`country_core_apply_commands.cpp`)都调用 `claim_newly_owned_cell_for_country`,按与 `solve_country_admin_districts` 相同的 Dijkstra 成本、治理半径、水运/运河/河流规则和平局取较小 `district_id` 的规则,将其划入半径内最近的既有行政区。只处理本次新取得主权的地块,其余未划区地块与玩家手动释放的独立地块保持不变,也不改变手动划界与迁治的既有语义。
- **前台只读已发布帧并转发请求**:`preview_cell_assignment`(`NativeCountryRuntime`,worker 权威下读已发布快照)返回逐格的接受与拒绝原因、`legal_frontier`、连带解除、飞地、费用与可负担性;`district_boundary_brush_routes.gd` 只整理点击、请求预览、转发确认。进入方式:政务「行政区划」卡片的「调整边界」(以 `moving_district_id = -district_id` 复用规划模式的停靠、叠加层与悬停分发)。确认条 `district_boundary_bar.gd` 在地图下方;已提交的地块在次日生效前不可再选,避免重复收费。
- **存档**:PKCN v18 在区划段之后写锁定段(`u64 count`、`i64 admin_cash_spent_total`、按地块严格递增的 `(i32 cell, i32 district_id)`);读档整段校验后一次安装,`count`、乱序、重复、未知区划、负累计一律整段拒绝。v17 及更早读入时锁定为空。状态哈希仅在存在锁定或支出时才混入,无锁定的存档保持原哈希。
- **必跑验证**:`gdext/tests/country_admin_district_assignment_test.cpp`(求解器与纯函数)、`tests/country/country_district_assignment_test.gd`(参考路径)、`tests/country/country_district_assignment_worker_test.gd`(后台执行器路径)、`tests/economy/economy_shared_market_test.gd`(含行政支出守恒)、`tests/ui/district_boundary_routes_test.gd`、`tests/ui/admin_district_ui_flow_test.gd`、`tools/ci/check_world_ext_bindings.py`、`tools/ci/check_save_contracts.py`、`tools/ci/check_size_ratchet.py`。

### 国家 AI 经济预测与政策分叉

年度发展分只使用已发布记录且所有模式共用同世界同国的 RULES 开局尺度，不得按各策略自行归一化。先按国家再按世界等权，置信区间整世界配对重采样。缺失国家、缺少经济摘要或句柄变化不能当成零事件。每五日决策记录中的风险信号不能替代逐日权威灾难事件；后台阶段插桩不能替代未插桩的配对性能证据。

独立世界的分叉评估应先登记模型、训练报告、未参与该模型数据集的测试种子、日期与构建，并在采集前另存登记哈希。原模型数据目录不可追加测试分组。预烘清单哈希不能替代实际脚本及数据指纹；`src1` 之前的历史诊断不能冒充已验证的相同源版本。逐世界核对原版连续记录、正式路径 CSV 和首次改选日；窗口收益、全年发展分、风险事件率分别报告，不能用其中一个替代另一个。

训练内部交叉验证必须按完整世界隔离拟合、早停校准及探测，不用正式测试世界挑方法。分别报告强制排序、加入风险与范围限制后的改选次数，以及有事件和无事件的预测误差；同一探测世界轮换早停世界不增加独立样本数。不得仅按平均误差降低替换模型。

已有冻结训练组时，增量覆盖选样以该组真实上下界为起点，只从未参与训练的新训练世界选择有至少两个候选且能完整观察 90 日的窗口。不得用扫描推算值替代真实分叉扩大模型边界。保留原训练、验证、测试组的原始字节；核对增量组存档、规则分支及干预日、+30、+90 的连续观察。跨模型比较上线支持率时，使用同一测试种子的 SHADOW，验证 RULES 记录逐字节一致、候选目标和基准不变；只统计有选择的包时剔除单候选。HYBRID 改选后的轨迹不作相同输入对照。

AI 策略模式与国家控制模式分离。默认 RULES。SHADOW 不写入方案，HYBRID 只在同一组所有候选位于模型支持范围且收益超过验证误差门槛时改选。保持现状、原版和替代包在相同已提交观察上比较。试算用局部记忆、队列和命令；只有选中的方案可改变控制国状态，预算与合法性仍归原模块。禁止用帧耗时裁减候选、使用不可见地块或在线改权重。特征/量化语义改变必须升级模型协议及训练版本。模型身份参与存档和哈希，非空 pkai 不允许在未配置 AI 时静默丢弃。

科研候选只通过 Country 正式入列、调序和 Economy 采购意图执行。调序检查本国已发现、前置、待生效、领域与队列状态，不挤掉正在研究的里程碑；原版的追加策略不变。特征 v3 以已提交库存、购入和消耗、队首进度、候选插入/调序方式区分方案。资金可用不等于市场有货，累计进度相同也不表示每项科技获得的投入相同。逐项复核必须在准确提交日读取已发布快照，不把日后观测送入决策特征。

领土候选只用本国视野半径做 BFS，目标环只限制距离，不能扩大可见范围。原版、替代包、边界目标的邻接评分和交给经济报价的可见格必须一致。无头年测以已发布年报 ID 确认一次，不跳过年度结算；保留逐日 CSV、吞吐与守恒检查。采样选日和留一世界覆盖分析仅限训练世界，单一保持方案单独记录，不作为政策比较。联合 Huber 的差分项必须引用同一快照的原版包，只有两侧都观测的标签可用；模型选择只读验证误差，正式离线核验必须匹配训练数据与权重指纹。

PKML 特征版本 3 的共享前缀仅限同包的 `[0,120)`，逐行核对，原始推理差异行执行完整标量路径；PKML 2 的相对评分不接受混合状态包。只能复用第一层未加偏置、未舍入的点积；禁止跨国家、跨日、跨模型缓存。INT32 仅累加绝对值不超过 671088640 的乘积和，偏置须先扩为 INT64 再相加。线性模型首层即输出，不能误用 ReLU。真实候选和数值极值须与 Python 整数参考及独立 C++ 标量路径逐元素一致。

PKML 格式号与特征版本独立。格式 2 只在完整候选包上计算相对结果：先完成原始量化、舍入及饱和，再以 INT32 减去第 0 臂的同列值，最后饱和到 INT16。保持臂必须全部为零，不能误减原版索引。不能按状态行相等推断分包；不同窗口可能相同。模型文件哈希覆盖格式号，PKAI 仍校验整个模型身份。比较时须单列非保持臂误差和排序，不能靠保证保持为零宣称政策质量提高。

实验采集与配对运行须按实际桌面调试扩展路径、清单和源内容校验版本；验证面板登记后不得变更拟合或审计工具。整包差分只能比较同一快照的共同有效标签，离线排名不得用缺失值补零。训练种子留一覆盖曲线只估算采集收益，不能用扫描特征代替完整干预拟合边界、调低验证门槛或作为独立测试。

分叉以独立目录的完整 PKSV 为起点，每个干预只替换一次目标国家方案，按整世界划分数据。冷恢复跳过 bootstrap，必须在 Country configure 时传入与新局相同的地图水域掩码，再生成行政区拓扑、校验 PKCN 和发布国家观察。必须核对未读档原版时间线与分叉日已提交的国家观测和命令包；不同日期可取不同外国槽，但同一种子不可跨集合。候选排序只比较已评分项，不能将尚未预测的零初始化值作为基准。线性、Tiny、Small 都走同一回退和合法性路径。排序复核必须区分浮点离线分数、实际性格/议程加权的整数分数和风险回退后真正提交的方案；已改选分歧后的原版分叉不可用于评估该条时间线。无头日驱动必须在授予下一天之前读取前一日发布的家族邀请并检查实际命令生效日，不能在发出日授权后的轮询中决定输入。详见[训练说明](../../tools/country_ai_train/README.md)。

候选试算只在同一国家、同一次已提交观察内复用编码后的基准科研和补贴效果，不复用正式记忆、命令序号或跨日队列。补贴读取已提交的营业税覆盖而非拟议默认税率；如果以后增加跨策略依赖，必须相应改变复用条件。优化前后要对照全部候选特征、正式命令和完整预测记录，不得只看最终选择。

无头训练扫描只在调试 RULES 路径记录 `survey3`，不与单次干预、SHADOW 或 HYBRID 叠加。字段不影响后续日，不进 PKAI。扫描只能从训练世界决定分叉，不能用于拟合权重、设定风险或扩大范围。完整存档重放须逐候选比对扫描输入和基准索引，再以完整 30/90 日标签训练。每个 PKML 的支持上下界必须恰为实际训练组逐列极值，验证和测试世界不能参与选样。检查候选辨识度时只比较同一训练快照内的完整输入向量；先验证扫描与分叉逐项一致，区分输入重合、有效结果差异和决策损失，不得用目标 ID 作连续值消除重合。

科研市场仅由 Economy 在提交时汇总。供给取本国地块的科研商品日供给 EMA；可采购库存、请求与成交复用本期本国采购候选，不能读玩家视野或其他国家交易表来推断。缺观测与观测到零用 118 区分。38–44 输入只来自上次提交，不以未来采购或完成日补值。`branch3`、`survey3`、扫描包 feature_schema 3、模型特征 3 同步推进，旧轨迹仅作隔离对照。PKAW 3 必须有摘要存在位；CAD2 严格校验句柄顺序、市场字段和尾部长度，解析完成前不安装。外层校验覆盖摘要，不能只检查内层哈希。

仅在实验科研优先候选排序之前，跳过已有合格且目录成本为零的队首所在领域，不能前插或调序把它挤掉。科技是否合格由已有前置检查决定，目录零成本并非零消耗；不改变 RULES、研究结算、其他领域或预算。候选语义影响续算，内层版本进入策略哈希，拒绝 PKAI 5、6，即使外层校验正确也不得安装。

共享补贴通道只能使用相同世界、日期及完全相同非补贴行动与目标的臂对；统一为关减开，按训练世界等权拟合。拒绝跨通道权重，沿用原尺度；超出单个 INT8 的系数只能在补贴通道空闲单元内精确拆分，容量不足拒绝。即使其他通道字节不动，末层求和舍入后再减保持仍可能出现差异，必须报告同补贴率候选对的偏移。风险实验分开报告命中、误报和实际阻止的误选，不能将交叉验证的强制选择等同于原生改选，也不能把带插桩的计时当作正式通过。

撤补压力实验的高低只表示同一训练世界、同一国家两次决策前的相对压力，不能解释为绝对灾情或因果处理。每次干预各自以同一快照的保持臂为对照，不能把不同日直接当作互为反事实。用世界而非窗口计算独立样本数；30/90 日才观察到的政策可能已重新趋同，不能推断期间的政策持续时间。默认权重下生存与生活贡献下降 40.96 Q12 只是实验预警，不是严重饥荒定义，不得替代运行时误差门槛或年度安全验收。不得按结果过滤负样本。

训练探针只取决策国前一已提交日、同代的商品及建筑视图，逐日和原 RULES 轨迹比对。供给为本地报价量，需求含企业，提取量含自留；库存除以 30 日需求均值不是可生存天数，缺货只反映有资金的库存短缺，食物等价单位加权价格与收入比不是完整食篮的可负担性。建筑计划利用率、上期产能和广义生产支持不能当成实际产量或粮食补贴额。未知不填零。诊断输入只在离线副本借用保留列，禁止导出正式模型或回写存档。分叉前锁定样本与预测，后验分解保留共同标签掩码和原权重分母；正例数不能替代尾部损失及安全性评估。

补贴实验不得由单次饥饿比例直接推断原因。用训练世界的决策前输入按补贴方向、饥饿区间和收支分层，每层内世界不重复；排除混合政策、已采集和观察期不完整的窗口。只干预一次，之后仍由原策略控制，不能把终点差值解释为持续 90 天施行某政策的效果。新增验证世界只做早停、模型选择和误差校准，不得写入权重拟合样本或支持边界。归因量化误差前重建全部模型字节；区分同掩码收益、全输出评分与截断损失。

跨世界选样仅用未采过的训练种子。固定方案去除本世界贡献仍可能含选样偏差；独立评估选样算法必须先去除目标世界再重选。扫描范围不得写入 PKML，只有完整分叉的训练输入可确定上下界。覆盖不等于改选，未分叉的正预测也不等于真实收益。

训练探针只读同一提交代的视图。普通投资评审相位不代表批准或投产；首次产出日期只用于训练世界离线分层，绝不进入模型输入。调序配对要求同一国家、相隔 30 天、相同相位与目标集合。各自相对同档保持臂计差，不用跨日期的直接差值。跨构建只比同一行动的原始观测，候选轨迹另验，不能合并训练数据。

PKAW 3 内层 PKAI 7 固化开局的 Q16 宜居度数组。读档时从当前气候生成的临时值不能替代该数组。邻接表仍由世界拓扑提供；两者只在安装时计算联合哈希，日常状态哈希复用该值。恢复前验证长度、拓扑、取值、模型与状态哈希。ECP2 的采购续算块拥有已生效政策、待处理更新与下一订单序号，PKAI 恢复只重建家族偏好，不得重新排入科研采购政策。候选仅使用已通过视野与资格筛选的地块。扩张选样按同一决策内的不同目标计数，不能把税率等变化重复算作不同目标。

经济贸易的静态路网在开局和冷恢复使用同一基础地形、河流和基础植被；不得把读档日的瞬态积雪、洪水等 cover 当作初始地形，否则拓扑内容哈希改变会清除跨日贸易计划。运河等正式拓扑变化仍按原通路提交。训练组 schema 5 必须验证干预日到 +90 日原版分支与不中断 RULES 的逐日域、经济、AI、贸易规划、业主营运资金预留及近似算法冷却状态，以及 0/30/90 日完整国家记录。失败不得发布训练组或改头复用。只允许用训练世界的连续原版时间线为稀有事件分层选样；未来记录不能作为决策输入，不能拿被干预分支的结果做筛选。

PKEC72/ECP2 71：投资审核将上次已结算的同格供应商成本和产能与当期数据合并，按成本优势排序。供应商停产或消失也不代表历史报价无效。保存 `(cell, type_id, output_good)` 唯一键、结算日、代次、价格、产能及用工，校验目录产出关系和时间边界，保持遍历顺序。开新局和恢复候选不得继承另一世界的历史。不可通过按建筑编号重排投资提交来掩盖读档偏差，提交顺序影响职业转移的收入和支出分摊。

PKEC71/ECP2 70：投资稀疏筛选模式和完整核对间隔须与配置匹配；发现漏选后停用筛选的标记会影响后续建筑投资，须保存、校验、哈希并在冷恢复后继续生效。逐日分叉日志核对该标记；候选和两个观察端点相同不能代替完整窗口逐日一致。

PKEC70/ECP2 69：经济近似算法的配置、冷却和连续低剪枝期数，建筑单位投入与维护报价、本地及远程启动需求都影响下次计算，进入经济恢复校验和哈希。启动需求仅保存有效键及余量，保留遍历顺序，重建远程分组和本地稀疏索引，不保存临时戳。存档测试须跨越下一个真实经济周期核对状态哈希，而非只比较恢复瞬间。市场合并等追踪列缩容后，增量哈希必须与相同内容的冷重建一致；测试同时覆盖页数下降但树容量不变、跨容量、清空及再次增长。分叉失败时区分摘要缓存差异与真实经济行为差异，不能跳过失败日。计时明细中阶层民意是发布提交收尾的子阶段，不得重复计入切片总耗时。

### 国家 AI：验证世界登记

追加验证集必须在采集前固定原始数据、模型、完整版本和验证种子/日期，用 `collect.py --validation` 从协议生成任务。采集前与冻结时均校验版本；即使仅渲染脚本变化也不能拼接不同内容指纹。按完整世界做风险敏感性分析，不用剔除结果改写验证集、训练集支持范围或上线阈值。

跨日贸易规划在 `start_epoch` 前读取上一期数据。PKEC73/ECP2 72 的市场信号段 8 每行 100 B，原 68 B 后依次为非负 i64 企业期望需求、已获资金需求、生产投入预留、建筑材料预留；与同一行的地块和商品一起校验、恢复和散列。禁止从读档当日建筑重算覆盖，或以新一期的清零值替代。验证必须跨过扫描、寻路和派单；比较刚恢复时的可见结算结果不足以证明续算一致。

国家 AI 的 `--factored` 仅是离线候选。每折只能用拟合世界同一窗口内的共同有效观测确定通道连接，不能从早停、验证、测试世界或跨窗口比较推断。联合变化的最小解释不等于因果证明；另报只改变单一行动域的有效对数、窗口和去重世界数，排除其他域目标 ID 变化的情况。不能把同一政策对多个对照的差异算作多个独立证据。仍用相同的量化验证目标、支持范围、风险门槛和 PKML 2 推理器。

国家 AI 量化模型只允许在加载时按已验证维度生成每行非零区间。跳过的必须是 INT8 精确零；第一层只裁剪候选部分，空行仍计算前缀和偏置。索引由权重唯一决定，不写存档、不按机器负载选择。每轮保留无裁剪标量参考及空行、首尾单点、满行、极端偏置的跨平台比较。无标签 RULES 轨迹向量只能验证定点计算，不作为新构建的政策效果。阶段墙钟包含挂起时间，不能等同于 CPU 使用量；吞吐失败也必须保留每次尝试和所有慢日。

国家 AI 科研队列实验：只能从未采集的训练世界的 RULES 扫描登记近期完成窗口；配套稳定窗口匹配同世界、相同可选领域集合，日期可对应不同国家，不用它替代每个存档自己的保持臂。登记和冻结时校验扫描原始日志、配套事件计划及其数据指纹。完成时间及是否稳定绝不写入模型特征。调序误差只比较同包的单次 MOVE 和保持臂，排除同时改变财政、科研预算、领域权重或领土的行动，按 30/90 天分别报告事件方向与未变化误报。只看总体排序会掩盖漏报。

### 国家 AI：保持差分与误差评估

PKML 3 仅用于 Tiny/Small。包首为保持，前 120 项必须相同。C++ 在最后一次 ReLU 后减保持激活，利用末层线性抵消相同偏置，最后仅舍入和饱和一次；Python 独立按宽累加结果相减。禁止用单臂直出代替整包预测。PKML 2 保留逐臂舍入后相减，线性只用格式 1。模型哈希含格式，PKAI 7 不允许跨哈希恢复。补贴通道实验分别统计费率和保持相同、共同改变两组，不把平局变化当严格反转。

新验证种子须在分叉前锁定。误差以同包 RULES 而非保持为比较基准；按世界取最大乐观误差，同一世界多个窗口不增加独立样本数。原选模世界不能计作新验证。诊断使用共同观测项、默认权重，不能当作实际性格评分，也不能回写安全门槛。

### 国家 AI：所得税反事实配对

在原采集构建上只扫描尚未采样的训练世界。不读取标签挑选方案。以同包 RULES 的零所得税调整为中心，要求减税和增税等幅、目标与其他特征逐项一致，按候选数、日、种子排序，每世界至多一窗。采集全部候选，不单独拼接三臂；验证连续时间线后冻结，保持原验证和测试组不动。训练支持区间只由实际训练输入重算。因已知验证缺口而追加训练后，原验证面板只能报告复用诊断，不宣称独立泛化。

### 国家 AI：税收条件响应及顺序诊断

PKML 3 追加税收路径只能复用输入权重、偏置和输出权重均为零的隐藏单元，任何层空位不足都应拒绝。零调税时新路径必须贡献精确零；保持臂必须不调所得税。只用完整匹配的训练组三臂拟合；在采集新验证世界之前同时锁定父模型、仅税率对照、收入条件版本。误差对照必须报告全部候选和匹配子集，不允许删去无税收配对的世界再报告整体表现。

正反序计时预先固定 RULES/Tiny/Tiny/RULES 四次。所有提交间隔都参与，原吞吐、命令、密封内容和预测检查不变。任一失败中止，不以重跑替换。该诊断要求正式行动相同，若发生改选，不再把两个轨迹的耗时差归结为模型开销。

### 国家 AI：税收与补贴交互

饥饿超过关闭阈值但未达到开启阈值、基准继续补贴且税务到期时，才考虑以降营业税替代原补贴的组合。使用现有候选合法性、去重、动作上限和选中后提交路径。不得改变 RULES。科研完成总数首次上升的采样日只给出观察上界，不是准确完成日期。

四臂实验需保持臂与基准一致，单项只变对应行动列，组合只变两列，目标、研究份额、其余政策和观测必须匹配。训练世界预登记后再分叉；同组共同有值的输出才计算“联合 − 降税 − 撤补 + 保持”。禁止把两项独立分支相加充当联合标签，禁止跨构建合并标签。留一训练诊断不得冒充独立验证；检查修正通道是否误触其他候选，不得直接发布未校准权重。

### 国家 AI：全候选排序验证

只可从输出端逆向移除全部出边为零的神经元的入边及偏置。拟合财政修正必须包含非财政竞争项，所有候选对用同时有效的标签计算误差。先冻结模型、采集代码及世界，再运行验证。固定日验证不得剔除不触发组合的世界；专项条件验证须独立登记首个匹配窗口与选取顺序，不可在看过收益后挑选。两组分开报告，不合并为代表性总体。浮点默认效用强制排名、整数性格评分的首选和带门槛的正式选择是三个不同指标。

### 线程池与 Web 启动

Web 预建 Worker 与 Godot 任务线程共用池。调整 `export_presets.cfg` 后核对导出 HTML 的 `emscriptenPoolSize`、`godotPoolSize` 和实际创建的 Worker，给建图、存档与模拟后台执行保留余量。`tools/perf/check_web_render_log.py` 检查池耗尽、后台降级、绘制错误和自动测试结果。对照时保持种子、地图尺寸、画质和缩放一致，分列页面到引擎启动、到地图就绪及进入游戏后的耗时。浏览器工作集、私有提交量和 WASM 线性内存容量分别采集，三者不能相加。网络缓存命中用 transferSize 和服务端请求核对，不能累加所有 Worker 的 encodedBodySize 作为实际下载量。

导出脚本的 Zstd 等级通过 `compression/formats/zstd/compression_level.editor_hint` 设置。避免用 `.editor` 或全局设置提高运行期存档成本。核对导出时逐个解压 GDC 比较字节，同时确认以编辑器可执行文件启动游戏时仍采用默认压缩等级。

### 国家 AI：人口风险标签

单独撤补的标签为相同初始世界内相对保持分支的人口差，不得用该国历史自然下降替代。按干预起始日人口归一化；30 与 90 日的差异和方向分别记录。人口端点并非死亡数，不能据此推断死亡原因。仅训练采样允许利用 RULES 后续观察选取人口变化窗口，不得传入模型；每个世界总权重相等，财政联合臂不重复计权。旧父模型所用训练世界必须排除在留一评估对象外。输入 21 表示收到补贴，不是粮食政策开关；拟合仅覆盖撤补的通道须检查是否改变了开启补贴或其他候选，误触版本不得发布。

### 国家 AI：PKML4 保持臂条件

世界特征仍按 schema 3 传输，第 119 列线上的值与支持上下界必须全零。仅 PKML4 在整包决策时把第 0 臂（保持现状）的 120 列作为 119 列参与共享点积，120 列仍是各臂提议值；绝不能取 RULES 臂、最近补贴收入或前一个包的值。未分包的原始标量推理不做替换。格式号参与模型内容哈希，PKAI7 按原契约核对完整模型、特征版本和模式，无新增续算字段。只允许 Tiny/Small 使用格式 4，线性基准不使用。转换历史模型须在副本上清除保留列残存的随机初始化权重。撤补定向通道要求保持臂为关闭时所有输出逐项等于父模型，保持臂已开启时与未定向学习结果一致；当前实验只验证税率 0 与 −3000 bp。

国家 AI 后期覆盖实验：只用通过完整分叉与连续 RULES 核对的训练组扩展逐维范围。留一时必须排除同一种子的所有窗口；选窗已观察训练世界输入，留一覆盖不能当成独立收益证据。保持与候选粮食税率差的正负部使用不同空闲单元，目标缺失时不拟合，非补贴臂输出须不变。验证前固定模型、平台导出变体和世界日程，验证不得反向改范围或下调门槛。

国家 AI 同范围实验：对每个有观测的输出按方向先在世界内平均 Huber 损失，使用剔除任意一个世界后的最差平均改善并惩罚偏离父模型的系数。少于 3 个有标签世界时不修正。保持父模型、稳定校正、旧经济校正三组的逐维范围一致，禁用“扩大支持”代替“权重更好”的结论。原生回查时若干预前已改选，则拒绝把原版存档分支当成相同输入。

补贴与科技事件实验：只允许训练种子用连续 RULES 的未来事件分层采集。90 日后不久完成科技，不代表干预会提前完成；30 日内原版人口变化，也不等于分叉人口差。模型只用决策当日特征，保持、撤补和未改变粮食税率的行动输出须逐项不变。已观察过的历史验证组只能标为回顾性，禁止与新验证组混合计算独立证据。

国家 AI 科研权重候选：只在科研到期、原版与保持重合、原有科研候选未满四项时生成。必须有库存，或有提交市场供给且自动采购、资金和已有份额允许；不能用可见供给替代 Economy 最终报价。只比较正权重、合格且未完成的正成本非里程碑队首，按剩余成本和性格偏好选定一个领域，同分取低领域序。其他合格领域各让出不超过自身权重的四分之一，变化须达目录阈值。禁止变更队首、科技完成状态或总预算，沿用正式权重命令、125–128 特征、16 包内候选上限和风险门槛。科研分配变化不等于科研总收益；完成后不能将清零的进度直接算作负收益。

国家 AI：科研 MOVE 交互依赖进度在 0..4096、离散操作和领域位，拒绝非预期输入。留一须同时排除该世界的早晚窗口。调查驱动的原生对照须核对全部国家的 RULES 时间线，不能只检查干预国三次观测；发生偏差时先查模拟输入和推进边界，不能直接归为推理误差。

AI 分叉与原生性能对照的玩家输入必须一致。普通 soak 可代选建家卡，AI 采样保留已提交读边界但不代选。换驱动后重采对照，禁止跨代混用标签；调查参数和日志与配对报告绑定，分支、主干及科研探针摘要分别校验。

### Web 地表共享光照和上传缓存

桌面 Web 陆地与水面高档预热和绘制均使用 `web_warmed_shaders.gd` 的 `map_lighting_code()`。仅当两片都支持共享光照、纹理已发布且使用格子场时，绘制才可启用 `PK_MAP_SHARED_ONLY`。解绑恢复完整程序，原材质纹理和参数继续有效。移动 Web 和非 Web 不参与这个切换。用 `web_warmed_shaders_test.gd` 检查回退和复用，用 `map_light_pixel_test.gd` 在 OpenGL 兼容模式对照四个日相。浏览器同时核对真实链接和进图后的绘制次数。

Web 整图单块烘焙结束后，`MapBaker.retire_web_surface_inputs()` 在水深纹理有效时释放原始 R8 缓冲，缺少纹理时保留回退数据。分块重烘依赖原始水深，不能走该回收路径。用 `terrain_draw_coverage_test.gd` 验证缺失、成功和重复回收。

科研验证按预先冻结的现时进度与合法 MOVE 首次命中选窗。不按验证标签、未来完成日或预测选样。未命中单列，不补抽；进入观察期的分叉必须完整。扩张地块排名排除带相同目标的税收等变体；目标排名与最终行动选择、领土净增和任务启动数分别记录。

### Web 线程的 WASM 函数反向索引

`scripts/Build-Web.cmd` 在发布版加载器完成包复用、导出绑定精简和堆增长调整后执行 `--worker-index`。仅接受 `tools/patch_web_pack.py` 已核对的启动代码指纹，模板变化时保留完整索引。页面从本次实例化的模块字节读取导入、导出和元素表，向各 Worker 传递可见槽位。页面和 Worker 仅在初次链接时、共享模块实例来源及表基址和大小吻合时，才延迟建立私有函数反向索引。普通间接调用始终使用完整函数表。已经索引的导出函数通过对象身份识别，加载扩展时查询该入口无需重建索引。遇到其他函数反向查址、删除或加载其他模块前应先补全。

修改时运行 `python -m unittest tools.perf.tests.test_web_worker_index`。同时对比线程和 WebGL 实际日志，验证运行线程没有退回主线程、链接源码未变、无资源加载错误。单独统计渲染进程工作集和 WASM 容量，避免重复计算。不要把分配器遍历探针加入正式包，测量本身会阻塞线程。

### 扩张采购与冷恢复

经济模块拥有正在准备的采购和取消后仍在途的请求；按原顺序保存商户槽位与冻结权重，不能从读档当日人口重算。购买、国库转运两段各自只有一个结算方。宿主保存延迟结算标记，不能由普通财政批次提前扫走；恢复时核对请求身份、操作、货物、金额和经济侧所有权。未收齐的分支及账目、逐日哈希不一致的分支不得进入训练或排名。

## 家族构筑与区位草稿

- 全国族谱的「协助其他家族」只对同一已发布本国页的非预测关系反向排版。校验两支身份、格子、日期、提供者句柄与稳定 ID；不把协作关系视为提供者新增收益或到货/落户已发生。不要将反查结果写回共享字典。族谱皮肤局部作用于 Book，不改 HUD 与抽卡共享主题；换页与开册动画不得重置接受命令的身份，减少动态时直接展示。

- 开拓筹备必须一起保存采购续点和 D7 自主结算归属。经济发起、国家已准备的请求按当前交付队列恢复，不按来源重复预留。市场采购与国库转货不能被普通日内结算提前扫走；取消后尚未完成的结算也要保留。
- 派遣回执按命令序号归属；本地提示不能清除排队项。悬停比较只读当前显示世界和日期的报价，不修改点选目标、路线、签名或命令；失去视野必须清空预览。固定目标、悬停、钉选摘要与地图标记共用 `family_placement_visibility.gd`，只展示当前绘制日及可见范围的实时信息；已探索目标可以保留可见出发城的反哺条件。可见的次要水利来源不继承隐藏主来源的姓名。显示过滤不得修改签名报价。已探索但当前不可见的地图卡仅保留已知地貌和坐标，在构建实时模型、读取缓存前过滤；卡面空间不足时仍转发悬停格。贸易对端展示缓存与行签名使用绘制帧视野版本，与未挂帧的地图版本分开，原始订单页不因雾变重查。
- 全国族谱每页同一家族相同家风只在首个可展示的分支展开，其他分支悬停可读。只有按「效果生效中」筛选且唯一规则已明确生效时收掉重复前缀；多效果仍逐项区分，不省略分支数值和代价。

- 家族模拟归 Economy。`FamilyEffectCatalog.BUILD_RULES` 按固定顺序编译并计入目录身份；增删、调序或改单位须同步校验、C++ 读取及确定性测试。显示使用分档文案，不能把校准用的 Q16 当百分比。背景主题不决定收益。
- PLAYER 立族先过滤合法池再抽取。单一合法效果允许不同卡复用，空池 `WAIT_POOL` 禁止提交；再次审查成功才增加 generation。分家、自动立族不得借用玩家选择。AUTO 开局在实际创建后再发布家族、人物索引。
- 商路织造只加进度，不重复派发订单；联渠共耕仅同国相邻，按受益格去重；同乡远拓只延长从起源或主城出发的新地落户。共用到期日不视为每层独立。`provider_cell` 为本次去重选中的来源，不是所有覆盖格。
- 开局立族先于首个日计算，地形和河流取自 WorldExt 引导时的只读列；不得提前标记其余日环境已捕获。引导抽签以稳定整数分位映射权重，探索槽和 AUTO 保持已有抽样方法。交易分支索引限一次到货结算批次，保持分支槽顺序，并包含只有核心效果而尚无绑定的分支。
- 全国族谱、钉选、通知与分布共用已发布的国内分支页。以实际绘制日期而非日历请求日判断是否等待；首帧只立基线，不播历史。过时操作校验国家、地块、家族句柄、稳定身份与分支身份。关闭世界时撤销会话引用，不把悬停或草稿交给模拟。
- 报价视图 `placement` 只对本国目标发布产业及协作条件，`projected` 不是已兑现。地图绘制再核对显示日与迷雾。钉选与规划草稿为界面状态；草稿仅保留身份、起点与目标，恢复要重新询价，不提交命令。详见 [试玩记录](family-build-v1.md)。
- 候选的Ⅰ档说明为档位预览，不是即时收益。相邻两档正文一致或缺失时不展示变化，双效果分别标识。未晋升不等于效果全部锁定：本地永久修正的基础档需由 `family_branch_base_rules_test.gd` 对照原生命令实测，不能按缩放值或标签推断。条件型说明为规则预览；已发布的触发进度与贡献另列。未知分支、未在当地绑定优先于档位说明。
- 派遣搜索、行纹章与选中预览共用已发布的本国族谱，按出发格和家族句柄索引，不以是否曾悬停作为入选条件。`branch_terms` 的协作与可派人数仅指来源分支，不能替代目标报价。视图日必须匹配已绘制帧；同日拒绝更旧序号，世界切换清空索引。查看在途队伍后仍可直接点地图；新目标未获批准时保留原队伍和选择。单家可达探测获准不代表完整报价就绪。确认改点立即作废旧令牌、路线和详情，仅保留分支身份；待新报价与目标匹配再显示可派人数、开放提交。
- 河谷经营与河谷农法使用地形 50（洪泛平原 29），不能用地貌 10 的三角洲替代。共用水利是常驻监听而非限时实例；来源格的降雨上升沿、已持久化的上次条件结果和无雨天数控制 1/1/2/2/3 日修正窗口。非威望复核日也必须发布天气指标。联渠共耕只按上升沿给当日额外百分点，不把两种作用期混为一谈。
- 族谱与姓氏使用同日聚落发布页，未就绪不能当作无名。分支快照 populations 是含在途的全族人数，local_populations 是驻地人数，dispatchable_populations 是当地可派上限，不允许用全族减一替代，选中目标后以正式报价为准。
- 暂停读档后分支页与报价独立发布。等待分支页时保留来源和最后一次点选，按请求身份重新读取已发布页，切换来源、控制器、关闭或转入进度页时失效，不自动提交。分布层可显示未钉选的当前家族各支，仅限同世界、同绘制日、可见地块，与同支常驻纹章去重。分布层在创建临时纹章前检查迷雾、折返投影和本地可见矩形；同格多徽时按实际偏移裁剪。
- 钉选以家族稳定身份占一席，同族其他分支显示「改钉」。转移保留位置和折叠，替换出发地、等级及其本地状态，不能沿用旧分支比较或通知。地图纹章仍受可见性限制。三列揭晓按换行后的最高卡测量溢出，优先等量压缩插画，不能通过截断第二效果或隐藏代价腾位置。
- 档案钉选入口必须在可见页头，切换分页和布局不得重置选择。仅在展开档案与钉选区相交时避让，保留折叠状态并恢复。按发布的 `surname_disambiguator` 区分同名，不再查询起源地第一页猜测编号。空命名格式采用与候选相同的默认「氏」，明确的无后缀文化不改。现金由子单位转显示单位一次，缩写仅由格式器生成。
- 全国族谱和派遣的「效果生效中」包含真实叠层、当日农业额外修正和已确认施加的持续修正，不包括预估、仅持有、一次性历史事件或无可逆命令的行为。Effect 用实际权威路由按实例 ID 和代数查询已提交 ACK；同一来源扇出只公布一次效果键，不公布目标身份。族谱、钉选和地图按日及同日发布序号拒绝倒退；首次观察静默，钉选后的首次激活按稳定家族、分支和效果去重，切世界清空。
- `family_build_continuation_test.gd` 注入飞轮状态只验证存档契约，不替代实际事件；`family_reveal_perf.gd` 需在非固定帧率的图形设备运行，不以录屏帧数推算耗时。
- 家族目录 v2 涉及旧叙事基底的归一化强度使用专属 `family.charter.*` 修正基底，不更改同名叙事数值。验证必须从实际 command 或 tier trigger 取定义与强度。共享市场短缺、价格用 `cell_to_market` 定位；业务需求信号仍按地块索引。

## 2026-12-13 · 家族界面信息精简

家族界面只在需要下一步操作时提示。族谱单页不显示分页，空结果不显示零计数，不常驻路线说明。效果与生效状态合并，双效果不得串标；条件、代价、进度及真实拒绝原因不能因精简而消失。派遣详情已显示选中分支的规则时，路线栏只留起讫点；同日族谱的稳定身份、出发格和句柄均相符，钉选才暂收规则，保留实时进度和生效状态。切换预览、进入进展页或关闭后恢复手动折叠偏好。

## 2026-12-13 · 区位草稿人数与逐项管理

区位草稿只保存玩家意图（家族稳定身份、句柄、起讫、人数、显示名）。恢复时逐条重新询价，不缓存令牌或预占资源；可派人数变少时保留原数、禁发，不自动减员。人数选择器上限来自当前报价，半数及满员不能取草稿旧人数。排队不等于派遣已生效；移除草稿不撤销已提交的命令。

## 2026-12-13 · 地图报价身份

地图报价必须同时匹配当前家族、出发分支、目的地和报价令牌。详情失效、进入进展页或关闭时停止接受旧报价；不能以地图图层切换为由丢弃仍有效的同一路线。

## Web 运行时的触发器快照和事件转发

触发器写入端按目录上限预留各列空间，列长度只覆盖实际状态。新增、末行补位删除、清空、PKTR 恢复和 POD 回灌都必须保持 14 列与 `state_count` 同步。查找表只保存行号，键由触发器编号和完整目标句柄共同判定。不要把未使用容量复制进发布帧。`state_rows` 和 `lookup_bytes` 是诊断值，不进入存档。

事件提交和恢复都要求事件编号为正且严格递增。给 Trigger 的已提交视图只复制编号大于已转发游标的记录，保留原提交日期和代次。目录外记录仍需推进游标，队列拒绝时保留未入队记录供下一日处理。每日 2,048 条上限只统计实际入队成功的记录，不能在过滤前按原始记录数截断。无游标调用仍返回完整视图。

### 触发器每日快照校验

只有去重键数组长度恰好为 64 且逐字节比对全为 INT64_MIN 时，才可整行更新两份模拟校验值。每个空槽仍占 8 个字节，按本机字节序处理。其他长度、混合行保留逐键路径。PK_TRIGGER_HASH_SCALAR=1 逐字节读键，PK_TRIGGER_MEMO_VERIFY=1 同时核对带代次和代次为零的快照。不得依据触发器类型、已完成标志或首尾槽推断整行为空。边界测试见 gdext/tests/runtime_trigger_empty_keys_test.cpp。

Trigger 与 Effect 由同一执行器接管时，只有提交返回 ack_barrier_incomplete 才允许同步发布意图、从原传输队列取得回执并再次检查同一个计划。不得将 plan.acks 当作真实回执。日期或事务 ID 不匹配、拒绝、过期和队列拥塞仍走原失败路径，未提交命令保留。调用期间持有触发器权威锁，回调只能访问传输队列。传输端在唤醒控制器前释放队列锁，避免反向锁依赖。专项在 RuntimeDomainAuthorityRunner::self_test，另用 runtime_trigger_save_roundtrip_test.gd 验证续跑。

### 国家 AI 领土训练隔离

比较地块时其他政策必须一致；不得将沿用同一目标的税率或补贴变体当作多个新地块。发现单个基准续算分歧即拒绝整份采集计划，不事后重选已成功日期。跨世界拟合只允许同版本完整训练组；模型只更新扩张相关输出，不将训练特征极值直接当成安全覆盖。未完成独立评估不得启用。

### Web 地形接缝与地平线烘焙

环绕噪声只允许在同一行、同一通道内复用接缝端点。保留相位偏移后再折回的求值顺序，用 `gdext/tests/bake_warp_row_test.cpp` 对照逐点结果和调用次数。地平线只取正斜率，起点不低于海面且偏置非负时，海面以下的远端样本不会遮挡。修改这些前提时重新核对海平面截断和遮挡源编号，运行 `tests/rendering/terrain_horizon_sea_test.gd` 并比较低通开关两种输出。

### 国家 AI 长期策略实验

遵循[分层契约](country-ai-strategy.md)。行为轨迹与反事实样本分开；不得用结果差代替下一状态，或把灭亡、截断、无效恢复混为一类。战略偏好不改变合法性、预算、可见性和固定外部验收评分。

### Web 实例化材质预热

Web 着色器可选预链接默认关闭。先用 `tools/serve_web.py` 在本机提供不带预链接的发布包。安装了 Node Playwright 的环境运行 `node tools/web/capture_prelink.js http://127.0.0.1:8126/ProjectKeynes.html <空目录>`，按实际预览端口修改，可通过 `PK_EDGE_PATH` 指定浏览器。默认采集地形和水面。在命令末尾添加 `--extended` 同时采集建筑主体、资源立绘和桌面建筑地贴。使用 `--menu` 代替 `--extended` 时，桌面额外采集新游戏地图预览，移动沿用扩展配置。采集时通过主菜单焦点进入新游戏页。核对首次打开与重开时的绘制间隔、菜单就绪和预热总时长。桌面和移动文件必须来自同一种采集模式。用 `python tools/web_prelink.py <发布目录>/ProjectKeynes.js <采集目录> --check` 核验。设置 `PK_WEB_PRELINK_DIR` 为采集目录的绝对路径后重建 release。只使用已经核实的着色器组合。模板或程序改变时用 `?prelink=off` 对照并重新检查实际 WebGL 源码、绘制、释放及启动时间，不能只更新散列。预链接不改动 Godot 的真实程序、材质和预热清单。加载失败或错过初始化窗口时继续常规预热。`?tier`、`?micro`、`?cellfield` 和 `?prelink=off` 跳过预链接。

`Build-Web.cmd` 的发布构建通过 `tools/patch_web_pack.py --trim-base-fragments` 处理经核对的 GLES 模板。`tools/web/pk_base_fragment.js` 只匹配已经核对的基础片元源码。建筑主体、建筑地贴、资源立绘、贸易车辆、植被主体、植被阴影及天气幕使用 `MultiMeshInstance2D`。迷雾、天气叠层、建筑远景和数据叠层使用 `MeshInstance2D`。资源地表覆盖使用两种网格。实际绘制必须走 `USE_ATTRIBUTES`，新增矩形绘制前先移除对应匹配项。未知模板、未知源码、网格与实例程序保留原文。更新匹配项时，采集桌面和移动模拟的 WebGL 源码、链接和绘制次数，确认建筑主体、地贴和资源立绘的基础程序各只在预热时绘制一次，其余匹配的基础程序没有绘制，实际程序与对照逐字相同，再检查首次缩放。不要将 WebGL 的 `drawElementsInstanced` 方法名作为变体依据，画布批处理也会用它，必须核对着色器宏和调用方。

### 自动存档版本与文件名

自动槽通常写入 `autosave.pksv`。主档或 `.bak` 为旧版 PKSV 时，保留两个文件，改用 `autosave.v3.pksv` 和它自己的备份。新版主档或备份存在时，列表、预览、读取和写入都使用这组文件。仅有临时文件时仍显示原槽。升级格式时同步维护 Web 路径白名单及拒绝删除自动槽的测试。

### Web 存档与浏览器事务

`SaveRepository` 在临时文件通过完整校验并改名后，由主线程调用 `commit_web_slot`。浏览器只在 IndexedDB 事务完成后报告成功。手动删除也要 `await GameSave.delete_manual_slot(...)`。`_busy` 覆盖事务以及中止后的同页恢复，退出时沿用 `wait_for_pending_io`。

`tools/web/pk_save_sync.js` 保留引擎启动时的 IDBFS 读取。普通文件同步跳过四个 PKSV 槽的主档、备份和临时文件，避免关闭临时文件时抢先写入，或从旧标签页覆盖另一页的存档。正式提交在同一事务内轮转该槽已持久化的主档。改项目名、用户目录、槽名或导出模板时，同步检查路径、模板摘要和 `tools/perf/tests/test_web_save_sync.py`，再用独立浏览器验证跨年、刷新、覆盖、删除与中止后的主备内容。

### Web 发布加载器的 C++ 导出绑定

`--group-cpp-bindings` 在导出压缩和 Worker 索引匹配完成后运行。仅在整个绑定段摘要一致且段外无对应局部名时，合并连续的 C++ 名称绑定。外部仍通过 `Module` 访问，保留初始占位、全部缺失导出检查、调用参数数目、全局值和赋值顺序。不要在运行时动态拼接并求值裸 C++ 局部变量名。更换模板时用实际导出段核对完整读写顺序和拒绝缺失项的行为，再测独立 Edge 进程的堆、底层存储和工作集。不要把解压后脚本缩小量乘以线程数当成内存收益。

### 反事实分叉：未触发事件与资源缓存

- `EVENT_ONCE` 的订阅不等于正在执行的效果实例。当前随机池中家族目标、无选择器的独立事件，首次触发前和 ACK 退役后都要保留分支、实例形状、代次、效果及强度；不能仅查询 PKEF 活跃实例。读档及工作线程交接重建索引，不发命令，不重掷，不把一次晋升发给其他分支。
- PKEC §32 的资源库存是权威量，剩余产能、收获预算及其惰性初始化戳是同一批临时值。不得仅恢复戳而复用空数组。新增检验必须对比晋升前后经济哈希、交易代次与 PKEF，不能只看最终人口。

### 地块预测的评估边界

冻结对照、训练内和逐世界留一必须各自覆盖同一批完整窗口。实际无效用差的地块不贡献排序对；模型同分不能视为预测正确。只有全包评分经过支持范围和误差门槛才统计离线改选，回退收益按相对原版为零。报告越界特征用于定位缺数据的情景，不按测试结果调宽范围。仅新增读出留一不代表父模型或整局独立验证。

### Web 主资源包跨线程读取

`PK_WEB_DIRECT_PACK=1` 仅在已核对的 Web release 模板启用主包直接下载。按 HTML 中的解码大小申请私有缓冲，BYOB 读取每次都要用返回的缓冲重新绑定，不能读已转移的视图。大小仅为提示，过小时继续读至 EOF，过大时只保留有效前缀。没有字节流支持、大小提示无效或预分配失败时，在消费任何字节之前交回原加载器。读取中断不得发布部分内容。保留 WASM 流式加载、其他包和公开缓冲区的原语义。共享读取开关同时启用时优先走共享路径。用 `tools/perf/tests/test_web_direct_pack.py` 检查分块、错误与回退，并分别记录独立下载、整页到菜单及进图后内存。

发布构建默认关闭共享读取，设置 `PK_WEB_SHARE_PACK_READS=1` 可单独试验。`--share-pack-reads` 在其他发布加载器变换之后匹配完整模板摘要。模板变动时不启用，复核文件操作编号、MEMFS 文件描述符的取得和关闭、复制与截断路径后才能更新摘要。只有导出主包 `ProjectKeynes.pck` 的独占下载、大小准确且共享分配成功时直接填充共享字节，大小提示不可作为截断依据。存档、其他资源包、外部调用者提供的缓冲区不参与。文件编号仍由 MEMFS 分配。工作线程只处理符合条件的只读操作，偏移在同一描述符间原子更新，主线程接手前将游标写回。可写打开和截断要先收回所有共享游标。不要把主包按线程数重复计入内存。验证时核对实际到达的加载器字节、分块下载摘要、完整读取序列、非主包回退、不同方向的定位、关闭后编号复用和实际绘制。

地块读出逐世界留一时，投影筛选与损失只允许使用该折的拟合世界。逐基缓存世界内损失，按原序直接合并非留出项，不从总损失反减。比较新旧投影时同时检查同批样本、同一父模型、相同门槛和候选集合；精确分数仅用于诊断整数除法，不能用来绕过模型误差门槛。

全网络留一必须重新初始化所有层，完整世界隔离拟合、早停及留出评估；输入范围不能从早停或留出世界借用。分报整个行动包与仅替换地块的排序和损失。无独立校准世界时禁用干预；不得用强制第一名、已见训练种子或平台向量测试代替游戏收益证据。

首选损失只在完整候选包内用共同可观测标签计算，实际并列最佳不按 ID 分配标签。整网早停须复用整数策略同分规则，首选损失与预测误差分列。四组对照必须保持同一折、预算、零预测、线性权重和可执行范围；新增经济调查按决策前饥饿分层，不得用分叉结果重选日期。强制首选的安全端点不是实际事故率。

### 城市消费系数缓存

`NativeEconomyRuntime` 按城市修正版本收集分组。无分组时，需求与商品系数各保留一个共享行。有分组时按地块读取独立行，切换布局需要重新填充。出生系数始终逐格索引。`get_economy_report()` 中的 `city_consumption_cache_rows` 为两表的逻辑行数，`city_consumption_cache_bytes` 合计两表已分配的向量容量，不包含其他缓存。撤销局部修正后允许复用已分配容量。验证时同时检查空分组、覆盖多个分片和版本切换。

### 菜单脚本加载

`GameSave` 在菜单阶段提供存档列表。协调器和它预加载的存档段、边界检查脚本以 `Node` 接收世界宿主，以 `RefCounted` 接收地图生成器。直接引用具体类的类型注解也会提前解析整个世界脚本依赖。修改时在独立进程运行 `tests/game/menu_world_dependencies_test.gd`，并用存档会话、故障边界和完整读写往返检查具体调用。

### 新游戏地图预览

`LandLayoutCard` 与 `PapercutMapPreview` 在加入节点树前为自己的 `PaperAtlasStage` 启用 `defer_until_visible`。隐藏期间只记录最新布局，不加载菜单地图纹理。首次真正可见时建立图层，之后切换页面复用，仍由原来的延时器合并参数更新。其他调用方保留原始初始化时机。独立运行 `tests/ui/menu_preview_visibility_test.gd` 检查隐藏缓存、选择和重开，`tests/ui/paper_atlas_stage_test.gd` 检查原始图层调度和动态效果。Web 检查首页点击新游戏，分开记录首次上传和首次着色器等待。

### Web 启动加载页

`PK_WEB_FRONT_MENU=1` 在 release 分包后、清单和压缩前生成加载页，构建环境需安装 Pillow。`tools/web_front_menu.py` 复用桌面原画并更新 Service Worker 缓存版本。下载进度取自 Godot 的 `status-progress`，总量未知时显示不定进度。WebGL 预链接期间由 `pk_prelink.js` 通知页面显示着色器编译状态。Godot 主菜单就绪后调用 `pkTakeFrontPage` 收起加载页并显示首页，剩余预热由游戏菜单展示。引擎启动失败时保留原错误显示，脚本下载失败提供重载入口。自动开局跳过加载页。

验证 `tools/perf/tests/test_web_front_menu.py` 和 `test_web_prelink.py`，用全新浏览器核对下载、阶段切换和主菜单接手。`pk-front-ready` 表示加载页就绪，`menu_ready` 由游戏发出，进图看 `autotest_ready`。

### Web 世界美术分包

`PK_WEB_SPLIT_WORLD=1` 仅启用 Web release 分包试验。`tools/web_world_pack.py` 在清单和压缩之前处理全新导出，按包内 `.import` 的来源和明确清单选择贴图、烘焙纹理及年报插画，脚本、模拟数据、导入映射和菜单资源保留在主包。商品、职业、建筑和军事图集依赖 `IconCatalog` 按需解析，只移动核对过的导入纹理，保留 `.import`、图集区域及家徽和菜单控件。理念收藏卡框须逐张核对，传奇收藏框、柜面和 `frontier_grain` 保留在主包。状态图集、局内卡面、地图尘土和雾底纹理只移走已核对的导入文件。若增加菜单或加载页图标，先确认它不依赖补充包，必要时将对应图集移回主包。增加清单项之前检查普通菜单、自动开局、读档和其他画质路径的首次读取。两个包需同步部署，必须同时更新主包大小、Service Worker 缓存版本及补充包摘要。部署需支持跨源隔离、Web Crypto 和 `AbortSignal.timeout`。

`GameFlow` 启动时只在存在摘要标记的 Web 版本预取。新局、读档共用玩家场景转场，下载后校验 SHA-256 再交给 MEMFS，挂载成功后才请求场景。失败时保留转场重试与返回入口，取消后的旧转场不能继续。补充包不能按线程重复计算内存，也不能把首包减少量写成总容量或运行内存减少量。验证包含慢网菜单、损坏响应、手动重试、转场取消和两个包的逐项回读。

### 国家 AI：拟合范围补采

仅在训练世界操作。先锁定原混合经济计划与四组对照摘要，再按进程预算补采。每个窗口成本为连续基准加所有行动分支；选样按可完整覆盖的窗口数、已补齐的特征上下界数、低成本依次优先，稳定同分顺序。扫描只能用于选样，不得直接写入 PKML 范围。留出和早停世界的所有补采日期均不可进入该折拟合；两者仍只评价原日期。

原始与补采计划须来自同一版本和扫描。用真实完整分支重建每折边界，从量化文件重算决策及安全标签。全体窗口和补采后受支持的相同子集分别配对，空子集报告空值；不能把不支持当作零损失。选样用过留出世界输入，这属于训练内诊断，不能据此决定上线、校准误差或取消规则回退。

### 图标目录与按需加载

`IconCatalog` 的语义解析、存在性判断和注册键枚举只读文件名表。显示时用 `texture_for_key` 或 `spec_for` 首次加载并缓存。`PAPER_TEXTURES` 与 `MILITARY_PAPER_TEXTURES` 仅保留为需要完整纹理字典的旧工具接口，菜单不要访问。普通图标生成器输出相对文件名，运行时在目录入口补齐路径。审计压缩图集的像素时先解压底图并换算实际像素区域。用 `icon_lazy_test.gd` 检查缓存时机，用 `icon_catalog_audit_test.gd` 检查完整性。

### 国家 AI：稳健输出层与独立验证

- `balanced_panel.py` 先逐字节复训已有 `coverage/combined` 父模型。保持每折拟合日期、输入边界、隐藏层、线性基准与早停世界不变。按量化隐藏层相对维持现状的激活差重新拟合输出层；最后一个隐藏层仍用 ReLU。以均匀行动/世界等权、Huber 拐点 0.1/1⁄128 做二乘二对照。世界等权时依次在世界、日期、非保持行动间均分，总质量和均匀行动相同。标签缺失不补零；极端窗口不删，不按结果选日期。仅输出层重拟合，不能说整网训练已消除危机过拟合。
- 冻结验证时选择排序第一的训练世界作早停，只用其原日期，其余世界原日期与全部补采日期进入训练。锁定相同构建、性格目录、模型字节、训练证据、独立验证种子与日期。不得用折内某个表现最好的权重代替最终拟合。所有预登记世界都必须完成连续基准、恢复与完整行动包，部分完成不能报告整批结果。年度最终测试世界保留不用。
- 记录两种误差：共同掩码效用差的预测偏差，以及实际性格加权整数分差相对外部观测收益的高估。每世界取所有候选的最大高估，按单侧 95% 顺序统计量分别报全体和范围内子集；少于 19 个世界无有限界。全体界不是范围内条件界；比较多个模型之后不可将胜出者的验证表现当成独立最终成绩。此实验不写回门槛或启用混合决策。

### 国家 AI：科研回放与财政配对训练

科研回放只读已冻结验证存档，在临时目录执行同一规则基准及所有科研动作；逐臂核对原始观测，再读取提交后的科技向量。必须核对同一国家句柄、日期、队首、领域分配与完整组清单。进度变化和完成数分别报告，已完成科技不能将清零量计成倒退。没有增长不等于命令无效。复核不改训练标签，也不从验证集补采训练臂。

财政配对只用训练世界，保留所有相对保持的原标签。税收对照集由 RULES 和同包税收替代构成，任意两臂输入只能在 122–124 不同；粮食补贴只能在 120 不同。重复或混杂对照拒收。每个额外模块配对总权重等于该包非保持臂数；目标差缺任一端则掩码。冻结隐藏层并重新拟合输出，训练内报告整包首选和单模块结果，不按单项胜负挑选模型。

### 国家 AI：财政验证与预算检查点

财政联合模型须先从原训练包复训上一轮控制，冻结相同范围下的八个模型、观察日、未使用的验证世界及排除名单。新世界比较只用同一个行动包和相同外部标签，强制选取时按种子配对，报告全体与支持子集，不能将子集结论外推。按世界重采样的单步效用区间只是诊断，不能用作年度验收或部署门槛。

预算结束仅在采集进程及子进程退出后核对存档，归档保留原始输出。每个完成臂要求连续编号、原始日志与检查点一致、同一候选包、有效日期与句柄；已走到原版臂还须核对逐日恢复哈希。遇断言、命令失败、完成记录缺失或不同指纹不能续采。只有预算耗尽留下的未完成临时文件不复制；在新目录按同协议续跑，不改超时，不覆盖归档，不以部分世界评分。

### 国家 AI：跨世界经济范围扩展

按种子排序冻结 12 个新训练世界，前 8 个各采 1 个完整混合经济窗口，后 4 个仅检查未参与选样的输入并导出向量，不能进入选样目标、边界、早停或拟合。只使用第 365 日后、观察期至少余 90 日且有税收、补贴和科研候选的包。依次提高完整包支持数、减少缺失上下界数，平手取臂数少、种子小、日期早者。重建旧八份模型并匹配字节后，扩展仅使用新八个完整分支组，原早停世界不变。新八个窗口逐世界留出时排除该世界所有日期，因输入用于选样只能报告训练诊断。后四个世界虽未参与选样，也只有输入覆盖证据，不能报告政策收益。

国家 AI 跨年基准：日历请求 N 放行 N−1。已配置年报时，年末须排空至对应发布日，等 ready、只提交一次并确认 presented，再放行下一日；即使测试恰在年末截止也要确认。正式 AI 基准仍逐年核对日期与编号。性能脚本指纹与训练分叉指纹分离，不得跨驱动归因耗时差异。

### 国家 AI 的编辑器受限试用

`GUARDED` 是单独的调试策略（PKAI v7 策略值 3，沿用模式、特征版本、模型哈希校验）。仅在调试客户端显式传 `--country-ai-guarded` 或 `PK_AI_POLICY=GUARDED`；环境变量优先。编辑器 F5 已附加参数，不改变不带参数的 RULES 默认。仅允许固定 Tiny，损坏或换模型不能读成规则档。实验档用相同模式重开。正式发布不开放此策略。

规则授权范围：到期、税压为零、储备覆盖议程目标但不超过两倍、现金趋势为负且超过资金底线、满意度不低于底线加死区、必需品满足至少 58982 Q16、饥饿不高于停止补贴线。只在原版整包等于保持且无标准补贴时允许额外增税一档（最多 100 bp），不取代原版任何非空政策包。完整包超范围则不采用。Tiny 仅在这条规则内作独立实验性否决：必须首选该增税候选、评分严格为正、30 和 90 日均预测国库和净收入改善且人口、饥饿、满意度、必需品均不变差。此项按相对保持预测符号判断，不是经过误差校准的收益门槛。HYBRID 的 65535 禁用门槛和权重保持原样。`guarded_tax_buffer` 是正式税收决策原因。不得据此宣称独立政策收益、跨平台性能或允许发布。

### 军事 2.0：军务图表与编制草稿

- 派遣前预估只在观察国发布副本上计算，依军团与战线的 64 位身份关联。使用实际指挥的接触集、集结优先级、可通行路径、行军日预算与非交战口粮公式；新搜索独立计额，不增加真实指令计数、展开统计或 PKMI。同次发布只共享同一观察国、战线、出发格及目标集合的路线，新派遣不借用撤回通行权；已规划路径、速度、积累移动量和实员分别计算。仅按已提交日轮换预估顺序，先轮战线再处理下一军团。每帧最多 32 次搜索、512 个候选组合、1024 个成员检查；超界、忙碌、断路、空军团不得显示零日。按现员最晚到达、目的地非交战日口粮需求增量、现员 × 本国人均日成本显示，不包含未来补员、额外运输或未来供给承诺。批量仅汇总齐全报价，时间取最大值；费用未知或溢出不能标成免费。

- 战争页在接触图与可指挥战线身份一一对应时只用图表选线，键盘上下键、点击、地图和诉求跳转共用同一稳定编号。接触中断不代表军团已撤回；缺行必须恢复完整选择器。实供条仅取当日满足量与需求，申请账保留实发、在订、缺口及原因；单一原因完全解释缺口时只列一次数量。

- 地图按严重、警告、选中军团、普通战线、其他军团、目标的顺序预留纸签。先排版再消重：同战线、唯一派驻、同人数、两签均成功放置且锚点相距不超过 180 屏幕像素时，兵力只在军团显示。棋子仅在唯一成员且人数相符时省去重复数字，不以人数相同猜测归属。保留状态、警示、多人分项和独立拾取。后勤同向同端点只画一次货流，不合并反向货流或设施连接。

- 全国兵力只统计现有人员。正规军与民兵为互斥构成，训练是驻地人员的占用，不得再加进总量或抵扣缺编；在途补员已属编队。总览只显示一次兵力和日军费，图表显示分项，在训为零时移除附注。
- 退役或流失后，训练推进和补员按相同的驻地来源占用，先满足限定状态的订单，再按稳定顺序分配通用来源。缩编只封顶发料进度，不反记已消耗货物；未用的实到货物按原品种入库，订单已撤销则在当前格卸载。占用表是临时派生数据，不入存档。

- 同一屏只保留一处同义标注、每个值只提供一个可编辑入口。军团统一输入总人数并用滑块调整各兵种配比；无多模式切换。空数据隐藏无效操作，口径放到提示，待受理/未生效、缺口与风险不可只藏在提示里。

- 已发布的实到、在途、待补按三项人数之和绘图，保留原始人数和编制目标；五项战备共用 0–100% 刻度，未知不作零处理。后勤分别标示今日满足量、仓容、在途运力与单位，不拿运输订单当库存。告警只展示后台原因。
- 军团表单只换算玩家输入，不预测征召或费用。拖动采用整数百分比，其余份数按拖动起点比例分摊；调总人数时保留原权重。整数定额采用最大余数法，同余按目录次序。仅提交已有 `int_pairs`，受限历史行只能通过自身上限框保留或缩减。军团、战线、储备和载运预算继续以发布帧为准，受理不替换现状。
- 关键数值和操作就近排布，图表同时给数字；单据只突出主操作，次级操作按需展开。窄屏在概况与编制间切换，宽屏并排；只有显式操作可滚动到反馈，发布刷新不得抢滚动焦点。

### 军事 2.0：官营保障设施

- AI 决策当日直接向本日意图列表写入建设请求，由经济队列保存并在 D+1 结算，禁止军事侧另存跨日临时队列。建设/移除意图的 `count` 是从零开始的目录索引，先按 64 位完整范围校验，再解析经济映射。与玩家一样使用军事建设标志，只有经济完成校验与结算才能写入施工进度；受理时不回送缓存命令。

- 建设材料按经济侧一次性建设回执核实，不能把缓存命令、预算或预约量当作实付。日军费按工资和实付采购回执核对，采购回执拆为普通采购和维护，不重复累加。单一付款国案例还要逐日比对该国三项 30 日窗口；空闲发布必须明确为 `native_military_skip` 且无未过期支出。`check_military_continuation.py` 同时要求真实世界正额、无经济映射负例和原生支付探针，不以仅有空账的两次一致代替验收。

`military_catalog_schema.gd` 角色 3–5 对应经济角色 4–6，目录编译逐项核对；它们不占兵营档位，不改变施工并发槽数，不使用军校回退值。兵站 `army_depot` 仍为兵营。竣工座数由当日经济账本按地块、角色、等级聚合，按独立建筑维护组结算。建筑数据改动后运行 `res://tools/prebake_loading_catalogs.gd` 并验证 `military_supply_catalog_test`、`military_facility_ledger_test` 与 `military_cell_ledger_test`。

## 政府工作报告

- 年报分析任务只读已发布快照。年度平均量和流量仅与同一国家相邻的两个完整年度比较。存量缺少上年基数时可与期初比较。数字沿用视图模型的货币、商品和 Q16 比例换算。评级与上限使用该年的记录。
- 正文按人口与就业、经济与产业、市场与贸易、财政运行、人民生活、国家发展回顾。先依当前水平、变化幅度和固定顺序选出至多三项问题，再用互补指标生成回顾。问题筛选阈值集中在 `annual_report_analysis.gd`，仅影响文字。附录保留九组统计，屏幕和复制共用同一份正文。
- 关闭 AI 或缺少可用配置时直接读底稿。开启时等候校验后的稿件。仅允许段内句读及限定同义词改写，失败或超时回到底稿。新年度可提前请求，往年只在打开时补写。请求、内存及 `user://annual_work_reports` 的指纹包含版本、国家、年份、时代和底稿。规则改变时提升版本。切年和关闭只接受当前仍在等候的结果。缓存独立于 PKAR、年度奖励和日历确认。
- `tools/annual_chronicle_probe.gd` 默认离线打印测试底稿。显式传 `-- --live` 才使用配置的在线服务。

### 自动横竖屏切换（Portrait / Landscape）

- 方向策略：`project.godot` 的 `window/handheld/orientation=6`（Sensor）允许移动设备自动旋转；玩家在主菜单或暂停菜单通过 `GameSettings` 的 `screen_orientation`（`auto` / `landscape` / `portrait`，非法值一律拒绝并回退 `auto`）控制锁定或自动跟随。只改前端表现层，不触碰 C++ 模拟状态与存档格式。
- 转置对称缩放：`mobile_ui_scaling.gd` 在横屏保持 `1600×960`（桌面与横屏移动端逐像素不变），在竖屏（`win.y > win.x`）切换为转置基准 `960×1600` 并使用 `CONTENT_SCALE_ASPECT_EXPAND` 无黑边铺满，使同一台手机旋转时物理字号、按钮尺寸与地图缩放补偿倍率一致；安全区上限按当前方向基准计算。`scaling_changed` 信号同步 `MapCamera.set_view_scale_compensation()`。
- 相机双向地板：`map_camera_orientation.gd` 在视口尺寸或方向变化时双向重算 `_fit_floor_zoom`（竖切横允许回落到低倍率），同时保持世界中心焦点，不破坏严格不露灰底契约。
- 竖屏 HUD 与图表：竖屏下顶栏切换双行紧凑布局（`player_top_bar_portrait.gd`，80px → 108px），左侧图层与右侧军事图层并入左上折叠抽屉（`map_overlay_portrait_dock.gd`），地块档案与停靠态国家卷宗/派遣/议和采用三档底部抽屉（`portrait_bottom_sheet.gd`），上半屏保留实时可交互地图；多列账簿在超窄宽度自动切换为纯 `_draw()` 双行卡片（`dossier_ledger_portrait.gd`，不新增运行期 `Control.new()`），年度报告长卷竖屏放宽版心至 84% 屏宽。
- 必跑验证：`check_size_ratchet.py`、`check_script_native_access.py`、`check_module_map.py`、`tests/ui/ui_scene_structure_test.gd`、`tests/ui/viewport_profile_and_stack_test.gd`、`tests/ui/map_camera_pan_bounds_test.gd`、`tests/ui/player_top_bar_fit_test.gd`、`tests/ui/dossier_ledger_portrait_test.gd` 与 `tests/ui/multires_matrix_qa.gd`。

### 家族基础效果与本地经济结算

正式池由 `family_official_buffs.json` 提供，逐项数值见[目录审计](family-catalog-audit.md)。新增 `simple_` 效果时，使用一个本地分支、一个常驻命令和一个同名 `family.city.simple_*` 修正定义。每个来源原位更新，家族威望从基础档到Ⅴ档对增减幅度依次乘以 1、1、1.5、2、2.5、3。文案用 %，说明作用对象和单位。主食、蛋白质和蔬果是三类需求，不能共用一个笼统的食品数值。

| 作用 | 结算和边界 |
| --- | --- |
| 建筑部门、单建筑、商品产量 | 沿用本地生产倍率。建筑要有实际产出，商品要在产出表内。 |
| 跨市场贸易 | 通用和单商品倍率作用于实际发货口的计划量。市场内调拨不算跨市场发货。无对手方、缺货、运力或资金不足时不保证增量。 |
| 生产效率 | 用相同产量的原料耗用表示。通用和单原料倍率作用于配方投入，不调整工人数。 |
| 消费需求与消费效率 | 需求倍率调节消费计划，单位满足用量调节满足同等需求时购买的实物数量。商品须出现在家庭消费计划中。 |
| 满意度与生育 | 全体和职业满意度加成进入本地偏移，仍受生活条件上限约束。生育倍率沿用出生结算。 |
| 资源 | 仅有自然恢复参数的资源进入恢复池。采掘节约只作用于实际消耗储量的配方。煤炭、矿石等节约储量，不改变初始储量，也不让枯竭矿床重新产出。 |

`FamilyEffectCatalog.validate_domain_bindings` 在启动时检查定义、运算、实物对象及消费路径。仅有 stat 注册不能证明生效。新本地修正按分支地块的 GROUP 在经济周期开始时冻结，读档后从修正源重建，地块 0 是有效位置。回归用正式目录对比中性值，另以正式抽取场景核对三条联动。目录变动后应重新检查固定种子的实际候选和到货日期。

## 土地承载力

土地资源目录只登记旱地、水田、牧场和种植园四种承载力。土壤肥力潜势是生成期输入，影响土地承载力的分布。采集营地、野生作物和旱作建筑共用本格旱地额度。水稻、放牧和种植园分别读取各自的资源。轮垦建筑仍可带有单独的木材抽取。

日推使用原有资源恢复流程。建筑的养地效果写入它使用的土地承载力，容量型建筑在生产时按本格资源比例限产，建设审核按已建和待建需求扣除可用额度。开局采集路线使用旱地信号和采集营地配方，开局规划器据此核对食物供给。人口地理容量按主食物产出资源估算。

### 外交面板的双边贸易明细

经济模块在实际接受跨国发货时按两国槽位共同保存最近 20 条货物记录，同日多笔按接受顺序倒排。已发布的 `country_trade_snapshot` 的 `partner_goods` 视图按查询方显示方向、关税或补贴，并按商品汇总开局或读档以来的发货。当天结算后仍可查看。历史只供显示，重置和读档时清空，不参与模拟、存档或国家累计值的计算。验证见 `tests/economy/bilateral_trade_history_test.gd` 和 `tests/ui/diplomacy_workspace_test.gd`。

## 战线宽度、预备队与会战

- Military 后台在接触变化和 PKMI 恢复时按战线 ID、边序重建拓扑。地块在所有战争中共享容量，按方向数做整数前缀差分。每条接触取两端容量较小值，跨河再乘 4/5。空方向的宽度不转给其他方向。水域与不可通行格不用于陆上战线突破。
- 未编入野战军的士兵不提供野战战力，计算地方抵抗时也要从居民总数中扣除。同一地块分配兵力时普通方向权重 2，目标方向稳推 3、强攻 5。炮兵先受兵种上限约束。对每个兵种实际展开宽度 W，前 W 人贡献 100%，之后至 2W、4W、8W 的增量依次贡献 50%、25%、12.5%，再多不增加当日战力。分母保留到最后一步。预备贡献不增加暴露人数。
- 日常推进汇总各方向有效战力。双方都有展开兵力且有一方进攻的方向才参与会战胜率、蓄能和伤亡。没有指令目标时按局部优势、地块编号选突破点。指定方向无人、目标易手或当地进攻部队已全灭时不得借其他方向占领。先冻结所有战线，再扣伤亡，最后转移控制。合并历史按日期累加，组织度和口粮比例按人数加权。
- 预测、AI 和结算复用 measure_front。AI 不求解天数分布。发布只给观察方可见信息，情报不全时不展示精确胜率与天数。每日变化和最近会战变化分列。独立地块战术交战保留原部署、波动规则。
- 临时计划和拓扑不进入 PKMI。当前 PKMI v17 拒绝旧版存档和不匹配的军事目录，失败时保留原世界。征召等待期间仅由对应回执核销待入伍数，禁止在下一次征兵采样时全局清零。
- 原生回归入口为 military_core_selftest_main.cpp。front_density_bench.cpp 按文件头说明单独链接。基准分开测固守、战力输入、日常交战、预测、会战与拓扑重建。会战阶段锁定不可达目标以隔离控制转移开销，不能将该结果当作完整日耗时。
