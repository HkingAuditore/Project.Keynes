# M3 国家订单

## 范围
本目录是独立玩法模块，可单独关闭；关掉后主线仍可跑。

- **存档段**：pkb7
- **公开类**：state_order_book.gd, state_order_service.gd, state_order_save_provider.gd
- **必需依赖（出向）**：POD opcode 13 + good_ids
- **可选集成**：无

## 契约
- 只读已发布视图或自己的派生状态，不写别人的表。
- 模块之间不 `require`；集成只写在 player_game 的 wire-up 里。
- 状态自己版本化；存档段独立注册，旧档缺段读成空，带数据的档在无模块构建里拒绝（fail-closed）。
- 删掉本目录或在 player_game 里去掉挂载点，行为回到没有该玩法的状态。

## 边界
固定周期单向采购，与平准仓价格触发的双向操作逻辑不复用；账本持有订单，服务层负责到期执行。

## 不要
- 不要直接调用其它玩法模块的内部方法。
- 不要绕过 POD 入口写模拟状态（StageOps 会 fail-closed）。
- 不要在本模块里造第二个钱包或第二套价格。
