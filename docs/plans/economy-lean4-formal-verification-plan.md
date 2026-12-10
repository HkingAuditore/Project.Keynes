# Project.Keynes 经济系统 Lean 4 形式化验证实施计划

> 状态：Draft / 评审后收敛中  
> 目标读者：零 Lean 基础的 Project.Keynes 开发者  
> 适用范围：`Project.Keynes/gdext/src/` 经济与跨边界核心运行时。文件规模以当前工作树的生成式统计为准，不把固定快照数字当作验收条件。

---

## 1. 核心结论与可行性边界

采用 Lean 4 验证 Project.Keynes 经济系统的正确性**高度可行**，但前提是采用**「核心不变量建模 + 数学证明 + 与 C++ 差异测试对齐」**的分层路线，**而非直接验证整份 C++ 源码**。

### 1.1 适合用 Lean 4 验证的部分（高 ROI）
Project.Keynes 的经济内核天然具备形式化验证的最佳前提：
- **定点整数与确定性舍入**：基点税率（`[-100000, 10000]`）、`floor(base * abs(rate_bp) / 10000)`、饱和算术（saturating helpers），无 IEEE 754 浮点误差问题。
- **硬性账本守恒（Hard Invariants）**：
  - 人口误差和物资审计误差严格为 `0`。
  - 货币审计满足 `closing_money = opening_money + explicit_mint - explicit_burn`。显式铸币如 `bullion`、`1/5` 零售价生产者托底收购、显式损耗和丢弃必须分别入账。
  - 非负与上限约束：国库非负、补贴不超托管预算（`escrow`）、发薪不超税后业主现金、商家采购不超自身现金。
- **跨边界状态机安全性**：如 `Country-peer backpressure` 退避重试、Worker 替换续跑、停机并发时的 `RuntimeExecutionContext` 路由，证明任意事件交错下不出现半开 epoch、状态撕裂或死锁。
- **并行归约等价性**：证明按 cell/lane 并行计算的归约结果与标量顺序执行一致。

### 1.2 不适合用 Lean 4 验证的部分（严格避坑）
- **不做 C++ 源码级直接验证**：11 万行带 SoA/CSR/多线程调度的 C++ 直接形式化成本极高（数人年），维护不可持续。
- **不做宏观数值平衡/游戏性验证**：如第 500 天是否通缩、物价曲线是否好玩，继续交给无头跑批与 CSV 统计分析。
- **不做高频变动的实验性玩法、UI、渲染、AI 评分**。

---

## 2. 零基础最小认知模型

你不需要成为定理证明专家，只需把 Lean 4 当作**“自带超级类型检查器的纯函数式语言”**：

| 组成部分 | 作用 | 由谁编写 | 你需要做什么 |
| :--- | :--- | :--- | :--- |
| `def`（纯函数规范） | 描述输入旧账本 → 输出新账本的精确规则 | AI 起草，人工核对 | **必须看懂**：确认公式与业务意图一致 |
| `theorem`（定理签名） | 描述“对所有合法输入都成立的性质”（如总货币守恒） | AI 起草，人工把关 | **必须看懂**：确认前置条件没有偷工减料 |
| `by ...`（证明过程） | 推演过程（如 `omega` / `simp`） | **主要由 AI 编写** | **必须确认定理签名、前置条件和模型边界**。`lake build` 只能证明 Lean 模型及其假设，不会自动证明模型等于 C++ |

---

## 3. 工作量与维护成本评估

### 3.1 分档位工作量

| 档位 | 验证范围 | Lean 代码量 | 纯手工耗时 | AI 辅助耗时 | 建议 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **L1：单点 POC** | 1 个高危纯算术模块（如财政税收与补贴托管） | 150 ~ 300 行 | 3 ~ 5 天 | **0.5 ~ 1.5 天** | 必做试水 |
| **L2：核心账本规则库** | 5 ~ 8 个核心结算内核 + C++ 差异测试桥接 | 1,500 ~ 3,000 行 | 4 ~ 8 周 | **1 ~ 2 周** | 最务实的上限 |
| **L3：跨边界状态机** | 1 个高危并发/调度协议（如 Country backpressure） | 300 ~ 800 行 | 1 ~ 3 周 | **3 ~ 5 天** | 专治线上致命 Bug |
| **L4：全量验证 C++** | 对 11 万行 C++ 做源码级验证 | 几十万行 | 数人年 | 仍不可行 | 明确放弃 |

### 3.2 真实耗时分布与隐性成本
- **耗时分布**：梳理冻结精确规范（~30%）+ 写 Lean 模型与证明（~30%）+ 写 C++ 差异测试桥接 Harness（~40%，最容易低估）。
- **长期双轨维护税**：修改已建模的核心公式时，需同步更新 Lean 模型与证明（约增加 20%~40% 单次改动时间）。因此**只对已稳定或出错代价极高的内核上 Lean**。

---

## 4. 目录结构与维护规范

Lean 工程独立放在 `Project.Keynes/formal/`，**严禁放入 `Project/`**（防止 Godot 扫描 `.lake/`），且对 `gdext/` 保持**零编译依赖**。

