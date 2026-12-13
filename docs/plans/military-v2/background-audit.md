# M1 军事后台化与发布契约：五项未勾选任务审计

2026-12-14 · 范围：[实施清单](checklist.md#M1-军事后台化与发布契约) 中的 W01、W02、W03、A02、A03，按[原设计](design.md)及仓库前后台分工核对。只审计桌面全域 ACTIVE 的后台执行路径；兼容调度、内联执行不等于后台运行。本次只运行两项静态守卫，其余为源码和既有日志复核，不把旧日志视作当前头部重新运行的结果。

## 结论与建议

| 编号 | 已有证据支持的结论 | 尚缺什么、如何判定 |
|---|---|---|
| M1-W01 | **全域 ACTIVE 非内联路径有充分实现和运行证据。** 军事日结、空闲日处理和事件转发由执行器负责，旧日结入口拒绝第二写者。 | 可按该范围提请验收。若要求覆盖所有启动模式，另列内联及非全域模式的适用范围，不能由桌面通过推断。 |
| M1-W02 | **封口与 D+1 交接有定向证据。** 冻结后顺延、请求身份、终态及拒绝安装均有测试。 | 补当前版本冻结边界测试的完整成功记录；补正额采购在普通业务满队列下跨冷载的唯一成交、唯一确认和清账对照。 |
| M1-W03 | **单次发布和存档一致性有证据，跨查询一致性仍需补证。** D57 旧国家预测曾使合法存档无法恢复，修复后的压力冷载已通过。 | 在连续提交及同日刷新时，强制多次页面查询跨越发布，核对视野、事件、回执和展示版本。要么全取同一帧，要么明确拒绝混用。 |
| M1-A02 | **不能凭日结归属或守卫通过而勾选。** 前台仍能计算资格、同步调用议和估价。 | 对下述入口核清新增与存量，改由后台发布资格、原因和估价，或证明生产路径不可达；用真实入口反例验证。 |
| M1-A03 | **已覆盖固定场景的五种节奏及带负载冷载。** 原 D57 拒绝已在修复后对照；未见这次运行的逐日差异。 | 建议在同一待验收版本归档五组矩阵和压力冷载。历史保存长尾与动员场景 D21 的延迟归因仍独立跟踪，不能由一次通过宣布解决。 |

## 1. 权威日计算与命令封口（W01、W02）

源码路径以下以仓库根为基准。运行日志以隔离工作树旁的 `../military-runtime/` 为基准。

- **执行顺序。** `tools/ci/runtime_advancers.json` 将 Military 登记为 executor。`gdext/src/native_simulation_host.cpp:383–398` 的日尾阶段表在物种之后、视野及触发交付之前调用军事阶段。`native_simulation_host_military.cpp:151–188` 要求全域完成及全域权威请求，读取国家状态、准备环境及探索输入，执行 `should_run → run_day` 或空闲分支，最后转发事件。阶段表由两种执行方式共用，本身不是线程证明。
- **防止双写。** `Project/project-keynes/scripts/simulation/systems/military_daily_system.gd` 的 `should_run` 和 `tick` 均在图接管后退出；`gdext/src/world_ext_military.cpp:459–490` 在执行器持有权威时拒绝同步日结和追赶。`tests/runtime/military_cadence_test.gd`（相对 Godot 项目）逐日检查非内联、后台日标、合法跳日、兼容任务未执行和前台军事步骤；五组证据见第 4 节。它不统计所有 UI 回调。
- **封口与生效日是两层。** 外部请求走 `native_simulation_host_commands.cpp:57–74` 的准入与冻结、`native_simulation_host_military.cpp:84–132` 的入队及边界服务；`world_ext_military.cpp:521–548` 以请求日与允许日的较大值盖章，不提前执行。军事当日计算产生的跨域意图另由 `world_ext_military_digest.cpp:524` 取 `day + 1`；不能把命令受理日等同于实际结算日。
- **封口子项不是整套通过。** `custody-background_daily_self_sufficiency_test.log:1208` 记录 requested=38、committed=37、frozen=38、admitted=39、settled=39。该日志末尾 **7734 项、6 失败**：物种观察天数不足 1 项、叙事选择与交付 5 项。仅引用其封口观测；未据此判定当前版本仍有这六项失败或已修复。
- **交接边界。** `gdext/tests/military_handoff_test.gd` 检查非法封口日、重复请求、伪造状态及拒绝后的原子性；`handoff02.log` 为 `MILITARY_HANDOFF failures=0`。`retire01-army_personnel_lane_admission_test.log` 为 13 项零失败；`expand01-military_payroll_terminal_test.log` 为 75 项零失败。人员准入、军饷终态和零成交 ACK 不等于正额采购满队列整局证明。建议冻结前后分别提交同一类请求，在满载、保存、恢复和重放后逐笔核对原单、实付、入库及 ACK，拒绝重复扣款或重复到账。

## 2. 发布、回执与 D57（W03）

`gdext/src/native_simulation_host_commands.cpp:546–560` 先准备私有军事帧，再随 `_latest_commit` 一次发布。`native_simulation_host_military.cpp:191–205` 从提交读取军事帧，并在视野求解后准备探索数据。`military_atomic_publication_test.gd` 在 `day.commit.military_prepared` 注入故障，核验 D2 未发布时仍读到 D1 日期、修订号、日结结果、归档和事件游标；`atomic01-military_atomic_publication_test.log` 为 11 项零失败。

**不能把单次原子发布外推到多次查询。** `native_simulation_host_military.cpp:128–132` 允许边界准入后重新发布当前提交的军事帧。`scripts/ui/military_view_model.gd::same_frame` 比较 `published_day` 与 `published_revision`，议和页面已有拒绝错帧的分支；尚无证据表明所有跨页面、跨模块组合读取都固定了同一帧。建议在读取 A 后触发同日命令或次日提交，再读取 B，核对显示版本和拒绝路径，不能只比日期。

**D57 断点。** `stress01-military_cadence_replay_test.log` 为 4824 项、1 失败。原档 `test_military_replay_33584/manual_3.pksv` 中 opcode 36、序列 223 的国家句柄为槽 1、代 1；PKCN 已注销该国并升至代 2。`military-resume-57.engine.log:118` 报 `ecp2_restore_failed / restore_command_invalid`，发生在 D58 之前，不是 D21 读边界超时。

当前 `native_simulation_host_military.cpp:157` 经 Economy API 调用 `economy_runtime_military_demand.cpp::retire_military_forecasts`。仅清退已注销或代际不符的国家需求，保留 reset、有效国家需求和 opcode 38 回执；地块易主不等于付款国失效。主线程已确认原档与修复档对照通过；本次另行查阅 `retire01` 冷载日志，未重跑二进制比对。复核入口为 `tools/ci/check_military_forecast_archive.py <原档目录> --candidate <修复档目录>`，两个目录分别是隔离用户数据 `roaming/Godot/app_userdata/ProjectKeynes/` 下的 `test_military_replay_33584`、`test_military_replay_60624`。这证明新档路径，不宣称旧坏档可直接加载。

## 3. 前台判断的反例（A02）

以下是源码可达链，未在本次采集调用栈；没有证据表明这些预览直接写入模拟结果，也未按提交历史判定何时引入。**只读已发布帧与只负责展示是不同要求。**

| 前台路径（相对 Godot 项目） | 发现与验收建议 |
|---|---|
| `scripts/ui/military_conflict_projection.gd:260–287` → `scripts/ui/components/military_army_conflict_rows.gd:144,173`、`components/military/military_war_aim_panel.gd:78` | 根据兵力、句柄及状态在本地合成 `can_declare`，实际影响入口。应消费后台资格和原因；用「显示兵力为零但已发布资格不同」的夹具证明前台不重算。 |
| `scripts/ui/cell_inspector/military.gd:270`、`construction_military_rows.gd:121–145` | 本地组合归属、控制、科技、施工位、已有设施和成本决定 `eligible`，不是单纯标签排版。应验证前台不覆盖后台的拒绝原因和可操作状态。 |
| `scripts/ui/military_peace_view_model.gd:319–348` → `scripts/military/military_facade.gd:438–441` → `gdext/src/world_ext_military_section_public_queries.inc:46–72`（仓库根） | 同步调用 `frame->evaluate_peace` 算价格和意愿；`military_conflict_projection.gd:515` 另有本地估算回退。正常发布帧存在时部分错误会拒绝刷新，不能据源码断言回退必然触发。建议后台按请求及版本返回结果，测试旧响应不得覆盖新条件。 |

另查 `world_ext_military.cpp::stamp_commands`：正 `caller_sequence` 与无调用序号走不同分支，后者可同步执行 `frame->view->validate_command`。需确认正式玩家入口是否均携带序号，不能把测试夹具的无序号路径直接认定为玩家路径。

## 4. 节奏与压力冷载（A03）

| 既有证据 | 本次独立核对结果 |
|---|---|
| `matrix02-military_cadence_test.log`（清单关联 `8585c9a59`） | 普通 1×、最高 10×、停泵 100 ms、后台竞争、组合五组各 80 日；17750 项零失败，五个摘要均为 `116af0538e7e142b75f21b5fe8af2574dd2b29bf0f76898e5b78cbd2347428ae`。 |
| `matrix02-military_schedule_matrix_test.log` | 1520 项零失败；批量组 34 个提交日、26 个显示边界。该组覆盖跨显示帧交付，不把 26 个显示边界当成 34 次完整存档对照。 |
| `retire01-military_cadence_replay_test.log` | 父进程 60624，4824 项零失败。直跑无附加线程，检查点阶段双竞争线程；D20/31/57 手动存档均成功，保存窗口分别完成 1320/1595/1543 个计算块。D42/43/44 的 PKMI 探针均成功。 |
| `test_military_replay_60624/military-resume-{20,31,57}.engine.log` | 子进程分别为 53752、38016、45956，各有 2 个竞争线程，2137/1743/815 项零失败。分别抽核 D21、D39、D59：显示日与后台日相同，`PAUSED`、`inflight=0`、`faults=0`；读边界分别耗时 124838、52729、61600 微秒。 |

`military_cadence_replay_test.gd` 复用 `background_daily_military_replay_test.gd`，从 D20/31/57 后分别比至 D80，父进程要求子进程退出成功且非空结果与直跑后缀一致。`background_daily_self_sufficiency_test.gd::_military_archive_hash` 在同日逐字节比较发布归档加 MDJ1 与后台存档，再计算摘要。时间和计算块数是诊断量，不作为日期或业务结果。子进程检查数不与父进程合并报成单套断言数。

**边界：** 五组矩阵是动员场景；压力冷载是行军与割地场景，不是同一场景的全组合。历史 `mobilize15` 的 D21 `RUNNING` 与 `SAVE_PENDING` 构包是不同阶段。上述通过说明指定场景未复现结果差异，不证明所有机器负载下都不会超时，也未说明历史长尾的根因。

## 5. 本次实际运行的守卫

从隔离工作树根执行，均退出 0，未生成基线或头文件：

```text
python -X utf8 -B tools/ci/check_runtime_advancers.py
runtime advancers: 8 entries, 2 fields, 0 catchup methods, 0 violations

python -X utf8 -B tools/ci/check_script_native_access.py
script native access guard: 1189 scripts; 774 native references; 32 files / 52 file-module pairs / 112 cross-module references; 0 problems
```

前者核查推进者登记、宿主进度字段和生成清单一致性，后者对脚本原生调用做词法识别及基线比较。`0 problems` 不表示零跨模块引用，更不是「前台不做军事判断」的证明。本记录未运行编译、Godot、Git 或 Qodo，不更新清单勾选和阶段审查状态。
