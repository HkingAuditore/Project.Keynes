# 世界难度与居民需求缩放：实现评估（未改代码）

状态：评估稿，2026-12-04。本文只做实现方案与风险判断，不含代码改动。

## 0. 已确认的决策（2026-12-04）

| # | 决策 | 影响 |
|---|---|---|
| 1 | 难度**同时驱动**居民需求系数和现有 AI 难度，一起做 | AI 难度从 3 档扩到 4 档，并且改由世界难度传入（不再靠 `PK_COUNTRY_AI_DIFFICULTY`） |
| 2 | 四档：**简单 / 普通 / 困难 / 极难**；**简单 = 1.0 倍 = 当前行为**；倍率 **1.0 / 1.5 / 3.0 / 6.0**；**默认普通** | 现有行为是最简单档。系数只能 ≥ 1.0。"零行为变化"的保证绑定在**简单**档，而默认档是普通，所以默认开局就是 1.5 倍需求 |
| 3 | 接受「困难档生存线也变高（更容易饿死）」 | 第 1 档（基本/生存）系数可以 > 1.0，不必为它单开例外 |
| 4 | **不允许中途改难度** | 不新增 Resolve/Apply 玩法命令、不做 GM 开关；存档侧只做"跨难度拒绝"，不做迁移 |

第 2 条推出一条必须先定的工程问题：既然当前行为等于简单档，那么
`NewGameConfig.create_default()` 的默认值决定了 76 个测试脚本、`web_autotest`、
各 headless 探针的基线是否还是当前数值。本文的取舍见 §8。

## 1. 结论

1. **乘数应该在运行时乘进 `_needs[].base_qty_per_person`，不要在 catalog 编译期烘进去。**
   装表点是 `gdext/src/economy_runtime_catalog_needs_and_signatures.inc:153`，配合一个新 profile 键
   （`gdext/src/economy_runtime_profile.cpp:27` 的 `configure_profile`）。
   理由：`configure()` 先跑 `configure_profile` 再跑 `compile_catalog`
   （`gdext/src/economy_runtime_configuration.cpp:50`），profile 值在装表时一定已就绪；
   而 catalog 不动，`catalog_hash`、`res://data/loading_catalog_v1/economy.res` 预烘包、
   指纹校验全部不受影响。
2. **一处乘数能覆盖全部 14 个需求计算点**（需求下单、生存线、满意度分母、两条生活成本、
   承载力、殖民口粮、军队口粮、业主实物、军队生活成本视图），无需逐点改。
3. **系数按 `satisfaction_tier` 分三档比单值更值**：tier 1（基本/生存）、tier 2（舒适）、
   tier 3（奢侈）在数据里已经分开，且 tier 3 的 `living_cost_weight_q16 = 0`，放大它不会抬工资底线，
   也不会抬高饿死线——这是唯一能"困难但不至于开局饿死"的档位组合。
4. **简单档必须严格等于 `Q16_ONE`（1.0）**。现网行为就是简单档，所以零行为变化的保证落在这里：
   现有黄金/回放/存档用例只要走简单档就全部保持有效，不需要重录基线
   （仓库 2026-11-11 已决定不维护黄金基线）。
5. 真正的成本不在乘数本身，而在三处容易漏的一致性：**GDScript 生成期口粮**、
   **生活成本的 thread_local 缓存键**、**存档身份校验**。漏前两处会出玩家可见的 bug，漏第三处违反
   规则 1/5（读档后静默换难度）。

## 2. 现状：居民需求从数据到结果

### 2.1 数据源

