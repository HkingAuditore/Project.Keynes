# 外交章（`DiplomacyWorkspace`）

国家事务的一章，单页：左侧名录，右侧单国档案，各自滚动。它回答三个问题：

1. 这个国家对我什么态度，为什么；
2. 我现在能做什么，会有什么后果；
3. 有没有使者在等我答复。

战争详情在军事章，单品税率在经济页。规则和设计取舍见 `docs/plans/diplomacy-overhaul-plan.md`。

## 1. 数据从哪来

| 内容 | 来源 |
| --- | --- |
| 好感、意愿、条约、贸易、宣战资格、礼金报价、往来记录、来使数 | 后台发布的 `country_snapshot(handle).diplomacy[slot]`（`world_ext_military_section_diplomacy_views.inc`） |
| 停战、战争 | 同一份发布帧的 `truces`、`wars` |
| 国名、领土、纪元、国色 | `CountryMapQuery`、`CountryFacade`、`CountryBorderLayer.country_color()` |
| 本国进口税率 | `CountryFacade.tax_policy_snapshot()` |

界面不判断资格。能否签约、宣战、送礼和原因代码都由后台给出，`DiplomacyText` 是代码到中文的唯一对照；新增代码没有中文时，`tests/ui/diplomacy_workspace_test.gd` 会失败。

国库、报价和接壤取自当日已提交的国家数据，不取上次军事计算的缓存，所以军事空闲日和刚读档时也正确（`NativeMilitaryRuntime::refresh_publication`）。

名录只列已发现的国家（任一格 `explored_arr != 0`）。

## 2. 操作

| 操作 | 命令 | 说明 |
| --- | --- | --- |
| 提议、续签、终止条约 | `diplomacy.open_borders` / `non_aggression` / `alliance` | 期满前 90 日，互不侵犯的按钮变为“续签” |
| 附款条约 | `diplomacy.propose_deal` | 意愿差 30 点以内时显示报价；全款到账才签约，付不出则两样都不发生 |
| 贸易四档 | `diplomacy.set_trade_stance` | 优惠、正常、限制、禁运；其他旧税率显示“自定义” |
| 送礼 | `diplomacy.send_gift` | 年收入的 1%、3%、8%；到账后才加好感，一年内重复减半 |
| 宣战 | `military.war.declare` | 走战书确认，列出对方可能参战的盟友 |

命令次日生效。递交后按钮进入等候，收到同一序号的回执才解除；附款与送礼的回执在付款结算后才到。有代价的操作统一在 `action_confirm.gd` 里先列后果。

## 3. 来使

来使是事件系统里的 `evt.diplomacy.*`，不是另一套弹窗。

- `MilitaryCore` 保存提议并在签署前复核；`runtime_narrative_diplomacy.cpp` 只负责展示、去重、撤回和过期。
- 文案在 `scripts/narrative/narrative_diplomacy_text.gd`，数值由后台填入。
- 默认选项永远是拒绝：关闭暂停或屏蔽弹窗时，不会替玩家结盟、参战或收礼。
- 议和与求援强制暂停；其他来使展示 60 日后离开，没有惩罚。
- 名录顶部“来使等候 N”与底栏“外交 N”打开的是同一个事件。
- 面板页头 `envoy_header.gd` 显示发起国、我国对其好感和“查看档案”。

## 4. 文件

| 文件 | 职责 |
| --- | --- |
| `scenes/ui/diplomacy_workspace.tscn` | 静态节点树 |
| `scripts/ui/components/diplomacy_workspace.gd` | 选择、刷新、布局、信号 |
| `scripts/ui/components/diplomacy/` | 名录行、态度、条约行、贸易四档、确认单、命令、国徽、来使页头 |
| `scripts/ui/diplomacy_projection.gd` / `diplomacy_text.gd` | 排版换算 / 文案对照 |
| `scripts/ui/diplomacy_view_model.gd` | 名录与档案模型 |
| `scripts/ui/game_ui/war_declaration_routes.gd` | 宣战、战争详情和来使入口 |

窄于 720 px 时先名录后档案，贸易四档排成 2×2。Esc 先关确认单，再退回名录。

## 5. 验证

在 `Project/project-keynes` 下用 `godot --headless --path . -s res://tests/…` 运行：

- `ui/diplomacy_workspace_test.gd`：接线、门控、文案覆盖、窄屏。
- `game/diplomacy_player_command_test.gd`：真实对局中的命令与回执。
- `game/diplomacy_envoy_event_test.gd`：来使、答复、送礼、议和、附款。
- `game/diplomacy_envoy_resume_test.gd`：四个等候阶段存档，冷载后逐日比较八日。
- `qa/diplomacy_workspace_screenshot_qa.gd`：截图验收，需要渲染，不加 `--headless`。
- `probes/diplomacy_five_year_probe.gd`：五年观察，环境变量 `PK_SEED`、`PK_NATIONS`、`PK_DAYS`。
- `game/diplomacy_live_ui_test.gd`：真实对局中的对外税率、键盘与减少动态效果。
- `runtime/diplomacy_modes_test.gd`：五种运行方式逐日一致。
