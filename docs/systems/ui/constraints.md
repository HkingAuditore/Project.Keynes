# 界面（UI）系统 · 专项开发约束

> 所属域：[docs/systems/ui/README.md](README.md) ｜ 总索引：[docs/architecture/feature-guides.md](../../architecture/feature-guides.md)
> 只在改到本域对应功能时阅读；跨模块通用规则见 [development-guide.md](../../architecture/development-guide.md)。

## 氏族纪事与新手引导

普通战役新开局和读档后均隐藏「氏族纪事」入口，教程结业后保留手册入口。教学从主菜单「新手教学」进入《氏族的黎明》。序章走固定地图与正式新局初始化，其余七章从随包的 PKSV 进入独立练习。剧本使用简单难度、河谷母城、开局征召兵前置、战士营地建材、研究点与一次理念抽取机会。立族、营造、研究、派遣、编组和外交均由玩家确认。

课程顺序、手册目录与提示共用 `dawn_chapters.gd`。序章先练习暂停，第一次营造后再学倍率。载入标记为 `dawn_checkpoint` 的章首后暂停，留出阅读时间，其他存档按保存时的时钟恢复。长老卡在正式待答时让位，等待命令结算时提供「继续时间」。章首、战役和练习不得替玩家下令。

- 立族前说明河谷环境与「收起看图」，确认后沿用所选家族卡上的家风预览。政务页收起国策候选后，提示「查看候选」，直接回到原有选择。不要把已经付过点数的候选误报为暂不可抽取。
- `ClanGuideRoutes` 定位当前入口，`DawnCoach` 管理提示与卡片，`dawn_guidance.gd` 从已发布的面板数据取观察值。人口、资源、物资、职业收支四步要求打开相应地块的具体条目，商品要与产出匹配。职业明细待发布时沿用界面已有的待处理状态。卡片与详情共用同一行，避免暂停期间引用旧列表。
- `ClanGuide` 记录正式操作与结算。首次投资按地块同类经营组比较建筑数、到岗和产出，要求结算日期和代次推进。再投资与调税均核对请求。调税课只追踪本次全国默认所得税，指向其他税种或区划时先引导切回正确范围。税收卡区分首次前后对照和最新实收，恢复税率也需等待生效。
- 课程与手册按 `dawn_chapters.gd` 的 `SKIP` 共用跳过关系。跳过前先说明连带影响，跳过后只有教学放弃等待，不撤销玩家指令。后到回执不得覆盖跳过记录或唤回之前的任务。查手册直接进入当前章节，可查阅其他章节。结束本局引导要确认，暂时收起保留书签和进度。
- 仅教学派遣默认 1 人，地图只标已探索的候选地。政务练习按名录所选项的地块清单核实新地归属，随后核对母城所在区的改名结果。散地标题与满意度说明都采用已发布的市场范围，教学局为全国共同市场，按行政区分市场时为单格本地市场。家族名录或聚落统计尚待发布时，将等待标志传给国家面板，不缓存半成品。保持暂停也应收到完整卷宗，选中地块并收到数据后才能进入改名。编制练习要求这次新建或编辑的 2 名征召兵编制已有兵员到岗。行军第一次选格预览，再点同一格确认，选点期间连续点击交给行军操作。核对该军团在新聚落的驻地、行军人数和发布日期后再讲军饷。
- 结业前在开拓队建立的新聚落独立查一次物资。先不指路，求助后可定位。点中同格驻军可主动切回该聚落。军团选点中不代发指令。供需题与物资详情共用显示模型，按显示精度比较总需求和市场供给，包含采购和日均进口。新地尚未建立时略过本题，旧档已结业的玩家不再补做。

