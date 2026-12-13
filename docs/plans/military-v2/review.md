# 军事 2.0 独立审查｜2026-12-13

**结论：M7-A02 阻塞。** 本轮静态走查发现 High 2 项、Medium 0 项、Low 2 项。不是 Qodo 评审，不代替 M7-A04。按 `462fb584e` 取证，复核至 `6ff942497`（期间提交只改仓网和自测）；并行工作区另有未提交改动。`git fetch` 连接超时，本地 `HEAD...origin/master` 左右计数为 198/0，不能据此确认远端最新状态。

范围：全域 ACTIVE 日边界、视野发布、连仓采购、人员与军饷回执、MILB 恢复。下列行号以 `6ff942497` 的 `gdext/src/` 为基准，未提交测试单列。两项 High 都是坏档恢复路径，未证明正常新局会产生坏行。以下是可据以编写测试的静态证据，不是运行日志。

## High：必须修复并复验

### H1 · 待结军饷可自报成功（开放）

- 输入：从有正额驻军工资的合法 MILB v6 档取 `PAY_WAGES` 行，保留国家完整句柄和请求金额，仅把行内偏移 +72 的 `receipt_pending` 从 1 改为 2。用经济实际支付为零或不足额的对照验证差异。
- 路径：`world_ext_military_section_checkpoint.inc:25–40,99–110` 写出请求金额，恢复时通用检查只排除大于 3 的状态，工资不走采购或实物赔偿专检。`world_ext_economy_military.cpp:217–226` 只为状态 1 读取实际付款。`native_simulation_host_military_receipts.cpp:234–240,277–287` 把状态 2 的行直接转为成功回执；`military_core_personnel.cpp:255–258` 按该金额累加当日实付。结果是军事账可能虚增，不是经济国库重复扣款。
- 拒绝用例：恢复前校验哪些状态可以跨日；拒绝伪成功和未归一的状态 0，保留合法失败 3。对照零付、部分支付和正常支付，拒绝前后比较编码、MDJ1 与次日账。

### H2 · 同一军饷终态可被重复入账（开放）

- 输入：两笔同国同日、同操作 40 的待结工资，金额相同且为正。只把第二行请求号（+56）改成第一行的，保留不同序号和状态 1；第一笔实付，第二笔未付。此例不依赖 H1。
- 路径：`world_ext_military_section_checkpoint.inc:105–112,131–133` 只给人员类请求建 `conversions` 去重表；工资不在其中。`native_simulation_host_owner_ports.inc:31–33` 按请求号只读查询终态，`world_ext_economy_military.cpp:216–227` 逐行核对操作和金额上界，未消费匹配资格。两条行都能得到第一笔的实付，随后按 H1 的路径累加两次。
- 拒绝用例：在经济请求号空间内检查待结工资的正值、游标范围及唯一性；覆盖 34、40、重复号、零号及越界号。对照两个不同合法请求均应结算；不能把 Country 的独立编号或采购业务序列当作同一编号空间。

## Low：交人工裁定（M7-A03）

- L1：`gdext/src/world_ext_economy_military.cpp:158–161` 注释称关闭追踪后按请求量乐观结算；实际工资先查终态，关闭追踪在 229 行直接返回。建议按回执类别说明，避免误导维护者。
- L2：并行新增的 `gdext/tests/military_handoff_test.gd:39,60` 把外层称作「PKMI v6」「bare PKMI」。这里读的是 MILB v6，无 MDJ1 不等于裸核心；核心版本在 `military_core_catalog.h:33` 为 9。建议只改诊断命名，不改断言。

## 核查边界（M7-W08）

