# 地块档案 · 军事页（驻军 / 部队 / 训练 / 官营建筑）

右栏地块档案的「军事」页签。整页是**一张撕纸台账**（`PKPaperNote`），自上而下读：
驻军条 → 编成部队 → 当地部队 → 本地训练 → 手绘分隔 → 官营建筑台账。**页面上不写解释性句子**：
驻军读数照实显示，编成按钮无可用驻军或领土不可用时禁用；只有快照读不到时留一行错误态。

```
CellInspectorViewModel._military_category(cell)
  → category = { "military_cell": { garrison, army_create, troops, training, buildings[] } }
  → InspectorPanel._build_military_ledger()      （建一次节点）
  → MilitaryCellLedger.set_model()               （每日只写值）
```

## 1. 数据来源

一个只读查询 `get_military_cell_snapshot(cell, observer)`（字段见
`docs/cpp-dots-runtime/military-runtime.md` §6.1）+ 编译军事目录 `facade.catalog()`：

| 区块 | 读什么 | 画法 |
| --- | --- | --- |
| 驻军数据带 | `present` / `post_count` / `pending_enlist` / `barracks_tiers` / `college_tier`→训练速度 / `paused` / `disrepair` / owner≠controller | 手绘容量条（`在驻 12 / 兵额 50`）+ 第二行四格读数 `空额 / 征召 / 军营 / 训练 ×1.5`；状态只在成立时贴小签（暂停/失修/占领） |
| 编成部队 | `garrison_lots[]` 按本格属国筛选并按 dense unit id 汇总 | `编成部队 · N 人`；仅本国、未被占领且有本国驻军时可用，一次把该格本国驻军整编成一支部队 |
| 部队 | `armies[]`（handle、headcount、foreign） | 一行一支：番号 + 兵力；点行开军务档案 |
| 训练 | `training[]`（from/to、count、days_done、days_total） | 一行一单：目标兵种纸贴 + `目标兵种 ← 来源兵种` + 人数 + 进度条 + 剩 N 日 |
| 官营建筑 | `barracks_tiers` / `fort_tier` / `college_tier` / `construction_*` + 目录 | 纸贴图标、名称、数量、效果、维护和拆除键 |

读数一律**照实显示（含 0）**：开局没有兵营时这一页也要看得到 `在驻 0 / 0`、
`空额 0 · 征召 0 · 军营 0 · 训练 ×1`，玩家据此判断缺的是容量、兵员还是军校。
"容量"取自 `post_count`（逐档兵营容量之和），"军营"是逐档座数之和（解释容量从哪来），
"训练速度"取自军校档位的 `training_speed`（无军校 = 1.0）。不写引导句，只给数字。

兵种中文名取自编译目录 `catalog.units[i].name`，图标走
`IconCatalog.military_unit_semantic_for_id()`；建筑图标走 `military_building_semantic()`。
数字一律 `UITokens.format_compact_number_cn()`，不出现英文 k/M 或货币记号。

## 2. 官营建筑台账

按 `STATE_BUILDING_ROLES` 展示兵营、城防、军校及目录中存在的保障设施。`management` 提供实际档位、数量、效果、维护及剩余工期。悬停可查看当前设施的维护情况，已解锁的更高档位在建造目录中查看。

每行只有拆除操作。`can_demolish` 和 `demolish_target` 取自本格已建档位。领土归属、控制权或档位信息不符合条件时隐藏拆除键。军事页的建筑请求只接受 `state.demolish`。

### 2.1 建材报价、替代品与结算

官营建筑已在经济目录中注册为 `building_kind == "state"`。军事门面的
`state_building_economy_id(index)` 把军事目录下标映射到经济类型，视图模型再调用
`EconomyFacade.construction_quotes`，取得原生 `get_treasury_construction_quotes` 的报价。
建造目录对整组项目调用一次报价，建材方案、现金与可建判定均以这份报价为准。

- 建材采用通用的合并替代组：各行数量合计、候选取并集，原生规划器按效率折算。
  战士营地配置原木 20、草砖 10，编译后是 30 单位等效建材，可用 30 原木或 30 草砖。
  当前实际建造每座选一种足量候选，尚不混合多个不足量候选。
- `materials[].required / treasury / market` 的单位为 GOODS_SCALE（1000 = 1 单位）。
  `market` 表示国库之外计划市购的数量，**不是缺货量**；不能因其大于零而显示「建材不足」。
- 是否缺料、缺钱或无法结算由报价的 `eligible / reason_code` 决定。UI 不用另一份现金或市场
  快照重算；报价失败、为空或未返回可建判定时，显示「暂不可建造」并禁用建造。