`player_view.clan_guide` v3 保留 v1、v2 读取，保存教学模式、剧本版本、步骤、基线、在途请求与结果。旧版布尔编组标记不能证明军团身份。新版记录先校验再安装，非法进度整体停用。普通、连续教学、练习和章首快照使用独立目录。升级 PKSV、领域存档版本或教学开局规则后，先编译与当前脚本匹配的扩展，再从仓库根目录运行 python tools/ci/dawn_presets.py --rebuild。可用 --godot 指定 Godot 编辑器可执行文件。工具在临时存档目录内从序章走正式战役，生成章节快照，再从另一临时目录逐章载入、完成、毕业读档。全部通过后才替换 data/world/dawn 下的随包文件。把新快照和版本变动一起提交。--dry-run 只试生成和验证，默认只验证随包快照。run_regression_checks.py --roundtrip 包含随包验证。玩家的战役、练习和个人检查点按正式存档兼容规则处理，破坏性升级需要单独的旧档迁移。图形模式配置 PK_FAMILY_CAPTURE_DIR 可检查四种尺寸。

派遣以 `expedition_handle` 跟踪，筹备和出发共用同一条记录。筹备取消、目标丢失、返程、迁入已有领土时移除对应队伍。仍有队伍在途时继续等待，最后一支退出后恢复派遣引导。首次成功落户记下目标地块并结束跟踪。

检查 `tests/game/clan_guide_test.gd`、`tests/game/clan_guide_journey_test.gd` 与 `tests/game/game_save_roundtrip_test.gd`。给旅程测试设置绝对路径 `PK_SAVE_DIR`，使用以 `journey-guide-` 开头的专用空目录可执行途中存读档。图形回归可设置 `PK_FAMILY_CAPTURE_DIR` 保存各章截图。

## 国家面板按进程开放

- 国家提交时必须立即检查选中格的已绘制视野、归属和可用页签。全量和稀疏领土差分都要保留转出、转入双方的槽位，以覆盖同国其他地块变化导致的行政区卡更新。缺少旧归属或选中格越界时保守重建，已随视野或操作上下文重建时避免重复执行。无关国家的变化仍要通知外交、边界等全局订阅者。
- 国家名与科研提示从当前开局报告读取有效的起始格，再查询已发布的归属。避免逐日深复制开局报告，也不跨会话缓存起始格或所属国家。专项见 `ui/inspector_territory_refresh_test.gd` 和 `ui/country_hud_context_test.gd`。

`scripts/game/country_panel_access.gd` 由 PlayerController 持有，记录本局已经开放的界面。玩家本人成功落户无主地的 `CLAIMED` 回执开放政务。筹备、出发、迁入已有领土和返程均不计。已提交科技 `tech.military.war_bands` 开放国家军事、地块军事页及相关入口。后台视野结算发现已探索格由其他国家持有时发布 `discovered_foreign_country`，同一玩家后续视野帧保留该信息，关闭迷雾显示不会伪造探索。

三个入口独立开放。已有顾问发布帧时，按该帧的权限静默恢复。旧的 `player_view.country_panel_access.opened` 或提前抵达的开拓回执不能越过这一帧。只有无顾问记录的旧档才沿用已保存的开放历史。更早缺少该字段的旧档沿用领土数大于一时的界面兼容逻辑。玩家主动打开 `ideology` 按政务检查，后台要求答复的理念候选可以临时进入理念页，结束后收起仍锁定的政务面板。教学和提示开关不授予权限。

检查 `tests/ui/country_panel_access_test.gd`、`tests/ui/vision_solver_test.gd`、`tests/runtime/vision_fog_command_runtime_test.gd` 和 `tests/runtime/military_early_start_test.gd`。

## 国事总览与顾问

普通战役的入口与主动提醒见 [玩法说明](../../design/advisory-council.md)。总览避让教学、正式待答、过场和编辑中的工作区。点击候选仅定位原入口，不能提交命令、替换派遣草稿、选人或改变时钟。地图标签同时服从后台候选与当前绘制可见性。不同屏幕方向均需核对抽屉和可点范围。

