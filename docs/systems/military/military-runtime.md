# Military Runtime（PKMI v15）

本文只描述当前代码。更早的 PKMI v4～v11 说明（主线程推进、全国份额、旧后勤与旧界面组件）已被本版替代；规则与取舍见 `docs/plans/military-v3-plan.md`，跨模块接口见 `docs/plans/military-implementation-contract.md`。代码与文档不一致时以代码和原生自测为准。

## 1. 文件地图

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 冻结 POD | `gdext/src/military_bridge.h` | `MilitaryTerrainInput`、`MilitaryWorldDigest`（D 日已提交视图）、`MilitaryCommand`、`MilitaryIntent`（D+1 意图）、`MilitaryEvent`（40–47）、`MilitaryIntentReceipt` |
| 核心声明 | `gdext/src/military_core.h`、`military_core_front_decl.inc`、`military_core_personnel_decl.inc`、`military_core_budget_decl.inc` | `MilitaryCore` SoA 状态与分模块成员声明（每个源文件 ≤ 799 行） |
| 核心内部 | `military_core_internal.h`、`military_core_stores.h`、`military_core_catalog.h`、`military_core_combat.h`、`military_core_front_views.h` | 定点乘除、确定性随机、目录结构与版本、单边战斗纯计算、战线评估视图 |
| 日常推进 | `military_core.cpp`、`military_core_section_day.inc`、`military_core_section_state_hash.inc` | `step_day` 编排、命令提交与校验、状态哈希 |
| 军事集团 | `military_core_corps.cpp`、`military_core_corps_reinforcement.cpp`、`military_core_mobilization.cpp`、`military_core_deployment.cpp`、`military_core_personnel*.cpp` | 军团编制、定额、训练、补员、动员、驻军与人口对接 |
| 战线 | `military_core_fronts.cpp`、`military_core_front_orders.cpp`、`military_core_open_front.cpp`、`military_core_front_journal.inc`、`military_core_field_orders.inc` | 边境段、战线、推进/固守/强攻、开辟新战线、命令与日志 |
| 战争与战斗 | `military_core_war.cpp`、`military_core_war_aim.cpp`、`military_core_war_section_*.inc` | 多方向分摊、夹击、炮兵加权、会战回放、夺格/撤退/歼灭、战争分、和议/赔款/吞并、宣战评估 |
| 后勤与财政 | `military_core_logistics.cpp`、`military_core_logistics_section_*.inc`、`military_core_payroll.cpp`、`military_core_budget.cpp`、`military_core_maintenance.inc` | 按需分配（无优先级/运输政策）、军饷、预算、维护与失修 |
| AI | `military_core_ai.cpp`、`military_core_ai_corps.inc`、`military_core_ai_local_muster.inc` | 国家军事议程：预算、兵营、军团定额、战线命令、宣战与求和 |
| 存档 | `military_core_save.cpp`、`military_core_save_write.cpp`、`military_core_save_paths.cpp`、`military_core_save_section_*.inc` | PKMI v15 编解码与事务式恢复 |
| 原生自测 | `gdext/src/military_core_*_selftest*.inc`、`gdext/src/military_core_selftest.cpp`、`gdext/tests/military_core_selftest_main.cpp` | 战斗、宽度、角色、评估、AI 反应、守备、存档等用例 |
| Godot 桥 | `gdext/src/world_ext_military*.cpp` / `*.inc`、`gdext/src/world_ext_military_digest*.inc`、`gdext/src/native_simulation_host_military*.cpp` | 目录解析、digest 采集、意图→Country/Economy 命令翻译、回执、渲染与查询快照 |
| GDScript | `scripts/military/military_facade.gd`、`scripts/ui/military_situation_projection.gd`、`scripts/ui/components/military/*`、`scenes/ui/military_workspace.tscn` | 只读已发布帧的界面；战局 / 军团 / 军备三页 |

## 2. 权威与时间线

- `pk::MilitaryCore` 是军事状态的唯一权威。每个模拟日 D 读取已提交的 Country/Economy 摘要，发出 D+1 意图；模拟判定与计算全部在后台执行器完成，前台只读已发布帧、转发玩家命令。
- 所有计算只依赖种子、内容与已封口命令；机器负载只影响完成时间，不改变生产、消费、价格或命令生效日。冷读档续跑与直跑逐字节相同。
- 界面不读实时模拟状态；观察国可见的敌情按 `military_sight` 过滤，分为完整、部分与未知三态。

## 3. 当前规则摘要

