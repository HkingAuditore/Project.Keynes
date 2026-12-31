# 科技与时代系统 · 专项开发约束

> 所属域：[docs/systems/technology/README.md](README.md) ｜ 总索引：[docs/architecture/feature-guides.md](../../architecture/feature-guides.md)
> 只在改到本域对应功能时阅读；跨模块通用规则见 [development-guide.md](../../architecture/development-guide.md)。

## 地方议会与时代门槛

地方议会在晋升王国时代时解锁。政体目录的 `required_era_id` 供界面显示，`required_technology_id` 对应晋升授予的 `tech.kingdom_administration`，用于后台校验。晋升人口与建筑要求由 `EraAdvancementCatalog` 的全国基数和每格增量共同决定，后台与界面共用该目录。
每节写该功能的数据归属、不能破坏的约束和必跑的验证入口。新增专项约束写在这里，不写进通用开发指南。

## 时代晋升

「织造饮油」的布料、酒饮、食用油分别保留纤维、发酵、畜牧发展路径。改动时用
`tests/technology/agrarian_research_routes_test.gd` 核对实际研究资格和间接硬前置，防止三者重新共用粮食驯化门槛。
开局与读档按真实生产许可编译候选商品的科技索引，后台按国家已掌握位发布 `production_knowledge`。
它只说明商品生产知识，不能据此推断建筑是否开工或市场是否有货。无此字段时界面不诊断短缺原因。
研究线索沿用科技详情的匿名条件，按商品或建筑检索时优先匹配解锁项。交互检查见
`tests/technology/agrarian_guidance_test.gd`。

- 时代晋升规则统一放在 `EraAdvancementCatalog`：科技 45% 必达（`TECH_COMPLETION_RATIO`，2026-11-19 由 60% 下调），人口/已落成建筑/本时代贸易三选二；经济门槛为目标时代基数加每地块要求。物资篮子按时代倍率放大，筹备基数与逐格量相加。`EraAdvancementService` 仅在开始时冻结物资订单，原生采购与 Country 原子消耗保持既有路径；条件投影运行 `tests/game/module_projection_boundaries_test.gd`，玩家界面运行 `tests/game/player_country_ui_smoke_test.gd`。已启动订单（含旧存档）沿用保存的冻结数量。

## 科技详情栏效果优先级

详情卡的 `DetailBlock` 顺序固定为：摘要 →【掌握后效果】→ 进度条 → 事实条（时代/领域/研究成本/
路线）→【研究条件】→ 前置 → 后继 → 应用 → 按钮。效果块必须排在进度条、事实条和条件区之前：
后期科技的条件区能顶到十几行（时代门槛 + 每条前置 + 每条研究路线），效果被推到滚动之外就是
玩家说的「压在后面」。摘要行保留作「一眼扫完」的合并行，但它和逐条效果必须走
`technology_network_presentation` 同一个格式化口径（`modifier_delta_fraction`：认 `operation`
乘算、`_bp` 基点量纲、`_add` 绝对加量），详情卡不许自己再写一份 `value * 100`——那样会与摘要行
自相矛盾（例如地主「+40000%」、训练时长「+90%」）。定向回归
`tests/technology/technology_detail_card_effect_priority_test.gd` 与
`tests/technology/technology_effect_text_units_test.gd`。

科技卡片从公开目录读取按结构化效果生成的摘要。摘要和详情共用中文名称解析，商品、建筑、职业
和资源名称取自内容目录，地理产出效果同时标明适用地理与产业。

## 科技前置

科技前置修改只写 `data/technology/technology_network.json`，同步知识基础、前置理由和静态连线；
开局赠送的生存技能除外，正式研究须依赖早期知识机构。资源或发展信号不能绕过这一基础，
也不能替代取样工具、用火、窑烧、繁育等不可替代知识；新增硬边后保留原有时代与稳定 ID，
只按真实前置做最小拓扑重排，不能以时代标签充当普通科技的统一研究锁。
运行 `tests/technology/technology_knowledge_foundation_test.gd` 验证铁矿辨识、露头煤辨识和市场制度的
锁定及入队；权威与内容身份规则见 [科技运行时](../cpp-dots-runtime/technology-tree-runtime.md)。
全树知识闭包、静态连线及玉米实践领域回归运行
`python tools/technology_tree/test_prerequisite_foundations.py`。