后台负责排序、权限、人物利益和观察窗口。前台消费同一日发布的结果，数字更新保留原位置，署名使用记录内的人物快照。时间点用 WorldClock 换算，时长保留天数。角色兼任时合并署名并保留各项利益说明。已读位置随玩家视图保存，旧显示批次不得冲掉玩家刚设置的永久保留标记。

科技页只在当前可展示节点的效果摘要标注顾问意见，产业页只在对应地块和行业标注依据。地图、候选、研究队列与原位文案共用国事总览的发布结果。面板已有派遣草稿、正式待答或教学时不可用定位动作绕过。多笔成功交易可合并显示，受阻项必须逐笔保留原因。

军事入口的锁定提示只使用后台发布的 `war_status`。在可研究、已排队或待生效之前隐藏前置科技名。母城的产业与财政意见先比较全部候选报价，展示的三项须包含两个意见所指的行业。开拓的地点变化按目标地块去重，同日只提示一处新地点，原报价留在记录内。重新询价要按最新候选核对，保留编辑中的派遣草稿。

营造分别显示每座报价、实际开工与实付、竣工凭据和当地同业变化。兼容旧单时只显示已核实的信息。年报只在本国、本地正式显示的页面附带同一结案年的施政记录。年报年份从 1 开始，年度摘要的年序从 0 开始。明细每次展开八条，年度合计包含已归档事项。切换和展开不改变已读序号、待答状态、复制正文或润色稿。

国库页的预览不能充当采用凭据。晋升必需科技的缺口优先于普通条件计数，物资沿用晋升页的计量单位。科研生产机构只能从仍在发布的候选定位，进入时按名称筛选原建造窗口。历史保留当时的用料缺口，防止用现价补写。WorldClock 将日序映射到月日时先乘后做整数除法，保证正常年历连续。

验证入口为 tests/game/council_journey_test.gd、tests/game/council_ledger_test.gd 和 tests/ui/council_routes_test.gd。旅程测试使用名称含 journey 的隔离存档目录，PK_COUNCIL_RECALL 设为 1 可走一队返程分支。tests/game/council_trade_campaign_test.gd 对照付款日存读档前后八天的完整建议，tests/game/council_long_campaign_test.gd 使用正常年长验证八年归档。tests/game/council_budget_campaign_test.gd 覆盖同日多次调整、沿用与超额拒绝、十二天存读档对照、零实付与有实付的科研、建材受阻和正式军事入口。测试目录沿用仓库 .gdignore。

## 玩家操作反馈

地块检查器首次构建、换日补丁与切换到地理页均通过 cell_inspector_live_projection.gd 组装地理分区。物种和自然资源共用本次组装的观察者科技与建筑可用性，下一次组装重新读取。按已绘制帧确定可见性，已探索但当前不可见的地块不得请求当前资源储量。测试见 tests/ui/inspector_geography_semantics_test.gd。

普通地理页定期刷新时，在已绘制地图上只构建一次补丁，当帧更新页头、GDP 和操作项，下一次 process_frame 仅应用已构建的地理分类。不能再构建一次，资源日变化会在采样时更新前值。切换地块、地图、页签、视野或刷新代次后丢弃旧回调。强制刷新、打开详情、军事工作区和其他页签沿用同步路径。回归见 tests/ui/inspector_geography_frame_test.gd。

界面按命令结果和已发布的业务状态更新按钮、数字及列表。常规操作成功时收起旧错误，避免用提示条重复报告提交、排队或结算过程。保留二次确认、下一步操作、实际行程状态、失败原因和会影响决策的生效时间。状态判断使用结果码或状态字段，避免匹配显示文字。回归同时检查成功时提示行收起、失败时有具体原因以及连续操作可用。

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

## 国家名与城市名改名

玩家可以随时给本国改名（国家面板标题下的「改名」）和给本国城市改名（地块检查器标题下的「改名」）。前台只提交请求，判断和生效都在后台，下一个结算日生效；改名结果不依赖机器负载。

