# 模块地图

改一个模块前先在本页找到它的文件、门、存档段、测试和 skill，再读对应文件；不用通读其他模块。
本页的路径由 `tools/ci/check_module_map.py` 检查是否存在，文件改名或搬迁时同步改这里。
规则见 [module-boundaries.md](module-boundaries.md)，改法见 [development-guide.md](development-guide.md)。

## 按任务找入口

| 要做的事 | 先读 | 必跑 |
|---|---|---|
| 改某个模块内部的公式或行为 | 下表中该模块的所有者文件和 skill | 静态护栏；改了 C++ 再检查重复运行一致；不改行为时与改前临时候选对照 |
| 让模块 A 用模块 B 的新能力 | [development-guide.md](development-guide.md) 的“改一个模块”，`gdext/src/<B>_api.h` | `tools/ci/check_module_api.py`、`tools/ci/check_cpp_deps.py` |
| 新增跨模块读取或请求 | [development-guide.md](development-guide.md) 的“跨域读取与请求” | `tools/ci/check_committed_views.py`、`tools/ci/check_resolve_apply.py`、`tools/ci/check_cross_domain_inventory.py` |
| 新增或修改存档字段 | [development-guide.md](development-guide.md) 的“存档”，[current-state.md](current-state.md) 的“存档” | `tools/ci/check_save_contracts.py`、`tools/ci/check_replay_matrix.py` |
| 改每日顺序或阶段函数 | [development-guide.md](development-guide.md) 的“改每日模块”，`gdext/src/native_simulation_host.cpp` | `tools/ci/check_module_contracts.py`、重复运行一致与改前临时候选对照 |
| 加环境开关或故障点 | `gdext/src/runtime_switch_registry.h` | `tools/ci/check_runtime_switches.py` |
| 改地形、天气、光照、时代、军事界面等具体功能 | [feature-guides.md](feature-guides.md) 的对应小节 | 该小节列出的测试 |
| 拆分超限文件 | [development-guide.md](development-guide.md) 的“机械搬迁与拆分”，[source-module-splits.md](source-module-splits.md) | `tools/ci/check_size_ratchet.py`、`tools/ci/check_cpp_deps.py` |
| 新增脚本接口 | `tools/ci/world_ext_binding_modules.json`（按定义文件确定模块）、`gdext/src/world_ext_bind_*.cpp`（每模块一个绑定文件）、`gdext/src/world_ext.h`（按模块分段声明）；入口 `gdext/src/world_ext_bind_methods.cpp` 只调用各模块 | `tools/ci/world_ext_bindings.py`、`tools/ci/check_world_ext_bindings.py`；Godot 方法列表比较 |
| 检查或迁移脚本直接访问原生绑定 | `tools/ci/world_ext_binding_modules.json` 的 `script_dirs`、[feature-guides.md](feature-guides.md) 的“脚本原生访问边界”、`tools/ci/script_native_access_baseline.json` | `tools/ci/check_script_native_access.py --report`、`tools/ci/test_architecture_guards.py` |
| 改 skill | `skills/` 下的源文件，见 [分发说明](../ai-skills.md) | `tools/ci/check_skill_mirrors.py`、`tools/ci/check_module_map.py` |

全部静态护栏的命令和回归、黄金、回放的用法在 [development-guide.md](development-guide.md) 的“护栏与检查”。PR 上由 `.github/workflows/runtime-checks.yml` 的 `architecture-guards` 自动运行静态护栏。

## 每日域模块

原生文件都在 `gdext/src/`，脚本和测试都在 `Project/project-keynes/` 下。阶段函数统一是 `gdext/src/native_simulation_stage_<域>.cpp`。

