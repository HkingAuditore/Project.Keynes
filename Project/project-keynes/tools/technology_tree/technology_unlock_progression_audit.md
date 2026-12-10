# Technology Unlock Progression Audit

- Reviewed same-output technology edges: `17`
- Reviewed building pairs: `19`
- Identification nodes with direct building unlocks: `0`
- Non-increasing same-family upgrade pairs: `0`
- Result: `PASS`

## Reviewed Relations

| Source | Target | Classification | Shared output building pairs |
|---|---|---|---|
| 发电机 (`tech.electric_generation`) | 核能 (`tech.nuclear_energy`) | `specialization` | 燃煤发电厂 -> 核电站 (electricity); 河流水力发电站 -> 核电站 (electricity) |
| 纤维捻制 (`tech.fiber_twisting`) | 毛皮缝制 (`tech.fur_sewing`) | `specialization` | 韧皮裹衣棚 -> 毛皮缝制棚 (clothing) |
| 火药配制 (`tech.gunpowder_formulation`) | 机械制药 (`tech.military.powder_milling`) | `upgrade` | 火药坊 -> 水力火药厂 (black_powder) |
| 畜群管理 (`tech.herd_management`) | 屠宰分割 (`tech.meat_processing`) | `specialization` | 游牧营地 -> 屠宰场 (edible_oil) |
| 生皮刮制 (`tech.hide_scraping`) | 毛皮缝制 (`tech.fur_sewing`) | `specialization` | 生皮刮制棚 -> 毛皮缝制棚 (clothing) |
| 马匹驯化 (`tech.horse_domestication`) | 牧业网络 (`tech.pastoral_networks`) | `upgrade` | 马匹繁育营地 -> 养马场 (horses) |
| 狩猎 (`tech.hunting`) | 动物追踪 (`tech.animal_tracking`) | `specialization` | 狩猎营地 -> 小型陷阱线 (fur, meat, raw_hide) |
| 工业化学 (`tech.industrial_chemistry`) | 电化学 (`tech.electrochemistry`) | `specialization` | 化学工场 -> 电化工厂 (industrial_chemicals) |
| 块炼铁 (`tech.iron_smelting`) | 高炉冶炼 (`tech.blast_furnace`) | `upgrade` | 块炼炉 -> 高炉厂 (wrought_iron) |
| 垄作块茎 (`tech.ridge_tuber_cultivation`) | 高地块茎农业 (`tech.highland_tuber_farming`) | `specialization` | 垄作马铃薯田 -> 冷凉高地块茎田 (potatoes) |
| 梯田农业 (`tech.terrace_farming`) | 高地块茎农业 (`tech.highland_tuber_farming`) | `specialization` | 梯田农场 -> 冷凉高地块茎田 (potatoes) |
| 纺织机械 (`tech.textile_machinery`) | 合成纤维工程 (`tech.synthetic_fiber_engineering`) | `specialization` | 改良家用织机 -> 合成纤维织造厂 (cloth); 蒸汽纺织厂 -> 合成纤维织造厂 (cloth) |
| 手工锯木 (`tech.timber_sawing`) | 蒸汽锯木 (`tech.steam_sawmilling`) | `upgrade` | 锯木场 -> 蒸汽锯木厂 (lumber) |
| 手工锯木 (`tech.timber_sawing`) | 水力机械 (`tech.water_power`) | `upgrade` | 锯木场 -> 水力锯木场 (lumber) |
| 旱稻繁育 (`tech.upland_rice_propagation`) | 湿地稻园 (`tech.wetland_rice_gardening`) | `specialization` | 旱稻田 -> 湿地稻园 (rice_grain) |
| 野生棉铃采集 (`tech.wild_cotton_collection`) | 棉花园圃 (`tech.cotton_gardening`) | `specialization` | 野生棉丛 -> 棉花园圃 (cotton_fiber) |
| 野生香料采集 (`tech.wild_spice_collection`) | 遮阴香料园 (`tech.spice_shade_gardening`) | `specialization` | 野生香料林 -> 林下遮阴香料园 (spices) |

## Violations

- None.