- **国家名**：命令 `country.rename`（`PlayerCommandValidation.COMMAND_COUNTRY_RENAME`）→ `CountryFacade.rename_country` → Country 的 `RENAME_COUNTRY`。名字去掉首尾空白后非空、少于 64 字节；界面输入框限 20 个汉字。入口控件是 `scripts/ui/components/country_rename.gd`。
- **城市（聚落）名**：命令 `economy.settlement.rename`（`COMMAND_SETTLEMENT_RENAME`）→ `EconomyFacade.rename_settlement` → `DCWorldExt.queue_settlement_rename(cell, country_handle, name, effective_day, sequence)`。入口只检查名字形状（非空、不超过 63 字节、无控制字符）和国家句柄是否有效，然后追加到经济运行时带互斥锁的待办列表；经济 owner 线程在生效日的 epoch 开头按 `(effective_day, sequence, order)` 顺序执行，所以同一天两条同名改名由 sequence 决定谁先生效，与到达先后和机器负载无关。
- **后台在生效日拒绝**（`settlement_rename_results()` 按 sequence 报告，检查器下一次刷新时读到并提示）：`settlement_rename_not_owner`（格子当天不属于提交请求的国家）、`settlement_rename_duplicate`（与任何现存聚落名重名，包括玩家起的名字和别的格子的自动名字）、`settlement_rename_no_settlement`（该格已不是有名字的城市）。改回该格自己的自动名字等于清除自定义名。
- **状态与存档**：自定义名存放在 `SettlementStore.custom_names`，自动生成的名字仍占着名字空间（保证存档里只存组件 id 时不会读出两个格子同名）。聚落降级失去名字时自定义名一并清掉，重新长成会拿新的自动名字。自定义名进入状态哈希，但只在存在时才混入，没改过名的世界哈希不变。自定义名和未到期的改名一起存在 ECP2 owned-state 的 `OWNED_SETTLEMENT_NAME_BLOCK`（块号 17，块内版本 1），只有存在改名时才写出；存档流程见 `economy_runtime_continuation_checkpoint.cpp`，owner 交接时晚于存档入队的请求按 `order` 带过去（`economy_authority_transfer.cpp`）。
- **验证**：`tests/country/settlement_rename_test.gd`（原生行为：被拒绝输入、生效日、重名、归属、降级清名、同日顺序、ECP2 往返与状态哈希）、`tests/ui/rename_controls_test.gd`（两个控件）、`tests/game/module_projection_boundaries_test.gd`（命令校验的拒绝输入）。

## 军事界面命令

建造目录统一发起民用 `construction.build` 和军事 `military.state.build`。民用受国库营造权控制，军事项目按已解锁科技开放。地块军事台账负责设施现状、维护和拆除。兵营和三类保障设施每批占一个施工位，城防与军校只允许单座升档。

国库营造在扣款准备阶段遇到 `country_economy_asset_country_plan_pending` 时，账本停在原订单，等国家日计划提交后继续。等待期间不扣款、不启动工程、不发失败回执。资金或建材不足仍按原规则拒绝。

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
进入前三阶的首次复查间隔分别为 14、12、10 个游戏日。四阶组织度门槛分别为 30%、45%、62%、78%。
抗议、示威、叛乱还分别要求 38%、54%、70% 的动员力量。首都可以请愿和罢工，最高到示威。
人口页依据已发布的首都标记说明这一限制。顶栏和告警条共用国家汇总的 `unrest_cell_count`，
示威或叛乱按地块去重，含首都。国家句柄低 32 位直接对应槽位，0 号槽位有效。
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

- 玩家领地进入或退回不满、抗议、示威时，后台按事实游标写入史册，列出日期、地点、职业和新阶段。
  阶段记录带 `notice_only`，既无玩家选择也无结果页。恢复当前阶段和复查失败的选择不会补写历史。