| 数据 | 位置 | 说明 |
|---|---|---|
| 每计划每人每日需求 | `data/economy/consumption_plans/*.tres` 的 `base_qty_per_person` | GOODS_SCALE=1000 定点；如 agrarian 主食 426 = 0.426 单位/人/日 |
| 需求属性 | `data/economy/needs/*.tres` | `satisfaction_tier` 实测为 1/2/3，`living_cost_weight_q16` 为 1.0/0.5/0.0，`satisfaction_weight_q16` |
| 民族系数 | `data/economy/ethnicities/*.tres` → `ethnicity_need_factor_q16` | 民族 × 需求 的 Q16 表，原生侧已存在 |
| 科技消费系数 | `EconomyProfile.tech_consumption_*_q16` | 已按时代缩放非食物需求（早期 0.6） |

档位分布（实测 20 个需求）：

- tier 1（基本，生活成本权重 1.0）：staple_food、protein、produce、food_fat、clothing、home_energy、housing、hygiene、healthcare、work_equipment(0.5)
- tier 2（舒适，0.5 或 0）：communication、domestic_wares、household_goods、seasoning、transport、education_culture、recreation
- tier 3（奢侈，权重 0）：luxury、status_goods

### 2.2 装配链

```
NewGameConfig.base（schema 3）
  → main_menu.gd:_start_new_game → GameFlow.begin_new_game
  → world_runtime_host.gd:93 _new_game_config
  → world_runtime_generation_adapter.gd:533 _apply_world_setup_base_config（host 字段）
  → map_country_initializer.gd:653 _configure_economy_runtime_cooperative
       → economy_catalog.gd compile_native_catalog（catalog["catalog_hash"]）
       → economy_facade_configuration.gd:28 profile.to_native_profile()
       → ext.configure_economy(catalog, profile, cells, seed)
            → economy_runtime_configuration.cpp:50 configure_profile() → compile_catalog()
                 → economy_runtime_catalog_needs_and_signatures.inc:153 装 _needs[]
                 → economy_runtime_carrying.cpp:247 派生 _carrying_survival_food_per_person
```

存档侧：`new_game_config` 作为 `dynamic_world` provider 的 section 原样持久化
（`scripts/game/save_modules/geography_state.gd:22`），读档时先 `NewGameConfig.from_dictionary`
再按同一 config **重新生成世界**，然后才 restore 各 provider。
所以难度只要在 `NewGameConfig.base` 里，读档会自动带回来——这是零成本的一半。

### 2.3 需求数值的 14 个消费点

| 用途 | 位置 | 是否随 `base_qty` 缩放 |
|---|---|---|
| 家庭下单量 | `gdext/src/economy_runtime_market.cpp:283` | 是 |
| 生存线（饿死阈值） | `gdext/src/economy_runtime_market.cpp:618` | 是 |
| 满意度分母 `living_target` | `gdext/src/economy_runtime_market_section_bundle_quotes.inc:311` | 是 |
| 军队配给目标 | 同文件 `:232` | 是 |
| 单格生活成本 | `gdext/src/economy_runtime_living_cost.cpp:269, 367` | 是 |
| 批量生活成本（工资底线/劳动信号） | 同文件 `:429, 566` | 是 |
| 承载力口粮基准 | `gdext/src/economy_runtime_carrying.cpp:247` | 是（装表后派生） |
| 殖民补给 2 处 | `economy_runtime_colonization_kit_buffer.cpp:156`、`_kit_planning.cpp:114` | 是 |
| 军队口粮 | `runtime_economy_army_personnel_consumption.cpp:93` | 是 |
| 军队生活成本视图 | `economy_runtime_military_view.cpp:268` | 是 |
| 业主实物保留 | `economy_runtime_lineage_branch_effects_section_owner_funding.inc:28` | 是 |
| 满意度"需求是否可用"判定 | `economy_runtime_satisfaction.cpp:168`（`base_qty<=0` 即视为不可用） | 需给下限 |

关键语义：满意度 = `filled_units / living_target_units`。两者都由 `base_qty` 派生，
所以放大 `base_qty` 的效果是"居民要得更多、按同样供给更不满足"，而不是"公式换了"。

## 3. 三个设计决策

### D1 乘数放在哪一层

