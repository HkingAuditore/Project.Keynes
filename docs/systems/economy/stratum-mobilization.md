# 阶层组织度（Stratum Mobilization）运行时

- 状态：**Phase 0 + M1 原生核心 + M2 玩家链 + 独立/宣战/驻军转移 + AI 原生自动决议 + 地图/顶栏告警 + 黄金基线已落地**。
- 设计来源：[阶层组织度与叛乱事件链](../../archive/plans/stratum-organization-rebellion-assessment.md)
- 关联：[综合满意度运行时](satisfaction-runtime.md)、[显赫家族运行时](notable-family-runtime.md)、[军事运行时](../military/military-runtime.md)

本页只写**已经存在**的代码契约。未实现部分标为"目标"。

## 1. 为什么放在 Economy

组织度的输入是 per-(地块 × 职业) 的满意度、人口份额和本地家族影响力，这些全部由 Economy 拥有；独立建国/宣战则属于 Country/Military。把组织度放在 Economy 可以：

- 复用结算循环里的 cohort 扫描，不新增全图遍历；
- 让组织度与满意度、社会压力事实在同一个提交边界发布；
- 避免新增第十三个日域（`RuntimeDomainId` 会改 ABI）。

`Country` 只新增了首都字段（PKCN v16），供"首都不可独立"规则使用；组织度本身不写入 Country。

## 2. 数据模型

`gdext/src/runtime_economy_stratum_mobilization.h`

```cpp
struct StratumMobilizationRow {
    int32_t cell;
    uint16_t profession;
    int32_t owner_slot;              // 上次归属；变化即整行重置
    uint16_t mobilization_q16;       // 组织度 0..65535
    uint16_t satisfaction_ema_q16;   // 输入 EMA
    uint16_t share_q16;              // 本职业人口份额
    uint16_t local_sat_q16;          // 排除本职业的影响力加权满意度
    uint8_t stage;                   // 0 无链 / 1 不满 / 2 抗议 / 3 示威 / 4 叛乱
    uint8_t flags;                   // bit0 玩家国 / bit1 首都 / bit3 待独立
    int32_t next_check_day;
    int32_t cooldown_until_day;
    int32_t last_event_day;
    uint16_t trauma_q16;
};
```

- 行按 `(cell, profession)` 排序，`cell_offsets` 是派生的 CSR；插入/删除时整体重建（行很少）。
- **只有"有不满或曾在链中"的 (cell, profession) 才有行**。和平年代行数为 0；这是性能契约。
- 归属变化：`owner_slot` 不一致 → 清空组织度/阶段、给 90 天冷却。
- 休眠清理：`stage == 0 && (flags & 8) == 0 && day >= cooldown_until_day && trauma_q16 == 0 && mobilization ≤ max(1%, floor + 1%) && satisfaction_ema ≥ θ_low` → 删行。

## 3. 更新位置

`NativeEconomyRuntime::publish_country_development_facts()` 已经在每个 econ epoch 扫描 `_market_cells × for_each_in_cell`（class-opinion / 发展指标共用）。组织度复用这次扫描：

1. 在 cohort lambda 里按 `profession` 累加 `people` 与 `people × composite` 到 `thread_local` 小数组；
2. 该格扫描结束后调用 `advance_cell_mobilization(cell, country, cell_population, cell_satisfaction, ...)`；
3. `dt = cell_elapsed_days(cell)`（1–5 天，既有函数）。

因此**没有新增全图循环**；per cohort 只多两次加法，行更新只发生在危机格。

## 4. 公式（当前实现）

```text
s_ema  += (s − s_ema) × min(1, dt/12)
grievance = clamp((0.50 − s_ema)/0.35, 0, 1)   # 满意度 ≤ 15% 时即达满怨 1.0
capacity  = floor(p) + (1−floor(p)) × grievance × (0.75 + 0.35×min(1, share/0.25))
capacity += trauma/2（钳 0..1）
trauma   -= max(1, trauma × dt / 180)   # 镇压后遗症自然衰减，最小步长 1 避免残留
mob      += (capacity − mob) × dt / (capacity≥mob ? 180 : 35)
```

职业 `floor` 与政治权重按稳定 ID 在首次使用时编译。政治权重用 32 位整数保存 Q16 倍率，1.0 对应 65536，超过 16 位无符号整数上限。它只参与首次触发的概率计算，不写入动员行。

| 职业 | floor | 权重 |
|---|---:|---:|
| soldier | 0.20 | 1.30 |
| merchant | 0.12 | 1.20 |
| industrialist / landlord | 0.05 | 1.20 |
| artisan / apprentice | 0.08 | 1.00 |
| miner / industrial_worker | 0.10 | 1.00 |
| scholar / researcher / engineer | 0.06 | 1.00 |
| serf | 0.02 | 0.70 |
| unemployed | 0.02 | 1.00 |
| farmer / subsistence_farmer / tenant_farmer / agricultural_worker / forager | 0.03 | 1.00 |
| 其它 | 0.05 | 1.00 |

触发与升阶：

