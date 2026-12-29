# 采购回执：317 改为 641 会不会入账？

2026-12-14 · military-v2 隔离树静态复核。行号来自工作区，含并行新增的 PKEC 拒绝校验。未编译、未运行、未改存档。以下 `C/` = `gdext/src/`，`G/` = `Project/project-keynes/`。

## 结论

**不能把“经济回执行能读回 641”写成“正式冷载已凭空多收 324”。** 当前代码能证明的是：缺少对成交数量与实付款的独立逐单核对；影响取决于改的是哪种数据、保存时订单是否仍可领取。

| 输入或时点 | 静态判定 |
|---|---|
| 直接改正式存档中 PKEC 的字节，其余原封不动 | 不生效。PKSV 逐节 SHA-256 和 ECP2 内容校验先于业务恢复。 |
| 独立 PKEC 夹具 D1，序号 202 的成交量 317→641，原正额付款不变 | 仍满足现有回执行形状检查，读回值会参与经济状态哈希。该夹具没有匹配的正式军事订单，不能据此断言军需入库。 |
| 同一候选快照中确有未折叠的军事采购单、原单可领且通过各层校验 | 若请求 1000、实际付 `P > 0` 且不超预算，按现有折叠逻辑将接收 641 而不是 317，多 324；军事开支仍为 `P`。不会因读取回执再次扣款。此为条件推导，尚未证明正常 ACTIVE 存档出现该窗口。 |
| 军事已收货，ACK 在途，经济仍留 38 | **不会重记**。军事已删除对应订单和待折叠行；ACK 只清理。独立经济 ACK 墓碑携带正量也会被拒绝。 |
| 只改 MILB 请求数量，PKMI 核心订单不变 | 恢复拒绝 `pkmi_purchase_receipt_invalid`。这是原始请求一致性，不是成交真实性。 |

## 正式存档和身份链

1. **同一边界，三段数据。** `C/native_simulation_host_environment.cpp:52`、`C/world_ext_simulation_host_save.cpp:724–728` 导出 `pkmi`（MILB v6 包 PKMI v9，尾接 MDJ1）、`bytes`（PKSR 内含 EQC1）和 `economy_ecp2`。`C/native_simulation_host_persistence_section_write_bundle.inc:58,308–315,444–445` 明确当前不再把 ECP2 重复嵌入 PKSR。`G/scripts/game/save_modules/{country_state.gd:51–68,economy_state.gd:19–45,simulation_state.gd:27–44}` 分别恢复；PKSR 恢复也接收外部 ECP2。PKEC 是 ECP2 命令域中的分块，不是第四个独立 PKSV provider。见 `C/runtime_economy_ecp2.cpp:366–367`、`C/economy_runtime_persistence_section_ecp2_authority.inc:316–361`。
2. **原单。** `C/military_core_purchase_settlement.inc:14–25` 分配 `source_id`；`C/world_ext_military_digest_section_intents.inc:160–191`、`C/world_ext_military_economy_ingress.inc:117–149,211–218` 取 `S = (1 << 40) + source_id`。军事采购 `kind=6, authority=4, opcode=37`，**用 MILB 的 sequence（行内 +48）关联 EQC1 request_id 和 PKEC sequence，不用 +56 的人员请求号**。MILB +32/+40 是请求数量和现金上限。`C/world_ext_military_section_checkpoint.inc:166–179,211–219`、`C/military_core_save.cpp:626–637` 验证桥和核心请求逐一相等，未读取经济成交。
3. **成交。** `C/economy_runtime_owned_bridge.cpp:354–381` 保留采购序列；`C/economy_runtime.cpp:262–308` 按下单量、市场库存和执行时可买量取最小值，按成交价计算成本，经 `coordinate_country_treasury_spend` 成功后把 `quantity, paid` 写给 38。`C/economy_runtime_persistence_write_section_core_records.inc:346–365` 的命令记录是 76 字节，+12 序列、+20 付款国、+28 格、+32 商品、+36 成交量、+44 实付。**不能拿请求预算、当前市价或国库余额差倒算历史成交量。**
4. **EQC1 v4 不是第二份成交账。** `C/runtime_economy_command_checkpoint.cpp:21–59,81–133` 保存队列、通知及终态；`C/runtime_economy_pod.cpp:595–625,647–654` 提交后清空原命令，终态保留结果类型和 `payroll_paid`，后者只用于工资 34/40。采购 37 的 `outstanding_receipt=38` 仅证明可核销，不含成交量、实付或执行价格。`C/runtime_economy_ack_contract.h:25–51` 校验 ACK 身份，不能证明 317 或 641。
5. **领取。** `C/economy_runtime_military_view.cpp:431–440` 按 38、序列、非墓碑和提交日取值；`C/world_ext_economy_military.cpp:176–192` 只为等待中采购行覆盖数量和金额；`C/native_simulation_host_military_receipts.cpp:231–252,277–288` 发出回执并移除已决行。`C/military_core_purchase_settlement.inc:27–78` 找 `source_id`、删除原单，数量和金额分开封顶，正正才记库存或运输和开支。因此 `641 < 1000` 不能被数量上限挡住；内部收货账与库存一起增加，内部守恒也未必报警。
6. **ACK 与窗口。** `C/world_ext_military_digest.cpp:524–547` 折叠后排 D+1 ACK；`C/economy_runtime.cpp:225–261` 区分独立模式墓碑和 ACTIVE 删除。`C/native_simulation_stage_economy.cpp:639–644`、`C/native_simulation_host.cpp:389`、`C/native_simulation_host_military.cpp:151–183` 表明通常经济先执行，军事随后折叠。经济 epoch 仍开时会跳过读取，38 也受提交日限制；这些分支存在不等于正式保存恰能捕获“已成交未领取”。必须在**同一份**存档同时看到可领 38、同号未决军事单和 EQC1 终态，不能把不同天的证据拼在一起。