| 方案 | 做法 | 优点 | 代价 |
|---|---|---|---|
| A. 烘进 catalog | `economy_catalog_market_compiler.gd:187` 编译时乘 | 旧档自动按 `catalog_hash` 拒绝，白拿 | 预烘包要按难度做 N 份或缓存键分难度；缓存的 dict 要深拷贝并重算 hash；内容身份与难度耦合 |
| **B. 运行时 profile 乘数（推荐）** | `EconomyProfile.to_native_profile()` 多一个键，原生 `configure_profile` 存成员，装表时乘 | catalog/hash/预烘全不动；热循环零成本；一处收口 | 该键不进任何 hash，**必须**显式持久化 + 校验 |
| C. 复用 modifier 的 `economy.city.need.*.consumption_factor` | 世界级 modifier 实例 | 不改原生 | 只到"下单"一点，到不了生存线/满意度分母/生活成本/承载力；且 modifier 语义是可增删的动态效果，不适合世界常量 |

推荐 B。`configure_economy` 的 `profile` 参数目前两个调用点都传 `null`
（`map_country_initializer.gd:324` 省略、`:667` 显式 null，回落 `res://data/economy/default_economy.tres`），
这是一个现成但未使用的接缝——难度正好从这里进，不需要新增脚本绑定，也不需要重生成
`native_binding_manifest.json`。

### D2 乘在哪个数

推荐乘 `base_qty_per_person`（装表时一次性乘好）。三个后果必须写进设计说明：

1. **生存线同比放大**：困难档"维持生存所需的热量"也变大，早期更容易饿死。
2. **工资底线同比放大**：生活成本基数是工资下限的锚（`prepare_cell_wages`），
   所以困难档同时抬工资；但工资受 `wage_income_cap_ratio_q16`（1.2× 人均预期营收）封顶，
   不会完全对冲，净效果仍是更难。
3. **承载力反向放大**：`_carrying_survival_food_per_person` 变大 → 同一片地的 K_eff 变小 →
   人口上限下降。方向合理（困难=地更"贫"），但这是隐式耦合，要写进文档，否则以后会有人当成 bug。

若玩法上不想让上面三项一起动，唯一诚实的做法是给"生存线"和"承载力口粮"各自单独定义
（不乘或乘另一个系数），那就不是单点收口了，必须在 `feature-guides` 写清哪几处是例外。

### D3 系数粒度

推荐 **3 档（按 `satisfaction_tier`）× 4 个难度**，`PackedInt32Array` 存 profile。
因为"简单 = 当前"，系数起点是 1.0，只能往上加；首发三档同值（玩家的"整体需求倍数"），
分档是后续只改数据的调参面：

```text
             tier1 基本/生存   tier2 舒适   tier3 奢侈     整体
简单 easy        1.00            1.00         1.00       1.0×   ← Q16_ONE，逐字节等于当前行为
普通 normal      1.50            1.50         1.50       1.5×   ← 默认档
困难 hard        3.00            3.00         3.00       3.0×
极难 extreme     6.00            6.00         6.00       6.0×
```

**这组倍率同时是生存线和承载力的倍率**（见 5.7），必须先用 soak 量出四档的人口曲线再定稿；
数值集中在 `scripts/game/world_difficulty.gd` 一处，调参不碰代码逻辑。

### D4 AI 难度同步（决策 1）

AI 侧今天只有三档，且**不进存档、靠环境变量覆盖**：`country_ai_catalog.gd:29` 的
`@export_enum("easy","normal","hard")`，`compile_native_catalog(seed)` 在 `:133-148`
读 `PK_COUNTRY_AI_DIFFICULTY` 并映射三个倍率（噪声 / 节奏 / 储备），`normal` 是三个 1.0 的默认分支。

改成"由世界难度驱动"需要三步：

1. **档位扩到四档**：`@export_enum` 加 `"extreme"`，`match` 加一行
   （起点建议 `noise 0.25 / cadence 0.60 / reserve 0.60`，从 hard 的 0.4 / 0.75 / 0.75 外推）。
