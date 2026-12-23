# Military Runtime（PKMI v14）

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
| 存档 | `military_core_save.cpp`、`military_core_save_write.cpp`、`military_core_save_paths.cpp`、`military_core_save_section_*.inc` | PKMI v14 编解码与事务式恢复 |
| 原生自测 | `gdext/src/military_core_*_selftest*.inc`、`gdext/src/military_core_selftest.cpp`、`gdext/tests/military_core_selftest_main.cpp` | 战斗、宽度、角色、评估、AI 反应、守备、存档等用例 |
| Godot 桥 | `gdext/src/world_ext_military*.cpp` / `*.inc`、`gdext/src/world_ext_military_digest*.inc`、`gdext/src/native_simulation_host_military*.cpp` | 目录解析、digest 采集、意图→Country/Economy 命令翻译、回执、渲染与查询快照 |
| GDScript | `scripts/military/military_facade.gd`、`scripts/ui/military_situation_projection.gd`、`scripts/ui/components/military/*`、`scenes/ui/military_workspace.tscn` | 只读已发布帧的界面；战局 / 军团 / 军备三页 |

## 2. 权威与时间线

- `pk::MilitaryCore` 是军事状态的唯一权威。每个模拟日 D 读取已提交的 Country/Economy 摘要，发出 D+1 意图；模拟判定与计算全部在后台执行器完成，前台只读已发布帧、转发玩家命令。
- 所有计算只依赖种子、内容与已封口命令；机器负载只影响完成时间，不改变生产、消费、价格或命令生效日。冷读档续跑与直跑逐字节相同。
- 界面不读实时模拟状态；观察国可见的敌情按 `military_sight` 过滤，分为完整、部分与未知三态。

## 3. 当前规则摘要

- **编制**：只保留军团编制，兵种配比随军团定额；已删除全国份额与旧模板/预留面板。
- **战斗**：单边战斗由 `military_core_combat.h` 的纯函数计算；支持多方向分摊与两面夹击；上阵顺序固定，战斗宽度来自目录（缺项、非正数、递减、错误长度均拒绝）；炮兵占线 30% 上限并加权破城；步兵守线、机动兵突破（夺格后给相邻格突破加成）、炮兵破城；伤亡统一结算；驻军参战并从经济侧士兵队列扣减。
- **守备**：地方守备为地块人口的 0.8%（`kLocalDefenceBp = 80`），乘最强线列兵种防御与筑城/民兵科技；城市陷落且无退路时守军 40% 阵亡、60% 解散归入人口，全部通过意图同步经济侧。
- **战线**：边境按可达性划分成段；空闲军团可开辟能走到的新战线（途中变化会拒绝并提示）；战时只允许战线级“固守/推进/强攻”和增派/减少军团，地块级微操被拒绝；战线后勤优先级已删除，补给按需分配。
- **评估与发布**：`assess_front` 给出优势比、判定、最短/最长天数（含首支军团抵达时间）、因素列表与目标格；观察国发布 `open_front_options`（含 `enemy_heads_min` / `enemy_known`）、`neighbor_outlooks`、`deployments[].ration_delta` 与仅观察国可见的 `front_map.verdict`。
- **和议**：战争分为会战、占领与伤亡之和；割地按领土占比计价；AI 求和提案、强制事件、暂停与答复由外交侧统一实现，军事侧负责估价、条件检查并执行和约；只有在存在对应提案时才接受 `peace.respond`。
- **AI**：各国错峰 30 日主决策；战时每 7 日；开战、失地与新建战线次日紧急响应。预算按收入、国库与支付率决定；兵营选能一次容纳缺口的**最小**可用类型（放不下时取最大）；收入养不起一个兵但国库有 5 年军饷时至少保留 2 人守军（`kHomeGuardYears = 5`）。宣战前按**可见**敌军全军与最易突破边境格计算优势比，低于 42%（`kInvasionOddsBp = 4200`）不宣战；不再使用单独的兵力比例前置条件。战局无望且半年无进展（`kPeaceWhiteFutileDays = 180`）时主动白和。

## 4. 存档（PKMI v14）

- 头：`magic "PKMI"`、`version 14`、`catalog_hash`、`seed`；段 1～29，军团段 `CRP4`。旧版本（< 14）明确拒绝，不再迁移。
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
