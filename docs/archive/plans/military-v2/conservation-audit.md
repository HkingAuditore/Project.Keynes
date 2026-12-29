# 军事历史修复与实物守恒审计 · 2026-12-13

范围：M0-W02、M0-A05、M4-A05。结论仅针对本次隔离树的源码及已有记录，不代替当前头部全量回归。此次未构建、未运行 Godot。主线程报告 `audit03` 与 `conservation.bat` 通过；本次没有读取树外日志，未把两项结果当成同一请求跨域对账。

| 条目 | 判断 | 还缺什么 |
|---|---|---|
| M0-W02 | FIX-01～14 均能定位当前行为与定向反例。独立缺陷有修复依据；11、14 部分由新系统替代。 | 不把历史通过等同于当前全部重跑；尤其不要把新界面接通等同于所有交互已验收。 |
| M0-A05 | 两份新增守恒测试未靠放宽数量、金额、延时或重试通过。历史代码保留了拒绝、反向和正向样例。 | 未逐提交比对全部历史断言及等待预算；另有明确的旧版入口降级分支，见下。 |
| M4-A05 | 正常采购、运输、部分成交及重复回执有实物证据。未发现可由所测正常流程稳定触发的净增发。**不建议关闭**。 | 异常经济回执与军事请求跨段一致性、按商品的恢复来源、ACTIVE 征用和正式同笔 D+1 冷载尚未闭环。 |

路径约定：`C/` = `gdext/src/`，`N/` = `gdext/tests/`，`S/` = `Project/project-keynes/scripts/`，`T/` = `Project/project-keynes/tests/`。`清单`指同目录 [checklist.md](checklist.md)，行号为审查时位置；历史运行均为清单记录。

## 先报风险：采购回执只按序号取数（高，异常恢复条件成立时）

1. `C/world_ext_military_section_checkpoint.inc:165–178` 验证 MILB 的请求身份及 `2^40 + source_id`；`C/military_core_save.cpp:626–637` 将它和 PKMI 待单逐字段、逐行对齐。这里验证的是**请求**，不是经济实扣。
2. `C/economy_runtime_persistence_read_section_core_records.inc:277–295` 将命令读入队列；`C/economy_runtime_persistence_section_restore_inventory.inc:190–216,250–264` 对购买、回执、ACK 共用非负金额与数量条件及一般校验。这里未见采购终态按请求唯一、目标匹配或与实扣逐笔对照。
3. `C/economy_runtime_military_view.cpp:431–438` 返回已提交、非 ACK 标记的首个同序号购买回执；`C/world_ext_economy_military.cpp:186–191` 用实收字段覆盖待单；`C/native_simulation_host_military_receipts.cpp:234–240` 形成成功回执；`C/military_core_personnel.cpp:233` 转交结算。`C/military_core_purchase_settlement.inc:27–48,78–118` 以请求量及金额为上限，不知道市场实扣。
4. **最小反例（静态推导，未执行）**：一张请求 1000、实扣 317 的待折叠订单，保留正确 MILB、PKMI、市场和现金，经济同号有效终态数量变为 641，实付仍为原正值。若该状态被安装，军事收到 641 而非 317，多 324；`received` 与库存或在途同步增加，所以 `reconcile_delta` 仍为 0。另一反例是同序号不同商品的两个终态调换顺序。两者均不是普通 ACK 重放。尚未证明完整存档外层允许此类状态，也没有正常运行增发实测。

**建议拒绝门槛**：先在经济临时状态验证终态唯一、有效字段及 ACK 标记互斥；跨域安装前匹配付款国、来源格、商品、请求身份、合法阶段与量价上限。仅匹配身份和上限仍挡不住 317→641，须有独立可核的实扣记录或同一权威提交证明；若需新续算数据，先定义版本和整组安装契约。加入上述拒绝例、异号同单正例、合法短成交及零成交；拒绝时旧世界各段字节、现金、库存、在途和待单均不变。不得把拒绝变成吞单或补购。

## M0-W02：逐项证据

