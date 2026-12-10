# 科技目录审计报告

> 自动生成文件，请勿手工编辑。权威来源为 `TechnologyCatalog`；内容解锁来自已编译的 `EconomyCatalog` 反向绑定。

## 总览

| 项目 | 数量 |
| --- | ---: |
| 研究科技 (`tech.*`) | 467 |
| 自动应用 (`app.*`) | 96 |
| 时代 | 11 |
| 领域 | 4 |
| 里程碑 | 11 |
| 硬前置边 | 789 |
| 应用交汇边 | 267 |
| 替代说明边 | 591 |
| 分支关系边 | 367 |
| 里程碑候选边 | 141 |

## 时代目录

- [石器时代](#era-1)（55 项科技、5 项自动应用，科技成本 0-6800）
- [农耕时代](#era-2)（54 项科技、13 项自动应用，科技成本 4600-15000）
- [王国时代](#era-3)（59 项科技、11 项自动应用，科技成本 11000-36000）
- [帝国时代](#era-4)（53 项科技、10 项自动应用，科技成本 25000-82000）
- [探索时代](#era-5)（37 项科技、7 项自动应用，科技成本 60000-196000）
- [启蒙时代](#era-6)（38 项科技、1 项自动应用，科技成本 141000-461000）
- [蒸汽时代](#era-7)（52 项科技、21 项自动应用，科技成本 296000-968000）
- [电气时代](#era-8)（36 项科技、10 项自动应用，科技成本 674000-2210000）
- [原子时代](#era-9)（29 项科技、11 项自动应用，科技成本 1480000-4830000）
- [信息时代](#era-10)（31 项科技、3 项自动应用，科技成本 3420000-11180000）
- [智能时代](#era-11)（23 项科技、4 项自动应用，科技成本 7250000-23740000）

<a id="era-1"></a>
## 石器时代

共 55 项研究科技、5 项自动应用，科技研究成本范围 0-6800；时代里程碑：定居知识 (`tech.settled_knowledge`)。

### 思考 (`tech.early_knowledge_institution`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.early_knowledge_institution` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 3000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 知识 (\`route.institution.knowledge\`) |
| 全部路线 | 制度 · 知识 (\`route.institution.knowledge\`)；地理 · 沿海 (\`route.geography.coast\`) |
| 开局能力标签 | \`starter.food\`；\`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

无

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已完成科技「狩猎」（tech.hunting）
  - 已完成科技「采集」（tech.gathering）
  - 已完成科技「早期贸易」（tech.early\_trade）
  - 已完成科技「枯枝采集」（tech.deadwood\_collection）
  - 已完成科技「河滩淘金」（tech.gold\_panning）
  - 已完成科技「地表银矿拣采」（tech.surface\_silver\_collection）
  - 已完成科技「生皮刮制」（tech.hide\_scraping）

#### 效果摘要

解锁物资：科技值；解锁建筑：早期知识机构

#### 机会成本

统一知识机构占用早期建材与劳动力，但为后续区域知识分支提供入口。

#### 内容解锁

- **物资：** 科技值 (`technology_points`)
- **建筑 / 生产方式：** 早期知识机构 (`early_knowledge_institution`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 书记学校 (`scribal_school`)

#### 结构化内容效果

- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **早期知识机构**（`building`）：`building.early_knowledge_institution` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「思考」。
- 狩猎 (`tech.hunting`)：该科技需要先掌握 「思考」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「思考」。
- 早期贸易 (`tech.early_trade`)：该科技需要先掌握 「思考」。
- 枯枝采集 (`tech.deadwood_collection`)：该科技需要先掌握 「思考」。
- 黏土辨识 (`tech.clay_identification`)：该科技需要先掌握 「思考」。
- 香料植物辨识 (`tech.spice_identification`)：该科技需要先掌握 「思考」。
- 砂金辨识 (`tech.gold_placer_identification`)：该科技需要先掌握 「思考」。
- 地表银脉辨识 (`tech.silver_vein_identification`)：该科技需要先掌握 「思考」。
- 淡水岸捕 (`tech.freshwater_fishing`)：该科技需要先掌握 「思考」。
- 潮间带采集 (`tech.coastal_fishing`)：该科技需要先掌握 「思考」。
- 芦苇收割 (`tech.reed_harvesting`)：该科技需要先掌握 「思考」。
- 口述记忆实践 (`tech.oral_memory_practice`)：该科技需要先掌握 「思考」。
- 物候观察实践 (`tech.phenology_observation`)：该科技需要先掌握 「思考」。
- 潮汐与航向记忆 (`tech.tide_observation`)：该科技需要先掌握 「思考」。
- 燧石辨识 (`tech.flint_identification`)：该科技需要先掌握 「思考」。
- 定居知识 (`tech.settled_knowledge`)：该科技需要先掌握 「思考」。
- 纤维捻制 (`tech.fiber_twisting`)：该科技需要先掌握「思考」。
- 洪水历法实践 (`tech.flood_calendar_practice`)：该科技需要先掌握 「思考」。
- 牧群路线记忆 (`tech.pastoral_route_memory`)：该科技需要先掌握 「思考」。
- 自然铜辨识 (`tech.natural_copper_identification`)：该科技需要先掌握 「思考」。
- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握「思考」。
- 农耕社会 (`tech.agrarian_society`)：该科技需要先掌握 「思考」。
- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「思考」。
- 铁矿辨识 (`tech.iron_ore_identification`)：该科技需要先掌握 「思考」。
- 露头煤辨识 (`tech.coal_outcrop_identification`)：该科技需要先掌握 「思考」。
- 王国体系 (`tech.kingdom_administration`)：该科技需要先掌握 「思考」。
- 绿洲作坊行会 (`tech.oasis_craft_guilds`)：该科技需要先掌握「思考」。
- 帝国网络 (`tech.imperial_integration`)：该科技需要先掌握 「思考」。
- 橡胶树辨识 (`tech.rubber_identification`)：该科技需要先掌握 「思考」。
- 洲际网络 (`tech.global_exchange`)：该科技需要先掌握 「思考」。
- 启蒙制度 (`tech.enlightenment_institutions`)：该科技需要先掌握 「思考」。
- 工业化 (`tech.industrialization`)：该科技需要先掌握 「思考」。
- 电气社会 (`tech.electrical_society`)：该科技需要先掌握 「思考」。
- 原子现代化 (`tech.atomic_modernity`)：该科技需要先掌握 「思考」。
- 信息社会 (`tech.information_society`)：该科技需要先掌握 「思考」。

#### 主题路线后继

- 口述记忆实践 (`tech.oral_memory_practice`)：该科技是后续节点「口述记忆实践」的直接前置。
- 启蒙制度 (`tech.enlightenment_institutions`)：该科技是后续节点「启蒙制度」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自然观察 (`tech.natural_observation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.natural_observation` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 制度 · 观察 (\`route.institution.observation\`) |
| 全部路线 | 制度 · 观察 (\`route.institution.observation\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

农业领域研究效率 +8%；商品「采集植物食物」产量 +15%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- gathered\_plants：`country.output.good.gathered_plants_factor`：+15%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整gathered\_plants\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握 「自然观察」。
- 玉米辨识 (`tech.maize_identification`)：该科技需要先掌握 「自然观察」。
- 小麦辨识 (`tech.wheat_identification`)：该科技需要先掌握 「自然观察」。
- 稻类辨识 (`tech.rice_identification`)：该科技需要先掌握 「自然观察」。
- 块茎辨识 (`tech.potato_identification`)：该科技需要先掌握 「自然观察」。
- 棉花辨识 (`tech.cotton_identification`)：该科技需要先掌握 「自然观察」。
- 亚麻辨识 (`tech.flax_identification`)：该科技需要先掌握 「自然观察」。
- 野生药草辨识 (`tech.medicinal_herb_identification`)：该科技需要先掌握 「自然观察」。
- 口述传统 (`tech.oral_tradition`)：该科技需要先掌握 「自然观察」。
- 绿洲凿井 (`tech.oasis_well_digging`)：该科技需要先掌握「自然观察」。
- 天文历法 (`tech.celestial_calendars`)：该科技需要先掌握 「自然观察」。
- 铁矿辨识 (`tech.iron_ore_identification`)：该科技需要先掌握 「自然观察」。
- 稀树农牧 (`tech.savanna_mixed_farming`)：该科技需要先掌握「自然观察」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 狩猎 (`tech.hunting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hunting` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 全部路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 开局能力标签 | \`starter.food\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「野生动物」（resource.wild\_game）

#### 效果摘要

解锁物资：毛皮、肉类、生皮；解锁建筑：狩猎营地；可利用资源：野生动物

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 毛皮 (`fur`)；肉类 (`meat`)；生皮 (`raw_hide`)
- **建筑 / 生产方式：** 狩猎营地 (`stone_age_hunting_camp`)
- **自然资源：** 野生动物 (`wild_game`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 宫廷裁缝坊 (`court_tailor`)

#### 结构化内容效果

- **毛皮**（`good`）：`good.fur` → `production_access` `unlock` `1.0`；`existing_binding`
- **肉类**（`good`）：`good.meat` → `production_access` `unlock` `1.0`；`existing_binding`
- **生皮**（`good`）：`good.raw_hide` → `production_access` `unlock` `1.0`；`existing_binding`
- **狩猎营地**（`building`）：`building.stone_age_hunting_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **野生动物**（`resource`）：`resource.wild_game` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 动物追踪 (`tech.animal_tracking`)：该科技需要先掌握 「狩猎」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「狩猎」。
- 生皮刮制 (`tech.hide_scraping`)：该科技需要先掌握 「狩猎」。
- 战团组织 (`tech.military.war_bands`)：该科技需要先掌握 「狩猎」。

#### 主题路线后继

- 动物追踪 (`tech.animal_tracking`)：该科技是后续节点「动物追踪」的直接前置。
- 生皮刮制 (`tech.hide_scraping`)：该科技是后续节点「生皮刮制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 采集 (`tech.gathering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.gathering` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 生态 · 野生植物 (\`route.ecology.plants\`) |
| 全部路线 | 生态 · 野生植物 (\`route.ecology.plants\`) |
| 开局能力标签 | \`starter.food\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「肥沃土壤」（resource.fertile\_soil）

#### 效果摘要

解锁物资：采集植物食物；解锁建筑：采集营地；可利用资源：肥沃土壤

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 采集植物食物 (`gathered_plants`)
- **建筑 / 生产方式：** 采集营地 (`gathering_ground`)
- **自然资源：** 肥沃土壤 (`fertile_soil`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 日晒土坯场 (`adobe_yard`)；棉花园圃 (`cotton_garden`)；植物纤维农圃 (`household_flax_plot`)；野生香料林 (`wild_spice_grove`)

#### 结构化内容效果

- **采集植物食物**（`good`）：`good.gathered_plants` → `production_access` `unlock` `1.0`；`existing_binding`
- **采集营地**（`building`）：`building.gathering_ground` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **肥沃土壤**（`resource`）：`resource.fertile_soil` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 季节性采集 (`tech.seasonal_foraging`)：该科技需要先掌握 「采集」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「采集」。
- 野生玉米采集 (`tech.wild_maize_collection`)：该科技需要先掌握 「采集」。
- 野生谷穗采集 (`tech.wild_wheat_collection`)：该科技需要先掌握 「采集」。
- 野生块茎挖掘 (`tech.wild_tuber_collection`)：该科技需要先掌握 「采集」。
- 野生棉铃采集 (`tech.wild_cotton_collection`)：该科技需要先掌握 「采集」。
- 野生韧皮采集 (`tech.wild_flax_collection`)：该科技需要先掌握 「采集」。
- 野生药草采集 (`tech.wild_medicinal_herb_collection`)：该科技需要先掌握 「采集」。
- 卤水采集 (`tech.brine_collection`)：该科技需要先掌握 「采集」。
- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「采集」。
- 纤维捻制 (`tech.fiber_twisting`)：该科技需要先掌握「采集」。
- 块茎繁育 (`tech.potato_propagation`)：该科技需要先掌握 「采集」。
- 文字 (`tech.writing`)：该科技需要先掌握 「采集」。

#### 主题路线后继

- 季节性采集 (`tech.seasonal_foraging`)：该科技是后续节点「季节性采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 早期贸易 (`tech.early_trade`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.early_trade` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选、时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 社群 (\`route.institution.community\`) |
| 全部路线 | 制度 · 社群 (\`route.institution.community\`) |
| 开局能力标签 | \`starter.trade\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「金矿」（resource.gold\_ore）
  - 已发现信号「银矿」（resource.silver\_ore）
  - 已发现信号「盐」（resource.salt）
  - 已发现信号「河谷」（landform.river\_valley）
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「活跃产业规模 2」（development.buildings.active\_2\_90d）

#### 效果摘要

解锁建筑：商栈

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 商栈 (`early_merchant_post`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **商栈**（`building`）：`building.early_merchant_post` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 商品货币与集市 (`tech.commodity_money`)：该科技需要先掌握 「早期贸易」。
- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握「早期贸易」。
- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「早期贸易」。
- 绿洲作坊行会 (`tech.oasis_craft_guilds`)：该科技需要先掌握「早期贸易」。

#### 主题路线后继

- 商品货币与集市 (`tech.commodity_money`)：该科技是后续节点「商品货币与集市」的直接前置。
- 市场制度 (`tech.market_institutions`)：该科技是后续节点「市场制度」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 枯枝采集 (`tech.deadwood_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.deadwood_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 开局能力标签 | \`starter.construction\` |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「木材」（resource.timber）

#### 效果摘要

解锁物资：原木；解锁建筑：枯枝采集营地；可利用资源：木材

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 原木 (`logs`)
- **建筑 / 生产方式：** 枯枝采集营地 (`deadwood_gathering_camp`)
- **自然资源：** 木材 (`timber`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 地表铁矿采集场 (`iron_ore_collector`)；小型陷阱线 (`small_game_trapline`)；野生香料林 (`wild_spice_grove`)

#### 结构化内容效果

- **原木**（`good`）：`good.logs` → `production_access` `unlock` `1.0`；`existing_binding`
- **枯枝采集营地**（`building`）：`building.deadwood_gathering_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **木材**（`resource`）：`resource.timber` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「枯枝采集」。
- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「枯枝采集」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 季节性采集 (`tech.seasonal_foraging`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.seasonal_foraging` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 生态 · 野生植物 (\`route.ecology.plants\`) |
| 全部路线 | 生态 · 野生植物 (\`route.ecology.plants\`)；制度 · 观察 (\`route.institution.observation\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「采集植物食物」产量 +12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- gathered\_plants：`country.output.good.gathered_plants_factor`：+12%
  - 效果机制：该科技调整gathered\_plants\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 食物储藏 (`tech.food_storage`)：该科技需要先掌握 「季节性采集」。
- 高原田产 (`tech.highland_plot_yield`)：该科技需要先掌握「季节性采集」。

#### 主题路线后继

- 食物储藏 (`tech.food_storage`)：该科技是后续节点「食物储藏」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 黏土辨识 (`tech.clay_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.clay_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 全部路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「黏土」（resource.clay）
  - 已发现信号「陶土与砖瓦贸易接触」（contact.clay）

#### 效果摘要

可利用资源：黏土

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 黏土 (`clay`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **黏土**（`resource`）：`resource.clay` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 土建筑 (`tech.earth_building`)：该科技需要先掌握 「黏土辨识」。
- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「黏土辨识」。
- 黏土调制 (`tech.clay_preparation`)：该科技需要先掌握 「黏土辨识」。

#### 主题路线后继

- 土建筑 (`tech.earth_building`)：该科技是后续节点「土建筑」的直接前置。
- 手制陶器 (`tech.hand_pottery`)：该科技是后续节点「手制陶器」的直接前置。
- 黏土调制 (`tech.clay_preparation`)：该科技是后续节点「黏土调制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 食物储藏 (`tech.food_storage`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.food_storage` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 季节性采集 (`tech.seasonal_foraging`)：该科技需要先掌握 「季节性采集」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）
  - 已发现信号「野生动物」（resource.wild\_game）
  - 已发现信号「淡水鱼群」（resource.freshwater\_fish）

#### 效果摘要

商品「熟制主食」产量 +5.9%；「主食加工」系列建筑产出 +8.4%；人口自然死亡率 -2.9%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- prepared\_staples：`country.output.good.prepared_staples_factor`：+5.9%
- staple\_preparation：`country.output.family.staple_preparation_factor`：+8.4%
- death：`country.population.death_factor`：+2.9%
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整staple\_preparation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 炉火保存 (`tech.hearth_preservation`)：该科技需要先掌握 「食物储藏」。
- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握 「食物储藏」。
- 远洋补给 (`tech.oceanic_provisioning`)：该科技需要先掌握「食物储藏」。
- 罐藏 (`tech.canning`)：该科技需要先掌握「食物储藏」。
- 苔原采收 (`tech.tundra_harvest_economy`)：该科技需要先掌握「食物储藏」。

#### 主题路线后继

- 炉火保存 (`tech.hearth_preservation`)：该科技是后续节点「炉火保存」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 动物追踪 (`tech.animal_tracking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.animal_tracking` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 全部路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 狩猎 (`tech.hunting`)：该科技需要先掌握 「狩猎」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：小型陷阱线；可利用资源：野生动物；「狩猎」系列建筑产出 +14%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 毛皮 (`fur`)；肉类 (`meat`)；生皮 (`raw_hide`)
- **建筑 / 生产方式：** 小型陷阱线 (`small_game_trapline`)
- **自然资源：** 野生动物 (`wild_game`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **毛皮**（`good`）：`good.fur` → `production_access` `unlock` `1.0`；`existing_binding`
- **肉类**（`good`）：`good.meat` → `production_access` `unlock` `1.0`；`existing_binding`
- **生皮**（`good`）：`good.raw_hide` → `production_access` `unlock` `1.0`；`existing_binding`
- **小型陷阱线**（`building`）：`building.small_game_trapline` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **野生动物**（`resource`）：`resource.wild_game` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- hunting：`country.output.family.hunting_factor`：+14%
  - 效果机制：该科技调整hunting\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 伏击战术 (`tech.military.ambush_tactics`)：该科技需要先掌握 「动物追踪」。
- 畜牧驯养 (`tech.animal_husbandry`)：该科技需要先掌握 「动物追踪」。

#### 主题路线后继

- 畜牧驯养 (`tech.animal_husbandry`)：该科技是后续节点「畜牧驯养」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 土建筑 (`tech.earth_building`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.earth_building` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 全部路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 开局能力标签 | \`starter.construction\` |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 黏土辨识 (`tech.clay_identification`)：该科技需要先掌握 「黏土辨识」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：土木建材、黏土；解锁建筑：日晒土坯场、黏土挖掘坑；可利用资源：黏土

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 土木建材 (`adobe_brick`)；黏土 (`clay`)
- **建筑 / 生产方式：** 日晒土坯场 (`adobe_yard`)；黏土挖掘坑 (`primitive_clay_pit`)
- **自然资源：** 黏土 (`clay`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 升焰陶窑 (`pottery_kiln`)

#### 结构化内容效果

- **土木建材**（`good`）：`good.adobe_brick` → `production_access` `unlock` `1.0`；`existing_binding`
- **黏土**（`good`）：`good.clay` → `production_access` `unlock` `1.0`；`existing_binding`
- **日晒土坯场**（`building`）：`building.adobe_yard` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **黏土挖掘坑**（`building`）：`building.primitive_clay_pit` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **黏土**（`resource`）：`resource.clay` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 水田畦埂 (`tech.paddy_bunding`)：该科技需要先掌握 「土建筑」。
- 日晒土坯 (`tech.adobe_making`)：该科技需要先掌握 「土建筑」。
- 夯土城垣 (`tech.military.earthen_ramparts`)：该科技需要先掌握 「土建筑」。

#### 主题路线后继

- 日晒土坯 (`tech.adobe_making`)：该科技是后续节点「日晒土坯」的直接前置。
- 夯土城垣 (`tech.military.earthen_ramparts`)：该科技是后续节点「夯土城垣」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 香料植物辨识 (`tech.spice_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.spice_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「香料作物」（bio.spice）
  - 已发现信号「香料样本接触」（contact.spice）

#### 效果摘要

农业领域研究效率 +6%；国内贸易容量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+6%
- capacity：`country.trade.capacity_factor`：+6%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 野生香料采集 (`tech.wild_spice_collection`)：该科技需要先掌握 「香料植物辨识」。

#### 主题路线后继

- 野生香料采集 (`tech.wild_spice_collection`)：该科技是后续节点「野生香料采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生香料采集 (`tech.wild_spice_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_spice_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 香料植物辨识 (`tech.spice_identification`)：该科技需要先掌握 「香料植物辨识」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：香料；解锁建筑：野生香料林；热带雨林·农业产出 +5.9%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 香料 (`spices`)
- **建筑 / 生产方式：** 野生香料林 (`wild_spice_grove`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 香料种植园 (`spice_plants_collector`)

#### 结构化内容效果

- **香料**（`good`）：`good.spices` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生香料林**（`building`）：`building.wild_spice_grove` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+5.9%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 遮阴香料园 (`tech.spice_shade_gardening`)：该科技需要先掌握 「野生香料采集」。

#### 主题路线后继

- 遮阴香料园 (`tech.spice_shade_gardening`)：该科技是后续节点「遮阴香料园」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 砂金辨识 (`tech.gold_placer_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.gold_placer_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 黄金 (\`route.resource.gold\`) |
| 全部路线 | 资源 · 黄金 (\`route.resource.gold\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「金矿」（resource.gold\_ore）

#### 效果摘要

「采金」系列建筑产出 +12%；工程领域研究效率 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- gold\_extraction：`country.output.family.gold_extraction_factor`：+12%
- engineering\_efficiency：`country.research.engineering_efficiency`：+6%
  - 效果机制：该科技调整gold\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 河滩淘金 (`tech.gold_panning`)：该科技需要先掌握 「砂金辨识」。

#### 主题路线后继

- 河滩淘金 (`tech.gold_panning`)：该科技是后续节点「河滩淘金」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 河滩淘金 (`tech.gold_panning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.gold_panning` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 黄金 (\`route.resource.gold\`) |
| 全部路线 | 资源 · 黄金 (\`route.resource.gold\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | \`starter.precious\_metal\` |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 砂金辨识 (`tech.gold_placer_identification`)：该科技需要先掌握 「砂金辨识」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：黄金；解锁建筑：河滩淘金场；可利用资源：金矿

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 黄金 (`gold`)
- **建筑 / 生产方式：** 河滩淘金场 (`placer_gold_working`)
- **自然资源：** 金矿 (`gold_ore`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 金矿 (`gold_mine`)；金银器工坊 (`goldsmith_workshop`)；珠宝厂 (`jewelry_plant`)

#### 结构化内容效果

- **黄金**（`good`）：`good.gold` → `production_access` `unlock` `1.0`；`existing_binding`
- **河滩淘金场**（`building`）：`building.placer_gold_working` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **金矿**（`resource`）：`resource.gold_ore` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地表银脉辨识 (`tech.silver_vein_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.silver_vein_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | backbone |
| 节点角色 | identification |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 白银 (\`route.resource.silver\`) |
| 全部路线 | 资源 · 白银 (\`route.resource.silver\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「银矿」（resource.silver\_ore）

#### 效果摘要

「采银」系列建筑产出 +12%；工程领域研究效率 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- silver\_extraction：`country.output.family.silver_extraction_factor`：+12%
- engineering\_efficiency：`country.research.engineering_efficiency`：+6%
  - 效果机制：该科技调整silver\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 地表银矿拣采 (`tech.surface_silver_collection`)：该科技需要先掌握 「地表银脉辨识」。

#### 主题路线后继

- 地表银矿拣采 (`tech.surface_silver_collection`)：该科技是后续节点「地表银矿拣采」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地表银矿拣采 (`tech.surface_silver_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.surface_silver_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选 |
| 网络角色 | branch |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 白银 (\`route.resource.silver\`) |
| 全部路线 | 资源 · 白银 (\`route.resource.silver\`) |
| 开局能力标签 | \`starter.precious\_metal\` |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 地表银脉辨识 (`tech.silver_vein_identification`)：该科技需要先掌握 「地表银脉辨识」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：白银；解锁建筑：露天银矿；可利用资源：银矿

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 白银 (`silver`)
- **建筑 / 生产方式：** 露天银矿 (`surface_silver_working`)
- **自然资源：** 银矿 (`silver_ore`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 银矿 (`silver_mine`)

#### 结构化内容效果

- **白银**（`good`）：`good.silver` → `production_access` `unlock` `1.0`；`existing_binding`
- **露天银矿**（`building`）：`building.surface_silver_working` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **银矿**（`resource`）：`resource.silver_ore` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 火种控制 (`tech.fire_control`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.fire_control` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 能源 · 火 (\`route.energy.fire\`) |
| 全部路线 | 能源 · 火 (\`route.energy.fire\`) |
| 开局能力标签 | \`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 枯枝采集 (`tech.deadwood_collection`)：该科技需要先掌握 「枯枝采集」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。
- 狩猎 (`tech.hunting`)：该科技需要先掌握 「狩猎」。

#### 发现启发（仅用于揭示）

- 已发现信号「木材」（resource.timber）

#### 效果摘要

解锁物资：熟制主食；解锁建筑：公共火塘；人口自然死亡率 -2.9%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 熟制主食 (`prepared_staples`)
- **建筑 / 生产方式：** 公共火塘 (`communal_hearth`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 升焰陶窑 (`pottery_kiln`)；主食厨房 (`staple_kitchen`)

#### 结构化内容效果

- **熟制主食**（`good`）：`good.prepared_staples` → `production_access` `unlock` `1.0`；`existing_binding`
- **公共火塘**（`building`）：`building.communal_hearth` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+2.9%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 炉火保存 (`tech.hearth_preservation`)：该科技需要先掌握 「火种控制」。
- 控制性用火 (`tech.controlled_burning`)：该科技需要先掌握 「火种控制」。
- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「火种控制」。
- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「火种控制」。
- 铜退火 (`tech.copper_annealing`)：该科技需要先掌握 「火种控制」。
- 窑烧控制 (`tech.kiln_firing`)：该科技需要先掌握 「火种控制」。
- 谷物烘焙 (`tech.grain_baking`)：该科技需要先掌握 「火种控制」。
- 太阳蒸发制盐 (`tech.solar_evaporation`)：该科技需要先掌握 「火种控制」。
- 露头煤辨识 (`tech.coal_outcrop_identification`)：该科技需要先掌握 「火种控制」。
- 乳胶烟熏凝固 (`tech.latex_smoke_coagulation`)：该科技需要先掌握 「火种控制」。

#### 主题路线后继

- 太阳蒸发制盐 (`tech.solar_evaporation`)：该科技是后续节点「太阳蒸发制盐」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 炉火保存 (`tech.hearth_preservation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hearth_preservation` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 食物储藏 (`tech.food_storage`)：该科技需要先掌握 「食物储藏」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「肉类」产量 +10%；人口自然死亡率 -3%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- game\_meat：`country.output.good.meat_factor`：+10%
- death：`country.population.death_factor`：+3%
  - 效果机制：该科技提升商品 game\_meat 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 发酵保存 (`tech.fermentation`)：该科技需要先掌握 「炉火保存」。

#### 主题路线后继

- 发酵保存 (`tech.fermentation`)：该科技是后续节点「发酵保存」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 控制性用火 (`tech.controlled_burning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.controlled_burning` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`)；气候 · 火 (\`route.climate.fire\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）

#### 效果摘要

木材管护再生 -8%；建筑「枯枝采集营地」产出 +15%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- managed\_generation：`country.resource.timber.managed_generation_factor`：+8%
- deadwood\_gathering\_camp：`country.output.building.deadwood_gathering_camp_factor`：+15%
  - 效果机制：该科技调整managed\_generation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_managed_resource_generation`
  - 效果机制：该科技调整deadwood\_gathering\_camp\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 刀耕火种玉米 (`tech.swidden_maize_cultivation`)：该科技需要先掌握 「控制性用火」。
- 林间休耕玉米 (`tech.forest_fallow_maize`)：该科技需要先掌握 「控制性用火」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 种子与繁育观察 (`tech.crop_domestication`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.crop_domestication` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「玉米」（bio.maize）
  - 已发现信号「小麦」（bio.wheat）
  - 已发现信号「稻」（bio.rice）
  - 已发现信号「马铃薯」（bio.potato）

#### 效果摘要

农业部门产出 +8%；全社会生产投入 -3.1%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+8%
- input：`country.production.input_factor`：+3.1%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 畜牧驯养 (`tech.animal_husbandry`)：该科技需要先掌握 「种子与繁育观察」。
- 留种选育 (`tech.seed_selection`)：该科技需要先掌握 「种子与繁育观察」。
- 棉花园圃 (`tech.cotton_gardening`)：该科技需要先掌握 「种子与繁育观察」。
- 遮阴香料园 (`tech.spice_shade_gardening`)：该科技需要先掌握 「种子与繁育观察」。
- 坡地梯田农业 (`tech.slope_terrace_agriculture`)：该科技需要先掌握「种子与繁育观察」。
- 稀树农牧 (`tech.savanna_mixed_farming`)：该科技需要先掌握「种子与繁育观察」。

#### 主题路线后继

- 留种选育 (`tech.seed_selection`)：该科技是后续节点「留种选育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 玉米辨识 (`tech.maize_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.maize_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「玉米」（bio.maize）
  - 已发现信号「玉米样本接触」（contact.maize）

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- corn\_grain：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整corn\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 野生玉米采集 (`tech.wild_maize_collection`)：该科技需要先掌握 「玉米辨识」。

#### 主题路线后继

- 野生玉米采集 (`tech.wild_maize_collection`)：该科技是后续节点「野生玉米采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生玉米采集 (`tech.wild_maize_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_maize_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 玉米辨识 (`tech.maize_identification`)：该科技需要先掌握 「玉米辨识」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 榨油坊 (`edible_oil_plant`)；谷物庄园 (`landed_estate`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 谷物：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 玉米留种 (`tech.maize_seed_saving`)：该科技需要先掌握 「野生玉米采集」。
- 玉米选育 (`tech.maize_selection`)：该科技需要先掌握 「野生玉米采集」。

#### 主题路线后继

- 玉米留种 (`tech.maize_seed_saving`)：该科技是后续节点「玉米留种」的直接前置。
- 玉米选育 (`tech.maize_selection`)：该科技是后续节点「玉米选育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 小麦辨识 (`tech.wheat_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wheat_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「小麦」（bio.wheat）
  - 已发现信号「小麦样本接触」（contact.wheat）

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- wheat\_grain：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整wheat\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 野生谷穗采集 (`tech.wild_wheat_collection`)：该科技需要先掌握 「小麦辨识」。

#### 主题路线后继

- 野生谷穗采集 (`tech.wild_wheat_collection`)：该科技是后续节点「野生谷穗采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生谷穗采集 (`tech.wild_wheat_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_wheat_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 小麦辨识 (`tech.wheat_identification`)：该科技需要先掌握 「小麦辨识」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：谷物；解锁建筑：野生谷物采集地

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 谷物 (`grain`)
- **建筑 / 生产方式：** 野生谷物采集地 (`wild_wheat_stand`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生谷物采集地**（`building`）：`building.wild_wheat_stand` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 小麦留种 (`tech.wheat_seed_saving`)：该科技需要先掌握 「野生谷穗采集」。
- 旱作农业 (`tech.dryland_farming`)：该科技需要先掌握 「野生谷穗采集」。

#### 主题路线后继

- 小麦留种 (`tech.wheat_seed_saving`)：该科技是后续节点「小麦留种」的直接前置。
- 旱作农业 (`tech.dryland_farming`)：该科技是后续节点「旱作农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 稻类辨识 (`tech.rice_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rice_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「稻」（bio.rice）
  - 已发现信号「稻种样本接触」（contact.rice）

#### 效果摘要

商品「稻米」产量 +6.8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- rice\_grain：`country.output.good.rice_grain_factor`：+6.8%
  - 效果机制：该科技调整rice\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 野生稻采集 (`tech.wild_rice_collection`)：该科技需要先掌握 「稻类辨识」。

#### 主题路线后继

- 野生稻采集 (`tech.wild_rice_collection`)：该科技是后续节点「野生稻采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 块茎辨识 (`tech.potato_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.potato_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「马铃薯」（bio.potato）
  - 已发现信号「块茎样本接触」（contact.potato）

#### 效果摘要

商品「马铃薯」产量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- potatoes：`country.output.good.potatoes_factor`：+12%
  - 效果机制：该科技调整potatoes\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 野生块茎挖掘 (`tech.wild_tuber_collection`)：该科技需要先掌握 「块茎辨识」。

#### 主题路线后继

- 野生块茎挖掘 (`tech.wild_tuber_collection`)：该科技是后续节点「野生块茎挖掘」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生块茎挖掘 (`tech.wild_tuber_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_tuber_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 开局能力标签 | \`starter.food\` |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 块茎辨识 (`tech.potato_identification`)：该科技需要先掌握 「块茎辨识」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：马铃薯；解锁建筑：野生块茎采集地

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 马铃薯 (`potatoes`)
- **建筑 / 生产方式：** 野生块茎采集地 (`wild_tuber_patch`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **马铃薯**（`good`）：`good.potatoes` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生块茎采集地**（`building`）：`building.wild_tuber_patch` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 块茎保存 (`tech.tuber_storage`)：该科技需要先掌握 「野生块茎挖掘」。

#### 主题路线后继

- 块茎保存 (`tech.tuber_storage`)：该科技是后续节点「块茎保存」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 块茎保存 (`tech.tuber_storage`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tuber_storage` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`)；制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 野生块茎挖掘 (`tech.wild_tuber_collection`)：该科技需要先掌握 「野生块茎挖掘」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「马铃薯」产量 +12%；商品「熟制主食」产量 +5.9%；「主食加工」系列建筑产出 +8.4%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- potatoes：`country.output.good.potatoes_factor`：+12%
- prepared\_staples：`country.output.good.prepared_staples_factor`：+5.9%
- staple\_preparation：`country.output.family.staple_preparation_factor`：+8.4%
  - 效果机制：该科技调整potatoes\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整staple\_preparation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 块茎繁育 (`tech.potato_propagation`)：该科技需要先掌握 「块茎保存」。
- 梯田农业 (`tech.terrace_farming`)：该科技需要先掌握 「块茎保存」。

#### 主题路线后继

- 块茎繁育 (`tech.potato_propagation`)：该科技是后续节点「块茎繁育」的直接前置。
- 梯田农业 (`tech.terrace_farming`)：该科技是后续节点「梯田农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 棉花辨识 (`tech.cotton_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cotton_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「棉花样本接触」（contact.cotton）

#### 效果摘要

农业领域研究效率 +8%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- agriculture：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 野生棉铃采集 (`tech.wild_cotton_collection`)：该科技需要先掌握 「棉花辨识」。

#### 主题路线后继

- 野生棉铃采集 (`tech.wild_cotton_collection`)：该科技是后续节点「野生棉铃采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生棉铃采集 (`tech.wild_cotton_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_cotton_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 棉花辨识 (`tech.cotton_identification`)：该科技需要先掌握 「棉花辨识」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：棉花；解锁建筑：野生棉丛；热带雨林·农业产出 +5.9%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 棉花 (`cotton_fiber`)
- **建筑 / 生产方式：** 野生棉丛 (`wild_cotton_stand`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **棉花**（`good`）：`good.cotton_fiber` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生棉丛**（`building`）：`building.wild_cotton_stand` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+5.9%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 棉花去籽 (`tech.cotton_ginning`)：该科技需要先掌握 「野生棉铃采集」。
- 棉花园圃 (`tech.cotton_gardening`)：该科技需要先掌握 「野生棉铃采集」。

#### 主题路线后继

- 棉花园圃 (`tech.cotton_gardening`)：该科技是后续节点「棉花园圃」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 亚麻辨识 (`tech.flax_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.flax_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「亚麻样本接触」（contact.flax）

#### 效果摘要

农业领域研究效率 +8%；平原·农业产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- agriculture：`country.output.terrain.plain.agriculture_factor`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 野生韧皮采集 (`tech.wild_flax_collection`)：该科技需要先掌握 「亚麻辨识」。
- 沤麻 (`tech.flax_retting`)：该科技需要先掌握 「亚麻辨识」。

#### 主题路线后继

- 野生韧皮采集 (`tech.wild_flax_collection`)：该科技是后续节点「野生韧皮采集」的直接前置。
- 沤麻 (`tech.flax_retting`)：该科技是后续节点「沤麻」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生韧皮采集 (`tech.wild_flax_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_flax_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | \`starter.clothing\` |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 亚麻辨识 (`tech.flax_identification`)：该科技需要先掌握 「亚麻辨识」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：植物纤维；解锁建筑：野生纤维采集营地

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 植物纤维 (`flax_fiber`)
- **建筑 / 生产方式：** 野生纤维采集营地 (`bast_fiber_camp`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 韧皮裹衣棚 (`bast_wrap_shelter`)；家庭纺织坊 (`cottage_weaving`)

#### 结构化内容效果

- **植物纤维**（`good`）：`good.flax_fiber` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生纤维采集营地**（`building`）：`building.bast_fiber_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

- 纤维捻制 (`tech.fiber_twisting`)：该科技是后续节点「纤维捻制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 淡水岸捕 (`tech.freshwater_fishing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.freshwater_fishing` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 河流 (\`route.geography.river\`) |
| 全部路线 | 地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | \`starter.food\` |
| 效果配置 | fishing |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「淡水鱼群」（resource.freshwater\_fish）

#### 效果摘要

解锁物资：鱼类；解锁建筑：淡水捕鱼营地；可利用资源：淡水鱼群；建筑「淡水捕鱼营地」产出 +20.5%；淡水鱼群耗用 -4%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 鱼类 (`fish`)
- **建筑 / 生产方式：** 淡水捕鱼营地 (`freshwater_fishing_camp`)
- **自然资源：** 淡水鱼群 (`freshwater_fish`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **鱼类**（`good`）：`good.fish` → `production_access` `unlock` `1.0`；`existing_binding`
- **淡水捕鱼营地**（`building`）：`building.freshwater_fishing_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **淡水鱼群**（`resource`）：`resource.freshwater_fish` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- freshwater\_fishing\_camp：`country.output.building.freshwater_fishing_camp_factor`：+20.5%
- use：`country.resource.freshwater_fish.use_factor`：+4%
  - 效果机制：该科技调整freshwater\_fishing\_camp\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:859-864`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`economy_runtime_production_queries.cpp:189-192`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 潮间带采集 (`tech.coastal_fishing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coastal_fishing` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 开局能力标签 | \`starter.food\` |
| 效果配置 | fishing |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「海洋鱼类」（resource.marine\_fish）

#### 效果摘要

解锁建筑：潮间带采集地；可利用资源：海洋鱼类；建筑「潮间带采集地」产出 +20.5%；海洋鱼类耗用 -4%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 鱼类 (`fish`)
- **建筑 / 生产方式：** 潮间带采集地 (`marine_fish_collector`)
- **自然资源：** 海洋鱼类 (`marine_fish`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 远洋渔场 (`method_marine_fish_collector_r4`)

#### 结构化内容效果

- **鱼类**（`good`）：`good.fish` → `production_access` `unlock` `1.0`；`existing_binding`
- **潮间带采集地**（`building`）：`building.marine_fish_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **海洋鱼类**（`resource`）：`resource.marine_fish` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- marine\_fish\_collector：`country.output.building.marine_fish_collector_factor`：+20.5%
- use：`country.resource.marine_fish.use_factor`：+4%
  - 效果机制：该科技调整marine\_fish\_collector\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 远洋渔业 (`tech.merged_distant_water_fishery`)：该科技需要先掌握 「潮间带采集」。

#### 主题路线后继

- 远洋渔业 (`tech.merged_distant_water_fishery`)：该科技是后续节点「远洋渔业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生药草辨识 (`tech.medicinal_herb_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.medicinal_herb_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 药草 (\`route.crop.medicinal\_herb\`) |
| 全部路线 | 作物 · 药草 (\`route.crop.medicinal\_herb\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「野生药草」（bio.medicinal\_herb）
  - 已发现信号「药草样本接触」（contact.medicinal\_herb）

#### 效果摘要

人口自然死亡率 -8%

#### 机会成本

需要持续观察药性、毒性与生境，延后其他自然辨识路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+8%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 野生药草采集 (`tech.wild_medicinal_herb_collection`)：该科技需要先掌握 「野生药草辨识」。

#### 主题路线后继

- 野生药草采集 (`tech.wild_medicinal_herb_collection`)：该科技是后续节点「野生药草采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生药草采集 (`tech.wild_medicinal_herb_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_medicinal_herb_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 药草 (\`route.crop.medicinal\_herb\`) |
| 全部路线 | 作物 · 药草 (\`route.crop.medicinal\_herb\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 野生药草辨识 (`tech.medicinal_herb_identification`)：该科技需要先掌握 「野生药草辨识」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：药材；解锁建筑：野生药草采集地

#### 机会成本

需要专门的采集、分拣与安全处理劳动。

#### 内容解锁

- **物资：** 药材 (`medicinal_herbs`)
- **建筑 / 生产方式：** 野生药草采集地 (`wild_medicinal_herb_patch`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 药草园 (`medicinal_herb_garden`)；药材种植园 (`medicinal_herbs_collector`)

#### 结构化内容效果

- **药材**（`good`）：`good.medicinal_herbs` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生药草采集地**（`building`）：`building.wild_medicinal_herb_patch` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 芦苇收割 (`tech.reed_harvesting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.reed_harvesting` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 河流 (\`route.geography.river\`) |
| 全部路线 | 地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | \`starter.construction\` |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 已发现信号「芦苇」（bio.reed）

#### 效果摘要

可利用资源：水田承载力；沼泽·采掘产出 +14%；全国建设成本 -4%；商品「土木建材」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 水田承载力 (`paddy_land`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 机械化稻作农场 (`method_rice_collector_r6`)

#### 结构化内容效果

- **水田承载力**（`resource`）：`resource.paddy_land` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.terrain.swamp.extractive_factor`：+14%
- cost：`country.construction.cost_factor`：+4%
- 土木建材：`country.output.good.adobe_brick_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整adobe\_brick（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 湿地稻园 (`tech.wetland_rice_gardening`)：该科技需要先掌握 「芦苇收割」。
- 稻田水位控制 (`tech.rice_water_control`)：该科技需要先掌握 「芦苇收割」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生稻采集 (`tech.wild_rice_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_rice_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 稻类辨识 (`tech.rice_identification`)：该科技需要先掌握 「稻类辨识」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：稻米；解锁建筑：野生稻沼泽

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 稻米 (`rice_grain`)
- **建筑 / 生产方式：** 野生稻沼泽 (`wild_rice_marsh`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 机械化稻作农场 (`method_rice_collector_r6`)

#### 结构化内容效果

- **稻米**（`good`）：`good.rice_grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生稻沼泽**（`building`）：`building.wild_rice_marsh` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 稻种留存 (`tech.rice_seed_saving`)：该科技需要先掌握 「野生稻采集」。
- 水田畦埂 (`tech.paddy_bunding`)：该科技需要先掌握 「野生稻采集」。

#### 主题路线后继

- 稻种留存 (`tech.rice_seed_saving`)：该科技是后续节点「稻种留存」的直接前置。
- 水田畦埂 (`tech.paddy_bunding`)：该科技是后续节点「水田畦埂」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 生皮刮制 (`tech.hide_scraping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hide_scraping` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 0 科技点（`technology_points`） |
| 节点标记 | 开局科技、区域开局候选 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 全部路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 开局能力标签 | \`starter.clothing\` |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 狩猎 (`tech.hunting`)：该科技需要先掌握 「狩猎」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「野生动物」（resource.wild\_game）
  - 已发现信号「生皮处理实践」（breakthrough.hide\_working）

#### 效果摘要

解锁物资：衣物；解锁建筑：生皮刮制棚

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 衣物 (`clothing`)
- **建筑 / 生产方式：** 生皮刮制棚 (`hide_scraping_shelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **衣物**（`good`）：`good.clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **生皮刮制棚**（`building`）：`building.hide_scraping_shelter` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 毛皮缝制 (`tech.fur_sewing`)：该科技需要先掌握 「生皮刮制」。
- 皮革鞣制 (`tech.hide_tanning`)：该科技需要先掌握 「生皮刮制」。

#### 主题路线后继

- 皮革鞣制 (`tech.hide_tanning`)：该科技是后续节点「皮革鞣制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 口述记忆实践 (`tech.oral_memory_practice`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oral_memory_practice` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 口述传承 (\`route.institution.oral\`) |
| 全部路线 | 制度 · 口述传承 (\`route.institution.oral\`) |
| 开局能力标签 | \`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

知识部门产出 +6%；社会领域研究效率 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- knowledge：`country.output.knowledge_factor`：+6%
- society\_efficiency：`country.research.society_efficiency`：+6%
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 季节历 (`tech.seasonal_calendar`)：该科技需要先掌握 「口述记忆实践」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 物候观察实践 (`tech.phenology_observation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.phenology_observation` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 制度 · 观察 (\`route.institution.observation\`) |
| 全部路线 | 制度 · 观察 (\`route.institution.observation\`) |
| 开局能力标签 | \`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

农业领域研究效率 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 季节历 (`tech.seasonal_calendar`)：该科技需要先掌握 「物候观察实践」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 潮汐与航向记忆 (`tech.tide_observation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tide_observation` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；制度 · 观察 (\`route.institution.observation\`) |
| 开局能力标签 | \`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「海洋鱼类」（resource.marine\_fish）
  - 已发现信号「风暴潮经验」（weather.storm\_surge）

#### 效果摘要

贸易速度 +3%；商品「鱼类」产量 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+3%
- fish：`country.output.good.fish_factor`：+10%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整fish\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 卤水采集 (`tech.brine_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.brine_collection` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「盐」（resource.salt）
  - 已发现信号「食盐与卤水贸易接触」（contact.salt）

#### 效果摘要

可利用资源：盐；采掘部门产出 +6%；人口自然死亡率 -2%；商品「食盐」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 盐 (`salt`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 深井盐矿 (`industrial_salt_mine`)

#### 结构化内容效果

- **盐**（`resource`）：`resource.salt` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+6%
- death：`country.population.death_factor`：+2%
- 食盐：`country.output.good.salt_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整salt（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 盐渍保存 (`tech.salt_preservation`)：该科技需要先掌握 「卤水采集」。

#### 主题路线后继

- 盐渍保存 (`tech.salt_preservation`)：该科技是后续节点「盐渍保存」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 燧石辨识 (`tech.flint_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.flint_identification` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「燧石」（resource.flint）
  - 已发现信号「火山」（landform.volcanic）

#### 效果摘要

无

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「燧石辨识」。

#### 主题路线后继

- 打制石器 (`tech.stone_knapping`)：该科技是后续节点「打制石器」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 打制石器 (`tech.stone_knapping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.stone_knapping` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`) |
| 开局能力标签 | \`starter.construction\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 燧石辨识 (`tech.flint_identification`)：该科技需要先掌握 「燧石辨识」。
- 枯枝采集 (`tech.deadwood_collection`)：该科技需要先掌握 「枯枝采集」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：打制石器、原石、石矛；解锁建筑：石器打制工坊、石矛作坊、采石场

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 打制石器 (`chipped_stone_tools`)；原石 (`raw_stone`)；石矛 (`stone_spears`)
- **建筑 / 生产方式：** 石器打制工坊 (`knapping_workshop`)；石矛作坊 (`spear_knapper`)；采石场 (`stone_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **打制石器**（`good`）：`good.chipped_stone_tools` → `production_access` `unlock` `1.0`；`existing_binding`
- **原石**（`good`）：`good.raw_stone` → `production_access` `unlock` `1.0`；`existing_binding`
- **石矛**（`good`）：`good.stone_spears` → `production_access` `unlock` `1.0`；`existing_binding`
- **石器打制工坊**（`building`）：`building.knapping_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **石矛作坊**（`building`）：`building.spear_knapper` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **采石场**（`building`）：`building.stone_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「打制石器」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「打制石器」。
- 草皮切割 (`tech.turf_cutting`)：该科技需要先掌握 「打制石器」。
- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「打制石器」。
- 独木舟与桨舟 (`tech.fishing_boats`)：该科技需要先掌握 「打制石器」。
- 铁矿辨识 (`tech.iron_ore_identification`)：该科技需要先掌握 「打制石器」。
- 露头煤辨识 (`tech.coal_outcrop_identification`)：该科技需要先掌握 「打制石器」。

#### 主题路线后继

- 磨制石器 (`tech.ground_stone_tools`)：该科技是后续节点「磨制石器」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 复合工具 (`tech.composite_tools`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.composite_tools` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`)；工艺 · 工具 (\`route.craft.tools\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「石料」（resource.stone）
  - 已发现信号「燧石」（resource.flint）

#### 效果摘要

解锁物资：弓箭；解锁建筑：弓箭营地；全社会生产投入 -5%；采掘部门产出 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 弓箭 (`bows`)
- **建筑 / 生产方式：** 弓箭营地 (`bowyer_camp`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **弓箭**（`good`）：`good.bows` → `production_access` `unlock` `1.0`；`existing_binding`
- **弓箭营地**（`building`）：`building.bowyer_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+5%
- extractive：`country.output.extractive_factor`：+8%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 战团组织 (`tech.military.war_bands`)：该科技需要先掌握 「复合工具」。
- 共同体分工 (`tech.communal_specialization`)：该科技需要先掌握 「复合工具」。
- 犁耕农业 (`tech.plough_agriculture`)：该科技需要先掌握 「复合工具」。
- 铜锡配比与铸造 (`tech.bronze_casting`)：该科技需要先掌握 「复合工具」。
- 谷物脱粒 (`tech.grain_threshing`)：该科技需要先掌握 「复合工具」。
- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「复合工具」。

#### 主题路线后继

- 犁耕农业 (`tech.plough_agriculture`)：该科技是后续节点「犁耕农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 磨制石器 (`tech.ground_stone_tools`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.ground_stone_tools` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

可利用资源：石料；「施工」系列建筑产出 +14.7%；商品「原石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 石料 (`stone`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **石料**（`resource`）：`resource.stone` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- construction\_methods：`country.output.family.construction_methods_factor`：+14.7%
- 原石：`country.output.good.raw_stone_factor`：+8%
  - 效果机制：该科技调整construction\_methods\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 自然铜冷锤 (`tech.natural_copper_working`)：该科技需要先掌握 「磨制石器」。
- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「磨制石器」。
- 采石与琢石 (`tech.stone_quarrying`)：该科技需要先掌握 「磨制石器」。
- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「磨制石器」。
- 梯田农业 (`tech.terrace_farming`)：该科技需要先掌握 「磨制石器」。
- 铜矿井开采 (`tech.copper_mine_engineering`)：该科技需要先掌握 「磨制石器」。
- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「磨制石器」。
- 地表煤采集 (`tech.surface_coal_collection`)：该科技需要先掌握 「磨制石器」。
- 高原采石公地 (`tech.plateau_quarry_commons`)：该科技需要先掌握「磨制石器」。

#### 主题路线后继

- 采石与琢石 (`tech.stone_quarrying`)：该科技是后续节点「采石与琢石」的直接前置。
- 砌体建筑 (`tech.masonry`)：该科技是后续节点「砌体建筑」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 草皮切割 (`tech.turf_cutting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.turf_cutting` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | \`starter.construction\` |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。

#### 发现启发（仅用于揭示）

- 已发现信号「牧场承载力」（resource.pasture）

#### 效果摘要

可利用资源：牧场承载力；商品「土木建材」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 牧场承载力 (`pasture`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **牧场承载力**（`resource`）：`resource.pasture` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- 土木建材：`country.output.good.adobe_brick_factor`：+8%
  - 效果机制：该科技调整adobe\_brick（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 手制陶器 (`tech.hand_pottery`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hand_pottery` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 全部路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 黏土辨识 (`tech.clay_identification`)：该科技需要先掌握 「黏土辨识」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：日用器皿；解锁建筑：升焰陶窑；商品「熟制主食」产量 +8%；人口自然死亡率 -2%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 日用器皿 (`pottery`)
- **建筑 / 生产方式：** 升焰陶窑 (`pottery_kiln`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 黏土坑 (`clay_collector`)；书记学校 (`scribal_school`)

#### 结构化内容效果

- **日用器皿**（`good`）：`good.pottery` → `production_access` `unlock` `1.0`；`existing_binding`
- **升焰陶窑**（`building`）：`building.pottery_kiln` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- prepared\_staples：`country.output.good.prepared_staples_factor`：+8%
- death：`country.population.death_factor`：+2%
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 发酵保存 (`tech.fermentation`)：该科技需要先掌握 「手制陶器」。
- 皮革鞣制 (`tech.hide_tanning`)：该科技需要先掌握 「手制陶器」。
- 木炭坩埚炼铜 (`tech.copper_metallurgy`)：该科技需要先掌握 「手制陶器」。
- 坩埚钢 (`tech.crucible_steel`)：该科技需要先掌握 「手制陶器」。
- 活字印刷 (`tech.movable_type_printing`)：该科技需要先掌握 「手制陶器」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 定居知识 (`tech.settled_knowledge`)

### 定居知识 (`tech.settled_knowledge`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.settled_knowledge` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 6800 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 全部路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.9%；社会领域研究效率 +4.6%；人口增长理念点 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 8 项候选中的任意 4 项：
- 种子与繁育观察 (`tech.crop_domestication`)
- 复合工具 (`tech.composite_tools`)
- 自然观察 (`tech.natural_observation`)
- 火种控制 (`tech.fire_control`)
- 野生玉米采集 (`tech.wild_maize_collection`)
- 手制陶器 (`tech.hand_pottery`)
- 物候观察实践 (`tech.phenology_observation`)
- 早期贸易 (`tech.early_trade`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.9%
- society\_efficiency：`country.research.society_efficiency`：+4.6%
- point\_population：`country.ideology.point_population_factor`：+8%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整point\_population\_factor。
  - 运行时消费者：`ideology_runtime_offers.cpp:341-342`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 战团组织 (`tech.military.war_bands`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.war_bands` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 全部路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 狩猎 (`tech.hunting`)：该科技需要先掌握 「狩猎」。
- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「复合工具」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「野生动物」（resource.wild\_game）
  - 已发现信号「马匹」（bio.horse）
  - 已发现信号「牛」（bio.cattle）

#### 效果摘要

解锁建筑：战士营地；兵额 +25%；民兵战力 +20%；犄角之势参数 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 战士营地 (`warrior_lodge`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **战士营地**（`building`）：`building.warrior_lodge` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- barracks\_capacity：`country.military.barracks_capacity_factor`：+25%
- militia：`country.military.militia_factor`：+20%
- mutual\_support：`country.military.rule.mutual_support`：+8%
  - 效果机制：该科技调整barracks\_capacity\_factor。
  - 运行时消费者：`military_core_store.cpp:817-828`
  - 效果机制：该科技调整militia\_factor。
  - 运行时消费者：`military_core_war.cpp:207`
  - 效果机制：该科技调整mutual\_support。
  - 运行时消费者：`MilitaryCore::evaluate_rules`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 伏击战术 (`tech.military.ambush_tactics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.ambush_tactics` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2100 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 全部路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 动物追踪 (`tech.animal_tracking`)：该科技需要先掌握 「动物追踪」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「沼泽」（landform.marsh）
  - 已发现信号「森林」（landform.forest）
  - 已发现信号「针叶林」（landform.conifer\_forest）

#### 效果摘要

全国部队防御 +8%；本土作战参数 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- defense：`country.military.defense_factor`：+8%
- home\_ground：`country.military.rule.home_ground`：+8%
  - 效果机制：该科技调整defense\_factor。
  - 运行时消费者：`military_core_war.cpp:659`
  - 效果机制：该科技调整home\_ground。
  - 运行时消费者：`military_core_war.cpp:355`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 纤维捻制 (`tech.fiber_twisting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.fiber_twisting` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握「思考」。
- 采集 (`tech.gathering`)：该科技需要先掌握「采集」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「韧皮纤维植物」（bio.bast\_fiber）
  - 已发现信号「芦苇」（bio.reed）
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「韧皮纤维实物接触」（contact.bast\_fiber）
  - 已发现信号「棉花样本接触」（contact.cotton）
  - 已发现信号「亚麻样本接触」（contact.flax）

#### 效果摘要

解锁建筑：韧皮裹衣棚；制造部门产出 +6%；全国建设成本 -4%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 衣物 (`clothing`)
- **建筑 / 生产方式：** 韧皮裹衣棚 (`bast_wrap_shelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 裁缝铺 (`tailor_shop`)

#### 结构化内容效果

- **衣物**（`good`）：`good.clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **韧皮裹衣棚**（`building`）：`building.bast_wrap_shelter` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+6%
- cost：`country.construction.cost_factor`：+4%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

- 毛皮缝制 (`tech.fur_sewing`)：该科技需要先掌握 「纤维捻制」。
- 手工纺纱 (`tech.hand_spinning`)：该科技需要先掌握 「纤维捻制」。

#### 主题路线后继

- 毛皮缝制 (`tech.fur_sewing`)：该科技是后续节点「毛皮缝制」的直接前置。
- 手工纺纱 (`tech.hand_spinning`)：该科技是后续节点「手工纺纱」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 毛皮缝制 (`tech.fur_sewing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.fur_sewing` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3800 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`)；气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | \`starter.clothing\` |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 生皮刮制 (`tech.hide_scraping`)：该科技需要先掌握 「生皮刮制」。
- 纤维捻制 (`tech.fiber_twisting`)：该科技需要先掌握 「纤维捻制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「野生动物」（resource.wild\_game）

#### 效果摘要

解锁建筑：毛皮缝制棚；寒冷损失 -8%；商品「毛皮」产量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 衣物 (`clothing`)
- **建筑 / 生产方式：** 毛皮缝制棚 (`fur_sewing_shelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **衣物**（`good`）：`good.clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **毛皮缝制棚**（`building`）：`building.fur_sewing_shelter` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cold\_stress：`country.climate.cold_stress_factor`：+8%
- fur：`country.output.good.fur_factor`：+12%
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技提升商品 fur 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 日晒土坯场 (`app.adobe_yard`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.adobe_yard` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 土建筑 (`tech.earth_building`)：该知识是此产业交汇自动生效的必要条件。
- 采集 (`tech.gathering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 日晒土坯场 (`adobe_yard`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 韧皮裹衣棚 (`app.bast_wrap_shelter`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.bast_wrap_shelter` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 纤维捻制 (`tech.fiber_twisting`)：该知识是此产业交汇自动生效的必要条件。
- 野生韧皮采集 (`tech.wild_flax_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 韧皮裹衣棚 (`bast_wrap_shelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 升焰陶窑 (`app.pottery_kiln`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.pottery_kiln` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 土建筑 (`tech.earth_building`)：该知识是此产业交汇自动生效的必要条件。
- 火种控制 (`tech.fire_control`)：该知识是此产业交汇自动生效的必要条件。
- 手制陶器 (`tech.hand_pottery`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 升焰陶窑 (`pottery_kiln`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 小型陷阱线 (`app.small_game_trapline`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.small_game_trapline` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 动物追踪 (`tech.animal_tracking`)：该知识是此产业交汇自动生效的必要条件。
- 枯枝采集 (`tech.deadwood_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 小型陷阱线 (`small_game_trapline`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生香料林 (`app.wild_spice_grove`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.wild_spice_grove` |
| 时代 | 石器时代 (`stone`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 枯枝采集 (`tech.deadwood_collection`)：该知识是此产业交汇自动生效的必要条件。
- 采集 (`tech.gathering`)：该知识是此产业交汇自动生效的必要条件。
- 野生香料采集 (`tech.wild_spice_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 野生香料林 (`wild_spice_grove`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-2"></a>
## 农耕时代

共 54 项研究科技、13 项自动应用，科技研究成本范围 4600-15000；时代里程碑：农耕社会 (`tech.agrarian_society`)。

### 畜牧驯养 (`tech.animal_husbandry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.animal_husbandry` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 动物追踪 (`tech.animal_tracking`)：该科技需要先掌握 「动物追踪」。
- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握 「种子与繁育观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「马匹」（bio.horse）
  - 已发现信号「牛」（bio.cattle）

#### 效果摘要

牧场承载力耗用 -10%；农业部门产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.pasture.use_factor`：+10%
- agriculture：`country.output.agriculture_factor`：+8%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜牧驯养」。
- 畜力牵引 (`tech.animal_traction`)：该科技需要先掌握 「畜牧驯养」。
- 极地牧业 (`tech.polar_pastoralism`)：该科技需要先掌握 「畜牧驯养」。

#### 主题路线后继

- 畜群管理 (`tech.herd_management`)：该科技是后续节点「畜群管理」的直接前置。
- 畜力牵引 (`tech.animal_traction`)：该科技是后续节点「畜力牵引」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 畜群管理 (`tech.herd_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.herd_management` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 畜牧驯养 (`tech.animal_husbandry`)：该科技需要先掌握 「畜牧驯养」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「马匹」（bio.horse）
  - 已发现信号「牛」（bio.cattle）

#### 效果摘要

解锁物资：食用油、畜牧产品；解锁建筑：游牧营地；可利用资源：牧场承载力；草地·农业产出 +6.1%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 食用油 (`edible_oil`)；畜牧产品 (`livestock_products`)
- **建筑 / 生产方式：** 游牧营地 (`pastoral_camp`)
- **自然资源：** 牧场承载力 (`pasture`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 堆肥场 (`composting_yard`)；工业屠宰场 (`mechanized_slaughterhouse`)；制皂工坊 (`soap_plant`)

#### 结构化内容效果

- **食用油**（`good`）：`good.edible_oil` → `production_access` `unlock` `1.0`；`existing_binding`
- **畜牧产品**（`good`）：`good.livestock_products` → `production_access` `unlock` `1.0`；`existing_binding`
- **游牧营地**（`building`）：`building.pastoral_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **牧场承载力**（`resource`）：`resource.pasture` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.grassland.agriculture_factor`：+6.1%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 牧群路线记忆 (`tech.pastoral_route_memory`)：该科技需要先掌握 「畜群管理」。
- 毛用畜牧 (`tech.wool_husbandry`)：该科技需要先掌握 「畜群管理」。
- 游牧放牧 (`tech.pastoralism`)：该科技需要先掌握 「畜群管理」。
- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「畜群管理」。
- 乳品加工 (`tech.dairy_processing`)：该科技需要先掌握 「畜群管理」。
- 屠宰分割 (`tech.meat_processing`)：该科技需要先掌握 「畜群管理」。
- 草场租约 (`tech.steppe_soil_lease`)：该科技需要先掌握 「畜群管理」。
- 农牧轮作 (`tech.mixed_farming_rotation`)：该科技需要先掌握 「畜群管理」。

#### 主题路线后继

- 牧群路线记忆 (`tech.pastoral_route_memory`)：该科技是后续节点「牧群路线记忆」的直接前置。
- 毛用畜牧 (`tech.wool_husbandry`)：该科技是后续节点「毛用畜牧」的直接前置。
- 游牧放牧 (`tech.pastoralism`)：该科技是后续节点「游牧放牧」的直接前置。
- 马匹驯化 (`tech.horse_domestication`)：该科技是后续节点「马匹驯化」的直接前置。
- 乳品加工 (`tech.dairy_processing`)：该科技是后续节点「乳品加工」的直接前置。
- 屠宰分割 (`tech.meat_processing`)：该科技是后续节点「屠宰分割」的直接前置。
- 草场租约 (`tech.steppe_soil_lease`)：该科技是后续节点「草场租约」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 口述传统 (`tech.oral_tradition`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oral_tradition` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 口述传承 (\`route.institution.oral\`) |
| 全部路线 | 制度 · 口述传承 (\`route.institution.oral\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

知识部门产出 +8%；社会领域研究效率 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- knowledge：`country.output.knowledge_factor`：+8%
- society\_efficiency：`country.research.society_efficiency`：+8%
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 季节历 (`tech.seasonal_calendar`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.seasonal_calendar` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 历法 (\`route.institution.calendar\`) |
| 全部路线 | 制度 · 历法 (\`route.institution.calendar\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 物候观察实践 (`tech.phenology_observation`)：该科技需要先掌握 「物候观察实践」。
- 口述记忆实践 (`tech.oral_memory_practice`)：该科技需要先掌握 「口述记忆实践」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

工程领域研究效率 +20%；旱灾损失 -4%；洪灾损失 -4%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- engineering\_efficiency：`country.research.engineering_efficiency`：+20%
- drought\_loss：`country.climate.drought_loss_factor`：+4%
- flood\_loss：`country.climate.flood_loss_factor`：+4%
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 玉米留种 (`tech.maize_seed_saving`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.maize_seed_saving` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生玉米采集 (`tech.wild_maize_collection`)：该科技需要先掌握 「野生玉米采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- corn\_grain：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整corn\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 玉米繁育 (`tech.maize_propagation`)：该科技需要先掌握 「玉米留种」。

#### 主题路线后继

- 玉米繁育 (`tech.maize_propagation`)：该科技是后续节点「玉米繁育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 玉米繁育 (`tech.maize_propagation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.maize_propagation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 玉米留种 (`tech.maize_seed_saving`)：该科技需要先掌握 「玉米留种」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +11.8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- corn\_grain：`country.output.good.grain_factor`：+11.8%
  - 效果机制：该科技调整corn\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 玉米园圃 (`tech.maize_garden_horticulture`)：该科技需要先掌握 「玉米繁育」。
- 玉米选育 (`tech.maize_selection`)：该科技需要先掌握 「玉米繁育」。

#### 主题路线后继

- 玉米园圃 (`tech.maize_garden_horticulture`)：该科技是后续节点「玉米园圃」的直接前置。
- 玉米选育 (`tech.maize_selection`)：该科技是后续节点「玉米选育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 小麦留种 (`tech.wheat_seed_saving`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wheat_seed_saving` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生谷穗采集 (`tech.wild_wheat_collection`)：该科技需要先掌握 「野生谷穗采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- wheat\_grain：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整wheat\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 小麦繁育 (`tech.wheat_propagation`)：该科技需要先掌握 「小麦留种」。

#### 主题路线后继

- 小麦繁育 (`tech.wheat_propagation`)：该科技是后续节点「小麦繁育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 小麦繁育 (`tech.wheat_propagation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wheat_propagation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 小麦留种 (`tech.wheat_seed_saving`)：该科技需要先掌握 「小麦留种」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +10.9%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- wheat\_grain：`country.output.good.grain_factor`：+10.9%
  - 效果机制：该科技调整wheat\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 雨养小麦田 (`tech.rainfed_wheat_cultivation`)：该科技需要先掌握 「小麦繁育」。

#### 主题路线后继

- 雨养小麦田 (`tech.rainfed_wheat_cultivation`)：该科技是后续节点「雨养小麦田」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 块茎繁育 (`tech.potato_propagation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.potato_propagation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 块茎保存 (`tech.tuber_storage`)：该科技需要先掌握 「块茎保存」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「马铃薯」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 冷凉高地块茎田 (`highland_tuber_plot`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 马铃薯：`country.output.good.potatoes_factor`：+8%
  - 效果机制：该科技调整potatoes（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 垄作块茎 (`tech.ridge_tuber_cultivation`)：该科技需要先掌握 「块茎繁育」。

#### 主题路线后继

- 垄作块茎 (`tech.ridge_tuber_cultivation`)：该科技是后续节点「垄作块茎」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 稻种留存 (`tech.rice_seed_saving`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rice_seed_saving` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生稻采集 (`tech.wild_rice_collection`)：该科技需要先掌握 「野生稻采集」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「稻米」产量 +6.8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- rice\_grain：`country.output.good.rice_grain_factor`：+6.8%
  - 效果机制：该科技调整rice\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 旱稻繁育 (`tech.upland_rice_propagation`)：该科技需要先掌握 「稻种留存」。

#### 主题路线后继

- 旱稻繁育 (`tech.upland_rice_propagation`)：该科技是后续节点「旱稻繁育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 洪水历法实践 (`tech.flood_calendar_practice`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.flood_calendar_practice` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 历法 (\`route.institution.calendar\`) |
| 全部路线 | 制度 · 历法 (\`route.institution.calendar\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | \`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「洪水经验」（weather.major\_flood）
  - 已发现信号「洪泛平原」（landform.floodplain）
  - 已发现信号「河谷」（landform.river\_valley）
  - 已发现信号「三角洲」（landform.delta）
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「干旱经验」（weather.drought）

#### 效果摘要

洪灾损失 -6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- flood\_loss：`country.climate.flood_loss_factor`：+6%
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「洪水历法实践」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 牧群路线记忆 (`tech.pastoral_route_memory`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.pastoral_route_memory` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`)；制度 · 口述传承 (\`route.institution.oral\`) |
| 开局能力标签 | \`starter.knowledge\` |
| 效果配置 | starter |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。
- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

牧场畜牧·旱灾损失 -10%；贸易速度 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.pasture_livestock.drought_loss_factor`：+10%
- speed：`country.trade.speed_factor`：+6%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 共同体分工 (`tech.communal_specialization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.communal_specialization` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 社群 (\`route.institution.community\`) |
| 全部路线 | 制度 · 社群 (\`route.institution.community\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「复合工具」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

社会领域研究效率 +7.3%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+7.3%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 家庭生产 (`tech.household_production`)：该科技需要先掌握 「共同体分工」。

#### 主题路线后继

- 家庭生产 (`tech.household_production`)：该科技是后续节点「家庭生产」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家庭生产 (`tech.household_production`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.household_production` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 社群 (\`route.institution.community\`) |
| 全部路线 | 制度 · 社群 (\`route.institution.community\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 共同体分工 (`tech.communal_specialization`)：该科技需要先掌握 「共同体分工」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：布料；解锁建筑：家庭织造棚；社会领域研究效率 +18.3%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 布料 (`cloth`)
- **建筑 / 生产方式：** 家庭织造棚 (`household_weaving_shelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **布料**（`good`）：`good.cloth` → `production_access` `unlock` `1.0`；`existing_binding`
- **家庭织造棚**（`building`）：`building.household_weaving_shelter` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+18.3%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 玉米园圃 (`tech.maize_garden_horticulture`)：该科技需要先掌握 「家庭生产」。
- 遮阴香料园 (`tech.spice_shade_gardening`)：该科技需要先掌握 「家庭生产」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 木炭烧制 (`tech.charcoal_burning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.charcoal_burning` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 能源 · 火 (\`route.energy.fire\`) |
| 全部路线 | 能源 · 火 (\`route.energy.fire\`)；生态 · 森林 (\`route.ecology.forest\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。
- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）

#### 效果摘要

解锁物资：木炭；解锁建筑：覆土木炭窑；木材耗用 -8%；商品「原木」生产投入 -6%；制造部门产出 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 木炭 (`charcoal`)
- **建筑 / 生产方式：** 覆土木炭窑 (`charcoal_pit`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 制砖厂 (`bricks_plant`)

#### 结构化内容效果

- **木炭**（`good`）：`good.charcoal` → `production_access` `unlock` `1.0`；`existing_binding`
- **覆土木炭窑**（`building`）：`building.charcoal_pit` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.timber.use_factor`：+8%
- logs：`country.input.good.logs_factor`：+6%
- manufacturing：`country.output.manufacturing_factor`：+6%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整logs\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 皮革鞣制 (`tech.hide_tanning`)：该科技需要先掌握 「木炭烧制」。
- 木炭坩埚炼铜 (`tech.copper_metallurgy`)：该科技需要先掌握 「木炭烧制」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「木炭烧制」。
- 火药配制 (`tech.gunpowder_formulation`)：该科技需要先掌握 「木炭烧制」。
- 木材化学 (`tech.timber_chemical_industry`)：该科技需要先掌握 「木炭烧制」。

#### 主题路线后继

- 木材化学 (`tech.timber_chemical_industry`)：该科技是后续节点「木材化学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 黏土调制 (`tech.clay_preparation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.clay_preparation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 全部路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 黏土辨识 (`tech.clay_identification`)：该科技需要先掌握 「黏土辨识」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「黏土」（resource.clay）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）

#### 效果摘要

全国建设成本 -6%；商品「日用器皿」产量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.construction.cost_factor`：+6%
- pottery：`country.output.good.pottery_factor`：+12%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技提升商品 pottery 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 窑烧控制 (`tech.kiln_firing`)：该科技需要先掌握 「黏土调制」。

#### 主题路线后继

- 窑烧控制 (`tech.kiln_firing`)：该科技是后续节点「窑烧控制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 独木舟与桨舟 (`tech.fishing_boats`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.fishing_boats` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | fishing |

#### 硬前置（决定研发资格）

- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「淡水鱼群」（resource.freshwater\_fish）
  - 已发现信号「海洋鱼类」（resource.marine\_fish）

#### 效果摘要

商品「鱼类」产量 +15%；贸易速度 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- fish：`country.output.good.fish_factor`：+15%
- speed：`country.trade.speed_factor`：+6%
  - 效果机制：该科技调整fish\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 河运 (`tech.river_transport`)：该科技需要先掌握 「独木舟与桨舟」。
- 近海运兵 (`tech.military.coastal_transport`)：该科技需要先掌握 「独木舟与桨舟」。

#### 主题路线后继

- 河运 (`tech.river_transport`)：该科技是后续节点「河运」的直接前置。
- 近海运兵 (`tech.military.coastal_transport`)：该科技是后续节点「近海运兵」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自然铜辨识 (`tech.natural_copper_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.natural_copper_identification` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 全部路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铜矿」（resource.copper\_ore）
  - 已发现信号「铜矿与铜器贸易接触」（contact.copper）

#### 效果摘要

可利用资源：铜矿；「采铜」系列建筑产出 +12%；工程领域研究效率 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 铜矿 (`copper_ore`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **铜矿**（`resource`）：`resource.copper_ore` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- copper\_extraction：`country.output.family.copper_extraction_factor`：+12%
- engineering\_efficiency：`country.research.engineering_efficiency`：+6%
  - 效果机制：该科技调整copper\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 自然铜冷锤 (`tech.natural_copper_working`)：该科技需要先掌握 「自然铜辨识」。
- 铜矿井开采 (`tech.copper_mine_engineering`)：该科技需要先掌握 「自然铜辨识」。

#### 主题路线后继

- 自然铜冷锤 (`tech.natural_copper_working`)：该科技是后续节点「自然铜冷锤」的直接前置。
- 铜矿井开采 (`tech.copper_mine_engineering`)：该科技是后续节点「铜矿井开采」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自然铜冷锤 (`tech.natural_copper_working`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.natural_copper_working` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 全部路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 自然铜辨识 (`tech.natural_copper_identification`)：该科技需要先掌握 「自然铜辨识」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：铜、铜矿石；解锁建筑：铜矿、自然铜冷锤工坊；山地·采掘产出 +6.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铜 (`copper`)；铜矿石 (`copper_ore`)
- **建筑 / 生产方式：** 铜矿 (`copper_ore_collector`)；自然铜冷锤工坊 (`natural_copper_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 炼铜厂 (`copper_plant`)；电子元件厂 (`electronic_components_plant`)；远洋造船厂 (`oceanic_shipyard`)

#### 结构化内容效果

- **铜**（`good`）：`good.copper` → `production_access` `unlock` `1.0`；`existing_binding`
- **铜矿石**（`good`）：`good.copper_ore` → `production_access` `unlock` `1.0`；`existing_binding`
- **铜矿**（`building`）：`building.copper_ore_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **自然铜冷锤工坊**（`building`）：`building.natural_copper_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.landform.mountain.extractive_factor`：+6.5%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 铜退火 (`tech.copper_annealing`)：该科技需要先掌握 「自然铜冷锤」。

#### 主题路线后继

- 铜退火 (`tech.copper_annealing`)：该科技是后续节点「铜退火」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 铜退火 (`tech.copper_annealing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.copper_annealing` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 全部路线 | 资源 · 铜 (\`route.resource.copper\`)；能源 · 火 (\`route.energy.fire\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 自然铜冷锤 (`tech.natural_copper_working`)：该科技需要先掌握 「自然铜冷锤」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：铜制兵器、铜工具；解锁建筑：铜兵器坊、铜器工坊；「采铜」系列建筑产出 +20%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铜制兵器 (`bronze_weapons`)；铜工具 (`copper_tools`)
- **建筑 / 生产方式：** 铜兵器坊 (`bronze_armory`)；铜器工坊 (`copper_tool_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **铜制兵器**（`good`）：`good.bronze_weapons` → `production_access` `unlock` `1.0`；`existing_binding`
- **铜工具**（`good`）：`good.copper_tools` → `production_access` `unlock` `1.0`；`existing_binding`
- **铜兵器坊**（`building`）：`building.bronze_armory` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **铜器工坊**（`building`）：`building.copper_tool_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- copper\_extraction：`country.output.family.copper_extraction_factor`：+20%
  - 效果机制：该科技调整copper\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 锡矿辨识 (`tech.tin_identification`)：该科技需要先掌握 「铜退火」。

#### 主题路线后继

- 锡矿辨识 (`tech.tin_identification`)：该科技是后续节点「锡矿辨识」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 锡矿辨识 (`tech.tin_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tin_identification` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 锡 (\`route.resource.tin\`) |
| 全部路线 | 资源 · 锡 (\`route.resource.tin\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 铜退火 (`tech.copper_annealing`)：该科技需要先掌握 「铜退火」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「锡矿」（resource.tin\_ore）
  - 已发现信号「锡矿贸易接触」（contact.tin）

#### 效果摘要

知识部门产出 +12%；工程领域研究效率 +6%；商品「铜矿石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- tin\_extraction：`country.output.knowledge_factor`：+12%
- engineering\_efficiency：`country.research.engineering_efficiency`：+6%
- 铜矿石：`country.output.good.copper_ore_factor`：+8%
  - 效果机制：该科技调整tin\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整copper\_ore（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 铜锡配比与铸造 (`tech.bronze_casting`)：该科技需要先掌握 「锡矿辨识」。

#### 主题路线后继

- 铜锡配比与铸造 (`tech.bronze_casting`)：该科技是后续节点「铜锡配比与铸造」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 留种选育 (`tech.seed_selection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.seed_selection` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握 「种子与繁育观察」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：药草园；农业部门产出 +6.7%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 药材 (`medicinal_herbs`)
- **建筑 / 生产方式：** 药草园 (`medicinal_herb_garden`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **药材**（`good`）：`good.medicinal_herbs` → `production_access` `unlock` `1.0`；`existing_binding`
- **药草园**（`building`）：`building.medicinal_herb_garden` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+6.7%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「留种选育」。
- 香料栽培 (`tech.spice_cultivation`)：该科技需要先掌握 「留种选育」。
- 轮作 (`tech.crop_rotation`)：该科技需要先掌握 「留种选育」。

#### 主题路线后继

- 雨养田体系 (`tech.rainfed_field_system`)：该科技是后续节点「雨养田体系」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 永久聚落 (`tech.permanent_settlements`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.permanent_settlements` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 全部路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握「思考」。
- 食物储藏 (`tech.food_storage`)：该科技需要先掌握 「食物储藏」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

社会领域研究效率 +9.2%；人口自然死亡率 -2.2%；商品「原石」产量 +6%；商品「采集植物食物」产量 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
- death：`country.population.death_factor`：+2.2%
- 原石：`country.output.good.raw_stone_factor`：+6%
- 采集植物食物：`country.output.good.gathered_plants_factor`：+6%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整gathered\_plants（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「永久聚落」。
- 记事制度 (`tech.record_keeping`)：该科技需要先掌握 「永久聚落」。
- 商品货币与集市 (`tech.commodity_money`)：该科技需要先掌握 「永久聚落」。
- 砌体建筑 (`tech.masonry`)：该科技需要先掌握「永久聚落」。
- 道路工程 (`tech.road_engineering`)：该科技需要先掌握 「永久聚落」。
- 夯土城垣 (`tech.military.earthen_ramparts`)：该科技需要先掌握 「永久聚落」。

#### 主题路线后继

- 记事制度 (`tech.record_keeping`)：该科技是后续节点「记事制度」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 灌溉 (`tech.irrigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.irrigation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 河流 (\`route.geography.river\`) |
| 全部路线 | 地理 · 河流 (\`route.geography.river\`)；气候 · 洪水 (\`route.climate.flood\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握 「永久聚落」。
- 洪水历法实践 (`tech.flood_calendar_practice`)：该科技需要先掌握 「洪水历法实践」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「水利工程突破」（breakthrough.hydraulic\_engineering）

#### 效果摘要

水田作物·旱灾损失 -10%；商品「稻米」产量 +7.9%；农业部门产出 +7.8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.paddy_crop.drought_loss_factor`：+10%
- rice\_grain：`country.output.good.rice_grain_factor`：+7.9%
- agriculture：`country.output.agriculture_factor`：+7.8%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整rice\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 湿地稻园 (`tech.wetland_rice_gardening`)：该科技需要先掌握 「灌溉」。
- 退水玉米地 (`tech.flood_recession_maize`)：该科技需要先掌握 「灌溉」。
- 退水小麦地 (`tech.flood_recession_wheat`)：该科技需要先掌握 「灌溉」。
- 运河工程 (`tech.canal_engineering`)：该科技需要先掌握 「灌溉」。
- 水力机械 (`tech.water_power`)：该科技需要先掌握 「灌溉」。

#### 主题路线后继

- 运河工程 (`tech.canal_engineering`)：该科技是后续节点「运河工程」的直接前置。
- 水力机械 (`tech.water_power`)：该科技是后续节点「水力机械」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 犁耕农业 (`tech.plough_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.plough_agriculture` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；工艺 · 工具 (\`route.craft.tools\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「复合工具」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +7%；农业部门产出 +10.1%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 梯田农场 (`terrace_farm`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- wheat\_grain：`country.output.good.grain_factor`：+7%
- agriculture：`country.output.agriculture_factor`：+10.1%
  - 效果机制：该科技调整wheat\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 畜力牵引 (`tech.animal_traction`)：该科技需要先掌握 「犁耕农业」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 记事制度 (`tech.record_keeping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.record_keeping` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 记录 (\`route.institution.records\`) |
| 全部路线 | 制度 · 记录 (\`route.institution.records\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握 「永久聚落」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「人口规模 100」（development.population.100\_90d）
  - 已发现信号「活跃产业规模 2」（development.buildings.active\_2\_90d）

#### 效果摘要

解锁建筑：书记学校；社会领域研究效率 +7.3%；district\_radius\_bonus +2000%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 科技值 (`technology_points`)
- **建筑 / 生产方式：** 书记学校 (`scribal_school`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **书记学校**（`building`）：`building.scribal_school` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+7.3%
- district\_radius\_bonus：`country.admin.district_radius_bonus`：+2000%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技提升行政区划辐射半径。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`

#### 被以下科技作为硬前置

- 家庭土地占有 (`tech.household_landholding`)：该科技需要先掌握 「记事制度」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 河运 (`tech.river_transport`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.river_transport` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 河流 (\`route.geography.river\`) |
| 全部路线 | 地理 · 河流 (\`route.geography.river\`)；贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 独木舟与桨舟 (`tech.fishing_boats`)：该科技需要先掌握 「独木舟与桨舟」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「河谷」（landform.river\_valley）
  - 已发现信号「活跃产业规模 2」（development.buildings.active\_2\_90d）

#### 效果摘要

开启航道：河运与湖泊走廊；国内贸易容量 +12%；贸易速度 +10%；商品「鱼类」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **河运与湖泊走廊**（`runtime`）：`NativeEconomyRuntime.water_capability` → `river_and_lake_corridor` `unlock` `1.0`；`runtime_consumed`

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+12%
- speed：`country.trade.speed_factor`：+10%
- 鱼类：`country.output.good.fish_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整fish（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 磁针导航 (`tech.magnetic_navigation`)：该科技需要先掌握 「河运」。

#### 主题路线后继

- 磁针导航 (`tech.magnetic_navigation`)：该科技是后续节点「磁针导航」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 雨养田体系 (`tech.rainfed_field_system`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rainfed_field_system` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 留种选育 (`tech.seed_selection`)：该科技需要先掌握 「留种选育」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「旱地承载力」（resource.arable\_land）
  - 已发现信号「干旱经验」（weather.drought）
  - 已发现信号「雨养适应突破」（breakthrough.rainfed\_adaptation）

#### 效果摘要

解锁建筑：植物纤维农圃；可利用资源：旱地承载力、肥沃土壤；农业部门产出 +6.7%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 植物纤维 (`flax_fiber`)
- **建筑 / 生产方式：** 植物纤维农圃 (`household_flax_plot`)
- **自然资源：** 肥沃土壤 (`fertile_soil`)；旱地承载力 (`arable_land`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 自动化农场 (`automated_farm`)；家庭纺织坊 (`cottage_weaving`)；棉花种植园 (`cotton_collector`)；菜蔬农场 (`fertile_soil_collector`)；冷凉高地块茎田 (`highland_tuber_plot`)；谷物庄园 (`landed_estate`)；机械化农场 (`mechanized_farm`)；药草园 (`medicinal_herb_garden`)；药材种植园 (`medicinal_herbs_collector`)；高地精准块茎农业 (`method_highland_precision_agriculture`)；机械化马铃薯农场 (`method_potato_collector_r6`)；垄作马铃薯田 (`potato_collector`)；自给农庄 (`subsistence_farm`)

#### 结构化内容效果

- **植物纤维**（`good`）：`good.flax_fiber` → `production_access` `unlock` `1.0`；`existing_binding`
- **植物纤维农圃**（`building`）：`building.household_flax_plot` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **旱地承载力**（`resource`）：`resource.arable_land` → `resource_discovery` `unlock` `1.0`；`existing_binding`
- **肥沃土壤**（`resource`）：`resource.fertile_soil` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+6.7%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 雨养小麦田 (`tech.rainfed_wheat_cultivation`)：该科技需要先掌握 「雨养田体系」。
- 谷物脱粒 (`tech.grain_threshing`)：该科技需要先掌握 「雨养田体系」。
- 旱稻繁育 (`tech.upland_rice_propagation`)：该科技需要先掌握 「雨养田体系」。
- 梯田农业 (`tech.terrace_farming`)：该科技需要先掌握 「雨养田体系」。
- 公共仓储 (`tech.public_storehouses`)：该科技需要先掌握 「雨养田体系」。
- 雨养玉米田 (`tech.rainfed_maize_cultivation`)：该科技需要先掌握 「雨养田体系」。
- 佃作谷物 (`tech.tenant_cereal_farming`)：该科技需要先掌握 「雨养田体系」。

#### 主题路线后继

- 公共仓储 (`tech.public_storehouses`)：该科技是后续节点「公共仓储」的直接前置。
- 佃作谷物 (`tech.tenant_cereal_farming`)：该科技是后续节点「佃作谷物」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 水田畦埂 (`tech.paddy_bunding`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.paddy_bunding` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 野生稻采集 (`tech.wild_rice_collection`)：该科技需要先掌握 「野生稻采集」。
- 土建筑 (`tech.earth_building`)：该科技需要先掌握 「土建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「水田承载力」（resource.paddy\_land）
  - 已发现信号「洪泛平原」（landform.floodplain）
  - 已发现信号「水田控制突破」（breakthrough.paddy\_control）

#### 效果摘要

商品「稻米」产量 +12.5%；自耕农满意度 -1.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- rice\_grain：`country.output.good.rice_grain_factor`：+12.5%
- satisfaction\_bp：`economy.profession.subsistence_farmer.satisfaction_bp`：+15000%
  - 效果机制：该科技调整rice\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

- 旱稻繁育 (`tech.upland_rice_propagation`)：该科技需要先掌握 「水田畦埂」。
- 水田稻作 (`tech.rice_paddy_cultivation`)：该科技需要先掌握 「水田畦埂」。

#### 主题路线后继

- 旱稻繁育 (`tech.upland_rice_propagation`)：该科技是后续节点「旱稻繁育」的直接前置。
- 水田稻作 (`tech.rice_paddy_cultivation`)：该科技是后续节点「水田稻作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 窑烧控制 (`tech.kiln_firing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.kiln_firing` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 全部路线 | 材料 · 黏土 (\`route.material.clay\`)；能源 · 火 (\`route.energy.fire\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。
- 黏土调制 (`tech.clay_preparation`)：该科技需要先掌握 「黏土调制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「黏土」（resource.clay）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）

#### 效果摘要

解锁物资：砖块；解锁建筑：制砖厂；制造部门产出 +8%；采掘部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 砖块 (`bricks`)
- **建筑 / 生产方式：** 制砖厂 (`bricks_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 弓弩坊 (`bow_workshop`)；特许大学 (`chartered_university`)；铁甲坊 (`iron_armorer`)

#### 结构化内容效果

- **砖块**（`good`）：`good.bricks` → `production_access` `unlock` `1.0`；`existing_binding`
- **制砖厂**（`building`）：`building.bricks_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+8%
- country.output.extractive\_factor：`country.output.extractive_factor`：+5%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整country.output.extractive\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 铜锡配比与铸造 (`tech.bronze_casting`)：该科技需要先掌握 「窑烧控制」。
- 早期玻璃烧制 (`tech.early_glassmaking`)：该科技需要先掌握 「窑烧控制」。
- 地表煤利用 (`tech.surface_coal_use`)：该科技需要先掌握 「窑烧控制」。
- 火药配制 (`tech.gunpowder_formulation`)：该科技需要先掌握 「窑烧控制」。

#### 主题路线后继

- 早期玻璃烧制 (`tech.early_glassmaking`)：该科技是后续节点「早期玻璃烧制」的直接前置。
- 砌体建筑 (`tech.masonry`)：该科技是后续节点「砌体建筑」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 铜锡配比与铸造 (`tech.bronze_casting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.bronze_casting` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 全部路线 | 资源 · 铜 (\`route.resource.copper\`)；资源 · 锡 (\`route.resource.tin\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 锡矿辨识 (`tech.tin_identification`)：该科技需要先掌握 「锡矿辨识」。
- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「复合工具」。
- 窑烧控制 (`tech.kiln_firing`)：该科技需要先掌握 「窑烧控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「锡矿」（resource.tin\_ore）
  - 已发现信号「锡矿贸易接触」（contact.tin）

#### 效果摘要

商品「铜工具」产量 +14%；制造部门产出 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- copper\_tools：`country.output.good.copper_tools_factor`：+14%
- manufacturing：`country.output.manufacturing_factor`：+10%
  - 效果机制：该科技提升商品 copper\_tools 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 战车战法 (`tech.military.chariot_warfare`)：该科技需要先掌握 「铜锡配比与铸造」。
- 火药武器 (`tech.gunpowder_weapons`)：该科技需要先掌握 「铜锡配比与铸造」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 畜力牵引 (`tech.animal_traction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.animal_traction` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 畜牧驯养 (`tech.animal_husbandry`)：该科技需要先掌握 「畜牧驯养」。
- 犁耕农业 (`tech.plough_agriculture`)：该科技需要先掌握 「犁耕农业」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「马匹」（bio.horse）
  - 已发现信号「牛」（bio.cattle）

#### 效果摘要

全国建设耗时 -8%；农业部门产出 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- time：`country.construction.time_factor`：+8%
- agriculture：`country.output.agriculture_factor`：+10%
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 战车战法 (`tech.military.chariot_warfare`)：该科技需要先掌握 「畜力牵引」。

#### 主题路线后继

- 战车战法 (`tech.military.chariot_warfare`)：该科技是后续节点「战车战法」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家庭土地占有 (`tech.household_landholding`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.household_landholding` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 全部路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 记事制度 (`tech.record_keeping`)：该科技需要先掌握 「记事制度」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）
  - 已发现信号「河谷」（landform.river\_valley）

#### 效果摘要

解锁物资：蔬菜；解锁建筑：菜蔬农场、自给农庄

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 谷物 (`grain`)；蔬菜 (`vegetables`)
- **建筑 / 生产方式：** 菜蔬农场 (`fertile_soil_collector`)；自给农庄 (`subsistence_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 酿造厂 (`beverages_plant`)；酿酒坊 (`brewery`)；主食加工厂 (`staple_food_plant`)；主食厨房 (`staple_kitchen`)

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **蔬菜**（`good`）：`good.vegetables` → `production_access` `unlock` `1.0`；`existing_binding`
- **菜蔬农场**（`building`）：`building.fertile_soil_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **自给农庄**（`building`）：`building.subsistence_farm` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 共同田协调 (`tech.communal_field_coordination`)：该科技需要先掌握 「家庭土地占有」。
- 习惯佃作 (`tech.customary_tenancy`)：该科技需要先掌握 「家庭土地占有」。

#### 主题路线后继

- 共同田协调 (`tech.communal_field_coordination`)：该科技是后续节点「共同田协调」的直接前置。
- 习惯佃作 (`tech.customary_tenancy`)：该科技是后续节点「习惯佃作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 日晒土坯 (`tech.adobe_making`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.adobe_making` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 全部路线 | 材料 · 黏土 (\`route.material.clay\`) |
| 开局能力标签 | 无 |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 土建筑 (`tech.earth_building`)：该科技需要先掌握 「土建筑」。

#### 发现启发（仅用于揭示）

- 已发现信号「黏土」（resource.clay）

#### 效果摘要

丘陵·采掘产出 +20%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.landform.hill.extractive_factor`：+20%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

- 砌体建筑 (`tech.masonry`)：该科技是后续节点「砌体建筑」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 玉米园圃 (`tech.maize_garden_horticulture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.maize_garden_horticulture` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 玉米繁育 (`tech.maize_propagation`)：该科技需要先掌握 「玉米繁育」。
- 家庭生产 (`tech.household_production`)：该科技需要先掌握 「家庭生产」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「玉米」（bio.maize）
  - 已发现信号「玉米样本接触」（contact.maize）

#### 效果摘要

商品「谷物」产量 +23%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- maize\_garden：`country.output.good.grain_factor`：+23%
  - 效果机制：该科技调整maize\_garden\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 刀耕火种玉米 (`tech.swidden_maize_cultivation`)：该科技需要先掌握 「玉米园圃」。

#### 主题路线后继

- 刀耕火种玉米 (`tech.swidden_maize_cultivation`)：该科技是后续节点「刀耕火种玉米」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 刀耕火种玉米 (`tech.swidden_maize_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.swidden_maize_cultivation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`)；气候 · 火 (\`route.climate.fire\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 玉米园圃 (`tech.maize_garden_horticulture`)：该科技需要先掌握 「玉米园圃」。
- 控制性用火 (`tech.controlled_burning`)：该科技需要先掌握 「控制性用火」。

#### 发现启发（仅用于揭示）

- 已发现信号「森林」（landform.forest）

#### 效果摘要

解锁建筑：林缘轮垦谷田；建筑「林缘轮垦谷田」产出 +18%；热带雨林·农业产出 +10%；农业工人满意度 +1%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 谷物 (`grain`)
- **建筑 / 生产方式：** 林缘轮垦谷田 (`swidden_maize_plot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **林缘轮垦谷田**（`building`）：`building.swidden_maize_plot` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- swidden\_maize\_plot：`country.output.building.swidden_maize_plot_factor`：+18%
- agriculture：`country.output.terrain.jungle.agriculture_factor`：+10%
- satisfaction\_bp：`economy.profession.agricultural_worker.satisfaction_bp`：+10000%
  - 效果机制：该科技调整swidden\_maize\_plot\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

- 雨养玉米田 (`tech.rainfed_maize_cultivation`)：该科技需要先掌握 「刀耕火种玉米」。
- 林间休耕玉米 (`tech.forest_fallow_maize`)：该科技需要先掌握 「刀耕火种玉米」。

#### 主题路线后继

- 雨养玉米田 (`tech.rainfed_maize_cultivation`)：该科技是后续节点「雨养玉米田」的直接前置。
- 林间休耕玉米 (`tech.forest_fallow_maize`)：该科技是后续节点「林间休耕玉米」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 雨养小麦田 (`tech.rainfed_wheat_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rainfed_wheat_cultivation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 小麦繁育 (`tech.wheat_propagation`)：该科技需要先掌握 「小麦繁育」。
- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「小麦」（bio.wheat）
  - 已发现信号「小麦样本接触」（contact.wheat）

#### 效果摘要

解锁建筑：雨养谷物田；旱地承载力耗用 -6.5%；建筑「雨养谷物田」产出 +18.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 谷物 (`grain`)
- **建筑 / 生产方式：** 雨养谷物田 (`rainfed_wheat_plot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **雨养谷物田**（`building`）：`building.rainfed_wheat_plot` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.arable_land.use_factor`：+6.5%
- rainfed\_wheat\_plot：`country.output.building.rainfed_wheat_plot_factor`：+18.5%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整rainfed\_wheat\_plot\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 旱作农业 (`tech.dryland_farming`)：该科技需要先掌握 「雨养小麦田」。
- 退水小麦地 (`tech.flood_recession_wheat`)：该科技需要先掌握 「雨养小麦田」。
- 谷物烘焙 (`tech.grain_baking`)：该科技需要先掌握 「雨养小麦田」。

#### 主题路线后继

- 谷物脱粒 (`tech.grain_threshing`)：该科技是后续节点「谷物脱粒」的直接前置。
- 旱作农业 (`tech.dryland_farming`)：该科技是后续节点「旱作农业」的直接前置。
- 退水小麦地 (`tech.flood_recession_wheat`)：该科技是后续节点「退水小麦地」的直接前置。
- 谷物烘焙 (`tech.grain_baking`)：该科技是后续节点「谷物烘焙」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 谷物脱粒 (`tech.grain_threshing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.grain_threshing` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。
- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「复合工具」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「小麦」（bio.wheat）
  - 已发现信号「玉米」（bio.maize）
  - 已发现信号「稻」（bio.rice）

#### 效果摘要

解锁建筑：主食厨房；商品「谷物」产量 +7%；建筑「主食厨房」产出 +20%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 熟制主食 (`prepared_staples`)
- **建筑 / 生产方式：** 主食厨房 (`staple_kitchen`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 主食加工厂 (`staple_food_plant`)

#### 结构化内容效果

- **熟制主食**（`good`）：`good.prepared_staples` → `production_access` `unlock` `1.0`；`existing_binding`
- **主食厨房**（`building`）：`building.staple_kitchen` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- wheat\_grain：`country.output.good.grain_factor`：+7%
- staple\_kitchen：`country.output.building.staple_kitchen_factor`：+20%
  - 效果机制：该科技调整wheat\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整staple\_kitchen\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 谷物烘焙 (`tech.grain_baking`)：该科技需要先掌握 「谷物脱粒」。

#### 主题路线后继

- 谷物烘焙 (`tech.grain_baking`)：该科技是后续节点「谷物烘焙」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱稻繁育 (`tech.upland_rice_propagation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.upland_rice_propagation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 水田畦埂 (`tech.paddy_bunding`)：该科技需要先掌握 「水田畦埂」。
- 稻种留存 (`tech.rice_seed_saving`)：该科技需要先掌握 「稻种留存」。
- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「高原」（landform.high\_plateau）
  - 已发现信号「干旱经验」（weather.drought）

#### 效果摘要

解锁建筑：旱稻田；旱地承载力耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 稻米 (`rice_grain`)
- **建筑 / 生产方式：** 旱稻田 (`upland_rice_plot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **稻米**（`good`）：`good.rice_grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **旱稻田**（`building`）：`building.upland_rice_plot` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.arable_land.use_factor`：+8%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 湿地稻园 (`tech.wetland_rice_gardening`)：该科技需要先掌握 「旱稻繁育」。

#### 主题路线后继

- 湿地稻园 (`tech.wetland_rice_gardening`)：该科技是后续节点「湿地稻园」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 湿地稻园 (`tech.wetland_rice_gardening`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wetland_rice_gardening` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 旱稻繁育 (`tech.upland_rice_propagation`)：该科技需要先掌握 「旱稻繁育」。
- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「灌溉」。
- 芦苇收割 (`tech.reed_harvesting`)：该科技需要先掌握 「芦苇收割」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「三角洲」（landform.delta）
  - 已发现信号「连续湿季经验」（weather.prolonged\_wet\_season）
  - 已发现信号「季风盆地」（landform.monsoon\_basin）

#### 效果摘要

解锁建筑：湿地稻园；沼泽·农业产出 +10%；建筑「湿地稻园」产出 +17%；沼泽·采掘产出 -5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 稻米 (`rice_grain`)
- **建筑 / 生产方式：** 湿地稻园 (`wetland_rice_garden`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **稻米**（`good`）：`good.rice_grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **湿地稻园**（`building`）：`building.wetland_rice_garden` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.swamp.agriculture_factor`：+10%
- wetland\_rice\_garden：`country.output.building.wetland_rice_garden_factor`：+17%
- extractive：`country.output.terrain.swamp.extractive_factor`：+5%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整wetland\_rice\_garden\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 稻田水位控制 (`tech.rice_water_control`)：该科技需要先掌握 「湿地稻园」。
- 水田稻作 (`tech.rice_paddy_cultivation`)：该科技需要先掌握 「湿地稻园」。

#### 主题路线后继

- 稻田水位控制 (`tech.rice_water_control`)：该科技是后续节点「稻田水位控制」的直接前置。
- 水田稻作 (`tech.rice_paddy_cultivation`)：该科技是后续节点「水田稻作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 垄作块茎 (`tech.ridge_tuber_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.ridge_tuber_cultivation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 块茎繁育 (`tech.potato_propagation`)：该科技需要先掌握 「块茎繁育」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「高原」（landform.high\_plateau）
  - 已发现信号「霜冻经验」（weather.frost）

#### 效果摘要

解锁建筑：垄作马铃薯田

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 马铃薯 (`potatoes`)
- **建筑 / 生产方式：** 垄作马铃薯田 (`potato_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **马铃薯**（`good`）：`good.potatoes` → `production_access` `unlock` `1.0`；`existing_binding`
- **垄作马铃薯田**（`building`）：`building.potato_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 防霜窖藏 (`tech.frost_protected_storage`)：该科技需要先掌握 「垄作块茎」。
- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技需要先掌握 「垄作块茎」。

#### 主题路线后继

- 防霜窖藏 (`tech.frost_protected_storage`)：该科技是后续节点「防霜窖藏」的直接前置。
- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技是后续节点「高地块茎农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 沤麻 (`tech.flax_retting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.flax_retting` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 亚麻辨识 (`tech.flax_identification`)：该科技需要先掌握 「亚麻辨识」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「连续湿季经验」（weather.prolonged\_wet\_season）

#### 效果摘要

商品「植物纤维」产量 +14%；制造部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 改良家用织机 (`improved_domestic_loom`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- bast\_fiber：`country.output.good.flax_fiber_factor`：+14%
- manufacturing：`country.output.manufacturing_factor`：+5%
  - 效果机制：该科技提升商品 bast\_fiber 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

- 手工纺纱 (`tech.hand_spinning`)：该科技是后续节点「手工纺纱」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 棉花去籽 (`tech.cotton_ginning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cotton_ginning` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`)；作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 野生棉铃采集 (`tech.wild_cotton_collection`)：该科技需要先掌握 「野生棉铃采集」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「棉花样本接触」（contact.cotton）

#### 效果摘要

商品「棉花」产量 +14%；制造部门产出 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- seed\_cotton：`country.output.good.cotton_fiber_factor`：+14%
- manufacturing：`country.output.manufacturing_factor`：+6%
  - 效果机制：该科技提升商品 seed\_cotton 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 棉花园圃 (`tech.cotton_gardening`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cotton_gardening` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生棉铃采集 (`tech.wild_cotton_collection`)：该科技需要先掌握 「野生棉铃采集」。
- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握 「种子与繁育观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「棉花样本接触」（contact.cotton）

#### 效果摘要

解锁建筑：棉花园圃；可利用资源：种植园承载力；热带雨林·农业产出 +5.9%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 棉花 (`cotton_fiber`)
- **建筑 / 生产方式：** 棉花园圃 (`cotton_garden`)
- **自然资源：** 种植园承载力 (`plantation_land`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **棉花**（`good`）：`good.cotton_fiber` → `production_access` `unlock` `1.0`；`existing_binding`
- **棉花园圃**（`building`）：`building.cotton_garden` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **种植园承载力**（`resource`）：`resource.plantation_land` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+5.9%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 商品作物管理 (`tech.commodity_crop_management`)：该科技需要先掌握 「棉花园圃」。

#### 主题路线后继

- 商品作物管理 (`tech.commodity_crop_management`)：该科技是后续节点「商品作物管理」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 遮阴香料园 (`tech.spice_shade_gardening`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.spice_shade_gardening` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生香料采集 (`tech.wild_spice_collection`)：该科技需要先掌握 「野生香料采集」。
- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握 「种子与繁育观察」。
- 家庭生产 (`tech.household_production`)：该科技需要先掌握 「家庭生产」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「种植园承载力」（resource.plantation\_land）
  - 已发现信号「森林」（landform.forest）

#### 效果摘要

解锁建筑：林下遮阴香料园；可利用资源：种植园承载力；商品「香料」贸易容量 +15%；农业部门产出 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 香料 (`spices`)
- **建筑 / 生产方式：** 林下遮阴香料园 (`spice_shade_garden`)
- **自然资源：** 种植园承载力 (`plantation_land`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **香料**（`good`）：`good.spices` → `production_access` `unlock` `1.0`；`existing_binding`
- **林下遮阴香料园**（`building`）：`building.spice_shade_garden` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **种植园承载力**（`resource`）：`resource.plantation_land` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- capacity：`country.trade.good.spices.capacity_factor`：+15%
- agriculture：`country.output.agriculture_factor`：+6%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`economy_runtime_trade.cpp:760-783`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 香料栽培 (`tech.spice_cultivation`)：该科技需要先掌握 「遮阴香料园」。

#### 主题路线后继

- 香料栽培 (`tech.spice_cultivation`)：该科技是后续节点「香料栽培」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 手工锯木 (`tech.timber_sawing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.timber_sawing` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`)；工艺 · 工具 (\`route.craft.tools\`) |
| 开局能力标签 | 无 |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 复合工具 (`tech.composite_tools`)：该科技需要先掌握 「复合工具」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）

#### 效果摘要

解锁物资：木材；解锁建筑：锯木场、伐木场；木材耗用 -10%；建筑「伐木场」产出 +18%；木材管护再生 -5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 原木 (`logs`)；木材 (`lumber`)
- **建筑 / 生产方式：** 锯木场 (`lumber_plant`)；伐木场 (`timber_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 酿酒坊 (`brewery`)；堆肥场 (`composting_yard`)；家庭纺织坊 (`cottage_weaving`)；棉花种植园 (`cotton_collector`)；宫廷裁缝坊 (`court_tailor`)；榨油坊 (`edible_oil_plant`)；家具厂 (`furniture_plant`)；家具行会工坊 (`guild_hall`)；谷物庄园 (`landed_estate`)；药材种植园 (`medicinal_herbs_collector`)；水力锯木场 (`method_lumber_plant_r4`)；远洋造船厂 (`oceanic_shipyard`)；碎布造纸工坊 (`rag_paper_workshop`)；机械化牧场 (`ranching_station`)；书记学校 (`scribal_school`)；香料种植园 (`spice_plants_collector`)；裁缝铺 (`tailor_shop`)；钢制工具厂 (`tools_plant`)

#### 结构化内容效果

- **原木**（`good`）：`good.logs` → `production_access` `unlock` `1.0`；`existing_binding`
- **木材**（`good`）：`good.lumber` → `production_access` `unlock` `1.0`；`existing_binding`
- **锯木场**（`building`）：`building.lumber_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **伐木场**（`building`）：`building.timber_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.timber.use_factor`：+10%
- timber\_collector：`country.output.building.timber_collector_factor`：+18%
- managed\_generation：`country.resource.timber.managed_generation_factor`：+5%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整timber\_collector\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整managed\_generation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_managed_resource_generation`

#### 被以下科技作为硬前置

- 树皮纸 (`tech.bark_paper_making`)：该科技需要先掌握 「手工锯木」。
- 森林管理 (`tech.forest_management`)：该科技需要先掌握 「手工锯木」。
- 水力机械 (`tech.water_power`)：该科技需要先掌握 「手工锯木」。
- 风力机械 (`tech.wind_power`)：该科技需要先掌握「手工锯木」。
- 矿井木支护 (`tech.mine_timbering`)：该科技需要先掌握「木材锯切」以制作井下巷道支护木架。
- 丘陵采石伐木 (`tech.hill_quarry_timber`)：该科技需要先掌握 「手工锯木」。
- 矿坑用材 (`tech.merged_mine_timber`)：该科技需要先掌握 「手工锯木」。
- 蒸汽锯木 (`tech.steam_sawmilling`)：该科技需要先掌握 「手工锯木」。
- 寒林木材加工 (`tech.taiga_timber_processing`)：该科技需要先掌握「手工锯木」。

#### 主题路线后继

- 树皮纸 (`tech.bark_paper_making`)：该科技是后续节点「树皮纸」的直接前置。
- 森林管理 (`tech.forest_management`)：该科技是后续节点「森林管理」的直接前置。
- 蒸汽锯木 (`tech.steam_sawmilling`)：该科技是后续节点「蒸汽锯木」的直接前置。
- 矿坑用材 (`tech.merged_mine_timber`)：该科技是后续节点「矿坑用材」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 农耕社会 (`tech.agrarian_society`)

### 毛用畜牧 (`tech.wool_husbandry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wool_husbandry` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`)；工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

- 已发现信号「羊」（bio.sheep）

#### 效果摘要

解锁物资：羊毛；解锁建筑：羊毛棚；商品「畜牧产品」产量 +12%；牧场畜牧·寒害损失 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 羊毛 (`wool`)
- **建筑 / 生产方式：** 羊毛棚 (`wool_shed`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 毡制帐篷 (`felt_making_tent`)

#### 结构化内容效果

- **羊毛**（`good`）：`good.wool` → `production_access` `unlock` `1.0`；`existing_binding`
- **羊毛棚**（`building`）：`building.wool_shed` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- livestock\_products：`country.output.good.livestock_products_factor`：+12%
- cold\_stress\_loss：`country.climate.profile.pasture_livestock.cold_stress_loss_factor`：+8%
  - 效果机制：该科技提升商品 livestock\_products 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 羊毛毡制 (`tech.felt_making`)：该科技需要先掌握 「毛用畜牧」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 手工纺纱 (`tech.hand_spinning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hand_spinning` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 纤维捻制 (`tech.fiber_twisting`)：该科技需要先掌握 「纤维捻制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「韧皮纤维植物」（bio.bast\_fiber）
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「蚕」（bio.silkworm）
  - 已发现信号「棉花样本接触」（contact.cotton）
  - 已发现信号「亚麻样本接触」（contact.flax）
  - 已发现信号「韧皮纤维实物接触」（contact.bast\_fiber）

#### 效果摘要

解锁建筑：家庭纺织坊；商品「衣物」产量 +12%；制造部门产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 布料 (`cloth`)
- **建筑 / 生产方式：** 家庭纺织坊 (`cottage_weaving`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 宫廷裁缝坊 (`court_tailor`)；家庭织造棚 (`household_weaving_shelter`)；远洋造船厂 (`oceanic_shipyard`)；裁缝铺 (`tailor_shop`)

#### 结构化内容效果

- **布料**（`good`）：`good.cloth` → `production_access` `unlock` `1.0`；`existing_binding`
- **家庭纺织坊**（`building`）：`building.cottage_weaving` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- clothing：`country.output.good.clothing_factor`：+12%
- manufacturing：`country.output.manufacturing_factor`：+8%
  - 效果机制：该科技调整clothing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 织造 (`tech.weaving`)：该科技需要先掌握 「手工纺纱」。

#### 主题路线后继

- 织造 (`tech.weaving`)：该科技是后续节点「织造」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 羊毛毡制 (`tech.felt_making`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.felt_making` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`)；生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | \`starter.clothing\` |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 毛用畜牧 (`tech.wool_husbandry`)：该科技需要先掌握 「毛用畜牧」。

#### 发现启发（仅用于揭示）

- 已发现信号「羊」（bio.sheep）

#### 效果摘要

解锁建筑：毡制帐篷；寒冷损失 -8%；商品「羊毛」产量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 衣物 (`clothing`)
- **建筑 / 生产方式：** 毡制帐篷 (`felt_making_tent`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **衣物**（`good`）：`good.clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **毡制帐篷**（`building`）：`building.felt_making_tent` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cold\_stress：`country.climate.cold_stress_factor`：+8%
- wool：`country.output.good.wool_factor`：+12%
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技提升商品 wool 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 发酵保存 (`tech.fermentation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.fermentation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 炉火保存 (`tech.hearth_preservation`)：该科技需要先掌握 「炉火保存」。
- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「手制陶器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「留种实践突破」（breakthrough.seed\_saving）
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）
  - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）

#### 效果摘要

解锁物资：酒饮；解锁建筑：酿酒坊；「主食加工」系列建筑产出 +17.4%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 酒饮 (`beverages`)
- **建筑 / 生产方式：** 酿酒坊 (`brewery`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **酒饮**（`good`）：`good.beverages` → `production_access` `unlock` `1.0`；`existing_binding`
- **酿酒坊**（`building`）：`building.brewery` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- staple\_preparation：`country.output.family.staple_preparation_factor`：+17.4%
  - 效果机制：该科技调整staple\_preparation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 硝田制硝 (`tech.military.nitre_beds`)：该科技需要先掌握 「发酵保存」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 盐渍保存 (`tech.salt_preservation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.salt_preservation` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`)；资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 卤水采集 (`tech.brine_collection`)：该科技需要先掌握 「卤水采集」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「盐」（resource.salt）
  - 已发现信号「食盐与卤水贸易接触」（contact.salt）

#### 效果摘要

解锁物资：食盐；解锁建筑：盐场；盐滩·采掘产出 +17.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 食盐 (`salt`)
- **建筑 / 生产方式：** 盐场 (`salt_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 深井盐矿 (`industrial_salt_mine`)；综合食品厂 (`processed_food_plant`)；制皂工坊 (`soap_plant`)

#### 结构化内容效果

- **食盐**（`good`）：`good.salt` → `production_access` `unlock` `1.0`；`existing_binding`
- **盐场**（`building`）：`building.salt_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.terrain.salt_flat.extractive_factor`：+17.2%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 太阳蒸发制盐 (`tech.solar_evaporation`)：该科技需要先掌握 「盐渍保存」。

#### 主题路线后继

- 太阳蒸发制盐 (`tech.solar_evaporation`)：该科技是后续节点「太阳蒸发制盐」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 农耕社会 (`tech.agrarian_society`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.agrarian_society` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 15000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 全部路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.9%；农业部门产出 +4.4%；农本理念强度 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 9 项候选中的任意 4 项：
- 留种选育 (`tech.seed_selection`)
- 犁耕农业 (`tech.plough_agriculture`)
- 永久聚落 (`tech.permanent_settlements`)
- 铜锡配比与铸造 (`tech.bronze_casting`)
- 水田畦埂 (`tech.paddy_bunding`)
- 记事制度 (`tech.record_keeping`)
- 手工锯木 (`tech.timber_sawing`)
- 棉花园圃 (`tech.cotton_gardening`)
- 畜牧驯养 (`tech.animal_husbandry`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.9%
- agriculture：`country.output.agriculture_factor`：+4.4%
- agrarian：`country.ideology.school_strength_factor.agrarian`：+8%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agrarian。
  - 运行时消费者：`ideology_runtime_commands.cpp:110-113`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 采石与琢石 (`tech.stone_quarrying`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.stone_quarrying` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 8400 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`) |
| 开局能力标签 | 无 |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「山地」（landform.mountain）
  - 已发现信号「石料」（resource.stone）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

全国建设成本 -6%；山地·采掘产出 +12%

#### 机会成本

占用农耕时代的通用研究预算，延后同代的作物与灌溉锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.construction.cost_factor`：+6%
- extractive：`country.output.landform.mountain.extractive_factor`：+12%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 丘陵采石 (`tech.hill_stone_quarrying`)：该科技需要先掌握「采石与琢石」。

#### 主题路线后继

- 砌体建筑 (`tech.masonry`)：该科技是后续节点「砌体建筑」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 绿洲凿井 (`tech.oasis_well_digging`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oasis_well_digging` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 4600 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.water\_wind |
| 主要路线 | 水利 · 灌溉 (\`route.water.irrigation\`) |
| 全部路线 | 水利 · 灌溉 (\`route.water.irrigation\`)；生态 · 绿洲 (\`route.ecology.oasis\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握「自然观察」。

#### 发现启发（仅用于揭示）

- 已发现信号「绿洲」（landform.oasis）

#### 效果摘要

绿洲·农业产出 +20%；旱灾损失 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.oasis.agriculture_factor`：+20%
- drought\_loss：`country.climate.drought_loss_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 绿洲渠网 (`tech.oasis_aqueduct_network`)：该科技需要先掌握 「tech.oasis\_well\_digging」。

#### 主题路线后继

- 绿洲渠网 (`tech.oasis_aqueduct_network`)：该科技是后续节点「绿洲渠网」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 酿酒坊 (`app.brewery`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.brewery` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 发酵保存 (`tech.fermentation`)：该知识是此产业交汇自动生效的必要条件。
- 家庭土地占有 (`tech.household_landholding`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 酿酒坊 (`brewery`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 制砖厂 (`app.bricks_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.bricks_plant` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 木炭烧制 (`tech.charcoal_burning`)：该知识是此产业交汇自动生效的必要条件。
- 窑烧控制 (`tech.kiln_firing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 制砖厂 (`bricks_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家庭纺织坊 (`app.cottage_weaving`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.cottage_weaving` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 手工纺纱 (`tech.hand_spinning`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 野生韧皮采集 (`tech.wild_flax_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 家庭纺织坊 (`cottage_weaving`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 棉花园圃 (`app.cotton_garden`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.cotton_garden` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 棉花园圃 (`tech.cotton_gardening`)：该知识是此产业交汇自动生效的必要条件。
- 采集 (`tech.gathering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 棉花园圃 (`cotton_garden`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 毡制帐篷 (`app.felt_making_tent`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.felt_making_tent` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 羊毛毡制 (`tech.felt_making`)：该知识是此产业交汇自动生效的必要条件。
- 毛用畜牧 (`tech.wool_husbandry`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 毡制帐篷 (`felt_making_tent`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 菜蔬农场 (`app.fertile_soil_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.fertile_soil_collector` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 家庭土地占有 (`tech.household_landholding`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 菜蔬农场 (`fertile_soil_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 植物纤维农圃 (`app.household_flax_plot`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.household_flax_plot` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 采集 (`tech.gathering`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 植物纤维农圃 (`household_flax_plot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家庭织造棚 (`app.household_weaving_shelter`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.household_weaving_shelter` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 手工纺纱 (`tech.hand_spinning`)：该知识是此产业交汇自动生效的必要条件。
- 家庭生产 (`tech.household_production`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 家庭织造棚 (`household_weaving_shelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 药草园 (`app.medicinal_herb_garden`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.medicinal_herb_garden` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。
- 留种选育 (`tech.seed_selection`)：该知识是此产业交汇自动生效的必要条件。
- 野生药草采集 (`tech.wild_medicinal_herb_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 药草园 (`medicinal_herb_garden`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 垄作马铃薯田 (`app.potato_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.potato_collector` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。
- 垄作块茎 (`tech.ridge_tuber_cultivation`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 垄作马铃薯田 (`potato_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 书记学校 (`app.scribal_school`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.scribal_school` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 思考 (`tech.early_knowledge_institution`)：该知识是此产业交汇自动生效的必要条件。
- 手制陶器 (`tech.hand_pottery`)：该知识是此产业交汇自动生效的必要条件。
- 记事制度 (`tech.record_keeping`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 书记学校 (`scribal_school`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 主食厨房 (`app.staple_kitchen`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.staple_kitchen` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 火种控制 (`tech.fire_control`)：该知识是此产业交汇自动生效的必要条件。
- 谷物脱粒 (`tech.grain_threshing`)：该知识是此产业交汇自动生效的必要条件。
- 家庭土地占有 (`tech.household_landholding`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 主食厨房 (`staple_kitchen`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自给农庄 (`app.subsistence_farm`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.subsistence_farm` |
| 时代 | 农耕时代 (`agrarian`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 家庭土地占有 (`tech.household_landholding`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 自给农庄 (`subsistence_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-3"></a>
## 王国时代

共 59 项研究科技、11 项自动应用，科技研究成本范围 11000-36000；时代里程碑：王国体系 (`tech.kingdom_administration`)。

### 游牧放牧 (`tech.pastoralism`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.pastoralism` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`)；生态 · 草原 (\`route.ecology.steppe\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「牧场承载力」（resource.pasture）
  - 已发现信号「草原平原」（landform.steppe\_plain）
  - 已发现信号「干旱经验」（weather.drought）

#### 效果摘要

商品「畜牧产品」产量 +14%；牧场承载力耗用 -10%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- livestock\_products：`country.output.good.livestock_products_factor`：+14%
- use：`country.resource.pasture.use_factor`：+10%
  - 效果机制：该科技提升商品 livestock\_products 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 骑兵战术 (`tech.military.mounted_warfare`)：该科技需要先掌握 「游牧放牧」。

#### 主题路线后继

- 骑兵战术 (`tech.military.mounted_warfare`)：该科技是后续节点「骑兵战术」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 马匹驯化 (`tech.horse_domestication`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.horse_domestication` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 全部路线 | 生态 · 草原 (\`route.ecology.steppe\`)；动物 · 马匹 (\`route.animal.horse\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「马匹」（bio.horse）
  - 已发现信号「马匹贸易接触」（contact.horse）

#### 效果摘要

解锁物资：马匹；解锁建筑：马匹繁育营地；贸易速度 +10%；草地·农业产出 +10%；牧场承载力耗用 -6%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 马匹 (`horses`)
- **建筑 / 生产方式：** 马匹繁育营地 (`horse_breeding_camp`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 养马场 (`horse_breeder`)

#### 结构化内容效果

- **马匹**（`good`）：`good.horses` → `production_access` `unlock` `1.0`；`existing_binding`
- **马匹繁育营地**（`building`）：`building.horse_breeding_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+10%
- agriculture：`country.output.terrain.grassland.agriculture_factor`：+10%
- use：`country.resource.pasture.use_factor`：+6%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 战车战法 (`tech.military.chariot_warfare`)：该科技需要先掌握 「马匹驯化」。
- 草原牧用 (`tech.steppe_pasture_use`)：该科技需要先掌握 「马匹驯化」。
- 骑兵战术 (`tech.military.mounted_warfare`)：该科技需要先掌握 「马匹驯化」。
- 牧业网络 (`tech.pastoral_networks`)：该科技需要先掌握 「马匹驯化」。
- 重骑兵 (`tech.military.heavy_cavalry`)：该科技需要先掌握 「马匹驯化」。

#### 主题路线后继

- 战车战法 (`tech.military.chariot_warfare`)：该科技是后续节点「战车战法」的直接前置。
- 牧业网络 (`tech.pastoral_networks`)：该科技是后续节点「牧业网络」的直接前置。
- 骑兵战术 (`tech.military.mounted_warfare`)：该科技是后续节点「骑兵战术」的直接前置。
- 草原牧用 (`tech.steppe_pasture_use`)：该科技是后续节点「草原牧用」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 玉米选育 (`tech.maize_selection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.maize_selection` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生玉米采集 (`tech.wild_maize_collection`)：该科技需要先掌握 「野生玉米采集」。
- 玉米繁育 (`tech.maize_propagation`)：该科技需要先掌握 「玉米繁育」。

#### 发现启发（仅用于揭示）

- 已发现信号「玉米选育突破」（breakthrough.maize\_selection）

#### 效果摘要

商品「谷物」产量 +8.5%；旱作作物·热害损失 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- corn\_grain：`country.output.good.grain_factor`：+8.5%
- heat\_stress\_loss：`country.climate.profile.dryland_crop.heat_stress_loss_factor`：+8%
  - 效果机制：该科技调整corn\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱作农业 (`tech.dryland_farming`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.dryland_farming` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 全部路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 野生谷穗采集 (`tech.wild_wheat_collection`)：该科技需要先掌握 「野生谷穗采集」。
- 雨养小麦田 (`tech.rainfed_wheat_cultivation`)：该科技需要先掌握 「雨养小麦田」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「旱地承载力」（resource.arable\_land）
  - 已发现信号「干旱盆地」（landform.arid\_basin）
  - 已发现信号「干旱经验」（weather.drought）

#### 效果摘要

平原·农业产出 +18.5%；旱作作物·旱灾损失 -12%；商品「谷物」产量 +20%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.plain.agriculture_factor`：+18.5%
- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+12%
- dryland\_wheat\_field：`country.output.good.grain_factor`：+20%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整dryland\_wheat\_field\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 旱作保水 (`tech.dryland_water_retention`)：该科技需要先掌握 「旱作农业」。

#### 主题路线后继

- 旱作保水 (`tech.dryland_water_retention`)：该科技是后续节点「旱作保水」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 梯田农业 (`tech.terrace_farming`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.terrace_farming` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 全部路线 | 地理 · 高地 (\`route.geography.highland\`)；气候 · 洪水 (\`route.climate.flood\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 块茎保存 (`tech.tuber_storage`)：该科技需要先掌握 「块茎保存」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。
- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「山地」（landform.mountain）
  - 已发现信号「高原」（landform.high\_plateau）
  - 已发现信号「梯田维护突破」（breakthrough.terrace\_maintenance）

#### 效果摘要

解锁建筑：梯田农场；洪灾损失 -8%；高地作物·寒害损失 -12%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 马铃薯 (`potatoes`)
- **建筑 / 生产方式：** 梯田农场 (`terrace_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **马铃薯**（`good`）：`good.potatoes` → `production_access` `unlock` `1.0`；`existing_binding`
- **梯田农场**（`building`）：`building.terrace_farm` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- flood\_loss：`country.climate.flood_loss_factor`：+8%
- cold\_stress\_loss：`country.climate.profile.highland_crop.cold_stress_loss_factor`：+12%
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技需要先掌握 「梯田农业」。

#### 主题路线后继

- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技是后续节点「高地块茎农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 香料栽培 (`tech.spice_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.spice_cultivation` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 遮阴香料园 (`tech.spice_shade_gardening`)：该科技需要先掌握 「遮阴香料园」。
- 留种选育 (`tech.seed_selection`)：该科技需要先掌握 「留种选育」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「香料作物」（bio.spice）
  - 已发现信号「香料样本接触」（contact.spice）

#### 效果摘要

热带雨林·农业产出 +8.2%；商品「香料」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+8.2%
- 香料：`country.output.good.spices_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整spices（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 天文历法 (`tech.celestial_calendars`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.celestial_calendars` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 历法 (\`route.institution.calendar\`) |
| 全部路线 | 制度 · 历法 (\`route.institution.calendar\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「季风经验」（weather.monsoon）
  - 已发现信号「霜冻经验」（weather.frost）
  - 已发现信号「干旱经验」（weather.drought）
  - 已发现信号「河谷」（landform.river\_valley）
  - 已发现信号「干旱盆地」（landform.arid\_basin）
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「季风盆地」（landform.monsoon\_basin）
  - 已发现信号「人口规模 2500」（development.population.2500\_180d）

#### 效果摘要

工程领域研究效率 +8%；寒冷损失 -5%；热害损失 -5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- engineering\_efficiency：`country.research.engineering_efficiency`：+8%
- cold\_stress：`country.climate.cold_stress_factor`：+5%
- heat\_stress：`country.climate.heat_stress_factor`：+5%
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 文字 (`tech.writing`)：该科技需要先掌握 「天文历法」。
- 天文导航 (`tech.celestial_navigation`)：该科技需要先掌握 「天文历法」。
- 机械计时 (`tech.mechanical_timekeeping`)：该科技需要先掌握 「天文历法」。

#### 主题路线后继

- 机械计时 (`tech.mechanical_timekeeping`)：该科技是后续节点「机械计时」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱作保水 (`tech.dryland_water_retention`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.dryland_water_retention` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 全部路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 旱作农业 (`tech.dryland_farming`)：该科技需要先掌握 「旱作农业」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「雨养适应突破」（breakthrough.rainfed\_adaptation）
  - 已发现信号「黄土平原」（landform.loess\_plain）

#### 效果摘要

旱作作物·旱灾损失 -12%；旱地承载力耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+12%
- use：`country.resource.arable_land.use_factor`：+8%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 旱作小麦田 (`tech.dryland_wheat_cultivation`)：该科技需要先掌握 「旱作保水」。
- 集雨网络 (`tech.rainwater_catchment_grid`)：该科技需要先掌握 「旱作保水」。
- 旱生作物档案 (`tech.xeric_crop_archive`)：该科技需要先掌握「旱作保水」。

#### 主题路线后继

- 旱作小麦田 (`tech.dryland_wheat_cultivation`)：该科技是后续节点「旱作小麦田」的直接前置。
- 集雨网络 (`tech.rainwater_catchment_grid`)：该科技是后续节点「集雨网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 共同田协调 (`tech.communal_field_coordination`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.communal_field_coordination` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 社群 (\`route.institution.community\`) |
| 全部路线 | 制度 · 社群 (\`route.institution.community\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 家庭土地占有 (`tech.household_landholding`)：该科技需要先掌握 「家庭土地占有」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「人口规模 100」（development.population.100\_90d）
  - 已发现信号「旱地承载力」（resource.arable\_land）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 公共仓储 (`tech.public_storehouses`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.public_storehouses` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）
  - 已发现信号「河谷」（landform.river\_valley）
  - 已发现信号「留种实践突破」（breakthrough.seed\_saving）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

商品「熟制主食」产量 +12.4%；泛滥平原·农业产出 +6.6%；人口自然死亡率 -3.6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- prepared\_staples：`country.output.good.prepared_staples_factor`：+12.4%
- agriculture：`country.output.terrain.floodplain.agriculture_factor`：+6.6%
- death：`country.population.death_factor`：+3.6%
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 城市食物供应 (`tech.urban_food_supply`)：该科技需要先掌握 「公共仓储」。

#### 主题路线后继

- 城市食物供应 (`tech.urban_food_supply`)：该科技是后续节点「城市食物供应」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 雨养玉米田 (`tech.rainfed_maize_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rainfed_maize_cultivation` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 刀耕火种玉米 (`tech.swidden_maize_cultivation`)：该科技需要先掌握 「刀耕火种玉米」。
- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。

#### 发现启发（仅用于揭示）

- 已发现信号「雨养适应突破」（breakthrough.rainfed\_adaptation）

#### 效果摘要

商品「谷物」产量 +18.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- rainfed\_maize\_field：`country.output.good.grain_factor`：+18.5%
  - 效果机制：该科技调整rainfed\_maize\_field\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 退水玉米地 (`tech.flood_recession_maize`)：该科技需要先掌握 「雨养玉米田」。

#### 主题路线后继

- 退水玉米地 (`tech.flood_recession_maize`)：该科技是后续节点「退水玉米地」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 退水玉米地 (`tech.flood_recession_maize`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.flood_recession_maize` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`)；气候 · 洪水 (\`route.climate.flood\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 雨养玉米田 (`tech.rainfed_maize_cultivation`)：该科技需要先掌握 「雨养玉米田」。
- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「灌溉」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「洪泛平原」（landform.floodplain）
  - 已发现信号「洪水经验」（weather.major\_flood）

#### 效果摘要

商品「谷物」产量 +15%；泛滥平原·农业产出 +6.6%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- floodplain\_maize\_plot：`country.output.good.grain_factor`：+15%
- agriculture：`country.output.terrain.floodplain.agriculture_factor`：+6.6%
  - 效果机制：该科技调整floodplain\_maize\_plot\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 退水小麦地 (`tech.flood_recession_wheat`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.flood_recession_wheat` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`)；气候 · 洪水 (\`route.climate.flood\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 雨养小麦田 (`tech.rainfed_wheat_cultivation`)：该科技需要先掌握 「雨养小麦田」。
- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「灌溉」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「洪泛平原」（landform.floodplain）
  - 已发现信号「洪水经验」（weather.major\_flood）

#### 效果摘要

泛滥平原·农业产出 +6.6%；商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.floodplain.agriculture_factor`：+6.6%
- 谷物：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 旱作小麦田 (`tech.dryland_wheat_cultivation`)：该科技需要先掌握 「退水小麦地」。

#### 主题路线后继

- 旱作小麦田 (`tech.dryland_wheat_cultivation`)：该科技是后续节点「旱作小麦田」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱作小麦田 (`tech.dryland_wheat_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.dryland_wheat_cultivation` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`)；气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 退水小麦地 (`tech.flood_recession_wheat`)：该科技需要先掌握 「退水小麦地」。
- 旱作保水 (`tech.dryland_water_retention`)：该科技需要先掌握 「旱作保水」。

#### 发现启发（仅用于揭示）

- 已发现信号「黄土平原」（landform.loess\_plain）

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 谷物：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 商队水权 (`tech.caravan_water_rights`)：该科技需要先掌握 「旱作小麦田」。
- 旱作耕地 (`tech.dryland_cropland`)：该科技需要先掌握「旱作小麦田」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 稻田水位控制 (`tech.rice_water_control`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rice_water_control` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 湿地稻园 (`tech.wetland_rice_gardening`)：该科技需要先掌握 「湿地稻园」。
- 芦苇收割 (`tech.reed_harvesting`)：该科技需要先掌握 「芦苇收割」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河谷」（landform.river\_valley）
  - 已发现信号「洪水经验」（weather.major\_flood）
  - 已发现信号「季风盆地」（landform.monsoon\_basin）

#### 效果摘要

水田作物·洪灾损失 -10%；商品「稻米」产量 +23%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 佃作水田 (`tenant_paddy`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- flood\_loss：`country.climate.profile.paddy_crop.flood_loss_factor`：+10%
- bunded\_rice\_field：`country.output.good.rice_grain_factor`：+23%
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整bunded\_rice\_field\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 圩田稻作 (`tech.polder_paddy`)：该科技需要先掌握 「稻田水位控制」。

#### 主题路线后继

- 圩田稻作 (`tech.polder_paddy`)：该科技是后续节点「圩田稻作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 水田稻作 (`tech.rice_paddy_cultivation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rice_paddy_cultivation` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | applied\_method |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 湿地稻园 (`tech.wetland_rice_gardening`)：该科技需要先掌握 「湿地稻园」。
- 水田畦埂 (`tech.paddy_bunding`)：该科技需要先掌握 「水田畦埂」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「水田承载力」（resource.paddy\_land）
  - 已发现信号「三角洲」（landform.delta）
  - 已发现信号「季风盆地」（landform.monsoon\_basin）

#### 效果摘要

可利用资源：水田承载力；商品「稻米」产量 +14.2%；水田承载力耗用 -10%；农本理念强度 +15%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 水田承载力 (`paddy_land`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 自动化稻作农场 (`method_rice_collector_r10`)

#### 结构化内容效果

- **水田承载力**（`resource`）：`resource.paddy_land` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- rice\_grain：`country.output.good.rice_grain_factor`：+14.2%
- use：`country.resource.paddy_land.use_factor`：+10%
- agrarian：`country.ideology.school_strength_factor.agrarian`：+15%
  - 效果机制：该科技调整rice\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整agrarian。
  - 运行时消费者：`ideology_runtime_commands.cpp:110-113`

#### 被以下科技作为硬前置

- 佃作水田 (`tech.tenant_paddy_management`)：该科技需要先掌握 「水田稻作」。

#### 主题路线后继

- 佃作水田 (`tech.tenant_paddy_management`)：该科技是后续节点「佃作水田」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 防霜窖藏 (`tech.frost_protected_storage`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.frost_protected_storage` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`)；气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 垄作块茎 (`tech.ridge_tuber_cultivation`)：该科技需要先掌握 「垄作块茎」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「霜冻经验」（weather.frost）
  - 已发现信号「冻融经验」（weather.freeze\_thaw）

#### 效果摘要

旱作作物·寒害损失 -10%；商品「熟制主食」产量 +12.4%；「主食加工」系列建筑产出 +17.4%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cold\_stress\_loss：`country.climate.profile.dryland_crop.cold_stress_loss_factor`：+10%
- prepared\_staples：`country.output.good.prepared_staples_factor`：+12.4%
- staple\_preparation：`country.output.family.staple_preparation_factor`：+17.4%
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整staple\_preparation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高地块茎农业 (`tech.highland_tuber_farming`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.highland_tuber_farming` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 作物 · 块茎作物 (\`route.crop.tuber\`) |
| 全部路线 | 作物 · 块茎作物 (\`route.crop.tuber\`)；地理 · 高地 (\`route.geography.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 垄作块茎 (`tech.ridge_tuber_cultivation`)：该科技需要先掌握 「垄作块茎」。
- 梯田农业 (`tech.terrace_farming`)：该科技需要先掌握 「梯田农业」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「高原」（landform.high\_plateau）
  - 已发现信号「梯田维护突破」（breakthrough.terrace\_maintenance）

#### 效果摘要

解锁建筑：冷凉高地块茎田；高原·农业产出 +21.4%；山地·农业产出 +40%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 马铃薯 (`potatoes`)
- **建筑 / 生产方式：** 冷凉高地块茎田 (`highland_tuber_plot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 高地精准块茎农业 (`method_highland_precision_agriculture`)

#### 结构化内容效果

- **马铃薯**（`good`）：`good.potatoes` → `production_access` `unlock` `1.0`；`existing_binding`
- **冷凉高地块茎田**（`building`）：`building.highland_tuber_plot` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.landform.plateau.agriculture_factor`：+21.4%
- agriculture：`country.output.landform.mountain.agriculture_factor`：+40%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 高原作物档案 (`tech.highland_crop_archive`)：该科技需要先掌握「高地块茎农业」。
- 山地灌溉 (`tech.mountain_irrigation`)：该科技需要先掌握 「高地块茎农业」。
- 梯田机械化 (`tech.terrace_mechanization`)：该科技需要先掌握 「高地块茎农业」。

#### 主题路线后继

- 山地灌溉 (`tech.mountain_irrigation`)：该科技是后续节点「山地灌溉」的直接前置。
- 梯田机械化 (`tech.terrace_mechanization`)：该科技是后续节点「梯田机械化」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 织造 (`tech.weaving`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.weaving` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 手工纺纱 (`tech.hand_spinning`)：该科技需要先掌握 「手工纺纱」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「韧皮纤维植物」（bio.bast\_fiber）
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「蚕」（bio.silkworm）
  - 已发现信号「棉花样本接触」（contact.cotton）
  - 已发现信号「亚麻样本接触」（contact.flax）
  - 已发现信号「韧皮纤维实物接触」（contact.bast\_fiber）
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）

#### 效果摘要

「织布」系列建筑产出 +15%；商品「布料」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 家具厂 (`furniture_plant`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cloth\_weaving：`country.output.family.cloth_weaving_factor`：+15%
- 布料：`country.output.good.cloth_factor`：+8%
  - 效果机制：该科技调整cloth\_weaving\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整cloth（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 植物纤维抄纸 (`tech.plant_fiber_papermaking`)：该科技需要先掌握 「织造」。
- 行业组织 (`tech.guild_organization`)：该科技需要先掌握 「织造」。
- 纺织机械 (`tech.textile_machinery`)：该科技需要先掌握 「织造」。

#### 主题路线后继

- 植物纤维抄纸 (`tech.plant_fiber_papermaking`)：该科技是后续节点「植物纤维抄纸」的直接前置。
- 纺织机械 (`tech.textile_machinery`)：该科技是后续节点「纺织机械」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 乳品加工 (`tech.dairy_processing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.dairy_processing` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「牛」（bio.cattle）
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「山羊」（bio.goat）

#### 效果摘要

商品「畜牧产品」产量 +10%；人口自然死亡率 -3%；商品「加工食品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- livestock\_products：`country.output.good.livestock_products_factor`：+10%
- death：`country.population.death_factor`：+3%
- 加工食品：`country.output.good.processed_food_factor`：+8%
  - 效果机制：该科技提升商品 livestock\_products 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整processed\_food（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 皮革鞣制 (`tech.hide_tanning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hide_tanning` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 野生动物 (\`route.ecology.game\`) |
| 全部路线 | 生态 · 野生动物 (\`route.ecology.game\`)；工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 生皮刮制 (`tech.hide_scraping`)：该科技需要先掌握 「生皮刮制」。
- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「木炭烧制」。
- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「手制陶器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「野生动物」（resource.wild\_game）
  - 已发现信号「牧场承载力」（resource.pasture）
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）

#### 效果摘要

解锁物资：皮革；解锁建筑：制革工坊；制造部门产出 +19.2%；商品「传统甲胄」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 皮革 (`leather`)
- **建筑 / 生产方式：** 制革工坊 (`tannery`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 制革厂 (`leather_plant`)

#### 结构化内容效果

- **皮革**（`good`）：`good.leather` → `production_access` `unlock` `1.0`；`existing_binding`
- **制革工坊**（`building`）：`building.tannery` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+19.2%
- 传统甲胄：`country.output.good.iron_armor_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整iron\_armor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 皮纸制作 (`tech.parchment_making`)：该科技需要先掌握 「皮革鞣制」。
- 骑兵战术 (`tech.military.mounted_warfare`)：该科技需要先掌握 「皮革鞣制」。

#### 主题路线后继

- 皮纸制作 (`tech.parchment_making`)：该科技是后续节点「皮纸制作」的直接前置。
- 骑兵战术 (`tech.military.mounted_warfare`)：该科技是后续节点「骑兵战术」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 屠宰分割 (`tech.meat_processing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.meat_processing` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「野生动物」（resource.wild\_game）
  - 已发现信号「猪」（bio.pig）
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）

#### 效果摘要

解锁建筑：屠宰场

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 食用油 (`edible_oil`)；肉类 (`meat`)；生皮 (`raw_hide`)
- **建筑 / 生产方式：** 屠宰场 (`slaughterhouse`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 工业屠宰场 (`mechanized_slaughterhouse`)

#### 结构化内容效果

- **食用油**（`good`）：`good.edible_oil` → `production_access` `unlock` `1.0`；`existing_binding`
- **肉类**（`good`）：`good.meat` → `production_access` `unlock` `1.0`；`existing_binding`
- **生皮**（`good`）：`good.raw_hide` → `production_access` `unlock` `1.0`；`existing_binding`
- **屠宰场**（`building`）：`building.slaughterhouse` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 谷物烘焙 (`tech.grain_baking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.grain_baking` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`)；制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 雨养小麦田 (`tech.rainfed_wheat_cultivation`)：该科技需要先掌握 「雨养小麦田」。
- 谷物脱粒 (`tech.grain_threshing`)：该科技需要先掌握 「谷物脱粒」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「人口规模 100」（development.population.100\_90d）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

商品「谷物」产量 +10.9%；商品「熟制主食」产量 +25%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- wheat\_grain：`country.output.good.grain_factor`：+10.9%
- bakery：`country.output.good.prepared_staples_factor`：+25%
  - 效果机制：该科技调整wheat\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整bakery\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 早期玻璃烧制 (`tech.early_glassmaking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.early_glassmaking` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`)；能源 · 火 (\`route.energy.fire\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 窑烧控制 (`tech.kiln_firing`)：该科技需要先掌握 「窑烧控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「硅砂」（resource.silica\_sand）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）
  - 已发现信号「火山」（landform.volcanic）

#### 效果摘要

解锁物资：玻璃；解锁建筑：玻璃窑；制造部门产出 +17.1%；商品「原石」产量 +6%；商品「日用器皿」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 玻璃 (`glass`)
- **建筑 / 生产方式：** 玻璃窑 (`classical_glass_kiln`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 建筑构件厂 (`construction_components_plant`)；玻璃厂 (`glass_plant`)；现代日用器皿厂 (`glassware_factory`)；远洋造船厂 (`oceanic_shipyard`)

#### 结构化内容效果

- **玻璃**（`good`）：`good.glass` → `production_access` `unlock` `1.0`；`existing_binding`
- **玻璃窑**（`building`）：`building.classical_glass_kiln` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+17.1%
- 原石：`country.output.good.raw_stone_factor`：+6%
- 日用器皿：`country.output.good.pottery_factor`：+6%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整pottery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 分子生物学 (`tech.molecular_biology`)：该科技需要先掌握 「早期玻璃烧制」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 商品货币与集市 (`tech.commodity_money`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.commodity_money` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；贸易 · 交流 (\`route.trade.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 早期贸易 (`tech.early_trade`)：该科技需要先掌握 「早期贸易」。
- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握 「永久聚落」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「活跃产业规模 4」（development.buildings.active\_4\_180d）

#### 效果摘要

国内贸易容量 +12%；贸易速度 +6%

#### 机会成本

占用社会研究预算，推迟专业生产路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+12%
- speed：`country.trade.speed_factor`：+6%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 货币 (`tech.currency`)：该科技需要先掌握 「商品货币与集市」。

#### 主题路线后继

- 货币 (`tech.currency`)：该科技是后续节点「货币」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 铜矿井开采 (`tech.copper_mine_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.copper_mine_engineering` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 全部路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然铜辨识 (`tech.natural_copper_identification`)：该科技需要先掌握 「自然铜辨识」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铜矿」（resource.copper\_ore）
  - 已发现信号「山地」（landform.mountain）

#### 效果摘要

商品「白银」产量 +8%

#### 机会成本

自然铜辨识与打制石器汇合后，才能把矿物观察转化为铜矿开采。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 土法炼铜炉 (`early_copper_smelter`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 白银：`country.output.good.silver_factor`：+8%
  - 效果机制：该科技调整silver（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 木炭坩埚炼铜 (`tech.copper_metallurgy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.copper_metallurgy` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 全部路线 | 资源 · 铜 (\`route.resource.copper\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「木炭烧制」。
- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「手制陶器」。

#### 发现启发（仅用于揭示）

- 已发现信号「金属加工突破」（breakthrough.metalworking）

#### 效果摘要

解锁建筑：土法炼铜炉；铜矿耗用 -10%；「采铜」系列建筑产出 +20%；建筑「铜矿」产出 -3%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铜 (`copper`)
- **建筑 / 生产方式：** 土法炼铜炉 (`early_copper_smelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **铜**（`good`）：`good.copper` → `production_access` `unlock` `1.0`；`existing_binding`
- **土法炼铜炉**（`building`）：`building.early_copper_smelter` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.copper_ore.use_factor`：+10%
- copper\_extraction：`country.output.family.copper_extraction_factor`：+20%
- copper\_ore\_collector：`country.output.building.copper_ore_collector_factor`：+3%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整copper\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整copper\_ore\_collector\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 太阳蒸发制盐 (`tech.solar_evaporation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.solar_evaporation` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`)；资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 盐渍保存 (`tech.salt_preservation`)：该科技需要先掌握 「盐渍保存」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「盐」（resource.salt）
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「干旱盆地」（landform.arid\_basin）
  - 已发现信号「热浪经验」（weather.heatwave）

#### 效果摘要

「制盐」系列建筑产出 +20%；商品「食盐」产量 +8%

#### 机会成本

多条知识路线汇合为一个可见应用节点，避免建筑条件隐式叠加。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- salt\_extraction：`country.output.family.salt_extraction_factor`：+20%
- 食盐：`country.output.good.salt_factor`：+8%
  - 效果机制：该科技调整salt\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整salt（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 文字 (`tech.writing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.writing` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 文字 (\`route.institution.writing\`) |
| 全部路线 | 制度 · 文字 (\`route.institution.writing\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 天文历法 (`tech.celestial_calendars`)：该科技需要先掌握 「天文历法」。
- 采集 (`tech.gathering`)：该科技需要先掌握 「采集」。

#### 发现启发（仅用于揭示）

- 已发现信号「人口规模 500」（development.population.500\_90d）

#### 效果摘要

知识部门产出 +14%；「研究机构」系列建筑产出 +12%；商品「典籍印刷品」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- knowledge：`country.output.knowledge_factor`：+14%
- research\_institution：`country.output.family.research_institution_factor`：+12%
- 典籍印刷品：`country.output.good.printed_materials_factor`：+8%
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整research\_institution\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整printed\_materials（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握 「文字」。
- 学术机构 (`tech.scholarly_academies`)：该科技需要先掌握 「文字」。
- 植物纤维抄纸 (`tech.plant_fiber_papermaking`)：该科技需要先掌握 「文字」。
- 树皮纸 (`tech.bark_paper_making`)：该科技需要先掌握 「文字」。
- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「文字」。
- 自然哲学 (`tech.natural_philosophy`)：该科技需要先掌握 「文字」。
- 皮纸制作 (`tech.parchment_making`)：该科技需要先掌握 「文字」。
- 木版印刷 (`tech.woodblock_printing`)：该科技需要先掌握 「文字」。
- 地图学 (`tech.cartography`)：该科技需要先掌握 「文字」。

#### 主题路线后继

- 学术机构 (`tech.scholarly_academies`)：该科技是后续节点「学术机构」的直接前置。
- 木版印刷 (`tech.woodblock_printing`)：该科技是后续节点「木版印刷」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 砌体建筑 (`tech.masonry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.masonry` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`)；材料 · 黏土 (\`route.material.clay\`) |
| 开局能力标签 | 无 |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。
- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握「永久聚落」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 2」（development.settlement.tier\_2\_180d）
  - 已发现信号「石灰岩」（resource.limestone）
  - 已发现信号「石料」（resource.stone）

#### 效果摘要

解锁建筑：黏土坑、石砌城墙；全国建设成本 -8%；全国建设耗时 -8%；商品「原石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 黏土 (`clay`)
- **建筑 / 生产方式：** 黏土坑 (`clay_collector`)；石砌城墙 (`stone_walls`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **黏土**（`good`）：`good.clay` → `production_access` `unlock` `1.0`；`existing_binding`
- **黏土坑**（`building`）：`building.clay_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **石砌城墙**（`building`）：`building.stone_walls` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cost：`country.construction.cost_factor`：+8%
- time：`country.construction.time_factor`：+8%
- 原石：`country.output.good.raw_stone_factor`：+8%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 道路工程 (`tech.road_engineering`)：该科技需要先掌握 「砌体建筑」。
- 运河工程 (`tech.canal_engineering`)：该科技需要先掌握 「砌体建筑」。
- 城市水务 (`tech.urban_waterworks`)：该科技需要先掌握 「砌体建筑」。
- 煤矿平硐 (`tech.coal_adit_mining`)：该科技需要先掌握 「砌体建筑」。
- 攻城术 (`tech.military.siegecraft`)：该科技需要先掌握 「砌体建筑」。
- 棱堡 (`tech.military.star_forts`)：该科技需要先掌握 「砌体建筑」。

#### 主题路线后继

- 攻城术 (`tech.military.siegecraft`)：该科技是后续节点「攻城术」的直接前置。
- 棱堡 (`tech.military.star_forts`)：该科技是后续节点「棱堡」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 度量衡 (`tech.weights_and_measures`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.weights_and_measures` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。
- 早期贸易 (`tech.early_trade`)：该科技需要先掌握「早期贸易」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）
  - 已发现信号「活跃产业规模 4」（development.buildings.active\_4\_180d）

#### 效果摘要

商品「铜工具」产量 +6%；商品「黄金」产量 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 铜工具：`country.output.good.copper_tools_factor`：+6%
- 黄金：`country.output.good.gold_factor`：+6%
  - 效果机制：该科技调整copper\_tools（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整gold（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 货币 (`tech.currency`)：该科技需要先掌握 「度量衡」。
- 地图学 (`tech.cartography`)：该科技需要先掌握 「度量衡」。
- 机械计时 (`tech.mechanical_timekeeping`)：该科技需要先掌握「度量衡」。
- 精密测量 (`tech.precision_measurement`)：该科技需要先掌握 「度量衡」。
- 土地测量 (`tech.land_surveying`)：该科技需要先掌握 「度量衡」。

#### 主题路线后继

- 土地测量 (`tech.land_surveying`)：该科技是后续节点「土地测量」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 市场制度 (`tech.market_institutions`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.market_institutions` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 早期贸易 (`tech.early_trade`)：该科技需要先掌握 「早期贸易」。
- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「活跃产业规模 4」（development.buildings.active\_4\_180d）
  - 已发现信号「人口规模 500」（development.population.500\_90d）

#### 效果摘要

国内贸易容量 +14%；贸易速度 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+14%
- speed：`country.trade.speed_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 行业组织 (`tech.guild_organization`)：该科技需要先掌握 「市场制度」。
- 汇票与票据 (`tech.bills_of_exchange`)：该科技需要先掌握 「市场制度」。
- 草原商道 (`tech.steppe_caravan_corridor`)：该科技需要先掌握 「市场制度」。
- 商业网络 (`tech.mercantile_networks`)：该科技需要先掌握 「市场制度」。
- 绿洲驿站 (`tech.oasis_caravan_junction`)：该科技需要先掌握 「市场制度」。
- 出口工业 (`tech.export_led_industry`)：该科技需要先掌握 「市场制度」。
- 港口腹地 (`tech.port_hinterland_grid`)：该科技需要先掌握 「市场制度」。

#### 主题路线后继

- 汇票与票据 (`tech.bills_of_exchange`)：该科技是后续节点「汇票与票据」的直接前置。
- 商业网络 (`tech.mercantile_networks`)：该科技是后续节点「商业网络」的直接前置。
- 绿洲驿站 (`tech.oasis_caravan_junction`)：该科技是后续节点「绿洲驿站」的直接前置。
- 港口腹地 (`tech.port_hinterland_grid`)：该科技是后续节点「港口腹地」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 货币 (`tech.currency`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.currency` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 商品货币与集市 (`tech.commodity_money`)：该科技需要先掌握 「商品货币与集市」。
- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握 「度量衡」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「金矿」（resource.gold\_ore）
  - 已发现信号「银矿」（resource.silver\_ore）
  - 已发现信号「活跃产业规模 4」（development.buildings.active\_4\_180d）

#### 效果摘要

解锁物资：珠宝；解锁建筑：金银器工坊；国内贸易容量 +16%；贸易速度 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 珠宝 (`jewelry`)
- **建筑 / 生产方式：** 金银器工坊 (`goldsmith_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **珠宝**（`good`）：`good.jewelry` → `production_access` `unlock` `1.0`；`existing_binding`
- **金银器工坊**（`building`）：`building.goldsmith_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+16%
- speed：`country.trade.speed_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 汇票与票据 (`tech.bills_of_exchange`)：该科技需要先掌握 「货币」。
- 商业网络 (`tech.mercantile_networks`)：该科技需要先掌握 「货币」。

#### 主题路线后继

- 汇票与票据 (`tech.bills_of_exchange`)：该科技是后续节点「汇票与票据」的直接前置。
- 商业网络 (`tech.mercantile_networks`)：该科技是后续节点「商业网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 道路工程 (`tech.road_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.road_engineering` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 地理 · 内陆 (\`route.geography.inland\`) |
| 全部路线 | 地理 · 内陆 (\`route.geography.inland\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握 「永久聚落」。
- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「砌体建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 2」（development.settlement.tier\_2\_180d）
  - 已发现信号「连续湿季经验」（weather.prolonged\_wet\_season）
  - 已发现信号「活跃产业规模 4」（development.buildings.active\_4\_180d）

#### 效果摘要

解锁物资：建筑构件；解锁建筑：石作工场；国内贸易容量 +16%；贸易速度 +15%；全国建设耗时 -6%；district\_radius\_bonus +3500%；商品「原木」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 建筑构件 (`construction_components`)
- **建筑 / 生产方式：** 石作工场 (`classical_masonry_yard`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **建筑构件**（`good`）：`good.construction_components` → `production_access` `unlock` `1.0`；`existing_binding`
- **石作工场**（`building`）：`building.classical_masonry_yard` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+16%
- speed：`country.trade.speed_factor`：+15%
- time：`country.construction.time_factor`：+6%
- district\_radius\_bonus：`country.admin.district_radius_bonus`：+3500%
- 原木：`country.output.good.logs_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技提升行政区划辐射半径。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`
  - 效果机制：该科技调整logs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 水力机械 (`tech.water_power`)：该科技需要先掌握 「道路工程」。
- 风力机械 (`tech.wind_power`)：该科技需要先掌握「道路工程」。
- 区域粮仓 (`tech.regional_granaries`)：该科技需要先掌握 「道路工程」。
- 军道 (`tech.military.military_roads`)：该科技需要先掌握 「道路工程」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 近海运兵 (`tech.military.coastal_transport`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.coastal_transport` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 制度 · 远洋 (\`route.institution.ocean\`) |
| 全部路线 | 制度 · 远洋 (\`route.institution.ocean\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 独木舟与桨舟 (`tech.fishing_boats`)：该科技需要先掌握 「独木舟与桨舟」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「河谷」（landform.river\_valley）

#### 效果摘要

开启航道：浅海运输走廊；开放能力：水路通行与沿岸登陆

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **浅海运输走廊**（`runtime`）：`NativeEconomyRuntime.water_capability` → `shallow_sea_corridor` `unlock` `1.0`；`runtime_consumed`
- **水路通行与沿岸登陆**（`runtime`）：`MilitaryCatalog.water_shallow_bit` → `coastal_embarkation` `unlock` `1.0`；`runtime_consumed`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 远洋运兵 (`tech.military.naval_transport`)：该科技需要先掌握 「近海运兵」。

#### 主题路线后继

- 远洋运兵 (`tech.military.naval_transport`)：该科技是后续节点「远洋运兵」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 轮作 (`tech.crop_rotation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.crop_rotation` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 留种选育 (`tech.seed_selection`)：该科技需要先掌握 「留种选育」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）
  - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

解锁物资：肥料；解锁建筑：堆肥场、榨油坊；肥沃土壤耗用 -4%；旱作作物·旱灾损失 -6.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 食用油 (`edible_oil`)；肥料 (`fertilizer`)
- **建筑 / 生产方式：** 堆肥场 (`composting_yard`)；榨油坊 (`edible_oil_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **食用油**（`good`）：`good.edible_oil` → `production_access` `unlock` `1.0`；`existing_binding`
- **肥料**（`good`）：`good.fertilizer` → `production_access` `unlock` `1.0`；`existing_binding`
- **堆肥场**（`building`）：`building.composting_yard` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **榨油坊**（`building`）：`building.edible_oil_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.fertile_soil.use_factor`：+4%
- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+6.5%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 集约轮作 (`tech.intensive_crop_rotation`)：该科技需要先掌握 「轮作」。

#### 主题路线后继

- 集约轮作 (`tech.intensive_crop_rotation`)：该科技是后续节点「集约轮作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 学术机构 (`tech.scholarly_academies`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.scholarly_academies` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 全部路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识产出规模 100」（development.output.knowledge.100\_180d）

#### 效果摘要

「研究机构」系列建筑产出 +14%；科学领域研究效率 +10%；商品「科技值」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- research\_institution：`country.output.family.research_institution_factor`：+14%
- science\_efficiency：`country.research.science_efficiency`：+10%
- 科技值：`country.output.good.technology_points_factor`：+8%
  - 效果机制：该科技调整research\_institution\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整technology\_points（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 手稿文化 (`tech.manuscript_culture`)：该科技需要先掌握 「学术机构」。
- 特许大学 (`tech.chartered_universities`)：该科技需要先掌握 「学术机构」。
- 经院研究法 (`tech.scholastic_method`)：该科技需要先掌握 「学术机构」。

#### 主题路线后继

- 手稿文化 (`tech.manuscript_culture`)：该科技是后续节点「手稿文化」的直接前置。
- 经院研究法 (`tech.scholastic_method`)：该科技是后续节点「经院研究法」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 植物纤维抄纸 (`tech.plant_fiber_papermaking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.plant_fiber_papermaking` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 制度 · 文字 (\`route.institution.writing\`) |
| 全部路线 | 制度 · 文字 (\`route.institution.writing\`)；材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 织造 (`tech.weaving`)：该科技需要先掌握 「织造」。
- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「韧皮纤维植物」（bio.bast\_fiber）
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「芦苇」（bio.reed）
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「韧皮纤维实物接触」（contact.bast\_fiber）
  - 已发现信号「亚麻样本接触」（contact.flax）
  - 已发现信号「棉花样本接触」（contact.cotton）
  - 已发现信号「知识产出规模 100」（development.output.knowledge.100\_180d）

#### 效果摘要

「造纸」系列建筑产出 +13.6%；商品「纸张」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 造纸厂 (`paper_plant`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- paper\_making：`country.output.family.paper_making_factor`：+13.6%
- 纸张：`country.output.good.paper_factor`：+8%
  - 效果机制：该科技调整paper\_making\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整paper（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 破布纸 (`tech.rag_paper_making`)：该科技需要先掌握 「植物纤维抄纸」。
- 木版印刷 (`tech.woodblock_printing`)：该科技需要先掌握 「植物纤维抄纸」。

#### 主题路线后继

- 破布纸 (`tech.rag_paper_making`)：该科技是后续节点「破布纸」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 树皮纸 (`tech.bark_paper_making`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.bark_paper_making` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`)；制度 · 文字 (\`route.institution.writing\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「手工锯木」。
- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「知识产出规模 100」（development.output.knowledge.100\_180d）

#### 效果摘要

解锁物资：纸张；解锁建筑：树皮纸工坊；研究成本 -6%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 纸张 (`paper`)
- **建筑 / 生产方式：** 树皮纸工坊 (`bark_paper_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **纸张**（`good`）：`good.paper` → `production_access` `unlock` `1.0`；`existing_binding`
- **树皮纸工坊**（`building`）：`building.bark_paper_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cost：`country.research.cost_factor`：+6%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 官僚行政 (`tech.state_bureaucracy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.state_bureaucracy` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「人口规模 2500」（development.population.2500\_180d）
  - 已发现信号「多聚落体系」（development.settlements.tier\_2\_count\_2\_180d）

#### 效果摘要

社会领域研究效率 +9.2%；全国建设耗时 -4%；district\_limit\_bonus +200%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
- time：`country.construction.time_factor`：+4%
- district\_limit\_bonus：`country.admin.district_limit_bonus`：+200%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技提升行政区划数量上限。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`

#### 被以下科技作为硬前置

- 常备军 (`tech.military.standing_army`)：该科技需要先掌握 「官僚行政」。
- 庄园核算 (`tech.estate_accounting`)：该科技需要先掌握 「官僚行政」。
- 特许大学 (`tech.chartered_universities`)：该科技需要先掌握 「官僚行政」。
- 城市卫生 (`tech.urban_sanitation`)：该科技需要先掌握 「官僚行政」。
- 公共教育 (`tech.public_education`)：该科技需要先掌握 「官僚行政」。
- 国营企业 (`tech.state_enterprises`)：该科技需要先掌握 「官僚行政」。

#### 主题路线后继

- 特许大学 (`tech.chartered_universities`)：该科技是后续节点「特许大学」的直接前置。
- 公共教育 (`tech.public_education`)：该科技是后续节点「公共教育」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 习惯佃作 (`tech.customary_tenancy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.customary_tenancy` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 家庭土地占有 (`tech.household_landholding`)：该科技需要先掌握 「家庭土地占有」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「旱地承载力」（resource.arable\_land）
  - 已发现信号「人口规模 500」（development.population.500\_90d）

#### 效果摘要

商品「棉花」产量 +6%；商品「药材」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 棉花：`country.output.good.cotton_fiber_factor`：+6%
- 药材：`country.output.good.medicinal_herbs_factor`：+6%
  - 效果机制：该科技调整cotton\_fiber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整medicinal\_herbs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 佃作谷物 (`tech.tenant_cereal_farming`)：该科技需要先掌握 「习惯佃作」。
- 佃作水田 (`tech.tenant_paddy_management`)：该科技需要先掌握 「习惯佃作」。
- 分成租佃 (`tech.sharecropping`)：该科技需要先掌握 「习惯佃作」。
- 商业租佃 (`tech.commercial_tenancy`)：该科技需要先掌握 「习惯佃作」。
- 土地改革 (`tech.land_reform`)：该科技需要先掌握 「习惯佃作」。

#### 主题路线后继

- 分成租佃 (`tech.sharecropping`)：该科技是后续节点「分成租佃」的直接前置。
- 商业租佃 (`tech.commercial_tenancy`)：该科技是后续节点「商业租佃」的直接前置。
- 土地改革 (`tech.land_reform`)：该科技是后续节点「土地改革」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 佃作谷物 (`tech.tenant_cereal_farming`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tenant_cereal_farming` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 习惯佃作 (`tech.customary_tenancy`)：该科技需要先掌握 「习惯佃作」。
- 雨养田体系 (`tech.rainfed_field_system`)：该科技需要先掌握 「雨养田体系」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「旱地承载力」（resource.arable\_land）
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）

#### 效果摘要

农业部门产出 +4.4%；商品「马铃薯」产量 +6%；商品「谷物」产量 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+4.4%
- 马铃薯：`country.output.good.potatoes_factor`：+6%
- 谷物：`country.output.good.grain_factor`：+6%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整potatoes（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 佃作水田 (`tech.tenant_paddy_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tenant_paddy_management` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`)；制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 水田稻作 (`tech.rice_paddy_cultivation`)：该科技需要先掌握 「水田稻作」。
- 习惯佃作 (`tech.customary_tenancy`)：该科技需要先掌握 「习惯佃作」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「水田承载力」（resource.paddy\_land）
  - 已发现信号「三角洲」（landform.delta）

#### 效果摘要

解锁建筑：佃作水田；建筑「佃作水田」产出 +16%；佃农满意度 +1%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 稻米 (`rice_grain`)
- **建筑 / 生产方式：** 佃作水田 (`tenant_paddy`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **稻米**（`good`）：`good.rice_grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **佃作水田**（`building`）：`building.tenant_paddy` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- tenant\_paddy：`country.output.building.tenant_paddy_factor`：+16%
- satisfaction\_bp：`economy.profession.tenant_farmer.satisfaction_bp`：+10000%
  - 效果机制：该科技调整tenant\_paddy\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

- 庄园水田核算 (`tech.estate_paddy_management`)：该科技需要先掌握 「佃作水田」。

#### 主题路线后继

- 庄园水田核算 (`tech.estate_paddy_management`)：该科技是后续节点「庄园水田核算」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 铁矿辨识 (`tech.iron_ore_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.iron_ore_identification` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 全部路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。
- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。
- 自然观察 (`tech.natural_observation`)：该科技需要先掌握 「自然观察」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「铁矿与铁器贸易接触」（contact.iron）

#### 效果摘要

可利用资源：铁矿；「采铁」系列建筑产出 +12%；工程领域研究效率 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 铁矿 (`iron_ore`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **铁矿**（`resource`）：`resource.iron_ore` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- iron\_extraction：`country.output.family.iron_extraction_factor`：+12%
- engineering\_efficiency：`country.research.engineering_efficiency`：+8%
  - 效果机制：该科技调整iron\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 地表铁矿采集 (`tech.surface_iron_collection`)：该科技需要先掌握 「铁矿辨识」。

#### 主题路线后继

- 地表铁矿采集 (`tech.surface_iron_collection`)：该科技是后续节点「地表铁矿采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地表铁矿采集 (`tech.surface_iron_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.surface_iron_collection` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 全部路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 铁矿辨识 (`tech.iron_ore_identification`)：该科技需要先掌握 「铁矿辨识」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）

#### 效果摘要

解锁物资：铁矿石；解锁建筑：地表铁矿采集场；「采铁」系列建筑产出 +20%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铁矿石 (`iron_ore`)
- **建筑 / 生产方式：** 地表铁矿采集场 (`iron_ore_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **铁矿石**（`good`）：`good.iron_ore` → `production_access` `unlock` `1.0`；`existing_binding`
- **地表铁矿采集场**（`building`）：`building.iron_ore_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- iron\_extraction：`country.output.family.iron_extraction_factor`：+20%
  - 效果机制：该科技调整iron\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「地表铁矿采集」。

#### 主题路线后继

- 块炼铁 (`tech.iron_smelting`)：该科技是后续节点「块炼铁」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 块炼铁 (`tech.iron_smelting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.iron_smelting` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 全部路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 地表铁矿采集 (`tech.surface_iron_collection`)：该科技需要先掌握 「地表铁矿采集」。
- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「木炭烧制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）

#### 效果摘要

解锁物资：铁钢兵器、金属工具、锻铁；解锁建筑：兵器坊、块炼炉、铁制工具工坊；「采铁」系列建筑产出 +20%；「金属工具制造」系列建筑产出 +11.8%；商品「日用器皿」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铁钢兵器 (`iron_weapons`)；金属工具 (`tools`)；锻铁 (`wrought_iron`)
- **建筑 / 生产方式：** 兵器坊 (`armory`)；块炼炉 (`bloomery`)；铁制工具工坊 (`iron_tool_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 高炉厂 (`blast_furnace_works`)；钢制工具厂 (`tools_plant`)

#### 结构化内容效果

- **铁钢兵器**（`good`）：`good.iron_weapons` → `production_access` `unlock` `1.0`；`existing_binding`
- **金属工具**（`good`）：`good.tools` → `production_access` `unlock` `1.0`；`existing_binding`
- **锻铁**（`good`）：`good.wrought_iron` → `production_access` `unlock` `1.0`；`existing_binding`
- **兵器坊**（`building`）：`building.armory` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **块炼炉**（`building`）：`building.bloomery` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **铁制工具工坊**（`building`）：`building.iron_tool_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- iron\_extraction：`country.output.family.iron_extraction_factor`：+20%
- metal\_toolmaking：`country.output.family.metal_toolmaking_factor`：+11.8%
- 日用器皿：`country.output.good.pottery_factor`：+8%
  - 效果机制：该科技调整iron\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整metal\_toolmaking\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整pottery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 常备军 (`tech.military.standing_army`)：该科技需要先掌握 「块炼铁」。
- 高炉冶炼 (`tech.blast_furnace`)：该科技需要先掌握 「块炼铁」。
- 坩埚钢 (`tech.crucible_steel`)：该科技需要先掌握 「块炼铁」。
- 磁针导航 (`tech.magnetic_navigation`)：该科技需要先掌握 「块炼铁」。
- 骑兵战术 (`tech.military.mounted_warfare`)：该科技需要先掌握 「块炼铁」。
- 军需体系 (`tech.military.legion_logistics`)：该科技需要先掌握 「块炼铁」。
- 火药武器 (`tech.gunpowder_weapons`)：该科技需要先掌握 「块炼铁」。
- 线膛枪炮 (`tech.military.rifled_weapons`)：该科技需要先掌握 「块炼铁」。

#### 主题路线后继

- 高炉冶炼 (`tech.blast_furnace`)：该科技是后续节点「高炉冶炼」的直接前置。
- 线膛枪炮 (`tech.military.rifled_weapons`)：该科技是后续节点「线膛枪炮」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 王国体系 (`tech.kingdom_administration`)

### 露头煤辨识 (`tech.coal_outcrop_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coal_outcrop_identification` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。
- 打制石器 (`tech.stone_knapping`)：该科技需要先掌握 「打制石器」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「煤炭与焦炭贸易接触」（contact.coal）

#### 效果摘要

可利用资源：煤炭

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 煤炭 (`coal`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **煤炭**（`resource`）：`resource.coal` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 地表煤采集 (`tech.surface_coal_collection`)：该科技需要先掌握 「露头煤辨识」。

#### 主题路线后继

- 地表煤采集 (`tech.surface_coal_collection`)：该科技是后续节点「地表煤采集」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地表煤采集 (`tech.surface_coal_collection`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.surface_coal_collection` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 露头煤辨识 (`tech.coal_outcrop_identification`)：该科技需要先掌握 「露头煤辨识」。
- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握 「磨制石器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「煤炭与焦炭贸易接触」（contact.coal）

#### 效果摘要

解锁物资：煤炭；解锁建筑：煤矿

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 煤炭 (`coal`)
- **建筑 / 生产方式：** 煤矿 (`coal_mine`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **煤炭**（`good`）：`good.coal` → `production_access` `unlock` `1.0`；`existing_binding`
- **煤矿**（`building`）：`building.coal_mine` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 地表煤利用 (`tech.surface_coal_use`)：该科技需要先掌握 「地表煤采集」。
- 煤矿平硐 (`tech.coal_adit_mining`)：该科技需要先掌握 「地表煤采集」。

#### 主题路线后继

- 地表煤利用 (`tech.surface_coal_use`)：该科技是后续节点「地表煤利用」的直接前置。
- 煤矿平硐 (`tech.coal_adit_mining`)：该科技是后续节点「煤矿平硐」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地表煤利用 (`tech.surface_coal_use`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.surface_coal_use` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`)；能源 · 热能 (\`route.energy.thermal\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 地表煤采集 (`tech.surface_coal_collection`)：该科技需要先掌握 「地表煤采集」。
- 窑烧控制 (`tech.kiln_firing`)：该科技需要先掌握 「窑烧控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「煤炭与焦炭贸易接触」（contact.coal）

#### 效果摘要

全社会自然资源耗用 -6%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.use_factor`：+6%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 王国体系 (`tech.kingdom_administration`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.kingdom_administration` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.2%；国内贸易容量 +8%；建筑「书记学校」产出 +12.5%；district\_limit\_bonus +200%；district\_radius\_bonus +3500%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 10 项候选中的任意 4 项：
- 轮作 (`tech.crop_rotation`)
- 道路工程 (`tech.road_engineering`)
- 文字 (`tech.writing`)
- 官僚行政 (`tech.state_bureaucracy`)
- 佃作水田 (`tech.tenant_paddy_management`)
- 块炼铁 (`tech.iron_smelting`)
- 学术机构 (`tech.scholarly_academies`)
- 市场制度 (`tech.market_institutions`)
- 砌体建筑 (`tech.masonry`)
- 货币 (`tech.currency`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.2%
- capacity：`country.trade.capacity_factor`：+8%
- scribal\_school：`country.output.building.scribal_school_factor`：+12.5%
- district\_limit\_bonus：`country.admin.district_limit_bonus`：+200%
- district\_radius\_bonus：`country.admin.district_radius_bonus`：+3500%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整scribal\_school\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技提升行政区划数量上限。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`
  - 效果机制：该科技提升行政区划辐射半径。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 战车战法 (`tech.military.chariot_warfare`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.chariot_warfare` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「马匹驯化」。
- 畜力牵引 (`tech.animal_traction`)：该科技需要先掌握 「畜力牵引」。
- 铜锡配比与铸造 (`tech.bronze_casting`)：该科技需要先掌握 「铜锡配比与铸造」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「马匹」（bio.horse）
  - 满足其一：
    - 已发现信号「草原平原」（landform.steppe\_plain）
    - 已发现信号「草原」（landform.grassland）

#### 效果摘要

闪击参数 +10%；商品「马匹」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- blitz：`country.military.rule.blitz`：+10%
- 马匹：`country.output.good.horses_factor`：+8%
  - 效果机制：该科技调整blitz。
  - 运行时消费者：`military_core_war.cpp:335`
  - 效果机制：该科技调整horses（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 夯土城垣 (`tech.military.earthen_ramparts`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.earthen_ramparts` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 20000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 全部路线 | 制度 · 聚落 (\`route.institution.settlement\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 永久聚落 (`tech.permanent_settlements`)：该科技需要先掌握 「永久聚落」。
- 土建筑 (`tech.earth_building`)：该科技需要先掌握 「土建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「黏土」（resource.clay）
  - 已发现信号「石料」（resource.stone）
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「黄土平原」（landform.loess\_plain）

#### 效果摘要

本国工事强度 +10%；犄角之势参数 +6%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- fortification：`country.military.fortification_factor`：+10%
- mutual\_support：`country.military.rule.mutual_support`：+6%
  - 效果机制：该科技调整fortification\_factor。
  - 运行时消费者：`military_core_war.cpp:209`
  - 效果机制：该科技调整mutual\_support。
  - 运行时消费者：`MilitaryCore::evaluate_rules`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 常备军 (`tech.military.standing_army`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.standing_army` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 36000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 行政编制 (\`route.institution.bureaucracy\`) |
| 全部路线 | 制度 · 行政编制 (\`route.institution.bureaucracy\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「官僚行政」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：传统甲胄；解锁建筑：弓弩坊、戍卫营、铁甲坊；兵额 +20%；训练时长 -10%；犄角之势参数 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 弓箭 (`bows`)；传统甲胄 (`iron_armor`)
- **建筑 / 生产方式：** 弓弩坊 (`bow_workshop`)；戍卫营 (`garrison_barracks`)；铁甲坊 (`iron_armorer`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **弓箭**（`good`）：`good.bows` → `production_access` `unlock` `1.0`；`existing_binding`
- **传统甲胄**（`good`）：`good.iron_armor` → `production_access` `unlock` `1.0`；`existing_binding`
- **弓弩坊**（`building`）：`building.bow_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **戍卫营**（`building`）：`building.garrison_barracks` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **铁甲坊**（`building`）：`building.iron_armorer` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- barracks\_capacity：`country.military.barracks_capacity_factor`：+20%
- training\_time：`country.military.training_time_factor`：×0.9
- mutual\_support：`country.military.rule.mutual_support`：+8%
  - 效果机制：该科技调整barracks\_capacity\_factor。
  - 运行时消费者：`military_core_store.cpp:817-828`
  - 效果机制：该科技调整training\_time\_factor。
  - 运行时消费者：`military_core_personnel.cpp:733`
  - 效果机制：该科技调整mutual\_support。
  - 运行时消费者：`MilitaryCore::evaluate_rules`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高原作物档案 (`tech.highland_crop_archive`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.highland_crop_archive` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 全部路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技需要先掌握「高地块茎农业」。

#### 发现启发（仅用于揭示）

- 已完成科技「高地块茎农业」（tech.highland\_tuber\_farming）

#### 效果摘要

高地作物·寒害损失 -10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cold\_stress\_loss：`country.climate.profile.highland_crop.cold_stress_loss_factor`：+10%
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 高山寒牧 (`tech.alpine_cold_husbandry`)：该科技需要先掌握 「tech.highland\_crop\_archive」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高原田产 (`tech.highland_plot_yield`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.highland_plot_yield` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 全部路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 季节性采集 (`tech.seasonal_foraging`)：该科技需要先掌握「季节性采集」。

#### 发现启发（仅用于揭示）

- 已发现信号「陡坡」（landform.steep\_slope）

#### 效果摘要

建筑「冷凉高地块茎田」产出 +28.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- highland\_tuber\_plot：`country.output.building.highland_tuber_plot_factor`：+28.5%
  - 效果机制：该科技调整highland\_tuber\_plot\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 高原梯田工程 (`tech.highland_terrace_works`)：该科技需要先掌握 「tech.highland\_plot\_yield」。

#### 主题路线后继

- 高原梯田工程 (`tech.highland_terrace_works`)：该科技是后续节点「高原梯田工程」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 绿洲作坊行会 (`tech.oasis_craft_guilds`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oasis_craft_guilds` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.water\_wind |
| 主要路线 | 生态 · 绿洲 (\`route.ecology.oasis\`) |
| 全部路线 | 生态 · 绿洲 (\`route.ecology.oasis\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 早期贸易 (`tech.early_trade`)：该科技需要先掌握「早期贸易」。
- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「绿洲」（landform.oasis）
  - 已发现信号「骆驼」（bio.camel）

#### 效果摘要

绿洲·制造产出 +14%；工匠坊主满意度 +1.25%；商品「衣物」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.terrain.oasis.manufacturing_factor`：+14%
- satisfaction\_bp：`economy.profession.artisan.satisfaction_bp`：+12500%
- 衣物：`country.output.good.clothing_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整clothing（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高原采石公地 (`tech.plateau_quarry_commons`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.plateau_quarry_commons` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 全部路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 磨制石器 (`tech.ground_stone_tools`)：该科技需要先掌握「磨制石器」。

#### 发现启发（仅用于揭示）

- 已发现信号「高原」（landform.high\_plateau）

#### 效果摘要

高原·采掘产出 +23.3%；高原·农业产出 -2.6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.landform.plateau.extractive_factor`：+23.3%
- agriculture：`country.output.landform.plateau.agriculture_factor`：+2.6%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 坡地梯田农业 (`tech.slope_terrace_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.slope_terrace_agriculture` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 地理 · 丘陵 (\`route.geography.hill\`) |
| 全部路线 | 地理 · 丘陵 (\`route.geography.hill\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握「种子与繁育观察」。

#### 发现启发（仅用于揭示）

- 已发现信号「陡坡」（landform.steep\_slope）

#### 效果摘要

丘陵·农业产出 +20%；丘陵·采掘产出 -5.8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.landform.hill.agriculture_factor`：+20%
- extractive：`country.output.terrain.hill.extractive_factor`：+5.8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 高原梯田工程 (`tech.highland_terrace_works`)：该科技需要先掌握 「tech.slope\_terrace\_agriculture」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 草原牧用 (`tech.steppe_pasture_use`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steppe_pasture_use` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 全部路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「马匹驯化」。

#### 发现启发（仅用于揭示）

- 已发现信号「草原平原」（landform.steppe\_plain）

#### 效果摘要

温带草原·采掘产出 +10%；温带草原·农业产出 -4.1%；建筑「养马场」产出 +10%；部队速度 +4%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.steppe.extractive_factor`：+10%
- agriculture：`country.output.terrain.steppe.agriculture_factor`：+4.1%
- horse\_breeder：`country.output.building.horse_breeder_factor`：+10%
- speed：`country.military.speed_factor`：+4%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整horse\_breeder\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`military_core_path.cpp:777`

#### 被以下科技作为硬前置

- 草原商道 (`tech.steppe_caravan_corridor`)：该科技需要先掌握 「tech.steppe\_pasture\_use」。

#### 主题路线后继

- 草原商道 (`tech.steppe_caravan_corridor`)：该科技是后续节点「草原商道」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 弓弩坊 (`app.bow_workshop`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.bow_workshop` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 窑烧控制 (`tech.kiln_firing`)：该知识是此产业交汇自动生效的必要条件。
- 常备军 (`tech.military.standing_army`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 弓弩坊 (`bow_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 黏土坑 (`app.clay_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.clay_collector` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 手制陶器 (`tech.hand_pottery`)：该知识是此产业交汇自动生效的必要条件。
- 砌体建筑 (`tech.masonry`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 黏土坑 (`clay_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 堆肥场 (`app.composting_yard`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.composting_yard` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 轮作 (`tech.crop_rotation`)：该知识是此产业交汇自动生效的必要条件。
- 畜群管理 (`tech.herd_management`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 堆肥场 (`composting_yard`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 土法炼铜炉 (`app.early_copper_smelter`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.early_copper_smelter` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 木炭坩埚炼铜 (`tech.copper_metallurgy`)：该知识是此产业交汇自动生效的必要条件。
- 铜矿井开采 (`tech.copper_mine_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 土法炼铜炉 (`early_copper_smelter`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 榨油坊 (`app.edible_oil_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.edible_oil_plant` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 轮作 (`tech.crop_rotation`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 野生玉米采集 (`tech.wild_maize_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 榨油坊 (`edible_oil_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 金银器工坊 (`app.goldsmith_workshop`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.goldsmith_workshop` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 货币 (`tech.currency`)：该知识是此产业交汇自动生效的必要条件。
- 河滩淘金 (`tech.gold_panning`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 金银器工坊 (`goldsmith_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 冷凉高地块茎田 (`app.highland_tuber_plot`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.highland_tuber_plot` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 高地块茎农业 (`tech.highland_tuber_farming`)：该知识是此产业交汇自动生效的必要条件。
- 块茎繁育 (`tech.potato_propagation`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 冷凉高地块茎田 (`highland_tuber_plot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 铁甲坊 (`app.iron_armorer`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.iron_armorer` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 窑烧控制 (`tech.kiln_firing`)：该知识是此产业交汇自动生效的必要条件。
- 常备军 (`tech.military.standing_army`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 铁甲坊 (`iron_armorer`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地表铁矿采集场 (`app.iron_ore_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.iron_ore_collector` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 枯枝采集 (`tech.deadwood_collection`)：该知识是此产业交汇自动生效的必要条件。
- 地表铁矿采集 (`tech.surface_iron_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 地表铁矿采集场 (`iron_ore_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 佃作水田 (`app.tenant_paddy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.tenant_paddy` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 稻田水位控制 (`tech.rice_water_control`)：该知识是此产业交汇自动生效的必要条件。
- 佃作水田 (`tech.tenant_paddy_management`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 佃作水田 (`tenant_paddy`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 梯田农场 (`app.terrace_farm`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.terrace_farm` |
| 时代 | 王国时代 (`kingdom`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 犁耕农业 (`tech.plough_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 梯田农业 (`tech.terrace_farming`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 梯田农场 (`terrace_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-4"></a>
## 帝国时代

共 53 项研究科技、10 项自动应用，科技研究成本范围 25000-82000；时代里程碑：帝国网络 (`tech.imperial_integration`)。

### 运河工程 (`tech.canal_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.canal_engineering` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 河流 (\`route.geography.river\`) |
| 全部路线 | 地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「灌溉」。
- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「砌体建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「洪泛平原」（landform.floodplain）
  - 已发现信号「洪水经验」（weather.major\_flood）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

国内贸易容量 +22%；贸易速度 +14%；洪灾损失 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+22%
- speed：`country.trade.speed_factor`：+14%
- flood\_loss：`country.climate.flood_loss_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 山地灌溉 (`tech.mountain_irrigation`)：该科技需要先掌握 「运河工程」。
- 水利工程 (`tech.hydraulic_engineering`)：该科技需要先掌握 「运河工程」。
- 圩田与海岸工程 (`tech.polder_engineering`)：该科技需要先掌握 「运河工程」。

#### 主题路线后继

- 圩田与海岸工程 (`tech.polder_engineering`)：该科技是后续节点「圩田与海岸工程」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自然哲学 (`tech.natural_philosophy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.natural_philosophy` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 全部路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「热浪经验」（weather.heatwave）
  - 已发现信号「霜冻经验」（weather.frost）
  - 已发现信号「山地」（landform.mountain）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）

#### 效果摘要

农业领域研究效率 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 跨区域植物学 (`tech.interregional_botany`)：该科技需要先掌握 「自然哲学」。
- 地质勘探 (`tech.geological_prospecting`)：该科技需要先掌握 「自然哲学」。

#### 主题路线后继

- 跨区域植物学 (`tech.interregional_botany`)：该科技是后续节点「跨区域植物学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 皮纸制作 (`tech.parchment_making`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.parchment_making` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`)；制度 · 文字 (\`route.institution.writing\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。
- 皮革鞣制 (`tech.hide_tanning`)：该科技需要先掌握 「皮革鞣制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「野生动物」（resource.wild\_game）
  - 已发现信号「羊」（bio.sheep）
  - 已发现信号「山羊」（bio.goat）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）

#### 效果摘要

「造纸」系列建筑产出 +13.6%；商品「纸张」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- paper\_making：`country.output.family.paper_making_factor`：+13.6%
- 纸张：`country.output.good.paper_factor`：+8%
  - 效果机制：该科技调整paper\_making\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整paper（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 手稿文化 (`tech.manuscript_culture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.manuscript_culture` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 文字 (\`route.institution.writing\`) |
| 全部路线 | 制度 · 文字 (\`route.institution.writing\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 学术机构 (`tech.scholarly_academies`)：该科技需要先掌握 「学术机构」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「知识产出规模 100」（development.output.knowledge.100\_180d）
  - 满足其一：
    - 已发现信号「羊」（bio.sheep）
    - 已发现信号「山羊」（bio.goat）
    - 已发现信号「亚麻」（bio.flax）
    - 已发现信号「韧皮纤维植物」（bio.bast\_fiber）
    - 已发现信号「芦苇」（bio.reed）

#### 效果摘要

研究成本 -8%；商品「典籍印刷品」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.research.cost_factor`：+8%
- 典籍印刷品：`country.output.good.printed_materials_factor`：+8%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整printed\_materials（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 经院研究法 (`tech.scholastic_method`)：该科技需要先掌握 「手稿文化」。

#### 主题路线后继

- 经院研究法 (`tech.scholastic_method`)：该科技是后续节点「经院研究法」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 分成租佃 (`tech.sharecropping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.sharecropping` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 习惯佃作 (`tech.customary_tenancy`)：该科技需要先掌握 「习惯佃作」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）
  - 已发现信号「旱地承载力」（resource.arable\_land）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 庄园谷物核算 (`tech.estate_cereal_management`)：该科技需要先掌握 「分成租佃」。

#### 主题路线后继

- 庄园谷物核算 (`tech.estate_cereal_management`)：该科技是后续节点「庄园谷物核算」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 庄园核算 (`tech.estate_accounting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.estate_accounting` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「官僚行政」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

国内贸易容量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 城市食物供应 (`tech.urban_food_supply`)：该科技需要先掌握 「庄园核算」。
- 庄园司法 (`tech.manorial_jurisdiction`)：该科技需要先掌握 「庄园核算」。
- 庄园谷物核算 (`tech.estate_cereal_management`)：该科技需要先掌握 「庄园核算」。
- 庄园水田核算 (`tech.estate_paddy_management`)：该科技需要先掌握 「庄园核算」。

#### 主题路线后继

- 庄园司法 (`tech.manorial_jurisdiction`)：该科技是后续节点「庄园司法」的直接前置。
- 庄园谷物核算 (`tech.estate_cereal_management`)：该科技是后续节点「庄园谷物核算」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 城市食物供应 (`tech.urban_food_supply`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.urban_food_supply` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 全部路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 公共仓储 (`tech.public_storehouses`)：该科技需要先掌握 「公共仓储」。
- 庄园核算 (`tech.estate_accounting`)：该科技需要先掌握 「庄园核算」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）
  - 已发现信号「人口规模 2500」（development.population.2500\_180d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 区域粮仓 (`tech.regional_granaries`)：该科技需要先掌握 「城市食物供应」。

#### 主题路线后继

- 区域粮仓 (`tech.regional_granaries`)：该科技是后续节点「区域粮仓」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 森林管理 (`tech.forest_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.forest_management` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 开局能力标签 | 无 |
| 效果配置 | foraging |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「手工锯木」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「森林」（landform.forest）

#### 效果摘要

木材管护再生 +18%；木材耗用 -10%；商品「木材」产量 +6%；商品「原木」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 水力锯木场 (`method_lumber_plant_r4`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- managed\_generation：`country.resource.timber.managed_generation_factor`：+18%
- use：`country.resource.timber.use_factor`：+10%
- 木材：`country.output.good.lumber_factor`：+6%
- 原木：`country.output.good.logs_factor`：+6%
  - 效果机制：该科技调整managed\_generation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_managed_resource_generation`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整lumber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整logs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 木材化学 (`tech.timber_chemical_industry`)：该科技需要先掌握 「森林管理」。

#### 主题路线后继

- 木材化学 (`tech.timber_chemical_industry`)：该科技是后续节点「木材化学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 集约轮作 (`tech.intensive_crop_rotation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.intensive_crop_rotation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 轮作 (`tech.crop_rotation`)：该科技需要先掌握 「轮作」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）
  - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

商品「谷物」产量 +16%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- three\_field\_smallholding：`country.output.good.grain_factor`：+16%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整three\_field\_smallholding\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 庄园谷物经营 (`tech.manorial_cereal_farming`)：该科技需要先掌握 「集约轮作」。
- 农艺交换 (`tech.agronomic_exchange`)：该科技需要先掌握 「集约轮作」。
- 作物移植适应 (`tech.crop_transplantation`)：该科技需要先掌握 「集约轮作」。
- 农牧轮作 (`tech.mixed_farming_rotation`)：该科技需要先掌握 「集约轮作」。

#### 主题路线后继

- 农牧轮作 (`tech.mixed_farming_rotation`)：该科技是后续节点「农牧轮作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 水力机械 (`tech.water_power`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.water_power` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 河流 (\`route.geography.river\`) |
| 全部路线 | 地理 · 河流 (\`route.geography.river\`)；能源 · 水力 (\`route.energy.water\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 灌溉 (`tech.irrigation`)：该科技需要先掌握 「灌溉」。
- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「手工锯木」。
- 道路工程 (`tech.road_engineering`)：该科技需要先掌握 「道路工程」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「河谷」（landform.river\_valley）

#### 效果摘要

解锁建筑：水力锯木场；制造部门产出 +12%；采掘部门产出 +8%；全社会生产投入 -4%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 木材 (`lumber`)
- **建筑 / 生产方式：** 水力锯木场 (`method_lumber_plant_r4`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **木材**（`good`）：`good.lumber` → `production_access` `unlock` `1.0`；`existing_binding`
- **水力锯木场**（`building`）：`building.method_lumber_plant_r4` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+12%
- extractive：`country.output.extractive_factor`：+8%
- input：`country.production.input_factor`：+4%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 磨坊网络 (`tech.mill_network`)：该科技需要先掌握 「水力机械」。
- 粒状火药 (`tech.military.corned_powder`)：该科技需要先掌握 「水力机械」。

#### 主题路线后继

- 风力机械 (`tech.wind_power`)：该科技是后续节点「风力机械」的直接前置。
- 磨坊网络 (`tech.mill_network`)：该科技是后续节点「磨坊网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 风力机械 (`tech.wind_power`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wind_power` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；能源 · 风力 (\`route.energy.wind\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握「手工锯木」。
- 道路工程 (`tech.road_engineering`)：该科技需要先掌握「道路工程」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「稳定风廊」（landform.stable\_wind\_corridor）
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「草原平原」（landform.steppe\_plain）
  - 已发现信号「高原」（landform.high\_plateau）
  - 已发现信号「制造产出规模 100」（development.output.manufacturing.100\_180d）

#### 效果摘要

制造部门产出 +10%；农业部门产出 +8%；全国建设成本 -5%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+10%
- agriculture：`country.output.agriculture_factor`：+8%
- cost：`country.construction.cost_factor`：+5%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

- 磨坊网络 (`tech.mill_network`)：该科技需要先掌握 「风力机械」。

#### 主题路线后继

- 磨坊网络 (`tech.mill_network`)：该科技是后续节点「磨坊网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 行业组织 (`tech.guild_organization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.guild_organization` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 行会 (\`route.institution.guild\`) |
| 全部路线 | 制度 · 行会 (\`route.institution.guild\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。
- 织造 (`tech.weaving`)：该科技需要先掌握 「织造」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「活跃产业规模 8」（development.buildings.active\_8\_360d）

#### 效果摘要

解锁物资：家具；解锁建筑：家具行会工坊、裁缝铺；制造部门产出 +12%；工匠坊主满意度 +1.2%；农业部门产出 +5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 衣物 (`clothing`)；家具 (`furniture`)
- **建筑 / 生产方式：** 家具行会工坊 (`guild_hall`)；裁缝铺 (`tailor_shop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **衣物**（`good`）：`good.clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **家具**（`good`）：`good.furniture` → `production_access` `unlock` `1.0`；`existing_binding`
- **家具行会工坊**（`building`）：`building.guild_hall` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **裁缝铺**（`building`）：`building.tailor_shop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+12%
- satisfaction\_bp：`economy.profession.artisan.satisfaction_bp`：+12000%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 行会学徒制 (`tech.guild_apprenticeship`)：该科技需要先掌握 「行业组织」。
- 工业组织 (`tech.industrial_organization`)：该科技需要先掌握 「行业组织」。

#### 主题路线后继

- 行会学徒制 (`tech.guild_apprenticeship`)：该科技是后续节点「行会学徒制」的直接前置。
- 工业组织 (`tech.industrial_organization`)：该科技是后续节点「工业组织」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 高炉冶炼 (`tech.blast_furnace`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.blast_furnace` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 全部路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「铁矿与铁器贸易接触」（contact.iron）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）

#### 效果摘要

解锁建筑：高炉厂；采掘部门产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 锻铁 (`wrought_iron`)
- **建筑 / 生产方式：** 高炉厂 (`blast_furnace_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **锻铁**（`good`）：`good.wrought_iron` → `production_access` `unlock` `1.0`；`existing_binding`
- **高炉厂**（`building`）：`building.blast_furnace_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 攻城术 (`tech.military.siegecraft`)：该科技需要先掌握 「高炉冶炼」。
- 焦炭冶炼 (`tech.coke_smelting`)：该科技需要先掌握 「高炉冶炼」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 坩埚钢 (`tech.crucible_steel`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.crucible_steel` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 铁 (\`route.resource.iron\`) |
| 全部路线 | 资源 · 铁 (\`route.resource.iron\`)；资源 · 合金 (\`route.resource.alloys\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。
- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「手制陶器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「炉温控制突破」（breakthrough.kiln\_temperature）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）

#### 效果摘要

丘陵·制造产出 +16.8%；商品「铁钢兵器」产量 +6%；商品「传统甲胄」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.landform.hill.manufacturing_factor`：+16.8%
- 铁钢兵器：`country.output.good.iron_weapons_factor`：+6%
- 传统甲胄：`country.output.good.iron_armor_factor`：+6%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整iron\_weapons（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整iron\_armor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 军需体系 (`tech.military.legion_logistics`)：该科技需要先掌握 「坩埚钢」。
- 重骑兵 (`tech.military.heavy_cavalry`)：该科技需要先掌握 「坩埚钢」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 火药配制 (`tech.gunpowder_formulation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.gunpowder_formulation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 全部路线 | 资源 · 硝石 (\`route.resource.saltpeter\`)；资源 · 硫 (\`route.resource.sulfur\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 窑烧控制 (`tech.kiln_firing`)：该科技需要先掌握 「窑烧控制」。
- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「木炭烧制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「硝石」（resource.saltpeter）
  - 已发现信号「硫磺」（resource.sulfur）

#### 效果摘要

解锁物资：军用发射药、硫磺；解锁建筑：火药坊、硫矿；可利用资源：硫磺矿；采掘部门产出 +4.3%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 军用发射药 (`black_powder`)；硫磺 (`sulfur`)
- **建筑 / 生产方式：** 火药坊 (`powder_mill`)；硫矿 (`sulfur_collector`)
- **自然资源：** 硫磺矿 (`sulfur`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 化学工场 (`industrial_chemicals_plant`)；合成橡胶厂 (`synthetic_rubber_plant`)

#### 结构化内容效果

- **军用发射药**（`good`）：`good.black_powder` → `production_access` `unlock` `1.0`；`existing_binding`
- **硫磺**（`good`）：`good.sulfur` → `production_access` `unlock` `1.0`；`existing_binding`
- **火药坊**（`building`）：`building.powder_mill` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **硫矿**（`building`）：`building.sulfur_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **硫磺矿**（`resource`）：`resource.sulfur` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+4.3%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 火药武器 (`tech.gunpowder_weapons`)：该科技需要先掌握 「火药配制」。
- 粒状火药 (`tech.military.corned_powder`)：该科技需要先掌握 「火药配制」。
- 硝田制硝 (`tech.military.nitre_beds`)：该科技需要先掌握 「火药配制」。
- 机械制药 (`tech.military.powder_milling`)：该科技需要先掌握 「火药配制」。

#### 主题路线后继

- 火药武器 (`tech.gunpowder_weapons`)：该科技是后续节点「火药武器」的直接前置。
- 粒状火药 (`tech.military.corned_powder`)：该科技是后续节点「粒状火药」的直接前置。
- 硝田制硝 (`tech.military.nitre_beds`)：该科技是后续节点「硝田制硝」的直接前置。
- 机械制药 (`tech.military.powder_milling`)：该科技是后续节点「机械制药」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 特许大学 (`tech.chartered_universities`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.chartered_universities` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 大学 (\`route.institution.university\`) |
| 全部路线 | 制度 · 大学 (\`route.institution.university\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 学术机构 (`tech.scholarly_academies`)：该科技需要先掌握 「学术机构」。
- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「官僚行政」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）
  - 已发现信号「知识就业 250」（development.employment.knowledge.250\_360d）

#### 效果摘要

解锁建筑：特许大学；「研究机构」系列建筑产出 +16%；科学领域研究效率 +12%；社会领域研究效率 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 科技值 (`technology_points`)
- **建筑 / 生产方式：** 特许大学 (`chartered_university`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **特许大学**（`building`）：`building.chartered_university` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- research\_institution：`country.output.family.research_institution_factor`：+16%
- science\_efficiency：`country.research.science_efficiency`：+12%
- society\_efficiency：`country.research.society_efficiency`：+10%
  - 效果机制：该科技调整research\_institution\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 庄园司法 (`tech.manorial_jurisdiction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.manorial_jurisdiction` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 庄园核算 (`tech.estate_accounting`)：该科技需要先掌握 「庄园核算」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 农奴义务 (`tech.serf_obligations`)：该科技需要先掌握 「庄园司法」。
- 土地改革 (`tech.land_reform`)：该科技需要先掌握 「庄园司法」。

#### 主题路线后继

- 农奴义务 (`tech.serf_obligations`)：该科技是后续节点「农奴义务」的直接前置。
- 土地改革 (`tech.land_reform`)：该科技是后续节点「土地改革」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 行会学徒制 (`tech.guild_apprenticeship`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.guild_apprenticeship` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 行会 (\`route.institution.guild\`) |
| 全部路线 | 制度 · 行会 (\`route.institution.guild\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 行业组织 (`tech.guild_organization`)：该科技需要先掌握 「行业组织」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

解锁物资：华服；解锁建筑：宫廷裁缝坊；商品「衣物」产量 +22%；「织布」系列建筑产出 +13.2%；商品「家具」产量 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 华服 (`fine_clothing`)
- **建筑 / 生产方式：** 宫廷裁缝坊 (`court_tailor`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 高级成衣厂 (`fine_clothing_plant`)

#### 结构化内容效果

- **华服**（`good`）：`good.fine_clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **宫廷裁缝坊**（`building`）：`building.court_tailor` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- clothing：`country.output.good.clothing_factor`：+22%
- cloth\_weaving：`country.output.family.cloth_weaving_factor`：+13.2%
- 家具：`country.output.good.furniture_factor`：+6%
  - 效果机制：该科技调整clothing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cloth\_weaving\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整furniture（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 手工工场 (`tech.manufactory_system`)：该科技需要先掌握 「行会学徒制」。
- 工资契约 (`tech.wage_contracts`)：该科技需要先掌握 「行会学徒制」。

#### 主题路线后继

- 手工工场 (`tech.manufactory_system`)：该科技是后续节点「手工工场」的直接前置。
- 工资契约 (`tech.wage_contracts`)：该科技是后续节点「工资契约」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 破布纸 (`tech.rag_paper_making`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rag_paper_making` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`)；制度 · 文字 (\`route.institution.writing\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 植物纤维抄纸 (`tech.plant_fiber_papermaking`)：该科技需要先掌握 「植物纤维抄纸」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「韧皮纤维植物」（bio.bast\_fiber）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）
  - 已发现信号「知识产出规模 100」（development.output.knowledge.100\_180d）

#### 效果摘要

解锁建筑：碎布造纸工坊；研究机构产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 纸张 (`paper`)
- **建筑 / 生产方式：** 碎布造纸工坊 (`rag_paper_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **纸张**（`good`）：`good.paper` → `production_access` `unlock` `1.0`；`existing_binding`
- **碎布造纸工坊**（`building`）：`building.rag_paper_workshop` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- institution\_output：`country.research.institution_output_factor`：+8%
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 木版印刷 (`tech.woodblock_printing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.woodblock_printing` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 印刷 (\`route.institution.printing\`) |
| 全部路线 | 制度 · 印刷 (\`route.institution.printing\`)；生态 · 森林 (\`route.ecology.forest\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。
- 植物纤维抄纸 (`tech.plant_fiber_papermaking`)：该科技需要先掌握 「植物纤维抄纸」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「知识产出规模 100」（development.output.knowledge.100\_180d）
  - 已发现信号「活跃产业规模 4」（development.buildings.active\_4\_180d）
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「森林」（landform.forest）

#### 效果摘要

解锁物资：典籍印刷品；解锁建筑：印刷厂；研究成本 -10%；知识部门产出 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 典籍印刷品 (`printed_materials`)
- **建筑 / 生产方式：** 印刷厂 (`printed_materials_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **典籍印刷品**（`good`）：`good.printed_materials` → `production_access` `unlock` `1.0`；`existing_binding`
- **印刷厂**（`building`）：`building.printed_materials_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cost：`country.research.cost_factor`：+10%
- knowledge：`country.output.knowledge_factor`：+10%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 活字印刷 (`tech.movable_type_printing`)：该科技需要先掌握 「木版印刷」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 活字印刷 (`tech.movable_type_printing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.movable_type_printing` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 制度 · 印刷 (\`route.institution.printing\`) |
| 全部路线 | 制度 · 印刷 (\`route.institution.printing\`)；工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 手制陶器 (`tech.hand_pottery`)：该科技需要先掌握 「手制陶器」。
- 木版印刷 (`tech.woodblock_printing`)：该科技需要先掌握 「木版印刷」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铅矿」（resource.lead\_ore）
  - 已发现信号「锡矿」（resource.tin\_ore）
  - 已发现信号「黏土」（resource.clay）

#### 效果摘要

研究成本 -14%；研究机构产出 +12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.research.cost_factor`：+14%
- institution\_output：`country.research.institution_output_factor`：+12%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 螺旋压印 (`tech.screw_press_printing`)：该科技需要先掌握 「活字印刷」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 磁针导航 (`tech.magnetic_navigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.magnetic_navigation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；制度 · 测绘 (\`route.institution.survey\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 河运 (`tech.river_transport`)：该科技需要先掌握 「河运」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「外国舰船或远洋船体接触」（contact.maritime\_vessel）
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

贸易速度 +16%；国内贸易容量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+16%
- capacity：`country.trade.capacity_factor`：+12%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 天文导航 (`tech.celestial_navigation`)：该科技需要先掌握 「磁针导航」。

#### 主题路线后继

- 天文导航 (`tech.celestial_navigation`)：该科技是后续节点「天文导航」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 天文导航 (`tech.celestial_navigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.celestial_navigation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；制度 · 历法 (\`route.institution.calendar\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 天文历法 (`tech.celestial_calendars`)：该科技需要先掌握 「天文历法」。
- 磁针导航 (`tech.magnetic_navigation`)：该科技需要先掌握 「磁针导航」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「外国舰船或远洋船体接触」（contact.maritime\_vessel）
  - 已发现信号「累计贸易量 100」（development.trade.quantity\_100）

#### 效果摘要

开启航道：远海运输走廊；贸易速度 +15%；国内贸易容量 +14%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **远海运输走廊**（`runtime`）：`NativeEconomyRuntime.water_capability` → `far_sea_corridor` `unlock` `1.0`；`runtime_consumed`

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+15%
- capacity：`country.trade.capacity_factor`：+14%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「天文导航」。

#### 主题路线后继

- 远洋航海 (`tech.oceanic_navigation`)：该科技是后续节点「远洋航海」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 城市水务 (`tech.urban_waterworks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.urban_waterworks` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 全部路线 | 地理 · 城市 (\`route.geography.urban\`)；气候 · 洪水 (\`route.climate.flood\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「砌体建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「洪泛平原」（landform.floodplain）
  - 已发现信号「洪水经验」（weather.major\_flood）

#### 效果摘要

人口自然死亡率 -3.6%；商品「建筑构件」产量 +6%；商品「原石」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+3.6%
- 建筑构件：`country.output.good.construction_components_factor`：+6%
- 原石：`country.output.good.raw_stone_factor`：+6%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整construction\_components（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 城市卫生 (`tech.urban_sanitation`)：该科技需要先掌握 「城市水务」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 城市卫生 (`tech.urban_sanitation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.urban_sanitation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.public\_health |
| 主要路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 全部路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 开局能力标签 | 无 |
| 效果配置 | health |

#### 硬前置（决定研发资格）

- 城市水务 (`tech.urban_waterworks`)：该科技需要先掌握 「城市水务」。
- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「官僚行政」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）
  - 已发现信号「人口规模 2500」（development.population.2500\_180d）

#### 效果摘要

解锁物资：清洁用品；解锁建筑：制皂工坊；人口自然死亡率 -3.6%；产业工人满意度 +1.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 3 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 清洁用品 (`soap`)
- **建筑 / 生产方式：** 制皂工坊 (`soap_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **清洁用品**（`good`）：`good.soap` → `production_access` `unlock` `1.0`；`existing_binding`
- **制皂工坊**（`building`）：`building.soap_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+3.6%
- satisfaction\_bp：`economy.profession.industrial_worker.satisfaction_bp`：+12000%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

- 公共卫生 (`tech.public_health`)：该科技需要先掌握 「城市卫生」。

#### 主题路线后继

- 公共卫生 (`tech.public_health`)：该科技是后续节点「公共卫生」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 经院研究法 (`tech.scholastic_method`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.scholastic_method` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 全部路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 学术机构 (`tech.scholarly_academies`)：该科技需要先掌握 「学术机构」。
- 手稿文化 (`tech.manuscript_culture`)：该科技需要先掌握 「手稿文化」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）
  - 已发现信号「知识就业 50」（development.employment.knowledge.50\_180d）

#### 效果摘要

科学领域研究效率 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+10%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「经院研究法」。

#### 主题路线后继

- 实验科学 (`tech.experimental_science`)：该科技是后续节点「实验科学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 农奴义务 (`tech.serf_obligations`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.serf_obligations` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 庄园司法 (`tech.manorial_jurisdiction`)：该科技需要先掌握 「庄园司法」。

#### 发现启发（仅用于揭示）

- 已发现信号「农业就业 50」（development.employment.agriculture.50\_180d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 庄园谷物经营 (`tech.manorial_cereal_farming`)：该科技需要先掌握 「农奴义务」。

#### 主题路线后继

- 庄园谷物经营 (`tech.manorial_cereal_farming`)：该科技是后续节点「庄园谷物经营」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 庄园谷物经营 (`tech.manorial_cereal_farming`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.manorial_cereal_farming` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 农奴义务 (`tech.serf_obligations`)：该科技需要先掌握 「农奴义务」。
- 集约轮作 (`tech.intensive_crop_rotation`)：该科技需要先掌握 「集约轮作」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）
  - 已发现信号「小麦」（bio.wheat）
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）

#### 效果摘要

农业部门产出 +8%；全社会生产投入 -1.6%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+8%
- input：`country.production.input_factor`：+1.6%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 区域粮仓 (`tech.regional_granaries`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.regional_granaries` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 城市食物供应 (`tech.urban_food_supply`)：该科技需要先掌握 「城市食物供应」。
- 道路工程 (`tech.road_engineering`)：该科技需要先掌握 「道路工程」。

#### 发现启发（仅用于揭示）

- 已发现信号「多聚落体系」（development.settlements.tier\_2\_count\_2\_180d）

#### 效果摘要

商品「熟制主食」产量 +5.9%；「主食加工」系列建筑产出 +8.4%；人口自然死亡率 -2.9%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- prepared\_staples：`country.output.good.prepared_staples_factor`：+5.9%
- staple\_preparation：`country.output.family.staple_preparation_factor`：+8.4%
- death：`country.population.death_factor`：+2.9%
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整staple\_preparation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 军需体系 (`tech.military.legion_logistics`)：该科技需要先掌握 「区域粮仓」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 帝国网络 (`tech.imperial_integration`)

### 煤矿平硐 (`tech.coal_adit_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coal_adit_mining` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 地表煤采集 (`tech.surface_coal_collection`)：该科技需要先掌握 「地表煤采集」。
- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「砌体建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

煤炭耗用 -8%；采掘部门产出 +7%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.coal.use_factor`：+8%
- extractive：`country.output.extractive_factor`：+7%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 煤矿开采 (`tech.coal_mining`)：该科技需要先掌握 「煤矿平硐」。

#### 主题路线后继

- 煤矿开采 (`tech.coal_mining`)：该科技是后续节点「煤矿开采」的直接前置。
- 矿井木支护 (`tech.mine_timbering`)：该科技是后续节点「矿井木支护」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 煤矿开采 (`tech.coal_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coal_mining` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 煤矿平硐 (`tech.coal_adit_mining`)：该科技需要先掌握 「煤矿平硐」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

采掘部门产出 +12%；煤炭耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+12%
- use：`country.resource.coal.use_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 焦炭冶炼 (`tech.coke_smelting`)：该科技需要先掌握 「煤矿开采」。
- 工业采煤 (`tech.industrial_coal_mining`)：该科技需要先掌握 「煤矿开采」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「煤矿开采」。

#### 主题路线后继

- 工业采煤 (`tech.industrial_coal_mining`)：该科技是后续节点「工业采煤」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 矿井木支护 (`tech.mine_timbering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mine_timbering` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握「木材锯切」以制作井下巷道支护木架。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「煤炭」（resource.coal）

#### 效果摘要

山地·采掘产出 +7.5%；商品「铜矿石」产量 +6%；商品「铁矿石」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.landform.mountain.extractive_factor`：+7.5%
- 铜矿石：`country.output.good.copper_ore_factor`：+6%
- 铁矿石：`country.output.good.iron_ore_factor`：+6%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整copper\_ore（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整iron\_ore（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 矿井通风 (`tech.mine_ventilation`)：该科技需要先掌握 「矿井木支护」。
- 矿坑用材 (`tech.merged_mine_timber`)：该科技需要先掌握 「矿井木支护」。

#### 主题路线后继

- 矿井通风 (`tech.mine_ventilation`)：该科技是后续节点「矿井通风」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 矿井通风 (`tech.mine_ventilation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mine_ventilation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 矿井木支护 (`tech.mine_timbering`)：该科技需要先掌握 「矿井木支护」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「铜矿」（resource.copper\_ore）
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

采掘部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+5%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 深井采矿 (`tech.deep_mining`)：该科技需要先掌握 「矿井通风」。

#### 主题路线后继

- 深井采矿 (`tech.deep_mining`)：该科技是后续节点「深井采矿」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 庄园谷物核算 (`tech.estate_cereal_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.estate_cereal_management` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 庄园核算 (`tech.estate_accounting`)：该科技需要先掌握 「庄园核算」。
- 分成租佃 (`tech.sharecropping`)：该科技需要先掌握 「分成租佃」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）
  - 已发现信号「肥沃土壤」（resource.fertile\_soil）

#### 效果摘要

解锁建筑：谷物庄园

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 谷物 (`grain`)
- **建筑 / 生产方式：** 谷物庄园 (`landed_estate`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **谷物庄园**（`building`）：`building.landed_estate` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 商业农庄 (`tech.commercial_estates`)：该科技需要先掌握 「庄园谷物核算」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 庄园水田核算 (`tech.estate_paddy_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.estate_paddy_management` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`)；制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 佃作水田 (`tech.tenant_paddy_management`)：该科技需要先掌握 「佃作水田」。
- 庄园核算 (`tech.estate_accounting`)：该科技需要先掌握 「庄园核算」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「水田承载力」（resource.paddy\_land）
  - 已发现信号「三角洲」（landform.delta）

#### 效果摘要

商品「稻米」产量 +20%；三角洲·农业产出 +23.4%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- estate\_paddy：`country.output.good.rice_grain_factor`：+20%
- agriculture：`country.output.terrain.delta.agriculture_factor`：+23.4%
  - 效果机制：该科技调整estate\_paddy\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 汇票与票据 (`tech.bills_of_exchange`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.bills_of_exchange` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；贸易 · 交流 (\`route.trade.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 货币 (`tech.currency`)：该科技需要先掌握 「货币」。
- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「人口规模 2500」（development.population.2500\_180d）
  - 已发现信号「活跃产业规模 8」（development.buildings.active\_8\_360d）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

国内贸易容量 +15%；贸易速度 +12%

#### 机会成本

占用社会研究预算，推迟庄园与行会路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+15%
- speed：`country.trade.speed_factor`：+12%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 复式记账 (`tech.double_entry_bookkeeping`)：该科技需要先掌握 「汇票与票据」。
- 转口港 (`tech.entrepot_port`)：该科技需要先掌握 「汇票与票据」。

#### 主题路线后继

- 复式记账 (`tech.double_entry_bookkeeping`)：该科技是后续节点「复式记账」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 帝国网络 (`tech.imperial_integration`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.imperial_integration` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.2%；贸易速度 +6%；本土行军 +33.8%；district\_limit\_bonus +300%；district\_radius\_bonus +6000%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 11 项候选中的任意 4 项：
- 集约轮作 (`tech.intensive_crop_rotation`)
- 活字印刷 (`tech.movable_type_printing`)
- 经院研究法 (`tech.scholastic_method`)
- 行业组织 (`tech.guild_organization`)
- 森林管理 (`tech.forest_management`)
- 高炉冶炼 (`tech.blast_furnace`)
- 磁针导航 (`tech.magnetic_navigation`)
- 区域粮仓 (`tech.regional_granaries`)
- 水力机械 (`tech.water_power`)
- 木版印刷 (`tech.woodblock_printing`)
- 城市水务 (`tech.urban_waterworks`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.2%
- speed：`country.trade.speed_factor`：+6%
- logistics\_move：`country.military.logistics_move_factor`：+33.8%
- district\_limit\_bonus：`country.admin.district_limit_bonus`：+300%
- district\_radius\_bonus：`country.admin.district_radius_bonus`：+6000%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整logistics\_move\_factor。
  - 运行时消费者：`military_core_path.cpp:354`
  - 效果机制：该科技提升行政区划数量上限。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`
  - 效果机制：该科技提升行政区划辐射半径。
  - 运行时消费者：`NativeCountryRuntime::recompute_country_districts`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 骑兵战术 (`tech.military.mounted_warfare`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.mounted_warfare` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「马匹驯化」。
- 游牧放牧 (`tech.pastoralism`)：该科技需要先掌握 「游牧放牧」。
- 皮革鞣制 (`tech.hide_tanning`)：该科技需要先掌握 「皮革鞣制」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「马匹」（bio.horse）
  - 满足其一：
    - 已发现信号「牧场承载力」（resource.pasture）
    - 已发现信号「草原平原」（landform.steppe\_plain）

#### 效果摘要

部队速度 +10%；闪击参数 +12%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- speed：`country.military.speed_factor`：+10%
- blitz：`country.military.rule.blitz`：+12%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`military_core_path.cpp:777`
  - 效果机制：该科技调整blitz。
  - 运行时消费者：`military_core_war.cpp:335`

#### 被以下科技作为硬前置

- 牧业网络 (`tech.pastoral_networks`)：该科技需要先掌握 「骑兵战术」。

#### 主题路线后继

- 牧业网络 (`tech.pastoral_networks`)：该科技是后续节点「牧业网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 牧业网络 (`tech.pastoral_networks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.pastoral_networks` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 82000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`)；生态 · 草原 (\`route.ecology.steppe\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「马匹驯化」。
- 骑兵战术 (`tech.military.mounted_warfare`)：该科技需要先掌握 「骑兵战术」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「牧场承载力」（resource.pasture）
  - 已发现信号「干旱经验」（weather.drought）

#### 效果摘要

解锁建筑：养马场；建筑「马匹繁育营地」产出 +15%；部队速度 +5%；草地·农业产出 +8.6%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 4 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 马匹 (`horses`)
- **建筑 / 生产方式：** 养马场 (`horse_breeder`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **马匹**（`good`）：`good.horses` → `production_access` `unlock` `1.0`；`existing_binding`
- **养马场**（`building`）：`building.horse_breeder` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- horse\_breeding\_camp：`country.output.building.horse_breeding_camp_factor`：+15%
- speed：`country.military.speed_factor`：+5%
- agriculture：`country.output.terrain.grassland.agriculture_factor`：+8.6%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整horse\_breeding\_camp\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`military_core_path.cpp:777`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 畜种改良 (`tech.livestock_breeding`)：该科技需要先掌握 「牧业网络」。

#### 主题路线后继

- 畜种改良 (`tech.livestock_breeding`)：该科技是后续节点「畜种改良」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 军道 (`tech.military.military_roads`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.military_roads` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 全部路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 道路工程 (`tech.road_engineering`)：该科技需要先掌握 「道路工程」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「石料」（resource.stone）
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

本土行军 +25%；车队速度 +15%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- logistics\_move：`country.military.logistics_move_factor`：+25%
- supply\_transport：`country.military.supply_transport_factor`：+15%
  - 效果机制：该科技调整logistics\_move\_factor。
  - 运行时消费者：`military_core_path.cpp:354`
  - 效果机制：该科技调整supply\_transport\_factor。
  - 运行时消费者：`military_core_maintenance.inc:463`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 军需体系 (`tech.military.legion_logistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.legion_logistics` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 粮储 (\`route.institution.granary\`) |
| 全部路线 | 制度 · 粮储 (\`route.institution.granary\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 区域粮仓 (`tech.regional_granaries`)：该科技需要先掌握 「区域粮仓」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。
- 坩埚钢 (`tech.crucible_steel`)：该科技需要先掌握 「坩埚钢」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：军团营寨；补给消耗 -30%；背水一战参数 +8%；商品「弓箭」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 军团营寨 (`legion_fort`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **军团营寨**（`building`）：`building.legion_fort` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- supply\_consumption：`country.military.supply_consumption_factor`：×0.7
- last\_stand：`country.military.rule.last_stand`：+8%
- 弓箭：`country.output.good.bows_factor`：+8%
  - 效果机制：该科技调整supply\_consumption\_factor。
  - 运行时消费者：`military_core_maintenance.inc:34`
  - 效果机制：该科技调整last\_stand。
  - 运行时消费者：`military_core_war.cpp:328`
  - 效果机制：该科技调整bows（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 重骑兵 (`tech.military.heavy_cavalry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.heavy_cavalry` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 坩埚钢 (`tech.crucible_steel`)：该科技需要先掌握 「坩埚钢」。
- 马匹驯化 (`tech.horse_domestication`)：该科技需要先掌握 「马匹驯化」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「马匹」（bio.horse）
  - 已发现信号「牧场承载力」（resource.pasture）

#### 效果摘要

全国部队攻击 +8%；合围参数 +10%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+8%
- encirclement：`country.military.rule.encirclement`：+10%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`
  - 效果机制：该科技调整encirclement。
  - 运行时消费者：`military_core_war.cpp:347`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 攻城术 (`tech.military.siegecraft`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.siegecraft` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 全部路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「砌体建筑」。
- 高炉冶炼 (`tech.blast_furnace`)：该科技需要先掌握 「高炉冶炼」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「木材」（resource.timber）
  - 已发现信号「石料」（resource.stone）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）

#### 效果摘要

解锁物资：攻城与铜炮；解锁建筑：攻城与铸炮坊、城堡要塞；本国工事强度 +15%；合围参数 +10%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 攻城与铜炮 (`bronze_cannon`)
- **建筑 / 生产方式：** 攻城与铸炮坊 (`cannon_foundry`)；城堡要塞 (`citadel`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **攻城与铜炮**（`good`）：`good.bronze_cannon` → `production_access` `unlock` `1.0`；`existing_binding`
- **攻城与铸炮坊**（`building`）：`building.cannon_foundry` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **城堡要塞**（`building`）：`building.citadel` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- fortification：`country.military.fortification_factor`：+15%
- encirclement：`country.military.rule.encirclement`：+10%
  - 效果机制：该科技调整fortification\_factor。
  - 运行时消费者：`military_core_war.cpp:209`
  - 效果机制：该科技调整encirclement。
  - 运行时消费者：`military_core_war.cpp:347`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 山地灌溉 (`tech.mountain_irrigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mountain_irrigation` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 生态 · 高地 (\`route.ecology.highland\`) |
| 全部路线 | 生态 · 高地 (\`route.ecology.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技需要先掌握 「高地块茎农业」。
- 运河工程 (`tech.canal_engineering`)：该科技需要先掌握 「运河工程」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「梯田维护突破」（breakthrough.terrace\_maintenance）
  - 已发现信号「高原」（landform.high\_plateau）

#### 效果摘要

山地·农业产出 +40%

#### 机会成本

占用帝国时代的通用研究预算，延后同代的水利与粮储锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.mountain.agriculture_factor`：+40%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 磨坊网络 (`tech.mill_network`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mill_network` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.water\_wind |
| 主要路线 | 能源 · 水力 (\`route.energy.water\`) |
| 全部路线 | 能源 · 水力 (\`route.energy.water\`) |
| 开局能力标签 | 无 |
| 效果配置 | power |

#### 硬前置（决定研发资格）

- 水力机械 (`tech.water_power`)：该科技需要先掌握 「水力机械」。
- 风力机械 (`tech.wind_power`)：该科技需要先掌握 「风力机械」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「稳定风廊」（landform.stable\_wind\_corridor）

#### 效果摘要

平原·制造产出 +14.3%

#### 机会成本

占用帝国时代的通用研究预算，延后同代的水利与筑城锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.landform.plain.manufacturing_factor`：+14.3%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 圩田与海岸工程 (`tech.polder_engineering`)：该科技需要先掌握 「磨坊网络」。

#### 主题路线后继

- 圩田与海岸工程 (`tech.polder_engineering`)：该科技是后续节点「圩田与海岸工程」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 商队水权 (`tech.caravan_water_rights`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.caravan_water_rights` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.water\_wind |
| 主要路线 | 生态 · 绿洲 (\`route.ecology.oasis\`) |
| 全部路线 | 生态 · 绿洲 (\`route.ecology.oasis\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 旱作小麦田 (`tech.dryland_wheat_cultivation`)：该科技需要先掌握 「旱作小麦田」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「绿洲」（landform.oasis）
  - 已发现信号「骆驼」（bio.camel）

#### 效果摘要

商品「香料」贸易速度 +6.5%；贸易速度 +3.5%；旱作作物·旱灾损失 -2.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- speed：`country.trade.good.spices.speed_factor`：+6.5%
- speed：`country.trade.speed_factor`：+3.5%
- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+2.5%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`economy_runtime_trade_settlement.cpp:1426-1447`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 绿洲驿站 (`tech.oasis_caravan_junction`)：该科技需要先掌握 「tech.caravan\_water\_rights」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 林间休耕玉米 (`tech.forest_fallow_maize`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.forest_fallow_maize` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 全部路线 | 作物 · 玉米 (\`route.crop.maize\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 刀耕火种玉米 (`tech.swidden_maize_cultivation`)：该科技需要先掌握 「刀耕火种玉米」。
- 控制性用火 (`tech.controlled_burning`)：该科技需要先掌握 「控制性用火」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

肥沃土壤耗用 -4%；建筑「林缘轮垦谷田」产出 +12.5%；温带森林·农业产出 +12.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.fertile_soil.use_factor`：+4%
- swidden\_maize\_plot：`country.output.building.swidden_maize_plot_factor`：+12.5%
- agriculture：`country.output.terrain.forest.agriculture_factor`：+12.5%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整swidden\_maize\_plot\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高原梯田工程 (`tech.highland_terrace_works`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.highland_terrace_works` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 全部路线 | 地理 · 高地 (\`route.geography.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 高原田产 (`tech.highland_plot_yield`)：该科技需要先掌握 「tech.highland\_plot\_yield」。
- 坡地梯田农业 (`tech.slope_terrace_agriculture`)：该科技需要先掌握 「tech.slope\_terrace\_agriculture」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

丘陵·农业产出 +20%；高原·农业产出 +2.6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.landform.hill.agriculture_factor`：+20%
- agriculture：`country.output.landform.plateau.agriculture_factor`：+2.6%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 丘陵采石 (`tech.hill_stone_quarrying`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hill_stone_quarrying` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 地理 · 丘陵 (\`route.geography.hill\`) |
| 全部路线 | 地理 · 丘陵 (\`route.geography.hill\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 采石与琢石 (`tech.stone_quarrying`)：该科技需要先掌握「采石与琢石」。

#### 发现启发（仅用于揭示）

- 已完成科技「采石与琢石」（tech.stone\_quarrying）

#### 效果摘要

丘陵·采掘产出 +22.1%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.hill.extractive_factor`：+22.1%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 丘陵采石伐木 (`tech.hill_quarry_timber`)：该科技需要先掌握 「tech.hill\_stone\_quarrying」。

#### 主题路线后继

- 丘陵采石伐木 (`tech.hill_quarry_timber`)：该科技是后续节点「丘陵采石伐木」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 丘陵采石伐木 (`tech.hill_quarry_timber`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hill_quarry_timber` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 地理 · 丘陵 (\`route.geography.hill\`) |
| 全部路线 | 地理 · 丘陵 (\`route.geography.hill\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 丘陵采石 (`tech.hill_stone_quarrying`)：该科技需要先掌握 「tech.hill\_stone\_quarrying」。
- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「手工锯木」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

丘陵·采掘产出 +12%；温带森林·制造产出 +15.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.hill.extractive_factor`：+12%
- manufacturing：`country.output.terrain.forest.manufacturing_factor`：+15.5%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 矿坑用材 (`tech.merged_mine_timber`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.merged_mine_timber` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 46000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「手工锯木」。
- 矿井木支护 (`tech.mine_timbering`)：该科技需要先掌握 「矿井木支护」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

铁矿耗用 -10%；采掘部门产出 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.iron_ore.use_factor`：+10%
- extractive：`country.output.extractive_factor`：+10%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 草原商道 (`tech.steppe_caravan_corridor`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steppe_caravan_corridor` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 全部路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 草原牧用 (`tech.steppe_pasture_use`)：该科技需要先掌握 「tech.steppe\_pasture\_use」。
- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「骆驼」（bio.camel）
  - 已发现信号「草原平原」（landform.steppe\_plain）
  - 已发现信号「草原」（landform.grassland）

#### 效果摘要

商品「马匹」贸易容量 +8%；商品「羊毛」贸易速度 +6.5%；建筑「养马场」产出 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.good.horses.capacity_factor`：+8%
- speed：`country.trade.good.wool.speed_factor`：+6.5%
- horse\_breeder：`country.output.building.horse_breeder_factor`：+10%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`economy_runtime_trade.cpp:760-783`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`economy_runtime_trade_settlement.cpp:1426-1447`
  - 效果机制：该科技调整horse\_breeder\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 草场租约 (`tech.steppe_soil_lease`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steppe_soil_lease` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 25000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 全部路线 | 生态 · 草原 (\`route.ecology.steppe\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

肥沃土壤耗用 -5%；牧场畜牧·寒害损失 -6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.fertile_soil.use_factor`：+5%
- cold\_stress\_loss：`country.climate.profile.pasture_livestock.cold_stress_loss_factor`：+6%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高炉厂 (`app.blast_furnace_works`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.blast_furnace_works` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 高炉冶炼 (`tech.blast_furnace`)：该知识是此产业交汇自动生效的必要条件。
- 块炼铁 (`tech.iron_smelting`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 高炉厂 (`blast_furnace_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 特许大学 (`app.chartered_university`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.chartered_university` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 特许大学 (`tech.chartered_universities`)：该知识是此产业交汇自动生效的必要条件。
- 窑烧控制 (`tech.kiln_firing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 特许大学 (`chartered_university`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 宫廷裁缝坊 (`app.court_tailor`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.court_tailor` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 行会学徒制 (`tech.guild_apprenticeship`)：该知识是此产业交汇自动生效的必要条件。
- 手工纺纱 (`tech.hand_spinning`)：该知识是此产业交汇自动生效的必要条件。
- 狩猎 (`tech.hunting`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 宫廷裁缝坊 (`court_tailor`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家具行会工坊 (`app.guild_hall`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.guild_hall` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 行业组织 (`tech.guild_organization`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 家具行会工坊 (`guild_hall`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 养马场 (`app.horse_breeder`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.horse_breeder` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 马匹驯化 (`tech.horse_domestication`)：该知识是此产业交汇自动生效的必要条件。
- 牧业网络 (`tech.pastoral_networks`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 养马场 (`horse_breeder`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 谷物庄园 (`app.landed_estate`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.landed_estate` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 庄园谷物核算 (`tech.estate_cereal_management`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 野生玉米采集 (`tech.wild_maize_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 谷物庄园 (`landed_estate`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 水力锯木场 (`app.method_lumber_plant_r4`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_lumber_plant_r4` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 森林管理 (`tech.forest_management`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 水力机械 (`tech.water_power`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 水力锯木场 (`method_lumber_plant_r4`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 碎布造纸工坊 (`app.rag_paper_workshop`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.rag_paper_workshop` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 破布纸 (`tech.rag_paper_making`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 碎布造纸工坊 (`rag_paper_workshop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 制皂工坊 (`app.soap_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.soap_plant` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 畜群管理 (`tech.herd_management`)：该知识是此产业交汇自动生效的必要条件。
- 盐渍保存 (`tech.salt_preservation`)：该知识是此产业交汇自动生效的必要条件。
- 城市卫生 (`tech.urban_sanitation`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 制皂工坊 (`soap_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 裁缝铺 (`app.tailor_shop`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.tailor_shop` |
| 时代 | 帝国时代 (`empire`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 纤维捻制 (`tech.fiber_twisting`)：该知识是此产业交汇自动生效的必要条件。
- 行业组织 (`tech.guild_organization`)：该知识是此产业交汇自动生效的必要条件。
- 手工纺纱 (`tech.hand_spinning`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 裁缝铺 (`tailor_shop`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-5"></a>
## 探索时代

共 37 项研究科技、7 项自动应用，科技研究成本范围 60000-196000；时代里程碑：洲际网络 (`tech.global_exchange`)。

### 橡胶树辨识 (`tech.rubber_identification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rubber_identification` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「橡胶树」（bio.rubber）
  - 已发现信号「橡胶样本接触」（contact.rubber）

#### 效果摘要

科学领域研究效率 +8%；采掘部门产出 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+8%
- extractive：`country.output.extractive_factor`：+6%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 野生割胶 (`tech.wild_latex_tapping`)：该科技需要先掌握 「橡胶树辨识」。

#### 主题路线后继

- 野生割胶 (`tech.wild_latex_tapping`)：该科技是后续节点「野生割胶」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野生割胶 (`tech.wild_latex_tapping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wild_latex_tapping` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 橡胶树辨识 (`tech.rubber_identification`)：该科技需要先掌握 「橡胶树辨识」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

热带雨林·农业产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 1 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 天然橡胶加工 (`tech.rubber_working`)：该科技需要先掌握 「野生割胶」。

#### 主题路线后继

- 天然橡胶加工 (`tech.rubber_working`)：该科技是后续节点「天然橡胶加工」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 天然橡胶加工 (`tech.rubber_working`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rubber_working` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 野生割胶 (`tech.wild_latex_tapping`)：该科技需要先掌握 「野生割胶」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「橡胶树」（bio.rubber）
  - 已发现信号「橡胶样本接触」（contact.rubber）

#### 效果摘要

解锁物资：橡胶；解锁建筑：野生割胶营地；制造部门产出 +8%；国内贸易容量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 橡胶 (`natural_rubber`)
- **建筑 / 生产方式：** 野生割胶营地 (`rubber_tapping_camp`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **橡胶**（`good`）：`good.natural_rubber` → `production_access` `unlock` `1.0`；`existing_binding`
- **野生割胶营地**（`building`）：`building.rubber_tapping_camp` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+8%
- capacity：`country.trade.capacity_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 乳胶烟熏凝固 (`tech.latex_smoke_coagulation`)：该科技需要先掌握 「天然橡胶加工」。

#### 主题路线后继

- 乳胶烟熏凝固 (`tech.latex_smoke_coagulation`)：该科技是后续节点「乳胶烟熏凝固」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 乳胶烟熏凝固 (`tech.latex_smoke_coagulation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.latex_smoke_coagulation` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 天然橡胶加工 (`tech.rubber_working`)：该科技需要先掌握 「天然橡胶加工」。
- 火种控制 (`tech.fire_control`)：该科技需要先掌握 「火种控制」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「橡胶树」（bio.rubber）
  - 已发现信号「橡胶样本接触」（contact.rubber）

#### 效果摘要

可利用资源：种植园承载力；热带雨林·农业产出 +8.2%；商品「橡胶」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 2 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 种植园承载力 (`plantation_land`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 汽车厂 (`automobiles_plant`)

#### 结构化内容效果

- **种植园承载力**（`resource`）：`resource.plantation_land` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+8.2%
- 橡胶：`country.output.good.natural_rubber_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整natural\_rubber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地图学 (`tech.cartography`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cartography` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 制度 · 测绘 (\`route.institution.survey\`) |
| 全部路线 | 制度 · 测绘 (\`route.institution.survey\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 文字 (`tech.writing`)：该科技需要先掌握 「文字」。
- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握 「度量衡」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「外国舰船或远洋船体接触」（contact.maritime\_vessel）
  - 已发现信号「山地」（landform.mountain）

#### 效果摘要

国内贸易容量 +20%；贸易速度 +18%；科学领域研究效率 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+20%
- speed：`country.trade.speed_factor`：+18%
- science\_efficiency：`country.research.science_efficiency`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「地图学」。
- 土地测量 (`tech.land_surveying`)：该科技需要先掌握 「地图学」。
- 地产测绘 (`tech.property_cadastre`)：该科技需要先掌握 「地图学」。
- 军事测绘 (`tech.military.military_cartography`)：该科技需要先掌握 「地图学」。
- 地理信息系统 (`tech.geographic_information_systems`)：该科技需要先掌握 「地图学」。

#### 主题路线后继

- 军事测绘 (`tech.military.military_cartography`)：该科技是后续节点「军事测绘」的直接前置。
- 地理信息系统 (`tech.geographic_information_systems`)：该科技是后续节点「地理信息系统」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 螺旋压印 (`tech.screw_press_printing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.screw_press_printing` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 印刷 (\`route.institution.printing\`) |
| 全部路线 | 制度 · 印刷 (\`route.institution.printing\`)；工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 活字印刷 (`tech.movable_type_printing`)：该科技需要先掌握 「活字印刷」。

#### 发现启发（仅用于揭示）

- 已发现信号「人口规模 12500」（development.population.12500\_360d）

#### 效果摘要

研究成本 -12%；知识部门产出 +12%；商品「纸张」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 主食加工厂 (`staple_food_plant`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.research.cost_factor`：+12%
- knowledge：`country.output.knowledge_factor`：+12%
- 纸张：`country.output.good.paper_factor`：+8%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整paper（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「螺旋压印」。
- 机械印刷 (`tech.mechanized_printing`)：该科技需要先掌握 「螺旋压印」。

#### 主题路线后继

- 实验科学 (`tech.experimental_science`)：该科技是后续节点「实验科学」的直接前置。
- 机械印刷 (`tech.mechanized_printing`)：该科技是后续节点「机械印刷」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 火药武器 (`tech.gunpowder_weapons`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.gunpowder_weapons` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 全部路线 | 资源 · 硝石 (\`route.resource.saltpeter\`)；资源 · 硫 (\`route.resource.sulfur\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 火药配制 (`tech.gunpowder_formulation`)：该科技需要先掌握 「火药配制」。
- 铜锡配比与铸造 (`tech.bronze_casting`)：该科技需要先掌握 「铜锡配比与铸造」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「硫磺」（resource.sulfur）
  - 已发现信号「硝石」（resource.saltpeter）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）

#### 效果摘要

解锁物资：常规弹药、炸药、早期火枪；解锁建筑：常规弹药厂、炸药厂、火枪坊

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 常规弹药 (`cartridges`)；炸药 (`explosives`)；早期火枪 (`matchlocks`)
- **建筑 / 生产方式：** 常规弹药厂 (`cartridge_works`)；炸药厂 (`explosives_plant`)；火枪坊 (`gunsmithy`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 铝土矿 (`bauxite_collector`)；深井盐矿 (`industrial_salt_mine`)；战略矿山 (`rare_earth_collector`)

#### 结构化内容效果

- **常规弹药**（`good`）：`good.cartridges` → `production_access` `unlock` `1.0`；`existing_binding`
- **炸药**（`good`）：`good.explosives` → `production_access` `unlock` `1.0`；`existing_binding`
- **早期火枪**（`good`）：`good.matchlocks` → `production_access` `unlock` `1.0`；`existing_binding`
- **常规弹药厂**（`building`）：`building.cartridge_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **炸药厂**（`building`）：`building.explosives_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **火枪坊**（`building`）：`building.gunsmithy` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 野战火炮 (`tech.military.field_artillery`)：该科技需要先掌握 「火药武器」。
- 棱堡 (`tech.military.star_forts`)：该科技需要先掌握 「火药武器」。

#### 主题路线后继

- 野战火炮 (`tech.military.field_artillery`)：该科技是后续节点「野战火炮」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 深井采矿 (`tech.deep_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.deep_mining` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 矿井通风 (`tech.mine_ventilation`)：该科技需要先掌握 「矿井通风」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「铜矿」（resource.copper\_ore）
  - 已发现信号「金矿」（resource.gold\_ore）
  - 已发现信号「银矿」（resource.silver\_ore）

#### 效果摘要

采掘部门产出 +12%；全社会自然资源耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+12%
- use：`country.resource.use_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 井筒开掘 (`tech.shaft_sinking`)：该科技需要先掌握 「深井采矿」。
- 矿井排水 (`tech.mine_drainage`)：该科技需要先掌握 「深井采矿」。
- 地质勘探 (`tech.geological_prospecting`)：该科技需要先掌握 「深井采矿」。

#### 主题路线后继

- 井筒开掘 (`tech.shaft_sinking`)：该科技是后续节点「井筒开掘」的直接前置。
- 矿井排水 (`tech.mine_drainage`)：该科技是后续节点「矿井排水」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 复式记账 (`tech.double_entry_bookkeeping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.double_entry_bookkeeping` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 汇票与票据 (`tech.bills_of_exchange`)：该科技需要先掌握 「汇票与票据」。

#### 发现启发（仅用于揭示）

- 已发现信号「贸易伙伴 1 个」（development.trade.partners\_1）

#### 效果摘要

全社会生产投入 -5%；国内贸易容量 +12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+5%
- capacity：`country.trade.capacity_factor`：+12%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 商业农庄 (`tech.commercial_estates`)：该科技需要先掌握 「复式记账」。
- 商业租佃 (`tech.commercial_tenancy`)：该科技需要先掌握 「复式记账」。
- 特许商社 (`tech.chartered_companies`)：该科技需要先掌握 「复式记账」。
- 政治经济学 (`tech.political_economy`)：该科技需要先掌握 「复式记账」。

#### 主题路线后继

- 商业农庄 (`tech.commercial_estates`)：该科技是后续节点「商业农庄」的直接前置。
- 特许商社 (`tech.chartered_companies`)：该科技是后续节点「特许商社」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 商业网络 (`tech.mercantile_networks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mercantile_networks` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 贸易 · 海运 (\`route.trade.maritime\`) |
| 全部路线 | 贸易 · 海运 (\`route.trade.maritime\`)；制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。
- 货币 (`tech.currency`)：该科技需要先掌握 「货币」。

#### 发现启发（仅用于揭示）

- 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

国内贸易容量 +18%；贸易速度 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+18%
- speed：`country.trade.speed_factor`：+10%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 特许商社 (`tech.chartered_companies`)：该科技需要先掌握 「商业网络」。
- 商品作物管理 (`tech.commodity_crop_management`)：该科技需要先掌握 「商业网络」。
- 手工工场 (`tech.manufactory_system`)：该科技需要先掌握 「商业网络」。

#### 主题路线后继

- 特许商社 (`tech.chartered_companies`)：该科技是后续节点「特许商社」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 远洋航海 (`tech.oceanic_navigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oceanic_navigation` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 地图学 (`tech.cartography`)：该科技需要先掌握 「地图学」。
- 天文导航 (`tech.celestial_navigation`)：该科技需要先掌握 「天文导航」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「外国舰船或远洋船体接触」（contact.maritime\_vessel）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

解锁物资：远洋船舶；解锁建筑：远洋造船厂；国内贸易容量 +22%；贸易速度 +18%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 远洋船舶 (`oceanic_vessels`)
- **建筑 / 生产方式：** 远洋造船厂 (`oceanic_shipyard`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 蒸汽航运船坞 (`method_steam_shipping`)

#### 结构化内容效果

- **远洋船舶**（`good`）：`good.oceanic_vessels` → `production_access` `unlock` `1.0`；`existing_binding`
- **远洋造船厂**（`building`）：`building.oceanic_shipyard` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+22%
- speed：`country.trade.speed_factor`：+18%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 远洋船舶设计 (`tech.oceanic_ship_design`)：该科技需要先掌握 「远洋航海」。
- 远洋补给 (`tech.oceanic_provisioning`)：该科技需要先掌握 「远洋航海」。
- 远洋运兵 (`tech.military.naval_transport`)：该科技需要先掌握 「远洋航海」。
- 精密仪器 (`tech.precision_instruments`)：该科技需要先掌握 「远洋航海」。
- 港口腹地 (`tech.port_hinterland_grid`)：该科技需要先掌握 「远洋航海」。

#### 主题路线后继

- 远洋船舶设计 (`tech.oceanic_ship_design`)：该科技是后续节点「远洋船舶设计」的直接前置。
- 远洋运兵 (`tech.military.naval_transport`)：该科技是后续节点「远洋运兵」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 远洋船舶设计 (`tech.oceanic_ship_design`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oceanic_ship_design` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 贸易 · 海运 (\`route.trade.maritime\`) |
| 全部路线 | 贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「远洋航海」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识就业 250」（development.employment.knowledge.250\_360d）

#### 效果摘要

开启航道：深海运输走廊；商品「远洋船舶」产量 +26.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **深海运输走廊**（`runtime`）：`NativeEconomyRuntime.water_capability` → `deep_sea_corridor` `unlock` `1.0`；`runtime_consumed`

#### 永久 Modifier 条款

- oceanic\_vessels：`country.output.good.oceanic_vessels_factor`：+26.5%
  - 效果机制：该科技调整oceanic\_vessels\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 海岸船厂 (`tech.coastal_shipyards`)：该科技需要先掌握 「远洋船舶设计」。
- 转口港 (`tech.entrepot_port`)：该科技需要先掌握 「远洋船舶设计」。
- 远洋渔业 (`tech.merged_distant_water_fishery`)：该科技需要先掌握 「远洋船舶设计」。
- 水产养殖 (`tech.aquaculture`)：该科技需要先掌握 「远洋船舶设计」。

#### 主题路线后继

- 海岸船厂 (`tech.coastal_shipyards`)：该科技是后续节点「海岸船厂」的直接前置。
- 水产养殖 (`tech.aquaculture`)：该科技是后续节点「水产养殖」的直接前置。
- 转口港 (`tech.entrepot_port`)：该科技是后续节点「转口港」的直接前置。
- 远洋渔业 (`tech.merged_distant_water_fishery`)：该科技是后续节点「远洋渔业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 海岸船厂 (`tech.coastal_shipyards`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coastal_shipyards` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 远洋船舶设计 (`tech.oceanic_ship_design`)：该科技需要先掌握 「远洋船舶设计」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「外国舰船或远洋船体接触」（contact.maritime\_vessel）
  - 已发现信号「风暴潮经验」（weather.storm\_surge）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

全国建设成本 -8%；国内贸易容量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 蒸汽航运船坞 (`method_steam_shipping`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.construction.cost_factor`：+8%
- capacity：`country.trade.capacity_factor`：+12%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 商业农庄 (`tech.commercial_estates`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.commercial_estates` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 复式记账 (`tech.double_entry_bookkeeping`)：该科技需要先掌握 「复式记账」。
- 庄园谷物核算 (`tech.estate_cereal_management`)：该科技需要先掌握 「庄园谷物核算」。

#### 发现启发（仅用于揭示）

- 已发现信号「累计贸易量 100」（development.trade.quantity\_100）

#### 效果摘要

解锁建筑：药材种植园；国内贸易容量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 药材 (`medicinal_herbs`)
- **建筑 / 生产方式：** 药材种植园 (`medicinal_herbs_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **药材**（`good`）：`good.medicinal_herbs` → `production_access` `unlock` `1.0`；`existing_binding`
- **药材种植园**（`building`）：`building.medicinal_herbs_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 机械计时 (`tech.mechanical_timekeeping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanical_timekeeping` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 天文历法 (`tech.celestial_calendars`)：该科技需要先掌握 「天文历法」。
- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握「度量衡」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）

#### 效果摘要

工程领域研究效率 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- engineering\_efficiency：`country.research.engineering_efficiency`：+8%
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 精密测量 (`tech.precision_measurement`)：该科技需要先掌握 「机械计时」。
- 精密工程 (`tech.precision_engineering`)：该科技需要先掌握 「机械计时」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 井筒开掘 (`tech.shaft_sinking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.shaft_sinking` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 深井采矿 (`tech.deep_mining`)：该科技需要先掌握 「深井采矿」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「金矿」（resource.gold\_ore）
  - 已发现信号「银矿」（resource.silver\_ore）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

解锁建筑：金矿、银矿；裂谷·采掘产出 +40%；荒原·采掘产出 +31.1%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 黄金 (`gold`)；白银 (`silver`)
- **建筑 / 生产方式：** 金矿 (`gold_mine`)；银矿 (`silver_mine`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **黄金**（`good`）：`good.gold` → `production_access` `unlock` `1.0`；`existing_binding`
- **白银**（`good`）：`good.silver` → `production_access` `unlock` `1.0`；`existing_binding`
- **金矿**（`building`）：`building.gold_mine` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **银矿**（`building`）：`building.silver_mine` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.landform.rift_valley.extractive_factor`：+40%
- extractive：`country.output.terrain.badlands.extractive_factor`：+31.1%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 矿井排水 (`tech.mine_drainage`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mine_drainage` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 深井采矿 (`tech.deep_mining`)：该科技需要先掌握 「深井采矿」。

#### 发现启发（仅用于揭示）

- 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

盐滩·采掘产出 +22.8%；沙漠·采掘产出 +16%；商品「铜矿石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.salt_flat.extractive_factor`：+22.8%
- extractive：`country.output.terrain.desert.extractive_factor`：+16%
- 铜矿石：`country.output.good.copper_ore_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整copper\_ore（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 大气式蒸汽机 (`tech.atmospheric_engine`)：该科技需要先掌握 「矿井排水」。
- 蒸汽抽水 (`tech.steam_pumping`)：该科技需要先掌握 「矿井排水」。

#### 主题路线后继

- 大气式蒸汽机 (`tech.atmospheric_engine`)：该科技是后续节点「大气式蒸汽机」的直接前置。
- 蒸汽抽水 (`tech.steam_pumping`)：该科技是后续节点「蒸汽抽水」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 商业租佃 (`tech.commercial_tenancy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.commercial_tenancy` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 复式记账 (`tech.double_entry_bookkeeping`)：该科技需要先掌握 「复式记账」。
- 习惯佃作 (`tech.customary_tenancy`)：该科技需要先掌握 「习惯佃作」。

#### 发现启发（仅用于揭示）

- 已发现信号「人口规模 12500」（development.population.12500\_360d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 契约劳工制度 (`tech.indentured_contracts`)：该科技需要先掌握 「商业租佃」。
- 长期租约 (`tech.long_term_leases`)：该科技需要先掌握 「商业租佃」。

#### 主题路线后继

- 长期租约 (`tech.long_term_leases`)：该科技是后续节点「长期租约」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 特许商社 (`tech.chartered_companies`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.chartered_companies` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 商业网络 (`tech.mercantile_networks`)：该科技需要先掌握 「商业网络」。
- 复式记账 (`tech.double_entry_bookkeeping`)：该科技需要先掌握 「复式记账」。

#### 发现启发（仅用于揭示）

- 已发现信号「贸易商品 2 类」（development.trade.goods\_2）

#### 效果摘要

国内贸易容量 +20%；贸易速度 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+20%
- speed：`country.trade.speed_factor`：+12%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 保险与精算 (`tech.actuarial_insurance`)：该科技需要先掌握 「特许商社」。

#### 主题路线后继

- 保险与精算 (`tech.actuarial_insurance`)：该科技是后续节点「保险与精算」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 商品作物管理 (`tech.commodity_crop_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.commodity_crop_management` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 全部路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 棉花园圃 (`tech.cotton_gardening`)：该科技需要先掌握 「棉花园圃」。
- 商业网络 (`tech.mercantile_networks`)：该科技需要先掌握 「商业网络」。

#### 发现启发（仅用于揭示）

- 已发现信号「贸易伙伴 1 个」（development.trade.partners\_1）

#### 效果摘要

解锁建筑：橡胶种植园；农业部门产出 +4.4%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 橡胶 (`natural_rubber`)
- **建筑 / 生产方式：** 橡胶种植园 (`rubber_tree_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 橡胶种植园 (`rubber_tree_collector`)

#### 结构化内容效果

- **橡胶**（`good`）：`good.natural_rubber` → `production_access` `unlock` `1.0`；`existing_binding`
- **橡胶种植园**（`building`）：`building.rubber_tree_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+4.4%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 种植园庄园管理 (`tech.estate_plantation_management`)：该科技需要先掌握 「商品作物管理」。

#### 主题路线后继

- 种植园庄园管理 (`tech.estate_plantation_management`)：该科技是后续节点「种植园庄园管理」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 远洋补给 (`tech.oceanic_provisioning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oceanic_provisioning` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 贸易 · 海运 (\`route.trade.maritime\`) |
| 全部路线 | 贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「远洋航海」。
- 食物储藏 (`tech.food_storage`)：该科技需要先掌握「食物储藏」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：远洋渔场；建筑「远洋渔场」产出 +21.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 鱼类 (`fish`)
- **建筑 / 生产方式：** 远洋渔场 (`method_marine_fish_collector_r4`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **鱼类**（`good`）：`good.fish` → `production_access` `unlock` `1.0`；`existing_binding`
- **远洋渔场**（`building`）：`building.method_marine_fish_collector_r4` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- method\_marine\_fish\_collector\_r4：`country.output.building.method_marine_fish_collector_r4_factor`：+21.5%
  - 效果机制：该科技调整method\_marine\_fish\_collector\_r4\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 跨区域植物学 (`tech.interregional_botany`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.interregional_botany` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 全部路线 | 作物 · 交流 (\`route.crop.exchange\`)；制度 · 测绘 (\`route.institution.survey\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 自然哲学 (`tech.natural_philosophy`)：该科技需要先掌握 「自然哲学」。

#### 发现启发（仅用于揭示）

- 已发现信号「农业就业 250」（development.employment.agriculture.250\_360d）

#### 效果摘要

农业领域研究效率 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 农艺交换 (`tech.agronomic_exchange`)：该科技需要先掌握 「跨区域植物学」。
- 科学分类 (`tech.scientific_classification`)：该科技需要先掌握 「跨区域植物学」。

#### 主题路线后继

- 科学分类 (`tech.scientific_classification`)：该科技是后续节点「科学分类」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 农艺交换 (`tech.agronomic_exchange`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.agronomic_exchange` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 全部路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 集约轮作 (`tech.intensive_crop_rotation`)：该科技需要先掌握 「集约轮作」。
- 跨区域植物学 (`tech.interregional_botany`)：该科技需要先掌握 「跨区域植物学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「两类商品作物形成产出」（development.commodity\_crop\_variety\_2）
  - 已发现信号「贸易商品 2 类」（development.trade.goods\_2）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

农业部门产出 +6.7%；全社会生产投入 -0.9%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+6.7%
- input：`country.production.input_factor`：+0.9%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 农业改良 (`tech.agricultural_improvement`)：该科技需要先掌握 「农艺交换」。
- 土壤实验 (`tech.soil_experimentation`)：该科技需要先掌握 「农艺交换」。
- 畜种改良 (`tech.livestock_breeding`)：该科技需要先掌握 「农艺交换」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 洲际网络 (`tech.global_exchange`)

### 作物移植适应 (`tech.crop_transplantation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.crop_transplantation` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 全部路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 集约轮作 (`tech.intensive_crop_rotation`)：该科技需要先掌握 「集约轮作」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识就业 250」（development.employment.knowledge.250\_360d）

#### 效果摘要

农业部门产出 +4.4%；农业领域研究效率 +8%；种植园作物·寒害损失 -10%；种植园作物·热害损失 -10%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+4.4%
- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- cold\_stress\_loss：`country.climate.profile.plantation_crop.cold_stress_loss_factor`：+10%
- heat\_stress\_loss：`country.climate.profile.plantation_crop.heat_stress_loss_factor`：+10%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 契约劳工制度 (`tech.indentured_contracts`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.indentured_contracts` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 商业租佃 (`tech.commercial_tenancy`)：该科技需要先掌握 「商业租佃」。

#### 发现启发（仅用于揭示）

- 已发现信号「贸易商品 2 类」（development.trade.goods\_2）

#### 效果摘要

社会领域研究效率 +18.3%；商品「植物纤维」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+18.3%
- 植物纤维：`country.output.good.flax_fiber_factor`：+8%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整flax\_fiber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 种植园庄园管理 (`tech.estate_plantation_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.estate_plantation_management` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`)；制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 商品作物管理 (`tech.commodity_crop_management`)：该科技需要先掌握 「商品作物管理」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「两类商品作物形成产出」（development.commodity\_crop\_variety\_2）
  - 已发现信号「商品作物设施稳定经营」（development.commodity\_crop\_facilities\_4\_180d）

#### 效果摘要

解锁建筑：棉花种植园、香料种植园

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 棉花 (`cotton_fiber`)；香料 (`spices`)
- **建筑 / 生产方式：** 棉花种植园 (`cotton_collector`)；香料种植园 (`spice_plants_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **棉花**（`good`）：`good.cotton_fiber` → `production_access` `unlock` `1.0`；`existing_binding`
- **香料**（`good`）：`good.spices` → `production_access` `unlock` `1.0`；`existing_binding`
- **棉花种植园**（`building`）：`building.cotton_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **香料种植园**（`building`）：`building.spice_plants_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 种植园加工 (`tech.plantation_processing`)：该科技需要先掌握 「种植园庄园管理」。

#### 主题路线后继

- 种植园加工 (`tech.plantation_processing`)：该科技是后续节点「种植园加工」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 手工工场 (`tech.manufactory_system`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.manufactory_system` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 行会 (\`route.institution.guild\`) |
| 全部路线 | 制度 · 行会 (\`route.institution.guild\`)；工艺 · 工厂 (\`route.craft.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 行会学徒制 (`tech.guild_apprenticeship`)：该科技需要先掌握 「行会学徒制」。
- 商业网络 (`tech.mercantile_networks`)：该科技需要先掌握 「商业网络」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「日用器皿」产量 +6%；商品「衣物」产量 +6%

#### 机会成本

占用社会研究预算，工场需要稳定的原料供应与商人资本。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 日用器皿：`country.output.good.pottery_factor`：+6%
- 衣物：`country.output.good.clothing_factor`：+6%
  - 效果机制：该科技调整pottery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整clothing（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 流水线组织 (`tech.assembly_line`)：该科技需要先掌握 「手工工场」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 洲际网络 (`tech.global_exchange`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.global_exchange` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 196000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | branch |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 交流 (\`route.crop.exchange\`) |
| 全部路线 | 作物 · 交流 (\`route.crop.exchange\`)；贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.2%；国内贸易容量 +12%；贸易理念点 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 5 后的生产方式依赖专用资本、岗位或地理条件

#### 里程碑候选

需要完成下列 11 项候选中的任意 5 项：
- 农艺交换 (`tech.agronomic_exchange`)
- 机械计时 (`tech.mechanical_timekeeping`)
- 地图学 (`tech.cartography`)
- 复式记账 (`tech.double_entry_bookkeeping`)
- 远洋船舶设计 (`tech.oceanic_ship_design`)
- 跨区域植物学 (`tech.interregional_botany`)
- 特许商社 (`tech.chartered_companies`)
- 远洋航海 (`tech.oceanic_navigation`)
- 海岸船厂 (`tech.coastal_shipyards`)
- 商业农庄 (`tech.commercial_estates`)
- 商品作物管理 (`tech.commodity_crop_management`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.2%
- capacity：`country.trade.capacity_factor`：+12%
- point\_trade：`country.ideology.point_trade_factor`：+8%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整point\_trade\_factor。
  - 运行时消费者：`ideology_runtime_offers.cpp:347-348`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 野战火炮 (`tech.military.field_artillery`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.field_artillery` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 军事 · 火炮 (\`route.military.ordnance\`) |
| 全部路线 | 军事 · 火炮 (\`route.military.ordnance\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 火药武器 (`tech.gunpowder_weapons`)：该科技需要先掌握 「火药武器」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「铁矿」（resource.iron\_ore）
  - 已发现信号「铜矿」（resource.copper\_ore）
  - 已发现信号「锡矿」（resource.tin\_ore）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）

#### 效果摘要

全国部队攻击 +6%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+6%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 棱堡 (`tech.military.star_forts`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.star_forts` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 全部路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 火药武器 (`tech.gunpowder_weapons`)：该科技需要先掌握 「火药武器」。
- 砌体建筑 (`tech.masonry`)：该科技需要先掌握 「砌体建筑」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「石料」（resource.stone）
  - 已发现信号「石灰岩」（resource.limestone）
  - 已发现信号「聚落等级 4」（development.settlement.tier\_4\_720d）

#### 效果摘要

解锁建筑：棱堡；本国工事强度 +20%；寸土不让参数 +10%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 棱堡 (`star_fort`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **棱堡**（`building`）：`building.star_fort` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- fortification：`country.military.fortification_factor`：+20%
- hold\_the\_line：`country.military.rule.hold_the_line`：+10%
  - 效果机制：该科技调整fortification\_factor。
  - 运行时消费者：`military_core_war.cpp:209`
  - 效果机制：该科技调整hold\_the\_line。
  - 运行时消费者：`military_core_war.cpp:341`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 远洋运兵 (`tech.military.naval_transport`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.naval_transport` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 制度 · 远洋 (\`route.institution.ocean\`) |
| 全部路线 | 制度 · 远洋 (\`route.institution.ocean\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「远洋航海」。
- 近海运兵 (`tech.military.coastal_transport`)：该科技需要先掌握 「近海运兵」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海岸」（landform.coast）
  - 已发现信号「海岸河口」（landform.coastal\_estuary）
  - 已发现信号「外国舰船或远洋船体接触」（contact.maritime\_vessel）
  - 已发现信号「河湖水系」（landform.freshwater\_access）

#### 效果摘要

海运运力 +25%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- naval\_transport：`country.military.naval_transport_factor`：+25%
  - 效果机制：该科技调整naval\_transport\_factor。
  - 运行时消费者：`military_core_path.cpp:340`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 粒状火药 (`tech.military.corned_powder`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.corned_powder` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 全部路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 火药配制 (`tech.gunpowder_formulation`)：该科技需要先掌握 「火药配制」。
- 水力机械 (`tech.water_power`)：该科技需要先掌握 「水力机械」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「军用发射药」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 军用发射药：`country.output.good.black_powder_factor`：+8%
  - 效果机制：该科技调整black\_powder（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机械制药 (`tech.military.powder_milling`)：该科技需要先掌握 「粒状火药」。
- 操典 (`tech.military.drill_regulations`)：该科技需要先掌握 「粒状火药」。

#### 主题路线后继

- 机械制药 (`tech.military.powder_milling`)：该科技是后续节点「机械制药」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 硝田制硝 (`tech.military.nitre_beds`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.nitre_beds` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 全部路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 火药配制 (`tech.gunpowder_formulation`)：该科技需要先掌握 「火药配制」。
- 发酵保存 (`tech.fermentation`)：该科技需要先掌握 「发酵保存」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「硝石」（resource.saltpeter）
  - 已发现信号「牛」（bio.cattle）
  - 已发现信号「猪」（bio.pig）

#### 效果摘要

商品「硫磺」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 硫磺：`country.output.good.sulfur_factor`：+8%
  - 效果机制：该科技调整sulfur（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 精密测量 (`tech.precision_measurement`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.precision_measurement` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 机械计时 (`tech.mechanical_timekeeping`)：该科技需要先掌握 「机械计时」。
- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握 「度量衡」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）

#### 效果摘要

「金属工具制造」系列建筑产出 +12%；全国建设成本 -6%

#### 机会成本

占用探索时代的通用研究预算，延后同代的航海与种植园锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- metal\_toolmaking：`country.output.family.metal_toolmaking_factor`：+12%
- cost：`country.construction.cost_factor`：+6%
  - 效果机制：该科技调整metal\_toolmaking\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

- 精密工程 (`tech.precision_engineering`)：该科技需要先掌握 「精密测量」。

#### 主题路线后继

- 精密工程 (`tech.precision_engineering`)：该科技是后续节点「精密工程」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 土地测量 (`tech.land_surveying`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.land_surveying` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 记录 (\`route.institution.records\`) |
| 全部路线 | 制度 · 记录 (\`route.institution.records\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 地图学 (`tech.cartography`)：该科技需要先掌握 「地图学」。
- 度量衡 (`tech.weights_and_measures`)：该科技需要先掌握 「度量衡」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 2」（development.settlement.tier\_2\_180d）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

全国建设成本 -8%；旱地承载力耗用 -6%

#### 机会成本

占用帝国时代的通用研究预算，延后同代的官僚与军政锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cost：`country.construction.cost_factor`：+8%
- use：`country.resource.arable_land.use_factor`：+6%
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 种植园加工 (`tech.plantation_processing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.plantation_processing` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 109000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 种植园庄园管理 (`tech.estate_plantation_management`)：该科技需要先掌握 「种植园庄园管理」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「森林」（landform.forest）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

热带雨林·制造产出 +40%

#### 机会成本

占用探索时代的通用研究预算，延后同代的航海与种植园扩张锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.terrain.jungle.manufacturing_factor`：+40%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 热带农产工业 (`tech.tropical_agroindustry`)：该科技需要先掌握 「种植园加工」。

#### 主题路线后继

- 热带农产工业 (`tech.tropical_agroindustry`)：该科技是后续节点「热带农产工业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 稀树农牧 (`tech.savanna_mixed_farming`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.savanna_mixed_farming` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 60000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 稀树草原 (\`route.ecology.savanna\`) |
| 全部路线 | 生态 · 稀树草原 (\`route.ecology.savanna\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 种子与繁育观察 (`tech.crop_domestication`)：该科技需要先掌握「种子与繁育观察」。
- 自然观察 (`tech.natural_observation`)：该科技需要先掌握「自然观察」。

#### 发现启发（仅用于揭示）

- 已发现信号「草原」（landform.grassland）

#### 效果摘要

热带稀树草原·农业产出 +13%；热带稀树草原·制造产出 -5.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.savanna.agriculture_factor`：+13%
- manufacturing：`country.output.terrain.savanna.manufacturing_factor`：+5.5%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 棉花种植园 (`app.cotton_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.cotton_collector` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 种植园庄园管理 (`tech.estate_plantation_management`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 棉花种植园 (`cotton_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 金矿 (`app.gold_mine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.gold_mine` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 河滩淘金 (`tech.gold_panning`)：该知识是此产业交汇自动生效的必要条件。
- 井筒开掘 (`tech.shaft_sinking`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 金矿 (`gold_mine`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 药材种植园 (`app.medicinal_herbs_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.medicinal_herbs_collector` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 商业农庄 (`tech.commercial_estates`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 野生药草采集 (`tech.wild_medicinal_herb_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 药材种植园 (`medicinal_herbs_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 远洋渔场 (`app.method_marine_fish_collector_r4`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_marine_fish_collector_r4` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 潮间带采集 (`tech.coastal_fishing`)：该知识是此产业交汇自动生效的必要条件。
- 远洋补给 (`tech.oceanic_provisioning`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 远洋渔场 (`method_marine_fish_collector_r4`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 远洋造船厂 (`app.oceanic_shipyard`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.oceanic_shipyard` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 早期玻璃烧制 (`tech.early_glassmaking`)：该知识是此产业交汇自动生效的必要条件。
- 手工纺纱 (`tech.hand_spinning`)：该知识是此产业交汇自动生效的必要条件。
- 自然铜冷锤 (`tech.natural_copper_working`)：该知识是此产业交汇自动生效的必要条件。
- 远洋航海 (`tech.oceanic_navigation`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 远洋造船厂 (`oceanic_shipyard`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 银矿 (`app.silver_mine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.silver_mine` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 井筒开掘 (`tech.shaft_sinking`)：该知识是此产业交汇自动生效的必要条件。
- 地表银矿拣采 (`tech.surface_silver_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 银矿 (`silver_mine`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 香料种植园 (`app.spice_plants_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.spice_plants_collector` |
| 时代 | 探索时代 (`exploration`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 种植园庄园管理 (`tech.estate_plantation_management`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 野生香料采集 (`tech.wild_spice_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 香料种植园 (`spice_plants_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-6"></a>
## 启蒙时代

共 38 项研究科技、1 项自动应用，科技研究成本范围 141000-461000；时代里程碑：启蒙制度 (`tech.enlightenment_institutions`)。

### 科学分类 (`tech.scientific_classification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.scientific_classification` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 制度 · 测绘 (\`route.institution.survey\`) |
| 全部路线 | 制度 · 测绘 (\`route.institution.survey\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 跨区域植物学 (`tech.interregional_botany`)：该科技需要先掌握 「跨区域植物学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）
  - 已发现信号「野生药草」（bio.medicinal\_herb）
  - 已发现信号「染料植物」（bio.dye\_plant）
  - 已发现信号「蚕」（bio.silkworm）

#### 效果摘要

农业领域研究效率 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 系统育种 (`tech.crop_breeding`)：该科技需要先掌握 「科学分类」。
- 煤层地质 (`tech.coal_geology`)：该科技需要先掌握 「科学分类」。
- 微生物学 (`tech.microbiology`)：该科技需要先掌握 「科学分类」。

#### 主题路线后继

- 系统育种 (`tech.crop_breeding`)：该科技是后续节点「系统育种」的直接前置。
- 微生物学 (`tech.microbiology`)：该科技是后续节点「微生物学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 政治经济学 (`tech.political_economy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.political_economy` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`)；制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 复式记账 (`tech.double_entry_bookkeeping`)：该科技需要先掌握 「复式记账」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

社会领域研究效率 +7.3%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+7.3%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 长期租约 (`tech.long_term_leases`)：该科技需要先掌握 「政治经济学」。
- 工资契约 (`tech.wage_contracts`)：该科技需要先掌握 「政治经济学」。
- 合作社组织 (`tech.cooperative_association`)：该科技需要先掌握 「政治经济学」。

#### 主题路线后继

- 合作社组织 (`tech.cooperative_association`)：该科技是后续节点「合作社组织」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 长期租约 (`tech.long_term_leases`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.long_term_leases` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 商业租佃 (`tech.commercial_tenancy`)：该科技需要先掌握 「商业租佃」。
- 政治经济学 (`tech.political_economy`)：该科技需要先掌握 「政治经济学」。

#### 发现启发（仅用于揭示）

- 已发现信号「贸易商品 4 类」（development.trade.goods\_4）

#### 效果摘要

商品「植物纤维」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 植物纤维：`country.output.good.flax_fiber_factor`：+8%
  - 效果机制：该科技调整flax\_fiber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 农业改良 (`tech.agricultural_improvement`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.agricultural_improvement` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 461000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 农艺交换 (`tech.agronomic_exchange`)：该科技需要先掌握 「农艺交换」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

泛滥平原·农业产出 +5.5%；佃农满意度 +1.5%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.floodplain.agriculture_factor`：+5.5%
- satisfaction\_bp：`economy.profession.tenant_farmer.satisfaction_bp`：+15000%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 系统育种 (`tech.crop_breeding`)：该科技需要先掌握 「农业改良」。
- 农业合作社 (`tech.agricultural_cooperatives`)：该科技需要先掌握 「农业改良」。
- 机械化农业 (`tech.mechanized_agriculture`)：该科技需要先掌握 「农业改良」。
- 现代畜牧 (`tech.modern_husbandry`)：该科技需要先掌握 「农业改良」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 精密工程 (`tech.precision_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.precision_engineering` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 461000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 机械计时 (`tech.mechanical_timekeeping`)：该科技需要先掌握 「机械计时」。
- 精密测量 (`tech.precision_measurement`)：该科技需要先掌握 「精密测量」。

#### 发现启发（仅用于揭示）

- 已发现信号「活跃产业规模 16」（development.buildings.active\_16\_360d）

#### 效果摘要

全社会生产投入 -6%；制造部门产出 +12%；商品「金属工具」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+6%
- manufacturing：`country.output.manufacturing_factor`：+12%
- 金属工具：`country.output.good.tools_factor`：+8%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整tools（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 标准化 (`tech.standardization`)：该科技需要先掌握 「精密工程」。
- 精密仪器 (`tech.precision_instruments`)：该科技需要先掌握 「精密工程」。
- 蒸汽密封 (`tech.steam_sealing`)：该科技需要先掌握 「精密工程」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 实验科学 (`tech.experimental_science`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.experimental_science` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 全部路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 经院研究法 (`tech.scholastic_method`)：该科技需要先掌握 「经院研究法」。
- 螺旋压印 (`tech.screw_press_printing`)：该科技需要先掌握 「螺旋压印」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

科学领域研究效率 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+10%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 概率与统计 (`tech.probability_statistics`)：该科技需要先掌握 「实验科学」。
- 公共卫生 (`tech.public_health`)：该科技需要先掌握 「实验科学」。
- 学术社团 (`tech.learned_societies`)：该科技需要先掌握 「实验科学」。
- 土壤实验 (`tech.soil_experimentation`)：该科技需要先掌握 「实验科学」。
- 罐藏 (`tech.canning`)：该科技需要先掌握 「实验科学」。
- 热力学 (`tech.thermodynamics`)：该科技需要先掌握 「实验科学」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「实验科学」。
- 微生物学 (`tech.microbiology`)：该科技需要先掌握 「实验科学」。
- 电磁感应 (`tech.electromagnetic_induction`)：该科技需要先掌握 「实验科学」。
- 工业研究 (`tech.industrial_research`)：该科技需要先掌握 「实验科学」。

#### 主题路线后继

- 热力学 (`tech.thermodynamics`)：该科技是后续节点「热力学」的直接前置。
- 工业研究 (`tech.industrial_research`)：该科技是后续节点「工业研究」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 概率与统计 (`tech.probability_statistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.probability_statistics` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 全部路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）

#### 效果摘要

工程领域研究效率 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- engineering\_efficiency：`country.research.engineering_efficiency`：+8%
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 保险与精算 (`tech.actuarial_insurance`)：该科技需要先掌握 「概率与统计」。
- 工业统计 (`tech.industrial_statistics`)：该科技需要先掌握 「概率与统计」。
- 数值天气预报 (`tech.numerical_weather_prediction`)：该科技需要先掌握 「概率与统计」。

#### 主题路线后继

- 工业统计 (`tech.industrial_statistics`)：该科技是后续节点「工业统计」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 标准化 (`tech.standardization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.standardization` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 全部路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 精密工程 (`tech.precision_engineering`)：该科技需要先掌握 「精密工程」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识就业 250」（development.employment.knowledge.250\_360d）

#### 效果摘要

全社会生产投入 -6%；全国建设成本 -8%；全国建设耗时 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+6%
- cost：`country.construction.cost_factor`：+8%
- time：`country.construction.time_factor`：+8%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`

#### 被以下科技作为硬前置

- 机械工坊 (`tech.mechanical_workshops`)：该科技需要先掌握 「标准化」。
- 机械制药 (`tech.military.powder_milling`)：该科技需要先掌握 「标准化」。
- 操典 (`tech.military.drill_regulations`)：该科技需要先掌握 「标准化」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 公共卫生 (`tech.public_health`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.public_health` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.public\_health |
| 主要路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 全部路线 | 地理 · 城市 (\`route.geography.urban\`) |
| 开局能力标签 | 无 |
| 效果配置 | health |

#### 硬前置（决定研发资格）

- 城市卫生 (`tech.urban_sanitation`)：该科技需要先掌握 「城市卫生」。
- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「聚落等级 4」（development.settlement.tier\_4\_720d）
  - 已发现信号「人口规模 12500」（development.population.12500\_360d）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）
  - 已发现信号「连续湿季经验」（weather.prolonged\_wet\_season）

#### 效果摘要

社会领域研究效率 +7.3%；人口自然死亡率 -4.3%；产业工人满意度 +1.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+7.3%
- death：`country.population.death_factor`：+4.3%
- satisfaction\_bp：`economy.profession.industrial_worker.satisfaction_bp`：+15000%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

- 军医制度 (`tech.military.military_medicine`)：该科技需要先掌握 「公共卫生」。
- 现代医学 (`tech.modern_medicine`)：该科技需要先掌握 「公共卫生」。

#### 主题路线后继

- 军医制度 (`tech.military.military_medicine`)：该科技是后续节点「军医制度」的直接前置。
- 现代医学 (`tech.modern_medicine`)：该科技是后续节点「现代医学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 水利工程 (`tech.hydraulic_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hydraulic_engineering` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 气候 · 洪水 (\`route.climate.flood\`) |
| 全部路线 | 气候 · 洪水 (\`route.climate.flood\`)；地理 · 河流 (\`route.geography.river\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 运河工程 (`tech.canal_engineering`)：该科技需要先掌握 「运河工程」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「河湖水系」（landform.freshwater\_access）
  - 已发现信号「洪水经验」（weather.major\_flood）
  - 已发现信号「干旱经验」（weather.drought）

#### 效果摘要

解锁物资：混凝土；解锁建筑：混凝土厂；旱灾损失 -10%；洪灾损失 -10%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 混凝土 (`concrete`)
- **建筑 / 生产方式：** 混凝土厂 (`concrete_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 河流水力发电站 (`hydropower_station`)

#### 结构化内容效果

- **混凝土**（`good`）：`good.concrete` → `production_access` `unlock` `1.0`；`existing_binding`
- **混凝土厂**（`building`）：`building.concrete_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- drought\_loss：`country.climate.drought_loss_factor`：+10%
- flood\_loss：`country.climate.flood_loss_factor`：+10%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 绿洲渠网 (`tech.oasis_aqueduct_network`)：该科技需要先掌握 「水利工程」。
- 钢筋混凝土 (`tech.reinforced_concrete`)：该科技需要先掌握 「水利工程」。
- 精准灌溉 (`tech.precision_irrigation`)：该科技需要先掌握 「水利工程」。
- 含水层管理 (`tech.aquifer_management`)：该科技需要先掌握 「水利工程」。

#### 主题路线后继

- 钢筋混凝土 (`tech.reinforced_concrete`)：该科技是后续节点「钢筋混凝土」的直接前置。

#### 跨领域应用

- 发电机 (`tech.electric_generation`)：该知识参与形成 「发电机」。
- 精准灌溉 (`tech.precision_irrigation`)：该知识参与形成 「精准灌溉」。

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 机械工坊 (`tech.mechanical_workshops`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanical_workshops` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 461000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | power\_scale |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 全部路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 标准化 (`tech.standardization`)：该科技需要先掌握 「标准化」。

#### 发现启发（仅用于揭示）

- 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

制造部门产出 +12%；全国建设耗时 -6%；商品「羊毛」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+12%
- time：`country.construction.time_factor`：+6%
- 羊毛：`country.output.good.wool_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技调整wool（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 工业组织 (`tech.industrial_organization`)：该科技需要先掌握 「机械工坊」。
- 纺织机械 (`tech.textile_machinery`)：该科技需要先掌握 「机械工坊」。
- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机械工坊」。

#### 主题路线后继

- 机床 (`tech.machine_tools`)：该科技是后续节点「机床」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地质勘探 (`tech.geological_prospecting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.geological_prospecting` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 自然哲学 (`tech.natural_philosophy`)：该科技需要先掌握 「自然哲学」。
- 深井采矿 (`tech.deep_mining`)：该科技需要先掌握 「深井采矿」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「活跃产业规模 16」（development.buildings.active\_16\_360d）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

高原·采掘产出 +16%；高峰·采掘产出 +20%；采掘部门产出 +10%；商品「原石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.landform.plateau.extractive_factor`：+16%
- extractive：`country.output.landform.peak.extractive_factor`：+20%
- extractive：`country.output.extractive_factor`：+10%
- 原石：`country.output.good.raw_stone_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 旱区矿水 (`tech.arid_mine_water`)：该科技需要先掌握 「地质勘探」。
- 石油开采 (`tech.petroleum_extraction`)：该科技需要先掌握 「地质勘探」。
- 深层地球物理 (`tech.deep_geophysics`)：该科技需要先掌握 「地质勘探」。

#### 主题路线后继

- 深层地球物理 (`tech.deep_geophysics`)：该科技是后续节点「深层地球物理」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 大气式蒸汽机 (`tech.atmospheric_engine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.atmospheric_engine` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 能源 · 蒸汽 (\`route.energy.steam\`) |
| 全部路线 | 能源 · 蒸汽 (\`route.energy.steam\`)；资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 矿井排水 (`tech.mine_drainage`)：该科技需要先掌握 「矿井排水」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

解锁物资：蒸汽机；解锁建筑：蒸汽机工厂；煤炭耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 蒸汽机 (`steam_engines`)
- **建筑 / 生产方式：** 蒸汽机工厂 (`steam_engine_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **蒸汽机**（`good`）：`good.steam_engines` → `production_access` `unlock` `1.0`；`existing_binding`
- **蒸汽机工厂**（`building`）：`building.steam_engine_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.coal.use_factor`：+8%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 蒸汽密封 (`tech.steam_sealing`)：该科技需要先掌握 「大气式蒸汽机」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「大气式蒸汽机」。

#### 主题路线后继

- 蒸汽密封 (`tech.steam_sealing`)：该科技是后续节点「蒸汽密封」的直接前置。
- 蒸汽动力 (`tech.steam_power`)：该科技是后续节点「蒸汽动力」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 学术社团 (`tech.learned_societies`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.learned_societies` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 制度 · 学术 (\`route.institution.academic\`) |
| 全部路线 | 制度 · 学术 (\`route.institution.academic\`)；制度 · 印刷 (\`route.institution.printing\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识就业 50」（development.employment.knowledge.50\_180d）

#### 效果摘要

解锁建筑：博学学会；农业领域研究效率 +8%；研究机构产出 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 科技值 (`technology_points`)
- **建筑 / 生产方式：** 博学学会 (`learned_society`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **博学学会**（`building`）：`building.learned_society` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- institution\_output：`country.research.institution_output_factor`：+12%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

- 实验科学 (`tech.experimental_science`)：该知识参与形成 「实验科学」。
- 工业研究 (`tech.industrial_research`)：该知识参与形成 「工业研究」。

#### 作为候选参与的里程碑

无

### 土壤实验 (`tech.soil_experimentation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.soil_experimentation` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 农艺交换 (`tech.agronomic_exchange`)：该科技需要先掌握 「农艺交换」。
- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

农业领域研究效率 +8%；旱作作物·旱灾损失 -6%；水田作物·洪灾损失 -6%；采掘部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+6%
- flood\_loss：`country.climate.profile.paddy_crop.flood_loss_factor`：+6%
- extractive：`country.output.extractive_factor`：+5%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 肥料加工 (`tech.fertilizer_processing`)：该科技需要先掌握 「土壤实验」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 畜种改良 (`tech.livestock_breeding`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.livestock_breeding` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 牧业网络 (`tech.pastoral_networks`)：该科技需要先掌握 「牧业网络」。
- 农艺交换 (`tech.agronomic_exchange`)：该科技需要先掌握 「农艺交换」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识就业 250」（development.employment.knowledge.250\_360d）

#### 效果摘要

商品「畜牧产品」产量 +14%；牧场畜牧·旱灾损失 -10%；牧场承载力耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- livestock\_products：`country.output.good.livestock_products_factor`：+14%
- drought\_loss：`country.climate.profile.pasture_livestock.drought_loss_factor`：+10%
- use：`country.resource.pasture.use_factor`：+8%
  - 效果机制：该科技提升商品 livestock\_products 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 现代畜牧 (`tech.modern_husbandry`)：该科技需要先掌握 「畜种改良」。

#### 主题路线后继

- 现代畜牧 (`tech.modern_husbandry`)：该科技是后续节点「现代畜牧」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工资契约 (`tech.wage_contracts`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.wage_contracts` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 行会学徒制 (`tech.guild_apprenticeship`)：该科技需要先掌握 「行会学徒制」。
- 政治经济学 (`tech.political_economy`)：该科技需要先掌握 「政治经济学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 劳工组织 (`tech.labor_organization`)：该科技需要先掌握 「工资契约」。

#### 主题路线后继

- 劳工组织 (`tech.labor_organization`)：该科技是后续节点「劳工组织」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 系统育种 (`tech.crop_breeding`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.crop_breeding` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 农业改良 (`tech.agricultural_improvement`)：该科技需要先掌握 「农业改良」。
- 科学分类 (`tech.scientific_classification`)：该科技需要先掌握 「科学分类」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

旱作作物·寒害损失 -10%；旱作作物·热害损失 -10%；商品「稻米」产量 +6.8%；商品「谷物」产量 +5.6%；商品「马铃薯」产量 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cold\_stress\_loss：`country.climate.profile.dryland_crop.cold_stress_loss_factor`：+10%
- heat\_stress\_loss：`country.climate.profile.dryland_crop.heat_stress_loss_factor`：+10%
- rice\_grain：`country.output.good.rice_grain_factor`：+6.8%
- corn\_grain：`country.output.good.grain_factor`：+5.6%
- potatoes：`country.output.good.potatoes_factor`：+12%
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整rice\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整corn\_grain\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整potatoes\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 极地作物驯化 (`tech.polar_crop_acclimatization`)：该科技需要先掌握「系统育种」。
- 遗传学 (`tech.genetics`)：该科技需要先掌握 「系统育种」。
- 工业农学 (`tech.industrial_agronomy`)：该科技需要先掌握 「系统育种」。

#### 主题路线后继

- 遗传学 (`tech.genetics`)：该科技是后续节点「遗传学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 合作社组织 (`tech.cooperative_association`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cooperative_association` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 社群 (\`route.institution.community\`) |
| 全部路线 | 制度 · 社群 (\`route.institution.community\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 政治经济学 (`tech.political_economy`)：该科技需要先掌握 「政治经济学」。

#### 发现启发（仅用于揭示）

- 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

制造部门产出 +5.4%；国内贸易容量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+5.4%
- capacity：`country.trade.capacity_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 农业合作社 (`tech.agricultural_cooperatives`)：该科技需要先掌握 「合作社组织」。
- 工人合作工场 (`tech.worker_cooperatives`)：该科技需要先掌握 「合作社组织」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 农业合作社 (`tech.agricultural_cooperatives`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.agricultural_cooperatives` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；制度 · 社群 (\`route.institution.community\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 合作社组织 (`tech.cooperative_association`)：该科技需要先掌握 「合作社组织」。
- 农业改良 (`tech.agricultural_improvement`)：该科技需要先掌握 「农业改良」。

#### 发现启发（仅用于揭示）

- 已发现信号「活跃产业规模 16」（development.buildings.active\_16\_360d）

#### 效果摘要

商品「熟制主食」产量 +6.2%；商品「稻米」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- prepared\_staples：`country.output.good.prepared_staples_factor`：+6.2%
- 稻米：`country.output.good.rice_grain_factor`：+8%
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整rice\_grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 精密仪器 (`tech.precision_instruments`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.precision_instruments` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | tools |

#### 硬前置（决定研发资格）

- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「远洋航海」。
- 精密工程 (`tech.precision_engineering`)：该科技需要先掌握 「精密工程」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

工程领域研究效率 +8%；商品「电气设备」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- engineering\_efficiency：`country.research.engineering_efficiency`：+8%
- 电气设备：`country.output.good.electrical_equipment_factor`：+8%
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地产测绘 (`tech.property_cadastre`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.property_cadastre` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 地图学 (`tech.cartography`)：该科技需要先掌握 「地图学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业就业体系」（development.agricultural\_employment\_100\_360d）
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

社会领域研究效率 +7.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+7.5%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 军事测绘 (`tech.military.military_cartography`)：该科技需要先掌握 「地产测绘」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 启蒙制度 (`tech.enlightenment_institutions`)

### 煤层地质 (`tech.coal_geology`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coal_geology` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | identification |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 科学分类 (`tech.scientific_classification`)：该科技需要先掌握 「科学分类」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「煤炭」（resource.coal）
  - 已发现信号「煤炭与焦炭贸易接触」（contact.coal）

#### 效果摘要

煤炭耗用 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.coal.use_factor`：+8%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 蒸汽密封 (`tech.steam_sealing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steam_sealing` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 能源 · 蒸汽 (\`route.energy.steam\`) |
| 全部路线 | 能源 · 蒸汽 (\`route.energy.steam\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 大气式蒸汽机 (`tech.atmospheric_engine`)：该科技需要先掌握 「大气式蒸汽机」。
- 精密工程 (`tech.precision_engineering`)：该科技需要先掌握 「精密工程」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「煤炭」生产投入 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 6 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- coal：`country.input.good.coal_factor`：+8%
  - 效果机制：该科技调整coal\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽密封」。

#### 主题路线后继

- 蒸汽动力 (`tech.steam_power`)：该科技是后续节点「蒸汽动力」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 罐藏 (`tech.canning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.canning` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 461000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 制度 · 储藏 (\`route.institution.storage\`) |
| 全部路线 | 制度 · 储藏 (\`route.institution.storage\`)；工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | craft |

#### 硬前置（决定研发资格）

- 食物储藏 (`tech.food_storage`)：该科技需要先掌握「食物储藏」。
- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「盐」（resource.salt）
  - 已发现信号「食盐与卤水贸易接触」（contact.salt）
  - 已发现信号「制造产出规模 1000」（development.output.manufacturing.1000\_360d）
  - 已发现信号「累计贸易价值 1000」（development.trade.value\_1000）

#### 效果摘要

解锁物资：加工食品；解锁建筑：综合食品厂；人口自然死亡率 -5%；国内贸易容量 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 加工食品 (`processed_food`)
- **建筑 / 生产方式：** 综合食品厂 (`processed_food_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **加工食品**（`good`）：`good.processed_food` → `production_access` `unlock` `1.0`；`existing_binding`
- **综合食品厂**（`building`）：`building.processed_food_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+5%
- capacity：`country.trade.capacity_factor`：+10%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

- 罐头工业化 (`tech.industrial_canning`)：该科技需要先掌握 「罐藏」。

#### 主题路线后继

- 罐头工业化 (`tech.industrial_canning`)：该科技是后续节点「罐头工业化」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 保险与精算 (`tech.actuarial_insurance`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.actuarial_insurance` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；贸易 · 交流 (\`route.trade.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 特许商社 (`tech.chartered_companies`)：该科技需要先掌握 「特许商社」。
- 概率与统计 (`tech.probability_statistics`)：该科技需要先掌握 「概率与统计」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商人税负容忍度 +17.5%；商人满意度 +1.25%

#### 机会成本

占用社会研究预算，推迟工业路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- tax\_tolerance：`economy.profession.merchant.tax_tolerance_factor`：×1.175
- satisfaction\_bp：`economy.profession.merchant.satisfaction_bp`：+12500%
  - 效果机制：该科技调整tax\_tolerance\_factor。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

- 有限责任公司 (`tech.limited_liability`)：该科技需要先掌握 「保险与精算」。

#### 主题路线后继

- 有限责任公司 (`tech.limited_liability`)：该科技是后续节点「有限责任公司」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 启蒙制度 (`tech.enlightenment_institutions`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.enlightenment_institutions` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 461000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 全部路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.2%；知识部门产出 +14.2%；学识理念强度 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 13 项候选中的任意 5 项：
- 农业改良 (`tech.agricultural_improvement`)
- 标准化 (`tech.standardization`)
- 实验科学 (`tech.experimental_science`)
- 合作社组织 (`tech.cooperative_association`)
- 系统育种 (`tech.crop_breeding`)
- 大气式蒸汽机 (`tech.atmospheric_engine`)
- 科学分类 (`tech.scientific_classification`)
- 地产测绘 (`tech.property_cadastre`)
- 精密工程 (`tech.precision_engineering`)
- 公共卫生 (`tech.public_health`)
- 水利工程 (`tech.hydraulic_engineering`)
- 农业合作社 (`tech.agricultural_cooperatives`)
- 地质勘探 (`tech.geological_prospecting`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.2%
- knowledge：`country.output.knowledge_factor`：+14.2%
- learning：`country.ideology.school_strength_factor.learning`：+8%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整learning。
  - 运行时消费者：`ideology_runtime_commands.cpp:110-113`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械制药 (`tech.military.powder_milling`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.powder_milling` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 全部路线 | 资源 · 硝石 (\`route.resource.saltpeter\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 粒状火药 (`tech.military.corned_powder`)：该科技需要先掌握 「粒状火药」。
- 标准化 (`tech.standardization`)：该科技需要先掌握 「标准化」。
- 火药配制 (`tech.gunpowder_formulation`)：该科技需要先掌握 「火药配制」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：水力火药厂

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 军用发射药 (`black_powder`)
- **建筑 / 生产方式：** 水力火药厂 (`water_powder_mill`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **军用发射药**（`good`）：`good.black_powder` → `production_access` `unlock` `1.0`；`existing_binding`
- **水力火药厂**（`building`）：`building.water_powder_mill` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 线膛枪炮 (`tech.military.rifled_weapons`)：该科技需要先掌握 「机械制药」。
- 无烟火药 (`tech.military.smokeless_powder`)：该科技需要先掌握 「机械制药」。

#### 主题路线后继

- 无烟火药 (`tech.military.smokeless_powder`)：该科技是后续节点「无烟火药」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 操典 (`tech.military.drill_regulations`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.drill_regulations` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 461000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 行政编制 (\`route.institution.bureaucracy\`) |
| 全部路线 | 制度 · 行政编制 (\`route.institution.bureaucracy\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 标准化 (`tech.standardization`)：该科技需要先掌握 「标准化」。
- 粒状火药 (`tech.military.corned_powder`)：该科技需要先掌握 「粒状火药」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：军事学院；训练时长 -20%；寸土不让参数 +12%；商品「早期火枪」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 军事学院 (`military_academy`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **军事学院**（`building`）：`building.military_academy` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- training\_time：`country.military.training_time_factor`：×0.8
- hold\_the\_line：`country.military.rule.hold_the_line`：+12%
- 早期火枪：`country.output.good.matchlocks_factor`：+8%
  - 效果机制：该科技调整training\_time\_factor。
  - 运行时消费者：`military_core_personnel.cpp:733`
  - 效果机制：该科技调整hold\_the\_line。
  - 运行时消费者：`military_core_war.cpp:341`
  - 效果机制：该科技调整matchlocks（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 军事测绘 (`tech.military.military_cartography`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.military_cartography` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 全部路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 地图学 (`tech.cartography`)：该科技需要先掌握 「地图学」。
- 地产测绘 (`tech.property_cadastre`)：该科技需要先掌握 「地产测绘」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

本土行军 +25%；恶劣环境减员 -30%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- logistics\_move：`country.military.logistics_move_factor`：+25%
- attrition：`country.military.attrition_factor`：×0.7
  - 效果机制：该科技调整logistics\_move\_factor。
  - 运行时消费者：`military_core_path.cpp:354`
  - 效果机制：该科技调整attrition\_factor。
  - 运行时消费者：`military_core_path.cpp:885`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 军医制度 (`tech.military.military_medicine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.military_medicine` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.public\_health |
| 主要路线 | 制度 · 卫生 (\`route.institution.health\`) |
| 全部路线 | 制度 · 卫生 (\`route.institution.health\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 公共卫生 (`tech.public_health`)：该科技需要先掌握 「公共卫生」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

伤亡 -30%；士兵满意度 +2%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- casualty：`country.military.casualty_factor`：×0.7
- satisfaction\_bp：`economy.profession.soldier.satisfaction_bp`：+20000%
  - 效果机制：该科技调整casualty\_factor。
  - 运行时消费者：`military_core_war.cpp:733`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 圩田与海岸工程 (`tech.polder_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.polder_engineering` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 磨坊网络 (`tech.mill_network`)：该科技需要先掌握 「磨坊网络」。
- 运河工程 (`tech.canal_engineering`)：该科技需要先掌握 「运河工程」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已发现信号「海岸」（landform.coast）
  - 满足其一：
    - 已发现信号「洪水经验」（weather.major\_flood）
    - 已发现信号「风暴潮经验」（weather.storm\_surge）

#### 效果摘要

沼泽·农业产出 +30%

#### 机会成本

占用启蒙时代的通用研究预算，延后同代的水利与农业改良锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.swamp.agriculture_factor`：+30%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 圩田稻作 (`tech.polder_paddy`)：该科技需要先掌握 「圩田与海岸工程」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 木材化学 (`tech.timber_chemical_industry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.timber_chemical_industry` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 森林管理 (`tech.forest_management`)：该科技需要先掌握 「森林管理」。
- 木炭烧制 (`tech.charcoal_burning`)：该科技需要先掌握 「木炭烧制」。

#### 发现启发（仅用于揭示）

- 已发现信号「化工过程控制突破」（breakthrough.chemical\_process\_control）

#### 效果摘要

「化工」系列建筑产出 +8%；商品「原木」生产投入 -7.6%

#### 机会成本

占用启蒙时代的通用研究预算，延后同代的农业改良与公共卫生活锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- chemical\_industry：`country.output.family.chemical_industry_factor`：+8%
- logs：`country.input.good.logs_factor`：+7.6%
  - 效果机制：该科技调整chemical\_industry\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整logs\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 林产工业 (`tech.forest_products_industry`)：该科技需要先掌握 「木材化学」。

#### 主题路线后继

- 林产工业 (`tech.forest_products_industry`)：该科技是后续节点「林产工业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 转口港 (`tech.entrepot_port`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.entrepot_port` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 256000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`)；贸易 · 海运 (\`route.trade.maritime\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 远洋船舶设计 (`tech.oceanic_ship_design`)：该科技需要先掌握 「远洋船舶设计」。
- 汇票与票据 (`tech.bills_of_exchange`)：该科技需要先掌握 「汇票与票据」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

国内贸易容量 +22%；贸易速度 +14%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+22%
- speed：`country.trade.speed_factor`：+14%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 农牧轮作 (`tech.mixed_farming_rotation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mixed_farming_rotation` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 全部路线 | 作物 · 小麦 (\`route.crop.wheat\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 集约轮作 (`tech.intensive_crop_rotation`)：该科技需要先掌握 「集约轮作」。
- 畜群管理 (`tech.herd_management`)：该科技需要先掌握 「畜群管理」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

牧场承载力耗用 -6.5%；商品「谷物」产量 +12.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.pasture.use_factor`：+6.5%
- three\_field\_smallholding：`country.output.good.grain_factor`：+12.5%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整three\_field\_smallholding\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 绿洲渠网 (`tech.oasis_aqueduct_network`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oasis_aqueduct_network` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.water\_wind |
| 主要路线 | 水利 · 灌溉 (\`route.water.irrigation\`) |
| 全部路线 | 水利 · 灌溉 (\`route.water.irrigation\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 绿洲凿井 (`tech.oasis_well_digging`)：该科技需要先掌握 「tech.oasis\_well\_digging」。
- 水利工程 (`tech.hydraulic_engineering`)：该科技需要先掌握 「水利工程」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

绿洲·农业产出 +10%；旱地承载力耗用 -6.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.oasis.agriculture_factor`：+10%
- use：`country.resource.arable_land.use_factor`：+6.5%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 绿洲驿站 (`tech.oasis_caravan_junction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.oasis_caravan_junction` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 生态 · 绿洲 (\`route.ecology.oasis\`) |
| 全部路线 | 生态 · 绿洲 (\`route.ecology.oasis\`)；经济 · 贸易商品 (\`route.economy.trade\_goods\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 商队水权 (`tech.caravan_water_rights`)：该科技需要先掌握 「tech.caravan\_water\_rights」。
- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「绿洲」（landform.oasis）
  - 已发现信号「骆驼」（bio.camel）

#### 效果摘要

商品「香料」贸易容量 +8%；商品「食盐」贸易速度 +6.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.good.spices.capacity_factor`：+8%
- speed：`country.trade.good.salt.speed_factor`：+6.5%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`economy_runtime_trade.cpp:760-783`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`economy_runtime_trade_settlement.cpp:1426-1447`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 圩田稻作 (`tech.polder_paddy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.polder_paddy` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 141000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 全部路线 | 作物 · 水稻 (\`route.crop.rice\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 稻田水位控制 (`tech.rice_water_control`)：该科技需要先掌握 「稻田水位控制」。
- 圩田与海岸工程 (`tech.polder_engineering`)：该科技需要先掌握 「圩田与海岸工程」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

三角洲·农业产出 +16.6%；水田作物·洪灾损失 -4%；水田承载力耗用 -5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.delta.agriculture_factor`：+16.6%
- flood\_loss：`country.climate.profile.paddy_crop.flood_loss_factor`：+4%
- use：`country.resource.paddy_land.use_factor`：+5%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 综合食品厂 (`app.processed_food_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.processed_food_plant` |
| 时代 | 启蒙时代 (`enlightenment`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 罐藏 (`tech.canning`)：该知识是此产业交汇自动生效的必要条件。
- 盐渍保存 (`tech.salt_preservation`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 综合食品厂 (`processed_food_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-7"></a>
## 蒸汽时代

共 52 项研究科技、21 项自动应用，科技研究成本范围 296000-968000；时代里程碑：工业化 (`tech.industrialization`)。

### 蒸汽动力 (`tech.steam_power`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steam_power` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 能源 · 蒸汽 (\`route.energy.steam\`) |
| 全部路线 | 能源 · 蒸汽 (\`route.energy.steam\`)；资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 大气式蒸汽机 (`tech.atmospheric_engine`)：该科技需要先掌握 「大气式蒸汽机」。
- 蒸汽密封 (`tech.steam_sealing`)：该科技需要先掌握 「蒸汽密封」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）

#### 效果摘要

解锁建筑：蒸汽航运船坞；制造部门产出 +20%；采掘部门产出 +14%；商品「蒸汽机」产量 +15%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 远洋船舶 (`oceanic_vessels`)
- **建筑 / 生产方式：** 蒸汽航运船坞 (`method_steam_shipping`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 工业机械厂 (`industrial_machinery_plant`)

#### 结构化内容效果

- **远洋船舶**（`good`）：`good.oceanic_vessels` → `production_access` `unlock` `1.0`；`existing_binding`
- **蒸汽航运船坞**（`building`）：`building.method_steam_shipping` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+20%
- extractive：`country.output.extractive_factor`：+14%
- 蒸汽机：`country.output.good.steam_engines_factor`：+15%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整steam\_engines（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 热力学 (`tech.thermodynamics`)：该科技需要先掌握 「蒸汽动力」。
- 罐头工业化 (`tech.industrial_canning`)：该科技需要先掌握 「蒸汽动力」。
- 蒸汽抽水 (`tech.steam_pumping`)：该科技需要先掌握 「蒸汽动力」。
- 铁路物流 (`tech.rail_logistics`)：该科技需要先掌握 「蒸汽动力」。
- 机械印刷 (`tech.mechanized_printing`)：该科技需要先掌握 「蒸汽动力」。
- 蒸汽锯木 (`tech.steam_sawmilling`)：该科技需要先掌握 「蒸汽动力」。
- 矿冶联合 (`tech.merged_mine_smelt_complex`)：该科技需要先掌握 「蒸汽动力」。

#### 主题路线后继

- 蒸汽抽水 (`tech.steam_pumping`)：该科技是后续节点「蒸汽抽水」的直接前置。

#### 跨领域应用

- 铁路物流 (`tech.rail_logistics`)：该知识参与形成 「铁路物流」。
- 机械印刷 (`tech.mechanized_printing`)：该知识参与形成 「机械印刷」。

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 热力学 (`tech.thermodynamics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.thermodynamics` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 能源 · 热能 (\`route.energy.thermal\`) |
| 全部路线 | 能源 · 热能 (\`route.energy.thermal\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。

#### 发现启发（仅用于揭示）

- 已发现信号「采掘就业 250」（development.employment.extractive.250\_360d）

#### 效果摘要

商品「煤炭」生产投入 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- coal：`country.input.good.coal_factor`：+8%
  - 效果机制：该科技调整coal\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 发电机 (`tech.electric_generation`)：该科技需要先掌握 「热力学」。
- 机械制冷 (`tech.refrigeration`)：该科技需要先掌握 「热力学」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 罐头工业化 (`tech.industrial_canning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_canning` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 工艺 · 储藏 (\`route.craft.storage\`) |
| 全部路线 | 工艺 · 储藏 (\`route.craft.storage\`)；工艺 · 蒸汽 (\`route.craft.steam\`) |
| 开局能力标签 | 无 |
| 效果配置 | food |

#### 硬前置（决定研发资格）

- 罐藏 (`tech.canning`)：该科技需要先掌握 「罐藏」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「加工食品」产量 +8%

#### 机会成本

占用工程研究预算，罐头厂依赖稳定的渔获与包装材料供应。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 加工食品：`country.output.good.processed_food_factor`：+8%
  - 效果机制：该科技调整processed\_food（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 食品工业保存 (`tech.industrial_food_preservation`)：该科技需要先掌握 「罐头工业化」。

#### 主题路线后继

- 食品工业保存 (`tech.industrial_food_preservation`)：该科技是后续节点「食品工业保存」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业组织 (`tech.industrial_organization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_organization` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 行业组织 (`tech.guild_organization`)：该科技需要先掌握 「行业组织」。
- 机械工坊 (`tech.mechanical_workshops`)：该科技需要先掌握 「机械工坊」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

制造部门产出 +14%；全社会生产投入 -5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+14%
- input：`country.production.input_factor`：+5%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 工厂制 (`tech.factory_system`)：该科技需要先掌握 「工业组织」。
- 管理层级 (`tech.managerial_hierarchy`)：该科技需要先掌握 「工业组织」。
- 有限责任公司 (`tech.limited_liability`)：该科技需要先掌握 「工业组织」。

#### 主题路线后继

- 工厂制 (`tech.factory_system`)：该科技是后续节点「工厂制」的直接前置。
- 管理层级 (`tech.managerial_hierarchy`)：该科技是后续节点「管理层级」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 焦炭冶炼 (`tech.coke_smelting`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.coke_smelting` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`)；资源 · 铁 (\`route.resource.iron\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 高炉冶炼 (`tech.blast_furnace`)：该科技需要先掌握 「高炉冶炼」。
- 煤矿开采 (`tech.coal_mining`)：该科技需要先掌握 「煤矿开采」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

解锁物资：钢材；解锁建筑：焦炭炼钢厂；商品「锻铁」产量 +15%；商品「煤炭」生产投入 -10%；商品「煤炭」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 钢材 (`steel`)
- **建筑 / 生产方式：** 焦炭炼钢厂 (`steam_steel_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 兵站 (`army_depot`)；建筑构件厂 (`construction_components_plant`)；发动机厂 (`engines_plant`)；家用电器厂 (`household_appliances_plant`)；蒸汽航运船坞 (`method_steam_shipping`)；步枪厂 (`rifle_works`)；蒸汽机工厂 (`steam_engine_works`)；钢炮厂 (`steel_ordnance_works`)；电弧炉炼钢厂 (`steel_plant`)；钢制工具厂 (`tools_plant`)

#### 结构化内容效果

- **钢材**（`good`）：`good.steel` → `production_access` `unlock` `1.0`；`existing_binding`
- **焦炭炼钢厂**（`building`）：`building.steam_steel_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- wrought\_iron：`country.output.good.wrought_iron_factor`：+15%
- coal：`country.input.good.coal_factor`：+10%
- 煤炭：`country.output.good.coal_factor`：+8%
  - 效果机制：该科技提升商品 wrought\_iron 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整coal\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整coal（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 钢筋混凝土 (`tech.reinforced_concrete`)：该科技需要先掌握 「焦炭冶炼」。
- 铁路物流 (`tech.rail_logistics`)：该科技需要先掌握 「焦炭冶炼」。
- 内燃机 (`tech.internal_combustion`)：该科技需要先掌握 「焦炭冶炼」。
- 先进冶金 (`tech.advanced_metallurgy`)：该科技需要先掌握 「焦炭冶炼」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 钢筋混凝土 (`tech.reinforced_concrete`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.reinforced_concrete` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 石材 (\`route.material.stone\`) |
| 全部路线 | 材料 · 石材 (\`route.material.stone\`)；材料 · 铁 (\`route.material.iron\`) |
| 开局能力标签 | 无 |
| 效果配置 | materials |

#### 硬前置（决定研发资格）

- 水利工程 (`tech.hydraulic_engineering`)：该科技需要先掌握 「水利工程」。
- 焦炭冶炼 (`tech.coke_smelting`)：该科技需要先掌握 「焦炭冶炼」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「石灰岩」（resource.limestone）
  - 已发现信号「黏土」（resource.clay）
  - 已发现信号「硅砂」（resource.silica\_sand）
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

解锁建筑：建筑构件厂；全国建设耗时 -14%；全国建设成本 -10%；制造部门产出 +5%；商品「混凝土」产量 +18%

#### 机会成本

占用工程研究预算，混凝土厂需要持续的水泥与钢筋投入。

#### 内容解锁

- **物资：** 建筑构件 (`construction_components`)
- **建筑 / 生产方式：** 建筑构件厂 (`construction_components_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **建筑构件**（`good`）：`good.construction_components` → `production_access` `unlock` `1.0`；`existing_binding`
- **建筑构件厂**（`building`）：`building.construction_components_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- time：`country.construction.time_factor`：+14%
- cost：`country.construction.cost_factor`：+10%
- country.output.manufacturing\_factor：`country.output.manufacturing_factor`：+5%
- 混凝土：`country.output.good.concrete_factor`：+18%
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整country.output.manufacturing\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整concrete（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 预制装配 (`tech.prefabricated_construction`)：该科技需要先掌握 「钢筋混凝土」。

#### 主题路线后继

- 预制装配 (`tech.prefabricated_construction`)：该科技是后续节点「预制装配」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 蒸汽抽水 (`tech.steam_pumping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steam_pumping` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 能源 · 蒸汽 (\`route.energy.steam\`) |
| 全部路线 | 能源 · 蒸汽 (\`route.energy.steam\`)；资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 矿井排水 (`tech.mine_drainage`)：该科技需要先掌握 「矿井排水」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。

#### 发现启发（仅用于揭示）

- 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

「采铁」系列建筑产出 +20%；采掘部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- iron\_extraction：`country.output.family.iron_extraction_factor`：+20%
- country.output.extractive\_factor：`country.output.extractive_factor`：+5%
  - 效果机制：该科技调整iron\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整country.output.extractive\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 工业采煤 (`tech.industrial_coal_mining`)：该科技需要先掌握 「蒸汽抽水」。
- 石油开采 (`tech.petroleum_extraction`)：该科技需要先掌握 「蒸汽抽水」。

#### 主题路线后继

- 工业采煤 (`tech.industrial_coal_mining`)：该科技是后续节点「工业采煤」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业采煤 (`tech.industrial_coal_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_coal_mining` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 全部路线 | 资源 · 煤炭 (\`route.resource.coal\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 煤矿开采 (`tech.coal_mining`)：该科技需要先掌握 「煤矿开采」。
- 蒸汽抽水 (`tech.steam_pumping`)：该科技需要先掌握 「蒸汽抽水」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「煤炭」产量 +18%；煤炭耗用 -10%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- coal：`country.output.good.coal_factor`：+18%
- use：`country.resource.coal.use_factor`：+10%
  - 效果机制：该科技提升商品 coal 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 公司矿山 (`tech.corporate_mining`)：该科技需要先掌握 「工业采煤」。
- 机械化采矿 (`tech.mechanized_mining`)：该科技需要先掌握 「工业采煤」。

#### 主题路线后继

- 公司矿山 (`tech.corporate_mining`)：该科技是后续节点「公司矿山」的直接前置。
- 机械化采矿 (`tech.mechanized_mining`)：该科技是后续节点「机械化采矿」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 纺织机械 (`tech.textile_machinery`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.textile_machinery` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 织造 (`tech.weaving`)：该科技需要先掌握 「织造」。
- 机械工坊 (`tech.mechanical_workshops`)：该科技需要先掌握 「机械工坊」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「棉花」（bio.cotton）
  - 已发现信号「亚麻」（bio.flax）
  - 已发现信号「棉花样本接触」（contact.cotton）
  - 已发现信号「亚麻样本接触」（contact.flax）

#### 效果摘要

解锁建筑：制衣厂、改良家用织机、蒸汽纺织厂；「织布」系列建筑产出 +18%；商品「煤炭」生产投入 -6%；商品「棉花」产量 +6%；商品「植物纤维」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 布料 (`cloth`)；衣物 (`clothing`)
- **建筑 / 生产方式：** 制衣厂 (`clothing_plant`)；改良家用织机 (`improved_domestic_loom`)；蒸汽纺织厂 (`textile_mill`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **布料**（`good`）：`good.cloth` → `production_access` `unlock` `1.0`；`existing_binding`
- **衣物**（`good`）：`good.clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **制衣厂**（`building`）：`building.clothing_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **改良家用织机**（`building`）：`building.improved_domestic_loom` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **蒸汽纺织厂**（`building`）：`building.textile_mill` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cloth\_weaving：`country.output.family.cloth_weaving_factor`：+18%
- coal：`country.input.good.coal_factor`：+6%
- 棉花：`country.output.good.cotton_fiber_factor`：+6%
- 植物纤维：`country.output.good.flax_fiber_factor`：+6%
  - 效果机制：该科技调整cloth\_weaving\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整coal\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整cotton\_fiber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flax\_fiber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 工厂制 (`tech.factory_system`)：该科技需要先掌握 「纺织机械」。
- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该科技需要先掌握 「纺织机械」。
- 技术纺织品 (`tech.technical_textiles`)：该科技需要先掌握 「纺织机械」。

#### 主题路线后继

- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该科技是后续节点「合成纤维工程」的直接前置。
- 技术纺织品 (`tech.technical_textiles`)：该科技是后续节点「技术纺织品」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 工厂制 (`tech.factory_system`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.factory_system` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 工业组织 (`tech.industrial_organization`)：该科技需要先掌握 「工业组织」。
- 纺织机械 (`tech.textile_machinery`)：该科技需要先掌握 「纺织机械」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）

#### 效果摘要

解锁建筑：现代日用器皿厂、制革厂、工业屠宰场；制造部门产出 +18%；全社会生产投入 -6%；商品「衣物」产量 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 食用油 (`edible_oil`)；皮革 (`leather`)；肉类 (`meat`)；日用器皿 (`pottery`)；生皮 (`raw_hide`)
- **建筑 / 生产方式：** 现代日用器皿厂 (`glassware_factory`)；制革厂 (`leather_plant`)；工业屠宰场 (`mechanized_slaughterhouse`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **食用油**（`good`）：`good.edible_oil` → `production_access` `unlock` `1.0`；`existing_binding`
- **皮革**（`good`）：`good.leather` → `production_access` `unlock` `1.0`；`existing_binding`
- **肉类**（`good`）：`good.meat` → `production_access` `unlock` `1.0`；`existing_binding`
- **日用器皿**（`good`）：`good.pottery` → `production_access` `unlock` `1.0`；`existing_binding`
- **生皮**（`good`）：`good.raw_hide` → `production_access` `unlock` `1.0`；`existing_binding`
- **现代日用器皿厂**（`building`）：`building.glassware_factory` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **制革厂**（`building`）：`building.leather_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **工业屠宰场**（`building`）：`building.mechanized_slaughterhouse` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+18%
- input：`country.production.input_factor`：+6%
- 衣物：`country.output.good.clothing_factor`：+6%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整clothing（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 工业统计 (`tech.industrial_statistics`)：该科技需要先掌握 「工厂制」。
- 劳工组织 (`tech.labor_organization`)：该科技需要先掌握 「工厂制」。
- 流水线组织 (`tech.assembly_line`)：该科技需要先掌握 「工厂制」。
- 工人合作工场 (`tech.worker_cooperatives`)：该科技需要先掌握 「工厂制」。

#### 主题路线后继

- 劳工组织 (`tech.labor_organization`)：该科技是后续节点「劳工组织」的直接前置。
- 流水线组织 (`tech.assembly_line`)：该科技是后续节点「流水线组织」的直接前置。
- 工人合作工场 (`tech.worker_cooperatives`)：该科技是后续节点「工人合作工场」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 机床 (`tech.machine_tools`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.machine_tools` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 全部路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 机械工坊 (`tech.mechanical_workshops`)：该科技需要先掌握 「机械工坊」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「铁矿」（resource.iron\_ore）

#### 效果摘要

解锁建筑：钢制工具厂；「金属工具制造」系列建筑产出 +11.8%；商品「工业机械」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 金属工具 (`tools`)
- **建筑 / 生产方式：** 钢制工具厂 (`tools_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 工业机械厂 (`industrial_machinery_plant`)

#### 结构化内容效果

- **金属工具**（`good`）：`good.tools` → `production_access` `unlock` `1.0`；`existing_binding`
- **钢制工具厂**（`building`）：`building.tools_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- metal\_toolmaking：`country.output.family.metal_toolmaking_factor`：+11.8%
- 工业机械：`country.output.good.industrial_machinery_factor`：+8%
  - 效果机制：该科技调整metal\_toolmaking\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整industrial\_machinery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机械化农业 (`tech.mechanized_agriculture`)：该科技需要先掌握 「机床」。
- 机械收割 (`tech.mechanical_reaping`)：该科技需要先掌握 「机床」。
- 互换零件 (`tech.interchangeable_parts`)：该科技需要先掌握 「机床」。
- 蒸汽锯木 (`tech.steam_sawmilling`)：该科技需要先掌握 「机床」。
- 线膛枪炮 (`tech.military.rifled_weapons`)：该科技需要先掌握 「机床」。
- 内燃机 (`tech.internal_combustion`)：该科技需要先掌握 「机床」。

#### 主题路线后继

- 机械化农业 (`tech.mechanized_agriculture`)：该科技是后续节点「机械化农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 机械化农业 (`tech.mechanized_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanized_agriculture` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 全部路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 农业改良 (`tech.agricultural_improvement`)：该科技需要先掌握 「农业改良」。
- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机床」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业就业体系」（development.agricultural\_employment\_100\_360d）
  - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）

#### 效果摘要

解锁建筑：机械化农场、机械化马铃薯农场；农业部门产出 +16%；旱地承载力耗用 -10%；商品「工业机械」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 谷物 (`grain`)；马铃薯 (`potatoes`)；蔬菜 (`vegetables`)
- **建筑 / 生产方式：** 机械化农场 (`mechanized_farm`)；机械化马铃薯农场 (`method_potato_collector_r6`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 机械化稻作农场 (`method_rice_collector_r6`)

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **马铃薯**（`good`）：`good.potatoes` → `production_access` `unlock` `1.0`；`existing_binding`
- **蔬菜**（`good`）：`good.vegetables` → `production_access` `unlock` `1.0`；`existing_binding`
- **机械化农场**（`building`）：`building.mechanized_farm` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **机械化马铃薯农场**（`building`）：`building.method_potato_collector_r6` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+16%
- use：`country.resource.arable_land.use_factor`：+10%
- 工业机械：`country.output.good.industrial_machinery_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整industrial\_machinery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机械收割 (`tech.mechanical_reaping`)：该科技需要先掌握 「机械化农业」。
- 机械脱粒 (`tech.mechanical_threshing`)：该科技需要先掌握 「机械化农业」。
- 梯田机械化 (`tech.terrace_mechanization`)：该科技需要先掌握 「机械化农业」。
- 出口工业 (`tech.export_led_industry`)：该科技需要先掌握 「机械化农业」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 铁路物流 (`tech.rail_logistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rail_logistics` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 贸易 · 铁路 (\`route.trade.rail\`) |
| 全部路线 | 贸易 · 铁路 (\`route.trade.rail\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。
- 焦炭冶炼 (`tech.coke_smelting`)：该科技需要先掌握 「焦炭冶炼」。

#### 发现启发（仅用于揭示）

- 已发现信号「人口规模 62500」（development.population.62500\_720d）

#### 效果摘要

解锁物资：铁路设备；解锁建筑：铁路设备厂；国内贸易容量 +35%；贸易速度 +30%；采掘部门产出 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铁路设备 (`railway_equipment`)
- **建筑 / 生产方式：** 铁路设备厂 (`railway_equipment_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **铁路设备**（`good`）：`good.railway_equipment` → `production_access` `unlock` `1.0`；`existing_binding`
- **铁路设备厂**（`building`）：`building.railway_equipment_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+35%
- speed：`country.trade.speed_factor`：+30%
- extractive：`country.output.extractive_factor`：+10%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 铁路动员 (`tech.military.rail_mobilization`)：该科技需要先掌握 「铁路物流」。
- 冷链 (`tech.cold_chain`)：该科技需要先掌握 「铁路物流」。
- 全球物流 (`tech.global_logistics`)：该科技需要先掌握 「铁路物流」。

#### 主题路线后继

- 全球物流 (`tech.global_logistics`)：该科技是后续节点「全球物流」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 工业化学 (`tech.industrial_chemistry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_chemistry` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 全部路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。
- 煤矿开采 (`tech.coal_mining`)：该科技需要先掌握 「煤矿开采」。

#### 发现启发（仅用于揭示）

- 已发现信号「活跃产业规模 16」（development.buildings.active\_16\_360d）

#### 效果摘要

解锁物资：工业化学品；解锁建筑：玻璃厂、化学工场、深井盐矿；可利用资源：硫磺矿；制造部门产出 +14%；农业部门产出 +8%；商品「清洁用品」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 玻璃 (`glass`)；工业化学品 (`industrial_chemicals`)；食盐 (`salt`)
- **建筑 / 生产方式：** 玻璃厂 (`glass_plant`)；化学工场 (`industrial_chemicals_plant`)；深井盐矿 (`industrial_salt_mine`)
- **自然资源：** 硫磺矿 (`sulfur`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 高端芯片厂 (`advanced_chip_fab`)；高级成衣厂 (`fine_clothing_plant`)；制革厂 (`leather_plant`)；造纸厂 (`paper_plant`)；制药厂 (`pharmaceuticals_plant`)

#### 结构化内容效果

- **玻璃**（`good`）：`good.glass` → `production_access` `unlock` `1.0`；`existing_binding`
- **工业化学品**（`good`）：`good.industrial_chemicals` → `production_access` `unlock` `1.0`；`existing_binding`
- **食盐**（`good`）：`good.salt` → `production_access` `unlock` `1.0`；`existing_binding`
- **玻璃厂**（`building`）：`building.glass_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **化学工场**（`building`）：`building.industrial_chemicals_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **深井盐矿**（`building`）：`building.industrial_salt_mine` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **硫磺矿**（`resource`）：`resource.sulfur` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+14%
- agriculture：`country.output.agriculture_factor`：+8%
- 清洁用品：`country.output.good.soap_factor`：+6%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整soap（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 无烟火药 (`tech.military.smokeless_powder`)：该科技需要先掌握 「工业化学」。
- 食品工业保存 (`tech.industrial_food_preservation`)：该科技需要先掌握 「工业化学」。
- 热带农产工业 (`tech.tropical_agroindustry`)：该科技需要先掌握 「工业化学」。
- 合成肥料 (`tech.synthetic_fertilizer`)：该科技需要先掌握 「工业化学」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「工业化学」。
- 石油化工 (`tech.petrochemical_industry`)：该科技需要先掌握 「工业化学」。
- 公共卫生体系 (`tech.public_health_systems`)：该科技需要先掌握 「工业化学」。
- 工业生态 (`tech.industrial_ecology`)：该科技需要先掌握 「工业化学」。
- 分子生物学 (`tech.molecular_biology`)：该科技需要先掌握 「工业化学」。
- 稀土分离 (`tech.rare_earth_processing`)：该科技需要先掌握 「工业化学」。

#### 主题路线后继

- 无烟火药 (`tech.military.smokeless_powder`)：该科技是后续节点「无烟火药」的直接前置。
- 电化学 (`tech.electrochemistry`)：该科技是后续节点「电化学」的直接前置。
- 工业生态 (`tech.industrial_ecology`)：该科技是后续节点「工业生态」的直接前置。

#### 跨领域应用

- 石油化工 (`tech.petrochemical_industry`)：该知识参与形成 「石油化工」。
- 现代医学 (`tech.modern_medicine`)：该知识参与形成 「现代医学」。
- 合成肥料 (`tech.synthetic_fertilizer`)：该知识参与形成 「合成肥料」。

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 肥料加工 (`tech.fertilizer_processing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.fertilizer_processing` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 全部路线 | 作物 · 工业农业 (\`route.crop.industrial\`)；资源 · 磷矿 (\`route.resource.phosphate\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 土壤实验 (`tech.soil_experimentation`)：该科技需要先掌握 「土壤实验」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「磷矿石」（resource.phosphate\_rock）
  - 已发现信号「硝石」（resource.saltpeter）
  - 已发现信号「牛」（bio.cattle）
  - 已发现信号「农业产出规模 10000」（development.output.agriculture.10000\_720d）

#### 效果摘要

采掘部门产出 +4.3%；商品「煤炭」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+4.3%
- 煤炭：`country.output.good.coal_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整coal（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 合成肥料 (`tech.synthetic_fertilizer`)：该科技需要先掌握 「肥料加工」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 机械收割 (`tech.mechanical_reaping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanical_reaping` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 全部路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机床」。
- 机械化农业 (`tech.mechanized_agriculture`)：该科技需要先掌握 「机械化农业」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「谷物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 谷物：`country.output.good.grain_factor`：+8%
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机动农业 (`tech.motorized_agriculture`)：该科技需要先掌握 「机械收割」。

#### 主题路线后继

- 机动农业 (`tech.motorized_agriculture`)：该科技是后续节点「机动农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械印刷 (`tech.mechanized_printing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanized_printing` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | institution |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 印刷 (\`route.institution.printing\`) |
| 全部路线 | 制度 · 印刷 (\`route.institution.printing\`)；工艺 · 机械 (\`route.craft.machinery\`) |
| 开局能力标签 | 无 |
| 效果配置 | knowledge |

#### 硬前置（决定研发资格）

- 螺旋压印 (`tech.screw_press_printing`)：该科技需要先掌握 「螺旋压印」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「知识就业 50」（development.employment.knowledge.50\_180d）
  - 已发现信号「知识产出规模 1000」（development.output.knowledge.1000\_360d）

#### 效果摘要

解锁建筑：造纸厂；「造纸」系列建筑产出 +24.9%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 纸张 (`paper`)
- **建筑 / 生产方式：** 造纸厂 (`paper_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **纸张**（`good`）：`good.paper` → `production_access` `unlock` `1.0`；`existing_binding`
- **造纸厂**（`building`）：`building.paper_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- paper\_making：`country.output.family.paper_making_factor`：+24.9%
  - 效果机制：该科技调整paper\_making\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 公共教育 (`tech.public_education`)：该科技需要先掌握 「机械印刷」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 机械脱粒 (`tech.mechanical_threshing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanical_threshing` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 全部路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 机械化农业 (`tech.mechanized_agriculture`)：该科技需要先掌握 「机械化农业」。

#### 发现启发（仅用于揭示）

- 已发现信号「农业就业体系」（development.agricultural\_employment\_100\_360d）

#### 效果摘要

解锁建筑：机械化稻作农场；农业部门产出 +12%；旱地承载力耗用 -6%；商品「食用油」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 稻米 (`rice_grain`)
- **建筑 / 生产方式：** 机械化稻作农场 (`method_rice_collector_r6`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **稻米**（`good`）：`good.rice_grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **机械化稻作农场**（`building`）：`building.method_rice_collector_r6` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+12%
- use：`country.resource.arable_land.use_factor`：+6%
- 食用油：`country.output.good.edible_oil_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整edible\_oil（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 管理层级 (`tech.managerial_hierarchy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.managerial_hierarchy` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 工业组织 (`tech.industrial_organization`)：该科技需要先掌握 「工业组织」。

#### 发现启发（仅用于揭示）

- 已发现信号「人口规模 62500」（development.population.62500\_720d）

#### 效果摘要

解锁建筑：家具厂

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 家具 (`furniture`)
- **建筑 / 生产方式：** 家具厂 (`furniture_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **家具**（`good`）：`good.furniture` → `production_access` `unlock` `1.0`；`existing_binding`
- **家具厂**（`building`）：`building.furniture_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 总参谋部 (`tech.military.general_staff`)：该科技需要先掌握 「管理层级」。
- 公司管理 (`tech.corporate_management`)：该科技需要先掌握 「管理层级」。

#### 主题路线后继

- 总参谋部 (`tech.military.general_staff`)：该科技是后续节点「总参谋部」的直接前置。
- 公司管理 (`tech.corporate_management`)：该科技是后续节点「公司管理」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业统计 (`tech.industrial_statistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_statistics` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 全部路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 工厂制 (`tech.factory_system`)：该科技需要先掌握 「工厂制」。
- 概率与统计 (`tech.probability_statistics`)：该科技需要先掌握 「概率与统计」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全社会生产投入 -6%；制造部门产出 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+6%
- manufacturing：`country.output.manufacturing_factor`：+10%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 公司管理 (`tech.corporate_management`)：该科技需要先掌握 「工业统计」。
- 工业质量控制 (`tech.industrial_quality_control`)：该科技需要先掌握 「工业统计」。

#### 主题路线后继

- 工业质量控制 (`tech.industrial_quality_control`)：该科技是后续节点「工业质量控制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 互换零件 (`tech.interchangeable_parts`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.interchangeable_parts` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 全部路线 | 工艺 · 机械 (\`route.craft.machinery\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机床」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

解锁物资：工业机械；解锁建筑：工业机械厂；全社会生产投入 -1.6%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 工业机械 (`industrial_machinery`)
- **建筑 / 生产方式：** 工业机械厂 (`industrial_machinery_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 发动机厂 (`engines_plant`)

#### 结构化内容效果

- **工业机械**（`good`）：`good.industrial_machinery` → `production_access` `unlock` `1.0`；`existing_binding`
- **工业机械厂**（`building`）：`building.industrial_machinery_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+1.6%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 流水线组织 (`tech.assembly_line`)：该科技需要先掌握 「互换零件」。
- 线膛枪炮 (`tech.military.rifled_weapons`)：该科技需要先掌握 「互换零件」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 劳工组织 (`tech.labor_organization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.labor_organization` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 工厂制 (`tech.factory_system`)：该科技需要先掌握 「工厂制」。
- 工资契约 (`tech.wage_contracts`)：该科技需要先掌握 「工资契约」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）
  - 已发现信号「聚落等级 4」（development.settlement.tier\_4\_720d）

#### 效果摘要

制造部门产出 +5.5%；产业工人满意度 +1.8%；商品「衣物」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+5.5%
- satisfaction\_bp：`economy.profession.industrial_worker.satisfaction_bp`：+18000%
- 衣物：`country.output.good.clothing_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整clothing（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 流水线组织 (`tech.assembly_line`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.assembly_line` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 互换零件 (`tech.interchangeable_parts`)：该科技需要先掌握 「互换零件」。
- 工厂制 (`tech.factory_system`)：该科技需要先掌握 「工厂制」。
- 手工工场 (`tech.manufactory_system`)：该科技需要先掌握 「手工工场」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）

#### 效果摘要

解锁建筑：主食加工厂；制造部门产出 +15.1%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 熟制主食 (`prepared_staples`)
- **建筑 / 生产方式：** 主食加工厂 (`staple_food_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **熟制主食**（`good`）：`good.prepared_staples` → `production_access` `unlock` `1.0`；`existing_binding`
- **主食加工厂**（`building`）：`building.staple_food_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+15.1%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 大规模生产 (`tech.mass_production`)：该科技需要先掌握 「流水线组织」。
- 预制装配 (`tech.prefabricated_construction`)：该科技需要先掌握 「流水线组织」。

#### 主题路线后继

- 大规模生产 (`tech.mass_production`)：该科技是后续节点「大规模生产」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 工业化 (`tech.industrialization`)

### 蒸汽锯木 (`tech.steam_sawmilling`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.steam_sawmilling` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 生态 · 森林 (\`route.ecology.forest\`) |
| 全部路线 | 生态 · 森林 (\`route.ecology.forest\`)；能源 · 蒸汽 (\`route.energy.steam\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握 「手工锯木」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。
- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机床」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「森林」（landform.forest）
  - 已发现信号「制造就业 50」（development.employment.manufacturing.50\_180d）

#### 效果摘要

解锁建筑：蒸汽锯木厂；木材耗用 -12%；全国建设成本 -6%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 木材 (`lumber`)
- **建筑 / 生产方式：** 蒸汽锯木厂 (`method_lumber_plant_r6`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **木材**（`good`）：`good.lumber` → `production_access` `unlock` `1.0`；`existing_binding`
- **蒸汽锯木厂**（`building`）：`building.method_lumber_plant_r6` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.timber.use_factor`：+12%
- cost：`country.construction.cost_factor`：+6%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

- 林产工业 (`tech.forest_products_industry`)：该科技需要先掌握 「蒸汽锯木」。

#### 主题路线后继

- 林产工业 (`tech.forest_products_industry`)：该科技是后续节点「林产工业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 公司矿山 (`tech.corporate_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.corporate_mining` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`)；制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 工业采煤 (`tech.industrial_coal_mining`)：该科技需要先掌握 「工业采煤」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

商品「铁矿石」贸易容量 +10%；建筑「煤矿」产出 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 7 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.good.iron_ore.capacity_factor`：+10%
- coal\_mine：`country.output.building.coal_mine_factor`：+10%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`economy_runtime_trade.cpp:760-783`
  - 效果机制：该科技调整coal\_mine\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`

#### 被以下科技作为硬前置

- 矿冶联合 (`tech.merged_mine_smelt_complex`)：该科技需要先掌握 「公司矿山」。
- 冶炼整合 (`tech.smelting_line_integration`)：该科技需要先掌握 「公司矿山」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工人合作工场 (`tech.worker_cooperatives`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.worker_cooperatives` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 社群 (\`route.institution.community\`) |
| 全部路线 | 制度 · 社群 (\`route.institution.community\`)；制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 合作社组织 (`tech.cooperative_association`)：该科技需要先掌握 「合作社组织」。
- 工厂制 (`tech.factory_system`)：该科技需要先掌握 「工厂制」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 有限责任公司 (`tech.limited_liability`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.limited_liability` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；工艺 · 工厂 (\`route.craft.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 保险与精算 (`tech.actuarial_insurance`)：该科技需要先掌握 「保险与精算」。
- 工业组织 (`tech.industrial_organization`)：该科技需要先掌握 「工业组织」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

贸易理念点 +20%；商贸理念强度 +15%

#### 机会成本

占用社会研究预算，推迟工业技术路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- point\_trade：`country.ideology.point_trade_factor`：+20%
- commerce：`country.ideology.school_strength_factor.commerce`：+15%
  - 效果机制：该科技调整point\_trade\_factor。
  - 运行时消费者：`ideology_runtime_offers.cpp:347-348`
  - 效果机制：该科技调整commerce。
  - 运行时消费者：`ideology_runtime_commands.cpp:110-113`

#### 被以下科技作为硬前置

- 中央银行体系 (`tech.central_banking`)：该科技需要先掌握 「有限责任公司」。

#### 主题路线后继

- 中央银行体系 (`tech.central_banking`)：该科技是后续节点「中央银行体系」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 微生物学 (`tech.microbiology`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.microbiology` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 工艺 · 实验 (\`route.craft.experimental\`) |
| 全部路线 | 工艺 · 实验 (\`route.craft.experimental\`)；工艺 · 储藏 (\`route.craft.storage\`) |
| 开局能力标签 | 无 |
| 效果配置 | science |

#### 硬前置（决定研发资格）

- 科学分类 (`tech.scientific_classification`)：该科技需要先掌握 「科学分类」。
- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

人口自然死亡率 -8%；科学领域研究效率 +12%

#### 机会成本

占用科学研究预算，推迟蒸汽工业路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+8%
- science\_efficiency：`country.research.science_efficiency`：+12%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 现代医学 (`tech.modern_medicine`)：该科技需要先掌握 「微生物学」。
- 遗传学 (`tech.genetics`)：该科技需要先掌握 「微生物学」。

#### 主题路线后继

- 遗传学 (`tech.genetics`)：该科技是后续节点「遗传学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业化 (`tech.industrialization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrialization` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 968000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +3.2%；制造部门产出 +8.2%；工造理念强度 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 14 项候选中的任意 5 项：
- 机械化农业 (`tech.mechanized_agriculture`)
- 机床 (`tech.machine_tools`)
- 热力学 (`tech.thermodynamics`)
- 工厂制 (`tech.factory_system`)
- 肥料加工 (`tech.fertilizer_processing`)
- 蒸汽动力 (`tech.steam_power`)
- 工业化学 (`tech.industrial_chemistry`)
- 劳工组织 (`tech.labor_organization`)
- 工业组织 (`tech.industrial_organization`)
- 铁路物流 (`tech.rail_logistics`)
- 机械印刷 (`tech.mechanized_printing`)
- 流水线组织 (`tech.assembly_line`)
- 纺织机械 (`tech.textile_machinery`)
- 工业采煤 (`tech.industrial_coal_mining`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+3.2%
- manufacturing：`country.output.manufacturing_factor`：+8.2%
- industry：`country.ideology.school_strength_factor.industry`：+10%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整industry。
  - 运行时消费者：`ideology_runtime_commands.cpp:110-113`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 线膛枪炮 (`tech.military.rifled_weapons`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.rifled_weapons` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 军事 · 枪械 (\`route.military.firearms\`) |
| 全部路线 | 军事 · 枪械 (\`route.military.firearms\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 互换零件 (`tech.interchangeable_parts`)：该科技需要先掌握 「互换零件」。
- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机床」。
- 机械制药 (`tech.military.powder_milling`)：该科技需要先掌握 「机械制药」。
- 块炼铁 (`tech.iron_smelting`)：该科技需要先掌握 「块炼铁」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：现代步枪、现代钢炮；解锁建筑：步枪厂、钢炮厂；寸土不让参数 +10%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 现代步枪 (`rifles`)；现代钢炮 (`steel_artillery`)
- **建筑 / 生产方式：** 步枪厂 (`rifle_works`)；钢炮厂 (`steel_ordnance_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **现代步枪**（`good`）：`good.rifles` → `production_access` `unlock` `1.0`；`existing_binding`
- **现代钢炮**（`good`）：`good.steel_artillery` → `production_access` `unlock` `1.0`；`existing_binding`
- **步枪厂**（`building`）：`building.rifle_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **钢炮厂**（`building`）：`building.steel_ordnance_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- hold\_the\_line：`country.military.rule.hold_the_line`：+10%
  - 效果机制：该科技调整hold\_the\_line。
  - 运行时消费者：`military_core_war.cpp:341`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 铁路动员 (`tech.military.rail_mobilization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.rail_mobilization` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 全部路线 | 制度 · 交通干线 (\`route.institution.thoroughfare\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 铁路物流 (`tech.rail_logistics`)：该科技需要先掌握 「铁路物流」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

本土行军 +50%；车队速度 +100%；闪击参数 +10%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- logistics\_move：`country.military.logistics_move_factor`：+50%
- supply\_transport：`country.military.supply_transport_factor`：×2
- blitz：`country.military.rule.blitz`：+10%
  - 效果机制：该科技调整logistics\_move\_factor。
  - 运行时消费者：`military_core_path.cpp:354`
  - 效果机制：该科技调整supply\_transport\_factor。
  - 运行时消费者：`military_core_maintenance.inc:463`
  - 效果机制：该科技调整blitz。
  - 运行时消费者：`military_core_war.cpp:335`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 总参谋部 (`tech.military.general_staff`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.general_staff` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 行政编制 (\`route.institution.bureaucracy\`) |
| 全部路线 | 制度 · 行政编制 (\`route.institution.bureaucracy\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 管理层级 (`tech.managerial_hierarchy`)：该科技需要先掌握 「管理层级」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：兵站；战斗宽度 +25%；组织度恢复 +10%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 兵站 (`army_depot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **兵站**（`building`）：`building.army_depot` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- frontage：`country.military.frontage_factor`：+25%
- organization\_recovery：`country.military.organization_recovery_factor`：+10%
  - 效果机制：该科技调整frontage\_factor。
  - 运行时消费者：`military_core_war.cpp:683`
  - 效果机制：该科技调整organization\_recovery\_factor。
  - 运行时消费者：`military_core_personnel.cpp:953`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 无烟火药 (`tech.military.smokeless_powder`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.smokeless_powder` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 棉纺 (\`route.resource.cotton\`) |
| 全部路线 | 资源 · 棉纺 (\`route.resource.cotton\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。
- 机械制药 (`tech.military.powder_milling`)：该科技需要先掌握 「机械制药」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「军用发射药」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 军用发射药：`country.output.good.black_powder_factor`：+8%
  - 效果机制：该科技调整black\_powder（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机枪 (`tech.military.machine_guns`)：该科技需要先掌握 「无烟火药」。
- 连续硝化 (`tech.military.continuous_nitration`)：该科技需要先掌握 「无烟火药」。

#### 主题路线后继

- 连续硝化 (`tech.military.continuous_nitration`)：该科技是后续节点「连续硝化」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 食品工业保存 (`tech.industrial_food_preservation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_food_preservation` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | food |

#### 硬前置（决定研发资格）

- 罐头工业化 (`tech.industrial_canning`)：该科技需要先掌握 「罐头工业化」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 已发现信号「化工过程控制突破」（breakthrough.chemical\_process\_control）

#### 效果摘要

商品「加工食品」产量 +16%；人口自然死亡率 -4%

#### 机会成本

占用蒸汽时代的通用研究预算，延后同代的铁路与机械锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- canned\_fish：`country.output.good.processed_food_factor`：+16%
- death：`country.population.death_factor`：+4%
  - 效果机制：该科技提升商品 canned\_fish 产出效率。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`

#### 被以下科技作为硬前置

- 冷链物流产业 (`tech.cold_chain_industry`)：该科技需要先掌握 「食品工业保存」。

#### 主题路线后继

- 冷链物流产业 (`tech.cold_chain_industry`)：该科技是后续节点「冷链」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 热带农产工业 (`tech.tropical_agroindustry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tropical_agroindustry` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.tropical\_commodities |
| 主要路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 全部路线 | 作物 · 热带作物 (\`route.crop.tropical\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 种植园加工 (`tech.plantation_processing`)：该科技需要先掌握 「种植园加工」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 已发现信号「化工过程控制突破」（breakthrough.chemical\_process\_control）

#### 效果摘要

热带雨林·农业产出 +18%；国内贸易容量 +12%

#### 机会成本

占用蒸汽时代的通用研究预算，延后同代的铁路与机械锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.jungle.agriculture_factor`：+18%
- capacity：`country.trade.capacity_factor`：+12%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 土地改革 (`tech.land_reform`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.land_reform` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.land\_institutions |
| 主要路线 | 制度 · 记录 (\`route.institution.records\`) |
| 全部路线 | 制度 · 记录 (\`route.institution.records\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 习惯佃作 (`tech.customary_tenancy`)：该科技需要先掌握 「习惯佃作」。
- 庄园司法 (`tech.manorial_jurisdiction`)：该科技需要先掌握 「庄园司法」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「人口规模 12500」（development.population.12500\_360d）
  - 已发现信号「聚落等级 3」（development.settlement.tier\_3\_360d）

#### 效果摘要

佃农满意度 +1.25%

#### 机会成本

占用蒸汽时代的通用研究预算，延后同代的工业与铁路锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- satisfaction\_bp：`economy.profession.tenant_farmer.satisfaction_bp`：+12500%
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 梯田机械化 (`tech.terrace_mechanization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.terrace_mechanization` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.tuber\_highland |
| 主要路线 | 生态 · 高地 (\`route.ecology.highland\`) |
| 全部路线 | 生态 · 高地 (\`route.ecology.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 高地块茎农业 (`tech.highland_tuber_farming`)：该科技需要先掌握 「高地块茎农业」。
- 机械化农业 (`tech.mechanized_agriculture`)：该科技需要先掌握 「机械化农业」。

#### 发现启发（仅用于揭示）

- 已发现信号「自动化突破」（breakthrough.automation）

#### 效果摘要

高原·农业产出 +13.4%

#### 机会成本

占用蒸汽时代的通用研究预算，延后同代的工业与铁路锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.landform.plateau.agriculture_factor`：+13.4%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱作耕地 (`tech.dryland_cropland`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.dryland_cropland` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 全部路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 旱作小麦田 (`tech.dryland_wheat_cultivation`)：该科技需要先掌握「旱作小麦田」。

#### 发现启发（仅用于揭示）

- 已完成科技「旱作小麦田」（tech.dryland\_wheat\_cultivation）

#### 效果摘要

温带草原·农业产出 +23.2%；硬叶灌丛·农业产出 +28.5%；泛滥平原·农业产出 -3.3%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.steppe.agriculture_factor`：+23.2%
- agriculture：`country.output.terrain.chaparral.agriculture_factor`：+28.5%
- agriculture：`country.output.terrain.floodplain.agriculture_factor`：+3.3%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 集雨网络 (`tech.rainwater_catchment_grid`)：该科技需要先掌握 「tech.dryland\_cropland」。

#### 主题路线后继

- 集雨网络 (`tech.rainwater_catchment_grid`)：该科技是后续节点「集雨网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 出口工业 (`tech.export_led_industry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.export_led_industry` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 工业 · 生产线 (\`route.industry.production\_line\`) |
| 全部路线 | 工业 · 生产线 (\`route.industry.production\_line\`)；经济 · 贸易商品 (\`route.economy.trade\_goods\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 机械化农业 (`tech.mechanized_agriculture`)：该科技需要先掌握 「机械化农业」。
- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

制造部门产出 +12%；国内贸易容量 +14%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+12%
- capacity：`country.trade.capacity_factor`：+14%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 远洋渔业 (`tech.merged_distant_water_fishery`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.merged_distant_water_fishery` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 生态 · 渔业 (\`route.ecology.fishery\`) |
| 全部路线 | 生态 · 渔业 (\`route.ecology.fishery\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 潮间带采集 (`tech.coastal_fishing`)：该科技需要先掌握 「潮间带采集」。
- 远洋船舶设计 (`tech.oceanic_ship_design`)：该科技需要先掌握 「远洋船舶设计」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

建筑「远洋渔场」产出 +18%；海洋鱼类耗用 -4%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- method\_marine\_fish\_collector\_r4：`country.output.building.method_marine_fish_collector_r4_factor`：+18%
- use：`country.resource.marine_fish.use_factor`：+4%
  - 效果机制：该科技调整method\_marine\_fish\_collector\_r4\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

- 礁盘渔业 (`tech.reef_fishery`)：该科技需要先掌握「远洋渔业」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 矿冶联合 (`tech.merged_mine_smelt_complex`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.merged_mine_smelt_complex` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 公司矿山 (`tech.corporate_mining`)：该科技需要先掌握 「公司矿山」。
- 蒸汽动力 (`tech.steam_power`)：该科技需要先掌握 「蒸汽动力」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

采掘部门产出 +12%；制造部门产出 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+12%
- manufacturing：`country.output.manufacturing_factor`：+10%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 极地作物驯化 (`tech.polar_crop_acclimatization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.polar_crop_acclimatization` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 系统育种 (`tech.crop_breeding`)：该科技需要先掌握「系统育种」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「苔原」（landform.tundra）
  - 已发现信号「针叶林」（landform.conifer\_forest）

#### 效果摘要

极地作物·寒害损失 -18%；寒冷损失 -10%；农业部门产出 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- cold\_stress\_loss：`country.climate.profile.polar_crop.cold_stress_loss_factor`：+18%
- cold\_stress：`country.climate.cold_stress_factor`：+10%
- agriculture：`country.output.agriculture_factor`：+6%
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 港口腹地 (`tech.port_hinterland_grid`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.port_hinterland_grid` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 538000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 经济 · 贸易商品 (\`route.economy.trade\_goods\`) |
| 全部路线 | 经济 · 贸易商品 (\`route.economy.trade\_goods\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 市场制度 (`tech.market_institutions`)：该科技需要先掌握 「市场制度」。
- 远洋航海 (`tech.oceanic_navigation`)：该科技需要先掌握 「远洋航海」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

国内贸易容量 +24%；贸易速度 +16%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+24%
- speed：`country.trade.speed_factor`：+16%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 集雨网络 (`tech.rainwater_catchment_grid`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rainwater_catchment_grid` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 全部路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 旱作耕地 (`tech.dryland_cropland`)：该科技需要先掌握 「tech.dryland\_cropland」。
- 旱作保水 (`tech.dryland_water_retention`)：该科技需要先掌握 「旱作保水」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

温带草原·农业产出 +12.7%；耐旱作物·旱灾损失 -10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.steppe.agriculture_factor`：+12.7%
- drought\_loss：`country.climate.profile.xeric_crop.drought_loss_factor`：+10%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 礁盘渔业 (`tech.reef_fishery`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.reef_fishery` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 生态 · 渔业 (\`route.ecology.fishery\`) |
| 全部路线 | 生态 · 渔业 (\`route.ecology.fishery\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 远洋渔业 (`tech.merged_distant_water_fishery`)：该科技需要先掌握「远洋渔业」。

#### 发现启发（仅用于揭示）

- 已完成科技「远洋渔业」（tech.merged\_distant\_water\_fishery）

#### 效果摘要

商品「鱼类」产量 +16%；海洋鱼类耗用 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- fish：`country.output.good.fish_factor`：+16%
- use：`country.resource.marine_fish.use_factor`：+8%
  - 效果机制：该科技调整fish\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 寒林木材加工 (`tech.taiga_timber_processing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.taiga_timber_processing` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 手工锯木 (`tech.timber_sawing`)：该科技需要先掌握「手工锯木」。

#### 发现启发（仅用于揭示）

- 已发现信号「针叶林」（landform.conifer\_forest）

#### 效果摘要

针叶林·制造产出 +28.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.terrain.taiga.manufacturing_factor`：+28.5%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 苔原采收 (`tech.tundra_harvest_economy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.tundra_harvest_economy` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 食物储藏 (`tech.food_storage`)：该科技需要先掌握「食物储藏」。

#### 发现启发（仅用于揭示）

- 已发现信号「苔原」（landform.tundra）

#### 效果摘要

冻原·采掘产出 +25.9%；冻原·农业产出 -7.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.tundra.extractive_factor`：+25.9%
- agriculture：`country.output.terrain.tundra.agriculture_factor`：+7.5%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 高山寒牧 (`tech.alpine_cold_husbandry`)：该科技需要先掌握 「tech.tundra\_harvest\_economy」。
- 极地牧业 (`tech.polar_pastoralism`)：该科技需要先掌握 「tech.tundra\_harvest\_economy」。
- 寒漠农艺 (`tech.cold_desert_agronomy`)：该科技需要先掌握 「tech.tundra\_harvest\_economy」。

#### 主题路线后继

- 高山寒牧 (`tech.alpine_cold_husbandry`)：该科技是后续节点「高山寒牧」的直接前置。
- 寒漠农艺 (`tech.cold_desert_agronomy`)：该科技是后续节点「寒漠农艺」的直接前置。
- 极地牧业 (`tech.polar_pastoralism`)：该科技是后续节点「极地牧业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高山寒牧 (`tech.alpine_cold_husbandry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.alpine_cold_husbandry` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`)；地理 · 高地 (\`route.geography.highland\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 高原作物档案 (`tech.highland_crop_archive`)：该科技需要先掌握 「tech.highland\_crop\_archive」。
- 苔原采收 (`tech.tundra_harvest_economy`)：该科技需要先掌握 「tech.tundra\_harvest\_economy」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「牦牛」（bio.yak）
  - 已发现信号「高原」（landform.high\_plateau）
  - 已发现信号「山地」（landform.mountain）
  - 已发现信号「苔原」（landform.tundra）

#### 效果摘要

高峰·农业产出 +28.5%；高地作物·寒害损失 -10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.landform.peak.agriculture_factor`：+28.5%
- cold\_stress\_loss：`country.climate.profile.highland_crop.cold_stress_loss_factor`：+10%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 极地牧业 (`tech.polar_pastoralism`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.polar_pastoralism` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`)；生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 苔原采收 (`tech.tundra_harvest_economy`)：该科技需要先掌握 「tech.tundra\_harvest\_economy」。
- 畜牧驯养 (`tech.animal_husbandry`)：该科技需要先掌握 「畜牧驯养」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「牦牛」（bio.yak）
  - 已发现信号「苔原」（landform.tundra）

#### 效果摘要

冻原·采掘产出 +14.1%；牧场畜牧·寒害损失 -10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.tundra.extractive_factor`：+14.1%
- cold\_stress\_loss：`country.climate.profile.pasture_livestock.cold_stress_loss_factor`：+10%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱生作物档案 (`tech.xeric_crop_archive`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.xeric_crop_archive` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 全部路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 旱作保水 (`tech.dryland_water_retention`)：该科技需要先掌握「旱作保水」。

#### 发现启发（仅用于揭示）

- 已完成科技「旱作保水」（tech.dryland\_water\_retention）

#### 效果摘要

耐旱作物·旱灾损失 -12%；耐旱作物·洪灾损失 -12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.xeric_crop.drought_loss_factor`：+12%
- flood\_loss：`country.climate.profile.xeric_crop.flood_loss_factor`：+12%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 旱区矿水 (`tech.arid_mine_water`)：该科技需要先掌握 「tech.xeric\_crop\_archive」。
- 寒漠农艺 (`tech.cold_desert_agronomy`)：该科技需要先掌握 「tech.xeric\_crop\_archive」。

#### 主题路线后继

- 旱区矿水 (`tech.arid_mine_water`)：该科技是后续节点「旱区矿水」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 旱区矿水 (`tech.arid_mine_water`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.arid_mine_water` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 气候 · 干旱 (\`route.climate.drought\`) |
| 全部路线 | 气候 · 干旱 (\`route.climate.drought\`)；资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 旱生作物档案 (`tech.xeric_crop_archive`)：该科技需要先掌握 「tech.xeric\_crop\_archive」。
- 地质勘探 (`tech.geological_prospecting`)：该科技需要先掌握 「地质勘探」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

方山·采掘产出 +16%；荒原·采掘产出 +14%；旱灾损失 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.mesa.extractive_factor`：+16%
- extractive：`country.output.terrain.badlands.extractive_factor`：+14%
- drought\_loss：`country.climate.drought_loss_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 寒漠农艺 (`tech.cold_desert_agronomy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cold_desert_agronomy` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 296000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 气候 · 寒冷 (\`route.climate.cold\`) |
| 全部路线 | 气候 · 寒冷 (\`route.climate.cold\`)；气候 · 干旱 (\`route.climate.drought\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 苔原采收 (`tech.tundra_harvest_economy`)：该科技需要先掌握 「tech.tundra\_harvest\_economy」。
- 旱生作物档案 (`tech.xeric_crop_archive`)：该科技需要先掌握 「tech.xeric\_crop\_archive」。

#### 发现启发（仅用于揭示）

- 已发现信号「干旱盆地」（landform.arid\_basin）

#### 效果摘要

寒漠·农业产出 +28.5%；寒冷损失 -6.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.terrain.cold_desert.agriculture_factor`：+28.5%
- cold\_stress：`country.climate.cold_stress_factor`：+6.5%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 兵站 (`app.army_depot`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.army_depot` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 总参谋部 (`tech.military.general_staff`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 兵站 (`army_depot`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 建筑构件厂 (`app.construction_components_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.construction_components_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 早期玻璃烧制 (`tech.early_glassmaking`)：该知识是此产业交汇自动生效的必要条件。
- 钢筋混凝土 (`tech.reinforced_concrete`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 建筑构件厂 (`construction_components_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家具厂 (`app.furniture_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.furniture_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 管理层级 (`tech.managerial_hierarchy`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。
- 织造 (`tech.weaving`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 家具厂 (`furniture_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 玻璃厂 (`app.glass_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.glass_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 早期玻璃烧制 (`tech.early_glassmaking`)：该知识是此产业交汇自动生效的必要条件。
- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 玻璃厂 (`glass_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 现代日用器皿厂 (`app.glassware_factory`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.glassware_factory` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 早期玻璃烧制 (`tech.early_glassmaking`)：该知识是此产业交汇自动生效的必要条件。
- 工厂制 (`tech.factory_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 现代日用器皿厂 (`glassware_factory`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 改良家用织机 (`app.improved_domestic_loom`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.improved_domestic_loom` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 沤麻 (`tech.flax_retting`)：该知识是此产业交汇自动生效的必要条件。
- 纺织机械 (`tech.textile_machinery`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 改良家用织机 (`improved_domestic_loom`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 化学工场 (`app.industrial_chemicals_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.industrial_chemicals_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 火药配制 (`tech.gunpowder_formulation`)：该知识是此产业交汇自动生效的必要条件。
- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 化学工场 (`industrial_chemicals_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业机械厂 (`app.industrial_machinery_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.industrial_machinery_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 互换零件 (`tech.interchangeable_parts`)：该知识是此产业交汇自动生效的必要条件。
- 机床 (`tech.machine_tools`)：该知识是此产业交汇自动生效的必要条件。
- 蒸汽动力 (`tech.steam_power`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 工业机械厂 (`industrial_machinery_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 深井盐矿 (`app.industrial_salt_mine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.industrial_salt_mine` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 卤水采集 (`tech.brine_collection`)：该知识是此产业交汇自动生效的必要条件。
- 火药武器 (`tech.gunpowder_weapons`)：该知识是此产业交汇自动生效的必要条件。
- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。
- 盐渍保存 (`tech.salt_preservation`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 深井盐矿 (`industrial_salt_mine`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 制革厂 (`app.leather_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.leather_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 工厂制 (`tech.factory_system`)：该知识是此产业交汇自动生效的必要条件。
- 皮革鞣制 (`tech.hide_tanning`)：该知识是此产业交汇自动生效的必要条件。
- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 制革厂 (`leather_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械化农场 (`app.mechanized_farm`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.mechanized_farm` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 机械化农业 (`tech.mechanized_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 机械化农场 (`mechanized_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业屠宰场 (`app.mechanized_slaughterhouse`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.mechanized_slaughterhouse` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 工厂制 (`tech.factory_system`)：该知识是此产业交汇自动生效的必要条件。
- 畜群管理 (`tech.herd_management`)：该知识是此产业交汇自动生效的必要条件。
- 屠宰分割 (`tech.meat_processing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 工业屠宰场 (`mechanized_slaughterhouse`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械化马铃薯农场 (`app.method_potato_collector_r6`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_potato_collector_r6` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 机械化农业 (`tech.mechanized_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 机械化马铃薯农场 (`method_potato_collector_r6`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械化稻作农场 (`app.method_rice_collector_r6`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_rice_collector_r6` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 机械脱粒 (`tech.mechanical_threshing`)：该知识是此产业交汇自动生效的必要条件。
- 机械化农业 (`tech.mechanized_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 芦苇收割 (`tech.reed_harvesting`)：该知识是此产业交汇自动生效的必要条件。
- 野生稻采集 (`tech.wild_rice_collection`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 机械化稻作农场 (`method_rice_collector_r6`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 蒸汽航运船坞 (`app.method_steam_shipping`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_steam_shipping` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 海岸船厂 (`tech.coastal_shipyards`)：该知识是此产业交汇自动生效的必要条件。
- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 远洋航海 (`tech.oceanic_navigation`)：该知识是此产业交汇自动生效的必要条件。
- 蒸汽动力 (`tech.steam_power`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 蒸汽航运船坞 (`method_steam_shipping`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 造纸厂 (`app.paper_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.paper_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。
- 机械印刷 (`tech.mechanized_printing`)：该知识是此产业交汇自动生效的必要条件。
- 植物纤维抄纸 (`tech.plant_fiber_papermaking`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 造纸厂 (`paper_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 步枪厂 (`app.rifle_works`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.rifle_works` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 线膛枪炮 (`tech.military.rifled_weapons`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 步枪厂 (`rifle_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 主食加工厂 (`app.staple_food_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.staple_food_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 流水线组织 (`tech.assembly_line`)：该知识是此产业交汇自动生效的必要条件。
- 谷物脱粒 (`tech.grain_threshing`)：该知识是此产业交汇自动生效的必要条件。
- 家庭土地占有 (`tech.household_landholding`)：该知识是此产业交汇自动生效的必要条件。
- 螺旋压印 (`tech.screw_press_printing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 主食加工厂 (`staple_food_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 蒸汽机工厂 (`app.steam_engine_works`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.steam_engine_works` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 蒸汽动力 (`tech.steam_power`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 蒸汽机工厂 (`steam_engine_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 钢炮厂 (`app.steel_ordnance_works`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.steel_ordnance_works` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 线膛枪炮 (`tech.military.rifled_weapons`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 钢炮厂 (`steel_ordnance_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 钢制工具厂 (`app.tools_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.tools_plant` |
| 时代 | 蒸汽时代 (`steam`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 块炼铁 (`tech.iron_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 机床 (`tech.machine_tools`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 钢制工具厂 (`tools_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-8"></a>
## 电气时代

共 36 项研究科技、10 项自动应用，科技研究成本范围 674000-2210000；时代里程碑：电气社会 (`tech.electrical_society`)。

### 合成肥料 (`tech.synthetic_fertilizer`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.synthetic_fertilizer` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 全部路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 肥料加工 (`tech.fertilizer_processing`)：该科技需要先掌握 「肥料加工」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「农业就业体系」（development.agricultural\_employment\_100\_360d）
  - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
  - 已发现信号「磷矿石」（resource.phosphate\_rock）

#### 效果摘要

解锁建筑：化肥厂；农业部门产出 +20%；旱地承载力耗用 -12%；商品「工业化学品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 肥料 (`fertilizer`)
- **建筑 / 生产方式：** 化肥厂 (`fertilizer_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 现代发射药厂 (`propellant_plant`)

#### 结构化内容效果

- **肥料**（`good`）：`good.fertilizer` → `production_access` `unlock` `1.0`；`existing_binding`
- **化肥厂**（`building`）：`building.fertilizer_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+20%
- use：`country.resource.arable_land.use_factor`：+12%
- 工业化学品：`country.output.good.industrial_chemicals_factor`：+8%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整industrial\_chemicals（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 工业农学 (`tech.industrial_agronomy`)：该科技需要先掌握 「合成肥料」。

#### 主题路线后继

- 工业农学 (`tech.industrial_agronomy`)：该科技是后续节点「工业农学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 公共教育 (`tech.public_education`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.public_education` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 2210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 教育 (\`route.institution.education\`) |
| 全部路线 | 制度 · 教育 (\`route.institution.education\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 机械印刷 (`tech.mechanized_printing`)：该科技需要先掌握 「机械印刷」。
- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「官僚行政」。

#### 发现启发（仅用于揭示）

- 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

解锁建筑：工业研究实验室；研究机构产出 +20%；知识部门产出 +15%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 科技值 (`technology_points`)
- **建筑 / 生产方式：** 工业研究实验室 (`industrial_research_laboratory`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **工业研究实验室**（`building`）：`building.industrial_research_laboratory` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- institution\_output：`country.research.institution_output_factor`：+20%
- knowledge：`country.output.knowledge_factor`：+15%
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 工业研究 (`tech.industrial_research`)：该科技需要先掌握 「公共教育」。
- 国家实验室 (`tech.national_laboratories`)：该科技需要先掌握「公共教育」。
- 公共卫生体系 (`tech.public_health_systems`)：该科技需要先掌握 「公共教育」。
- 知识经济 (`tech.knowledge_economy`)：该科技需要先掌握 「公共教育」。

#### 主题路线后继

- 知识经济 (`tech.knowledge_economy`)：该科技是后续节点「知识经济」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 石油开采 (`tech.petroleum_extraction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.petroleum_extraction` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 全部路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 地质勘探 (`tech.geological_prospecting`)：该科技需要先掌握 「地质勘探」。
- 蒸汽抽水 (`tech.steam_pumping`)：该科技需要先掌握 「蒸汽抽水」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「石油」（resource.oil）
  - 已发现信号「原油与燃料贸易接触」（contact.oil）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

解锁物资：油气；解锁建筑：油田；可利用资源：石油；「石油开采」系列建筑产出 +22.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 油气 (`crude_oil`)
- **建筑 / 生产方式：** 油田 (`oil_collector`)
- **自然资源：** 石油 (`oil`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **油气**（`good`）：`good.crude_oil` → `production_access` `unlock` `1.0`；`existing_binding`
- **油田**（`building`）：`building.oil_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **石油**（`resource`）：`resource.oil` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- oil\_extraction：`country.output.family.oil_extraction_factor`：+22.5%
  - 效果机制：该科技调整oil\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 石油炼制 (`tech.petroleum_refining`)：该科技需要先掌握 「石油开采」。
- 石油钻探 (`tech.petroleum_drilling`)：该科技需要先掌握 「石油开采」。

#### 主题路线后继

- 石油炼制 (`tech.petroleum_refining`)：该科技是后续节点「石油炼制」的直接前置。
- 石油钻探 (`tech.petroleum_drilling`)：该科技是后续节点「石油钻探」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 石油炼制 (`tech.petroleum_refining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.petroleum_refining` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 全部路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 石油开采 (`tech.petroleum_extraction`)：该科技需要先掌握 「石油开采」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 1250」（development.employment.manufacturing.1250\_720d）

#### 效果摘要

解锁物资：精炼燃料；解锁建筑：炼油厂；能源部门产出 +16%；石油耗用 -10%；商品「工业化学品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 精炼燃料 (`refined_fuel`)
- **建筑 / 生产方式：** 炼油厂 (`refined_fuel_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 发动机厂 (`engines_plant`)

#### 结构化内容效果

- **精炼燃料**（`good`）：`good.refined_fuel` → `production_access` `unlock` `1.0`；`existing_binding`
- **炼油厂**（`building`）：`building.refined_fuel_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- energy：`country.output.energy_factor`：+16%
- use：`country.resource.oil.use_factor`：+10%
- 工业化学品：`country.output.good.industrial_chemicals_factor`：+8%
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整industrial\_chemicals（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 内燃机 (`tech.internal_combustion`)：该科技需要先掌握 「石油炼制」。
- 合成材料 (`tech.synthetic_materials`)：该科技需要先掌握 「石油炼制」。
- 石油化工 (`tech.petrochemical_industry`)：该科技需要先掌握 「石油炼制」。

#### 主题路线后继

- 内燃机 (`tech.internal_combustion`)：该科技是后续节点「内燃机」的直接前置。
- 合成材料 (`tech.synthetic_materials`)：该科技是后续节点「合成材料」的直接前置。
- 石油化工 (`tech.petrochemical_industry`)：该科技是后续节点「石油化工」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 内燃机 (`tech.internal_combustion`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.internal_combustion` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 能源 · 内燃 (\`route.energy.combustion\`) |
| 全部路线 | 能源 · 内燃 (\`route.energy.combustion\`)；资源 · 石油 (\`route.resource.oil\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 石油炼制 (`tech.petroleum_refining`)：该科技需要先掌握 「石油炼制」。
- 机床 (`tech.machine_tools`)：该科技需要先掌握 「机床」。
- 焦炭冶炼 (`tech.coke_smelting`)：该科技需要先掌握 「焦炭冶炼」。

#### 发现启发（仅用于揭示）

- 已发现信号「知识就业 1250」（development.employment.knowledge.1250\_720d）

#### 效果摘要

解锁物资：汽车、动力引擎；解锁建筑：汽车厂、发动机厂；贸易速度 +22%；国内贸易容量 +20%；制造部门产出 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 汽车 (`automobiles`)；动力引擎 (`engines`)
- **建筑 / 生产方式：** 汽车厂 (`automobiles_plant`)；发动机厂 (`engines_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **汽车**（`good`）：`good.automobiles` → `production_access` `unlock` `1.0`；`existing_binding`
- **动力引擎**（`good`）：`good.engines` → `production_access` `unlock` `1.0`；`existing_binding`
- **汽车厂**（`building`）：`building.automobiles_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **发动机厂**（`building`）：`building.engines_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+22%
- capacity：`country.trade.capacity_factor`：+20%
- manufacturing：`country.output.manufacturing_factor`：+12%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 机动农业 (`tech.motorized_agriculture`)：该科技需要先掌握 「内燃机」。
- 装甲战 (`tech.military.armored_warfare`)：该科技需要先掌握 「内燃机」。
- 全球物流 (`tech.global_logistics`)：该科技需要先掌握 「内燃机」。

#### 主题路线后继

- 装甲战 (`tech.military.armored_warfare`)：该科技是后续节点「装甲战」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 现代医学 (`tech.modern_medicine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.modern_medicine` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.public\_health |
| 主要路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 全部路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | health |

#### 硬前置（决定研发资格）

- 公共卫生 (`tech.public_health`)：该科技需要先掌握 「公共卫生」。
- 微生物学 (`tech.microbiology`)：该科技需要先掌握 「微生物学」。

#### 发现启发（仅用于揭示）

- 已发现信号「人口规模 62500」（development.population.62500\_720d）

#### 效果摘要

解锁物资：药品；解锁建筑：制药厂；人口自然死亡率 -4.3%；产业工人满意度 +1.2%；商品「药材」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 药品 (`pharmaceuticals`)
- **建筑 / 生产方式：** 制药厂 (`pharmaceuticals_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **药品**（`good`）：`good.pharmaceuticals` → `production_access` `unlock` `1.0`；`existing_binding`
- **制药厂**（`building`）：`building.pharmaceuticals_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+4.3%
- satisfaction\_bp：`economy.profession.industrial_worker.satisfaction_bp`：+12000%
- 药材：`country.output.good.medicinal_herbs_factor`：+8%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整medicinal\_herbs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 公共卫生体系 (`tech.public_health_systems`)：该科技需要先掌握 「现代医学」。
- 生物技术 (`tech.biotechnology`)：该科技需要先掌握 「现代医学」。

#### 主题路线后继

- 公共卫生体系 (`tech.public_health_systems`)：该科技是后续节点「公共卫生体系」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 电磁感应 (`tech.electromagnetic_induction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electromagnetic_induction` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

能源部门产出 +14%；工程领域研究效率 +12%；商品「电气设备」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- energy：`country.output.energy_factor`：+14%
- engineering\_efficiency：`country.research.engineering_efficiency`：+12%
- 电气设备：`country.output.good.electrical_equipment_factor`：+8%
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 发电机 (`tech.electric_generation`)：该科技需要先掌握 「电磁感应」。
- 无线电 (`tech.radio`)：该科技需要先掌握 「电磁感应」。
- 电动机 (`tech.electric_motors`)：该科技需要先掌握 「电磁感应」。
- 深层地球物理 (`tech.deep_geophysics`)：该科技需要先掌握 「电磁感应」。

#### 主题路线后继

- 发电机 (`tech.electric_generation`)：该科技是后续节点「发电机」的直接前置。
- 电动机 (`tech.electric_motors`)：该科技是后续节点「电动机」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 发电机 (`tech.electric_generation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electric_generation` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 电磁感应 (`tech.electromagnetic_induction`)：该科技需要先掌握 「电磁感应」。
- 热力学 (`tech.thermodynamics`)：该科技需要先掌握 「热力学」。

#### 发现启发（仅用于揭示）

- 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

解锁物资：电力；解锁建筑：燃煤发电厂、河流水力发电站；能源部门产出 +20%；制造部门产出 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 电力 (`electricity`)
- **建筑 / 生产方式：** 燃煤发电厂 (`electricity_plant`)；河流水力发电站 (`hydropower_station`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **电力**（`good`）：`good.electricity` → `production_access` `unlock` `1.0`；`existing_binding`
- **燃煤发电厂**（`building`）：`building.electricity_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **河流水力发电站**（`building`）：`building.hydropower_station` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- energy：`country.output.energy_factor`：+20%
- manufacturing：`country.output.manufacturing_factor`：+10%
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 电气化 (`tech.electrification`)：该科技需要先掌握 「发电机」。
- 电网 (`tech.electric_grid`)：该科技需要先掌握 「发电机」。
- 机械制冷 (`tech.refrigeration`)：该科技需要先掌握 「发电机」。
- 核能 (`tech.nuclear_energy`)：该科技需要先掌握 「发电机」。

#### 主题路线后继

- 电气化 (`tech.electrification`)：该科技是后续节点「电气化」的直接前置。
- 电网 (`tech.electric_grid`)：该科技是后续节点「电网」的直接前置。
- 核能 (`tech.nuclear_energy`)：该科技是后续节点「核能」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 电气化 (`tech.electrification`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electrification` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 发电机 (`tech.electric_generation`)：该科技需要先掌握 「发电机」。

#### 发现启发（仅用于揭示）

- 已发现信号「多聚落体系」（development.settlements.tier\_4\_count\_8\_720d）

#### 效果摘要

解锁物资：电气设备；解锁建筑：电气设备厂、电弧炉炼钢厂；制造部门产出 +18%；全社会经济产出 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 电气设备 (`electrical_equipment`)；钢材 (`steel`)
- **建筑 / 生产方式：** 电气设备厂 (`electrical_equipment_plant`)；电弧炉炼钢厂 (`steel_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **电气设备**（`good`）：`good.electrical_equipment` → `production_access` `unlock` `1.0`；`existing_binding`
- **钢材**（`good`）：`good.steel` → `production_access` `unlock` `1.0`；`existing_binding`
- **电气设备厂**（`building`）：`building.electrical_equipment_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **电弧炉炼钢厂**（`building`）：`building.steel_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+18%
- economy\_output：`country.economy_output_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电气化」。
- 无线电 (`tech.radio`)：该科技需要先掌握 「电气化」。
- 电网 (`tech.electric_grid`)：该科技需要先掌握 「电气化」。
- 电动机 (`tech.electric_motors`)：该科技需要先掌握 「电气化」。
- 机械制冷 (`tech.refrigeration`)：该科技需要先掌握 「电气化」。
- 公共卫生体系 (`tech.public_health_systems`)：该科技需要先掌握 「电气化」。
- 全球物流 (`tech.global_logistics`)：该科技需要先掌握 「电气化」。
- 分子生物学 (`tech.molecular_biology`)：该科技需要先掌握 「电气化」。

#### 主题路线后继

- 电网 (`tech.electric_grid`)：该科技是后续节点「电网」的直接前置。
- 电动机 (`tech.electric_motors`)：该科技是后续节点「电动机」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 电化学 (`tech.electrochemistry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electrochemistry` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`)；制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

解锁建筑：电化工厂；「化工」系列建筑产出 +15.2%；商品「电气设备」产量 +6%；商品「铜」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 工业化学品 (`industrial_chemicals`)
- **建筑 / 生产方式：** 电化工厂 (`electrochemical_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 汽车厂 (`automobiles_plant`)；电子元件厂 (`electronic_components_plant`)

#### 结构化内容效果

- **工业化学品**（`good`）：`good.industrial_chemicals` → `production_access` `unlock` `1.0`；`existing_binding`
- **电化工厂**（`building`）：`building.electrochemical_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- chemical\_industry：`country.output.family.chemical_industry_factor`：+15.2%
- 电气设备：`country.output.good.electrical_equipment_factor`：+6%
- 铜：`country.output.good.copper_factor`：+6%
  - 效果机制：该科技调整chemical\_industry\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整copper（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 连续硝化 (`tech.military.continuous_nitration`)：该科技需要先掌握 「电化学」。
- 合成材料 (`tech.synthetic_materials`)：该科技需要先掌握 「电化学」。
- 先进冶金 (`tech.advanced_metallurgy`)：该科技需要先掌握 「电化学」。
- 核裂变 (`tech.nuclear_fission`)：该科技需要先掌握 「电化学」。
- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「电化学」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「电化学」。
- 机器人制造 (`tech.robotic_manufacturing`)：该科技需要先掌握 「电化学」。

#### 主题路线后继

- 连续硝化 (`tech.military.continuous_nitration`)：该科技是后续节点「连续硝化」的直接前置。

#### 跨领域应用

- 合成肥料 (`tech.synthetic_fertilizer`)：该知识参与形成 「合成肥料」。
- 石油化工 (`tech.petrochemical_industry`)：该知识参与形成 「石油化工」。

#### 作为候选参与的里程碑

无

### 无线电 (`tech.radio`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.radio` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 通信 (\`route.institution.communication\`) |
| 全部路线 | 制度 · 通信 (\`route.institution.communication\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 电磁感应 (`tech.electromagnetic_induction`)：该科技需要先掌握 「电磁感应」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

贸易速度 +12%；科学领域研究效率 +12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+12%
- science\_efficiency：`country.research.science_efficiency`：+12%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 电信 (`tech.telecommunications`)：该科技需要先掌握 「无线电」。
- 无线电指挥 (`tech.military.radio_command`)：该科技需要先掌握 「无线电」。
- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「无线电」。

#### 主题路线后继

- 电信 (`tech.telecommunications`)：该科技是后续节点「电信」的直接前置。
- 无线电指挥 (`tech.military.radio_command`)：该科技是后续节点「无线电指挥」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 电网 (`tech.electric_grid`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electric_grid` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 发电机 (`tech.electric_generation`)：该科技需要先掌握 「发电机」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。

#### 发现启发（仅用于揭示）

- 已发现信号「能源产出规模 10000」（development.output.energy.10000\_720d）

#### 效果摘要

能源部门产出 +22%；制造部门产出 +14%；全社会生产投入 -5%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- energy：`country.output.energy_factor`：+22%
- manufacturing：`country.output.manufacturing_factor`：+14%
- input：`country.production.input_factor`：+5%
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 智能电网 (`tech.smart_grid`)：该科技需要先掌握 「电网」。

#### 主题路线后继

- 智能电网 (`tech.smart_grid`)：该科技是后续节点「智能电网」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 电信 (`tech.telecommunications`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.telecommunications` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 通信 (\`route.institution.communication\`) |
| 全部路线 | 制度 · 通信 (\`route.institution.communication\`)；制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 无线电 (`tech.radio`)：该科技需要先掌握 「无线电」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「贸易商品 4 类」（development.trade.goods\_4）
  - 已发现信号「多聚落体系」（development.settlements.tier\_4\_count\_8\_720d）

#### 效果摘要

贸易速度 +15%；国内贸易容量 +14%；科学领域研究效率 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- speed：`country.trade.speed_factor`：+15%
- capacity：`country.trade.capacity_factor`：+14%
- science\_efficiency：`country.research.science_efficiency`：+12%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 信息论 (`tech.information_theory`)：该科技需要先掌握 「电信」。
- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「电信」。
- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「电信」。

#### 主题路线后继

- 信息论 (`tech.information_theory`)：该科技是后续节点「信息论」的直接前置。
- 网络计算 (`tech.networked_computing`)：该科技是后续节点「网络计算」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 电动机 (`tech.electric_motors`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electric_motors` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 电磁感应 (`tech.electromagnetic_induction`)：该科技需要先掌握 「电磁感应」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造就业 1250」（development.employment.manufacturing.1250\_720d）

#### 效果摘要

制造部门产出 +14%；商品「煤炭」生产投入 -10%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+14%
- coal：`country.input.good.coal_factor`：+10%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整coal\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 大规模生产 (`tech.mass_production`)：该科技需要先掌握 「电动机」。
- 伺服机构 (`tech.servomechanism`)：该科技需要先掌握 「电动机」。
- 机械化采矿 (`tech.mechanized_mining`)：该科技需要先掌握 「电动机」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 大规模生产 (`tech.mass_production`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mass_production` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 流水线组织 (`tech.assembly_line`)：该科技需要先掌握 「流水线组织」。
- 电动机 (`tech.electric_motors`)：该科技需要先掌握 「电动机」。

#### 发现启发（仅用于揭示）

- 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

制造部门产出 +22%；全社会生产投入 -8%；全国建设成本 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+22%
- input：`country.production.input_factor`：+8%
- cost：`country.construction.cost_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

- 机枪 (`tech.military.machine_guns`)：该科技需要先掌握 「大规模生产」。
- 冶炼整合 (`tech.smelting_line_integration`)：该科技需要先掌握 「大规模生产」。
- 消费信贷 (`tech.consumer_credit`)：该科技需要先掌握 「大规模生产」。

#### 主题路线后继

- 冶炼整合 (`tech.smelting_line_integration`)：该科技是后续节点「冶炼整合」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 机动农业 (`tech.motorized_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.motorized_agriculture` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.wheat\_rainfed |
| 主要路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 全部路线 | 作物 · 机械化 (\`route.crop.mechanized\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 机械收割 (`tech.mechanical_reaping`)：该科技需要先掌握 「机械收割」。
- 内燃机 (`tech.internal_combustion`)：该科技需要先掌握 「内燃机」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

农业部门产出 +4.4%；商品「橡胶」产量 +6%；商品「香料」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+4.4%
- 橡胶：`country.output.good.natural_rubber_factor`：+6%
- 香料：`country.output.good.spices_factor`：+6%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整natural\_rubber（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整spices（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 工业农学 (`tech.industrial_agronomy`)：该科技需要先掌握 「机动农业」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 现代畜牧 (`tech.modern_husbandry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.modern_husbandry` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 全部路线 | 生态 · 牧场 (\`route.ecology.pasture\`) |
| 开局能力标签 | 无 |
| 效果配置 | livestock |

#### 硬前置（决定研发资格）

- 畜种改良 (`tech.livestock_breeding`)：该科技需要先掌握 「畜种改良」。
- 农业改良 (`tech.agricultural_improvement`)：该科技需要先掌握 「农业改良」。

#### 发现启发（仅用于揭示）

- 已发现信号「农业就业体系」（development.agricultural\_employment\_100\_360d）

#### 效果摘要

解锁建筑：机械化牧场；牧场畜牧·寒害损失 -14%；牧场畜牧·热害损失 -14%；牧场承载力耗用 -10%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 食用油 (`edible_oil`)；畜牧产品 (`livestock_products`)
- **建筑 / 生产方式：** 机械化牧场 (`ranching_station`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **食用油**（`good`）：`good.edible_oil` → `production_access` `unlock` `1.0`；`existing_binding`
- **畜牧产品**（`good`）：`good.livestock_products` → `production_access` `unlock` `1.0`；`existing_binding`
- **机械化牧场**（`building`）：`building.ranching_station` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cold\_stress\_loss：`country.climate.profile.pasture_livestock.cold_stress_loss_factor`：+14%
- heat\_stress\_loss：`country.climate.profile.pasture_livestock.heat_stress_loss_factor`：+14%
- use：`country.resource.pasture.use_factor`：+10%
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 公司管理 (`tech.corporate_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.corporate_management` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 管理层级 (`tech.managerial_hierarchy`)：该科技需要先掌握 「管理层级」。
- 工业统计 (`tech.industrial_statistics`)：该科技需要先掌握 「工业统计」。

#### 发现启发（仅用于揭示）

- 已发现信号「贸易商品 4 类」（development.trade.goods\_4）

#### 效果摘要

解锁建筑：酿造厂、高级成衣厂；制造部门产出 +14%；国内贸易容量 +16%；全社会生产投入 -5%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 酒饮 (`beverages`)；华服 (`fine_clothing`)
- **建筑 / 生产方式：** 酿造厂 (`beverages_plant`)；高级成衣厂 (`fine_clothing_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **酒饮**（`good`）：`good.beverages` → `production_access` `unlock` `1.0`；`existing_binding`
- **华服**（`good`）：`good.fine_clothing` → `production_access` `unlock` `1.0`；`existing_binding`
- **酿造厂**（`building`）：`building.beverages_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **高级成衣厂**（`building`）：`building.fine_clothing_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+14%
- capacity：`country.trade.capacity_factor`：+16%
- input：`country.production.input_factor`：+5%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

- 中央银行体系 (`tech.central_banking`)：该科技需要先掌握 「公司管理」。
- 公司农业 (`tech.corporate_agribusiness`)：该科技需要先掌握 「公司管理」。
- 国营企业 (`tech.state_enterprises`)：该科技需要先掌握 「公司管理」。

#### 主题路线后继

- 国营企业 (`tech.state_enterprises`)：该科技是后续节点「国营企业」的直接前置。

#### 跨领域应用

- 运筹学 (`tech.operations_research`)：该知识参与形成 「运筹学」。

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 工业研究 (`tech.industrial_research`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_research` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 全部路线 | 制度 · 实验 (\`route.institution.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 实验科学 (`tech.experimental_science`)：该科技需要先掌握 「实验科学」。
- 公共教育 (`tech.public_education`)：该科技需要先掌握 「公共教育」。

#### 发现启发（仅用于揭示）

- 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

科学领域研究效率 +10%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+10%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 工业质量控制 (`tech.industrial_quality_control`)：该科技需要先掌握 「工业研究」。
- 核裂变 (`tech.nuclear_fission`)：该科技需要先掌握 「工业研究」。
- 国家实验室 (`tech.national_laboratories`)：该科技需要先掌握 「工业研究」。
- 分子生物学 (`tech.molecular_biology`)：该科技需要先掌握 「工业研究」。

#### 主题路线后继

- 国家实验室 (`tech.national_laboratories`)：该科技是后续节点「国家实验室」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 石油钻探 (`tech.petroleum_drilling`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.petroleum_drilling` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 全部路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 石油开采 (`tech.petroleum_extraction`)：该科技需要先掌握 「石油开采」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「石油」（resource.oil）
  - 已发现信号「采掘就业 50」（development.employment.extractive.50\_180d）

#### 效果摘要

解锁建筑：燃油发电厂；石油耗用 -10%；「石油开采」系列建筑产出 +22.5%；商品「油气」产量 +18%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 电力 (`electricity`)
- **建筑 / 生产方式：** 燃油发电厂 (`oil_power_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **电力**（`good`）：`good.electricity` → `production_access` `unlock` `1.0`；`existing_binding`
- **燃油发电厂**（`building`）：`building.oil_power_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.oil.use_factor`：+10%
- oil\_extraction：`country.output.family.oil_extraction_factor`：+22.5%
- 油气：`country.output.good.crude_oil_factor`：+18%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整oil\_extraction\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整crude\_oil（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业质量控制 (`tech.industrial_quality_control`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_quality_control` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.measurement\_instruments |
| 主要路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 全部路线 | 制度 · 工厂 (\`route.institution.factory\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 工业统计 (`tech.industrial_statistics`)：该科技需要先掌握 「工业统计」。
- 工业研究 (`tech.industrial_research`)：该科技需要先掌握 「工业研究」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：珠宝厂；全社会生产投入 -6%；制造部门产出 +12%；商品「家具」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 珠宝 (`jewelry`)
- **建筑 / 生产方式：** 珠宝厂 (`jewelry_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **珠宝**（`good`）：`good.jewelry` → `production_access` `unlock` `1.0`；`existing_binding`
- **珠宝厂**（`building`）：`building.jewelry_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+6%
- manufacturing：`country.output.manufacturing_factor`：+12%
- 家具：`country.output.good.furniture_factor`：+8%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整furniture（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 伺服机构 (`tech.servomechanism`)：该科技需要先掌握 「工业质量控制」。
- 运筹学 (`tech.operations_research`)：该科技需要先掌握 「工业质量控制」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械制冷 (`tech.refrigeration`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.refrigeration` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 热力学 (`tech.thermodynamics`)：该科技需要先掌握 「热力学」。
- 发电机 (`tech.electric_generation`)：该科技需要先掌握 「发电机」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「热浪经验」（weather.heatwave）
  - 已发现信号「累计贸易量 1000」（development.trade.quantity\_1000）

#### 效果摘要

人口自然死亡率 -5%；牧场畜牧·热害损失 -12%；国内贸易容量 +12%；商品「加工食品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 养鱼场 (`fish_farm`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- death：`country.population.death_factor`：+5%
- heat\_stress\_loss：`country.climate.profile.pasture_livestock.heat_stress_loss_factor`：+12%
- capacity：`country.trade.capacity_factor`：+12%
- 加工食品：`country.output.good.processed_food_factor`：+8%
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整processed\_food（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 冷链 (`tech.cold_chain`)：该科技需要先掌握 「机械制冷」。
- 冷链物流产业 (`tech.cold_chain_industry`)：该科技需要先掌握 「机械制冷」。
- 水产养殖 (`tech.aquaculture`)：该科技需要先掌握 「机械制冷」。

#### 主题路线后继

- 冷链 (`tech.cold_chain`)：该科技是后续节点「冷链」的直接前置。
- 冷链物流产业 (`tech.cold_chain_industry`)：该科技是后续节点「冷链」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 电气社会 (`tech.electrical_society`)

### 冷链 (`tech.cold_chain`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cold_chain` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | health |

#### 硬前置（决定研发资格）

- 机械制冷 (`tech.refrigeration`)：该科技需要先掌握 「机械制冷」。
- 铁路物流 (`tech.rail_logistics`)：该科技需要先掌握 「铁路物流」。

#### 发现启发（仅用于揭示）

- 已发现信号「累计贸易量 1000」（development.trade.quantity\_1000）

#### 效果摘要

国内贸易容量 +16%；农业部门产出 +10%；人口自然死亡率 -4%；商品「加工食品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+16%
- agriculture：`country.output.agriculture_factor`：+10%
- death：`country.population.death_factor`：+4%
- 加工食品：`country.output.good.processed_food_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整processed\_food（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 中央银行体系 (`tech.central_banking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.central_banking` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；贸易 · 交流 (\`route.trade.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 有限责任公司 (`tech.limited_liability`)：该科技需要先掌握 「有限责任公司」。
- 公司管理 (`tech.corporate_management`)：该科技需要先掌握 「公司管理」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

国内贸易容量 +18%；全国建设成本 -8%；商贸理念强度 +12%

#### 机会成本

占用社会研究预算，推迟电气工业路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+18%
- cost：`country.construction.cost_factor`：+8%
- commerce：`country.ideology.school_strength_factor.commerce`：+12%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整commerce。
  - 运行时消费者：`ideology_runtime_commands.cpp:110-113`

#### 被以下科技作为硬前置

- 消费信贷 (`tech.consumer_credit`)：该科技需要先掌握 「中央银行体系」。

#### 主题路线后继

- 消费信贷 (`tech.consumer_credit`)：该科技是后续节点「消费信贷」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 遗传学 (`tech.genetics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.genetics` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 通用农艺 (\`route.crop.general\`) |
| 全部路线 | 作物 · 通用农艺 (\`route.crop.general\`)；工艺 · 实验 (\`route.craft.experimental\`) |
| 开局能力标签 | 无 |
| 效果配置 | science |

#### 硬前置（决定研发资格）

- 微生物学 (`tech.microbiology`)：该科技需要先掌握 「微生物学」。
- 系统育种 (`tech.crop_breeding`)：该科技需要先掌握 「系统育种」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

农业部门产出 +15%；农业领域研究效率 +15%

#### 机会成本

占用科学研究预算，推迟电气工业路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+15%
- agriculture\_efficiency：`country.research.agriculture_efficiency`：+15%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 分子生物学 (`tech.molecular_biology`)：该科技需要先掌握 「遗传学」。

#### 主题路线后继

- 分子生物学 (`tech.molecular_biology`)：该科技是后续节点「分子生物学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 电气社会 (`tech.electrical_society`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electrical_society` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 2210000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | branch |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +2.4%；能源部门产出 +13.6%；热害损失 -6.5%

#### 机会成本

转入该路线需补齐历史锚点；时代 8 后的生产方式依赖专用资本、岗位或地理条件

#### 里程碑候选

需要完成下列 15 项候选中的任意 6 项：
- 机动农业 (`tech.motorized_agriculture`)
- 电气化 (`tech.electrification`)
- 工业研究 (`tech.industrial_research`)
- 公共教育 (`tech.public_education`)
- 现代畜牧 (`tech.modern_husbandry`)
- 电网 (`tech.electric_grid`)
- 现代医学 (`tech.modern_medicine`)
- 公司管理 (`tech.corporate_management`)
- 大规模生产 (`tech.mass_production`)
- 发电机 (`tech.electric_generation`)
- 电动机 (`tech.electric_motors`)
- 电信 (`tech.telecommunications`)
- 电磁感应 (`tech.electromagnetic_induction`)
- 石油开采 (`tech.petroleum_extraction`)
- 机械制冷 (`tech.refrigeration`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+2.4%
- energy：`country.output.energy_factor`：+13.6%
- heat\_stress：`country.climate.heat_stress_factor`：+6.5%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整heat\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机枪 (`tech.military.machine_guns`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.machine_guns` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 军事 · 枪械 (\`route.military.firearms\`) |
| 全部路线 | 军事 · 枪械 (\`route.military.firearms\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 大规模生产 (`tech.mass_production`)：该科技需要先掌握 「大规模生产」。
- 无烟火药 (`tech.military.smokeless_powder`)：该科技需要先掌握 「无烟火药」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁建筑：碉堡防线；全国部队攻击 +10%；寸土不让参数 +12%；商品「现代步枪」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 碉堡防线 (`bunker_line`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **碉堡防线**（`building`）：`building.bunker_line` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+10%
- hold\_the\_line：`country.military.rule.hold_the_line`：+12%
- 现代步枪：`country.output.good.rifles_factor`：+8%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`
  - 效果机制：该科技调整hold\_the\_line。
  - 运行时消费者：`military_core_war.cpp:341`
  - 效果机制：该科技调整rifles（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机械化 (`tech.military.mechanization`)：该科技需要先掌握 「机枪」。
- 网络中心战 (`tech.military.network_centric`)：该科技需要先掌握 「机枪」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 装甲战 (`tech.military.armored_warfare`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.armored_warfare` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 全部路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 内燃机 (`tech.internal_combustion`)：该科技需要先掌握 「内燃机」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

解锁物资：装甲战车；解锁建筑：装甲战车厂；全国部队攻击 +8%；闪击参数 +12%；商品「钢材」产量 +6%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 装甲战车 (`modern_tanks`)
- **建筑 / 生产方式：** 装甲战车厂 (`mbt_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **装甲战车**（`good`）：`good.modern_tanks` → `production_access` `unlock` `1.0`；`existing_binding`
- **装甲战车厂**（`building`）：`building.mbt_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+8%
- blitz：`country.military.rule.blitz`：+12%
- 钢材：`country.output.good.steel_factor`：+6%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`
  - 效果机制：该科技调整blitz。
  - 运行时消费者：`military_core_war.cpp:335`
  - 效果机制：该科技调整steel（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 无线电指挥 (`tech.military.radio_command`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.radio_command` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 电信 (\`route.institution.telecom\`) |
| 全部路线 | 制度 · 电信 (\`route.institution.telecom\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 无线电 (`tech.radio`)：该科技需要先掌握 「无线电」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全国部队攻击 +10%；车队护卫 +25%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+10%
- convoy\_escort：`country.military.convoy_escort_factor`：+25%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`
  - 效果机制：该科技调整convoy\_escort\_factor。
  - 运行时消费者：`military_core_logistics.cpp:958-966`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 连续硝化 (`tech.military.continuous_nitration`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.continuous_nitration` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 674000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 资源 · 氮肥 (\`route.resource.nitrogen\`) |
| 全部路线 | 资源 · 氮肥 (\`route.resource.nitrogen\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 无烟火药 (`tech.military.smokeless_powder`)：该科技需要先掌握 「无烟火药」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

商品「军用发射药」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 军用发射药：`country.output.good.black_powder_factor`：+8%
  - 效果机制：该科技调整black\_powder（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机械化 (`tech.military.mechanization`)：该科技需要先掌握 「连续硝化」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 伺服机构 (`tech.servomechanism`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.servomechanism` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | power\_scale |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 电动机 (`tech.electric_motors`)：该科技需要先掌握 「电动机」。
- 工业质量控制 (`tech.industrial_quality_control`)：该科技需要先掌握 「工业质量控制」。

#### 发现启发（仅用于揭示）

- 已发现信号「电机绕组突破」（breakthrough.motor\_winding）

#### 效果摘要

「金属工具制造」系列建筑产出 +11.8%；工程领域研究效率 +6%

#### 机会成本

占用电气时代的通用研究预算，延后同代的电气化与化工锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- metal\_toolmaking：`country.output.family.metal_toolmaking_factor`：+11.8%
- engineering\_efficiency：`country.research.engineering_efficiency`：+6%
  - 效果机制：该科技调整metal\_toolmaking\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「伺服机构」。
- 机器人控制 (`tech.robotic_control`)：该科技需要先掌握 「伺服机构」。

#### 主题路线后继

- 电子控制 (`tech.electronic_control`)：该科技是后续节点「电子控制」的直接前置。
- 机器人控制 (`tech.robotic_control`)：该科技是后续节点「机器人控制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 林产工业 (`tech.forest_products_industry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.forest_products_industry` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.forest\_biomass |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | materials |

#### 硬前置（决定研发资格）

- 蒸汽锯木 (`tech.steam_sawmilling`)：该科技需要先掌握 「蒸汽锯木」。
- 木材化学 (`tech.timber_chemical_industry`)：该科技需要先掌握 「木材化学」。

#### 发现启发（仅用于揭示）

- 已发现信号「林业经营突破」（breakthrough.forest\_management）

#### 效果摘要

温带森林·采掘产出 +18%；「造纸」系列建筑产出 +14%；木材耗用 -8%

#### 机会成本

占用电气时代的通用研究预算，延后同代的化工与电力锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.terrain.forest.extractive_factor`：+18%
- paper\_making：`country.output.family.paper_making_factor`：+14%
- use：`country.resource.timber.use_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整paper\_making\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 冷链物流产业 (`tech.cold_chain_industry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cold_chain_industry` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | production\_system |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | food |

#### 硬前置（决定研发资格）

- 机械制冷 (`tech.refrigeration`)：该科技需要先掌握 「机械制冷」。
- 食品工业保存 (`tech.industrial_food_preservation`)：该科技需要先掌握 「食品工业保存」。

#### 发现启发（仅用于揭示）

- 已发现信号「累计贸易量 1000」（development.trade.quantity\_1000）

#### 效果摘要

商品「鱼类」产量 +12%

#### 机会成本

占用电气时代的通用研究预算，延后同代的电网与化工锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- fish：`country.output.good.fish_factor`：+12%
  - 效果机制：该科技调整fish\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 预制装配 (`tech.prefabricated_construction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.prefabricated_construction` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.construction\_materials |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | construction |

#### 硬前置（决定研发资格）

- 钢筋混凝土 (`tech.reinforced_concrete`)：该科技需要先掌握 「钢筋混凝土」。
- 流水线组织 (`tech.assembly_line`)：该科技需要先掌握 「流水线组织」。

#### 发现启发（仅用于揭示）

- 已发现信号「工业组织突破」（breakthrough.industrial\_organization）

#### 效果摘要

「施工」系列建筑产出 +18.4%；全国建设耗时 -3%

#### 机会成本

占用电气时代的通用研究预算，延后同代的电网与化工锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- construction\_methods：`country.output.family.construction_methods_factor`：+18.4%
- time：`country.construction.time_factor`：+3%
  - 效果机制：该科技调整construction\_methods\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 水产养殖 (`tech.aquaculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.aquaculture` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 生态 · 沿海 (\`route.ecology.coast\`) |
| 全部路线 | 生态 · 沿海 (\`route.ecology.coast\`) |
| 开局能力标签 | 无 |
| 效果配置 | fishing |

#### 硬前置（决定研发资格）

- 机械制冷 (`tech.refrigeration`)：该科技需要先掌握 「机械制冷」。
- 远洋船舶设计 (`tech.oceanic_ship_design`)：该科技需要先掌握 「远洋船舶设计」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「海洋鱼类」（resource.marine\_fish）
  - 已发现信号「农业产出规模 1000」（development.output.agriculture.1000\_360d）

#### 效果摘要

解锁建筑：养鱼场；淡水鱼群耗用 -12%；海洋鱼类耗用 -12%；农业部门产出 +10%

#### 机会成本

占用电气时代的通用研究预算，延后同代的电网与化工锚点

#### 内容解锁

- **物资：** 鱼类 (`fish`)
- **建筑 / 生产方式：** 养鱼场 (`fish_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **鱼类**（`good`）：`good.fish` → `production_access` `unlock` `1.0`；`existing_binding`
- **养鱼场**（`building`）：`building.fish_farm` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- use：`country.resource.freshwater_fish.use_factor`：+12%
- use：`country.resource.marine_fish.use_factor`：+12%
- agriculture：`country.output.agriculture_factor`：+10%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`economy_runtime_production_queries.cpp:189-192`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 冶炼整合 (`tech.smelting_line_integration`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.smelting_line_integration` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 1230000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.labor\_management |
| 主要路线 | 工业 · 生产线 (\`route.industry.production\_line\`) |
| 全部路线 | 工业 · 生产线 (\`route.industry.production\_line\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 大规模生产 (`tech.mass_production`)：该科技需要先掌握 「大规模生产」。
- 公司矿山 (`tech.corporate_mining`)：该科技需要先掌握 「公司矿山」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

建筑「块炼炉」产出 +10%；建筑「高炉厂」产出 +10%；建筑「电弧炉炼钢厂」产出 +10%；铁矿耗用 -4.5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- bloomery：`country.output.building.bloomery_factor`：+10%
- blast\_furnace\_works：`country.output.building.blast_furnace_works_factor`：+10%
- steel\_plant：`country.output.building.steel_plant_factor`：+10%
- use：`country.resource.iron_ore.use_factor`：+4.5%
  - 效果机制：该科技调整bloomery\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整blast\_furnace\_works\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整steel\_plant\_factor。
  - 运行时消费者：`economy_runtime_building_commit.cpp:862-864`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 汽车厂 (`app.automobiles_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.automobiles_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 电化学 (`tech.electrochemistry`)：该知识是此产业交汇自动生效的必要条件。
- 内燃机 (`tech.internal_combustion`)：该知识是此产业交汇自动生效的必要条件。
- 乳胶烟熏凝固 (`tech.latex_smoke_coagulation`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 汽车厂 (`automobiles_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 酿造厂 (`app.beverages_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.beverages_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 公司管理 (`tech.corporate_management`)：该知识是此产业交汇自动生效的必要条件。
- 家庭土地占有 (`tech.household_landholding`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 酿造厂 (`beverages_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 发动机厂 (`app.engines_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.engines_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 互换零件 (`tech.interchangeable_parts`)：该知识是此产业交汇自动生效的必要条件。
- 内燃机 (`tech.internal_combustion`)：该知识是此产业交汇自动生效的必要条件。
- 石油炼制 (`tech.petroleum_refining`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 发动机厂 (`engines_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高级成衣厂 (`app.fine_clothing_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.fine_clothing_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 社会 (`society`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 公司管理 (`tech.corporate_management`)：该知识是此产业交汇自动生效的必要条件。
- 行会学徒制 (`tech.guild_apprenticeship`)：该知识是此产业交汇自动生效的必要条件。
- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 高级成衣厂 (`fine_clothing_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 养鱼场 (`app.fish_farm`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.fish_farm` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 水产养殖 (`tech.aquaculture`)：该知识是此产业交汇自动生效的必要条件。
- 机械制冷 (`tech.refrigeration`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 养鱼场 (`fish_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 河流水力发电站 (`app.hydropower_station`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.hydropower_station` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 发电机 (`tech.electric_generation`)：该知识是此产业交汇自动生效的必要条件。
- 水利工程 (`tech.hydraulic_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 河流水力发电站 (`hydropower_station`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 珠宝厂 (`app.jewelry_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.jewelry_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 河滩淘金 (`tech.gold_panning`)：该知识是此产业交汇自动生效的必要条件。
- 工业质量控制 (`tech.industrial_quality_control`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 珠宝厂 (`jewelry_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 制药厂 (`app.pharmaceuticals_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.pharmaceuticals_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。
- 现代医学 (`tech.modern_medicine`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 制药厂 (`pharmaceuticals_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械化牧场 (`app.ranching_station`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.ranching_station` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 现代畜牧 (`tech.modern_husbandry`)：该知识是此产业交汇自动生效的必要条件。
- 手工锯木 (`tech.timber_sawing`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 机械化牧场 (`ranching_station`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 电弧炉炼钢厂 (`app.steel_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.steel_plant` |
| 时代 | 电气时代 (`electrical`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 电气化 (`tech.electrification`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 电弧炉炼钢厂 (`steel_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-9"></a>
## 原子时代

共 29 项研究科技、11 项自动应用，科技研究成本范围 1480000-4830000；时代里程碑：原子现代化 (`tech.atomic_modernity`)。

### 合成材料 (`tech.synthetic_materials`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.synthetic_materials` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 石油炼制 (`tech.petroleum_refining`)：该科技需要先掌握 「石油炼制」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「石油炼制」（tech.petroleum\_refining）
  - 已发现信号「制造产出规模 100000」（development.output.manufacturing.100000\_1095d）

#### 效果摘要

解锁建筑：合成橡胶厂

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 橡胶 (`natural_rubber`)
- **建筑 / 生产方式：** 合成橡胶厂 (`synthetic_rubber_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **橡胶**（`good`）：`good.natural_rubber` → `production_access` `unlock` `1.0`；`existing_binding`
- **合成橡胶厂**（`building`）：`building.synthetic_rubber_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该科技需要先掌握 「合成材料」。
- 现代发射药 (`tech.military.modern_propellants`)：该科技需要先掌握 「合成材料」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 工业农学 (`tech.industrial_agronomy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_agronomy` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 全部路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 机动农业 (`tech.motorized_agriculture`)：该科技需要先掌握 「机动农业」。
- 合成肥料 (`tech.synthetic_fertilizer`)：该科技需要先掌握 「合成肥料」。
- 系统育种 (`tech.crop_breeding`)：该科技需要先掌握 「系统育种」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机动农业」（tech.motorized\_agriculture）
  - 满足其一：
    - 已发现信号「肥沃土壤」（resource.fertile\_soil）
    - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
    - 已发现信号「农业就业 250」（development.employment.agriculture.250\_360d）

#### 效果摘要

商品「熟制主食」产量 +6.2%；旱作作物·旱灾损失 -8%；旱作作物·热害损失 -8%；商品「谷物」产量 +6%；商品「蔬菜」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- prepared\_staples：`country.output.good.prepared_staples_factor`：+6.2%
- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+8%
- heat\_stress\_loss：`country.climate.profile.dryland_crop.heat_stress_loss_factor`：+8%
- 谷物：`country.output.good.grain_factor`：+6%
- 蔬菜：`country.output.good.vegetables_factor`：+6%
  - 效果机制：该科技调整prepared\_staples\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整vegetables（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 精准农业 (`tech.precision_agriculture`)：该科技需要先掌握 「工业农学」。

#### 主题路线后继

- 精准农业 (`tech.precision_agriculture`)：该科技是后续节点「精准农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 先进冶金 (`tech.advanced_metallurgy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.advanced_metallurgy` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 合金 (\`route.resource.alloys\`) |
| 全部路线 | 资源 · 合金 (\`route.resource.alloys\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 焦炭冶炼 (`tech.coke_smelting`)：该科技需要先掌握 「焦炭冶炼」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「电化学」（tech.electrochemistry）
  - 满足其一：
    - 已发现信号「铁矿」（resource.iron\_ore）
    - 已发现信号「铜矿」（resource.copper\_ore）
    - 已发现信号「铝土矿」（resource.bauxite）
    - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）
    - 已发现信号「锌矿」（resource.zinc\_ore）
    - 已发现信号「铅矿」（resource.lead\_ore）

#### 效果摘要

解锁建筑：炼铜厂；山地·采掘产出 +6.5%；火山·采掘产出 +13.3%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铜 (`copper`)
- **建筑 / 生产方式：** 炼铜厂 (`copper_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 自主控制系统厂 (`autonomous_systems_plant`)

#### 结构化内容效果

- **铜**（`good`）：`good.copper` → `production_access` `unlock` `1.0`；`existing_binding`
- **炼铜厂**（`building`）：`building.copper_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.landform.mountain.extractive_factor`：+6.5%
- extractive：`country.output.landform.volcano.extractive_factor`：+13.3%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 特种合金 (`tech.specialty_alloys`)：该科技需要先掌握 「先进冶金」。
- 主战坦克 (`tech.military.main_battle_tanks`)：该科技需要先掌握 「先进冶金」。

#### 主题路线后继

- 主战坦克 (`tech.military.main_battle_tanks`)：该科技是后续节点「主战坦克」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 核裂变 (`tech.nuclear_fission`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.nuclear_fission` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 核能 (\`route.energy.nuclear\`) |
| 全部路线 | 能源 · 核能 (\`route.energy.nuclear\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 工业研究 (`tech.industrial_research`)：该科技需要先掌握 「工业研究」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「工业研究」（tech.industrial\_research）
  - 已发现信号「知识产出规模 100000」（development.output.knowledge.100000\_1095d）

#### 效果摘要

科学领域研究效率 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+10%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 核能 (`tech.nuclear_energy`)：该科技需要先掌握 「核裂变」。

#### 主题路线后继

- 核能 (`tech.nuclear_energy`)：该科技是后续节点「核能」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 深层地球物理 (`tech.deep_geophysics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.deep_geophysics` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 地质勘探 (`tech.geological_prospecting`)：该科技需要先掌握 「地质勘探」。
- 电磁感应 (`tech.electromagnetic_induction`)：该科技需要先掌握 「电磁感应」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「电磁感应」（tech.electromagnetic\_induction）
  - 满足其一：
    - 已发现信号「铝土矿」（resource.bauxite）
    - 已发现信号「稀土」（resource.rare\_earth）
    - 已发现信号「石油」（resource.oil）
    - 已发现信号「山地」（landform.mountain）

#### 效果摘要

解锁物资：铝土矿、战略矿石；解锁建筑：铝土矿、战略矿山；可利用资源：铝土矿、稀土；采掘部门产出 +6.4%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铝土矿 (`bauxite`)；战略矿石 (`rare_earth_ore`)
- **建筑 / 生产方式：** 铝土矿 (`bauxite_collector`)；战略矿山 (`rare_earth_collector`)
- **自然资源：** 稀土 (`rare_earth`)；铝土矿 (`bauxite`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 电解铝厂 (`aluminum_plant`)；战略金属冶炼厂 (`rare_earth_metals_plant`)

#### 结构化内容效果

- **铝土矿**（`good`）：`good.bauxite` → `production_access` `unlock` `1.0`；`existing_binding`
- **战略矿石**（`good`）：`good.rare_earth_ore` → `production_access` `unlock` `1.0`；`existing_binding`
- **铝土矿**（`building`）：`building.bauxite_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **战略矿山**（`building`）：`building.rare_earth_collector` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **铝土矿**（`resource`）：`resource.bauxite` → `resource_discovery` `unlock` `1.0`；`existing_binding`
- **稀土**（`resource`）：`resource.rare_earth` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+6.4%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 矿物光谱遥感 (`tech.mineral_spectral_survey`)：该科技需要先掌握 「深层地球物理」。
- 稀土分离 (`tech.rare_earth_processing`)：该科技需要先掌握 「深层地球物理」。

#### 主题路线后继

- 矿物光谱遥感 (`tech.mineral_spectral_survey`)：该科技是后续节点「矿物光谱遥感」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 运筹学 (`tech.operations_research`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.operations_research` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 全部路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 工业质量控制 (`tech.industrial_quality_control`)：该科技需要先掌握 「工业质量控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「工业质量控制」（tech.industrial\_quality\_control）
  - 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

全社会生产投入 -6%；国内贸易容量 +14%；社会领域研究效率 +12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+6%
- capacity：`country.trade.capacity_factor`：+14%
- society\_efficiency：`country.research.society_efficiency`：+12%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 系统工程 (`tech.systems_engineering`)：该科技需要先掌握 「运筹学」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 石油化工 (`tech.petrochemical_industry`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.petrochemical_industry` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4830000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 全部路线 | 资源 · 石油 (\`route.resource.oil\`)；材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 石油炼制 (`tech.petroleum_refining`)：该科技需要先掌握 「石油炼制」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「石油炼制」（tech.petroleum\_refining）
  - 满足其一：
    - 已发现信号「石油」（resource.oil）
    - 已发现信号「天然气」（resource.natural\_gas）
    - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

解锁建筑：现代清洁用品厂；「化工」系列建筑产出 +18%；制造部门产出 +12%；商品「炸药」产量 +6%；商品「塑料」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 清洁用品 (`soap`)
- **建筑 / 生产方式：** 现代清洁用品厂 (`detergent_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 合成纤维厂 (`synthetic_fiber_plant`)；合成橡胶厂 (`synthetic_rubber_plant`)

#### 结构化内容效果

- **清洁用品**（`good`）：`good.soap` → `production_access` `unlock` `1.0`；`existing_binding`
- **现代清洁用品厂**（`building`）：`building.detergent_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- chemical\_industry：`country.output.family.chemical_industry_factor`：+18%
- manufacturing：`country.output.manufacturing_factor`：+12%
- 炸药：`country.output.good.explosives_factor`：+6%
- 塑料：`country.output.good.plastics_factor`：+6%
  - 效果机制：该科技调整chemical\_industry\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整explosives（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整plastics（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 石化裂解 (`tech.petrochemical_cracking`)：该科技需要先掌握 「石油化工」。
- 塑料工程 (`tech.plastics_engineering`)：该科技需要先掌握 「石油化工」。
- 现代发射药 (`tech.military.modern_propellants`)：该科技需要先掌握 「石油化工」。

#### 主题路线后继

- 石化裂解 (`tech.petrochemical_cracking`)：该科技是后续节点「石化裂解」的直接前置。
- 塑料工程 (`tech.plastics_engineering`)：该科技是后续节点「塑料工程」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 国家实验室 (`tech.national_laboratories`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.national_laboratories` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | backbone.knowledge\_computation |
| 主要路线 | 制度 · 实验室 (\`route.institution.laboratory\`) |
| 全部路线 | 制度 · 实验室 (\`route.institution.laboratory\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 工业研究 (`tech.industrial_research`)：该科技需要先掌握 「工业研究」。
- 公共教育 (`tech.public_education`)：该科技需要先掌握「公共教育」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已完成科技「核裂变」（tech.nuclear\_fission）
  - 已完成科技「先进冶金」（tech.advanced\_metallurgy）
  - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

研究机构产出 +25%；科学领域研究效率 +18%；商品「科技值」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- institution\_output：`country.research.institution_output_factor`：+25%
- science\_efficiency：`country.research.science_efficiency`：+18%
- 科技值：`country.output.good.technology_points_factor`：+8%
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整technology\_points（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 核燃料循环 (`tech.nuclear_fuel_cycle`)：该科技需要先掌握 「国家实验室」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 机械化采矿 (`tech.mechanized_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mechanized_mining` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 工业采煤 (`tech.industrial_coal_mining`)：该科技需要先掌握 「工业采煤」。
- 电动机 (`tech.electric_motors`)：该科技需要先掌握 「电动机」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「电动机」（tech.electric\_motors）
  - 已发现信号「采掘产出规模 10000」（development.output.extractive.10000\_720d）

#### 效果摘要

铁矿耗用 -10%；煤炭耗用 -10%；采掘部门产出 +6.4%；商品「铁矿石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.iron_ore.use_factor`：+10%
- use：`country.resource.coal.use_factor`：+10%
- extractive：`country.output.extractive_factor`：+6.4%
- 铁矿石：`country.output.good.iron_ore_factor`：+8%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整iron\_ore（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 自主采矿 (`tech.autonomous_mining`)：该科技需要先掌握 「机械化采矿」。

#### 主题路线后继

- 自主采矿 (`tech.autonomous_mining`)：该科技是后续节点「自主采矿」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 公共卫生体系 (`tech.public_health_systems`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.public_health_systems` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.public\_health |
| 主要路线 | 制度 · 卫生 (\`route.institution.health\`) |
| 全部路线 | 制度 · 卫生 (\`route.institution.health\`) |
| 开局能力标签 | 无 |
| 效果配置 | health |

#### 硬前置（决定研发资格）

- 现代医学 (`tech.modern_medicine`)：该科技需要先掌握 「现代医学」。
- 公共教育 (`tech.public_education`)：该科技需要先掌握 「公共教育」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「现代医学」（tech.modern\_medicine）
  - 满足其一：
    - 已发现信号「人口规模 62500」（development.population.62500\_720d）
    - 已发现信号「聚落等级 4」（development.settlement.tier\_4\_720d）

#### 效果摘要

社会领域研究效率 +7.3%；人口自然死亡率 -3.6%；产业工人满意度 +2%；采掘工人满意度 +1.5%；商品「药品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+7.3%
- death：`country.population.death_factor`：+3.6%
- satisfaction\_bp：`economy.profession.industrial_worker.satisfaction_bp`：+20000%
- satisfaction\_bp：`economy.profession.miner.satisfaction_bp`：+15000%
- 药品：`country.output.good.pharmaceuticals_factor`：+8%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整death\_factor。
  - 运行时消费者：`NativeEconomyRuntime::process_market_cell`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`
  - 效果机制：该科技调整pharmaceuticals（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 战地医疗体系 (`tech.military.combat_medicine`)：该科技需要先掌握 「公共卫生体系」。

#### 主题路线后继

- 战地医疗体系 (`tech.military.combat_medicine`)：该科技是后续节点「战地医疗体系」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 核能 (`tech.nuclear_energy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.nuclear_energy` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 核能 (\`route.energy.nuclear\`) |
| 全部路线 | 能源 · 核能 (\`route.energy.nuclear\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 核裂变 (`tech.nuclear_fission`)：该科技需要先掌握 「核裂变」。
- 发电机 (`tech.electric_generation`)：该科技需要先掌握 「发电机」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「核裂变」（tech.nuclear\_fission）
  - 已发现信号「能源产出规模 10000」（development.output.energy.10000\_720d）

#### 效果摘要

解锁建筑：核电站；能源部门产出 +28%；全社会生产投入 -5%；商品「电气设备」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 电力 (`electricity`)
- **建筑 / 生产方式：** 核电站 (`nuclear_power_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **电力**（`good`）：`good.electricity` → `production_access` `unlock` `1.0`；`existing_binding`
- **核电站**（`building`）：`building.nuclear_power_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- energy：`country.output.energy_factor`：+28%
- input：`country.production.input_factor`：+5%
- 电气设备：`country.output.good.electrical_equipment_factor`：+8%
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 电子控制 (`tech.electronic_control`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.electronic_control` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4830000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 全部路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 无线电 (`tech.radio`)：该科技需要先掌握 「无线电」。
- 伺服机构 (`tech.servomechanism`)：该科技需要先掌握 「伺服机构」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「无线电」（tech.radio）
  - 已发现信号「电气化突破」（breakthrough.electrification）

#### 效果摘要

解锁物资：电子元件、通信与广播设备；解锁建筑：电子元件厂、无线电设备厂；全社会生产投入 -7%；制造部门产出 +14%；商品「金属工具」产量 +6%；商品「电气设备」产量 +6%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 电子元件 (`electronic_components`)；通信与广播设备 (`radio_equipment`)
- **建筑 / 生产方式：** 电子元件厂 (`electronic_components_plant`)；无线电设备厂 (`radio_equipment_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **电子元件**（`good`）：`good.electronic_components` → `production_access` `unlock` `1.0`；`existing_binding`
- **通信与广播设备**（`good`）：`good.radio_equipment` → `production_access` `unlock` `1.0`；`existing_binding`
- **电子元件厂**（`building`）：`building.electronic_components_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **无线电设备厂**（`building`）：`building.radio_equipment_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+7%
- manufacturing：`country.output.manufacturing_factor`：+14%
- 金属工具：`country.output.good.tools_factor`：+6%
- 电气设备：`country.output.good.electrical_equipment_factor`：+6%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整tools（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 系统工程 (`tech.systems_engineering`)：该科技需要先掌握 「电子控制」。
- 主战坦克 (`tech.military.main_battle_tanks`)：该科技需要先掌握 「电子控制」。
- 精准农业 (`tech.precision_agriculture`)：该科技需要先掌握 「电子控制」。
- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「电子控制」。
- 传感器网络 (`tech.sensor_networks`)：该科技需要先掌握 「电子控制」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 全球物流 (`tech.global_logistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.global_logistics` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 铁路物流 (`tech.rail_logistics`)：该科技需要先掌握 「铁路物流」。
- 内燃机 (`tech.internal_combustion`)：该科技需要先掌握 「内燃机」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「内燃机」（tech.internal\_combustion）
  - 满足其一：
    - 已发现信号「贸易伙伴 4 个」（development.trade.partners\_4）
    - 已发现信号「累计贸易价值 100000」（development.trade.value\_100000）

#### 效果摘要

国内贸易容量 +32%；贸易速度 +24%；商品「纸张」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+32%
- speed：`country.trade.speed_factor`：+24%
- 纸张：`country.output.good.paper_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整paper（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 公司农业 (`tech.corporate_agribusiness`)：该科技需要先掌握 「全球物流」。
- 机械化 (`tech.military.mechanization`)：该科技需要先掌握 「全球物流」。
- 自动化物流 (`tech.automated_logistics`)：该科技需要先掌握 「全球物流」。

#### 主题路线后继

- 自动化物流 (`tech.automated_logistics`)：该科技是后续节点「自动化物流」的直接前置。

#### 跨领域应用

- 数字市场 (`tech.digital_marketplaces`)：该知识参与形成 「数字市场」。

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 特种合金 (`tech.specialty_alloys`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.specialty_alloys` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4830000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 资源 · 合金 (\`route.resource.alloys\`) |
| 全部路线 | 资源 · 合金 (\`route.resource.alloys\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 先进冶金 (`tech.advanced_metallurgy`)：该科技需要先掌握 「先进冶金」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「先进冶金」（tech.advanced\_metallurgy）
  - 满足其一：
    - 已发现信号「锰矿」（resource.manganese\_ore）
    - 已发现信号「铝土矿」（resource.bauxite）
    - 已发现信号「稀土」（resource.rare\_earth）
    - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）
    - 已发现信号「锌矿」（resource.zinc\_ore）

#### 效果摘要

解锁物资：铝、战略矿物材料；解锁建筑：电解铝厂、战略金属冶炼厂；制造部门产出 +16%；全国建设成本 -8%；商品「钢材」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 铝 (`aluminum`)；战略矿物材料 (`rare_earth_metals`)
- **建筑 / 生产方式：** 电解铝厂 (`aluminum_plant`)；战略金属冶炼厂 (`rare_earth_metals_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 高端芯片厂 (`advanced_chip_fab`)

#### 结构化内容效果

- **铝**（`good`）：`good.aluminum` → `production_access` `unlock` `1.0`；`existing_binding`
- **战略矿物材料**（`good`）：`good.rare_earth_metals` → `production_access` `unlock` `1.0`；`existing_binding`
- **电解铝厂**（`building`）：`building.aluminum_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **战略金属冶炼厂**（`building`）：`building.rare_earth_metals_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+16%
- cost：`country.construction.cost_factor`：+8%
- 钢材：`country.output.good.steel_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`
  - 效果机制：该科技调整steel（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 核燃料循环 (`tech.nuclear_fuel_cycle`)：该科技需要先掌握 「特种合金」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 石化裂解 (`tech.petrochemical_cracking`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.petrochemical_cracking` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 全部路线 | 资源 · 石油 (\`route.resource.oil\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 石油化工 (`tech.petrochemical_industry`)：该科技需要先掌握 「石油化工」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「石油化工」（tech.petrochemical\_industry）
  - 满足其一：
    - 已发现信号「石油」（resource.oil）
    - 已发现信号「天然气」（resource.natural\_gas）
    - 已发现信号「能源产出规模 10000」（development.output.energy.10000\_720d）

#### 效果摘要

商品「油气」生产投入 -14%；「化工」系列建筑产出 +16%；商品「电力」产量 +6%；商品「油气」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- crude\_oil：`country.input.good.crude_oil_factor`：+14%
- chemical\_industry：`country.output.family.chemical_industry_factor`：+16%
- 电力：`country.output.good.electricity_factor`：+6%
- 油气：`country.output.good.crude_oil_factor`：+6%
  - 效果机制：该科技调整crude\_oil\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整chemical\_industry\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整electricity（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整crude\_oil（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 塑料工程 (`tech.plastics_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.plastics_engineering` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4830000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 石油化工 (`tech.petrochemical_industry`)：该科技需要先掌握 「石油化工」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「石油化工」（tech.petrochemical\_industry）
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

解锁物资：家用电器、塑料；解锁建筑：家用电器厂、塑料厂；商品「电气设备」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 家用电器 (`household_appliances`)；塑料 (`plastics`)
- **建筑 / 生产方式：** 家用电器厂 (`household_appliances_plant`)；塑料厂 (`plastics_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 计算机厂 (`computers_plant`)；电气设备厂 (`electrical_equipment_plant`)；电子元件厂 (`electronic_components_plant`)；无线电设备厂 (`radio_equipment_works`)

#### 结构化内容效果

- **家用电器**（`good`）：`good.household_appliances` → `production_access` `unlock` `1.0`；`existing_binding`
- **塑料**（`good`）：`good.plastics` → `production_access` `unlock` `1.0`；`existing_binding`
- **家用电器厂**（`building`）：`building.household_appliances_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **塑料厂**（`building`）：`building.plastics_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- 电气设备：`country.output.good.electrical_equipment_factor`：+8%
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 高分子复合材料 (`tech.polymer_composites`)：该科技需要先掌握 「塑料工程」。

#### 主题路线后继

- 高分子复合材料 (`tech.polymer_composites`)：该科技是后续节点「高分子复合材料」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 公司农业 (`tech.corporate_agribusiness`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.corporate_agribusiness` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.pastoral\_livestock |
| 主要路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 全部路线 | 作物 · 工业农业 (\`route.crop.industrial\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 全球物流 (`tech.global_logistics`)：该科技需要先掌握 「全球物流」。
- 公司管理 (`tech.corporate_management`)：该科技需要先掌握 「公司管理」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「全球物流」（tech.global\_logistics）
  - 已发现信号「农业产出规模 100000」（development.output.agriculture.100000\_1095d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 国营企业 (`tech.state_enterprises`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.state_enterprises` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 公司管理 (`tech.corporate_management`)：该科技需要先掌握 「公司管理」。
- 官僚行政 (`tech.state_bureaucracy`)：该科技需要先掌握 「官僚行政」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「公司管理」（tech.corporate\_management）
  - 满足其一：
    - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）
    - 已发现信号「采掘产出规模 10000」（development.output.extractive.10000\_720d）

#### 效果摘要

采掘部门产出 +14%；全国建设耗时 -10%；商品「硫磺」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+14%
- time：`country.construction.time_factor`：+10%
- 硫磺：`country.output.good.sulfur_factor`：+8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技调整sulfur（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 核燃料循环 (`tech.nuclear_fuel_cycle`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.nuclear_fuel_cycle` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 核能 (\`route.energy.nuclear\`) |
| 全部路线 | 能源 · 核能 (\`route.energy.nuclear\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 国家实验室 (`tech.national_laboratories`)：该科技需要先掌握 「国家实验室」。
- 特种合金 (`tech.specialty_alloys`)：该科技需要先掌握 「特种合金」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「国家实验室」（tech.national\_laboratories）
  - 已发现信号「能源控制突破」（breakthrough.energy\_control）

#### 效果摘要

解锁物资：核燃料；解锁建筑：核燃料厂；能源部门产出 +20%；工程领域研究效率 +12%；商品「药品」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 核燃料 (`nuclear_fuel`)
- **建筑 / 生产方式：** 核燃料厂 (`nuclear_fuel_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **核燃料**（`good`）：`good.nuclear_fuel` → `production_access` `unlock` `1.0`；`existing_binding`
- **核燃料厂**（`building`）：`building.nuclear_fuel_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- energy：`country.output.energy_factor`：+20%
- engineering\_efficiency：`country.research.engineering_efficiency`：+12%
- 药品：`country.output.good.pharmaceuticals_factor`：+8%
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整pharmaceuticals（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 合成纤维工程 (`tech.synthetic_fiber_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.synthetic_fiber_engineering` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 4830000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 全部路线 | 工艺 · 纺织 (\`route.craft.textiles\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 合成材料 (`tech.synthetic_materials`)：该科技需要先掌握 「合成材料」。
- 纺织机械 (`tech.textile_machinery`)：该科技需要先掌握 「纺织机械」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「合成材料」（tech.synthetic\_materials）
  - 已发现信号「制造就业 250」（development.employment.manufacturing.250\_360d）

#### 效果摘要

解锁物资：防弹护具、合成纤维；解锁建筑：防弹护具厂、合成纤维厂、合成纤维织造厂；「织布」系列建筑产出 +18%；制造部门产出 +12%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 防弹护具 (`ballistic_armor`)；布料 (`cloth`)；合成纤维 (`synthetic_fiber`)
- **建筑 / 生产方式：** 防弹护具厂 (`body_armor_works`)；合成纤维厂 (`synthetic_fiber_plant`)；合成纤维织造厂 (`synthetic_textile_mill`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **防弹护具**（`good`）：`good.ballistic_armor` → `production_access` `unlock` `1.0`；`existing_binding`
- **布料**（`good`）：`good.cloth` → `production_access` `unlock` `1.0`；`existing_binding`
- **合成纤维**（`good`）：`good.synthetic_fiber` → `production_access` `unlock` `1.0`；`existing_binding`
- **防弹护具厂**（`building`）：`building.body_armor_works` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **合成纤维厂**（`building`）：`building.synthetic_fiber_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **合成纤维织造厂**（`building`）：`building.synthetic_textile_mill` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cloth\_weaving：`country.output.family.cloth_weaving_factor`：+18%
- manufacturing：`country.output.manufacturing_factor`：+12%
  - 效果机制：该科技调整cloth\_weaving\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 机械化 (`tech.military.mechanization`)：该科技需要先掌握 「合成纤维工程」。
- 技术纺织品 (`tech.technical_textiles`)：该科技需要先掌握 「合成纤维工程」。
- 自主作战 (`tech.military.autonomous_warfare`)：该科技需要先掌握 「合成纤维工程」。

#### 主题路线后继

- 技术纺织品 (`tech.technical_textiles`)：该科技是后续节点「技术纺织品」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 工业生态 (`tech.industrial_ecology`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.industrial_ecology` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 全部路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「工业化学」（tech.industrial\_chemistry）
  - 已发现信号「采掘产出规模 100000」（development.output.extractive.100000\_1095d）

#### 效果摘要

科学领域研究效率 +10%；全社会自然资源耗用 -8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+10%
- use：`country.resource.use_factor`：+8%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 原子现代化 (`tech.atomic_modernity`)

### 系统工程 (`tech.systems_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.systems_engineering` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 全部路线 | 制度 · 规划 (\`route.institution.planning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 运筹学 (`tech.operations_research`)：该科技需要先掌握 「运筹学」。
- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「电子控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「运筹学」（tech.operations\_research）
  - 已发现信号「活跃产业规模 16」（development.buildings.active\_16\_360d）

#### 效果摘要

全社会生产投入 -1.7%；采掘部门产出 +8%；全国建设耗时 -7.4%

#### 机会成本

转入该路线需补齐历史锚点；时代 9 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+1.7%
- extractive：`country.output.extractive_factor`：+8%
- time：`country.construction.time_factor`：+7.4%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`

#### 被以下科技作为硬前置

- 软件工程 (`tech.software_engineering`)：该科技需要先掌握 「系统工程」。
- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「系统工程」。

#### 主题路线后继

- 软件工程 (`tech.software_engineering`)：该科技是后续节点「软件工程」的直接前置。
- 数字控制 (`tech.digital_control`)：该科技是后续节点「数字控制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 消费信贷 (`tech.consumer_credit`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.consumer_credit` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 市场 (\`route.institution.market\`) |
| 全部路线 | 制度 · 市场 (\`route.institution.market\`)；贸易 · 交流 (\`route.trade.exchange\`) |
| 开局能力标签 | 无 |
| 效果配置 | institution |

#### 硬前置（决定研发资格）

- 中央银行体系 (`tech.central_banking`)：该科技需要先掌握 「中央银行体系」。
- 大规模生产 (`tech.mass_production`)：该科技需要先掌握 「大规模生产」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「中央银行体系」（tech.central\_banking）
  - 满足其一：
    - 已发现信号「累计贸易价值 100000」（development.trade.value\_100000）
    - 已发现信号「累计贸易量 1000」（development.trade.quantity\_1000）

#### 效果摘要

全社会家庭消费 +8%

#### 机会成本

占用社会研究预算，推迟原子工业路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- consumption：`country.household.consumption_factor`：+8%
  - 效果机制：该科技调整consumption\_factor。
  - 运行时消费者：`NativeEconomyRuntime::family_consumption_factor_q16`

#### 被以下科技作为硬前置

- 数字市场 (`tech.digital_marketplaces`)：该科技需要先掌握 「消费信贷」。

#### 主题路线后继

- 数字市场 (`tech.digital_marketplaces`)：该科技是后续节点「数字市场」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 分子生物学 (`tech.molecular_biology`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.molecular_biology` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 全部路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`)；制度 · 实验室 (\`route.institution.laboratory\`) |
| 开局能力标签 | 无 |
| 效果配置 | science |

#### 硬前置（决定研发资格）

- 遗传学 (`tech.genetics`)：该科技需要先掌握 「遗传学」。
- 工业研究 (`tech.industrial_research`)：该科技需要先掌握 「工业研究」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。
- 电气化 (`tech.electrification`)：该科技需要先掌握 「电气化」。
- 早期玻璃烧制 (`tech.early_glassmaking`)：该科技需要先掌握 「早期玻璃烧制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「遗传学」（tech.genetics）
  - 满足其一：
    - 已发现信号「小麦」（bio.wheat）
    - 已发现信号「稻」（bio.rice）
    - 已发现信号「牛」（bio.cattle）
    - 已发现信号「野生药草」（bio.medicinal\_herb）

#### 效果摘要

农业领域研究效率 +6%；商品「药品」产量 +8%

#### 机会成本

占用科学研究预算，推迟原子工业路线。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+6%
- 药品：`country.output.good.pharmaceuticals_factor`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整pharmaceuticals（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 生物技术 (`tech.biotechnology`)：该科技需要先掌握 「分子生物学」。

#### 主题路线后继

- 生物技术 (`tech.biotechnology`)：该科技是后续节点「生物技术」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 原子现代化 (`tech.atomic_modernity`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.atomic_modernity` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 4830000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 实验室 (\`route.institution.laboratory\`) |
| 全部路线 | 制度 · 实验室 (\`route.institution.laboratory\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +2.4%；能源部门产出 +10.8%；全国部队防御 +9%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 16 项候选中的任意 6 项：
- 工业农学 (`tech.industrial_agronomy`)
- 电子控制 (`tech.electronic_control`)
- 国家实验室 (`tech.national_laboratories`)
- 国营企业 (`tech.state_enterprises`)
- 公司农业 (`tech.corporate_agribusiness`)
- 核能 (`tech.nuclear_energy`)
- 深层地球物理 (`tech.deep_geophysics`)
- 全球物流 (`tech.global_logistics`)
- 先进冶金 (`tech.advanced_metallurgy`)
- 核裂变 (`tech.nuclear_fission`)
- 运筹学 (`tech.operations_research`)
- 机械化采矿 (`tech.mechanized_mining`)
- 公共卫生体系 (`tech.public_health_systems`)
- 合成纤维工程 (`tech.synthetic_fiber_engineering`)
- 工业生态 (`tech.industrial_ecology`)
- 石油化工 (`tech.petrochemical_industry`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+2.4%
- energy：`country.output.energy_factor`：+10.8%
- defense：`country.military.defense_factor`：+9%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整energy\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整defense\_factor。
  - 运行时消费者：`military_core_war.cpp:659`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机械化 (`tech.military.mechanization`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.mechanization` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 全部路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 全球物流 (`tech.global_logistics`)：该科技需要先掌握 「全球物流」。
- 机枪 (`tech.military.machine_guns`)：该科技需要先掌握 「机枪」。
- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该科技需要先掌握 「合成纤维工程」。
- 连续硝化 (`tech.military.continuous_nitration`)：该科技需要先掌握 「连续硝化」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「全球物流」（tech.global\_logistics）
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

解锁建筑：军事基地；部队速度 +15%；商品「现代钢炮」产量 +6%；商品「常规弹药」产量 +6%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 军事基地 (`military_base`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **军事基地**（`building`）：`building.military_base` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- speed：`country.military.speed_factor`：+15%
- 现代钢炮：`country.output.good.steel_artillery_factor`：+6%
- 常规弹药：`country.output.good.cartridges_factor`：+6%
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`military_core_path.cpp:777`
  - 效果机制：该科技调整steel\_artillery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整cartridges（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 主战坦克 (`tech.military.main_battle_tanks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.main_battle_tanks` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 2690000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 全部路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 先进冶金 (`tech.advanced_metallurgy`)：该科技需要先掌握 「先进冶金」。
- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「电子控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「先进冶金」（tech.advanced\_metallurgy）
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

全国部队防御 +10%；商品「电子元件」产量 +8%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 导弹系统厂 (`missile_systems_plant`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- defense：`country.military.defense_factor`：+10%
- 电子元件：`country.output.good.electronic_components_factor`：+8%
  - 效果机制：该科技调整defense\_factor。
  - 运行时消费者：`military_core_war.cpp:659`
  - 效果机制：该科技调整electronic\_components（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 网络中心战 (`tech.military.network_centric`)：该科技需要先掌握 「主战坦克」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 战地医疗体系 (`tech.military.combat_medicine`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.combat_medicine` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.public\_health |
| 主要路线 | 制度 · 卫生 (\`route.institution.health\`) |
| 全部路线 | 制度 · 卫生 (\`route.institution.health\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 公共卫生体系 (`tech.public_health_systems`)：该科技需要先掌握 「公共卫生体系」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「公共卫生体系」（tech.public\_health\_systems）
  - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

伤亡 -30%；士兵满意度 +2%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- casualty：`country.military.casualty_factor`：×0.7
- satisfaction\_bp：`economy.profession.soldier.satisfaction_bp`：+20000%
  - 效果机制：该科技调整casualty\_factor。
  - 运行时消费者：`military_core_war.cpp:733`
  - 效果机制：该科技调整satisfaction\_bp。
  - 运行时消费者：`economy_runtime.h:1575-1584`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 现代发射药 (`tech.military.modern_propellants`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.modern_propellants` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 1480000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.industrial\_chemistry |
| 主要路线 | 军事 · 发射药 (\`route.military.propellant\`) |
| 全部路线 | 军事 · 发射药 (\`route.military.propellant\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 石油化工 (`tech.petrochemical_industry`)：该科技需要先掌握 「石油化工」。
- 合成材料 (`tech.synthetic_materials`)：该科技需要先掌握 「合成材料」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「石油化工」（tech.petrochemical\_industry）
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

解锁建筑：现代发射药厂

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 军用发射药 (`black_powder`)
- **建筑 / 生产方式：** 现代发射药厂 (`propellant_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **军用发射药**（`good`）：`good.black_powder` → `production_access` `unlock` `1.0`；`existing_binding`
- **现代发射药厂**（`building`）：`building.propellant_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 精确制导 (`tech.military.precision_guidance`)：该科技需要先掌握 「现代发射药」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 电解铝厂 (`app.aluminum_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.aluminum_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 深层地球物理 (`tech.deep_geophysics`)：该知识是此产业交汇自动生效的必要条件。
- 特种合金 (`tech.specialty_alloys`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 电解铝厂 (`aluminum_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 铝土矿 (`app.bauxite_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.bauxite_collector` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 深层地球物理 (`tech.deep_geophysics`)：该知识是此产业交汇自动生效的必要条件。
- 火药武器 (`tech.gunpowder_weapons`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 铝土矿 (`bauxite_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 炼铜厂 (`app.copper_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.copper_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 先进冶金 (`tech.advanced_metallurgy`)：该知识是此产业交汇自动生效的必要条件。
- 自然铜冷锤 (`tech.natural_copper_working`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 炼铜厂 (`copper_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 电子元件厂 (`app.electronic_components_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.electronic_components_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 电化学 (`tech.electrochemistry`)：该知识是此产业交汇自动生效的必要条件。
- 电子控制 (`tech.electronic_control`)：该知识是此产业交汇自动生效的必要条件。
- 自然铜冷锤 (`tech.natural_copper_working`)：该知识是此产业交汇自动生效的必要条件。
- 塑料工程 (`tech.plastics_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 电子元件厂 (`electronic_components_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 家用电器厂 (`app.household_appliances_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.household_appliances_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 焦炭冶炼 (`tech.coke_smelting`)：该知识是此产业交汇自动生效的必要条件。
- 塑料工程 (`tech.plastics_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 家用电器厂 (`household_appliances_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 现代发射药厂 (`app.propellant_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.propellant_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 现代发射药 (`tech.military.modern_propellants`)：该知识是此产业交汇自动生效的必要条件。
- 合成肥料 (`tech.synthetic_fertilizer`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 现代发射药厂 (`propellant_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 无线电设备厂 (`app.radio_equipment_works`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.radio_equipment_works` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 电子控制 (`tech.electronic_control`)：该知识是此产业交汇自动生效的必要条件。
- 塑料工程 (`tech.plastics_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无线电设备厂 (`radio_equipment_works`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 战略矿山 (`app.rare_earth_collector`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.rare_earth_collector` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 深层地球物理 (`tech.deep_geophysics`)：该知识是此产业交汇自动生效的必要条件。
- 火药武器 (`tech.gunpowder_weapons`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 战略矿山 (`rare_earth_collector`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 战略金属冶炼厂 (`app.rare_earth_metals_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.rare_earth_metals_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 深层地球物理 (`tech.deep_geophysics`)：该知识是此产业交汇自动生效的必要条件。
- 特种合金 (`tech.specialty_alloys`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 战略金属冶炼厂 (`rare_earth_metals_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 合成纤维厂 (`app.synthetic_fiber_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.synthetic_fiber_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 石油化工 (`tech.petrochemical_industry`)：该知识是此产业交汇自动生效的必要条件。
- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 合成纤维厂 (`synthetic_fiber_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 合成橡胶厂 (`app.synthetic_rubber_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.synthetic_rubber_plant` |
| 时代 | 原子时代 (`atomic`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 火药配制 (`tech.gunpowder_formulation`)：该知识是此产业交汇自动生效的必要条件。
- 石油化工 (`tech.petrochemical_industry`)：该知识是此产业交汇自动生效的必要条件。
- 合成材料 (`tech.synthetic_materials`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 合成橡胶厂 (`synthetic_rubber_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-10"></a>
## 信息时代

共 31 项研究科技、3 项自动应用，科技研究成本范围 3420000-11180000；时代里程碑：信息社会 (`tech.information_society`)。

### 精准农业 (`tech.precision_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.precision_agriculture` |
| 时代 | 信息时代 (`information`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 全部路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 工业农学 (`tech.industrial_agronomy`)：该科技需要先掌握 「工业农学」。
- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「电子控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「工业农学」（tech.industrial\_agronomy）
  - 满足其一：
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「热浪经验」（weather.heatwave）
    - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
    - 已发现信号「农业产出规模 10000」（development.output.agriculture.10000\_720d）

#### 效果摘要

旱作作物·旱灾损失 -10%；旱作作物·热害损失 -10%；商品「谷物」产量 +6%；商品「蔬菜」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+10%
- heat\_stress\_loss：`country.climate.profile.dryland_crop.heat_stress_loss_factor`：+10%
- 谷物：`country.output.good.grain_factor`：+6%
- 蔬菜：`country.output.good.vegetables_factor`：+6%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整vegetables（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 高地精准农业 (`tech.highland_precision_agriculture`)：该科技需要先掌握 「精准农业」。
- 作物遥感 (`tech.crop_remote_sensing`)：该科技需要先掌握「精准农业」。
- 自动化农业 (`tech.automated_agriculture`)：该科技需要先掌握 「精准农业」。

#### 主题路线后继

- 高地精准农业 (`tech.highland_precision_agriculture`)：该科技是后续节点「高地精准农业」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 数字计算 (`tech.digital_computing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.digital_computing` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 全部路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「电子控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「电子控制」（tech.electronic\_control）
  - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

解锁物资：计算机；解锁建筑：计算机厂

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 计算机 (`computers`)
- **建筑 / 生产方式：** 计算机厂 (`computers_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **计算机**（`good`）：`good.computers` → `production_access` `unlock` `1.0`；`existing_binding`
- **计算机厂**（`building`）：`building.computers_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 信息论 (`tech.information_theory`)：该科技需要先掌握 「数字计算」。
- 知识经济 (`tech.knowledge_economy`)：该科技需要先掌握 「数字计算」。
- 软件工程 (`tech.software_engineering`)：该科技需要先掌握 「数字计算」。
- 半导体制造 (`tech.semiconductor_manufacturing`)：该科技需要先掌握 「数字计算」。
- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「数字计算」。
- 地理信息系统 (`tech.geographic_information_systems`)：该科技需要先掌握 「数字计算」。
- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「数字计算」。
- 数值天气预报 (`tech.numerical_weather_prediction`)：该科技需要先掌握 「数字计算」。

#### 主题路线后继

- 信息论 (`tech.information_theory`)：该科技是后续节点「信息论」的直接前置。
- 软件工程 (`tech.software_engineering`)：该科技是后续节点「软件工程」的直接前置。
- 半导体制造 (`tech.semiconductor_manufacturing`)：该科技是后续节点「半导体制造」的直接前置。
- 数字控制 (`tech.digital_control`)：该科技是后续节点「数字控制」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 信息论 (`tech.information_theory`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.information_theory` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 全部路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。
- 电信 (`tech.telecommunications`)：该科技需要先掌握 「电信」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

科学领域研究效率 +18%；知识部门产出 +14%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+18%
- knowledge：`country.output.knowledge_factor`：+14%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 生物信息学 (`tech.bioinformatics`)：该科技需要先掌握 「信息论」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「信息论」。

#### 主题路线后继

- 机器学习 (`tech.machine_learning`)：该科技是后续节点「机器学习」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 知识经济 (`tech.knowledge_economy`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.knowledge_economy` |
| 时代 | 信息时代 (`information`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 知识 (\`route.institution.knowledge\`) |
| 全部路线 | 制度 · 知识 (\`route.institution.knowledge\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。
- 公共教育 (`tech.public_education`)：该科技需要先掌握 「公共教育」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 已发现信号「知识产出规模 100000」（development.output.knowledge.100000\_1095d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 算法治理 (`tech.algorithmic_governance`)：该科技需要先掌握 「知识经济」。
- 人机共治 (`tech.human_machine_cogovernance`)：该科技需要先掌握 「知识经济」。
- 知识合作社 (`tech.knowledge_cooperatives`)：该科技需要先掌握 「知识经济」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 软件工程 (`tech.software_engineering`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.software_engineering` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 全部路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。
- 系统工程 (`tech.systems_engineering`)：该科技需要先掌握 「系统工程」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 已发现信号「工业组织突破」（breakthrough.industrial\_organization）

#### 效果摘要

解锁建筑：计算研究中心；商品「计算机」产量 +18%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 科技值 (`technology_points`)
- **建筑 / 生产方式：** 计算研究中心 (`computing_research_center`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **计算研究中心**（`building`）：`building.computing_research_center` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- 计算机：`country.output.good.computers_factor`：+18%
  - 效果机制：该科技调整computers（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「软件工程」。

#### 主题路线后继

- 网络计算 (`tech.networked_computing`)：该科技是后续节点「网络计算」的直接前置。

#### 跨领域应用

- 数字控制 (`tech.digital_control`)：该知识参与形成 「数字控制」。
- 平台协调 (`tech.platform_coordination`)：该知识参与形成 「平台协调」。

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 半导体制造 (`tech.semiconductor_manufacturing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.semiconductor_manufacturing` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 资源 · 稀土 (\`route.resource.rare\_earth\`) |
| 全部路线 | 资源 · 稀土 (\`route.resource.rare\_earth\`)；制度 · 计算 (\`route.institution.computing\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 满足其一：
    - 已发现信号「硅砂」（resource.silica\_sand）
    - 已发现信号「铜矿」（resource.copper\_ore）
    - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

制造部门产出 +18%；知识部门产出 +18%；工程领域研究效率 +16%；商品「电子元件」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- manufacturing：`country.output.manufacturing_factor`：+18%
- knowledge：`country.output.knowledge_factor`：+18%
- engineering\_efficiency：`country.research.engineering_efficiency`：+16%
- 电子元件：`country.output.good.electronic_components_factor`：+8%
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整electronic\_components（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「半导体制造」。
- 传感器网络 (`tech.sensor_networks`)：该科技需要先掌握 「半导体制造」。

#### 主题路线后继

- 网络计算 (`tech.networked_computing`)：该科技是后续节点「网络计算」的直接前置。
- 传感器网络 (`tech.sensor_networks`)：该科技是后续节点「传感器网络」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 网络计算 (`tech.networked_computing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.networked_computing` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 软件工程 (`tech.software_engineering`)：该科技需要先掌握 「软件工程」。
- 电信 (`tech.telecommunications`)：该科技需要先掌握 「电信」。
- 半导体制造 (`tech.semiconductor_manufacturing`)：该科技需要先掌握 「半导体制造」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「软件工程」（tech.software\_engineering）
  - 满足其一：
    - 已发现信号「贸易伙伴 8 个」（development.trade.partners\_8）
    - 已发现信号「累计贸易量 10000」（development.trade.quantity\_10000）

#### 效果摘要

知识部门产出 +20%；贸易速度 +20%；科学领域研究效率 +18%；商品「通信与广播设备」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- knowledge：`country.output.knowledge_factor`：+20%
- speed：`country.trade.speed_factor`：+20%
- science\_efficiency：`country.research.science_efficiency`：+18%
- 通信与广播设备：`country.output.good.radio_equipment_factor`：+8%
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整radio\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 开放科学网络 (`tech.open_science_networks`)：该科技需要先掌握 「网络计算」。
- 平台协调 (`tech.platform_coordination`)：该科技需要先掌握 「网络计算」。
- 数字市场 (`tech.digital_marketplaces`)：该科技需要先掌握 「网络计算」。
- 网络中心战 (`tech.military.network_centric`)：该科技需要先掌握 「网络计算」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「网络计算」。
- 智能电网 (`tech.smart_grid`)：该科技需要先掌握 「网络计算」。
- 分布式智能 (`tech.distributed_intelligence`)：该科技需要先掌握 「网络计算」。
- 算法管理 (`tech.algorithmic_management`)：该科技需要先掌握 「网络计算」。

#### 主题路线后继

- 网络中心战 (`tech.military.network_centric`)：该科技是后续节点「网络中心战」的直接前置。
- 机器学习 (`tech.machine_learning`)：该科技是后续节点「机器学习」的直接前置。
- 分布式智能 (`tech.distributed_intelligence`)：该科技是后续节点「分布式智能」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 数字控制 (`tech.digital_control`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.digital_control` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11180000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 全部路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。
- 系统工程 (`tech.systems_engineering`)：该科技需要先掌握 「系统工程」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 满足其一：
    - 已发现信号「电机绕组突破」（breakthrough.motor\_winding）
    - 已发现信号「电气化突破」（breakthrough.electrification）

#### 效果摘要

科学领域研究效率 +8%；制造部门产出 +5%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+8%
- country.output.manufacturing\_factor：`country.output.manufacturing_factor`：+5%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整country.output.manufacturing\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 自动化物流 (`tech.automated_logistics`)：该科技需要先掌握 「数字控制」。
- 精确制导 (`tech.military.precision_guidance`)：该科技需要先掌握 「数字控制」。
- 机器人控制 (`tech.robotic_control`)：该科技需要先掌握 「数字控制」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「数字控制」。
- 机器人制造 (`tech.robotic_manufacturing`)：该科技需要先掌握 「数字控制」。

#### 主题路线后继

- 精确制导 (`tech.military.precision_guidance`)：该科技是后续节点「精确制导」的直接前置。
- 自主系统 (`tech.autonomous_systems`)：该科技是后续节点「自主系统」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 自动化物流 (`tech.automated_logistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.automated_logistics` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 全球物流 (`tech.global_logistics`)：该科技需要先掌握 「全球物流」。
- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「数字控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字控制」（tech.digital\_control）
  - 满足其一：
    - 已发现信号「累计贸易量 10000」（development.trade.quantity\_10000）
    - 已发现信号「活跃产业规模 64」（development.buildings.active\_64\_1095d）

#### 效果摘要

国内贸易容量 +35%；贸易速度 +28%；全社会生产投入 -6%；商品「远洋船舶」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+35%
- speed：`country.trade.speed_factor`：+28%
- input：`country.production.input_factor`：+6%
- 远洋船舶：`country.output.good.oceanic_vessels_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整oceanic\_vessels（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 自主物流 (`tech.autonomous_logistics`)：该科技需要先掌握 「自动化物流」。

#### 主题路线后继

- 自主物流 (`tech.autonomous_logistics`)：该科技是后续节点「自主物流」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 生物技术 (`tech.biotechnology`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.biotechnology` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 全部路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 分子生物学 (`tech.molecular_biology`)：该科技需要先掌握 「分子生物学」。
- 现代医学 (`tech.modern_medicine`)：该科技需要先掌握 「现代医学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「分子生物学」（tech.molecular\_biology）
  - 满足其一：
    - 已发现信号「野生药草」（bio.medicinal\_herb）
    - 已发现信号「牛」（bio.cattle）
    - 已发现信号「小麦」（bio.wheat）
    - 已发现信号「稻」（bio.rice）

#### 效果摘要

农业领域研究效率 +8%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 生物信息学 (`tech.bioinformatics`)：该科技需要先掌握 「生物技术」。

#### 主题路线后继

- 生物信息学 (`tech.bioinformatics`)：该科技是后续节点「生物信息学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 开放科学网络 (`tech.open_science_networks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.open_science_networks` |
| 时代 | 信息时代 (`information`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「网络计算」（tech.networked\_computing）
  - 满足其一：
    - 已发现信号「贸易伙伴 8 个」（development.trade.partners\_8）
    - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

科学领域研究效率 +22%；研究成本 -12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+22%
- cost：`country.research.cost_factor`：+12%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整cost\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:330-331`

#### 被以下科技作为硬前置

- 智能科学代理 (`tech.scientific_agents`)：该科技需要先掌握 「开放科学网络」。
- 知识合作社 (`tech.knowledge_cooperatives`)：该科技需要先掌握 「开放科学网络」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 平台协调 (`tech.platform_coordination`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.platform_coordination` |
| 时代 | 信息时代 (`information`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「网络计算」（tech.networked\_computing）
  - 已发现信号「贸易商品 16 类」（development.trade.goods\_16）

#### 效果摘要

国内贸易容量 +24%；全社会经济产出 +10%；全社会生产投入 -6%；商品「工业机械」产量 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+24%
- economy\_output：`country.economy_output_factor`：+10%
- input：`country.production.input_factor`：+6%
- 工业机械：`country.output.good.industrial_machinery_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整industrial\_machinery（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 人机协作 (`tech.human_machine_collaboration`)：该科技需要先掌握 「平台协调」。

#### 主题路线后继

- 人机协作 (`tech.human_machine_collaboration`)：该科技是后续节点「人机协作」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 数字市场 (`tech.digital_marketplaces`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.digital_marketplaces` |
| 时代 | 信息时代 (`information`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.commerce\_finance |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | trade |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。
- 消费信贷 (`tech.consumer_credit`)：该科技需要先掌握 「消费信贷」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「网络计算」（tech.networked\_computing）
  - 已发现信号「累计贸易价值 100000」（development.trade.value\_100000）

#### 效果摘要

国内贸易容量 +20%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+20%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 地理信息系统 (`tech.geographic_information_systems`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.geographic_information_systems` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 全部路线 | 制度 · 计算 (\`route.institution.computing\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 地图学 (`tech.cartography`)：该科技需要先掌握 「地图学」。
- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 满足其一：
    - 已发现信号「河谷」（landform.river\_valley）
    - 已发现信号「山地」（landform.mountain）
    - 已发现信号「三角洲」（landform.delta）
    - 已发现信号「海岸」（landform.coast）

#### 效果摘要

工程领域研究效率 +14%；采掘部门产出 +12%；贸易速度 +10%；商品「原石」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- engineering\_efficiency：`country.research.engineering_efficiency`：+14%
- extractive：`country.output.extractive_factor`：+12%
- speed：`country.trade.speed_factor`：+10%
- 原石：`country.output.good.raw_stone_factor`：+8%
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整raw\_stone（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 高地精准农业 (`tech.highland_precision_agriculture`)：该科技需要先掌握 「地理信息系统」。

#### 主题路线后继

无

#### 跨领域应用

- 精准农业 (`tech.precision_agriculture`)：该知识参与形成 「精准农业」。
- 精准灌溉 (`tech.precision_irrigation`)：该知识参与形成 「精准灌溉」。
- 自主采矿 (`tech.autonomous_mining`)：该知识参与形成 「自主采矿」。

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 高地精准农业 (`tech.highland_precision_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.highland_precision_agriculture` |
| 时代 | 信息时代 (`information`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.maize\_horticulture |
| 主要路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 全部路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 精准农业 (`tech.precision_agriculture`)：该科技需要先掌握 「精准农业」。
- 地理信息系统 (`tech.geographic_information_systems`)：该科技需要先掌握 「地理信息系统」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「精准农业」（tech.precision\_agriculture）
  - 满足其一：
    - 已发现信号「高原」（landform.high\_plateau）
    - 已发现信号「陡坡」（landform.steep\_slope）
    - 已发现信号「山地」（landform.mountain）

#### 效果摘要

解锁建筑：高地精准块茎农业；旱作作物·寒害损失 -16%

#### 机会成本

多条知识路线汇合为一个可见应用节点，避免建筑条件隐式叠加。

#### 内容解锁

- **物资：** 马铃薯 (`potatoes`)
- **建筑 / 生产方式：** 高地精准块茎农业 (`method_highland_precision_agriculture`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **马铃薯**（`good`）：`good.potatoes` → `production_access` `unlock` `1.0`；`existing_binding`
- **高地精准块茎农业**（`building`）：`building.method_highland_precision_agriculture` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- cold\_stress\_loss：`country.climate.profile.dryland_crop.cold_stress_loss_factor`：+16%
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 卫星观测 (`tech.satellite_observation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.satellite_observation` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 制度 · 测绘 (\`route.institution.survey\`) |
| 全部路线 | 制度 · 测绘 (\`route.institution.survey\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 电信 (`tech.telecommunications`)：该科技需要先掌握 「电信」。
- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 满足其一：
    - 已发现信号「台风经验」（weather.typhoon）
    - 已发现信号「洪水经验」（weather.major\_flood）
    - 已发现信号「山地」（landform.mountain）
    - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

商品「原木」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 原木：`country.output.good.logs_factor`：+8%
  - 效果机制：该科技调整logs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 矿物光谱遥感 (`tech.mineral_spectral_survey`)：该科技需要先掌握 「卫星观测」。
- 作物遥感 (`tech.crop_remote_sensing`)：该科技需要先掌握 「卫星观测」。
- 水文遥感 (`tech.hydrological_remote_sensing`)：该科技需要先掌握 「卫星观测」。
- 精确制导 (`tech.military.precision_guidance`)：该科技需要先掌握 「卫星观测」。
- 自主林业经营 (`tech.autonomous_forestry_operations`)：该科技需要先掌握 「卫星观测」。

#### 主题路线后继

- 矿物光谱遥感 (`tech.mineral_spectral_survey`)：该科技是后续节点「矿物光谱遥感」的直接前置。
- 作物遥感 (`tech.crop_remote_sensing`)：该科技是后续节点「作物遥感」的直接前置。
- 水文遥感 (`tech.hydrological_remote_sensing`)：该科技是后续节点「水文遥感」的直接前置。

#### 跨领域应用

- 气候建模 (`tech.climate_modeling`)：该知识参与形成 「气候建模」。

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 数值天气预报 (`tech.numerical_weather_prediction`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.numerical_weather_prediction` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 气候 · 建模 (\`route.climate.modeling\`) |
| 全部路线 | 气候 · 建模 (\`route.climate.modeling\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 数字计算 (`tech.digital_computing`)：该科技需要先掌握 「数字计算」。
- 概率与统计 (`tech.probability_statistics`)：该科技需要先掌握 「概率与统计」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字计算」（tech.digital\_computing）
  - 满足其一：
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「洪水经验」（weather.major\_flood）
    - 已发现信号「台风经验」（weather.typhoon）
    - 已发现信号「热浪经验」（weather.heatwave）

#### 效果摘要

旱灾损失 -8%；洪灾损失 -8%；寒冷损失 -8%；热害损失 -8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.drought_loss_factor`：+8%
- flood\_loss：`country.climate.flood_loss_factor`：+8%
- cold\_stress：`country.climate.cold_stress_factor`：+8%
- heat\_stress：`country.climate.heat_stress_factor`：+8%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

- 气候建模 (`tech.climate_modeling`)：该科技需要先掌握 「数值天气预报」。

#### 主题路线后继

- 气候建模 (`tech.climate_modeling`)：该科技是后续节点「气候建模」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 矿物光谱遥感 (`tech.mineral_spectral_survey`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.mineral_spectral_survey` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 11180000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 开局能力标签 | 无 |
| 效果配置 | resource |

#### 硬前置（决定研发资格）

- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「卫星观测」。
- 深层地球物理 (`tech.deep_geophysics`)：该科技需要先掌握 「深层地球物理」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「卫星观测」（tech.satellite\_observation）
  - 满足其一：
    - 已发现信号「采掘产出规模 100000」（development.output.extractive.100000\_1095d）
    - 已发现信号「铝土矿」（resource.bauxite）
    - 已发现信号「稀土」（resource.rare\_earth）

#### 效果摘要

可利用资源：稀土；采掘部门产出 +8.8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 稀土 (`rare_earth`)
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **稀土**（`resource`）：`resource.rare_earth` → `resource_discovery` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- extractive：`country.output.extractive_factor`：+8.8%
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 作物遥感 (`tech.crop_remote_sensing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.crop_remote_sensing` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 11180000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 全部路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「卫星观测」。
- 精准农业 (`tech.precision_agriculture`)：该科技需要先掌握「精准农业」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「卫星观测」（tech.satellite\_observation）
  - 满足其一：
    - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「热浪经验」（weather.heatwave）

#### 效果摘要

旱作作物·旱灾损失 -10%；种植园作物·热害损失 -12%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+10%
- heat\_stress\_loss：`country.climate.profile.plantation_crop.heat_stress_loss_factor`：+12%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 水文遥感 (`tech.hydrological_remote_sensing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.hydrological_remote_sensing` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 气候 · 建模 (\`route.climate.modeling\`) |
| 全部路线 | 气候 · 建模 (\`route.climate.modeling\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「卫星观测」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「卫星观测」（tech.satellite\_observation）
  - 满足其一：
    - 已发现信号「洪水经验」（weather.major\_flood）
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「三角洲」（landform.delta）
    - 已发现信号「河湖水系」（landform.freshwater\_access）

#### 效果摘要

旱灾损失 -12%；洪灾损失 -12%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.drought_loss_factor`：+12%
- flood\_loss：`country.climate.flood_loss_factor`：+12%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 传感器网络 (`tech.sensor_networks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.sensor_networks` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 11180000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 电子控制 (`tech.electronic_control`)：该科技需要先掌握 「电子控制」。
- 半导体制造 (`tech.semiconductor_manufacturing`)：该科技需要先掌握 「半导体制造」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「半导体制造」（tech.semiconductor\_manufacturing）
  - 满足其一：
    - 已发现信号「电机绕组突破」（breakthrough.motor\_winding）
    - 已发现信号「能源控制突破」（breakthrough.energy\_control）

#### 效果摘要

科学领域研究效率 +8%；制造部门产出 +5%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+8%
- country.output.manufacturing\_factor：`country.output.manufacturing_factor`：+5%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整country.output.manufacturing\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 精准灌溉 (`tech.precision_irrigation`)：该科技需要先掌握 「传感器网络」。
- 智能防御网 (`tech.military.ai_defense_grid`)：该科技需要先掌握 「传感器网络」。

#### 主题路线后继

- 智能防御网 (`tech.military.ai_defense_grid`)：该科技是后续节点「智能防御网」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 精准灌溉 (`tech.precision_irrigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.precision_irrigation` |
| 时代 | 信息时代 (`information`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | production\_system |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 全部路线 | 作物 · 精准 (\`route.crop.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | crop |

#### 硬前置（决定研发资格）

- 水利工程 (`tech.hydraulic_engineering`)：该科技需要先掌握 「水利工程」。
- 传感器网络 (`tech.sensor_networks`)：该科技需要先掌握 「传感器网络」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「传感器网络」（tech.sensor\_networks）
  - 满足其一：
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「水田承载力」（resource.paddy\_land）
    - 已发现信号「河湖水系」（landform.freshwater\_access）

#### 效果摘要

水田作物·旱灾损失 -14%；水田作物·洪灾损失 -14%；商品「稻米」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 自动化稻作农场 (`method_rice_collector_r10`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.paddy_crop.drought_loss_factor`：+14%
- flood\_loss：`country.climate.profile.paddy_crop.flood_loss_factor`：+14%
- 稻米：`country.output.good.rice_grain_factor`：+8%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整rice\_grain（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 含水层管理 (`tech.aquifer_management`)：该科技需要先掌握 「精准灌溉」。
- 自适应灌溉 (`tech.adaptive_irrigation`)：该科技需要先掌握 「精准灌溉」。

#### 主题路线后继

- 自适应灌溉 (`tech.adaptive_irrigation`)：该科技是后续节点「自适应灌溉」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 生物信息学 (`tech.bioinformatics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.bioinformatics` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 3420000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 全部路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 生物技术 (`tech.biotechnology`)：该科技需要先掌握 「生物技术」。
- 信息论 (`tech.information_theory`)：该科技需要先掌握 「信息论」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「生物技术」（tech.biotechnology）
  - 已发现信号「知识产出规模 100000」（development.output.knowledge.100000\_1095d）

#### 效果摘要

农业领域研究效率 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 10 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 计算生物学 (`tech.computational_biology`)：该科技需要先掌握 「生物信息学」。

#### 主题路线后继

- 计算生物学 (`tech.computational_biology`)：该科技是后续节点「计算生物学」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 信息社会 (`tech.information_society`)

### 信息社会 (`tech.information_society`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.information_society` |
| 时代 | 信息时代 (`information`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 11180000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 思考 (`tech.early_knowledge_institution`)：该科技需要先掌握 「思考」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +2.4%；知识部门产出 +21.1%；理念候选数量 +1

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 17 项候选中的任意 7 项：
- 精准农业 (`tech.precision_agriculture`)
- 数字控制 (`tech.digital_control`)
- 数字计算 (`tech.digital_computing`)
- 知识经济 (`tech.knowledge_economy`)
- 精准灌溉 (`tech.precision_irrigation`)
- 半导体制造 (`tech.semiconductor_manufacturing`)
- 卫星观测 (`tech.satellite_observation`)
- 平台协调 (`tech.platform_coordination`)
- 信息论 (`tech.information_theory`)
- 软件工程 (`tech.software_engineering`)
- 网络计算 (`tech.networked_computing`)
- 地理信息系统 (`tech.geographic_information_systems`)
- 数值天气预报 (`tech.numerical_weather_prediction`)
- 生物技术 (`tech.biotechnology`)
- 传感器网络 (`tech.sensor_networks`)
- 自动化物流 (`tech.automated_logistics`)
- 生物信息学 (`tech.bioinformatics`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+2.4%
- knowledge：`country.output.knowledge_factor`：+21.1%
- offer\_choice\_bonus：`country.ideology.offer_choice_bonus`：+100%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整offer\_choice\_bonus。
  - 运行时消费者：`ideology_runtime_offers.cpp:84-85`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 网络中心战 (`tech.military.network_centric`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.network_centric` |
| 时代 | 信息时代 (`information`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 电信 (\`route.institution.telecom\`) |
| 全部路线 | 制度 · 电信 (\`route.institution.telecom\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。
- 机枪 (`tech.military.machine_guns`)：该科技需要先掌握 「机枪」。
- 主战坦克 (`tech.military.main_battle_tanks`)：该科技需要先掌握 「主战坦克」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「网络计算」（tech.networked\_computing）
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）

#### 效果摘要

组织度恢复 +20%；战斗宽度 +15%；犄角之势参数 +12%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- organization\_recovery：`country.military.organization_recovery_factor`：+20%
- frontage：`country.military.frontage_factor`：+15%
- mutual\_support：`country.military.rule.mutual_support`：+12%
  - 效果机制：该科技调整organization\_recovery\_factor。
  - 运行时消费者：`military_core_personnel.cpp:953`
  - 效果机制：该科技调整frontage\_factor。
  - 运行时消费者：`military_core_war.cpp:683`
  - 效果机制：该科技调整mutual\_support。
  - 运行时消费者：`MilitaryCore::evaluate_rules`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 精确制导 (`tech.military.precision_guidance`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.precision_guidance` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 军事 · 火炮 (\`route.military.ordnance\`) |
| 全部路线 | 军事 · 火炮 (\`route.military.ordnance\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「数字控制」。
- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「卫星观测」。
- 现代发射药 (`tech.military.modern_propellants`)：该科技需要先掌握 「现代发射药」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数字控制」（tech.digital\_control）
  - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

解锁物资：制导弹药、导弹发射系统；解锁建筑：制导弹药厂、导弹系统厂；全国部队攻击 +12%；合围参数 +12%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 制导弹药 (`guided_munitions`)；导弹发射系统 (`missile_launchers`)
- **建筑 / 生产方式：** 制导弹药厂 (`guided_munitions_plant`)；导弹系统厂 (`missile_systems_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **制导弹药**（`good`）：`good.guided_munitions` → `production_access` `unlock` `1.0`；`existing_binding`
- **导弹发射系统**（`good`）：`good.missile_launchers` → `production_access` `unlock` `1.0`；`existing_binding`
- **制导弹药厂**（`building`）：`building.guided_munitions_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **导弹系统厂**（`building`）：`building.missile_systems_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+12%
- encirclement：`country.military.rule.encirclement`：+12%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`
  - 效果机制：该科技调整encirclement。
  - 运行时消费者：`military_core_war.cpp:347`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 机器人控制 (`tech.robotic_control`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.robotic_control` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | backbone |
| 锚点类型 | backbone |
| 节点角色 | handling |
| 布局路线 | backbone.tools\_machinery |
| 主要路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 全部路线 | 工艺 · 精准 (\`route.craft.precision\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 伺服机构 (`tech.servomechanism`)：该科技需要先掌握 「伺服机构」。
- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「数字控制」。

#### 发现启发（仅用于揭示）

- 已发现信号「自动化突破」（breakthrough.automation）

#### 效果摘要

「金属工具制造」系列建筑产出 +14.8%；工程领域研究效率 +8%

#### 机会成本

占用信息时代的通用研究预算，延后同代的计算与传感锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- metal\_toolmaking：`country.output.family.metal_toolmaking_factor`：+14.8%
- engineering\_efficiency：`country.research.engineering_efficiency`：+8%
  - 效果机制：该科技调整metal\_toolmaking\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整engineering\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

- 自动化农业 (`tech.automated_agriculture`)：该科技需要先掌握 「机器人控制」。
- 机器人制造 (`tech.robotic_manufacturing`)：该科技需要先掌握 「机器人控制」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 技术纺织品 (`tech.technical_textiles`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.technical_textiles` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.textile\_fibers |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | manufacturing |

#### 硬前置（决定研发资格）

- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该科技需要先掌握 「合成纤维工程」。
- 纺织机械 (`tech.textile_machinery`)：该科技需要先掌握 「纺织机械」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）
  - 已发现信号「海岸」（landform.coast）

#### 效果摘要

商品「衣物」产量 +15%

#### 机会成本

占用信息时代的通用研究预算，延后同代的计算与传感锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- clothing：`country.output.good.clothing_factor`：+15%
  - 效果机制：该科技调整clothing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高分子复合材料 (`tech.polymer_composites`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.polymer_composites` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.petroleum\_materials |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | chemistry |

#### 硬前置（决定研发资格）

- 塑料工程 (`tech.plastics_engineering`)：该科技需要先掌握 「塑料工程」。

#### 发现启发（仅用于揭示）

- 满足其一：
  - 已发现信号「制造产出规模 10000」（development.output.manufacturing.10000\_720d）
  - 已发现信号「稀土」（resource.rare\_earth）

#### 效果摘要

「化工」系列建筑产出 +15.2%；全社会生产投入 -1.3%

#### 机会成本

占用信息时代的通用研究预算，延后同代的计算与传感锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- chemical\_industry：`country.output.family.chemical_industry_factor`：+15.2%
- input：`country.production.input_factor`：+1.3%
  - 效果机制：该科技调整chemical\_industry\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 含水层管理 (`tech.aquifer_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.aquifer_management` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.water\_wind |
| 主要路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 全部路线 | 地理 · 沿海 (\`route.geography.coast\`) |
| 开局能力标签 | 无 |
| 效果配置 | hydraulic |

#### 硬前置（决定研发资格）

- 水利工程 (`tech.hydraulic_engineering`)：该科技需要先掌握 「水利工程」。
- 精准灌溉 (`tech.precision_irrigation`)：该科技需要先掌握 「精准灌溉」。

#### 发现启发（仅用于揭示）

- 已发现信号「流域治理突破」（breakthrough.watershed\_management）

#### 效果摘要

旱灾损失 -15%；旱地承载力耗用 -10%；农业部门产出 +8%

#### 机会成本

占用信息时代的通用研究预算，延后同代的传感与计算锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.drought_loss_factor`：+15%
- use：`country.resource.arable_land.use_factor`：+10%
- agriculture：`country.output.agriculture_factor`：+8%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 稀土分离 (`tech.rare_earth_processing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.rare_earth_processing` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 6210000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | production\_system |
| 布局路线 | branch.nonferrous\_metals |
| 主要路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 全部路线 | 材料 · 合成材料 (\`route.material.materials\`) |
| 开局能力标签 | 无 |
| 效果配置 | metallurgy |

#### 硬前置（决定研发资格）

- 深层地球物理 (`tech.deep_geophysics`)：该科技需要先掌握 「深层地球物理」。
- 工业化学 (`tech.industrial_chemistry`)：该科技需要先掌握 「工业化学」。

#### 发现启发（仅用于揭示）

- 已发现信号「稀土」（resource.rare\_earth）

#### 效果摘要

稀土耗用 -18%；采掘部门产出 +10%；制造部门产出 +8%

#### 机会成本

占用信息时代的通用研究预算，延后同代的半导体与传感锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.rare_earth.use_factor`：+18%
- extractive：`country.output.extractive_factor`：+10%
- manufacturing：`country.output.manufacturing_factor`：+8%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 计算机厂 (`app.computers_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.computers_plant` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 数字计算 (`tech.digital_computing`)：该知识是此产业交汇自动生效的必要条件。
- 塑料工程 (`tech.plastics_engineering`)：该知识是此产业交汇自动生效的必要条件。
- 软件工程 (`tech.software_engineering`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 计算机厂 (`computers_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高地精准块茎农业 (`app.method_highland_precision_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_highland_precision_agriculture` |
| 时代 | 信息时代 (`information`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 高地精准农业 (`tech.highland_precision_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 高地块茎农业 (`tech.highland_tuber_farming`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 高地精准块茎农业 (`method_highland_precision_agriculture`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 导弹系统厂 (`app.missile_systems_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.missile_systems_plant` |
| 时代 | 信息时代 (`information`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 主战坦克 (`tech.military.main_battle_tanks`)：该知识是此产业交汇自动生效的必要条件。
- 精确制导 (`tech.military.precision_guidance`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 导弹系统厂 (`missile_systems_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

<a id="era-11"></a>
## 智能时代

共 23 项研究科技、4 项自动应用，科技研究成本范围 7250000-23740000；时代里程碑：认知自动化 (`tech.cognitive_automation`)。

### 机器学习 (`tech.machine_learning`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.machine_learning` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 人工智能 · 机器学习 (\`route.ai.learning\`) |
| 全部路线 | 人工智能 · 机器学习 (\`route.ai.learning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。
- 信息论 (`tech.information_theory`)：该科技需要先掌握 「信息论」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「网络计算」（tech.networked\_computing）
  - 满足其一：
    - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）
    - 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

解锁物资：先进芯片；解锁建筑：高端芯片厂、智能研究院；研究机构产出 +28%；知识部门产出 +24%；全社会经济产出 +12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 先进芯片 (`advanced_chips`)；科技值 (`technology_points`)
- **建筑 / 生产方式：** 高端芯片厂 (`advanced_chip_fab`)；智能研究院 (`machine_intelligence_institute`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **先进芯片**（`good`）：`good.advanced_chips` → `production_access` `unlock` `1.0`；`existing_binding`
- **科技值**（`good`）：`good.technology_points` → `production_access` `unlock` `1.0`；`existing_binding`
- **高端芯片厂**（`building`）：`building.advanced_chip_fab` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **智能研究院**（`building`）：`building.machine_intelligence_institute` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- institution\_output：`country.research.institution_output_factor`：+28%
- knowledge：`country.output.knowledge_factor`：+24%
- economy\_output：`country.economy_output_factor`：+12%
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「机器学习」。
- 神经网络 (`tech.neural_networks`)：该科技需要先掌握 「机器学习」。
- 人机协作 (`tech.human_machine_collaboration`)：该科技需要先掌握 「机器学习」。
- 计算生物学 (`tech.computational_biology`)：该科技需要先掌握 「机器学习」。
- 算法治理 (`tech.algorithmic_governance`)：该科技需要先掌握 「机器学习」。
- 分布式智能 (`tech.distributed_intelligence`)：该科技需要先掌握 「机器学习」。
- 智能科学代理 (`tech.scientific_agents`)：该科技需要先掌握 「机器学习」。
- 人机共治 (`tech.human_machine_cogovernance`)：该科技需要先掌握 「机器学习」。
- 算法管理 (`tech.algorithmic_management`)：该科技需要先掌握 「机器学习」。
- 认知自动化 (`tech.cognitive_automation`)：该科技需要先掌握 「机器学习」。
- 智能防御网 (`tech.military.ai_defense_grid`)：该科技需要先掌握 「机器学习」。

#### 主题路线后继

- 自主系统 (`tech.autonomous_systems`)：该科技是后续节点「自主系统」的直接前置。
- 神经网络 (`tech.neural_networks`)：该科技是后续节点「神经网络」的直接前置。
- 分布式智能 (`tech.distributed_intelligence`)：该科技是后续节点「分布式智能」的直接前置。
- 智能科学代理 (`tech.scientific_agents`)：该科技是后续节点「智能科学代理」的直接前置。
- 智能防御网 (`tech.military.ai_defense_grid`)：该科技是后续节点「智能防御网」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 自主系统 (`tech.autonomous_systems`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.autonomous_systems` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 全部路线 | 人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「数字控制」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「电机绕组突破」（breakthrough.motor\_winding）
    - 已发现信号「能源控制突破」（breakthrough.energy\_control）

#### 效果摘要

解锁物资：自主系统；解锁建筑：自主控制系统厂

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 自主系统 (`autonomous_systems`)
- **建筑 / 生产方式：** 自主控制系统厂 (`autonomous_systems_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **自主系统**（`good`）：`good.autonomous_systems` → `production_access` `unlock` `1.0`；`existing_binding`
- **自主控制系统厂**（`building`）：`building.autonomous_systems_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

- 自动化农业 (`tech.automated_agriculture`)：该科技需要先掌握 「自主系统」。
- 自主采矿 (`tech.autonomous_mining`)：该科技需要先掌握 「自主系统」。
- 自主物流 (`tech.autonomous_logistics`)：该科技需要先掌握 「自主系统」。
- 自主林业经营 (`tech.autonomous_forestry_operations`)：该科技需要先掌握 「自主系统」。
- 自适应灌溉 (`tech.adaptive_irrigation`)：该科技需要先掌握 「自主系统」。
- 自主劳动协调 (`tech.autonomous_labor_coordination`)：该科技需要先掌握 「自主系统」。
- 自主作战 (`tech.military.autonomous_warfare`)：该科技需要先掌握 「自主系统」。

#### 主题路线后继

- 自主林业经营 (`tech.autonomous_forestry_operations`)：该科技是后续节点「自主林业经营」的直接前置。
- 自主作战 (`tech.military.autonomous_warfare`)：该科技是后续节点「自主作战」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 自动化农业 (`tech.automated_agriculture`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.automated_agriculture` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | backbone |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | backbone.food\_storage |
| 主要路线 | 作物 · 自动化 (\`route.crop.automated\`) |
| 全部路线 | 作物 · 自动化 (\`route.crop.automated\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 精准农业 (`tech.precision_agriculture`)：该科技需要先掌握 「精准农业」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。
- 机器人控制 (`tech.robotic_control`)：该科技需要先掌握 「机器人控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「自主系统」（tech.autonomous\_systems）
  - 满足其一：
    - 已发现信号「连续歉收经验」（weather.repeated\_crop\_failure）
    - 已发现信号「农业就业 1250」（development.employment.agriculture.1250\_720d）

#### 效果摘要

解锁建筑：自动化农场；农业部门产出 +4.4%；旱作作物·旱灾损失 -10%；旱作作物·洪灾损失 -10%；旱作作物·寒害损失 -10%；旱作作物·热害损失 -10%；可控环境生产·热害损失 -12%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 谷物 (`grain`)；蔬菜 (`vegetables`)
- **建筑 / 生产方式：** 自动化农场 (`automated_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 自动化稻作农场 (`method_rice_collector_r10`)

#### 结构化内容效果

- **谷物**（`good`）：`good.grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **蔬菜**（`good`）：`good.vegetables` → `production_access` `unlock` `1.0`；`existing_binding`
- **自动化农场**（`building`）：`building.automated_farm` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- agriculture：`country.output.agriculture_factor`：+4.4%
- drought\_loss：`country.climate.profile.dryland_crop.drought_loss_factor`：+10%
- flood\_loss：`country.climate.profile.dryland_crop.flood_loss_factor`：+10%
- cold\_stress\_loss：`country.climate.profile.dryland_crop.cold_stress_loss_factor`：+10%
- heat\_stress\_loss：`country.climate.profile.dryland_crop.heat_stress_loss_factor`：+10%
- heat\_stress\_loss：`country.climate.profile.controlled_environment.heat_stress_loss_factor`：+12%
  - 效果机制：该科技调整agriculture\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整cold\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 神经网络 (`tech.neural_networks`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.neural_networks` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 人工智能 · 机器学习 (\`route.ai.learning\`) |
| 全部路线 | 人工智能 · 机器学习 (\`route.ai.learning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 已发现信号「知识就业 1250」（development.employment.knowledge.1250\_720d）

#### 效果摘要

科学领域研究效率 +24%；知识部门产出 +18%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 自主控制系统厂 (`autonomous_systems_plant`)

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+24%
- knowledge：`country.output.knowledge_factor`：+18%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整knowledge\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 人机协作 (`tech.human_machine_collaboration`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.human_machine_collaboration` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 全部路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 平台协调 (`tech.platform_coordination`)：该科技需要先掌握 「平台协调」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「制造就业 1250」（development.employment.manufacturing.1250\_720d）
    - 已发现信号「工业组织突破」（breakthrough.industrial\_organization）

#### 效果摘要

商品「家用电器」产量 +6%；商品「金属工具」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 家用电器：`country.output.good.household_appliances_factor`：+6%
- 金属工具：`country.output.good.tools_factor`：+6%
  - 效果机制：该科技调整household\_appliances（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整tools（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 机器人制造 (`tech.robotic_manufacturing`)：该科技需要先掌握 「人机协作」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 机器人制造 (`tech.robotic_manufacturing`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.robotic_manufacturing` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 23740000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | power\_scale |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 全部路线 | 人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 数字控制 (`tech.digital_control`)：该科技需要先掌握 「数字控制」。
- 人机协作 (`tech.human_machine_collaboration`)：该科技需要先掌握 「人机协作」。
- 电化学 (`tech.electrochemistry`)：该科技需要先掌握 「电化学」。
- 机器人控制 (`tech.robotic_control`)：该科技需要先掌握 「机器人控制」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「人机协作」（tech.human\_machine\_collaboration）
  - 满足其一：
    - 已发现信号「电机绕组突破」（breakthrough.motor\_winding）
    - 已发现信号「流水线组织突破」（breakthrough.assembly\_line）

#### 效果摘要

制造部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- country.output.manufacturing\_factor：`country.output.manufacturing_factor`：+5%
  - 效果机制：该科技调整country.output.manufacturing\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 自主采矿 (`tech.autonomous_mining`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.autonomous_mining` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 23740000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.heavy\_industry |
| 主要路线 | 资源 · 矿产 (\`route.resource.minerals\`) |
| 全部路线 | 资源 · 矿产 (\`route.resource.minerals\`)；人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 机械化采矿 (`tech.mechanized_mining`)：该科技需要先掌握 「机械化采矿」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「自主系统」（tech.autonomous\_systems）
  - 满足其一：
    - 已发现信号「采掘就业 6250」（development.employment.extractive.6250\_1095d）
    - 已发现信号「矿井支护突破」（breakthrough.mine\_support）

#### 效果摘要

铁矿耗用 -12%；采掘部门产出 +7.7%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- use：`country.resource.iron_ore.use_factor`：+12%
- extractive：`country.output.extractive_factor`：+7.7%
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 计算生物学 (`tech.computational_biology`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.computational_biology` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.natural\_history |
| 主要路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 全部路线 | 作物 · 生物技术 (\`route.crop.biotechnology\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 生物信息学 (`tech.bioinformatics`)：该科技需要先掌握 「生物信息学」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「野生药草」（bio.medicinal\_herb）
    - 已发现信号「牛」（bio.cattle）
    - 已发现信号「小麦」（bio.wheat）
    - 已发现信号「稻」（bio.rice）

#### 效果摘要

农业领域研究效率 +22%；商品「药材」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- agriculture\_efficiency：`country.research.agriculture_efficiency`：+22%
- 药材：`country.output.good.medicinal_herbs_factor`：+8%
  - 效果机制：该科技调整agriculture\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整medicinal\_herbs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 气候建模 (`tech.climate_modeling`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.climate_modeling` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | handling |
| 布局路线 | branch.geoscience\_gis |
| 主要路线 | 气候 · 建模 (\`route.climate.modeling\`) |
| 全部路线 | 气候 · 建模 (\`route.climate.modeling\`)；气候 · 寒冷 (\`route.climate.cold\`) |
| 开局能力标签 | 无 |
| 效果配置 | observation |

#### 硬前置（决定研发资格）

- 数值天气预报 (`tech.numerical_weather_prediction`)：该科技需要先掌握 「数值天气预报」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「数值天气预报」（tech.numerical\_weather\_prediction）
  - 满足其一：
    - 已发现信号「洪水经验」（weather.major\_flood）
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「热浪经验」（weather.heatwave）
    - 已发现信号「季风经验」（weather.monsoon）

#### 效果摘要

旱灾损失 -12%；洪灾损失 -12%；寒冷损失 -12%；热害损失 -12%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- drought\_loss：`country.climate.drought_loss_factor`：+12%
- flood\_loss：`country.climate.flood_loss_factor`：+12%
- cold\_stress：`country.climate.cold_stress_factor`：+12%
- heat\_stress：`country.climate.heat_stress_factor`：+12%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整cold\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整heat\_stress\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 智能电网 (`tech.smart_grid`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.smart_grid` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.electric\_intelligent\_energy |
| 主要路线 | 能源 · 电力 (\`route.energy.electric\`) |
| 全部路线 | 能源 · 电力 (\`route.energy.electric\`)；人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | energy |

#### 硬前置（决定研发资格）

- 电网 (`tech.electric_grid`)：该科技需要先掌握 「电网」。
- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「网络计算」（tech.networked\_computing）
  - 满足其一：
    - 已发现信号「电气化突破」（breakthrough.electrification）
    - 已发现信号「能源产出规模 10000」（development.output.energy.10000\_720d）

#### 效果摘要

商品「电气设备」产量 +6%；商品「动力引擎」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- 电气设备：`country.output.good.electrical_equipment_factor`：+6%
- 动力引擎：`country.output.good.engines_factor`：+6%
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整engines（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 算法治理 (`tech.algorithmic_governance`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.algorithmic_governance` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 国家治理 (\`route.institution.state\`) |
| 全部路线 | 制度 · 国家治理 (\`route.institution.state\`)；人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。
- 知识经济 (`tech.knowledge_economy`)：该科技需要先掌握 「知识经济」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「知识就业 1250」（development.employment.knowledge.1250\_720d）
    - 已发现信号「人口规模 312500」（development.population.312500\_1095d）

#### 效果摘要

全社会生产投入 -7%；全社会经济产出 +10%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- input：`country.production.input_factor`：+7%
- economy\_output：`country.economy_output_factor`：+10%
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 分布式智能 (`tech.distributed_intelligence`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.distributed_intelligence` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`)；人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）
    - 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

科学领域研究效率 +22%；商品「电子元件」产量 +6%；商品「通信与广播设备」产量 +6%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+22%
- 电子元件：`country.output.good.electronic_components_factor`：+6%
- 通信与广播设备：`country.output.good.radio_equipment_factor`：+6%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整electronic\_components（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`
  - 效果机制：该科技调整radio\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

- 认知自动化 (`tech.cognitive_automation`)：该科技需要先掌握 「分布式智能」。

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 自主物流 (`tech.autonomous_logistics`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.autonomous_logistics` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.maritime\_logistics |
| 主要路线 | 制度 · 网络 (\`route.institution.network\`) |
| 全部路线 | 制度 · 网络 (\`route.institution.network\`)；人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 自动化物流 (`tech.automated_logistics`)：该科技需要先掌握 「自动化物流」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「自主系统」（tech.autonomous\_systems）
  - 已发现信号「累计贸易量 10000」（development.trade.quantity\_10000）

#### 效果摘要

国内贸易容量 +40%；贸易速度 +32%；全社会生产投入 -8%；商品「远洋船舶」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- capacity：`country.trade.capacity_factor`：+40%
- speed：`country.trade.speed_factor`：+32%
- input：`country.production.input_factor`：+8%
- 远洋船舶：`country.output.good.oceanic_vessels_factor`：+8%
  - 效果机制：该科技调整capacity\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整speed\_factor。
  - 运行时消费者：`NativeEconomyRuntime::capture_country_epoch`
  - 效果机制：该科技调整input\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_production_input_quantity`
  - 效果机制：该科技调整oceanic\_vessels（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 智能科学代理 (`tech.scientific_agents`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.scientific_agents` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 人工智能 · 机器学习 (\`route.ai.learning\`) |
| 全部路线 | 人工智能 · 机器学习 (\`route.ai.learning\`) |
| 开局能力标签 | 无 |
| 效果配置 | research |

#### 硬前置（决定研发资格）

- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。
- 开放科学网络 (`tech.open_science_networks`)：该科技需要先掌握 「开放科学网络」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「知识就业 1250」（development.employment.knowledge.1250\_720d）
    - 已发现信号「知识产出规模 10000」（development.output.knowledge.10000\_720d）

#### 效果摘要

科学领域研究效率 +26%；研究机构产出 +22%；商品「电气设备」产量 +8%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- science\_efficiency：`country.research.science_efficiency`：+26%
- institution\_output：`country.research.institution_output_factor`：+22%
- 电气设备：`country.output.good.electrical_equipment_factor`：+8%
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整institution\_output\_factor。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整electrical\_equipment（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自主林业经营 (`tech.autonomous_forestry_operations`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.autonomous_forestry_operations` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | applied\_method |
| 布局路线 | branch.computation\_control |
| 主要路线 | 人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 全部路线 | 人工智能 · 自主系统 (\`route.ai.autonomy\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。
- 卫星观测 (`tech.satellite_observation`)：该科技需要先掌握 「卫星观测」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「自主系统」（tech.autonomous\_systems）
  - 满足其一：
    - 已发现信号「森林」（landform.forest）
    - 已发现信号「针叶林」（landform.conifer\_forest）
    - 已发现信号「木材」（resource.timber）

#### 效果摘要

木材管护再生 +28%；木材耗用 -15%；采掘部门产出 +14%；商品「原木」产量 +8%

#### 机会成本

多条知识路线汇合为一个可见应用节点，避免建筑条件隐式叠加。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- managed\_generation：`country.resource.timber.managed_generation_factor`：+28%
- use：`country.resource.timber.use_factor`：+15%
- extractive：`country.output.extractive_factor`：+14%
- 原木：`country.output.good.logs_factor`：+8%
  - 效果机制：该科技调整managed\_generation\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_managed_resource_generation`
  - 效果机制：该科技调整use\_factor。
  - 运行时消费者：`NativeEconomyRuntime::effective_resource_use_quantity`
  - 效果机制：该科技调整extractive\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整logs（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::effective_building_output_quantity`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 人机共治 (`tech.human_machine_cogovernance`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.human_machine_cogovernance` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | era\_candidate |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 全部路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 知识经济 (`tech.knowledge_economy`)：该科技需要先掌握 「知识经济」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 满足其一：
    - 已发现信号「知识就业 1250」（development.employment.knowledge.1250\_720d）
    - 已发现信号「人口规模 312500」（development.population.312500\_1095d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 算法管理 (`tech.algorithmic_management`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.algorithmic_management` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 23740000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 全部路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 网络计算 (`tech.networked_computing`)：该科技需要先掌握 「网络计算」。
- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 已发现信号「活跃产业规模 32」（development.buildings.active\_32\_720d）

#### 效果摘要

制造部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- country.output.manufacturing\_factor：`country.output.manufacturing_factor`：+5%
  - 效果机制：该科技调整country.output.manufacturing\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

- 自主劳动协调 (`tech.autonomous_labor_coordination`)：该科技需要先掌握 「算法管理」。

#### 主题路线后继

- 自主劳动协调 (`tech.autonomous_labor_coordination`)：该科技是后续节点「自主劳动协调」的直接前置。

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 自适应灌溉 (`tech.adaptive_irrigation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.adaptive_irrigation` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 农业 (`agriculture`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | power\_scale |
| 布局路线 | branch.rice\_irrigation |
| 主要路线 | 作物 · 自动化 (\`route.crop.automated\`) |
| 全部路线 | 作物 · 自动化 (\`route.crop.automated\`) |
| 开局能力标签 | 无 |
| 效果配置 | automation |

#### 硬前置（决定研发资格）

- 精准灌溉 (`tech.precision_irrigation`)：该科技需要先掌握 「精准灌溉」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「自主系统」（tech.autonomous\_systems）
  - 满足其一：
    - 已发现信号「干旱经验」（weather.drought）
    - 已发现信号「洪水经验」（weather.major\_flood）
    - 已发现信号「水田承载力」（resource.paddy\_land）

#### 效果摘要

解锁建筑：自动化稻作农场；水田作物·旱灾损失 -20%；水田作物·洪灾损失 -20%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 稻米 (`rice_grain`)
- **建筑 / 生产方式：** 自动化稻作农场 (`method_rice_collector_r10`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **稻米**（`good`）：`good.rice_grain` → `production_access` `unlock` `1.0`；`existing_binding`
- **自动化稻作农场**（`building`）：`building.method_rice_collector_r10` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- drought\_loss：`country.climate.profile.paddy_crop.drought_loss_factor`：+20%
- flood\_loss：`country.climate.profile.paddy_crop.flood_loss_factor`：+20%
  - 效果机制：该科技调整drought\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`
  - 效果机制：该科技调整flood\_loss\_factor。
  - 运行时消费者：`NativeEconomyRuntime::production_climate_capacity_q16`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 知识合作社 (`tech.knowledge_cooperatives`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.knowledge_cooperatives` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 制度 · 知识 (\`route.institution.knowledge\`) |
| 全部路线 | 制度 · 知识 (\`route.institution.knowledge\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 开放科学网络 (`tech.open_science_networks`)：该科技需要先掌握 「开放科学网络」。
- 知识经济 (`tech.knowledge_economy`)：该科技需要先掌握 「知识经济」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「开放科学网络」（tech.open\_science\_networks）
  - 已发现信号「知识就业 1250」（development.employment.knowledge.1250\_720d）

#### 效果摘要

社会领域研究效率 +9.2%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- society\_efficiency：`country.research.society_efficiency`：+9.2%
  - 效果机制：该科技调整society\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 自主劳动协调 (`tech.autonomous_labor_coordination`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.autonomous_labor_coordination` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 23740000 科技点（`technology_points`） |
| 节点标记 | 时代关键 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | institution |
| 布局路线 | branch.labor\_management |
| 主要路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 全部路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 开局能力标签 | 无 |
| 效果配置 | organization |

#### 硬前置（决定研发资格）

- 算法管理 (`tech.algorithmic_management`)：该科技需要先掌握 「算法管理」。
- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「算法管理」（tech.algorithmic\_management）
  - 满足其一：
    - 已发现信号「制造就业 1250」（development.employment.manufacturing.1250\_720d）
    - 已发现信号「工业组织突破」（breakthrough.industrial\_organization）

#### 效果摘要

全社会经济产出 +16%；制造部门产出 +20%；全国建设耗时 -15%；农业部门产出 +5%

#### 机会成本

转入该路线需补齐历史锚点；时代 11 后的生产方式依赖专用资本、岗位或地理条件

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+16%
- manufacturing：`country.output.manufacturing_factor`：+20%
- time：`country.construction.time_factor`：+15%
- country.output.agriculture\_factor：`country.output.agriculture_factor`：+5%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整manufacturing\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整time\_factor。
  - 运行时消费者：`economy_runtime_building_construction.cpp:398-399`
  - 效果机制：该科技调整country.output.agriculture\_factor（精简冗余建筑后保留科技加成）。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

- 认知自动化 (`tech.cognitive_automation`)

### 认知自动化 (`tech.cognitive_automation`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.cognitive_automation` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 社会 (`society`) |
| 研究成本 | 23740000 科技点（`technology_points`） |
| 节点标记 | 时代里程碑 |
| 网络角色 | backbone |
| 锚点类型 | milestone |
| 节点角色 | milestone |
| 布局路线 | backbone.institutions\_exchange |
| 主要路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 全部路线 | 人工智能 · 人机协作 (\`route.ai.collaboration\`) |
| 开局能力标签 | 无 |
| 效果配置 | milestone |

#### 硬前置（决定研发资格）

- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。
- 分布式智能 (`tech.distributed_intelligence`)：该科技需要先掌握 「分布式智能」。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

时代晋升效果：全社会经济产出 +2.4%；科学领域研究效率 +20%；理念理解速度 +8%

#### 机会成本

占用通用研究预算，延后同代专业路线锚点

#### 里程碑候选

需要完成下列 17 项候选中的任意 7 项：
- 自动化农业 (`tech.automated_agriculture`)
- 自主系统 (`tech.autonomous_systems`)
- 机器学习 (`tech.machine_learning`)
- 人机共治 (`tech.human_machine_cogovernance`)
- 机器人制造 (`tech.robotic_manufacturing`)
- 气候建模 (`tech.climate_modeling`)
- 算法治理 (`tech.algorithmic_governance`)
- 神经网络 (`tech.neural_networks`)
- 自主采矿 (`tech.autonomous_mining`)
- 智能电网 (`tech.smart_grid`)
- 自适应灌溉 (`tech.adaptive_irrigation`)
- 分布式智能 (`tech.distributed_intelligence`)
- 自主劳动协调 (`tech.autonomous_labor_coordination`)
- 知识合作社 (`tech.knowledge_cooperatives`)
- 算法管理 (`tech.algorithmic_management`)
- 自主物流 (`tech.autonomous_logistics`)
- 人机协作 (`tech.human_machine_collaboration`)

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 无
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

- economy\_output：`country.economy_output_factor`：+2.4%
- science\_efficiency：`country.research.science_efficiency`：+20%
- understanding\_gain：`country.ideology.understanding_gain_factor`：+8%
  - 效果机制：该科技调整economy\_output\_factor。
  - 运行时消费者：`NativeEconomyRuntime::refresh_building_modifier_factors`
  - 效果机制：该科技调整science\_efficiency。
  - 运行时消费者：`country_runtime_research.cpp:626-631`
  - 效果机制：该科技调整understanding\_gain\_factor。
  - 运行时消费者：`ideology_runtime_daily.cpp:146-148`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自主作战 (`tech.military.autonomous_warfare`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.autonomous_warfare` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 研究成本 | 13190000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 全部路线 | 军事 · 载具 (\`route.military.vehicles\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 自主系统 (`tech.autonomous_systems`)：该科技需要先掌握 「自主系统」。
- 合成纤维工程 (`tech.synthetic_fiber_engineering`)：该科技需要先掌握 「合成纤维工程」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「自主系统」（tech.autonomous\_systems）
  - 已发现信号「数字控制突破」（breakthrough.digital\_control）

#### 效果摘要

解锁物资：作战无人机、智能单兵武器；解锁建筑：无人机工厂、智能单兵武器厂；全国部队攻击 +10%；背水一战参数 +12%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 作战无人机 (`combat_drones`)；智能单兵武器 (`smart_rifles`)
- **建筑 / 生产方式：** 无人机工厂 (`drone_factory`)；智能单兵武器厂 (`smart_arms_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **作战无人机**（`good`）：`good.combat_drones` → `production_access` `unlock` `1.0`；`existing_binding`
- **智能单兵武器**（`good`）：`good.smart_rifles` → `production_access` `unlock` `1.0`；`existing_binding`
- **无人机工厂**（`building`）：`building.drone_factory` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`
- **智能单兵武器厂**（`building`）：`building.smart_arms_plant` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- attack：`country.military.attack_factor`：+10%
- last\_stand：`country.military.rule.last_stand`：+12%
  - 效果机制：该科技调整attack\_factor。
  - 运行时消费者：`military_core_war.cpp:655`
  - 效果机制：该科技调整last\_stand。
  - 运行时消费者：`military_core_war.cpp:328`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 智能防御网 (`tech.military.ai_defense_grid`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `tech.military.ai_defense_grid` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 研究成本 | 7250000 科技点（`technology_points`） |
| 节点标记 | 无 |
| 网络角色 | branch |
| 锚点类型 | branch |
| 节点角色 | handling |
| 布局路线 | branch.computation\_control |
| 主要路线 | 制度 · 国防 (\`route.institution.defense\`) |
| 全部路线 | 制度 · 国防 (\`route.institution.defense\`) |
| 开局能力标签 | 无 |
| 效果配置 | military |

#### 硬前置（决定研发资格）

- 机器学习 (`tech.machine_learning`)：该科技需要先掌握 「机器学习」。
- 传感器网络 (`tech.sensor_networks`)：该科技需要先掌握 「传感器网络」。

#### 发现启发（仅用于揭示）

- 全部满足：
  - 已完成科技「机器学习」（tech.machine\_learning）
  - 已发现信号「自动化突破」（breakthrough.automation）

#### 效果摘要

解锁建筑：加固防御网；全国部队防御 +10%；本土作战参数 +12%

#### 机会成本

转入军事分支需补齐历史锚点；装备与官营建筑依赖专用资本、岗位或矿产条件。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 加固防御网 (`hardened_defense_network`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

- **加固防御网**（`building`）：`building.hardened_defense_network` → `construction_and_production_access` `unlock` `1.0`；`existing_binding`

#### 永久 Modifier 条款

- defense：`country.military.defense_factor`：+10%
- home\_ground：`country.military.rule.home_ground`：+12%
  - 效果机制：该科技调整defense\_factor。
  - 运行时消费者：`military_core_war.cpp:659`
  - 效果机制：该科技调整home\_ground。
  - 运行时消费者：`military_core_war.cpp:355`

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 高端芯片厂 (`app.advanced_chip_fab`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.advanced_chip_fab` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 科学 (`science`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 工业化学 (`tech.industrial_chemistry`)：该知识是此产业交汇自动生效的必要条件。
- 机器学习 (`tech.machine_learning`)：该知识是此产业交汇自动生效的必要条件。
- 特种合金 (`tech.specialty_alloys`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 高端芯片厂 (`advanced_chip_fab`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自动化农场 (`app.automated_farm`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.automated_farm` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 自动化农业 (`tech.automated_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 雨养田体系 (`tech.rainfed_field_system`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 自动化农场 (`automated_farm`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自主控制系统厂 (`app.autonomous_systems_plant`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.autonomous_systems_plant` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 工程 (`engineering`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 先进冶金 (`tech.advanced_metallurgy`)：该知识是此产业交汇自动生效的必要条件。
- 自主系统 (`tech.autonomous_systems`)：该知识是此产业交汇自动生效的必要条件。
- 神经网络 (`tech.neural_networks`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 自主控制系统厂 (`autonomous_systems_plant`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无

### 自动化稻作农场 (`app.method_rice_collector_r10`)

| 字段 | 内容 |
| --- | --- |
| 稳定 ID | `app.method_rice_collector_r10` |
| 时代 | 智能时代 (`intelligent`) |
| 领域 | 农业 (`agriculture`) |
| 生效方式 | 所需科技全部完成后立即自动应用；无研究成本、队列或进度 |
| 节点标记 | 零成本自动应用 |
| 网络角色 | application |
| 锚点类型 | application\_intersection |
| 节点角色 | automatic\_application |
| 布局路线 | 无 |
| 主要路线 | 无 |
| 全部路线 | 无 |
| 开局能力标签 | 无 |
| 效果配置 | 无 |

#### 所需科技（ALL，决定自动应用）

- 自适应灌溉 (`tech.adaptive_irrigation`)：该知识是此产业交汇自动生效的必要条件。
- 自动化农业 (`tech.automated_agriculture`)：该知识是此产业交汇自动生效的必要条件。
- 精准灌溉 (`tech.precision_irrigation`)：该知识是此产业交汇自动生效的必要条件。
- 水田稻作 (`tech.rice_paddy_cultivation`)：该知识是此产业交汇自动生效的必要条件。

#### 发现启发（仅用于揭示）

无

#### 效果摘要

全部所需科技完成后自动应用；不进入研究队列、进度、Modifier 或存档。

#### 机会成本

无需研究点。

#### 内容解锁

- **物资：** 无
- **建筑 / 生产方式：** 自动化稻作农场 (`method_rice_collector_r10`)
- **自然资源：** 无
- **作为 ALL 支撑条件参与的建筑 / 生产方式：** 无

#### 结构化内容效果

无

#### 永久 Modifier 条款

无

#### 被以下科技作为硬前置

无

#### 主题路线后继

无

#### 跨领域应用

无

#### 作为候选参与的里程碑

无
