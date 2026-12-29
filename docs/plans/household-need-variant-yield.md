# 居民需求满足优化方案：效率、品质档次与跨需求溢出

> 状态：active
> 关联域：economy
> 落地去向：完成后结论合入 `docs/systems/economy/ 与 docs/design/economy.md`


2026-12-08 正式落地方案（模型版本 v3）。覆盖全部 20 项居民需求与 12 份消费方案。

## 1. 设计目标与边界

让科技解锁的高级消费品在三个层面形成清晰、可感知的正向收益：

1. **效率提升（`variant_service_q16`）**：高级物资单件满足更多需求份数，降低单位需求的实物消耗与价格，释放原料与劳动力。
2. **品质抬升（`variant_satisfaction_grade_q16`）**：即使早期原始物资已买满 100%，升级到加工/成熟物资仍能拉高基本、舒适、奢侈三档的生活满意度，突破早期天花板。
3. **跨需求溢出（`variant_bonus_need_ids / ratio / grade`）**：特定高阶消费品（华服、电脑、汽车）在满足主需求的同时，可按比例为高阶副需求贡献满足度与品质分。

**明确边界**：
- 生存维度（`SAT_DIM_SUBSISTENCE`）与饥荒/寒冷死亡率**严格只看物理覆盖率**，不乘品质档次，也不接受跨需求溢出。
- 保留鞋履（`footwear`）及鞋匠铺/制鞋厂体系，不顺带修改家庭织造棚与土坯场配方。
- 购买优先级、预算顺序、价格弹性、职业基础量与工厂配方效率保持不变。

---

## 2. 架构与公式

### 2.1 效率：`variant_service_q16` 编译期单一收口

- `component_qty_per_need` 表达基础配方/物理比例（如香料 250、白银 90、复合篮子内配比、汽车与燃油配比）。
- `variant_service_q16`（Q16，默认 `65536` = 1.0x，允许范围 `[32768, 262144]`）表达整篮的服务倍率。
- 在 `gdext/src/economy_runtime_catalog_needs_and_signatures.inc` 目录加载阶段，统一预折算生效用量并写入 `NeedComponent::qty_per_need`（保留 `raw_qty_per_need` 仅用于诊断）：

```text
effective_qty_per_need = max(1, component_qty_per_need * 65536 / variant_service_q16)
good_food_equivalent_q16 = clamp(GOODS_SCALE * 65536 / effective_qty_per_need, 1, 4 * 65536)
```

该预折算让全部下游模块（生活成本 `economy_runtime_living_cost.cpp`、报价与 `reference_unit_price`、价格去重缓存键、税费补贴、业主自留、市场扣货、殖民包、军队口粮、家族消费指标、UI 查询）自动对齐同一口径，且热循环零额外除法开销。

### 2.2 品质档次：`variant_satisfaction_grade_q16`

每个 `VariantChoice` 携带 `satisfaction_grade_q16`（`[0, 65536]`；旧的合成测试资源缺列时默认 `65536` 保持向后兼容）。

分档品质地板（Floor）：
- 基本（`SAT_DIM_BASIC`）：`0.80`（`52429`）→ 全原始货买满约 `0.83 ~ 0.85`，全成熟货买满约 `0.97`。
- 舒适（`SAT_DIM_COMFORT`）：`0.55`（`36045`）
- 奢侈（`SAT_DIM_LUXURY`）：`0.40`（`26214`）
- 生存（`SAT_DIM_SUBSISTENCE`）：不乘品质档次。

单需求生活分公式：

```text
effective_bonus       = min(bonus_filled_units, living_target_units * 0.60)
effective_filled      = filled_units + effective_bonus
coverage_q16          = clamp(effective_filled * 65536 / living_target_units, 0, 65535)
avg_grade_q16         = effective_filled > 0 ? clamp(total_grade_weighted * 65536 / effective_filled, 0, 65536) : 0
quality_mult_q16      = floor_q16 + (65536 - floor_q16) * avg_grade_q16 / 65536
living_satisfaction   = coverage_q16 * quality_mult_q16 / 65536
```