```text
Project.Keynes/
├── gdext/                       # 现有 C++ 运行时（完全不依赖 Lean）
├── Project/                     # 现有 Godot 工程（完全不受影响）
├── tools/
│   └── formal/                  # 差异测试与一键验证脚本
│       ├── verify_formal.ps1    # 一键执行：lake build + C++ 差异压测
│       └── diff_fuzz.py         # 随机极端边界生成 + Oracle/C++ 逐字段比对
└── formal/                      # 新增：Lean 4 独立形式化工程
    ├── lean-toolchain           # 锁定 Lean 4 版本
    ├── lakefile.toml            # Lake 构建配置（禁止引入 Mathlib，保持秒级编译）
    ├── MAPPING.md               # Lean 契约 ↔ C++ 输入、输出、状态写入点和测试的映射台账
    ├── KeynesFormal.lean        # 根入口
    ├── KeynesFormal/
    │   ├── Core/
    │   │   ├── FixedPoint.lean  # 基点 bp、饱和算术、舍入引理
    │   │   └── Ledger.lean      # 通用账本与三账守恒抽象
    │   ├── Tax/                 # 税收与财政托管
    │   │   ├── Model.lean       # 纯函数公式（方便人工 Review）
    │   │   ├── Theorems.lean    # 定理与证明
    │   │   └── Oracle.lean      # 序列化入口
    │   ├── Economy/             # 建筑发薪、1/5 托底铸币、商户修复等
    │   ├── Trade/               # PKEC 国内贸易托管与在途结算
    │   └── Protocol/            # 跨边界调度与退避状态机
    └── Main.lean                # 编译为原生 Oracle CLI（供 diff_fuzz.py 调用）
```

### 4 条维护铁律
1. **规范与证明分文件**：`Model.lean` 只放公式，`Theorems.lean` 只放证明，降低人工审阅心智负担。
2. **强制登记 `MAPPING.md`**：每个模型绑定 C++ 输入字段、输出字段、前置条件、失败原因、舍入顺序、状态写入点和测试，防止代码演进后模型漂移。
3. **禁止引入 `Mathlib`**：仅使用 Lean 4 标准库与内置 `omega`/`simp`，保持增量编译 1~3 秒。
4. **隔离构建产物**：`.gitignore` 追加 `formal/.lake/`；`scons` 和 Godot 正常运行不要求安装 Lean。

---

## 5. 分阶段实施路线图

### Phase 0：环境搭建与最小骨架（0.5 小时）
- **任务**：
  1. Windows 安装 `elan`（Lean 版本管理器）及稳定版 Lean 4。
  2. 在 Cursor / VS Code 安装官方 **Lean 4** 插件（启用 Infoview 面板）。
  3. 初始化 `Project.Keynes/formal/`（仅创建 `lean-toolchain`、`lakefile.toml`、`KeynesFormal.lean`），更新 `.gitignore`。
- **验收标准**：
  - `formal/` 内执行 `lake build` 成功，构建使用提交到仓库的 `lean-toolchain` 和锁定的依赖版本。
  - 原有 Godot 工程与 `gdext` 构建零影响。
  - Windows 本地和 CI 都能执行同一条验证命令。

### Phase 1：单点 POC（0.5 ~ 1.5 天）
- **首选切入模块**：财政单笔转移的纯算术核心  
  首先冻结 `apply_fiscal_tax` 使用的税率模式、税基、舍入顺序、余额上限、负税补贴和饱和行为。此阶段不建模 Country peer、财政 reservation、跨日 continuation 或完整 settlement。
- **后续候选**：建筑售货 + 商业税代扣 + 工资发放与欠薪  
  对应源码：`gdext/src/economy_runtime_building_production_sales_settlement.inc`、`economy_runtime_building_production_maintenance_and_tax.inc`、`economy_runtime_building_production_compensation.inc`
- **任务**：
  1. 精读对应 C++ 源码，冻结精确算术规则（饱和截断顺序、基点舍入、托管上限、余额返还）。
  2. 实现 `Core/FixedPoint.lean`。
  3. 实现 `Model.lean` 与 `Theorems.lean`，证明以下 4 类核心不变量：
     - **局部转移守恒**：`closing_money = opening_money + explicit_mint - explicit_burn`。
     - **非负与上限**：国库、纳税人和受益人余额不低于零，已发补贴不超过已获准托管额。
     - **托管退回**：结算完成后，未使用托管额返回其明确所有者，不能静默消失。
     - **零税率快速路径等价**：`rate_bp = 0` 时通用路径与 fast-path 结果完全一致。
  4. 建立 `formal/MAPPING.md`。
- **验收标准 & 止损点 1（Go / No-Go）**：
  - `lake build` 全绿，全局 `sorry` / `axiom` 数量为 `0`。
  - 你能无障碍读懂 `Model.lean` 与所有定理签名。
  - **止损**：若体验后认为维护成本大于收益，可在此处直接终止，沉没成本仅约 1 天。

