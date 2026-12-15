# 建造窗口（地块左侧书签页耳直达 → 紧凑双栏建造目录）

在拥有国库建造权（`treasury_construction`）的政体下，选中本国领土后，地块档案左下边缘会自然伸出一枚与档案宣纸/铜边一体相连的**书签页耳钮「建造」**（`BuildDock`，图标 `hud.action.build`，桌面另配快捷键 **`B`**；悬停/展开时微微向左抽出，展开态切换为深胭脂红书签色）。
点击即可在右栏左侧展开一张紧凑的**建造目录**（双栏总宽 `736–788px`，右栏收窄至 `340px`，最大化保留左侧地图视野）：
按产业部门浏览本格可以建造的建筑、每一项的建造成本、本地已有/在建座数、主产出本地物价偏离，以及「现在能不能建」。

有国库建造权时，「经济 → 建筑」分段内**不再保留**旧式「建造新建筑 → 选择项目」重复入口纸笺。
无国库建造权政体（如地方议会、古典自由主义）下，左侧「建造」书签自动隐去不留灰死按钮；
「经济 → 建筑」分段中则显示「民间自主建造」体制引导卡（一键跳营业税与体制页），国防官营建筑仍由地块「军事」页签建造。

它是外挂在地块档案上的窗口，与对象详情、家族档案、军务档案共用同一个
`InspectorPanel`（`UIRoot/PanelLayer/RightPanel`），因此共享页头语法、
双栏对照、开合动效与 ESC 关闭。

```
本国地块档案左侧「建造」书签页耳（BuildDock） / 快捷键 B
  → InspectorPanel.toggle_building_workspace()
     → 发出 construction_page_requested(sector, search, sort, offset=0)
     → GameUIManager._on_construction_page_requested()
     → CellInspectorViewModel.build_construction_model(cell, sector, search, sort, offset)
        ├ 建筑快照（同格同日 memo）
        ├ EconomyFacade.construction_type_columns()     部门 / 工期 / 成熟度档
        ├ EconomyFacade.construction_candidates(...)    部门 + 科技 + 搜索过滤（不分页）
        ├ EconomyFacade.construction_quotes(...)        整部门一次报价（国库/市场/现金）
        ├ 排序（可建优先 → 推荐/造价/最新）→ 切一页
        ├ EconomyFacade.market_cell_snapshot()          本地现货、短缺与价格偏离
        └ ConstructionContext                           行内已有/在建数、主产出物价信号与悬停市价/人力补注
     → BuildingWorkspace.set_model(model)
  → 点行内「建造」：construction_requested → PlayerController.request_command("construction.build")
     → 次日结算 → construction_command_settled → 强制刷新窗口
```

## 1. 面板行为

| 事件 | 结果 |
| --- | --- |
| 点左侧「建造」书签页耳 / 按 `B` | 面板调整到紧凑双栏宽 `clamp(视口×0.50, 736, 788)`（右栏档案收窄至 `340px`），显示建造目录；首次打开由 VM 选默认部门，后续沿用上次部门与排序 |
| 建造目录打开时切换右栏页签 / 经济分段 | **不关闭建造目录**；宽屏下右栏列表自动收进右栏正文列，玩家可一边查阅总览图表、自然资源、人口、市场物价与已有建筑，一边在左栏下单建造；关闭建造目录后自动恢复宽屏左翼列表 |
| 建造目录打开时点右栏对象行 → 关闭对象详情 | 打开对象详情后按 `×` / `ESC` 关闭时自动恢复建造目录 |
| 换选中地块 | 切到另一块**本国可建格**时保持建造目录打开，沿用当前部门/排序/搜索词并即时重算新地块报价；切到非本国/水域/无权格时自动收起并隐藏左下「建造」钮 |
| 政体切换失去国库建造权 | `live_patch_revision` 触发刷新，左下「建造」图标自动隐藏，已打开的建造目录立即关闭 |
| 点部门索引签 | 换部门并从第 1 页重取；滚动回顶 |
| 点排序签（推荐 / 造价 / 最新） | 换排序档并从第 1 页重取；再点当前档不重取 |
| 点「上一页 / 下一页」 | `offset ± 16`；越界时 VM 回落到第 1 页 |
| 搜索框回车 | 在当前部门内按名称/稳定 id 过滤；搜索词非空时搜索行常驻 |
| 点行内「建造」 | 立即提交 `construction.build`；该行进入「建造中…」1.2 s（防手抖重复下单，不阻止当天连排两座） |
| 命令被立即拒绝 | 反馈纸笺转朱红，清掉 pending |
| 次日结算 | 结算回执到达后强制重取同一页；未结算时按 1 s 墙钟节流重取 |
| × / ESC / 再按 `B` / 再点左下图标 | 关闭详情；桌面回到地块档案，移动端从 L1 直开时返回直达 L1 |