```text
power = mob × (0.55 + 0.45×min(1, share/0.25)) + 0.20 × (1 − local_sat)
stage_gate = [0, 0.30, 0.45, 0.62, 0.78]
tier_gate  = [0, 0.25, 0.38, 0.54, 0.70]

stage 0 → 1：mob ≥ 0.30 且冷却结束，按 epoch 掷骰
  p = 0.10 × (mob−gate)/(1−gate) × min(2, share×4) × weight × (0.6+0.4×(1−local_sat)) × dt
  上限 5%
stage k → k+1：到达 next_check_day（且冷却已过）时，需同时满足
  mob ≥ stage_gate[k+1] 且 power ≥ tier_gate[k+1]
  满足即升阶。未达到任一门槛时，10 天后复查
```

- 掷骰是无状态哈希：`hash64(day, cell, profession, stage, salt)`；不保存 RNG 状态。
- 满额组织度在 Q16 存储中为 65535。自然组织度的目标达到满额时，每次更新至少向目标推进一个 Q16 单位，避免整数截断卡在门槛下。
- 第 1–3 阶进入新阶段后分别在 14、12、10 个游戏日后复查。行动失败增加组织度，
  前三阶分别增加 2、3、4 个百分点，10 天后复查。
- 短期调试版本写入的 240 天首次复查排程，在下一次动员更新中按最近事件日和该阶正常间隔恢复。
- **自然降阶**：`stage > 0` 且未置待独立位（`(flags & 8) == 0`），距上次阶段变动 `last_event_day` 至少 `10` 天时，若组织度跌破滞回门槛 `stage_gate[stage] - 5%`（1→0: 25%、2→1: 40%、3→2: 57%、4→3: 73%），且对第 1、4 阶额外满足 `s_ema ≥ 0.50`，则 `stage -= 1` 并每 `10` 天复查一次（降到 0 时清 `next_check_day`）。自然降阶**不受** `cooldown_until_day` 阻塞（冷却只防升阶，并继续保留），且**不会**触发 AI 镇压。
- **成功买时间**：成功降阶并把 `next_check_day` 推到 `cooldown_until_day`，冷却期内不升阶。
- 第 4 阶招安、镇压失败或选择弃城时置 `flags & 8`。第 3 阶行动失败不会直接独立。
- **首都保护**。首都可进入不满、抗议、示威，仍有地图干预和告警。第 3 阶到期时不尝试升为第 4 阶。首都不可弃城，已在独立队列中的玩家首都也不会提交建国请求。
- **最后一城不能独立**：`advance_independence` 只在该国仍有 >1 格时提交建国；只剩一城时取消请求，
  给玩家一条「最后一城不能独立」提示，并在次日 prepare 调
  `clear_cell_mobilization_independence(cell)` 清掉该格的 `flags & 8`。链条停留在当前阶
  （通常是第 4 阶），不建国、不重复排队。
- 当前 `stage 4` 只产生事实，不会自动建国；独立由 M3 的服务处理。

## 5. 事实

`GAMEPLAY_FACT_STRATUM_MOBILIZATION = 10` → `PK_EVENT_STRATUM_MOBILIZATION = 18` / `PK_PAYLOAD_STRATUM_MOBILIZATION_V1 = 26`：

```text
cell = 格
i0 = stage, i1 = previous_stage, i2 = profession, i3 = country_slot
value = mobilization_q16, entity_id = 该职业人口
flags = bit0 玩家国 / bit1 首都 / bit3 独立待处理
```

阶段变化或处理行动产生待独立标记时发布。GDScript 常量见 `gameplay_event_bus.gd` 的 `EVENT_STRATUM_MOBILIZATION` / `PAYLOAD_STRATUM_MOBILIZATION_V1`。

## 6. 查询与绑定

- `DCWorldExt.get_cell_mobilization_snapshot(cell_idx)` → `{ok, cell_index, rows[], row_count}`
  - 每行：`profession / mobilization_q16 / satisfaction_ema_q16 / share_q16 / local_sat_q16 / stage / flags / cooldown_until_day / next_check_day / trauma_q16`
- `DCWorldExt.get_country_mobilization_summary(country_slot)` → `{ok, country_slot, row_count, stage_counts[5], unrest_cell_count, top_cells[≤8]}`
  - `stage_counts` 逐职业行统计。`unrest_cell_count` 扫描按地块分组的稀疏行，统计至少有一个职业达到示威或叛乱的不同地块，包含首都，不受 `top_cells` 上限影响。
- GDScript 包装：`EconomyFacade.cell_mobilization_snapshot()` / `country_mobilization_summary()`。

## 7. 军事输入

- 新增 dense 通道 `_cell_garrison_heads` / `_cell_garrison_present`，由 `world_ext_military.cpp` 在每日 `publish_military_ration_satisfaction()` 里随 ration 一起 sparse 推送（只推有驻军 lot 的格）。
- `set_military_cell_garrison(cells, heads)` 是 Economy 的公开 seam（`economy_api.h`），不暴露运行时布局。
- 组织度阶段判定当前**不读**驻军；驻军只用于 M2 的镇压成功率公式。
- 新增军事命令 `MCMD_WAR_DECLARE_FORCED = 43`：payload 同 `war.declare`，但跳过"攻方必须有兵"检查；独立后的原主权国用它"朝廷讨伐"。
- 新增 `MCMD_GARRISON_TRANSFER_CELL = 44`：`cell` + `other`（新主权国句柄）；清 controller、把该格全部驻军 lot 转给新国。GDScript 入口 `MilitaryFacade.transfer_cell_garrison(country, cell, new_owner)`。

