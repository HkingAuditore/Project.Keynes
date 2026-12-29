# 外交系统 · 专项开发约束

> 所属域：[docs/systems/diplomacy/README.md](README.md) ｜ 总索引：[docs/architecture/feature-guides.md](../../architecture/feature-guides.md)
> 只在改到本域对应功能时阅读；跨模块通用规则见 [development-guide.md](../../architecture/development-guide.md)。

## 外交档案的条约国

军事外交视图按当前发布日用 treaty_in_force 筛选双方生效的条约。每份档案的 treaty_partners 按签约国槽位列出条约类型，包含观察国。外交页按 DiplomacyProjection.TREATIES 的顺序分组，每种条约列出所有签约国，标题按国家去重计数。缺失字段时隐藏本栏，空表显示「暂无条约国」。参战预览另按求援规则生成。

## 宣战确认

军事外交视图与正式求援共用 MilitaryCore::war_call_candidates。按视图次日的宣战资格筛选，ally_slots 为防守方候选（含防御协定），attacking_ally_slots 为进攻方候选。界面只排版已发布的国名。候选国可能拒绝求援，最终参战以命令生效后的战况为准。

只在改到对应功能时读本页；通用规则在 [development-guide.md](development-guide.md)。

## 双边条约谈判

- 条约列表和交易桌都使用 MilitaryCore 的 `evaluate_trade_offer`。列表直接提议按单项条约估值，谈判和续签按整份清单估值。UI 只把已发布的 `renew`、`negotiable`、`lift_embargo` 和 `cash_to_balance` 排成按钮及可编辑草案。补款按原生货币单位发布，交给交易桌时转换为整金币。玩家确认前不得提交。
- 每缺 2 点签约意愿需 1 点交易价值，向上取整，再按好感与信誉倍率计算所需筹码。意愿低于 −60 或好感低于 −60 时 AI 拒绝交易。解除全部相关禁运的提议按解除后意愿估值，保留交战、毁约冷却和付款检查。只有互不侵犯与互惠通商能在到期前 90 日续签。
- 执行交易前从已保存的税收窗口读取上次年化收入，避免当天新增的税收改变上一日的现金折算率。没有可用历史时按当天收入计算。国库、条约资格和外交关系在执行时重新检查。交易付款全额确认后才签约。旧存档的待执行 79 号指令转成条约加现金，禁止新提交该指令。已在途的旧付款仍按原约定处理。

## 送礼定价与好感

- 基础档位按送礼方年收入的 1% / 3% / 8% 整金币计算（`DIPLOMACY_GIFT_BP`）。目标国存在有效年收入时，礼金上限封顶为目标国年收入（不足 1 金币的正收入按 1 金币整单位保底）；目标国尚无年收入采样时，好感分母回退为送礼方年收入，避免 1 金币兜底直接打满好感。
- `gift_gain` 使用四段递增曲线（0..5% -> 2..12，5..15% -> 12..22，15..50% -> 22..27，50..100% -> 27..30），上限为 `DIPLOMACY_GIFT_MAX_GAIN`（30），确保收入悬殊时三档仍能拉开梯度；365 日内重复送礼仍按既有 `gift_streak` 减半衰减。
- UI 送礼弹窗（`workspace_commands.gd`）对好感不高于前一档的选项禁用并标明「（无提升）」，`action_confirm.gd` 优先展示该项自带原因，避免误报「国库不足」。