2. **传入而不是自取**：`compile_native_catalog(seed, difficulty_override := "")`，
   由 `map_country_initializer.gd` 从 `WorldDifficulty` 取当前世界的 AI 档位传入；
   环境变量退为**仅新局可用的开发覆盖**，读档时忽略并 `push_warning`。
3. **映射表**（一处定义，和需求系数并列在 `world_difficulty.gd`）：

```text
世界难度   简单 → easy     普通 → normal    困难 → hard    极难 → extreme
```

两条免费收益 / 一个必须注意的点：

- AI 目录哈希进 `country_ai_catalog_hash`（`country_ai_runtime.cpp:110`），
  所以 `pkai` 段天然拒绝跨难度读档——AI 这半边的存档身份**不需要额外工作**。
- 反过来，这也意味着**难度必须在 AI 目录编译前确定**，否则一个用普通编译、按简单玩的档会在 restore 时报
  `catalog_hash_mismatch`。世界难度要在 `map_country_initializer.gd:154` 调用
  `_configure_country_ai`（定义在 `:488`，内部走 `CountryAiFacade.configure`）之前就可用。
- `docs/cpp-dots-runtime/country-ai-runtime.md` 的"模式与难度"一节要同步改成四档并写清"世界难度决定，不进环境变量"。

## 4. 改动清单（文件级）

### 4.1 定义与 UI

| 文件 | 改动 |
|---|---|
| 新建 `scripts/game/world_difficulty.gd` | 四档难度 ↔ 三档需求系数 + AI 档位的唯一真源；给 UI、`NewGameConfig`、生成期 bootstrap、profile 注入、AI 目录编译共用 |
| `scripts/game/new_game_config.gd` | `base["difficulty"]`（int id）；仿 `LAND_LAYOUT_PRESETS`/`apply_land_layout` 加 `DIFFICULTY_PRESETS`；`validate()` 加白名单。**不要**加新的顶层 key（`to_dictionary:208`/`from_dictionary:299` 白名单只有 country/base/world_controls/climate/research，加就会逼 schema bump） |
| `scripts/ui/main_menu_world_setup.gd` + `main_menu.gd` | 新增枚举行（照 `_add_advanced_spin`/`_configure_land_layout_options`），`_start_new_game:568` 写入 `config.base` |
| `scripts/ui/world_setup.gd` | `BASE_FIELDS` 加一行 `type:"option"`（id 必须 int，`_set_control_value` 用 `int(value)`）；旧 JSON 因为按键读取而天然兼容，`"version": 4` 不用动 |
| `scripts/game/web_autotest.gd:187` | `build_config` 给显式默认值 |
| `scripts/country/country_ai_catalog.gd` | `@export_enum` 加 `"extreme"`；`compile_native_catalog(seed, difficulty_override := "")`；环境变量退为仅新局的开发覆盖 |

### 4.2 传到模拟

| 文件 | 改动 |
|---|---|
| `scripts/game/world_runtime_adapters.gd` | host 上加难度字段（照 `test_economy_population_scale`） |
| `scripts/game/world_runtime_generation_adapter.gd:533` | `_apply_world_setup_base_config` 读取并 clamp |
| `scripts/country/map_country_initializer.gd:324, 667` | 由难度生成/克隆 `EconomyProfile` 后传入（照 `:78-91` 已有的国家 profile A/B 注入写法） |
| `scripts/data/economy_profile.gd` | 加 `@export` 的三档 Q16 数组 + `to_native_profile()` 键 |
| `scripts/country/country_ai_facade.gd` + `map_country_initializer.gd:154` | AI 档位取 `WorldDifficulty` 的值传进目录编译，不再让 catalog 自己读环境变量 |

### 4.3 原生