| 模块 | 所有者文件 | 别人怎样调用它 | 宿主与绑定层（组合根） | 存档段 | 脚本入口 | 测试 | skill |
|---|---|---|---|---|---|---|---|
| Climate | `gdext/src/runtime_climate_*` | 无接口头（目标未实现） | `gdext/src/native_simulation_host_climate.cpp`、`gdext/src/world_ext_climate.cpp` | CLM2 | `Project/project-keynes/scripts/simulation/systems/climate_daily_system.gd`（保留入口、调度游标与状态所有权；异步轮、finalizer、诊断与地形同步在 `scripts/simulation/climate/climate_daily_runtime.gd`）、`Project/project-keynes/scripts/weather`、`Project/project-keynes/scripts/geography/map_generator.gd`（保留入口、游标与状态所有权）以及 `scripts/simulation/climate/{pass_a,pass_b}.gd`、`scripts/simulation/climate/{native_daily_bundle_builder,native_daily_publish,runtime_climate_capture,season_refresh_coordinator}.gd`、`scripts/simulation/ocean/{water_pass,land_pass}.gd`、`scripts/simulation/sea_ice/daily_pass.gd`、`scripts/simulation/biology/transpiration_pass.gd`（native dispatch、daily bundle、结果发布、runtime capture、季节刷新编排与切片实现） | `gdext/tests/climate_parity_test.cpp`、`tools/ci/check_committed_replay.py`、`Project/project-keynes/tests/runtime` 与 `tests/world` 的 climate 用例 | project-keynes-climate-runtime |
| Country | `gdext/src/country_*`、`gdext/src/runtime_country_pod.*` | `gdext/src/country_api.h`；它调用宿主走 `gdext/src/country_host_port.h` | `gdext/src/native_simulation_host_country_*.cpp`、`gdext/src/world_ext_country*.cpp`（命令入队与生效日归 `world_ext_country_commands.cpp`） | PKCN | `Project/project-keynes/scripts/country/country_facade.gd` | `Project/project-keynes/tests/country`、`tests/runtime/country_neutral_release_order_test.gd` | project-keynes-country-runtime、project-keynes-tax-runtime |
| Trigger | `gdext/src/trigger_runtime.*`、`gdext/src/runtime_trigger_*` | 无接口头（目标未实现） | `gdext/src/native_simulation_host_trigger*.cpp`、`gdext/src/world_ext_trigger.cpp` | PKTR | `Project/project-keynes/scripts/trigger/trigger_facade.gd` | `Project/project-keynes/tests/trigger` | project-keynes-trigger-runtime |
| Ideology | `gdext/src/ideology_*`、`gdext/src/runtime_ideology_*`（`ideology_runtime.cpp`、`ideology_runtime_annual.cpp`、`ideology_runtime_catalog.cpp`、`ideology_runtime_commands.cpp`、`ideology_runtime_daily.cpp`、`ideology_runtime_effects.cpp`、`ideology_runtime_effects_derived.cpp`、`ideology_runtime_offers.cpp`、`ideology_runtime_persistence.cpp`、`ideology_runtime_queries.cpp`、`ideology_runtime_state.cpp` 及 internal/common include） | 无接口头；意见输入经 `gdext/src/ideology_opinion_bridge.h` | `gdext/src/native_simulation_host_ideology.cpp`、`gdext/src/world_ext_ideology.cpp` | PKID | `Project/project-keynes/scripts/ideology/ideology_facade.gd` | `Project/project-keynes/tests/ideology` | project-keynes-ideology-runtime |
| Effect | `gdext/src/effect_*`、`gdext/src/runtime_effect_*`（`effect_runtime.cpp`、`effect_runtime_catalog.cpp`、`effect_runtime_configuration.cpp`、`effect_runtime_dispatch.cpp`、`effect_runtime_instances.cpp`、`effect_runtime_lifecycle.cpp`、`effect_runtime_modifier.cpp`、`effect_runtime_persistence.cpp`、`effect_runtime_programs.cpp` 及 internal header） | `gdext/src/effect_api.h`（仅已施加状态查询，其余边界未迁完） | `gdext/src/native_simulation_host_effect.cpp`、`gdext/src/world_ext_effect.cpp` | PKEF | `Project/project-keynes/scripts/effect/effect_facade.gd` | `Project/project-keynes/tests/effect` | project-keynes-effect-runtime |
| Modifier | `gdext/src/modifier_*`、`gdext/src/runtime_modifier_*` | `gdext/src/modifier_api.h` | `gdext/src/native_simulation_host_modifier.cpp`、`gdext/src/world_ext_modifier.cpp` | PKCM、PKGP | `Project/project-keynes/scripts/modifier/modifier_facade.gd` | `Project/project-keynes/tests/runtime` 下的 modifier 用例 | project-keynes-modifier-runtime |
| Economy（含家庭、人物、建筑） | `gdext/src/economy_*`、`gdext/src/runtime_economy_*`、`gdext/src/trade_visual_cache.*` | `gdext/src/economy_api.h`；它调用宿主走 `gdext/src/economy_host_port.h` | `gdext/src/native_simulation_host_economy.cpp`、`gdext/src/world_ext_economy*.cpp` | ECP2、PKEC | `Project/project-keynes/scripts/economy/economy_facade.gd`、`Project/project-keynes/scripts/economy/economy_catalog.gd` | `Project/project-keynes/tests/economy`、`Project/project-keynes/tests/family`、`Project/project-keynes/tests/building` | project-keynes-economy-runtime、project-keynes-family-runtime |
| Events | `gdext/src/runtime_events_authority.*` | 无接口头；Trigger 经已提交视图读取 | `gdext/src/world_ext_events.cpp` | PKSR 内的 events_bytes | `Project/project-keynes/scripts/narrative` | `Project/project-keynes/tests/game` 下的 narrative 用例 | — |

C1 的 `runtime_climate_passes.cpp` 定义按职责分到 `gdext/src/runtime_climate_passes_cyclone.cpp`、`gdext/src/runtime_climate_passes_hydrology.cpp`、`gdext/src/runtime_climate_passes_weather.cpp` 和 `gdext/src/runtime_climate_passes_stage_b.cpp`；声明仍集中在 `gdext/src/runtime_climate_passes.h`，round 编排和其余 pass 留在原文件。

C2 的 `world_ext_simulation_host.cpp` 按职责分到 `gdext/src/world_ext_simulation_host_self_tests.cpp`、`gdext/src/world_ext_simulation_host_climate.cpp` 和 `gdext/src/world_ext_simulation_host_save.cpp`；跨文件的 `runtime_state_name` 放在 `gdext/src/world_ext_simulation_host_internal.h`，worker 控制、时钟与命令提交仍由原文件持有。

C5 的 `world_ext_climate.cpp` 按职责分到 `gdext/src/world_ext_climate_async.cpp`（异步 round 与唯一状态）、`gdext/src/world_ext_climate_ocean.cpp`（ocean water/land 与 sea ice）和 `gdext/src/world_ext_climate_surface.cpp`（transpiration、runtime hydrology、albedo、vegetation dynamics、climate feedback、stage B）；Pass-A、ENSO、Pass-B 和不确定归属的内容仍由原文件持有。

C6 的 `economy_runtime_building_investment.cpp` 按职责分到 `gdext/src/economy_runtime_building_investment_startup.cpp`（startup demand、startup producer 与材料准备）、`gdext/src/economy_runtime_building_investment_candidates.cpp`（单格候选评估）、`gdext/src/economy_runtime_building_investment_portfolio.cpp`（portfolio 资金可行性、分配、预检与提交）；跨文件的 `BuildingInvestmentCellContext` 和共享无状态计时 helper 放在 `gdext/src/economy_runtime_building_investment_internal.h`，职业人口 `thread_local` 访问函数与 Context 构造函数保留在原文件以维持单一定义，原文件还保留 epoch 准备、单格 prepare、外层编排和未明确归属的 scratch helper。