- 只有第一阶不满的可选干预保留约 1.5% 抽样、普通事件间隔和 540 日干预间隔。最近一次干预的
  展示日保存在 `stratum_unrest.last_soft_popup_day`。冷却和抽样不影响史册。
- 升到第二阶请愿、第三阶罢工时逐项入队，不受上述冷却和抽样限制。遵守事件类别与 GM 设置。
  默认显示地图提示，点击后再暂停。示威优先于请愿，两者可暂时代替普通提示，不重置普通事件间隔。
  原提示恢复时保留原截止日。换主、阶层消失、阶段变化或进入独立流程时，撤下失效干预。
  已封存的选择在结算前再验证归属和阶段，过期的让步、收买不会付费。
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

## 部队指挥 UI（2026-11-10）

预览草稿归 `PlayerController`，命令仍走军事 facade；`MilitaryDossier` 固定指挥区通过
`GameUIManager.update_military_arm_order` 事件更新。move/area 确认前重验路径，失败保留草稿；
探路草稿只生成中心 + 半径的 `cells`，不调用 `preview_path()`，中心不可直达仍可提交。每日只写值，
同身份刷新不重建节点。交互与验证边界见 `docs/systems/ui/military-army-controls.md`。

军事 UI 的显示层改动保持同一边界：主军事卷宗、地块军事页、部队/战线档案只读
`MilitaryViewModel` / `CellInspectorViewModel`；地图工具条只切换 `MilitaryMapLayers` 的
单层可见性，不直接查询或写入 MilitaryCore。按钮使用语义纸贴图标、44px 以上热区和显式
焦点链；训练行只展示目标兵种、人数、进度和剩余天数，不把“源自某职业”当成玩家决策字段。

地图军事视觉也只在表现层扩展：部队纸旗、交战纸章和 frontier grain 位图由
`MilitaryArmyTokenLayer` / `MilitaryBattleLayer` / `MilitaryFrontLayer` /
`MilitaryOccupationLayer` 的 shader 消费，不改变快照字段、军事状态、迷雾判定或存档。
真实渲染必须用 `military_formation_map_visual_harness.gd` 验证；仅通过 headless 不代表 shader
在图形后端可用。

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
  汇总物资大类的供需净差（正负百分数 + 中轴双向平衡条，有效供给为所属市场成员的
  `offered_supply_ema` 与已到货 `trade_import_ema` 之和；`trade_inbound` 仍是在途量，
  不并入当前供给，内部单品严重短缺触发告警色）与加权物价偏离（相对成本锚的正负百分数），并按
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

## 玩家 UI 文案精简

- 状态标题已表达结论时，tooltip 不再附同义解释；干旱、洪泛只显示状态名。
- 数值告警保留具体对象、程度及数据日期；禁用原因、后果、量程和图例语义必须保留。
- 工具栏用短标题表达用途；风向/洋流保留颜色与强度映射，不重复“显示各地区当前……”；
  军需路线、区域任务等范围含义写入标题。
- 空资源不插入“自然资源”空节；未识别资源的科技限制仍显示。条件列表不再附“完成以下条件”引导。
- 删除说明时同步收缩提示框、隐藏空注脚。地块告警按内容尺寸贴边定位，不保留固定 270px 宽度。
- 年报复制全文使用展示单位；不附重复的原始整数账目和内部缩放因子。

## 2026-12-13 · 家族界面信息精简

家族界面只在需要下一步操作时提示。族谱单页不显示分页，空结果不显示零计数，不常驻路线说明。效果与生效状态合并，双效果不得串标；条件、代价、进度及真实拒绝原因不能因精简而消失。派遣详情已显示选中分支的规则时，路线栏只留起讫点；同日族谱的稳定身份、出发格和句柄均相符，钉选才暂收规则，保留实时进度和生效状态。切换预览、进入进展页或关闭后恢复手动折叠偏好。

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