| 文件 | 改动 |
|---|---|
| `gdext/src/economy_runtime_profile.cpp:27` | 读 `need_scale_by_tier_q16`，`clamp` 到 `[Q16_ONE/8, Q16_ONE*4]`（**不能是 0**：`satisfaction_need_available` 会把 0 当作"该需求不适用"，等于删维度） |
| `gdext/src/economy_runtime_internal_state_members*.h` | 加 4 项成员 |
| `gdext/src/economy_runtime_catalog_needs_and_signatures.inc:153` | 装表时按 `need_satisfaction_tiers[need_stable[n]]` 选档，`mul_div_sat(need_base[n], scale, Q16_ONE, sat)` |
| `gdext/src/economy_runtime_living_cost.cpp:454` | 生活成本 thread_local 缓存的 `same_basis` 判定要掺入难度（见 5.2） |

### 4.4 存档

| 文件 | 改动 |
|---|---|
| `gdext/src/economy_runtime_persistence_header.cpp` + `..._header_section_world_compatibility.inc` | 头里加 int32 系数表；restore 时比对；新增独立错误码（照 `save_trade_profile_mismatch` / `save_family_policy_profile_mismatch` 的"一条规则一个理由"写法）。ECP2 schema 63→64，读旧档按 `Q16_ONE` 缺省（读侧已有 62/63 兼容写法） |
| `tools/ci/cpp_save_section_contracts.json` | ECP2 同 tag 的 `economy` 与 `family` 两行必须同时改 |
| `docs/architecture/current-state.md` | 存档表与继续态条目（顺带修 `ECP2 schema 62` 的过期描述） |

### 4.5 生成期 GDScript 必须同比缩放

这三处直读 `plan.base_qty_per_person`，不乘就会出现"开局口粮按简单配、需求按困难算"的开局饥荒：

- `scripts/economy/starter_settlement_bootstrap.gd:331`
- `scripts/economy/starter_economy_inputs.gd:89-99`（衣物需求）
- `scripts/economy/starter_economy_supply_search.gd:283`

根治做法是让它们从 `WorldDifficulty` 取"当前难度下的需求数量"，而不是直接读 `.tres` 里的原值。

### 4.6 展示

玩家看到的都是已缩放数字，界面必须显式写出"难度：困难（基本 ×1.10，舒适 ×1.35，奢侈 ×1.60）"，
否则无法解释"为什么同一个村子里需求变多了"。放在创建页、暂停菜单的规则页，以及城市卷宗。

## 5. 一致性与确定性风险（按踩坑概率排序）

### 5.1 简单档必须严格等于 1.0

现网行为就是简单档，`Q16_ONE` 时所有乘法是恒等（`mul_div_sat` 精确），逐日状态哈希不变。
这决定现有 `check_golden_determinism.py`、`check_replay_matrix.py`、回放与存档用例只要走简单档就全部保持有效——
仓库已决定不维护黄金基线（`docs/architecture/development-guide.md` 的护栏与检查），所以不需要重录任何东西。
但一旦默认档位不是简单，所有不带显式难度的测试基线（76 个用 `create_default()` 的脚本）都会变，
取舍见 §8。

### 5.2 生活成本缓存键（会出真 bug）

`economy_runtime_living_cost.cpp:402-470` 用 `thread_local` 缓存，`same_basis` 里比较的是
`_catalog_hash`。难度乘的是 `_needs` 而不是 catalog，所以 `_catalog_hash` 相同、成本却不同。
同进程内"回主菜单 → 换难度开新局"会命中上一局的缓存，首日生活成本（进而工资底线）串味。
必须把难度掺进 `same_basis`，或提供一个每次 configure 自增的 `_catalog_generation` 参与比较。

### 5.3 存档身份

`_needs` 不进存档，重配置时重建，所以结构上安全；不安全的是**存下来的派生绝对值**：
`market.stock/price/demand_ema`、`labor_signals.*_living_cost`、`building_role_*_living_cost`、
`needs_satisfaction`、`person_needs.desired_period_units`、`income_ema`、`carrying_sat`。
如果允许"读档后换难度"，这些量会有一段时间对不上。

