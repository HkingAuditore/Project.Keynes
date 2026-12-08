# M4 家族商号凭证

## 范围
本目录是独立玩法模块，可单独关闭；关掉后主线仍可跑。

- **存档段**：pkc1
- **公开类**：equity_pricing.gd, equity_book.gd, equity_service.gd, equity_save_provider.gd
- **必需依赖（出向）**：family_snapshot（cash_claim/资产）+ POD opcode 1/9
- **可选集成**：国债收益率（可选，缺失用基准 4%）

## 契约
- 只读已发布视图或自己的派生状态，不写别人的表。
- 模块之间不 `require`；集成只写在 player_game 的 wire-up 里。
- 状态自己版本化；存档段独立注册，旧档缺段读成空，带数据的档在无模块构建里拒绝（fail-closed）。
- 删掉本目录或在 player_game 里去掉挂载点，行为回到没有该玩法的状态。

## 边界
不 require M2；分红守恒、不造钱；家族资产未就绪时 NAV 退化为下限 1，不是 bug。

## 不要
- 不要直接调用其它玩法模块的内部方法。
- 不要绕过 POD 入口写模拟状态（StageOps 会 fail-closed）。
- 不要在本模块里造第二个钱包或第二套价格。