## 8. 存档

- PKEC 第 37 段 `SAVE_SECTION_STRATUM_MOBILIZATION` 按 `(cell, profession)` 写出稀疏行，支持跨 chunk。政治权重由职业配置重建，告警数从动员行派生。两者均不增加续算字段。
- 读取校验：cell/profession 范围、owner ≥ -1、stage ≤ 4、Q16 范围、last_event_day ≥ -1；越界拒绝整档。
- 行进入 `state_hash`（逐字段混合，不依赖 struct padding）。
- 首都保存在 PKCN 的 `capital_cell`。启动包可传 `capital_cells`，缺省时回退到该国第一格。`CREATE_COUNTRY` 把首都设为新格。各段版本以 `tools/ci/cpp_save_section_contracts.json` 及对应的运行时常量为准。

## 9. 回归入口

- `tests/economy/stratum_chain_pacing_test.gd` 覆盖 19 个职业从阶段 0 触发不满、无预设组织度的持续低满意度推演、升降阶、冷却、首都保护和同城多职业告警去重。
- `tests/economy/economy_stratum_save_restore_test.gd` 验证动员行存读档及损坏输入拒绝。
- `tests/politics/stratum_unrest_service_test.gd` 通过正式执行器验证首都请愿与罢工、史册、读档后恢复和过期选择、强制危机、弃城建国与宣战。危机地块必须有居民，空领地会被收回。
- `tests/ui/stratum_alert_test.gd` 验证顶栏、告警条、地块提示和史册卡片。`tests/politics_parse_probe.gd` 检查通用、军士和商人文案及选项概率。
- 关联测试包括 `tests/country/country_capital_test.gd`、`tests/economy/satisfaction_runtime_test.gd`、`tests/game/narrative_event_runtime_test.gd`、`tests/game/narrative_window_deferral_test.gd` 和 `tests/game/narrative_popup_suppression_test.gd`。最近一次实测见 [功能现状](../../architecture/feature-status.md)。

## 10. 玩家事件与展示

- `gdext/src/runtime_narrative_unrest.cpp` 按动员事实游标处理玩家领地。进入或退回 1–3 阶的变化写入史册，恢复旧档和复查不重复记史。平息沿用已有通知。独立处理以经济提交的待独立标记为准。
- 第一阶不满保留约 1.5% 的确定性干预抽样，并受普通事件间隔与 540 日干预间隔限制。升到第二阶联名请愿、第三阶全城罢工时逐项入队，不受这两项限制。两者默认给 60 日地图提示，升级、降级、换主或阶层消失会使旧提示失效。玩家的事件类别和 GM 设置仍生效。
- 第四阶按日合并为强制危机。普通情况下后台等待玩家选择全面招安、全面平叛或有序弃城。整批先校验再按地块和职业逐项结算。同一地块只排一次独立请求。独立请求在下一日提交，再下一日建国，原主权国在领土换主后宣战并转移驻军。
- `get_mobilization_odds` 返回 `p_success_q16`、`cost_bp` 和逐项加数。行动 0–5 依次为让步、收买、镇压、无视、招安、弃城。后台按生效日验证并结算，失效的软干预不能发起付款。`apply_mobilization_result` 只修改动员行，支付走经济命令。
- AI 国家在经济更新时自行应对升阶。有驻军时镇压，成功率为 50%，无驻军时无视。自然降阶不触发 AI 镇压。
- 地块档案的人口页按职业展示组织度和阶段。地图的阶层组织度图标显示最高阶段。顶栏「离心 N」和告警条使用 `unrest_cell_count`，为零时隐藏。已发布的国家句柄低 32 位即从零起算的槽位。
- `pknr.stratum_unrest` 与叙事队列、史册一同保存事实游标、独立请求、升阶复查和上次干预日期。缺少动员叙事状态时，后台扫描玩家领地恢复未冷却的当前事件，包含首都。展示和暂停约束见 [界面约束](../ui/constraints.md)。

## 11. 黄金基线

- 2026-11-13 按 5 次 `PK_GOLDEN_CAPTURE=1` 捕获更新 v4 `golden_day_hash_baseline.json`，并由同一结果派生 v2/v3；`golden_day_hash_test.gd` 176 checks / 0 failures。
- 外部推进器 `golden_external_advancers_baseline.v5.json` 同样按 5 次捕获更新；`golden_external_advancers_test.gd` 338 checks / 0 failures。
- `tools/ci/check_golden_determinism.py` 现在显式设置 `PK_GOLDEN_DOMAINS=1`：Godot 的 `OS.set_environment` 在 Windows 上不会传到 GDExtension 的 CRT 环境，否则逐域摘要是空的。
- 长跑平衡仍建议在 Ideology 工作流收口后另跑；本轮只保证逐日确定性基线一致。