决策 4 已经排除中途改难度，所以这里的 ECP2 头校验只有一个作用：**把"不可能发生"变成"可测的拒绝"**。
像 `family_runtime_mode` 那样写进头里做 `save_*_profile_mismatch` 校验，成本约 20 行，
换来一条可写进测试的不变量——跨难度读档一律明确报错，而不是悄悄按新难度继续算。
不做这一步也不会立刻出 bug（config 是唯一来源），但会丢掉这条保障，且以后加 GM 改难度时要返工。

### 5.4 0 系数陷阱

`satisfaction_need_available` 用 `base_qty_per_person <= 0` 判"需求不可用"，0 系数会让该档
满意度维度直接消失（分母变化），`living_cost` 静默跳过，承载力回落到 `food_need_count × GOODS_SCALE`
的兜底值。系数必须 clamp 到正数下限。

### 5.5 生成期与运行期同源

见 4.5。这是最容易漏、表现最像"新难度有 bug"的一点。

### 5.6 静态护栏的空间

`check_size_ratchet.py` 上限 799 行：`economy_runtime_profile.cpp` 现 635 行、
`economy_runtime_persistence_header.cpp` 现 789 行（仅 10 行余量）、
`map_generator.gd` 已超基线 1 行。改动应尽量塞进已有函数，必要时按职责拆新文件
（拆文件要走 `docs/architecture/source-module-splits.md` 的流程）。

### 5.7 1.5 / 3 / 6 倍同时也是承载力和人口均衡的倍数（必须先量）

`_carrying_survival_food_per_person` 是承载力的分母（`economy_runtime_carrying.cpp:247`），
它按同一个 `base_qty_per_person` 派生，所以：

```text
承载力 K ∝ 1 / 倍数
```

再叠加"每单位劳动的口粮产出大致不随倍数变化"，均衡是：

| 档位 | 需求倍数 | 人口均衡 | 每人实际拿到的货物 |
|---|---|---|---|
| 简单 | 1.0 | 现状 | 现状 |
| 普通（默认） | 1.5 | ≈ 现状的 2/3 | ≈ 1.5× |
| 困难 | 3.0 | ≈ 现状的 1/3 | ≈ 3× |
| 极难 | 6.0 | ≈ 现状的 1/6 | ≈ 6× |

在"人均口粮"这个量上，这组倍率是自洽的：世界更稀疏、每个人更"能吃苦"。
真正的风险不在饿死，而在**推进门槛**——家族成立要 30 人（`family_min_founder_people`）、
建筑要工位、科研要人口，人口掉到 1/3～1/6 后，困难/极难档可能永远停在石器时代。
这不是能靠推演判断的事，必须量：

1. 四档同 seed 跑 `tests/economy/economy_balance_soak.gd` 30–60 年，记录
   人口、时代、建筑总数、饿死占比、家族数；
2. 看困难/极难档是否出现"人口长期 ≤ 起始聚落、时代不前进"的死亡螺旋；
3. 若出现，优先调 **tier1 与 tier2/3 分开**（tier1 用小倍数、舒适/奢侈保留大倍数），
   而不是整体降倍数——这样"变难"主要落在满意度压力上，不会把世界规模砍掉。

## 6. 验证计划

1. **零变化证明**：简单档跑 `check_golden_determinism.py --runs 3` 与
   `check_replay_matrix.py`，必须与改动前一致。这一步不需要 `--compare-to`
   （那是给"不改行为的重构"用的，不能用来"证明"本功能）。
2. **同 seed 跨难度**：四档逐日状态哈希两两不同，且各自可重复（同样输入同样结果）。
3. **跨难度拒绝**：困难档存档在普通/简单档加载，必须报独立错误码；
   旧档（无该字段）按简单处理，必须能加载。
4. **冷启动连续**：每档做一次 ≥8 天、且跨规划/投资边界的读档对比，与不中断跑逐日一致
   （`docs/architecture/feature-guides.md` 的"固定经济游戏日"一节要求）。
