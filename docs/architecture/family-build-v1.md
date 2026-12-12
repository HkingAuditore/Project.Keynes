# 家族构筑 V1 · 本地开发试玩记录

2026-12-13，分支 `codex/family-build-v1`。这不是已验收版本。没有推送、PR 或主干写入。用户试玩和授权合入是两个独立关卡。

## 运行

在此工作树的上级目录双击 `Play-Family-V1.cmd`。它指向本机 Godot 4.6.2 和本工作树的 `Project/project-keynes`，使用内置 Vorbis 音频（`PK_AUDIO_FORCE_NATIVE=1`），存档写入同级 `playtest-saves`，日志在 `playtest.log`。不要用主工作区的扩展覆盖这里的 Windows template_debug DLL。其他机器须按仓库构建说明初始化子模块、编译、导入并重新烘焙。直接在编辑器运行而未指定上述变量时，可能使用默认存档目录并尝试加载未安装的 FMOD。

[基线清单](family-baseline.json) 记录 `bdc208c19` 的本地迁移，哈希对应引入时的文件字节，并非后续提交或行尾归一化后的哈希。金本位目录、候选规则与旧目录身份不同；请新开世界，不要覆盖旧档。不做银到金的存档重映射。现有候选记录仍保存身份、效果列表、状态和代数；飞轮复用进度、层数和共享到期日。草稿、钉选与观察记录不参与模拟哈希。

## 试玩顺序

1. 新开局后点城市上方的家族纹章。观察三张牌、展开详情、收起看图，再次打开同组；首次揭晓可跳过。选择一家，在命令成功且新家族身份出现后观察收束。对比图在工作树上级目录 `before/founding_1280x720.png` 与 `preview/founding_1280x720.png`，`preview/reveal.webp` 为 Godot 固定帧录制的无声动图，不是帧耗时基准。
2. 城市检查器进入家族，按名字、特性或效果搜索，钉选至多三家，关闭检查器。分别试折叠、定位、档案、布局。联动消息目前只在钉选卡观察，悬停看会话记录。
3. 从布局点多个目标；或先选目的地，再从同一出发地换家族。点「规划」保存草稿，换位置后再点草稿，确认重新询价、没有自动下单。命令提交后留在派遣页。
4. 「规划」菜单可在路线、分布、目标适配、联动来源间切换。源/主/本/支分别表示起源、主城、二者重合、分支。◇ 是有协作来源而非已兑现；△ 表示仍缺来源，– 表示无相关组合行，? 表示没有同日可用信息。联渠共耕标出本次采用的「渠」及连接线，不列举全部潜在来源。仍需人工核对实际地图位置、视野切换、图层时序与长文本。
5. 分别在立族前、进度未满、满层时保存再恢复，比较候选、进度与到期日。重开界面不应重抽。三条路线不是固定发牌；以下原生夹具可直接复现规则，并非三个可玩存档。

## 可复现验证

在仓库根运行 `python tools/family/audit.py` 生成[正式目录审计](family-catalog-audit.md)，`python -m unittest tools.family.test_audit` 检查正式目录及畸形输入。审计记录 69 效果、98 特性和 345 条分档文案，未对每一条原生执行路径做数值等价证明。

在 Godot 工程目录执行 `godot --headless --script res://tests/ideology/ideology_target_selector_test.gd`。该入口调用原生 `economy_runtime_lineage_build_tests.inc`：

- 商路织造：自身商驿不协作，加入两个异家商驿仍只计算一次，累计后 1 层余 2，失去条件再到货只加 1。
- 联渠共耕：洪泛平原技能单独 +200bp，两个邻格有雨后与水利共同 +500bp；跨境和无河来源均无效，来源失效不得保留旧地块。
- 同乡远拓：第 10 日普通晋升到期日 250；从协作母城真实落户并有拓荒者后到期日 295，后续普通晋升不得缩短。

其余入口同样加 `--headless --script res://tests/` 前缀：

| 脚本 | 结果或覆盖 |
|---|---|
| `family/family_build_draft_test.gd` | 加 `PK_DRAFT_MATRIX=1` 跑 1000 组；本轮样本 3000 张零空卡，574 双效果。另测空池、单合法项、无效策略。未完成引导增益 A/B。 |
| `family/family_build_presentation_test.gd` | 345 条分档、双向需求、钉选上限、重用身份、来源分拆通过。 |
| `family/family_founding_offer_runtime_test.gd` | 玩家选择与候选恢复通过。 |
| `family/family_founding_dialog_ui_test.gd` | 揭幕与窗口交互通过。图形模式设置 `PK_CAPTURE_FOUNDING_QA=1`、`PK_CAPTURE_DEAL=1` 并加 `--fixed-fps 24` 可采集。 |
| `family/family_synergy_and_multi_effect_test.gd` | 44 项通过。 |
| `family/family_colonization_runtime_test.gd` | 388 项通过。原夹具仍用已不存在的面包、鞋履和芦苇束；以编译目录与实际货单为依据改为谷物、精制衣物和黏土，并断言夹具引用存在。 |
| `country/colonization_multi_dispatch_ui_test.gd` | 桩控制器下同地点换十家、同家族换十地、图层保留、拒绝错家族响应、草稿恢复与连续派遣通过。 |
| `country/colonization_workbench_ui_test.gd` | 功能断言通过；退出有 CanvasItem、字体及 ObjectDB 清理报告。立族对话框退出也有 ObjectDB 警告。 |

## 验证边界与阻塞

- 原生构建和图形主菜单启动通过。黄金确定性测试修复了测试驱动根据帧数选择回答日期的问题，未更新黄金值。基础 committed replay 通过；矩阵 save2、calendar5、multicountry5 的原始/重放/保存/恢复通过。military20 的领地可见日、后台视野、移动日三项失败，未查明原因。不同阶段执行的结果不替代最终 HEAD 全回归。
- `run_regression_checks.py --import --roundtrip` 因 31 个文件超过行数限制提前停止。另有 C++ 依赖总数 2151 > 2149、绑定清单漂移、架构单测失败（唤醒检查、绑定清单及 Windows 缺少 clang++/g++）。未调整任何基线。Windows 缺少 getloadavg、fcntl；WSL 负载测试通过，Factory 211 项中 5 项因缺 /bin/zsh 出错。
- 尚缺代表性长期模拟中位/P95、动效 GPU 帧时间、全国统一管理和非钉选通知、完整地图覆盖与会话导航恢复、三条路线真实玩家端到端试玩。图形启动采用原生音频后端，实际听感未经人工确认。需复核日切换时地图分布刷新；交易事件仍有遍历分支的旧路径。
- 无 Qodo、远程 CI 或最终合入授权。不得把本地通过的专项测试解释成整体交付通过。