Economy 冻结输入的内部协作者：`gdext/src/economy_runtime_country_cache.cpp` 负责科技可用性、领土索引与拓扑 hash 的精确输入缓存及相关诊断，私有状态片段为 `gdext/src/economy_runtime_internal_country_cache.h`；`gdext/src/economy_runtime_family_effect_inputs.cpp` 负责领土查询、标签快照、地理/家族/科技等效果指标准备与输入声明，仍属于同一个 `NativeEconomyRuntime`；`gdext/src/economy_runtime_persistence_header.cpp` 负责保存头的目录/世界身份校验与候选列初始化，分段记录解码仍在 persistence_read；`gdext/src/economy_runtime_restore_scratch.cpp` 负责安装读档候选前的运行时暂存清理与缓存失效，读档事务编排仍在 persistence。测试声明归 `gdext/src/economy_runtime_test_access.h`，缓存与固定建筑目录用例归 `gdext/src/economy_runtime_country_cache_tests.cpp`、`gdext/src/economy_runtime_building_metrics_tests.cpp`、`gdext/src/economy_runtime_producer_continuation_tests.cpp`，与 `gdext/src/economy_runtime_effect_selector_tests.cpp` 一起由 `Project/project-keynes/tests/ideology/ideology_target_selector_test.gd` 进入。输入、诊断与验证契约见 [feature-guides.md](feature-guides.md) 的“经济冻结输入与标签采样”。

INPUT_CAPTURE、GAMEPLAY_EFFECT、VISUAL、COMMIT 四个域由宿主自己实现，没有独立业务模块；它们的写入者见 [current-state.md](current-state.md) 的“十二域”。每个域的 cadence、读写集合和存档段的机检登记在 `tools/ci/runtime_module_contracts.json` 与 `tools/ci/cpp_save_section_contracts.json`。

## 十二域以外

| 模块 | 所有者文件 | 别人怎样调用它 | 绑定层 | 存档段 | 脚本入口 | 测试 | skill |
|---|---|---|---|---|---|---|---|
| Military（全域 ACTIVE 后台） | `gdext/src/military_*` | `gdext/src/military_bridge.h` | `gdext/src/world_ext_military.cpp`、`world_ext_military_section_strategy.inc`（观察国地图 → `military_render_feed.gd` → `military_strategy_layer.gd` → `military_token_nameplate.gd`，`tests/military/military_map_pick_test.gd`；战线选取 `military_army_conflict_rows.gd` → `military_front_command.gd`，接触继承 `military_core_fronts.cpp` / `military_core_front_selftest.inc`，派遣预估 `military_core_deployment.cpp`（`military_core_deployment_selftest.inc`） → `world_ext_military_section_country_views.inc` → `military_batch_selector.gd`）、`gdext/src/world_ext_economy_military.cpp`、`gdext/src/world_ext_military_cell_stats.cpp` | PKMI v9（§11 双方诉求与战争账 v3：`military_core_campaign.cpp` → `world_ext_military_campaign_views.inc` → `military_campaign_summary.gd`，条约实收付 `country_core_treaty_transfers.inc` / CPD2 payload v2；诉求 `military_core_war_aim.cpp` / 战略决策 `military_core_ai.cpp` / 停战撤离 `military_core_path_withdrawal.inc` → `military_war_aim_panel.gd` / `military_peace_view_model.gd`，§16 动员与三项实付日账 v2：`military_core_mobilization.cpp`、`military_core_personnel.cpp`，经济命令回执 EQC1 v4：`runtime_economy_command_checkpoint.cpp`，征召与预览：`world_ext_military_digest.cpp`（已提交首都）→ `military_core_personnel_recruitment.cpp`（含本地民兵）→ `military_mobilization_panel.gd`，开局及冷载 `military_early_start_test.gd` / `military_early_replay_test.gd`，双线白和与战后核账 `military_postwar_scenario.gd` / `military_postwar_accounts_test.gd` / `military_postwar_replay_test.gd`，双线全流程专项 `military_two_front_campaign_test.gd`，三国聚落 `military_campaign_world.gd` → `military_campaign_opening_test.gd` / `military_populated_campaign_test.gd`，接触差分 `gdext/tests/military_front_contact_perf_test.cpp`，四国年度 `military_multination_survival_test.gd`，战后展示 `military_campaign_summary_test.gd`，采购跨段拒绝 `military_deferred_cash_conservation_test.gd`，§28 日志 v1：`military_core_front_journal.inc`，战报与告警：`military_core_briefing.h`）、MDJ1，见 [module-boundaries.md](module-boundaries.md) 的“请求与提交” | `Project/project-keynes/scripts/military/military_facade.gd` | `gdext/tests/military_core_selftest_main.cpp`、`Project/project-keynes/tests/runtime` 下的 military 用例（调度 `military_schedule_matrix_test.gd`、需求 `military_procurement_demand_test.gd`），`tests/military/military_maintenance_conservation_test.gd`（独立 Host 冷载，需隔离 `PK_SAVE_DIR`） | project-keynes-military-runtime |
| 科技 | 目录归 `Project/project-keynes/scripts/economy/technology_catalog.gd`，研究状态归 Country | 经 Country 命令 | — | 随 PKCN | `Project/project-keynes/scripts/technology`、`Project/project-keynes/scripts/research` | `Project/project-keynes/tests/technology` | project-keynes-technology-runtime、project-keynes-technology-tree-design |
| 会话、存读档、玩家输入 | `Project/project-keynes/scripts/game` | `Project/project-keynes/scripts/game/world_runtime_host.gd` 的公开入口：放行已到期的日期，`runtime_publication_reader.gd` 控制读取间隔，日推进、生成、GM、展示和 Climate authority 分别委派到 `world_runtime_daily_adapter*.gd`、`world_runtime_generation_adapter.gd`、`world_runtime_gm_adapter*.gd`、`world_runtime_presentation.gd`、`world_runtime_climate.gd` | — | PKSV 整档，由 `Project/project-keynes/scripts/game/game_save_coordinator.gd` 协调 | `Project/project-keynes/scripts/game/player_controller.gd`（玩家会话公开入口；军事、时代/理念、选择和叙事职责在 `scripts/game/player_controller/{military,progression,selection,narrative}.gd`） | `Project/project-keynes/tests/game` | project-keynes-game-flow-runtime、project-keynes-player-controller |
| 地图生成与烘焙 | `gdext/src/world_ext_generate*.cpp`、`gdext/src/world_ext_bake*.cpp`（含 `world_ext_bake_ptt.cpp`）、`gdext/src/world_ext_cell_luts.cpp`（逐格 LUT 与弹射色字节编码；共享量化在 `world_ext_internal_cell_luts.h`） | 生成与显示期请求，不拥有每日模拟状态 | 同左 | 地图输入随整档 | `Project/project-keynes/scripts/geography/map_generator.gd`（请求与检查：`geography/map_generation/native_generation_bridge.gd`；装配与基线：`geography/map_generation/terrain_gen.gd`；季节刷新编排：`scripts/simulation/climate/season_refresh_coordinator.gd`；自然资源初始分布与储量：`scripts/simulation/economy/map_resource_initializer.gd`；保存/停止/worker：`scripts/game/map_runtime_bridge.gd`；规则目录：`scripts/game/map_rules_initializer.gd`；国家与起始国家：`scripts/country/map_country_initializer.gd`）、`Project/project-keynes/scripts/rendering/map_baker.gd`、`rendering/bakers/ptt_gi_baker.gd` 与 `rendering/bakers/{atlas_encoders,cell_lut_baker,climate_baker,dynamic_atlas_baker,ocean_current_baker,physical_circulation_baker,terrain_baker,terrain_index_baker,weather_baker}.gd` | `Project/project-keynes/tests/world`、`Project/project-keynes/tests/rendering/ptt_gi_baker_test.gd` | map-generation-pipeline |
| 显示与界面 | `Project/project-keynes/scripts/rendering`、`Project/project-keynes/scripts/ui` | 只读已发布结果 | — | 无 | `Project/project-keynes/scripts/ui/game_ui_manager.gd`（场景组装和公开转发；国家卷宗、时代和覆盖层职责在 `scripts/ui/game_ui/{country_routes,era_progression,overlays}.gd`）；理念工作区宿主为 `ui/components/ideology_workspace.gd`，显示构造和模型刷新在 `ui/components/ideology_workspace_presentation.gd`；地块检查器宿主为 `ui/cell_inspector_view_model.gd`，按分区委派到 `ui/cell_inspector/{object_dossiers,military,overview,population_market,construction,geography}.gd`；地图出图和点击依据分别在 `rendering/player_map_viewport.gd`、`rendering/map_drawn_frame.gd`；地图渲染宿主为 `rendering/hex_renderer.gd`，其职责协作者在 `rendering/renderer_*.gd`；植被宿主为 `rendering/shrub_layer.gd`，其职责协作者在 `rendering/shrub/*.gd` | `Project/project-keynes/tests/rendering`、`Project/project-keynes/tests/ui` | project-keynes-ui-art-direction、building-visual-pcg、vegetation-visual-pcg |