- **编制**：只保留军团编制，兵种定额与装备配比随军团保存；已删除全国份额与旧模板/预留面板。见下节“兵种与装备”。
- **战斗**按[战线宽度、预备队与会战](../architecture/feature-guides.md#战线宽度预备队与会战)结算。战线的日常推进、会战与预估共用局部部署。炮兵最多占三成正面，机动兵提供突破动量。未编入野战军的士兵不参加战斗，也不计入地方抵抗。独立地块交战沿用战术宽度。目录拒绝缺项、非正数、递减或长度错误的宽度表。
- **守备**：地方守备为地块人口的 0.8%（`kLocalDefenceBp = 80`），乘最强线列兵种或已到时代的手持兵器防御与筑城/民兵科技；城市陷落且无退路时守军 40% 阵亡、60% 解散归入人口，全部通过意图同步经济侧。
- **战线**：边境按可达性划分成段；空闲军团可开辟能走到的新战线（途中变化会拒绝并提示）；战时只允许战线级“固守/推进/强攻”和增派/减少军团，地块级微操被拒绝；战线后勤优先级已删除，补给按需分配。
- **评估与发布**：`assess_front` 给出优势比、判定、最短/最长天数（含首支军团抵达时间）、因素列表与目标格；观察国发布 `open_front_options`（含 `enemy_heads_min` / `enemy_known`）、`neighbor_outlooks`、`deployments[].ration_delta` 与仅观察国可见的 `front_map.verdict`。
- **和议**：战争分为会战、占领与伤亡之和；割地按领土占比计价；AI 求和提案、强制事件、暂停与答复由外交侧统一实现，军事侧负责估价、条件检查并执行和约；只有在存在对应提案时才接受 `peace.respond`。
- **AI**：各国错峰 30 日主决策；战时每 7 日；开战、失地与新建战线次日紧急响应。预算按收入、国库与支付率决定；兵营选能一次容纳缺口的**最小**可用类型（放不下时取最大）；收入养不起一个兵但国库有 5 年军饷时至少保留 2 人守军（`kHomeGuardYears = 5`）。宣战前先由 `war_desire`（门槛 `kWarThreshold = 25`，估算敌军至少不强于己方、单次体量威慑上限 `-20`、盟友威慑每国 `-15` 上限 `-30`、关系/战利品/财政修正）与最易突破边境格优势比（`kInvasionOddsBp = 4400`）联合判断；兵力估算使用目击、边境人口与总人口 1.5% 常备下限（`kPopFloorBp = 150`），不再直接按和平上限 5% 封底。外交 AI 仅在关系较好且无战意时签/续互不侵犯（`NAP`），满 1 年且关系恶化或战意高昂时会主动毁约并遵守 1 年违约冷却。战局无望且半年无进展（`kPeaceWhiteFutileDays = 180`）时主动白和。

### 兵种与装备（2026-12-25）

- 兵种只表示组织方式：民兵（`tech.military.war_bands`，免训，军饷 0.7）、征召兵（`tech.military.conscription`，训练 20 天，军饷 0.85，随动员规模缩放）、常备军（`tech.military.standing_army`，训练 50 天，军饷 1.0）。熟练度按装备复杂度三档：85/60/35、95/85/65、100/100/100%。
- 装备分兵器、护甲、机动三组，每组占比合计不超过 100%。目录在 `military_catalog.json` 的 `gear`，每件对应一种经济货物，可带科技升级。命令与存档中装备键为 `兵种数 + 装备序号`，值为万分比。
- 效果按军团汇总（`military_core_gear.cpp::gear_effect`），不逐人分配到兵种；实到数量决定实际占比。熟练度取军团内人数最多的兵种。
- 火炮形成独立炮兵臂；机动装备占九成以上才提高行军速度；火炮占比超过 5% 而车辆不足时减速三成。
- 目录带装备时，民兵不再乘时代系数（`militia_scale_q16`）。
- AI：有常备军用常备军，否则征召 60% + 民兵 40%，否则民兵；每组装备选单位价格收益最高者。
- 换装：缺的先从首都库存拨，再向市场买。新装备到多少，被替换的旧装备才退回多少；同组备用装备按时代从新到旧顶替缺口（`gear_in_use`）。完全没有可顶替的部分按徒手计。
- 补给消耗按实际在用的装备算；采购同时为在途装备备货。

### 战线节奏与地图反馈（2026-12-25）

- 推格节奏：推进基准 `kFrontBaseSkirmishDeltaQ16 = 3276`（约 5%/日），无人抵抗时下限 `kFrontMinUnopposedDeltaQ16 = 3932`（6%/日）。6:4 兵力、攻方推进对守方固守的自测中位 16 天（p10 12、p90 24）。结算与天数预估共用 `MilitaryCore::measure_front`，预估传入视野掩码。
- 夺格后，以该格为目标的战线推进值归回 50/50，不把积累带到下一格。
- 发布字段：地图快照 `front_bulge`（每条接触边向争夺格压进的量）；`front_map` 增加 `target_cell`、`days_min/max`、`battle_cell/age/won/our_losses/enemy_losses`。
- 前台：`military_war_notices.gd` 对比相邻两次已发布快照得出当日战报（首帧、读档、换视角只记基线）；`military_war_fx_layer.gd` 画会战弹窗、冲锋、占领扫色和被占地块旗帜（减弱动效时只留静态弹窗）；`ui/game_ui/military_war_feedback.gd` 补地名并合并成一条战报提示。只含玩家本国的战线与占领。

### 地图指挥（2026-12-25）

- 点己方活动战线打开地图小卡（`military_front_popup.gd`）：战况判断、推进条、预计天数、利弊、缺口入口、命令与可增派军团；“完整战况”进原军务档案。敌方、失活或过期帧的战线仍走档案。
- 按住己方军团旗拖到战线即增援（`game/military_corps_drag.gd`）：拖动中显示已发布报价的抵达天数与口粮变化，或不可达原因。鼠标即拖即用；手指需长按，快速滑动仍平移地图。
- 只发既有命令 `front.set_order` 与 `corps.deploy_batch`；接线在 `ui/game_ui/military_front_routes.gd`。回归：`tests/military/military_front_card_map_test.gd`。

## 4. 存档（PKMI v15）


- 头：`magic "PKMI"`、`version 15`、`catalog_hash`、`seed`；段 1～29，军团段 `CRP4`。旧版本（< 15）明确拒绝，不再迁移。
- 升级版本时必须同步：`gdext/src/military_core_catalog.h` 的 `PKMI_VERSION`、`scripts/game/save_archive_contract.gd` 的 `PKMI_SCHEMA`（及新增段时的 `MILITARY_LAST_SECTION`）、`gdext/src/military_core_navigation_selftest.inc`；原生 round-trip 与 120 日推进仍须通过。
- 灭国当天未结清的税款/退款由继承国承接（`country_core_settling_slot`），已灭国家不能再支出。

## 5. 验证

- 原生自测：`tmp/st.sh`（直接编译 `military_core_selftest_main.cpp` 并运行，约 1～2 分钟），当前 3738 项通过。
- 运行时与界面：`tests/runtime/military_*.gd`、`tests/military/military_ui_test.gd`（真实鼠标/键盘/触摸，1280/1600/1920 与手机横屏，60 天刷新不重建节点）、`tools/ci/run_regression_checks.py --import --roundtrip`。
- 多种子平衡统计：`tools/ci/military_seed_sweep.py`（驱动 `tests/runtime/military_seed_sweep_test.gd`，每局独立用户目录；种子、天数、时代、国数由参数控制；无人干预，玩家国交给 AI）。已在石器、王国、启蒙三档各跑 16 种子 × 3 年，结论见 `docs/architecture/feature-status.md` 的军事 3.0 条目。
- 架构守卫：`.github/workflows/runtime-checks.yml` 列出的全部 `tools/ci/check_*.py`。

## 6. 已知问题与边界

- **经济侧人口守恒崩溃（已修复，2026-12-23）**：此前在纪元间隙中，`COMMAND_ADD_POPULATION` 将活跃人口槽扣至 0 时排入 `STRUCTURAL_REMOVE_EMPTY`（槽位仍保持 `active=1`），同纪元间隙的 `COMMAND_ARMY_DISEMBARK` 通过 `allocate_slot` 复用该槽写入幸存者后，次日 `STRUCTURAL_COMMIT` 未判断 `population[source] > 0` 便调用 `release_slot` 抹除活人，导致王国 `seed 39` 第 401 天触发 `population_conservation_failed`（`population_error=-1`）。已在 `gdext/src/economy_runtime.cpp` 根治（`STRUCTURAL_REMOVE_EMPTY` 跳过已回填的存活槽位，并在纪元外 `COMMAND_ADD_POPULATION` 非零变更时置 `_opening_audit_force_full = true`），并补入原生回归测试 `remove_empty_skips_refilled_living_slot`；复跑王国 16 种子 × 3 年扫盘 16/16 有效、0 崩溃。
- **既有失败（非军事）**：`military_unit_unlock_consistency_test`（`gunsmithy.tres` 多要求 `tech.timber_sawing`，经济侧资源）、`ui_scene_structure_test` 16 项（外交页、宣战横幅、调试页的控件构造方式）、`military_native_binding_test` 的大场景 p95 ≤ 2 ms（基线约 8 ms）。
- 后期时代统计用“小经济 + 直接授科技”采样，军团规模只有 2～15 人，不能代表完整长局的后期兵力；真实跨时代结论以长期场景为准。
- P5B 的“5 名试玩者”验收需要真人，尚未进行；与外交分支的合并与 AI 求和事件联调待对方提交后完成。
