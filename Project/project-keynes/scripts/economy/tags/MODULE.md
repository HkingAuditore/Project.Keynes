# M1.5 派生标签层

## 范围
本目录是独立玩法模块，可单独关闭；关掉后主线仍可跑。

- **存档段**：无（瞬时缓存，读档重建）
- **公开类**：tag_rules.gd, country_tag_service.gd
- **必需依赖（出向）**：country_economy_overview / fiscal_snapshot / treasury_snapshot / market_cell_snapshot
- **可选集成**：无（自己是框架层）

## 契约
- 只读已发布视图或自己的派生状态，不写别人的表。
- 模块之间不 `require`；集成只写在 player_game 的 wire-up 里。
- 状态自己版本化；存档段独立注册，旧档缺段读成空，带数据的档在无模块构建里拒绝（fail-closed）。
- 删掉本目录或在 player_game 里去掉挂载点，行为回到没有该玩法的状态。

## 边界
零存档段；按日派生、缓存瞬时内存；债务读取器可选注入（无国债用 0 退化）；地块生态带数据源缺失时不产标签。

## 不要
- 不要直接调用其它玩法模块的内部方法。
- 不要绕过 POD 入口写模拟状态（StageOps 会 fail-closed）。
- 不要在本模块里造第二个钱包或第二套价格。