## 2. 页面骨架（`scenes/ui/building_workspace.tscn`）

```
BuildingWorkspace (Control)
└ Margin (8/6/6/8)
  └ Body (VBox, sep 6)
    ├ TitleRow: HeaderIcon(28px 剪纸徽记) + Kicker/Title(24px)/Subtitle + CloseButton
    ├ RuleTop  (2px 朱红细线)
    ├ SectorNav (DossierChapterNav)          部门索引签
    ├ SortRow (PKDossierChip ×3)             排序签：推荐 / 造价 / 最新
    ├ FilterRow (LineEdit + 计数)            仅 total > limit 或搜索词非空
    ├ ListArea (VBox)
    │   ├ Scroll → Rows (VBox, sep 4)        运行时实例化紧凑版 building_option_row.tscn
    │   └ EmptyNote (PKDossierNote)          空/不可用时的纸笺
    ├ Footer (上一页 / 页码 / 下一页)         仅 total > limit
    └ StatusNote (PKDossierNote)             命令回执与刷新提示，空则隐藏
```

页头文案：`建造目录` / `新建建筑` / `{地貌} · {地形} · 国库出资，缺料市购`。

**这里不设顶部 KPI 带或冗余速览条。** 失业人数、资源储量与已建总数已在相邻右栏的 KPI 与各页签直接可读，
建造目录只保留每个建筑条目自身的决策信息（已有/在建座数 `×N`、主产出本地物价信号、建材/现金与悬停配方拆解），
避免重复占位并把更多空间留给左侧地图与建筑列表。

## 3. 排序

三档，均为「**可建优先**」之后再排，且都在**整个部门**范围内排序、然后才切页
（整部门一次报价实测 0.14–0.26 ms，见第六节）：

| 档 | 主键 | 次序 | 说明 |
| --- | --- | --- | --- |
| 推荐（默认） | 估算毛利/日 | 高 → 低 | `Σ产出量×本地价 − Σ投入量×本地价`（本地市价，未计工资与税）；同分按现金支出升序 |
| 造价 | 现金支出 | 低 → 高 | 同分按估算毛利降序 |
| 最新 | 生产成熟度档 `maturity_rank` | 高 → 低 | 自然获取 → 自动化；同档按估算毛利降序 |

排序只是**视图启发式**：估算毛利不进模拟，也不写成建筑状态；它的用途是决定行的先后，
并在 hover 的「概况」里给出量级。

## 4. 行契约（`scenes/ui/building_option_row.tscn`）

```
BuildingOptionRow (PanelContainer, PKPaperCard)
└ Row: Icon(剪纸徽记) + Info(Name / Meta) + Cash(金币+数字) + BuildButton(PKPrimaryButton)
```

- **按钮即可用性**：可建 = 深胭脂纸钮 +「建造」；不可建 = 浅纸 + 弱墨字且禁用。
  这是「能不能建」的唯一视觉表达，行本身不可点（避免手滑花掉国库）。
- **已有/在建徽标（`%OwnedBadge`）**：名称右侧显示本格已有与在建座数（`×2`、`建1`、`×2·建1`），均为 0 时隐藏。
- **Meta 单行**：可建时优先显示主产出本地物价/短缺信号（如 `产木材 +28%`）与建材；
  不可建时**先说因由**（`缺建材 · 木材 2.4 …`）并转朱红。