`military_batch_selector.gd` 供编制模板和战线指挥共用，`military_core_corps.cpp` 生成满编报价、验证并执行整批命令；`tests/runtime/military_corps_batch_test.gd` 验证玩家入口到次日发布。

军费：`economy_runtime_military_view.cpp` → `economy_api::military_read_fiscal_view` → `world_ext_military_digest.cpp` / `world_ext_military_digest_section_fiscal.inc`（空闲日）→ `military_core_stores.h::observe_tax` → `military_core_ai.cpp`。PKMI v9 §16 记录滚动实收计数；`military_ai_fiscal_test.gd` 检查逐国预算，`military_core_mobilization_selftest.inc` 检查过期和坏档。实物赔偿：`military_core_campaign.cpp` ↔ `world_ext_military_section_checkpoint.inc`，`gdext/tests/military_treaty_goods_receipts_test.cpp`。

军事工作区：`military_workspace.gd` → `military_corps_digest.gd`、`military_corps_page.gd`、`military_front_command.gd`、`military_reserve_panel.gd`。`military_workspace_routes_test.gd` 核对异常、目的地、军团档案、训练与运单，另见 `military_front_command_destination_test.gd` 的跨战争及过期选择用例。

军事时代：`military_catalog_support.gd` 校验里程碑，`world_ext_military_digest.cpp` 读取 Country 已完成科技，`military_core_section_day.inc` 更新民兵能力。检查 `military_supply_catalog_test.gd`、`military_era_progression_test.gd` 与 `military_era_replay_test.gd`。

军事日边界：`gdext/src/native_simulation_host_military.cpp` 的 `stage_military` → `world_ext_military_digest.cpp` 的 `run_day` → `native_simulation_host_military_receipts.cpp`（折回旧单）及 `world_ext_military_digest_section_intents.inc`（翻译新单）。移动后 `gdext/src/world_ext_vision.cpp` 取得部队源和探路轨迹，再由 `prepare_military_day` 准备观察国帧。续跑分层：`military_core_save.cpp`（PKMI v9）→ `world_ext_military_section_checkpoint.inc`（MILB v6）→ `NativeMilitaryRuntime::encode_checkpoint`（追加 MDJ1）。

军事验收定位：[独立审查记录](../plans/military-v2/review.md) 与[场景清单](../plans/military-v2/checklist.md)分开维护。逐日调度看 `Project/project-keynes/tests/runtime/military_schedule_matrix_test.gd`；续跑看 `tools/ci/check_replay_matrix.py` 的 `--military`、`--military-annual`；战役分别看 `military_two_front_campaign_test.gd`（走廊）、`military_populated_campaign_test.gd`（聚落），不能用其中一条代替另一条。

军事结算确认：`world_ext_military_economy_ingress.inc` → `runtime_economy_pod.cpp` / `runtime_economy_command_checkpoint.cpp` → `runtime_economy_ack_contract.h`。满队列与坏档：`economy_runtime_military_ack_pressure_test.inc` → `army_personnel_lane_admission_test.gd`。

军事发布：`native_simulation_host_military.cpp::prepare_military_day` → `runtime_pod_protocol.h::RuntimeCommit.military` → `native_simulation_host_commands.cpp::publish_day` → `world_ext_military.cpp::NativeMilitaryRuntime::read`。检查 `military_atomic_publication_test.gd`。

AI 首团：`military_core_ai_local_muster.inc` → `military_core_personnel_recruitment.cpp::local_muster_capacity` → `MCMD_CORPS_CREATE` → 既有征募回执。检查 `military_core_idle_selftest.inc`、`military_ai_muster_test.gd`。