## 现有校验和证据边界

- `G/scripts/game/save_container_reader.gd:61`、`C/runtime_economy_ecp2.cpp:498–504`、`C/native_simulation_host_persistence.cpp:146–154` 分别保护容器节、ECP2 内容及 PKSR。`C/economy_runtime_state_hash_section_deterministic_digest.inc:401–413` 混入数量和金额；哈希变化不是逐单结算凭据。
- `C/economy_runtime_persistence_section_restore_inventory.inc:189–213` 已新增序列唯一、付款方句柄形状、格/商品范围、日期、零零或正正及墓碑检查。317 和 641 都是正数，单改数量不违反这些条件。`C/economy_runtime_restore_scratch.cpp:161–198` 核对恢复快照及账本，不是将 38 与付款凭据逐单核对。
- `G/tests/runtime/military_conservation_test.gd:79–100` 的 201 是 bows 足量 641，202 是 stone_spears 请求 1000、库存 317；二者不同商品、不同价格。`G/tests/runtime/military_purchase_integrity_test.gd:55–101` 覆盖独立恢复与墓碑；`gdext/tests/military_conservation_test.cpp:22–58` 则向核心直接传入 317/3170 和 641/6410。**3170 不是已证明的正式档实付**；两套测试均不能替代跨段验收。

## 最小修复与验收顺序

1. **先判是否存在可领窗口。** 在正式 ACTIVE 真实部分成交前后逐日只读同一 `poll_runtime_save` 结果，按 `S` 对照三段。分别记录：待执行 37、已成交未折叠、已折叠待 ACK、已清理。若只捕获待 ACK，验证次日不增货、不重复扣款；不得将其标成未折叠复现。另验零成交、拒绝终态、同商品不同号、冷载后首日和 ACK 后次日。
2. **不改格式能做的事：** 在宿主候选恢复阶段按 `S` 校验阶段互斥，排除同号待执行 37 与可领取 38 共存（否则 `economy_runtime.cpp:263–264` 会当作已执行而跳过真采购）。对确实可领的军事单校验付款国完整句柄、格、商品、数量及现金上限，拒绝异常而非静默截断。允许合法已折叠待 ACK、零成交和独立经济请求；不要要求每条 38 都有军事订单。**这仍不能识别上限内的 317→641。**
3. **要拒绝该正值替换，最小可靠增量是独立成交凭据。** 在 37 实际结算处将同次实际扣货量、实付和来源身份随执行结果写入 EQC1 采购终态（或绑定这些字段和 `S` 的版本化摘要），不要从待验证的 38 回填。更新 EQC1 版本、通知一致性及候选恢复校验。宿主在安装前核对 ECP2 的 38 与该凭据；领取前再核对原单身份。若正式流程能严格证明不允许未折叠窗口，可改为拒绝该非法阶段组合，避免新增格式。两者都不以当前价格、超时或重试兜底。
4. **验收要区分拒绝层。** 原始损坏档应被外层完整性检查拒绝；业务回归另用生产编码器生成结构有效但成交记录不一致的候选数据，要求专用拒绝原因且原世界、待单、已付、库存、运输和 ACK 状态不变。合法 317 只收一次，现金以真实 `paid` 为准；合法另一笔 641 仍可通过。当前没有正式整档运行证据，不宣称复现或修复通过。