- **现金列**：`cash_required > 0` 时显示，为 0 时整列隐藏。
- **hover 详情**（行 tooltip，先答「提供什么岗位、吃什么、产什么」，再答成本与卡点）：
  ```
  岗位：业主 工匠 ×1 · 雇员 工匠 ×4
  投入：原木 0.500/日
  产出：木材 0.250/日
  建材：木材 2.4（国库 1.8 / 市购 0.6 · 单价 12）
  现金：3.20
  现货：木材 现有 0.200 / 缺口 0.600
  概况：机械化 · 工期 3 日 · 估算毛利 12.4/日
  不满足：市场缺货
  ```
  每段独立成行、段名在前；没有数据的段整行不出。投入若有可替代物资，最多列 3 种
  再写「等 N 种」。tooltip 里金额只写数字（不支持内联金币）。

原生拒绝码 → 行内短因由：

| code | 文案 |
| --- | --- |
| `construction_cell_not_owned` | 非本国领土 |
| `construction_technology_locked` | 科技未解锁（**出现在这里只作兜底**：这类条目在 VM 里被直接剔除，不进列表） |
| `construction_obsolete` | 已被高阶取代 |
| `construction_conditions_failed` | 地块不符 |
| `construction_resource_unavailable` | 自然资源不足 |
| `construction_materials_insufficient` | 建材不足（市场现货不够缺口时显示「市场缺货」） |
| `construction_treasury_cash_insufficient` | 资金不足 |
| `construction_market_unavailable` | 市场不可结算 |
| `construction_owner_signature_unavailable` | 无合适业主 |

## 5. 数据契约

`CellInspectorViewModel.build_construction_model(cell, sector, search, sort, offset)` 输出：

| 键 | 内容 |
| --- | --- |
| `available` / `message` / `data_pending` | 可用性；`data_pending` 时窗口保留上一份行只提示「正在刷新」 |
| `cell` / `sector` / `search` / `sort` / `offset` / `limit` / `total` / `sector_total` / `page_label` | 分页身份 |
| `header` | `{kicker, title, subtitle}` |
| `sectors` | `[{id,label,icon,count,question,selected}]`（count=0 的部门不出现） |
| `sorts` | `[{id,label,tooltip,selected}]`，固定三档 |
| `items` | 当前页行数据（含 `existing_count / pending_count / output_market_hint / output_market_tone / preview` 等） |
| `query` | `{sector,search,sort,offset}`，窗口据此重发同一页 |

模型里**没有 `kpis`**：窗口不显示跨行聚合读数（见第二节）。

目录口径：**科技可用 + 非官营**。官营建筑（`building_kinds == 3`：兵营 / 城防 / 军校）
不进民用部门，改由建造目录末尾的**第 6 个部门「军事」**列出，条目来自
`MilitaryCatalog.state_buildings`，命令走军事运行时的 `state.build`。部门取
`building_economic_sectors`（`agriculture / extractive / manufacturing / energy /
knowledge / military`，见 `EconomyCatalog.BUILDING_SECTOR_IDS`，顺序即编译列索引，
只准追加）。**`military` 已经在编译列里**，VM 不得再往部门签里 append 一次，
否则会出现两个一模一样的「军事」页签。

科技未解锁的条目在目录层就被 `building_technology_available` 过滤（原生侧它就是完整的
`building_available`：直接科技标签 + 必需科技标签 + 依赖闭包），VM 再按报价的
`construction_technology_locked` 兜底剔除一次。军事部门同理：按每行
`unlock_tech_id` 与玩家已掌握科技比对，未解锁的档位**不进列表**，部门计数与建造入口
的「目录 N 项」也按过滤后的数量算；科技快照不可读时保留「宁可见不误藏」的兜底，
命令层再拦一次。

报价来源是原生的 `get_treasury_construction_quotes`：`eligible` 已经同时包含
科技、地形、自然资源、建材（国库 + 本地市场）、市场可结算与国库现金五道门；
UI 不重算这些规则，只做展示、排序与细分因由。报价对象是**整个部门**的候选
（`EconomyFacade.construction_candidates` + `construction_quotes`），排序与分页都在 GD 侧完成。