5. **开局一致性**：同一 seed 在四档下，起始聚落的口粮/仓储规模随难度同向变化，不能出现首日饥荒。
6. **经济 soak**：`tests/economy/economy_balance_soak.gd` 跑 30–60 年，四档都要看：
   简单档保持现状、普通（默认）档人口降到约 2/3 但不出现死亡螺旋、困难/极难档至少还能推进一个时代；
   指标见 5.7。
7. **AI 同步**：四档编译出的 `country_ai_catalog_hash` 两两不同；跨难度 `pkai` 段被拒绝；
   行为随档位单调变难（噪声降、节奏快、储备少）。
8. 静态护栏按 `.github/workflows/runtime-checks.yml` 的 18 个脚本全跑；
   `python -m unittest discover -s tools/factory/tests`（规则 6 的门禁拒绝用例）。

## 7. 工作量与分期

| 阶段 | 内容 | 规模 | 风险 |
|---|---|---|---|
| P1 最小可用 | 四档难度枚举 + 三档系数 + profile 键 + 装表乘法 + 主菜单选项 + `new_game_config` 字段 + **生成期三处同比**（4.5 必须一起做，否则首日饥荒） | 原生 ~25 行、GDScript ~110 行、UI ~15 行 | 中：漏 4.5 或 5.2 会出玩家可见 bug |
| P2 一致性闭环 | 生活成本缓存键、ECP2 头校验与独立错误码；AI 档位扩到四档并改为传参 | +~140 行，含两行 JSON 注册表 | 低，但是评审重点 |
| P3 体验与文档 | 创建页/暂停页/城市卷宗显示实际系数；`feature-guides` 专项约束；`feature-status` 验证记录；`country-ai-runtime.md` 四档说明 | 文档为主 | — |
| P4 基线口径 | 默认档改普通后，把断言当前数值的用例显式切到简单，逐条判断失败是"数值变了"还是"真坏了" | ~半天，测试文件为主 | 中：容易把真 bug 当基线变化放过去 |

总计约 2–2.5 人日（1.5/3/6 的跨度让四档验证矩阵和基线口径都变重）。

## 8. 默认档位与测试基线

默认档位已定：**普通（1.5×）**，且 `NewGameConfig.create_default()` 也是普通，
让"配置默认 = 玩家默认"，不再维护两套默认值。代价必须接受：

`create_default()` 是 76 个测试脚本、`web_autotest`、各 headless 探针共用的入口，
改成普通后这些基线整体位移 1.5×。处理办法：

1. `WorldDifficulty` 暴露 `BASELINE := 简单`，凡是**断言当前数值**的用例显式传简单；
   只做"能跑通/不崩"的用例留在默认普通。
2. 先跑一遍 `run_regression_checks.py` 与 soak，拿到失败清单再逐条判断
   （是"基线数值变了"还是"真的被 1.5 倍弄坏了"——后者才是 bug）。
3. 没有提交的黄金基线要对照，所以不存在"重录基线"的动作，只有"改口径"的动作。

这一项的额外工作量约半天，已经计入 §7。

## 9. 实现进度

### 9.1 已完成（第一轮，代码已落地）