## 通用农业与作物知识

机械化农业需要农业改良、机床和互换零件。机械脱粒继承机械化农业，梯田机械化还需要高地块茎农业提供梯田知识。通用农业机械的研究路线应允许无块茎、无水稻的内陆文明继续发展。

机械化农场和自动化农场分别以对应机械技术为直接许可，另由建筑的 `required_technology_tags` 要求雨养田体系。水稻和块茎专用设施各自保留作物栽培要求。更新建筑许可时同步检查 `technology_network.json` 的应用交汇、`wave_a_unlock_integrity.py` 的作物知识规则和 `wave_b_prerequisites.py` 的通用前置。

纤维捻制沿用植物或动物材料路线，家庭纺织坊和蒸汽纺织厂单独要求野生韧皮采集。汽车厂单独要求天然橡胶加工。内燃机与合成材料的研究在缺棉地区仍须可达。内陆文明须能发展河运、精密仪器与标准集装箱，畜种改良可从畜群管理和农艺交换进入。

`python -m unittest discover -s tools/technology_tree` 在去除地域观察与接触信号后检查科技、建筑许可、建材和生产依赖，并通过重新加入梯田、佃作水田前置复现旧版阻塞。该检查假设其余经营信号均可获得。运行 `tests/technology/technology_unlock_closure_audit_test.gd -- --effective` 核对编译目录的生产依赖。

## 科技内容节奏审计（2026-11-08）

新建或再平衡科技解锁前，先阅读 `docs/architecture/design.md` 和本指南，明确目录仍归 `technology_network.json`、建筑/物资/自然资源仍归各自 Profile，科技路线只负责研究资格，建筑完整门槛由直接科技与 `required_technology_tags` 合并而成。不要以应用交汇卡、目录标注时代或软投入伪造硬解锁。

全量审计使用 `Project/project-keynes/tools/technology_tree/rebalance_content_pacing.py`，审查416个稳定科技ID与459建筑、167物资、31自然资源的绑定和理论生产闭包；完整逐项决策及变化前后时代计数见 `Project/project-keynes/tools/technology_tree/technology_content_pacing_audit.md` 与 `content_pacing_revision.json`。本轮石器/农耕研究从75/67调整到56/51，王国/帝国为57/43；没有加入运行时时代锁或新的运行时信号。

核查顺序：Godot `build_technology_network_authoring.gd` 规范化；`run_content_pacing_checks.py` 串行运行 design、binding、closure、construction、industry、catalog、research、activation、application 测试；运行离线9个负例测试；成功后用 `--refresh-manifest` 刷新稳定目录指纹，生成并 `--check` 科技树报告。每次修改科技绑定后都重做全量闭包；逐时代同代假设不足以证明直接先修祖先可达。

## 宏观经济就地调控、智能左图右卷与科技禀赋罗盘