- [模块地图](../../architecture/module-map.md)定位入口与场景；[架构设计](../../architecture/design.md)约束日边界；[专项指南](../../architecture/feature-guides.md#军事发布帧)区分恢复要求、战损与仓网口径。日期校验、失败行唤醒等工作区变更不作为已验收项。
- 轻量核查：`python -B tools/ci/check_module_map.py` 零违规；`python -X utf8 -B tools/ci/check_save_contracts.py` 两个脚本所有者、十二个 C++ 域零违规（默认 GBK 读取失败）。静态登记检查不验证上述行级语义。
- [既有场景记录](checklist.md)中 `populated05` 及空地走廊仍有失败，不作为本轮重跑或新缺陷计数。未运行 Godot、编译、回放或 Qodo；正式验证由负责者在 [feature-status](../../architecture/feature-status.md) 记录。修复后须按新头部重新核验。


## 2026-12-14｜H1、H2、L1、L2 修复复核

复核头部 `d4117c578`，取证提交 `c9a4e7329`、`da40f77ee`。以下更新前文状态，不改写首次发现。**原 H1、H2 的具体输入已被代码拒绝，L2 已修正，L1 仍在；新增 H3 阻塞 M7-A02。** 这是独立源码复核，不是 Qodo 或当前头部运行验收。

### 原发现逐项判定

- **H1（原路径已修）**：`gdext/src/world_ext_military_section_checkpoint.inc:146–184` 对提前退出的实物赔偿、采购分支分别限态，其余行统一只允许 1、3，状态 0、2 在交换核心前拒绝。`gdext/tests/military_handoff_test.gd:132–159,183–201` 对 34、40 变异，检查拒绝原因、MILB 字节与 MDJ1 不变、次日与干净对照一致；失败态 3 可无请求号且不入账。
- **H2（同表重复已修）**：同一恢复文件 `:185–200` 对待结 POD 工资核对结算方、意图与操作配对、正金额及 `0 < 请求号 < 请求游标`，两类工资共用集合，并查人员请求集合。旧式无号职业转账单独处理。交接测试 `:160–182,202–208` 覆盖同类、跨工资类型、人员冲突、越界、错误类型和独立 Country 编号。不能据此推断跨日唯一性。
- **L1（未修，仍交人工）**：`gdext/src/world_ext_economy_military.cpp:158–161` 仍称追踪关闭时按请求量乐观结算；`:214–229` 实际先读工资终态再按 OFF 返回。两笔指定提交均未改此文件。
- **L2（已修）**：`gdext/tests/military_handoff_test.gd:39,61` 已分别写明 MILB v6 和不带 MDJ1 的 MILB，不再混称核心版本。

### H3 · 跨日借用已入账的旧工资终态（High，开放，静态证据）

**与 H2 的区别**：待结表里只有一个使用该号的请求。历史工资 A 已入账并退出 MILB，但其正额终态仍在 EQC1；本日另有同操作的待结工资 B，申请额不低于 A 的实付。只把 B 行内 `+56` 请求号替换为 A，保持状态 1、日期和游标合法，不改经济段。选择 B 实付为零的对照可直观看出账差。

1. `gdext/src/world_ext_military_section_checkpoint.inc:185–200` 的两个查重集合只来自本次待结表，A 已退出，且旧号小于游标。`gdext/src/runtime_economy_command_checkpoint.cpp:80–111` 验证的是经济段内部命令、终态和通知的一致性，经济段本身没有变动。
2. `gdext/src/runtime_economy_pod.cpp:648–662` 保存并按号返回历史终态；`gdext/src/world_ext_economy_military.cpp:217–226` 检查 B 已到期、操作相同、终态已提交和实付上限，未证明 A 仍有资格供 B 归集。`gdext/src/military_core_personnel.cpp:255–258` 可能再次记入 A 的实付。这是军事账重记风险，不是国库再次支付。未运行变异整档，未观察到正常新局自发产生该输入。
3. **建议拒绝用例**：从同日真实检查点构造上述单字段替换，覆盖 34、40，保留原单仍在途和合法未归集终态两个正例。恢复须验证本笔工资与经济原单或未消费资格的对应关系；不能简单拒绝所有已存在的终态。验证拒绝前后原世界不变，正常冷载逐日核对每笔实付只入账一次。

### 运行证据的可核范围

- `da40f77ee` 的 `Project/project-keynes/tests/runtime/military_payroll_terminal_test.gd:47–115,140–205` 逐日读取同一检查点的 MILB 与 EQC1，对照驻军工资、日账和滚动账。三笔额外的足额、短付、零付是独立 Economy 操作 40；没有把军事待结号改为旧号再冷载，也不是操作 34 的实局证明。交接测试使用合成待结表，不能代替该反例。
- [后台审计](background-audit.md#L17) 标明原始日志在工作树外的同级目录。指定工作树内未找到原件，因此**仅核对二手记录**：[后台审计第 23 行](background-audit.md#L23) 记录 `handoff02.log` 为 `MILITARY_HANDOFF failures=0`、`expand01-military_payroll_terminal_test.log` 为 75 项零失败；[清单第 463 行](checklist.md#L463) 转录五笔军饷与三笔额外实付 1 / 99658020 / 0。未独立核对原始输出、退出码或二进制版本。未运行 Godot、编译或重型测试。
