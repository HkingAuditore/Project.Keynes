# 科技树 DAG 与经济内容强约束审计报告（M1）

- 科技总数：465 | 建筑总数：191 | 商品总数：98
- **R1a 效果修饰未解锁商品**：0 条（涉及 0 个科技）
- **R1b 效果修饰未解锁建筑**：0 条（涉及 0 个科技）
- **R1c 农耕代+农业部门加成无农田前置**：0 条
- **R2 建材槽无已解锁保底候选**：1 条（涉及 1 座建筑）
- **R3 投入/产出/资源未在硬祖先解锁**：2 条（涉及 1 座建筑）
- **R4 隐形 required_technology_tags 未入 DAG**：2 条（涉及 2 座建筑）
- **R5 前置建筑解锁科技未入 DAG**：2 条（涉及 2 座建筑）

## R1a 效果修饰未解锁商品（0）


## R1b 效果修饰未解锁建筑（0）


## R1c 农耕代+农业部门加成无农田前置（0）


## R2 建材槽无已解锁保底候选（1）

- [agrarian] `cottage_weaving`(家庭纺织坊) 解锁 `tech.hand_spinning`：建材 `tools`(类:`tools`) 候选 ['copper_tools', 'tools'] 均不在祖先中

## R3 投入/产出/资源未在硬祖先解锁（2）

- [agrarian] `subsistence_farm`(自给农庄) 解锁 `tech.rainfed_field_system`：output `grain`(类:``) 候选 ['grain'] 均不在祖先中
- [agrarian] `subsistence_farm`(自给农庄) 解锁 `tech.rainfed_field_system`：output `vegetables`(类:``) 候选 ['vegetables'] 均不在祖先中

## R4 隐形 required_technology_tags 未入 DAG（2）

- [agrarian] `medicinal_herb_garden`(药草园) 解锁 `tech.seed_selection`：隐形要求 `tech.rainfed_field_system`
- [atomic] `detergent_plant`(现代清洁用品厂) 解锁 `tech.petrochemical_industry`：隐形要求 `tech.plastics_engineering`

## R5 前置建筑解锁科技未入 DAG（2）

- [stone] `hide_scraping_shelter`(生皮刮制棚) 解锁 `tech.hide_scraping`：前置建筑 `bast_wrap_shelter`(需 ['tech.fiber_twisting']) 不在祖先中
- [agrarian] `cottage_weaving`(家庭纺织坊) 解锁 `tech.hand_spinning`：前置建筑 `household_weaving_shelter`(需 ['tech.household_production']) 不在祖先中