### Phase 2：打通 C++ 差异测试闭环（1 ~ 2 天）
- **目标**：在 Lean 模型完成证明后，进一步验证 C++ 实现与 Lean 模型逐字段一致，并保留模型边界和测试覆盖证据。
- **任务**：
  1. 编写 `formal/Main.lean`，将 Lean 规范编译为原生 test-only Oracle。输入协议先采用稳定的行格式，只有在实际需要结构化嵌套数据时才引入 JSON。
  2. 复用 `gdext/src/economy_runtime_test_access.h` 或现有 native self-test 入口，不增加运行时公共绑定。
  3. 编写 `tools/formal/diff_fuzz.py`，生成边界用例（0 现金、0 人口、逼近 `int64` 上下界、税率 `-100000/-1/0/+1/+10000`、多方争抢极小补贴池、最大余数等），同时喂给 Lean Oracle 和 C++，逐字段比对。
  4. 增加小域穷举、固定数学向量、故意改动舍入或上限逻辑的变异测试，以及逐事件现金来源/去向的 trace checker。
  5. 编写 `tools/formal/verify_formal.ps1` 串联 `lake build` 与 `diff_fuzz.py`。
- **验收标准 & 止损点 2（Go / No-Go）**：
  - 小域穷举、固定向量、边界 fuzz 和变异测试全部通过，且每次失败都能定位到具体字段和事件。
  - C++ 与 Lean Oracle 的逐字段结果一致，现有财政回归测试和守恒测试继续通过。
  - **止损**：若发现某些 C++ 模块与大状态对象耦合过深、剥离单测入口成本过高，后续模块改为“导出 epoch 流水 JSON → Lean Verified Trace Checker 审计”的轻量模式。

### Phase 3：核心账本横向扩展（按需推进，每模块 1 ~ 2 天）
按历史风险与守恒敏感度排序，逐个扩展（可随时停止）：
1. **建筑生产、售货、1/5 零售价托底铸币与发薪**（`economy_runtime_building_production_*.inc`）：证明显式铸币记账精确、欠薪不破坏货币守恒。
2. **国内贸易在途货物与现金托管（PKEC Trade Escrow）**（`economy_runtime_trade_settlement.cpp`）：证明发货、签收、取消/过期退回全程物资与现金严格守恒。
3. **商家修复与资金按比例重分配**：证明 0 人口商户修复时人口与资金零误差守恒。
4. **公共采购国库现金上限共享**：证明科研、殖民、军需共用国库上限不超支。

### Phase 4：跨边界协议状态机验证 + 长期维护（3 ~ 5 天）
- **状态机建模（`formal/KeynesFormal/Protocol/`）**：
  - 针对 `Country-peer backpressure` 退避重试、Worker 替换续跑、停机并发路由等高危协议建立有限状态转换系统。
  - 证明 **Safety（安全性）**：任意事件交错下不会出现半开 epoch（例如已提交 mint 但未提交 owner cash）。
  - 先声明事件公平性、peer 最终响应、重试上限和故障模型，再证明 **Progress（活性/无死锁）**。没有这些假设时只证明 safety，不宣称任意交错下必然推进。
- **长期轻量化维护**：
  - 修改 `MAPPING.md` 登记的 C++ 文件后，运行 `tools/formal/verify_formal.ps1` 作为合并前验收项。

---

## 6. 参考示例（Lean 4 守恒证明长什么样）

以下是账本转移的概念草图。它只展示在已知 `taxPaid` 和 `wagePaid` 满足边界条件时如何证明转移守恒，不代表当前 C++ 财政结算已被完整建模，也不作为 Phase 0 前的可编译验收代码：

```lean
structure Ledger where
  ownerCash    : Nat
  employeeCash : Nat
  treasury     : Nat
  unpaidWages  : Nat
deriving Repr, DecidableEq

def Ledger.totalMoney (l : Ledger) : Nat :=
  l.ownerCash + l.employeeCash + l.treasury

def settleBusinessAndWages
    (l : Ledger) (taxPaid : Nat) (wagePaid : Nat) : Ledger :=
  let ownerAfterTax := l.ownerCash - taxPaid
  { ownerCash    := ownerAfterTax - wagePaid
    employeeCash := l.employeeCash + wagePaid
    treasury     := l.treasury + taxPaid
    unpaidWages  := l.unpaidWages }

theorem settle_conserves_money
    (l : Ledger) (taxPaid wagePaid : Nat)
    (tax_bound : taxPaid ≤ l.ownerCash)
    (wage_bound : wagePaid ≤ l.ownerCash - taxPaid) :
    (settleBusinessAndWages l taxPaid wagePaid).totalMoney = l.totalMoney := by
  unfold settleBusinessAndWages Ledger.totalMoney
  omega
```

---

## 7. 启动前待确认清单

- [ ] 本机是否已安装 `elan` / Lean 4（若未安装，执行 Phase 0）。
- [ ] Phase 1 POC 是否冻结为 `apply_fiscal_tax` 的纯算术核心，并明确输入、输出、拒绝原因和舍入顺序。
- [ ] Phase 2 是否已复用 test-only native 入口，并同时具备小域穷举、固定向量、边界 fuzz、变异测试和 trace checker。
- [ ] Phase 4 是否已写明公平性、peer 响应、重试上限和故障模型。