军事部门同样遵守报价的 `eligible / reason_code`。`materials[].market` 是计划市购量，
并不表示缺货；原生已规划替代建材，UI 不得因需要市购或另一份现金快照而再次否决。
例如战士营地可用 30 原木或 30 草砖满足建材需求。报价失败或为空时保持不可建。

其中「自然资源」门 `family_free_building_resources_legal` 只在启用托管采收
（`resource_safe_harvest_q16 > 0`）时按日可采预算限制同格采集建筑。全时代默认的
**开放获取**（`= 0`）不设行政预算门：此时 `renewable_safe_harvest()` 按设计返回 0，
若仍拿它当预算，一片满蓄积的林地里连最低档枯枝采集营都会被判
`construction_resource_unavailable`（UI 显示「自然资源不足」），而玩家看到的
其实是充足的 `timber` 存量。资源可用性交给生产侧的存量密度 CPUE 处理，与投资闸门
（`economy_runtime_building_investment.cpp`）口径一致。

## 6. 性能与刷新契约

| 操作 | 复杂度 | 频率 | 预算 |
| --- | --- | --- | --- |
| 打开 / 切部门 / 切排序 / 翻页 / 搜索 | 1×建筑快照（memo）+ **整部门**报价 + 市场快照 | 玩家操作 | p95 ≤ 4 ms |
| 窗口打开时日推进 | 同上 | ≤ 1 次 / 1000 ms | ≤ 4 ms |
| 结算回执 | 同上 | 每次 `construction.build` | ≤ 4 ms |
| 建筑页签每日 patch | 只读建筑快照 + 条目计数 | 现有 750 ms 节流 | 比以前少一次 32 项报价 |

整部门报价实测（release GDExtension，单格）：农业 107 项 0.22 ms、采掘 67 项 0.14 ms、
制造 242 项 0.26 ms、能源 5 项 0.02 ms、知识 21 项 0.06 ms；全部 442 项 0.50 ms；
同一次刷新里建筑快照本身 0.44 ms。因此「整部门排序再分页」与「只报当前页」同量级。

- 查询身份 = `cell|sector|search|sort|offset`：身份不变只写值（名称/成本/因由/按钮态/现金），
  节点数不变；身份变化才重建行节点。
- 行节点用 `PackedScene.instantiate()`；页面脚本不 `new()` 任何 Control
  （`tests/ui/ui_scene_structure_test.gd` 的静态规则对本页生效）。
- 快照忙（`busy` / `read_view_pending`）时保留上一份行，只挂 `data_pending`。

## 7. 验证

```text
godot --headless --path Project/project-keynes -s res://tests/ui/building_workspace_test.gd
godot --headless --path Project/project-keynes -s res://tests/ui/construction_entry_flow_test.gd
godot --headless --path Project/project-keynes -s res://tests/ui/inspector_live_patch_test.gd
godot --headless --path Project/project-keynes -s res://tests/ui/ui_scene_structure_test.gd
godot --headless --path Project/project-keynes -s res://tests/economy/treasury_construction_runtime_test.gd
godot --path Project/project-keynes --resolution 1920x1080 \
  -s res://tests/qa/building_workspace_screenshot_qa.gd
```

端到端回归（新开局走真实 `begin_new_game`，一次覆盖部门签去重、军事科技过滤、
枯枝采集营地的原生报价与建造命令；探针会往目录里注入一行已解锁 + 一行未解锁，
因为开局军事科技全锁，真实目录里两项都进不了列表）：

```text
PK_CONSTRUCTION_PROBE=1 <godot_console> --headless --path Project/project-keynes \
  > /tmp/construction.log 2>&1
```

判据看 `[construction-probe]` 行：`INJECTED military_tabs=1`（军事页签只有一个）、
`INJECTED_MILITARY total=1 names=["probe_unlocked"]`（未解锁档不进目录）、
`DEADWOOD eligible=1 code=ok` 与 `DIRECT ... "ok": true`（枯枝营地可建并成功排队）。

截图输出在 `res://tmp/building_workspace_qa/`（424 / 604 / 1236 三种页宽 ×
可建造 / 被拒 / 空目录）。