- **单调性保证**：买满原始货（`1.0 * 0.83 = 0.83`）必然高于只买一半成熟货（`0.5 * 0.98 = 0.49`）。
- **四个成交入口同步累计 `filled_grade_weighted`**：业主自留产出、主单成交（abundant 与稀缺路径）、兜底替换单、军队国家配给（默认品质 `0.60` = `39322`）。
- **告警口径分离**：`cohort_worst_q16` 继续读纯覆盖率，避免低档买满 100% 误触发缺货告警；UI 拆解展示覆盖率、品质档次与跨需求加成。

### 2.3 跨需求溢出（一货多需）：`bonus_need`

每个 `VariantChoice` 可声明最多一个副需求溢出：
- `bonus_need_stable_id`（`-1` 为无）、`bonus_ratio_q16`（`[0, 65536]`）、`bonus_grade_q16`（`[0, 65536]`）。
- **编译期硬约束**：禁止指向自身（无自环），禁止指向生存需求（`staple_food` / `protein` / `produce` / `clothing`）。
- **防挤出与守恒规则**：
  - 溢出只作用在满意度汇总，不改写预算扣款、市场真实需求 EMA、库存或资金守恒。
  - 仅在同 cohort 的消费方案包含该副需求且 `living_target_units > 0` 时生效。
  - 溢出贡献上限为副需求生活目标的 **60%**（`BONUS_FILL_CAP_Q16 = 39322`），保障奢侈/休闲等独立产业链的市场需求。

---

## 3. 全 20 项需求数值表（12 份消费方案统一口径）

12 份 `data/economy/consumption_plans/*.tres` 由 `tools/economy/apply_need_variant_yield_and_quality.py` 统一维护，保证同一 `(need_id, goods)` 的 `qty / service / grade / bonus` 严格一致。

### 基本需求（floor = 0.80）

| 需求 | 替代品 | 原始件数 | 服务倍率 | 品质档次 | 跨需求溢出 |
| --- | --- | ---: | ---: | ---: | --- |
| 主食 `staple_food` | 采集植物 | 1000 | 1.00 | 0.15 | — |
| 主食 `staple_food` | 原粮/麦/稻/玉米/薯 | 800 | 1.00 | 0.40 | — |
| 主食 `staple_food` | 面包/熟食 | 650 | 1.00 | 0.75 | — |
| 蛋白质 `protein` | 野味 / 鱼 / 肉 / 乳品 / 鱼罐头 | 1000 | 1.00 | 0.25 / 0.30 / 0.40 / 0.55 / 0.70 | — |
| 蛋白质 `protein` | 冷冻食品 | 700 | 1.00 | 0.85 | — |
| 蔬果 `produce` | 蔬菜 | 1000 | 1.00 | 0.30 | — |
| 蔬果 `produce` | 加工食品 | 1000 | 1.35 | 0.75 | — |
| 油脂 `food_fat` | 食用油 | 1000 | 1.00 | 0.60 | — |
| 衣着 `clothing` | 毛皮 | 1000 | 1.00 | 0.25 | — |
| 衣着 `clothing` | 布 | 1000 | 1.25 | 0.55 | — |
| 衣着 `clothing` | 鞋履 | 1000 | 1.25 | 0.65 | — |
| 衣着 `clothing` | 衣物 | 1000 | 1.54 | 0.85 | — |
| 衣着 `clothing` | 华服（高储蓄门控） | 1000 | 1.54 | 0.95 | `luxury` (0.60 / 0.90) |
| 居住 `housing` | 芦苇/草皮/土坯篮 | 1000 | 1.00 | 0.25 | — |
| 居住 `housing` | 石材/砖篮 | 1000 | 1.15 | 0.50 | — |
| 居住 `housing` | 水泥/混凝土篮 | 1290~1400 | 1.35 | 0.75 | — |
| 居住 `housing` | 建筑构件 | 1400 | 1.54 | 0.90 | — |
| 卫生 `hygiene` | 肥皂 | 1000 | 1.00 | 0.40 | — |
| 卫生 `hygiene` | 洗涤剂 | 1000 | 1.35 | 0.80 | — |
| 医疗 `healthcare` | 草药 | 1000 | 1.00 | 0.20 | — |
| 医疗 `healthcare` | 成药 | 1000 | 1.35 | 0.65 | — |
| 医疗 `healthcare` | 抗生素 | 450 | 1.00 | 0.95 | — |
| 家庭能源 `home_energy` | 木柴 | 1000 | 1.00 | 0.15 | — |
| 家庭能源 `home_energy` | 木炭 | 800 | 1.00 | 0.40 | — |
| 家庭能源 `home_energy` | 煤 | 850 | 1.0625 | 0.45 | — |
| 家庭能源 `home_energy` | 天然气 / 精炼燃料 | 750 | 1.00 | 0.70 / 0.75 | — |
| 家庭能源 `home_energy` | 电力 | 700 | 1.078 | 0.90 | — |
| 职业装备 `work_equipment` | 石器 / 青铜 / 金属 / 精密工具 | 1000 | 1.00 / 1.15 / 1.30 / 1.54 | 0.15 / 0.40 / 0.65 / 0.90 | — |