| 层 | 改动 |
|---|---|
| 定义 | 新增 `scripts/game/world_difficulty.gd`：四档、三档系数（1.0/1.5/3.0/6.0）、AI 档位映射、UI 选项与说明文案、生成期口径、`describe()` 展示串 |
| 配置 | `NewGameConfig.base["difficulty"]`（默认普通）；`validate()` 里**缺失按简单**（旧档语义）、**越界明确拒绝** `difficulty_out_of_range`；不进顶层，不需要升 schema |
| 经济 profile | `EconomyProfile.need_scale_by_tier_q16` + `to_native_profile()` 键；由 `WorldDifficulty.apply_to_profile()` 写进副本 |
| 原生 | `configure_profile` 读取并 clamp 到 `[Q16/8, Q16*16]`；装表时按 `Need::satisfaction_tier` 折进 `_needs[].base_qty_per_person`；生活成本 `thread_local` 缓存键掺入难度 |
| 注入 | `map_country_initializer` 两处 configure 传难度 profile；**简单档仍传 null**，保证基线连对象构造都不变 |
| AI | `country_ai_catalog` 扩到四档并加 `extreme` 分支；`compile_native_catalog(seed, difficulty_override)` 里世界难度优先于环境变量；`CountryAiFacade.configure` 透传；世界难度在 `_configure_country_ai` 处按档位传入 |
| 生成期 | 开局口粮（`starter_settlement_bootstrap`）、食物需求（`starter_economy_supply_search`）、衣物需求与食物建筑配额上限（`starter_economy_inputs`）都按 tier 1 同比；难度经 `WorldDifficulty.set_active_generation()` 显式传递，**每次生成先复位**，不继承上一次世界 |
| UI | 主菜单新建表单在 PolityCol 新增"世界难度"下拉 + 说明；开发页 `world_setup.gd` 的 `BASE_FIELDS` 新增难度行（选项由 `WorldDifficulty.option_items()` 提供） |
| 测试 | `new_game_config_test.gd` 增加四条断言：默认档=普通、简单档系数=1.0、旧档缺字段回退简单、越界拒绝 |

### 9.2 已跑通的验证（2026-12-04）

| 项 | 结果 |
|---|---|
| 原生重建 `scons platform=windows target=template_debug` | 通过（17.9 MB DLL，整包重编） |
| `--check-only` 逐个解析改过的脚本 | 全部通过 |
| `tests/game/new_game_config_test.gd` | 39 checks / 0 failures（含新增 4 条难度断言） |
| `tests/game/main_menu_foreign_count_test.gd` | 0 failures（主菜单含新难度控件可实例化） |
| `tests/economy/economy_test_bootstrap_test.gd` | 通过 |
| `tests/ui/ui_scene_structure_test.gd` | 9 failures，全部是改动前就存在的（诊断面板/布局卡/预览的运行时控件）；本轮新增的 3 条（`main_menu_world_setup` 的 OptionButton/Label/VBoxContainer）已通过改为场景节点修掉 |
| `tests/runtime/golden_day_hash_test.gd` | 通过：**默认普通档（1.5 倍）**完整生成世界 + 8 天逐日提交，`starter settlement soak: 203 checks, 0 failures` |
| 静态护栏 | `check_module_map` / `check_script_native_access` / `check_save_contracts` / `check_module_contracts` / `check_cpp_deps` / `check_runtime_advancers` / `world_ext_bindings` / `check_cross_domain_inventory` / `check_resolve_apply` / `check_committed_views` 全 0 violations；`check_size_ratchet` 只剩改动前就存在的超限文件 |

注意：`check_size_ratchet` 与 `check_world_ext_bindings`（manifest 少 4 个方法）在本机是**改动前就红**的，
不属于本功能引入。

### 9.3 未完成

1. ECP2 头校验与独立错误码（P2，见 5.3）。
2. 暂停菜单与城市卷宗显示难度和实际系数；`feature-guides` 专项约束；`feature-status` 验证记录。
3. **四档 soak 测量**（1.0 / 1.5 / 3.0 / 6.0 倍的人口与时代推进），据 5.7 的判断决定是否给 tier 1 加阻尼；
   目前只证明了 1.5 倍能正常跑，没有证明 3 倍、6 倍的世界还能推进时代。
4. 默认档改普通后，其余测试脚本的基线位移评估（§8 的 P4）：本机只跑了与本改动直接相关的四五个用例，
   全量 `run_regression_checks.py` 尚未跑。
5. `docs/cpp-dots-runtime/country-ai-runtime.md` 的"模式与难度"一节仍写三档，需同步成四档。