AI 建设：`military_core_ai.cpp` → `military_core_section_day.inc` → `world_ext_military_digest_section_intents.inc` → `economy_runtime_building_construction_treasury.cpp` → `world_ext_military_construction.cpp`。复用经济命令续跑段，不新增军事实体。检查 `military_core_idle_selftest.inc`、`military_fiscal_probe.cpp`。

军费核账：`world_ext_military_digest.cpp`（终态回执与军事日账）、`world_ext_military_section_country_views.inc`（国家三项实付）→ `military_world_fiscal_test.gd` 与 `military_fiscal_semantics_test.gd`；`tools/ci/check_military_continuation.py` 对照连续与冷载，测试扩展 `gdext/tests/military_fiscal_probe.cpp`。

训练占用：`military_core_training_reservations.h` → `military_core_personnel.cpp`、`military_core_corps_reinforcement.cpp`；`world_ext_military_section_country_views.inc` → `military_force_projection.gd`。逐日核账 `military_core_two_front_selftest.inc`、余货 `military_core_procurement_selftest.inc`、总览 `military_frame_consistency_test.gd`。无新增续跑字段。

军务图形交互：`military_workspace.gd` → `military_paper_style.gd` / `military_frame_panel.gd`；`military_corps_page.gd` → `military_strength_chart.gd`（已发布）与 `military_share_track.gd`（目标草稿）；`military_reserve_panel.gd`（库存、订单、运单共用明细入口）→ `military_capacity_rows.gd`；告警、军团与后勤次级入口共用 `MilitaryPaperStyle.ink_link`。命令回归 `military_front_publication_test.gd`，布局回归 `military_workspace_screenshot.gd`。无新增存档段。

军团档案：`military_core_section_day.inc` 实收与过期，`military_core_front_journal.inc` 归队与损失，`military_core_corps.cpp::prepare_corps_quotes` 发布估时，`world_ext_military_section_country_views.inc` → `military_corps_page.gd`。PKMI v9 §27 `CRP2`；验证 `military_core_selftest_section_corps.inc`、`military_corps_personnel_test.gd`、`military_historical_quota_test.gd`、`military_workspace_screenshot.gd`。

军事固定输入：旧版 `gdext/tests/military_m0_observer.inc` 与 `docs/plans/military-v2/m0-baseline.csv`，单线 `military_core_selftest_section_war_peace_save.inc`，双线 `military_core_two_front_selftest.inc`，交战和战损 `military_core_war_section_engagements.inc` / `military_core_war_section_occupation.inc` / `military_core_store.cpp`，小规模与分摊验证 `military_core_small_engagement_selftest.inc` / `military_core_loss_rounding_selftest.inc`。赔款计划 `military_core_war_section_peace_and_reparations.inc`、国家实收 `military_core_campaign.cpp`、PKMI §13 REP2、展示 `world_ext_military_campaign_views.inc` 与 `military_campaign_summary.gd`。

战损及遗产：`runtime_economy_army_personnel_settlement.cpp`、`economy_runtime_fiscal_receipt_journal.cpp`（31 区分返驻与战损）；外层版本预检 `scripts/game/save_archive_contract.gd`。货物核账及余货复用：`military_core_save.cpp`、`military_core_procurement.inc`、`military_core_logistics.cpp`；验证 `military_core_network_selftest.inc`、`military_core_procurement_selftest.inc`、`tests/military/military_maintenance_conservation_test.gd`。

Military 外层 MILB v6（`world_ext_military_section_checkpoint.inc`）校验职业迁移、人口扣减、军团调入返驻和拆并请求，`world_ext_military_economy_ingress.inc` 投递 6、24、30–33 和确认 39，`economy_runtime.cpp` 与 `economy_runtime_procurement_section_research_execution.inc` 生成逐笔 41，`world_ext_economy_military.cpp` 读取实绩；ECP2 在 `economy_runtime_continuation_checkpoint.cpp` 保留未完成结构命令及回执。回归见 `economy_runtime_personnel_receipt_test.inc`、`tests/military/army_personnel_lane_admission_test.gd`、`tests/runtime/military_corps_personnel_test.gd`、`tests/runtime/military_mobilization_replay_test.gd`、`tests/runtime/military_purchase_isolation_test.gd`。

Military 的 `military_core.cpp` 保留目录、生命周期、每日编排和哈希；同类成员按职责放到
`military_core_supply_network.inc`（区域仓网、运力与战线分配，原生对照 `military_core_network_selftest.inc`）、`military_core_procurement.inc`（储备、市场切片与订单占款，页面 `military_reserve_panel.gd`）、`military_core_purchase_settlement.inc`（实付入库或在途）、`military_core_shipment_view.h`（运送与批次检查共用的目的地解析）、`selected_cell_routes.gd`（地图战线进入指挥台）、`military_core_commands_validation.cpp`（和平探路资格）、`military_core_corps_reinforcement.cpp`（全国分配、军团与探路队人员交接）、`military_core_fronts.cpp`（持久战线、双方地标继承与控制结果，PKMI v9 §28）、`military_core_front_orders.cpp`（军团执行，页面 `military_front_command.gd`）、`military_core_corps.cpp`（军团与编制模板、PKMI v9 §27，页面 `military_corps_page.gd`）、`military_core_store.cpp`（国家/部队/lots/事件/查询）、`military_core_personnel.cpp`
（征召、训练、补员、收据和士气）、`military_core_commands.cpp`（提交、命令应用及编成）和
`military_core_payroll.cpp`（按实际付款对象结算）。`military_core_supply_index.cpp` 负责按需
计算周边采购范围，`military_core_engagement_index.cpp` 负责交战到部队的反向索引；均为派生
状态，不进入 PKMI v9。`military_core_selftest.cpp` 调用同族 `*_selftest.inc` 用例；
`gdext/tests/military_core_perf_trace.cpp` 提供可用于改前/改后的同源码逐日状态和意图对照入口。
`military_core_store.cpp` 同时负责驻军位置链的保存校验和采购候选格枚举；
`military_core_front_selftest.inc` 覆盖战线反向位置与旧档链兼容，
`military_core_market_reuse_selftest.inc` 覆盖每日临时市场复用、步骤额度隔离和生命周期清理。
`military_core_flight_sums.h` 是采购内部的在途数量查询表，只依赖标准 C++ 值类型；
`military_core_flight_selftest.inc` 对照原求和路径并检查碰撞、负值、溢出边界及调用间清理。