| FIX | 现有实现 | 可区分旧错误的检查；历史依据 |
|---|---|---|
| 01 | `S/ui/military_conflict_projection.gd:138–168` 区分缺字段、空数组、探测失败 | `T/military/military_map_pick_test.gd:246–283` 校验调用次数、错误类型、未来帧、不污染原帧；清单 273。 |
| 02 | `S/rendering/military_render_feed.gd:189–197` 几何未变仍刷新进度 | 同测 286–308：拓扑版本不变，feed 和 ribbon 同时变化；清单 273。 |
| 03 | `S/ui/military_conflict_projection.gd:90–108` 按实际攻方确定主语 | `T/military/military_peace_window_test.gd:128–146` 攻守换位、双向接触不取最大进度；`d0176fdab`，清单 292。 |
| 04 | `S/ui/military_conflict_projection.gd:168–197` 按战线身份聚合 | 地图拾取 258–265：同区异号两行，同号两边一行，错长拒绝；`c082cb8b0`，清单 280。 |
| 05 | 同文件 138–197、201–208，战线及日志按战争筛选 | 地图拾取 253–257、议和 150–160、`T/runtime/military_front_publication_test.gd:141` 非目标战争零行；清单 280。 |
| 06 | `S/rendering/military_render_feed.gd:539–568`、`military_map_layers.gd:596` 显式控制方 | 地图拾取 305–308、468–487 及原生发布 140–148：控制优先、双方同号、换帧无旧控制残留；清单 280。 |
| 07 | `C/military_core_war_section_area_missions.inc:105–130` 路径分配不覆盖长期任务 | `C/military_core_area_selftest.inc:30–32,51–61` 内部寻路保留任务，明确改派才撤销；`62a72b34f`，清单 274。 |
| 08 | `C/military_core_commands.cpp:710–730`、区域任务 8–14 排除被接管成员 | 区域自测 37–50，原生发布 223 起：新姿态不被旧任务夺回，军团成员单队命令受限；`stance01red`→`stance02`，清单 320。 |
| 09 | 区域任务 105–118：无攻方目标用己方目的地，寻路失败清旧路径 | 区域自测 30–32 验有效目标与路径，不只检查 HOLD；清单 274。 |
| 10 | 区域任务 16–42：按国家排序、切换时独立额度 | 区域自测 26–36：一国饱和不饿死另一国，延后者优先；清单 274。 |
| 11 | `C/military_core_corps_reinforcement.cpp:203` 全国军团补员 | `C/military_core_selftest_section_corps.inc:365–405` 排除学员、冷载待批、失败归还、远格补员不重复；171–225 训练到达及全损重建。`66ce3ef5b`，清单 296；非整图经济证明。 |
| 12 | `C/world_ext_military_section_contacts.inc` 到 `S/ui/military_view_model.gd:608` | 原生发布 133–160 对国家、对手、渲染双向边及工作区，不以合成 UI 代替；清单 273、280。 |
| 13 | `C/world_ext_military_section_contacts.inc:85–94` 发布分类原因；`C/military_core_supply_network.inc:518` 起按剩余分配 | `C/military_core_network_selftest.inc:303–320` 区分载运物资、过载、物理运力与在途占满；`T/military/military_front_command_destination_test.gd:47–52` 检查缺口及清除；清单 298。 |
| 14 | `S/ui/components/military_workspace.gd:400` 切换工作区 | `T/military/military_workspace_routes_test.gd:27–51` 异常进团、档案、车队展开与定位；原生发布 149–160 验真实告警跳转。清单 411，非全地图操作 QA。 |

## M0-A05：断言与重试边界

- `C/military_core_selftest.cpp:681,690–692,766` 实际调用区域、军团、训练和网络自测；地图拾取 67–77 实际调用数据来源及进度测试。原生发布 43、250、310、394 在指定日检查已发布边界，等待不是重复提交命令。清单 298 的首次超界和后次独立诊断分开保留，不能以前者通过计。
- `arrival02` 旧夹具 D1 两笔现金正确，收盘库存错误，D3 实付 1542 而非 6960。`C/economy_runtime_stage_execution_section_epoch_stage_loop.inc:115–118` 结算后仍有家庭交易；`Project/project-keynes/data/economy/consumption_plans/merchant_household.tres:29` 包含原三种建材。`T/runtime/military_conservation_test.gd:71–123` 换成家庭消费计划不使用的三种目录商品，保留市场开启、同日重复、641/317/零成交、精确向上取整实付、收盘 1359/0/777、冷载后 718/0/777，新增 D3 期初检查。此为隔离干扰，不能反推旧差额全部去向。主线程报告 `audit03` 通过。
- `N/military_conservation_test.cpp:34–74` 校验错商品恢复拒绝且旧状态不变、逆序短成交、拒绝携正值、零付款、冷载重复不变、指定日到货；不用重试等到满足。主线程报告 `conservation.bat` 通过。
- `C/world_ext_military_economy_ingress.inc:84–102` 仍有 legacy 混合批失败后仅提交非人员通道子集的分支；条件并非只限“不支持 opcode”。它不是新增测试重试，也非 ACTIVE 正常入口。未比对该分支引入历史，不能断言全项目零重试。建议单测容量拒绝不得借兼容分支改变有效业务集。

