# Economy Lean 4 Formal Verification Progress

> 状态：active
> 关联域：economy
> 落地去向：完成后结论合入 `docs/systems/economy/`


更新时间：2026-12-10

## 当前状态

- 阶段：方案评审后开始收敛
- 方案文件：`docs/plans/economy-lean4-formal-verification-plan.md`
- 当前工作树中的方案仍是未跟踪草案
- 尚未创建 Lean 工程，也未执行 `lake build`

## 已完成

- 阅读仓库根目录 `AGENTS.md`、经济运行时架构参考和市场算法参考。
- 核对当前财政实现入口，包括 `economy_runtime_fiscal.cpp`、`economy_runtime_fiscal_reserves.cpp` 和 `economy_runtime_fiscal_settlement.cpp`。
- 确认财政路径包含税率读取、负税补贴、绝对税额、财政托管、Country peer 交互、continuation 和跨周期结算。
- 核对现有固定数学向量与财政回归测试入口。
- 发现并开始修正以下方案问题。
  - 全局货币守恒没有纳入显式铸币和销毁项。
  - `Nat` 示例无法表达负税率、有符号金额和饱和算术。
  - 示例中的 `omega` 不能直接证明变量乘法和除法公式。
  - 财政 reservation/settlement 被过早当作单一纯算子 POC。
  - 仅用 10,000 组随机差异测试作为等价性验收，证据不足。
  - 跨边界协议的活性证明缺少公平性和故障模型。

## 当前推进

- 收窄 Phase 1 到单笔财政转移的纯算术核心。
- 将账本不变量改为带 `explicit_mint` 和 `explicit_burn` 的形式。
- 将 Lean 代码示例标记为概念草图，避免把未经 toolchain 验证的代码当作验收样例。
- 为 Phase 2 增加小域穷举、固定向量、变异测试和逐事件 trace checker。
- 将 test-only Oracle 接入现有 native test access 和财政回归测试路径。
- 已更新方案中的 Phase 0、Phase 1、Phase 2、Phase 4 和启动前清单。

## Phase 1 契约草案

已从 `gdext/src/economy_runtime_fiscal.cpp:484` 提取出首个纯算术候选的真实边界。

- 无效输入 `cell`、`kind`、`base <= 0` 或 `rate == 0` 返回 `0`，且不应修改 lane。
- 百分比模式计算 `mul_div_sat(base, abs(rate), 10000)`。
- 绝对金额模式计算 `saturating_mul(base, abs(rate))`。
- 正税率返回正转移额，并累计 assessed 和 collected。
- 负税率先累计 subsidy request，再按 `clamp(fulfillment, 0, Q16_ONE)` 计算 promised，最后受 `max(0, fiscal_remaining)` 限制并返回负的实际支付额。
- 负税率支付会减少 remaining，并累计 paid。所有 lane 累加和减法都使用饱和算术。
- 首个 Lean 模型需要把 lane 旧状态和新状态作为显式输入输出，不能只建模一个 `Ledger` 的三个余额。

## 待验证

- 安装并锁定 Lean toolchain。
- 建立最小 `formal/` 工程并实际运行 `lake build`。
- 用当前 C++ 固定数学向量确定 Lean 的有符号饱和算术契约。
- 选择并冻结 `apply_fiscal_tax` 纯算术核心的输入、输出、拒绝原因和舍入顺序。
- 确认 Oracle 不扩大运行时公共 API。
- 在完成 Phase 1 后再决定是否推进财政 continuation 和跨边界协议。

## 暂不宣称

- 尚未证明 Lean 模型与 C++ 财政实现等价。
- 尚未证明任何运行时状态机的活性。
- 尚未完成 Windows CI、Godot 回归或 native 构建验证。
- 当前只完成方案文档推进，尚未开始创建 `formal/` 工程或实现 Oracle。
- Phase 0 预检结果：当前 PowerShell 环境找不到 `elan`、`lean` 和 `lake`。