气候每日 Pass-A、Pass-B、ocean water/land、sea ice 和 transpiration 现在由各自 simulation 协作者承载 native dispatch 与切片实现；`map_generator.gd` 只保留公开入口、协作者组合，以及游标、缓存、统计和 slot/MapData 状态所有权。入口仍负责 `has_method`/签名探测、knob 打包、发布与失败处理；native 不可用或返回失败时用 `push_error` 保留上一份字段并返回失败。SHADOW、PROBE、A/B 和诊断入口继续保留，但不再计算一份 GDScript 热循环。

气候封包摘要归 `gdext/src/runtime_climate_input_hash.cpp`，宿主在发布不可变输入时计算，Climate 内核和日输入记录共用这个定义。

天气场的一日输入在 `gdext/src/runtime_climate_weather_input.h`。物理场的只读交付、校验和存档编解码在 `gdext/src/runtime_climate_physics_state.cpp`。

军事、自然资源恢复、视野等表外推进者的线程与交接见 [current-state.md](current-state.md) 的“十二域以外的推进”，登记在 `tools/ci/runtime_advancers.json`。

经济冷配置的共同实现位于 `scripts/economy/economy_facade_configuration.gd`，显示目录准备位于 `scripts/economy/economy_facade_display.gd`。
异步资源请求的完成回收归 `scripts/game/loading_resource_request.gd`，取消世界不会阻塞等待解析。
加载期规则目录由 `Project/project-keynes/scripts/game/loading_catalog_context.gd` 统一管理
本次请求的工作预算与不可变编译产物；Economy/Modifier/Effect 编译器提供同步与协作入口。
建筑编译步骤归 `scripts/economy/economy_building_catalog_compile_steps.gd`，承载力列归
`scripts/economy/economy_carrying_catalog_compiler.gd`，固定属性表归
`scripts/modifier/modifier_catalog_stat_tables.gd` 与 `scripts/effect/effect_metric_keys.gd`。
验收入口为 `Project/project-keynes/tests/world/loading_catalog_cooperative_test.gd` 与
`tests/world/cooperative_world_generation_test.gd`；专项契约见 feature-guides 的加载期目录准备。

建筑内容精简决策在 `Project/project-keynes/tools/technology_tree/building_distinction_review.json`；
差异化、删除引用和发展成就主体的回归为
`Project/project-keynes/tests/building/building_distinction_test.gd`。
目录增删还须检查 `Project/project-keynes/scripts/research/development_achievement_catalog.gd`、
科技的完整门槛及生产许可，并重烘 `Project/project-keynes/tools/prebake_loading_catalogs.gd`。

## 拆分后的源码定位

从下列入口定位运行模块，再用符号搜索找到对应的实现文件。入口内的同名前缀 `#include` 指向在同一编译范围执行的步骤。脚本协作者的路径在入口的 `preload` 和 `extends` 声明中。拆分记录见 [源文件职责拆分](source-module-splits.md)。

- `gdext/src/country_runtime.cpp`（以及 `country_runtime_persistence.cpp`、`country_runtime_queries.cpp`、`country_runtime_districts.cpp`、`country_runtime_districts_queries.cpp`、`country_runtime_economy_assets.cpp`、`country_runtime_research.cpp`、`country_runtime_peer.cpp`、`country_runtime_commands.cpp`、`country_runtime_internal.h`）、`gdext/src/effect_runtime.cpp` 及其 catalog/configuration/dispatch/instances/lifecycle/modifier/persistence/programs 协作者、`gdext/src/ideology_runtime.cpp` 及其 catalog/commands/daily/effects/effects_derived/offers/persistence/queries/state 协作者、`gdext/src/world_ext_climate.cpp`、`gdext/src/world_ext_climate_async.cpp`
- `Project/project-keynes/scripts/geography/map_generator.gd`、`Project/project-keynes/scripts/rendering/map_baker.gd`、`Project/project-keynes/scripts/rendering/bakers/`、`Project/project-keynes/scripts/weather/native_bridge.gd`、`Project/project-keynes/scripts/ui/cell_inspector/construction.gd`

经济黄金诊断的字段散列由 `gdext/src/economy_golden.cpp` 统一实现：持每日边界锁后，经 `economy_api` 读取当前公式所有者的完整人口/市场列，未接管前不读部分镜像；纯 POD 场景沿用自己的状态。诊断读取不提交或修改模拟，字段顺序及日戳不变；覆盖用例为 `gdext/src/economy_golden_tests.cpp`。
国家脚本命令的值打包归 `scripts/country/country_command_batch.gd`，CountryFacade 仍持有配置和提交入口；GM 日期与回执组装归 `world_runtime_gm_commands.gd`。

高负载一致性入口为 `tools/ci/check_runtime_load_consistency.py`：正式周期用 `tests/runtime/runtime_load_daily_test.gd`，命令与存档用 `tests/runtime/committed_view_replay_test.gd`；检查器反例见 `tools/ci/test_runtime_load_consistency.py`。帧时钟过载恢复检查为 `tests/runtime/runtime_clock_overload_recovery_test.gd`。范围与设计方向见 `docs/plans/high-load-consistency.md`，实际验证见 feature-status。