- `state.build` 由桥侧转入经济侧 `queue_treasury_sponsored_build`：优先扣国库物资，剩余从
  本地商人现货购买并支付现金，结算时再次校验；失败不留部分扣减。军事侧收到经济回执后
  更新施工缓存，不另扣一次建材或现金。详见 `docs/cpp-dots-runtime/military-runtime.md` §5.3。

## 3. 交互

军事页与建造目录共用 `BuildingHoverCard`。台账显示现有设施的名称、效果和维护情况，施工中的项目显示剩余工期。拆除确认期间显示实际拆除对象。建造目录显示所选批次的建材、现金、效果和日维护费。

| 事件 | 结果 |
| --- | --- |
| 点「编成部队」 | `military_army_create_requested` → `PlayerController.request_command(military.army.create)`；`units` 取本格实际驻军 lots 的兵种/人数，原生按总人数登船并将该组合写入补员模板。玩家领土与占领状态在命令入口复核；失败原因显示在按钮旁 |
| 点部队行 | `GameUIManager.open_military_dossier("army", handle, 当前格)`，右栏变宽、地块目录列保留 |
| 悬停或聚焦行 | 显示可用的拆除键，触控端常显 |
| 首次点拆除键 | 不 emit。键文本变「确认拆除」，行内第二行改写为「将拆除 · {名称}」并转 OXBLOOD，3 秒内无第二次点击自动取消 |
| 二次点拆除键 | 取消确认态并 emit `demolish_pressed` → `state.demolish` + `demolish_target` |
| 键盘 | 拆除键显示时可聚焦，`Enter`/`Space` 触发同一次按下逻辑 |
| 每已提交日 | 750 ms 合并窗口内重算模型；结构不变就只 `set_model()`，不重建节点 |
| 切页/换格 | 整块重建（既有行为），滚动位置按页签恢复 |

踩过的坑：动作键背后是一条**真实命令**，命令侧必须经 `runtime_host.generator()`
取军事 facade（`WorldRuntimeHost` 只是宿主，本身没有同名访问器）。如果只问宿主，
每条玩家军事命令都会判成 `runtime_unavailable`——面板照样读得到数据、按钮却没
任何反应，是这一页最难查的故障。`player_controller_contract_test` 的
`military facade resolves through the host generator` 就是钉这条的。

## 4. 性能

- 打开页签 / 每日补丁：一次 `cell_snapshot` + 每日缓存一次的科技 id 列表；目录只在
  facade 身份变化时缓存重排。
- 绘制全是 `_draw()`：驻军条、部队行、训练行、建筑行都自绘，每行一个拆除键。同一模型重复 `set_model`
  节点数不变（`military_cell_ledger_test` 断言）。编成按钮只提交请求、不创建节点；模型从快照汇总本国驻军 lot。
- 触摸档行高取 `TouchUI.dense_units()`，桌面保持 27/36/46px 原值。

## 5. 验证

```text
godot --headless --path Project/project-keynes -s res://tests/ui/military_cell_ledger_test.gd
godot --headless --path Project/project-keynes -s res://tests/military/military_dossier_test.gd
godot --headless --path Project/project-keynes -s res://tests/ui/inspector_responsive_layout_test.gd
godot --path Project/project-keynes --resolution 1920x1080 \
  -s res://tests/qa/military_cell_tab_screenshot_qa.gd
```

`military_cell_ledger_test` 覆盖：只产出 `military_cell`（旧 `metrics/gauges/military_context`
不再出现）、三行顺序、科技闸门（锁定无 target、解锁指向最高档）、现存档位与座数、在建剩余日、
训练进度与兵种名、部队 handle、动作请求形状、424px 目录列不溢出、以及重复补丁的节点数不变。
组件断言覆盖每行只有拆除键、首次点击确认、再次点击拆除、移开指针或切格取消确认，以及 424px 栏宽下的排版。

两条踩过的坑写在代码注释里，改样式时别踩回去：

- 建筑名用 `sans_strong`，不要用 `serif`：显示字体在 15px 下缺「戍 / 砌 / 馆」这类字，会出方框。
- 三行建筑之间只留每行自己的手绘底线，不要再插 `MilitaryPaperRule`，否则两层线叠在一起。

## 6. 建造窗口的「军事」部门

军事建筑统一从「建造 → 军事」发起。目录按科技过滤，逐项显示可用档位。`military.state.build` 携带地块、军事建筑索引及数量。兵营和三类保障设施支持 ×1、×10、×100、×1000，每批占一个施工位。城防与军校在同一地块按最高档生效，只开放单座建造和升档。

建造目录、暂停预占和数量明细见 [建造窗口](building-workspace.md)。