## M4-A05：按交接点核对

核算单位为原始商品数量；需求折算、运力重量、预算、订单及战账不是实物。按商品分别核对市场净扣、已成交待折叠、库存、在途、已耗、归还和截获。纯内部转移两端应抵销；国家之间截获一减一增。`C/military_core_logistics_section_requisition.inc:120–146` 为总量恒等式，不能单独识别等量串货。

| 边界 | 已有保护及证据 | 未覆盖或残余风险 |
|---|---|---|
| 经济扣货及付款 | `C/economy_runtime.cpp:262–310` 取申请、库存和可支付量下限，同序号终态去重；`C/economy_runtime_country_transactions.cpp:675–709` 核付款、扣市场并付商户。`audit03` 逐商品及国库交易对照。 | 直接提交经济命令，不是 ACTIVE 同一军事请求贯穿两域；未独立逐商户核收。 |
| 回执与 ACK | `C/economy_runtime.cpp:225–261` standalone 最多保留 256 个已确认标记；`C/military_core_purchase_settlement.inc:27–48` 按订单移除，重复无效，拒绝和零付款不入库。清单 395 的异常 MILB 拒绝及冷载与本次专项互补。 | 超出标记窗口不承诺永久去重；旧序号重新扣款不等于军事重复入账。经济终态矛盾见首节。 |
| 仓、载运物资、运输 | `C/military_core_supply_network.inc:76–85,305–349` 拆仓转移，先减仓再同格交付或生成运单，专用载运品扣减记耗；`C/military_core_logistics_section_convoys.inc:191–224,302–333` 卸货、交付、截获。网络自测 426–437、457–488 拒绝重复运单、虚增、溢出；和平或受阻仍保有实物。清单 457 的 `rolling01`、`arrival01`。 | 同量替换为另一合法商品且不造成键冲突，总量守恒仍可能通过；`C/military_core_save.cpp:450–502` 重建的是总量，并非逐商品来源。须分清串货与净增发。 |
| 训练、维护与消耗 | `C/military_core_logistics.cpp:338–374,496–511` 装备剩余按实物回存、移交先移除旧持有；`C/military_core_maintenance.inc:258`、`C/military_core_logistics_section_consumption.inc:214` 实扣；`C/world_ext_military_digest_section_intents.inc:196–200` 消耗观察不二次扣库。采购自测 298 及清单 395 的训练截获。 | 尚未同日贯通取消训练、维护、仓运和市场实扣的逐商品冷载账。 |
| 实物赔偿 | `C/country_core_treaty_transfers.inc:46–48` 同量转移；`N/military_treaty_goods_receipts_test.cpp:93–144` 错配、重复、逆序、部分、零成交、旧条约拒绝；清单 407。 | 历史 7 记成 14 是战账重复，不能等同国库实物翻倍。需同一条约双方实库和战账逐笔对照。 |
| 征用 | `C/military_core_personnel.cpp:310–320` 正实扣才记期限，未见该分支凭意图加库存；`N/military_requisition_test.cpp:30–61` 及清单 407。 | `C/world_ext_military_digest_section_intents.inc:201–220` 传格号，`C/economy_runtime.cpp:187–198` 按市场号扣；共享市场二者可不同。`C/world_ext_military_economy_ingress.inc:28–36,230–277` 的 POD 列表不含 REMOVE_STOCK。风险为错扣、未执行或无对应实收，不是已证实增发。 |

**关闭前最小验证**：同一请求记录 `(国家, 序号, 来源格, 市场, 商品, 实扣, 实付, 去向)`，在待执行、已扣未折叠、已折叠未 ACK、已 ACK 四处分别冷载；与连续运行逐日对照。加入共享市场格号不等于市场号、零/短成交、同额异号、错商品、重复终态、跨域数量矛盾及失败原子性。分别记录正常运行与异常存档拒绝结果，不用场景通过或全局总账替代。