Climate ACTIVE 慢层刷新日期归 `scripts/simulation/systems/season_refresh_system.gd`，由 `scripts/simulation/climate/runtime_climate_capture.gd` 在输入采集前调用；继续边界复用 CLM2 和 `scripts/game/world_runtime_climate_restore.gd` 的已有日期。`tests/world/season_refresh_consumer_test.gd` 使用真实日期发布及植被输入构建检查同日抑制、提前输入和跨调用完成；`tests/world/season_refresh_schedule_test.gd` 覆盖冷重建、重复或遗漏调度观察及刷新前后的继续日期。
资源视觉入口：`Project/project-keynes/scripts/rendering/resource_visual_layer.gd` 持有工作队列/预算/记忆；同目录 `resource_visual_geometry.gd`、`resource_visual_materials.gd`、`resource_visual_work_queue.gd` 分别处理实例、材质、变化调度。变化由 `MapData.resource_visual_inputs_changed` 接入，原生数组发布映射在 `gdext/src/resource_visual_publication.h`。验证见 `tests/economy/resource_visual_update_test.gd` 和 `resource_visual_perf_test.gd`。`MapData` 只读查询归 `Project/project-keynes/scripts/geography/map_data_queries.gd`，生物占领诊断汇总归 `Project/project-keynes/scripts/geography/map_generation/bio_occupancy_summary.gd`；物种出现保底（生成期逐级放宽播种输入）归同目录 `bio_occupancy_guarantee.gd`，契约见 [feature-guides.md](feature-guides.md) 的“物种出现保底”。
`gdext/src/resource_visual_builder.h`、`gdext/src/resource_visual_builder.cpp` 注册独立的 `NativeResourceVisualBuilder` 纯计算类，
经 `rendering/resource_visual_native_slice.gd` 接入单个同步片段；首次区域输入准备归
`rendering/resource_visual_chunk_inputs.gd`。像素对象表与数值列的发布归 `WorldData`，三处
terrain baker 调用共用发布接口；这些数据仅供显示，不拥有模拟状态，也不增加存档字段。

陆水覆盖形状由 `rendering/terrain_coverage_mesh.gd` 构建。整屏及局部浓雾裁剪由
`rendering/renderer_fog_culling.gd` 在绘制前判断，读取随迷雾贴图发布的
`WorldData` 遮挡索引，`rendering/terrain_fog_mesh.gd` 合并保留区域并更新绘制命令。
细节层同帧裁剪归 `rendering/fog_detail_culling.gd`，实例批次的绘制边界由现有上传入口
经 `rendering/fog_draw_bounds.gd` 记录。验证入口为 `tests/rendering/terrain_draw_coverage_test.gd`
和 `tests/rendering/detail_fog_culling_test.gd`。

天气风场纹理由 `Project/project-keynes/scripts/rendering/weather_wind_source.gd` 按天气发布更新，
由 `cloud_shadow_field.gd` 持有并将同一份纹理提供给云影和天气云；关闭云影只停止绘制。
云影向地表、水面和细节层的材质绑定归 `renderer_lighting_bindings.gd`；水面入口只转发，
仍使用当前纹理和绑定到渲染宿主的回调，不保存世界或跨帧状态。
回归入口：`tests/rendering/cloud_weather_quality_test.gd`。手机执行方式与逐日对照见
`Project/project-keynes/tests/runtime/mobile_runtime_worker_test.gd`。

海拔和风向专题图的刷新由 `scripts/game/world_runtime_overlay.gd` 管理。
`gdext/src/map_overlay_input_publication.cpp` 登记已安装的显示列和内容标记，供到期时核对。
贴图生成与统计归 `scripts/rendering/data_overlay_baker.gd`，定向用例见
`tests/world/map_overlay_cell_lut_test.gd`。