### 舒适需求（floor = 0.55）

| 需求 | 替代品 | 原始件数 | 服务倍率 | 品质档次 | 跨需求溢出 |
| --- | --- | ---: | ---: | ---: | --- |
| 调味 `seasoning` | 盐 / 香料 | 1000 / 250 | 1.00 | 0.40 / 0.70 | — |
| 家庭用品 `household_goods` | 家具 / 皮具 | 1000 | 1.00 | 0.45 | — |
| 家用器皿 `domestic_wares` | 陶器 / 玻璃器皿 / 金属器皿 | 1000 / 800 / 700 | 1.00 | 0.30 / 0.60 / 0.80 | — |
| 交通 `transport` | 马 | 1000 | 1.00 | 0.35 | — |
| 交通 `transport` | 汽车 + 精炼燃料 | 779 + 1200 | 1.00 | 0.80 | `status_goods` (0.35 / 0.80) |
| 通信 `communication` | 无线电 / 电信设备 | 1000 / 750 | 1.00 | 0.40 / 0.70 | — |
| 通信 `communication` | 无线电+电池 / 电信设备+电池 | 1000+1000 / 750+1000 | 1.25 | 0.60 / 0.90 | — |
| 教育文化 `education_culture` | 手稿 / 纸 / 印刷品 | 1000 | 1.00 / 1.00 / 1.35 | 0.20 / 0.35 / 0.70 | — |
| 教育文化 `education_culture` | 电脑（含科技点变体） | 1000 | 1.54 | 0.90 | `recreation` (0.40 / 0.80) |
| 休闲 `recreation` | 饮料 / 电脑 | 1000 | 1.00 / 1.25 | 0.45 / 0.70 | — |
| 耐用品 `durable_goods` | 家用电器 / 自动系统 | 1300 / 1400 | 1.25 / 1.54 | 0.65 / 0.90 | — |

### 奢侈需求（floor = 0.40）

奢侈与身份需求承担中后期财富回笼（wealth sink），通过高品质档次（`0.50 → 0.90`）拉开满意度上限，不对单件消耗打折（维持 `1.00x`）：

| 需求 | 替代品 | 原始件数 | 服务倍率 | 品质档次 | 跨需求溢出 |
| --- | --- | ---: | ---: | ---: | --- |
| 奢侈 `luxury` | 饮料+白银 / 精致家具 / 华服 | 1000+90 / 1000 / 1000 | 1.00 | 0.50 / 0.80 / 0.90 | — |
| 身份 `status_goods` | 毛皮 / 珠宝 | 1000 | 1.00 | 0.55 / 0.70 | — |

---

## 4. UI 展示与验证

- `explain_cohort_satisfaction` 输出 `satisfaction_model_version = 3` 及三档品质地板与溢出封顶参数。
- `get_cell_population_snapshot` 额外导出 `welfare_need_coverage_q16`、`welfare_need_quality_grade_q16`、`welfare_need_bonus_ratio_q16`，供格子面板与阶层档案 Tooltip 展示「覆盖率 · 品质 · 跨需求加成 → 生活分」。
- 回归验证由 `tests/economy/need_variant_yield_quality_test.gd` 与既有经济测试覆盖。