- **智能半屏停靠（`CountryDockRoutes` / `CountryPanel` / `GameHudLayout`）**：`CountryPanel` 默认全屏打开，仅在玩家点击「定位 / 地图分布 / 设治」或主动点击顶栏「对照地图」按钮时进入右侧半屏停靠（`set_docked(true)`）。空间强关联工作区（`economy`、`military`、`diplomacy`、`politics` 的 `ideology` 与 `districts` 页签）提供手动停靠并在跨页切换时保留停靠态；宽幅非空间画布（`technology`、`politics` 的 `regime` 页签）隐藏手动停靠按钮并在切入时自动归还全屏（科技详情卡点击「地图对照」时仍允许临时停靠高亮目标地块）。`GameHudLayout.map_safe_area()` 在停靠期收缩右边界至 `CountryPanel.docked_offset_left()` 左侧；自动联动图层（`ADMIN_DISTRICTS` / `SATISFACTION` / `CELL_GDP`）严禁覆盖玩家手动开启的地图叠加层，并在退出停靠或关窗时干净还原。
- **经济卷宗就地调控与单格税档去噪（`DossierInlinePolicy` / `IndustryPage` / `MarketPage`）**：产业章与市场章详情卡直接内嵌当前卷宗范围（全国或指定行政区划）的单项税补步进（`-5% / 免税 / +5% / 恢复默认`，负税率即为财政补贴），统一经 `PlayerController.request_command` 提交全国或区划级覆写命令；产业章「选址营造」必须保持「首次点击检索报价并在地图高亮可建格 → 二次点击确认下单 `COMMAND_CONSTRUCTION_BUILD`」的两步确认契约，严禁单次点击静默动用国库。`InspectorPanel` 的 `population / market / buildings` 页签底部不再渲染单格默认税档（`_page_tax_editors` 为空），仅在对象详情 `operations` 子页保留单项精细税档。
- **科技领土禀赋匹配与累计乘数罗盘（`TechnologySpecializationCompass`）**：纯只读消费 `MapData`（`country_slot_arr`、`terrain_arr`、`landform_arr`、`has_river_arr`、`res_*_reserve_arr`）与已提交 `technology_states`，严禁在 UI 层改写任何科技或修正器权威状态。无地理/资源专长的通用科技不得伪造 `0 格` 标签；具备地理/气候/资源专长的科技须精确区分本国领土与外国领土（`marine_fish` 与近岸航道仅计入本国沿海陆格或相邻近岸水格），0 格匹配时禁用地图跳转并明确提示无契合领土。
- **必跑验证**：`tests/ui/macro_ergonomics_ui_test.gd`、`tests/ui/admin_district_ui_flow_test.gd`、`tests/ui/inspector_tax_interaction_test.gd`、`tests/ui/tax_control_optimization_test.gd`、`tools/ci/check_size_ratchet.py`、`tools/ci/check_script_native_access.py`、`tools/ci/check_module_map.py`。

## 科技条件与卷宗返回

- 详情页按科技目录中的条件树显示发现、时代、硬前置与任选路线。分组计数以直接子项为单位。带发展成就的路线不重复展示可能遗漏门槛的摘要。商品以千分之一为内部单位，占比按 Q16 转换。连续与累计使用各自的进度文案，发布数据未到时不代填零。
- 研究状态 0、1 继续遵循 TechnologyTreeView 的匿名规则。条件涉及的物资和建筑须已有可公开的科技绑定才能提供入口。市场或产业页没有该对象的经营行时，使用目录资料，不能自动选中其他物资或建筑，也不能编造价格或库存。
- TechnologyWorkspace 保留现有节点。technology_dossier_return.gd 只保存阅读位置，复用国家页的章节切换。商品进入产业链再进入建筑时沿用最初来源，返回时显示新发布的进度。关闭、切换无关章节或重置世界时清除来源。

## 科技收益预览与五类减免

- 后台按同一发布日的 Country 与 Modifier 计算预览。已挂载的科技定义只计一次。前台通过研究快照的 `technology_previews` 读取按科技索引和属性键分组的当前值、掌握后值、科技累计值、掌握后科技累计值、限幅状态。主行使用含政策等来源的实际值，展开行只计科技。没有同日数据时不推测。
- 全国生产投入、科研成本、建造成本、工期、基础死亡率分别累计科技权重 S。科技减免为 (1−L)×S/(1+S)，L 依次为 0.80、0.65、0.40、0.40、0.3333。权重来自 `reduction_weight`，目录按 2⁻²⁴ 量化，`value` 表示参考预算。其他来源按原规则进入属性结算。晋升时代本身不发放上述减免。
- 生产投入按全国、建筑升级族和实际原料分别结算后叠乘。族与原料内部线性加算，下限分别为 0.70 和 0.50。报价、生产、预留和资金估算都要传递建筑类型。不得在乘积上重复套全国下限。
- 首轮试验固定 2986a103f 的解锁和前置。全收集目标及负例见 `tools/technology_tree/check_reduction_curves.py` 和同目录测试。真实开局路径仍须单独模拟。按新开局验收。
- 预烘经济、科技两份列都必须包含当前版本的 `technology_reduction_schema`。即使导出版跳过源指纹检查，也须在安装任何列之前拒绝旧版或混搭快照并回退源编译。`technology_reduction_catalog_test.gd` 检查缺失、混搭、非法权重、循环发现条件和各起始科技下的编译条件可达性。测试可通过 `-- <旧版科技 JSON 路径>` 追加真实旧目录。