玩家画质预设与自定义选项保存在 `scripts/game/game_settings_service.gd`，档位解析在
`scripts/game/graphics_quality_settings.gd`。主菜单和暂停菜单共用
`scenes/ui/graphics_quality_options.tscn`。应用到地图和显示层的入口在
`scripts/rendering/renderer_graphics_settings.gd`，陆地和水面绘制尺寸归同目录的
`terrain_render_scale.gd`。测试入口见[电脑和手机画质设置](feature-guides.md#电脑和手机画质设置)。

水面波纹、迷雾梯度和天气新旧值的数值纹理共用 `rendering/render_data_table.gd`。更新入口依次在 `renderer_shader_water.gd`、`fog_of_war_layer.gd`、`weather_layer.gd`。水波表的周期和待画区域由 `rendering/water_ripple_lattice.gd` 持有。地面读取、植被与建筑的着色入口见 [地图绘制中的共享计算](feature-guides.md#地图绘制中的共享计算)，数据校验见 `tests/rendering/render_data_tables_test.gd`。

迷雾连续遮罩与天气视野门控共用 `shaders/include/cell_field_overlays.gdshaderinc` 的权重函数；
真实 GPU 遮罩、混合视野格心与可选前后耗时对照见 `Project/project-keynes/tests/rendering/fog_continuous_mask_test.gd`。

提交前整理的脚本职责位置见 [源文件职责拆分](source-module-splits.md) 的“移动端 PR 提交前的长度与依赖修复”。
原生开拓的存储、查询、人口载荷分别在 `gdext/src/economy_runtime_colonization_store.cpp`、
`gdext/src/economy_runtime_colonization_queries.cpp`、`gdext/src/economy_runtime_colonization_payload.cpp`，
共同无状态工具在 `gdext/src/economy_runtime_colonization_internal.h`。
人物列与需求记录声明在 `gdext/src/runtime_economy_person_store.h`，家族专用声明仍在
`gdext/src/runtime_economy_family_side_tables.h`；两者仍由 `gdext/src/runtime_economy_state.h` 组合拥有。
交易收付款、到货与发运在 `gdext/src/economy_runtime_trade_settlement.cpp`；家族/人物存档解码在
`gdext/src/economy_runtime_persistence_lineage.cpp`；家族多效果抽取、空间/行政区划联动指标与行为转化飞轮状态在
`gdext/src/economy_runtime_lineage_synergy.cpp`（验证入口 `Project/project-keynes/tests/family/family_synergy_and_multi_effect_test.gd`）；金额内联实现在 `gdext/src/economy_runtime_internal_arithmetic.h`。
地块税务总览与行政区划：行政区划多源有界 Dijkstra 求解器归 `gdext/src/country_admin_district_solver.h` 与 `gdext/src/country_admin_district_solver.cpp`，国家区划权威、迁治/改名/单项税率恢复命令（opcodes `29..39`，含手动划界命令 `38/39` 与 `admin_district_check_assignment/release` 共用纯函数）与 PKCN v18 持久化归 `gdext/src/country_runtime_districts.cpp`、`gdext/src/country_runtime_districts_queries.cpp` 与 `gdext/src/country_runtime_persistence.cpp`，经济 N:1 共同市场拓扑调和与零误差守恒归 `gdext/src/economy_runtime_market_topology.cpp`（PKEC v67 / ECP2 v66），统一区划配色与图着色归 `Project/project-keynes/scripts/ui/admin_district_palette.gd`，政务区划工作区与就地粗调/改名/迁治归 `Project/project-keynes/scripts/ui/components/admin_districts_workspace.gd`、`Project/project-keynes/scripts/ui/components/admin_districts_detail_view.gd`、`Project/project-keynes/scripts/ui/components/admin_districts_cards.gd` 与 `Project/project-keynes/scripts/ui/components/admin_districts_inline_controls.gd`，手动划界入口、地图点击划界与确认条归 `Project/project-keynes/scripts/ui/components/admin_districts_boundary_entry.gd`、`Project/project-keynes/scripts/ui/game_ui/district_boundary_brush_routes.gd`、`Project/project-keynes/scripts/ui/game_ui/district_boundary_bar.gd`、`Project/project-keynes/scripts/rendering/district_planning_preview_draw.gd` 与 `Project/project-keynes/scripts/country/country_district_assignment_batch.gd`，测试为 `gdext/tests/country_admin_district_assignment_test.cpp`、`Project/project-keynes/tests/country/country_district_assignment_test.gd`、`Project/project-keynes/tests/country/country_district_assignment_worker_test.gd` 与 `Project/project-keynes/tests/ui/district_boundary_routes_test.gd`，地块检查器区划卡两级调税归 `Project/project-keynes/scripts/ui/components/inspector_district_card.gd`，经济卷宗行政区划汇总与二级下属地块展开归 `Project/project-keynes/scripts/ui/economy_dossier_markets.gd` 与 `Project/project-keynes/scripts/ui/components/dossier/cities_page.gd`，区划税率总览归 `Project/project-keynes/scripts/ui/components/economy_local_tax_view.gd`，地图叠加层 `OverlayMode.MODE.ADMIN_DISTRICTS`、省界/治所徽记/区名横幅与全模式悬停双层抬升动效归 `Project/project-keynes/scripts/rendering/civic_overlay_sampler.gd`、`Project/project-keynes/scripts/rendering/data_overlay_baker.gd`、`Project/project-keynes/scripts/rendering/data_overlay_district_borders.gd`、`Project/project-keynes/scripts/rendering/district_hover_layer.gd` 与 `Project/project-keynes/shaders/data_overlay.gdshader`；验证入口为 `Project/project-keynes/tests/country/country_admin_district_test.gd`、`Project/project-keynes/tests/economy/economy_shared_market_test.gd`、`Project/project-keynes/tests/ui/admin_district_ui_flow_test.gd` 与 `Project/project-keynes/tests/ui/tax_control_optimization_test.gd`。

### 家族构筑（Economy 内部，非独立运行时）

`gdext/src/economy_runtime_family_founding.cpp` 封存候选，`gdext/src/economy_runtime_lineage_build.cpp` 判定协作和投影视图，`gdext/src/economy_runtime_lineage_synergy.cpp` 处理事件，`gdext/src/economy_runtime_family_buff_policy.inc` 应用农业修正。通过 Economy API 的报价、分支查询和 `COUNTRY_FAMILY_REGISTRY` 发布。分支 `build.applied_keys` 经 `effect_api::applied` 读取与实例代数一致的已施加状态。全国入口 `family_registry.gd`，纸册表现 `family_register_book.gd`，插画生成 `tools/family/register_art.py`，状态差分 `family_registry_monitor.gd`，由 `family_pin_board.gd` 将同一已提交视图转发给地图。Godot 入口为 `Project/project-keynes/scripts/family/family_build_copy.gd`、`scripts/ui/components/family_founding_dialog.gd`、`family_pin_board.gd`、`family_plan_menu.gd` 和 `scripts/rendering/colonization_route_layer.gd`（后几项相对 Godot 工程）。验证入口与审计见 [家族构筑试玩记录](family-build-v1.md)。
在途筹备持久化：`gdext/src/economy_expedition_purchase_codec.h`（PKEC 69，第 23 段）与 `native_simulation_host_journal.cpp`（D7T1 v3）。`tests/family/family_player_journey_test.gd` 可覆盖双派遣冷启动，`family_dense_trade_perf.gd` 覆盖多市场贸易，`tests/family/family_full_pool_test.gd` 以完整正式目录和玩家选项验证三条组合的实际触发。图形专项 `tests/family/family_campaign_test.gd` 与 `tests/family/family_second_founding_test.gd` 分别验证三年分支、自然第二次立族，存档前置见 [V1](family-build-v1.md)。分支人口发布见 `economy_runtime_queries_market_building_section_lineage.inc`，冷读入口 `colonization_map_workflow.gd`，分布层 `colonization_route_layer.gd` / `decision_marker_layer.gd`，区位信息按显示帧过滤见 `scripts/rendering/family_placement_visibility.gd` 和 `tests/family/family_planning_continuity_test.gd`。地图卡避让与可见内容分别见 `scripts/ui/components/cell_hover_layout.gd`、`cell_hover_view_model.gd`，回归 `tests/ui/cell_hover_card_test.gd`、`tests/ui/cell_hover_view_model_test.gd`。贸易对端缓存见 `scripts/ui/cell_inspector/market_projection.gd` 与 `tests/game/player_ui_view_model_test.gd`。

专项：`tests/family/family_build_continuation_test.gd` 测冷恢复与到期边界，`tests/family/family_reveal_perf.gd` 测独立揭幕舞台耗时。
- 家族目录与场景：`tools/family/verify_scenarios.py`（复用 CI 的 `FAMILY_SCENARIOS` 与 `run_check`）、`tools/family/audit.py`、`tools/check_family_buff_balance.py`；`tests/family/family_{modifier_calibration,branch_base_rules,loom_shipments,market_recovery,rain_pulse,diaspora_settlement,claim_and_relocation}_test.gd`。
