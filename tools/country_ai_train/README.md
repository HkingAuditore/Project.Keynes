# 国家 AI 反事实训练（实验性）

默认 `RULES`，不随游戏分发实验权重。`SHADOW` 只做对照，`HYBRID` 只有在整组特征都落在训练范围、相对基准的预测收益超过验证集误差门槛时才改选。它们与是否控制外国的 `PK_COUNTRY_AI_MODE=ACTIVE` 是独立开关。模型只在初始化时加载。PKAW 3/PKAI 7 整体恢复，旧档、模式或内容哈希不符均拒绝；不要覆盖玩家存档。

## 复现（仓库根目录，PowerShell）

先按 [源码构建说明](../../docs/build-from-source.md) 编译调试扩展，确保 Godot 的类缓存已导入。设置 `$env:GODOT_BIN` 指向 4.6 的控制台程序。只在独立的虚拟环境安装 NumPy；不需要训练框架或显卡。

```powershell
python -m venv tmp/ai-env
$py='tmp/ai-env/Scripts/python.exe'
& $py -m pip install numpy
$dir='tools/country_ai_train'
$project='Project/project-keynes'
$build=& $py $dir/content_identity.py $project
& $py -m unittest discover -s $dir
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --out tmp/ai-groups --build $build --seeds 723 721 722 725 726 727 --day 34 --workers 3 --seconds 1080
& $py $dir/train.py tmp/ai-groups tmp/ai-models
& $py $dir/risk.py tmp/ai-groups tmp/ai-models tmp/ai-risk.json
& $py $dir/benchmark.py --godot $env:GODOT_BIN --models tmp/ai-models --out tmp/ai-paired --groups tmp/ai-groups --seeds 722 --days 95
& $py $dir/audit.py tmp/ai-groups tmp/ai-models tmp/ai-paired
$env:PK_TEST_MODEL_DIR=(Resolve-Path tmp/ai-models).Path
& $env:GODOT_BIN --headless --path Project/project-keynes --script res://tests/runtime/runtime_country_ai_test.gd
```

`--build` 必须取自已导入工程的 `content_identity.py`。离线采集仅支持桌面调试版，要求 `.godot/extension_list.cfg` 只加载 dots_ext，按当前主机 `[libraries]` 的唯一调试项校验二进制及 `sources.json`，不是手填分支名。采集、扫描及配对运行复查它们和实际脚本、数据。不要将其他平台编译物或 release 版冒充该调试版。`paired.json` 记录 `native_build`，缺少对应指纹的旧配对不能验证真实构建。工具另记录分叉驱动、日驱动、连续性检查和地图国家初始化器的哈希。不要合并不同构建的样本。`--day` 是干预日而非存档日：普通难度按 `(day+slot)%5==0` 匹配三个外国槽；`--day 33 32 34` 分别干预槽 2、3、1，每组只干预一个国家。无对应槽、重复日期会被拒绝。采样日和 +30/+90 天必须实际发布该国记录。脚本生成 40×28、三个外国的独立世界，写入实验目录的 `manual_3.pksv`，存档进程继续按 RULES 运行至干预日之后 90 天，记录未读档的 `reference` 和三个时点的 `window`。每个方案启动一个新进程加载同一份快照，后续按原版策略运行。只允许专用目录，不能传玩家存档目录。每个完整方案落盘后可续跑，整组完成才写 `group.json`。恢复检查点时核对原始日志。训练前再次校验活跃采集目录的快照、逐臂日志和原版逐日证据；有未结束、矛盾或混入冻结组的实验目录就停止，不用文件通配符静默跳过失败窗口。异常、拒令、状态漂移、未完成窗口不作为有效训练结果。采集超时只中止离线实验，不改变运行时决策。选择不同干预日时复用输出根目录即可。测试种子不参加参数选择。只接收分叉 schema 5（trace 标记 `branch3`），PKML 文件格式 1、2 或 3、输入特征版本 3。旧模型及旧采样不可改头复用。每条分支核对干预前已提交指标，原版分支另与连续时间线整行对比（排除 trace）；没有连续参考的旧组必须重新生成，不能修改版本号复用。`country_ai_perf.gd` 继承生产采样入口并共用分叉的地图配置。可用 `--groups` 强制核对连续 RULES 参考；给出的每个种子都必须有已覆盖的干预日。

### 新世界盲测（不得重训）

新采集在原有构建标识后附 `src1`：按工程相对路径和内容计算 `scripts/`、`data/` 文件树的 SHA-256（忽略 `.md`、`.uid`）。Godot 预烘目录失效时可能直接读取源文件，因此只记录 `sources.json` 本身不够。扫描与分叉需同一源版本，采集每个原生进程结束后重新核对；内容变更时保留失败目录，不要将旧样本改签为当前版本。仍需调用者固定原生扩展、Godot 和工程配置。没有 `src1` 的历史数据只供离线诊断，不得用于新登记或跨版本续采。

以下示例假定 `$groups` 为含三个集合的冻结样本，`$models` 为其原始导出，`$eval` 为不存在的独立目录。必须保存登记时打印的哈希，验证时使用该值而非重新从目录计算。种子必须是从未参与此模型数据集的测试世界；示例种子已用于实验，不应作为后续新模型的最终保留集。每步只有退出码为 0 才可继续。

```powershell
$seeds = 1011,1019,1020
$hash = & $py $dir/blind.py $groups $models $eval --register @seeds --day 184 --days 365
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --seeds @seeds --day 184 --out $eval/branches --workers 3 --seconds 480
& $py $dir/blind.py $groups $models $eval --verify $hash
& $py $dir/benchmark.py --godot $env:GODOT_BIN --project $project --models $models --groups $eval/branches --out $eval/paired --seeds @seeds --days 365
& $py $dir/blind.py $groups $models $eval --verify $hash --annual
& $py $dir/annual.py $groups $models $eval --verify $hash
```

`blind.json` 只计算所有方案的离线排序，不计入正式决策；`annual.json` 从五组原始性能、命令、预测记录复核支持、改选、耗时及预先登记窗口。若某国在观察窗口之前已有改选，后续同世界参考不再是相同输入，整组不输出配对窗口收益。性能 CSV 逐日从实际提交时间戳重算间隔并校验预热与末日边界，不剔除极慢日。每世界一个干预日，不按候选臂扩充有效样本数；至少 30 个世界才为窗口差值按世界配对重采样 10000 次计算 95% 区间。该区间不是年度发展评分或灾难率证明。任一关卡失败、缺组、命令拒绝或原版冷恢复不一致，不得从样本中删除后宣称通过。

### 年度发展与风险观察（诊断 v1）

`annual.py` 重读原始 CSV 并执行 `blind.py` 的完整核对，不从已有汇总推断结果。新登记包含评分、整数推理复核与度量代码的 SHA-256，登记后修改这些脚本必须重新设计实验，不能改写登记。过去未绑定估计器的实验只作回顾性诊断。输出 `development.json`，不授予发布许可。

- 前 5 日预热，随后每个外国按真实决策日采样，365 日每国 73 条。缺日、重复、乱序、国家句柄变更、拒令、缺失经济摘要或技术观测均拒绝，不得删异常国家或用初始日零人口推断灭亡。
- 每国使用同世界 RULES 第一次有效观测（第 2–4 日）的参考值。设 `R(x,b)=x/(x+b)`，同量纲参考值为 `b`。每个观测先算六轴，再按 25/20/15/15/15/10 加权到 0–100，按日、外国、世界分层等权。生存为相对人口与非饥饿比例均值；生活为满意度及必需品满足度均值；财政为相对非负现金与封顶 360 日的储备达成度均值；经济为相对人均收入；研究为完成数、里程碑数与累计进度的 R 值均值（参考分别 1、1、10⁷）；领土为相对格数。此为版本化离线指标，非运行时选策公式。
- 发展变化按每世界相对 RULES 的百分比等权；至少 30 个独立世界才计算配对 95% 区间，要求均值 ≥5% 且下界 >0。风险信号是观察期内至少一次零领土、饥饿比例 ≥25%、现金非正的国家占比。它们不能替代逐日的灭亡、饥荒、财政崩溃事件，`authoritative_safety_verified` 恒为假。指标阈值达成不等于正式验收。
- 仅需诊断阶段耗时时，给 `benchmark.py` 追加 `--waterfall`，逐模式执行 `python tools/country_ai_train/day_cost.py <模式目录> --days 365`。每次运行独立输出原生 `waterfall.csv`。`day_cost.json` 按日汇总全部尝试，并对照提交间隔列出最慢日期；`d.country` 包括国家模块和决策，并非神经网络独占 CPU 耗时。所有阶段是后台墙钟时间，不含各尝试外等待，不能按差值推断具体原因。带插桩运行不作为正式性能验收；发生吞吐失败时只可分析该目录，不跳过失败继续汇总。

## 分叉连续性硬检查

`collect.py` 在原版分支逐日核对干预日到 +90 日（含两端）的八个已发布黄金域、整体经济哈希、AI 记忆、跨日贸易规划、业主营运资金预留、投资稀疏筛选回退及近似算法冷却剩余期数。PKEC72/ECP2 71 起，历史供应商报价也通过完整经济哈希核对；PKEC73/ECP2 72 起还核对企业期望与已获资金需求、生产与建筑预留。旧构建记录不可混入。额外检查三个时点国家记录，记录双方各 91 个 SHA-256。只比较有明确逻辑语义的字段，不比较进程累计命令统计或耗时。没有通过的组不能交给训练器。旧 schema 3/4 样本必须重采。即使采集格式相同，PKEC、ECP2 或原生二进制不同也不能拼接或作为当前构建的验证依据。原始存档与日志留在各实验目录。

```powershell
& $py $dir/continuity.py --godot $env:GODOT_BIN --project $project --seed 942 --day 63 --baseline 0 --out tmp/cold942
& $py $dir/continuity.py --godot $env:GODOT_BIN --project $project --seed 940 --day 2879 --baseline 1 --verify-packet --out tmp/cold940-land
& $py $dir/continuity.py --godot $env:GODOT_BIN --project $project --seed 940 --day 3104 --baseline 1 --verify-packet --out tmp/cold940-trade
```

`--baseline` 必须来自该日候选包的原版索引，不能假定保持就是原版。`--verify-packet` 限训练种子，连续分支仅观测，恢复分支只执行原版，`packet.json` 记录完整候选与三时点结果对照，`comparison.json` 独立记录各字段首次分歧日。两项都通过才算一致。不要用更长超时或更多重试绕过失败。

## 增加独立验证世界

`$groups`、`$models` 必须是同一实际构建的冻结数据和模型；`$panel` 必须是新目录。先登记，独立保管输出的 SHA-256。采集在启动模拟前检查协议和完整版本，不允许另传日期或种子。脚本或预烘焙改变时不要改写旧协议或拼接组。

```powershell
$hash = & $py $dir/validation_panel.py $groups $models $panel --register 1122 1123 1124 --day 184
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --validation $panel/protocol.json $hash --out $panel/branches --workers 3 --seconds 440
& $py $dir/validation_panel.py $groups $models $panel --freeze $hash
& $py $dir/train.py $panel/combined $panel/models
& $py $dir/validation_panel.py $groups $models $panel --audit $hash
```

每一步退出非零就停止。冻结前重新读取原始存档、逐臂日志与连续性证明。`sensitivity.json` 在相同扩展验证面板复算新旧三个模型的 Q12 风险门槛；`omit_q12` 按整个世界剔除，`above_half_margin` 统计被剔除世界的最大标签误差超过剩余面板半门槛的臂数。仅供判断门槛对世界构成的敏感性，不选择较低门槛，不构成独立测试。

协议同时锁定训练、采集、评分及审计工具摘要。两次训练使用相同开关；例如都加 `--all-pairs`。实验开关在保持相对和原版相对拟合之外增加第三次拟合，完整快照分批，按窗口等权，绝对 Huber 和共同可观测的全部无序臂对差分 Huber 各半。沿用量化后的验证损失选择，平局保留在先方法。`common_observed_axes_v2` 只在所有臂都观测到的输出上比较实际与预测效用；轴内取可用分量平均，缺失整轴时重新分配权重。不要将该离线强制排序与真实游戏含性格、整数截断、回退的评分混用。

## 可选的保持相对预测（PKML 2）

`train.py GROUPS MODELS --robust-head --contrast` 在同一初始化方法下增加相对拟合，仍按量化验证误差选择各网络，平局保留在先版本。只在这项拟合胜出时导出 PKML 2；同目录可以同时有格式 1 和 2。格式 1 直接使用原预测。格式 2 先用同包各自的原始输出减第 0 臂输出，再截断为有符号 INT16。第 0 臂是保持现状，不一定是 RULES。训练时用隐藏层与保持臂的差值初始化读出层，Huber 梯度同时回传至两臂。不可拆包，不把未观测列补成零监督。风险、支持范围与稳定择优逻辑不变。`world_cv.py GROUPS OUT --contrast --exhaustive` 额外给出只减去保持预测、不重新拟合的 `centered_only` 对照，及排除已知零保持臂的 `alternative_mae`。

一次完整的无标签实机轨迹核对（仅训练种子，不用于拟合或发布）：

```powershell
& $py $dir/survey.py --godot $env:GODOT_BIN --project $project --build $build --seeds 1111 --days 370 --out tmp/contrast-scan
& $py $dir/benchmark.py --godot $env:GODOT_BIN --project $project --models $models --seeds 1111 --days 365 --waterfall --out tmp/contrast-trials
& $py $dir/packet_audit.py tmp/contrast-scan/survey.json $models tmp/contrast-trials
```

完整扫描包含预热 5 日。逐个检查同构建 RULES 观测、模型哈希、性格、议程、候选目标、输出、评分与范围回退。正式改选后不再假设后续 RULES 特征与模型世界相同。该诊断不能替代反事实标签验证或无插桩计时。PKML 2 `.vectors` 每行在 160 输入与 32 原始输出后另有首臂标记和 32 维差值输出，不能以状态相同替代窗口边界。禁止手改旧模型版本。变更实验程序前应保留旧脚本以复核已经登记的面板。

## 可选的分行动通道训练

```powershell
& $py $dir/channel_evidence.py $groups $out/evidence.json
& $py $dir/train.py $groups $out/models --robust-head --factored
& $py $dir/world_cv.py $groups $out/cv.json --exhaustive --factored
```

`--factored` 同时保留普通相对拟合作对照。四组隐藏单元共享状态输入，只连接各自动作字段。对每个共同有效输出，用同一训练窗口内两臂有差异的动作域集合建立稀疏先验，保留按集合包含关系最小的解释的并集。相同输入、不同结果的碰撞单列。约束同时用于读出层初始化、权重和梯度；不改变部署尺寸和格式。`report.json` 的 `channel_prior` 不是因果证据，`selection` 才是验证集的实际选择。没有观察到作用的通道可能对所有动作返回相同预测，尤其要看真实事件误差和实际改选，而非只看总体平均误差。

`channel_evidence.py` 仅统计训练世界内单个动作域的可见差异，同时排除其他域目标 ID 变化的比较。`observed_worlds_by_output` 是每列具备有效对照的世界数，`worlds_by_output` 是其中至少一次不同的世界数。缺失不等于无变化。窗口和臂对共用种子，不能视为独立世界。

## 在训练世界内部评估泛化

```powershell
& $py $dir/world_cv.py $new/events $new/world_cv.json --exhaustive --all-pairs
```

要求完整分组且至少三个训练种子。每轮留出一个训练世界做探测，另一个用于早停、选择训练目标和风险校准，其余用于拟合。默认按种子排序循环选下一世界早停；`--exhaustive` 枚举所有不同的探测和早停世界组合。正式验证和测试组只做数据完整性校验，不参与拟合或模型比较。相同世界的多次评估不是独立样本。

`world_mean` 为按世界等权的强制排序诊断，含超范围和低置信度决策；`event_mae` 和 `unchanged_mae` 分别检查 90 日科研完成差值非零和为零的候选，排除保持自身及缺失标签。`gated_counts` 才应用完整包范围与风险门槛，使用默认六维权重，不能替代带性格和议程的正式游戏验证。`train.py --robust-head` 仅实验：将 MLP 输出层的初始岭回归换为五轮 Huber 重加权拟合，运行时和风险计算不变。默认训练不启用，禁止按测试成绩选择训练方法。

## 在固定进程预算内选择训练快照

先做跨世界覆盖估计：`python tools/country_ai_train/support_curve.py SURVEY_JSON GROUPS MODELS CURVE_JSON --budgets 20 50 100 200`。要求扫描至少两个未用于原训练的训练种子。每折排除一个世界，用其余世界选择窗口，估计被排除世界的整组特征落界率。`ceiling` 是其余世界所有合格窗口全部加入的上限，非实际采集数据；预算按完整进程数而非秒计。不能用预测边界写入模型。若预算曲线已接近上限但仍有大量越界，优先增加训练世界和场景而不是重复相同窗口。

用调试版无头扫描器收集 **训练世界** 的候选特征，不执行模型、不改变正式命令。先固定验证和测试世界及日期，再运行以下命令。`$build` 是同一二进制和内容版本，`$project` 是该构建的工程目录，`$previous` 是同特征版本的旧 Tiny 路径（只对照范围，不参与选样）。

```powershell
& $py $dir/survey.py --godot $env:GODOT_BIN --project $project --build $build --out tmp/scan --seeds 940 941 942 943 944 946 --days 364 --workers 2
& $py $dir/sample_plan.py tmp/scan/survey.json $previous tmp/plan.json --budget 48
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --out tmp/expanded --plan tmp/plan.json --survey tmp/scan/survey.json --workers 4 --seconds 720
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --out tmp/expanded --seeds 945 947 --day 34 184 --workers 2 --seconds 720
& $py $dir/train.py tmp/expanded tmp/new-models
& $py $dir/audit_survey.py tmp/scan/survey.json tmp/plan.json $previous tmp/expanded tmp/new-models tmp/coverage.json
```

`survey3` 只在显式设置 `PK_AI_SURVEY=1` 的调试无头 RULES 路径产生，禁止与单次干预或预测模式叠加。扫描不用玩家存档。`--budget` 为训练分叉的进程数上限（一份快照 + 全部行动臂），不含扫描、验证和测试。按每单位成本新增覆盖的输入上下界数量贪心排序，收益相同优先低成本、种子和日期升序；无选择的快照不分叉。选样仅依据候选输入，不读取政策结果。`--plan` 模式先核验扫描指纹与构建，采集时逐臂核对恢复后的基准和全部 160 维特征。`audit_survey.py` 要求实际训练组恰好匹配计划和导出模型范围；`unselected_worlds` 仍是参与选样的训练世界，不是独立评测。扫描范围覆盖、验证集风险达标、实际改选和发展收益是不同指标。`benchmark.py` 的 `gaps` 只统计整组在范围内且存在至少两个可执行候选的决策，区分预测胜过原版（`positive`）与严格超过风险门槛（`above_margin`），没有可比较项时峰值和中位数为 null。

### 从已有模型扩大真实训练覆盖

`$old` 指向同一构建下已冻结的 `groups/`、`models/` 和 `paired/` 的父目录。`$new` 是独立实验目录。此例假设原训练世界只有 940，测试配对为 947；换数据时保持原测试世界和天数不变。失败或超预算时保留检查点，不冻结缺组的实验。

```powershell
& $py $dir/survey.py --godot $env:GODOT_BIN --project $project --build $build --out $new/scan --seeds 941 942 943 944 946 948 --days 455 --workers 3
$scan = "$new/scan/survey.json"
& $py $dir/coverage_extension.py $scan $old/groups $old/models $new/plan.json --budget 90
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --plan $new/plan.json --survey $scan --out $new/extra --workers 3 --seconds 1080
& $py $dir/coverage_extension.py $scan $old/groups $old/models $new/plan.json --freeze $new/extra $new/combined
& $py $dir/train.py $new/combined $new/models
& $py $dir/coverage_extension.py $scan $old/groups $old/models $new/plan.json --audit $new/combined $new/models $new/coverage.json
& $py $dir/compare_completion.py $old/groups $old/models $new/combined $new/models $new/comparison.json
& $py $dir/risk.py $new/combined $new/models $new/risk.json
& $py $dir/benchmark.py --godot $env:GODOT_BIN --project $project --groups $new/combined --models $new/models --out $new/paired --seeds 947 --days 365
& $py $dir/compare_shadow.py $old/groups $old/models $old/paired $new/combined $new/models $new/paired
```

`coverage.json` 只报告新训练世界中未选中且具有完整观察期的多候选包。`paired/shadow_changes.json` 独立复核两轮配对的模型来源和评分，按相同规则轨迹统计 Tiny 回退原因变化。`unsupported->margin` 表示输入已进入训练范围，但预期收益仍未严格超过校准误差；`unsupported->shadow` 也只是建议，不能证明收益。

独立 SHADOW 诊断：将最后一个参数替换为含 `stdout.log` 和原生 CSV 的单次 SHADOW 目录并追加 `--shadow-only 947`。该次运行本身必须通过吞吐关卡，并与旧的完整配对逐日核对；只写 `shadow_only.json`，不补写缺失的配对报告，不得把此诊断算作性能通过。

若在增量覆盖数据上继续补科研窗口，不能把原模型已有的训练组当作本轮扫描结果。以下入口先复核覆盖扩展的来源，再冻结第二层扩展。`research_extra` 必须是用 `collect.py --plan $new/research_plan.json --survey $scan` 采完全部分支的新目录。

```powershell
& $py $dir/completion_plan.py $scan $new/plan.json $new/research_plan.json --budget 28
# 先按上面的 collect.py 命令采集到 $new/research_extra，再冻结：
& $py $dir/coverage_extension.py $scan $old/groups $old/models $new/plan.json --freeze-events $new/combined $new/models $new/research_plan.json $new/research_extra $new/events
& $py $dir/train.py $new/events $new/event_models
& $py $dir/compare_completion.py $new/combined $new/models $new/events $new/event_models $new/event_comparison.json
```

### 追加稀有科研完成窗口

在同一构建的扫描、基础计划、完整训练组和模型均已生成后执行。事件计划从已冻结的训练世界 RULES 日志筛选 30 或 90 日内完成科技、同时存在科研和税收候选的时间段，每世界至多一组，兼顾不同期限与库存状态。这是有偏的训练分层，不是测试集。事件只决定采样位置，不输入模型，不读取干预收益。冻结时重算计划并核对快照、三时点原版记录、原始组指纹与数据拆分；只在新目录生成组合训练数据，不覆盖原始文件。

```powershell
& $py $dir/completion_plan.py tmp/scan/survey.json tmp/plan.json tmp/events.json --budget 39
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --out tmp/extra --survey tmp/scan/survey.json --plan tmp/events.json --workers 4 --seconds 480
& $py $dir/completion_data.py tmp/scan/survey.json tmp/plan.json tmp/events.json tmp/expanded tmp/new-models tmp/extra tmp/combined
& $py $dir/train.py tmp/combined tmp/event-models
& $py $dir/compare_completion.py tmp/expanded tmp/new-models tmp/combined tmp/event-models tmp/comparison.json
& $py $dir/aliasing.py tmp/scan/survey.json tmp/combined tmp/aliasing.json
```

`compare_completion.py` 检查两份模型与输入指纹、严格增量和验证/测试窗口不变，复算验证集风险门槛，列出原版选择损失和各模型全包在范围内的窗口。分别以保持、RULES 为参照，排除参照自身及任一端缺失的标签，报告 30/90 日完成数量差的事件与无变化 MAE、半项及以上的误报和方向正确数。空分层写 null，不把没观测到事件算作零误差。排序及损失为离线强制打分，不代表通过支持范围或收益门槛后的游戏改选；测试结果不能用于模型选择。

`aliasing.py` 只分析训练世界。先按同一决策的完整 160 维向量分桶，`extra_by_kind` 按桶中首项之后的候选计数，不是候选对数。再逐组匹配真实分叉，按有效标签到桶中位数的绝对差计算合并 MAE 下界。只在标签掩码一致的组中计算两种强制排名损失下界：离线首项优先、按游戏类型及目标排序。两者都使用默认评价权重，假设每个桶可任意打分，不包含游戏性格、支持范围和风险回退。下界为零不意味着已训练模型能够实现零损失。

## 数据与网络

160 个 Q12 输入由 C++ `state_features` 和完整命令包生成，训练器直接使用导出的整数，不在 Python 重算游戏指标。0–15 人口民生，16–31 财政税收，32–51 家庭收支、科研点库存及购入/消耗，52–67 承载力，68–83 科技，84–99 扩张，100–111 趋势与偏好，112–119 有效位，120–159 行动；34–36 为科研库存、累计购买、累计使用（除以 10,000,000 后转 Q12），37 为原始正库存标记，避免微量库存舍入成零；80–83 为四个领域队首投入/成本。116、117 分别标记供给观测与队首进度可用，118 标记科研市场是否观测，119 保留。38–42 是已提交的本国科研点日供给 EMA、具备采购资格且正价的市场剩余库存、本期请求、本期成交和按人口分配的可负担需求，分别除以 100,000 转 Q12；43 是候选市场数除以 8，44 是成交/请求，零请求时记 0。比值在数量量化前计算。118 为零时整个市场块为缺测，非零时允许观测到空市场。159 标记首条队列命令，0 无命令或追加、2048 插入队首、4096 将在列科技调到队首。科研成本单位同库存，目标不用 ID 数值推断。观察与命令均由后台生成。

每个期限的标签顺序见 `train.outcomes`。输出是相对不新增政策的差值，金额按干预前人口归一化。尚无直接生产指标，对应维度在训练中掩码、导出时归零；财政净流用国库变动 EMA，扩张用启动减失败数代理。支出不等价于实际产出。训练报告的排序是固定默认偏好的离线评价，不是实际国家经性格、置信门槛和回退后的成绩。`supported_test_groups` 为零时不能将排序视为实际收益。

训练器按相对结果预测，隐藏层用 8 个可训练的正负 ReLU 通道初始化补贴及三类税率差分，放大细小行动差异；增益只根据训练输入限制，输出层以带掩码的岭回归初始化，再全网进行 Huber 训练。未观察或全零响应的标签不引入随机偏差。没有增加模型层数或运行时计算。验证早停比较实际 INT8 推理误差。每个 MLP 同初始化拟合两个版本：`hold` 预测相对保持的效果；`paired` 额外用一半损失学习同一快照内相对 RULES 的差值，两次调用共享权重，双方均有标签时才传播差分梯度。按验证集上的保持误差和相对原版误差等权平均选择量化版本，同分保留 `hold`。选择记录在 `selection`，不增加运行时网络或改变回退阈值。`effects_vs_rules` 按候选类型分别统计相对同组原版的有效观测与发生变化的标签数，避免将基准包中其他政策的效果算给科研或扩张。`label_coverage` 的 `observed_rows` 统计每个输出有真实标签的方案数；`nonzero_effect_groups` 统计各输出至少有一个方案相对保持产生非零差值的组数，二者不能互换。小样本时可在训练进程设置 `$env:OPENBLAS_NUM_THREADS=1`，避免多个训练线程争用 CPU。

`feature_spec.py` 对照 `country_ai_policy.inc` 校验实际 Q12 输入的有效位、保留区、科技条数和目标标志。`training_coverage` 每次排除一个完整训练世界，用其余训练世界的逐列范围检查该世界的所有候选；结果只用于找缺失观测，不能自动扩大部署范围。`risk.py` 独立用验证数据重算风险门槛，并输出每个快照最大残差的来源和相对于原版的六轴误差，缺测轴为 null。轴误差不是新的放行阈值。正常审计和风险报告必须匹配训练报告的每组 SHA-256 和模型 SHA-256；旧报告没有输入指纹须在原始数据上重新训练。

`report.json` 中 `linear_float` 是未量化基准，`linear` 对应真正部署的整数线性层；`rules_regret` 是原版动作相对该组观测最优方案的平均损失，`action_counts` 按完整行动包的来源分类，`unsupported_test_groups` 列出越界输入下标。`*.errors.json` 只针对独立反事实测试组，按方案列出两个时窗的预测、实际相对效果及预测减实际的误差，缺失标签为 null。与真实游戏中的改选数分开解读，不用测试世界调参。

`benchmark.py` 运行 RULES、Tiny SHADOW 和 linear/Tiny/Small HYBRID，校验实际世界参数、守恒、最佳候选、回退原因和最终选择。`evaluated` 不计初始化和缺观测；`supported` 不是实际改选数，后者看 `switched`。没有改选时所有非 trace 国家记录必须与 RULES 一致。耗时字段按各世界对照相对提交间隔报告，仅为短测信号，不能代替多种子收益和灾难率验收。

`audit.py` 必须使用同批采集组、导出模型和完整配对目录。它从 Godot 输出的已编译性格表重新计算所有推理记录的整数分数（包括负数向零截断），并在匹配干预日逐方案检查目标、32 项输出、范围和风险回退。若正式决策已在更早日期改变，本次分叉不再可比，标注 `prior_change`，不计算虚假收益。`audit.json` 按训练/验证/测试种子标记来源；`pair_accuracy` 使用游戏整数评分比较，真实标签用统一默认效用，观测同分不计、预测同分计半。`best_regret` 看预测第一名，`selected_regret` 和 `gain_vs_rules` 看实际提交，不能互相替代。只覆盖干预日的一次决策，不是年度发展成绩。

`PKML` 小端格式：magic、版本、特征版本、层数、风险门槛（各 4 字节）；两组 160×INT16 训练边界；每层输入宽度、输出宽度、位移（各 4 字节），INT32 偏置、输出主序 INT8 权重；末尾 FNV-1a 64 位校验。输入/激活/输出尺度 4096。累加 INT64，绝对值四舍五入，中间 ReLU，最终有符号饱和。两块 160×INT16 工作区，所有国家共用模型。校验用于检测误损，不是签名。

`country_ai_record` 的 trace 首段为 `基准序号 选中序号 预测最佳序号 风险门槛 原因`，随后每个分号段为 `类型 科技目标 地块目标 分数` 加 32 个预测值（分叉时为 160 个输入）。启动/缺少观测仅有首段。类型从 0 开始依次为保持、原版、税、补贴、研究、扩张、协调。只有正式选中方案能写入命令和意图。

## 科研干预与观测

```powershell
& $py $dir/check_land.py --suite research
& $py $dir/research.py tmp/ai-groups tmp/research.json
# 对已经冻结的完整组，额外重放原版与科研分支，并要求三个原始采样点逐字段相等。
& $py $dir/replay_research.py tmp/ai-groups/723-34 tmp/queue-probe --godot $env:GODOT_BIN --project $project --build $build
```

也可给 `collect.py` 加 `--research`，用新的输出根目录。这样每个分支在干预日、+30、+90 的提交边界同步记录实际队列、各项投入、完成状态和库存，不用二次加载。此模式把探针脚本摘要加入构建身份，不能跟普通采集混组。`research.py` 的 `published` 比较同一目标在原版和干预下的进度与状态；完成后进度可能归零，不能把差值直接当收益。上述明细目前是诊断，不进入模型输入，也不改 32 个输出的定义。`discover.py` 的 `research_with_recent_progress` 只选训练世界里过去 30 日有实际进展且存在科研候选的日期，不以现金或预算冒充可购买库存。

### 独立科研调序对照

`python tools/country_ai_train/market.py <survey.json> <lead.json>` 逐个校验训练世界的原始日志，用同一国每五天一次的 RULES 记录查看 30/90 天内首次观察到成交和完成的时间。按当前 Q12 成交、供给或库存分层；零信号不保证原始量严格为零。窗口重叠，不能当作独立样本或政策效果。缺少市场观测时，不推算首次成交日。分叉日志和持久化扫描包均检查特征版本，不能复用旧输入。

`queue_plan.py` 从新训练世界的 RULES 扫描中登记 30 天内会完成科技且可调换多个目标的整包。配套对照只看 90 天内 RULES 完成数稳定、同一世界且领域集合相同的整包。对照可能属于该世界另一国家；收益只按同一完整存档分叉计算。计划中的 `lead` 在事件计划是首次观察到完成的间隔，在对照计划是两窗口日期距离。每个世界每轮最多一个窗口，预算含保存进程。不要把稳定窗口的干预结果预设成零。

```powershell
& $py $dir/queue_plan.py $scan $base $models $out/events.json --budget 24
& $py $dir/queue_plan.py $scan $base $models $out/controls.json --controls $out/events.json --budget 18
# 分别运行 collect.py --plan ... --survey $scan，输出到 $out/arms 和 $out/stable；不要混入其他窗口。
& $py $dir/queue_plan.py $scan $base $models $out/events.json --freeze $out/arms $out/events
& $py $dir/train.py $out/events $out/first --robust-head --factored
& $py $dir/queue_plan.py $scan $base $models $out/controls.json --controls $out/events.json --after $out/events $out/first --freeze $out/stable $out/balanced
& $py $dir/train.py $out/balanced $out/final --robust-head --move-paths
& $py $dir/world_cv.py $out/balanced $out/cv.json --exhaustive --contrast --move-paths
```

`--move-paths` 在现有研究通道内为四个领域各初始化一条可训练路径，只在初始化时区分 MOVE 和插入、追加，不加参数或新输入；仍由量化验证损失择优。`move30_*`、`move90_*` 为纯调序相对保持的完成项数差值，`direction` 要求发生变化时方向正确且预测绝对值至少 0.5 项，`false_positive` 表示无变化时预测达到该幅度的比例。无有效观测时为 null，不将未发生事件计为方向正确。

## 领土和全年采样回归

```powershell
# VS x64 开发者终端，或 Linux C++17；使用真实规划器、隔离地形，不用于训练
& $py $dir/check_land.py
# 以下 901 是训练世界，不能当作独立测试。完整五路径跑完后再发现有候选的日期。
& $py $dir/benchmark.py --godot $env:GODOT_BIN --models tmp/ai-models --out tmp/year --seeds 901 --days 365
& $py $dir/discover.py tmp/year --model tmp/ai-models/tiny.pkml --seed 901
# 仅当 tmp/late 中已生成该训练世界的完整对照组时，单独核对输入范围和整数预测
& $py $dir/audit.py tmp/late tmp/ai-models tmp/year --training-probe
```

`opportunities.json` 包含预热期和测量期的实际模拟日，`tech_target`/`land_target` 包括原版组合内的目标；`research`/`land` 代表有独立替代包。`no_choice.json` 只记录无对照的完整分支，不写入 `group.json`。`training_probe.json` 仅核验训练种子，不能作为模型评估报告；正常训练和普通审计仍要求同构建的三个独立分区。年测固定预热 5 日，年报由无头驱动通过正式接口确认，必须通过 50 日/秒关卡。

## 平台验证与启用

```powershell
# VS x64 Native Tools shell，或 Android NDK + adb
& $dir/check_vectors.ps1 -Models tmp/ai-models
& $dir/check_vectors.ps1 -Models tmp/ai-models -Platform Android -Ndk $env:ANDROID_NDK_ROOT -Serial YOUR_DEVICE
# 激活 emsdk 后，实际启动独立无头浏览器执行 WebAssembly
& $py $dir/browser_test.py tmp/ai-models --compiler (Get-Command em++.bat).Source --browser 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'
```

平台向量不等于整款游戏验收。桌面实验通过 `PK_AI_POLICY` 和 `PK_AI_MODEL` 指定模式和权重文件。移动/Web 实验可在独立导出配置使用 ProjectSettings `keynes/country_ai/policy` 与 `keynes/country_ai/model`（`res://...pkml`，导出非资源包含过滤器需覆盖 `*.pkml`）。正式项目不设置这两项。`benchmark.py` 核对影子记录、命令拒绝、账本和提交间隔，始终不授权发布。发布还需独立 30 种子×365 日、配对增益及置信区间、灾难率、同机性能、三平台整局和完整回归的人审证据。量化线性模型 `linear.pkml` 与 Tiny、Small 经过同一推理、范围、风险和存档校验；`linear.npy` 仅为浮点离线对照。

### 真实扩张窗口

采集后用 `python tools/country_ai_train/land_effects.py <groups> <report.json>` 核对训练世界。以原版和仅改地块的行动比较排序，保持现状另作对照，不把沿用相同目标的税收、补贴、科研变体算成新目标。报告 30/90 天领土数与启动减失败次数的差值。它们是国家层面的观察量，不等于目标地块已成功入境，后续 RULES 决策也会影响结果。`rules_regret` 是同包内最佳观测效用减去原版效用，不是对独立世界的模型收益估计。

仅从训练种子的 RULES 长期扫描选择。`land_windows.py` 核对原始日志和全部候选，按地块去重，区分扩张与增援，包含原版方案里的目标。每个世界优先目标多的日期，同数取更早日期，按种子轮转，要求扫描中留有完整 90 日。没有合格窗口时输出空计划，不执行采集，不调整人口、资金或资格门槛。

```powershell
& $py $dir/survey.py --godot $env:GODOT_BIN --project $project --build $build --out tmp/long --seeds 940 --days 3650
& $py $dir/land_windows.py tmp/long/survey.json tmp/long/land.json --budget 17
& $py $dir/collect.py --godot $env:GODOT_BIN --project $project --build $build --out tmp/land-groups --plan tmp/long/land.json --survey tmp/long/survey.json --workers 2 --seconds 580
& $py $dir/land_data.py tmp/long/survey.json tmp/long/land.json tmp/combined tmp/event-models tmp/land-groups tmp/with-land
```

各步成功后才继续。要求原组合数据由同一构建的 `completion_data.py` 冻结并与模型指纹相符，追加组必须包含完整原始分叉记录。`extension.json` 逐臂记录相对 RULES 的领土数、任务启动和失败数变化。采集失败不得从中剔除失败组继续拟合，也不能改写旧构建标识复用数据。

### 同包定点推理与标量核对

```powershell
& $py $dir/packet_vectors.py $groups $models tmp/packet-vectors
& $dir/check_vectors.ps1 -Models tmp/packet-vectors
& $py $dir/browser_test.py tmp/packet-vectors --compiler $compiler --browser $browser
& $dir/check_vectors.ps1 -Models tmp/packet-vectors -Platform Android -Ndk $ndk -Serial $serial
```

输入需要经过完整分叉和模型来源校验；目标目录必须不存在。测试向量包括所有真实候选的 160 项输入、Python 整数推理的 32 项输出，以及 17 行仅供数值压力测试的极值，不写回训练目录。`vectors.cpp` 对照 Python、逐行标量和同包推理，并检查第 119 号状态特征不一致时不会错误共享状态。Android 需要指定真机序列号，不传仅构建。

在 VS x64 开发环境，用 `cl /std:c++17 /O2 /EHsc /DPK_PACKET_TIMING tools/country_ai_train/vectors.cpp /Fo:tmp/packet.obj /Fe:tmp/packet.exe` 编译后运行 `tmp/packet.exe tmp/packet-vectors/tiny.pkml tmp/packet-vectors/tiny.vectors`。计时以连续同前缀的至多 16 行分包，两种实现交替，预热两轮，记录 30 轮各十遍的每候选平均纳秒数。包括极值行；这是算子诊断而非整局性能或独立测试。

### 候选规划等价性与计时

在 VS 开发者环境运行 `python tools/country_ai_train/check_land.py --suite policy`。512 项科技、256 类建筑的夹具覆盖关闭、部分开启、撤销补贴，逐包执行并校验固定指纹。计时只含规划和分叉诊断，不含游戏模拟，不能用于启用判定。夹具不写训练数据。

保持种子、模型、内容、配置不变，分别将修改前后 `benchmark.py` 的五路结果保存在不同目录。运行 `python tools/country_ai_train/compare_runs.py BEFORE AFTER`，在 AFTER 写出 `equivalence.json`。它要求两次的每份国家 CSV（含未选候选预测）逐字节一致；新报告还要求相同的源数据、加载清单哈希和插桩状态，允许二进制不同；耗时只作描述，不能用跨构建变化替代同构建对 RULES 的预算检查。

仅做故障定位时可对单路输出目录运行 `python tools/country_ai_train/day_cost.py FOLDER --days 365 --intervals-only`。该命令独立核对三外国完整日程、身份和所有提交间隔，按有无决策记录分组，保留慢日和原始 `checkpoint_ok`，输出 `interval_groups.json`。它不测量单个模块的耗时，不生成通过证据，也不替代 `benchmark.py` 或 `compare_runs.py`。

### 定点内核与实录输入

`packet_vectors.py GROUPS MODELS OUT --survey SCAN/survey.json` 先校验原训练组与模型指纹，再从每个训练世界对应的 `survey.log` 重建并逐包比对输入，导出不混入边界夹具的轨迹向量。用同一个 `check_vectors.ps1` 或 `browser_test.py` 验证。不要把它与默认的分叉、极值向量测试互相替代。轨迹可以来自另一构建，故只能证明数值等价，不能验证训练标签或收益。

模型加载后按输出行记录首尾非零权重区间，第一层排除已共享的 120 列。包内剩余乘积不超过原数一半时使用裁剪内核；稠密模型保留原路径，标量参考不裁剪。每个模型验证时另构造只用于边界测试的合法权重，不写入模型或样本目录。

`day_cost.py FOLDER --days 365` 从完整 `waterfall.csv` 输出各阶段总时间、最大值与所在日和最近秩 P95，包含所有日及同日的所有尝试。两种诊断模式都从权威起止微秒与天数核对吞吐、检查 50 日/秒门槛标记以及三外国决策日程。失败记录只保留作诊断，不作为成功 trial；正式计时仍用原提交间隔 P95。

### 首次科研供给与队首保护

只在训练世界重放 RULES。旧、新工程必须使用相同内容和驱动，分别指向保护前后的构建。`$oldScan`、`$newScan` 是各自的 survey.json，`$base` 与 `$baseModels` 是保护前同版完整分组及模型。收集时给两个 `collect.py` 命令分别传入对应的 `--godot`、`--project`、`--build`。已有探针日志复核时省略 `--godot` 和 `--project`。

```powershell
& $py $dir/producer.py $oldScan $out/project --godot $godot --project $oldProject
& $py $dir/head_audit.py $oldScan $out/heads --godot $godot --project $oldProject --after $newScan
$pair = @($oldScan,"$out/project",$base,$baseModels,"$out/plan.json")
& $py $dir/producer_plan.py @pair --budget 48
& $py $dir/collect.py --godot $godot --project $oldProject --build $oldBuild --plan $out/plan.json --survey $oldScan --out $out/arms
& $py $dir/producer_plan.py @pair --freeze $out/arms $out/combined
$compare = @($oldScan,"$out/heads","$out/plan.json","$out/combined",$newScan,"$out/after.json")
& $py $dir/producer_effects.py @compare
& $py $dir/collect.py --godot $godot --project $newProject --build $newBuild --plan $out/after.json --survey $newScan --out $out/after
& $py $dir/producer_effects.py @compare --guarded $out/after
```

最后一条可加 `--freeze NEW_BASE NEW_MODELS OUT`，将保护后的训练分叉加入同一新构建的基础数据集，重新执行 `train.py OUT MODELS --robust-head --move-paths`。禁止拿旧版基础集混训。审计只适用于受优先操作影响的零成本队首都已合格的样本，不能由成本推断前置已满足。

早期知识机构默认工期为零。普通投资评审相位不表示审批，不能用后续首次产出作为模型输入。目录成本零仍需至少一个内部单位；保护只限制实验插队，不改变 RULES。`producer_effects.json` 的 prior、event、guarded 分别为提早 30 日、临近投产、保护后临近投产的调序候选相对各自保持臂的差值，不表示模型实际改选。

### 完整包跨世界选样实验

`coverage_extension.py SCAN BASE MODELS PLAN --budget 48 --exchange` 以原贪心计划为起点。在同一进程预算内尝试删除、加入和替换分叉窗口。只用训练世界，逐包排除同种子贡献，全部候选的每列上下界均满足才计一包；同分优先减少剩余越界列，再减少采集成本。`exchange1` 随登记写入，`--freeze` / `--audit` 自动重建并复核实际分叉。登记路径不得覆盖。默认仍用原贪心策略。

`support_curve.py SCAN BASE MODELS OUT --budgets 24 48 90` 及另一路追加 `--exchange`，先排除目标世界再选样，不等于在已选方案中排除本世界的 `cross_supported`。两者都只是训练阶段的覆盖预测，不能用于授权发布。

`survey_gaps.py SCAN COMBINED WEIGHTS BASE MODELS PAIRED CALIBRATION_SCAN OUT` 以同版的单训练世界配对记录复核线性、Tiny、Small 的全部 HYBRID 输出及策略分数；该轨迹必须没有改选且被校验扫描完全覆盖。在新扫描的同一组未采集多候选包上，报告输入范围、相对规则正收益及严格超过风险门槛的数量。包括没有完整未来 90 日的输入，绝不产生标签，不能当作实际改选或收益。`observed_training` 单独使用真实训练分叉，按默认权重、相同标签掩码和 Q12 单位比较非基准行动对 RULES 的实际与预测收益离散程度，不含性格修正，不替代原生评分。

### 定位预测幅度压缩与补贴干预

`readout_audit.py GROUPS MODELS OUT` 依照选中的配置重训，权重、范围、偏置、误差门槛和校验必须逐字节重建。对训练组非基准臂比较相对 RULES 的 Q12 分数。`actual` / `float` / `rounded_weights` / `integer` 使用相同标签掩码，第三项只量化参数、浮点执行；`full_output` 和 `integer_score` 进一步对照不带掩码的默认六轴聚合及截断，不含性格。风险门槛不因诊断而改变。

`train.py GROUPS MODELS --robust-head --move-paths --food-paths` 增加一项训练候选。只初始化既有补贴通道的 6 条可训练路径，分别联系饥饿、必需品、收入、收支差、承载负荷及国库变化，方向仍由监督学习决定。`world_cv.py GROUPS OUT --move-paths --food-paths --exhaustive` 对比加入此候选前后的验证选择，不是强制部署该模型。重复探测同一世界不是独立样本。

```powershell
$food = @($scan,$groups,$models,"$out/food.json")
& $py $dir/food_plan.py @food --per-cell 2
& $py $dir/collect.py --godot $godot --project $project --build $build --plan $out/food.json --survey $scan --out $out/food --workers 3
& $py $dir/food_plan.py @food --freeze $out/food $out/combined
& $py $dir/food_audit.py @food $out/combined $out/impact.json
```

只用规则等于保持且仅有补贴开关一个备选的完整窗口。按开关方向、饥饿 Q12 所在区间（10%、20% 分界）、居民支出是否超过收入分层，每个实际出现的层使用相同数量的不同训练世界。没有出现的层不补造。只替换当前政策，不强制后续状态。`impact.json` 的预测来自扩样前模型，含超范围方案的诊断值，不视为游戏改选或独立盲测。

### 补贴的市场、生产条件与尾部风险（仅训练世界）

用同一构建生成两套 RULES 扫描和探针。第二套世界不得在原数据集中，必须能观察两种方向各一个完整窗口。例中 `$groups` 为已有三分区数据，`$models` 为其同源模型，`$out` 为新实验目录。两次 `food_market.py` 省略 `--godot` 可只校验已有日志。

```powershell
& $py $dir/food_market.py $scan $raw --godot $godot --project $project --workers 3
& $py $dir/food_market.py $freshScan $freshProbes --godot $godot --project $project --workers 3
& $py $dir/market_ablation.py $scan $raw $groups $models $out/ablation.json
$trial=@($scan,$raw,$groups,$models,$freshScan,$freshProbes,"$out/protocol.json")
$hash=& $py $dir/market_trial.py @trial
$mlp=& $py $dir/market_mlp.py @trial $out/forecasts.json --sha $hash
& $py $dir/collect.py --godot $godot --project $project --build $build --plan $out/protocol.json --survey $freshScan --out $out/branches --workers 3
& $py $dir/market_trial.py @trial --verify $out/branches $hash
& $py $dir/market_mlp.py @trial $out/forecasts.json --sha $hash --verify $out/branches $mlp
& $py $dir/market_tails.py @trial --verify $out/branches $hash
```

请在查看结果前独立保留两个 SHA256。选择最接近日 4 开、日 88 关的纯补贴分叉，同距取较早日。岭回归只用原状态子集和补贴方向，MLP 用原 160 维，分别对照追加市场、生产或两者；仅在内存副本用第 6–14 列（零起），不输出 PKML。MLP 每次留一个拟合世界早停，汇总各轮指标，不把轮次视作独立世界。`rank` 平局半分，预测大于零才切换，`regret` 为相对双臂最优的 Q12 分数损失。`market_tails.json` 仅事后解释；short/long 已含时间权重，fiscal/welfare 分别为财政和生存加生活贡献，不是独立重算的分数。

### 纯撤补压力对照及增量训练

在前述 `$trial`、`$hash` 对照复核后使用新目录 `$run`。`$stressScan` 来自同一构建的一批全新训练世界，至少覆盖两个有不同需求压力、同一国家、同一撤补幅度的完整窗口。请分别保存清单、预测和共享模型报告的 SHA256，别在验证端从待验证文件重新取值。

```powershell
& $py $dir/stress_freeze.py market @trial $out/branches $run/prior $hash
& $py $dir/train.py $run/prior $run/prior_models --robust-head --move-paths --food-paths
$priorSha=(Get-FileHash $run/prior_models/report.json).Hash
$stress=@($stressScan,$groups,"$out/branches","$run/plan.json")
$sha=& $py $dir/stress_plan.py @stress
$locked=& $py $dir/stress_model.py @stress $sha $run/forecast.json
& $py $dir/collect.py --godot $godot --project $project --build $build --plan $run/plan.json --survey $stressScan --out $run/branches --workers 4
$evaluation=$stress+@($sha,"$run/forecast.json",$locked,"$run/branches")
& $py $dir/stress_eval.py @evaluation
& $py $dir/stress_safety.py @evaluation $run/prior $run/prior_models $priorSha
& $py $dir/stress_freeze.py stress @evaluation $run/prior $run/prior_models $run/combined
& $py $dir/train.py $run/combined $run/models --robust-head --move-paths --food-paths
& $py $dir/compare_completion.py $run/prior $run/prior_models $run/combined $run/models $run/change.json
```

每世界按同国最大压力差选一对，平局优先日期接近、再按高低对应日期升序。只考虑 RULES 等于保持、另一臂把 −3000 bp 改为 0 的窗口。压力来自既有 `hunger`（综合需求不足的人口比例，不等于食物产量不足）。`constant`、`hunger`、`trend` 固定 Tiny 隐层中的 1–3 条 ReLU 路径，分别表示统一响应、追加需求压力、再追加满意度 EMA，由每世界等权的岭回归拟合 32 维读出，按 INT8 量化后做相对保持推理。它们只检验状态能否区分风险，不导出为游戏策略。线性/Tiny/Small 共享模型仍用完整训练集拟合。

`stress_safety.json` 包含全部模型（含超范围输入）的离线方向与损失，`supported` 单列支持范围。`selected` 只看预测收益是否大于零，`veto` 再排除预测生存与生活贡献 ≤ −40.96 Q12 的窗口，`hold`/`withdraw` 为两种无条件策略。没有模拟性格、预算或正式风险门槛。每世界取两窗口收益均值，少于 30 个世界不报置信区间。预警只比较两臂在第 30、90 天的记录，`same_rate` 只表示终点记录的政策相同，不意味着整段干预无效。严重需求不足、国库空、领土为零均为代理信号。

### 将补贴专项读出装入共享网络（实验，不替换已选模型）

```powershell
& $py $dir/fusion_export.py $run/combined $run/models $mix/models
& $py $dir/fusion_cv.py $run/combined $mix/cv.json
& $py $dir/fusion_risk.py $run/combined $mix/risk.json
& $py $dir/fusion_drift.py $stressScan $run/combined $run/models $mix/models $mix/drift.json
& $py $dir/packet_vectors.py $run/combined $mix/models $mix/vectors
& $py $dir/benchmark.py --godot $godot --project $project --models $mix/models --groups $run/combined --out $mix/diagnostic --seeds 1705 --days 195 --waterfall
& $py $dir/audit.py $run/combined $mix/models $mix/diagnostic
& $py $dir/survey_gaps.py $stressScan $run/combined $mix/models $run/combined $mix/models $mix/diagnostic $stressScan $mix/gaps.json
```

要求原 Tiny、Small 逐字节重建且为通道分离的 PKML 2，原线性模型需匹配重拟合。匹配整包中的开关臂，不要求其中一臂为保持。使用固定三条 ReLU 路径（方向、需求压力、满意度 EMA），按训练世界等权求多目标 Huber 岭回归，继承其余权重和训练输入范围，按相同验证公式重算风险。`report.json` 只用于实验，不能作为标准训练的已选配置输入 `readout_audit.py`。重复导出到新目录检查 PKML 字节。`unchanged_rate_drift` 衡量同补贴率候选的输出差变化。

`fusion_cv.py` 仅训练分区，每轮独立排除一个评估世界和一个早停世界，Tiny/Small 固定 factored 基线，不按评估结果选择路径。`forced` 无支持范围及门槛限制，`gated_changes` 则使用默认权重和早停世界校准。`fusion_risk.py` 为事后 Tiny 风险诊断，只对纯撤补窗口比较等权、4 倍、16 倍民生损失权重；只用倾斜版本输出做预警，不以它替代正常收益。预警命中与拦截原本会发生的损失不是一回事。运行整局计时不要并发编译或运行浏览器验证；未达吞吐门槛保留失败目录，用 `day_cost.py FOLDER --days N --intervals-only` 分析。

## PKML 3：末层累加差分与只读验证

在上节同一来源上另建两个目录，均重新导出及校准，线性对照仍为格式 1。格式 3 只在整包预测中先减保持的末层累加值，再舍入饱和。`same_as_hold` 和 `joint_change` 之和为同费率比较总数；后者仍可能受共同增量舍入影响。

```powershell
& $py $dir/fusion_export.py $run/combined $run/models $delta/delta_base --variant delta_base
& $py $dir/fusion_export.py $run/combined $run/models $delta/delta_fusion --variant delta_fusion
& $py $dir/fusion_drift.py $stressScan $run/combined $delta/delta_base $delta/delta_fusion $delta/strata.json
# 用 delta_fusion 按 validation_panel 流程在原采样构建上预登记、采集和 freeze；sha 必须来自采集前。
& $py $dir/paired_calibration.py $run/combined $delta/delta_fusion $delta/panel $sha
```

`paired_calibration.json` 的 old 和 fresh 分开。每臂用同一组可观测指标减去 RULES，行内收益/损失和误差为 Q12 单位，汇总 regret 为归一化单位。forced 不受支持范围、性格或安全门槛限制；`above_stored_margin` 只比较近似分数。每世界取最乐观误差，单侧 95% 次序统计量取第 ceil(0.95×(n+1)) 小，不足 19 个世界为 null；即使有足够世界，仍需另证目标场景的代表性。合池敏感性仅供诊断，不改模型。

## 所得税对称三臂扩样

`$source` 为原冻结组，`$parent` 为其 PKML 3 融合目录，`$panel` 与 `$panelSha` 为绑定该原模型的既有验证登记。先在相同采集构建上用 `survey.py` 生成 `$tax/scan/survey.json`，只用新训练种子。以下使用已知可分离通道的训练配置；如果选出非通道模型，融合应报错，不能强行改选。

```powershell
$scan = "$tax/scan/survey.json"
$spec = @($scan,$source,$parent,"$tax/plan.json")
$sha = & $py $dir/tax_panel.py @spec --worlds 3
& $py $dir/collect.py --godot $godot --project $project --build $build --survey $scan --plan $tax/plan.json --out $tax/branches --workers 3
& $py $dir/tax_panel.py @spec --freeze $tax/branches $tax/combined $sha
& $py $dir/train.py $tax/combined $tax/models --robust-head --move-paths --food-paths
& $py $dir/fusion_export.py $tax/combined $tax/models $tax/delta_fusion --variant delta_fusion
& $py $dir/tax_audit.py $source $parent $panel $panelSha $tax $sha
```

逐步检查退出码，并将采集前的 `$sha` 另存。审计临时重建冻结目录、比对来源与训练上下界。`survey` 排除选中世界所有日期，仅测特征范围。`training_triples` 和 `validation_triples` 顺序为降税、RULES、加税；`attribution` 分解相对 RULES 的 Q12 评分差，不是结构因果推断。`reused_validation` 是复用面板，不能作为正式启用证据。

运行 `& $py $dir/tax_signal.py $tax/combined $tax/models $tax/signal.json` 可重建所选浮点父网络，核对量化参数后，只在训练组三臂上分解拟合、权重量化、整数运算的相邻阶段差异（共同指标、Q12 单位的平均绝对差，非可加误差）。保留原选模的早停验证，不读取复用面板做拟合。`max_hidden_contrast_spread` 为同方向末隐层相对 RULES 的差值在世界间的最大极差；零表示在这些观测上没有区分国家，不能外推到所有状态。

## 在固定体积内拟合所得税响应

以 `$tax/combined` 和 `$tax/delta_fusion` 为来源，要求 PKML 3 及原定点移位。`income_response.py` 不动现有连接，使用第一层 3 个、后续每层 4 个断开单元；在末层舍入之前叠加正负对称的调税修正。`constant` 只取调税幅度，`conditioned` 另取超过居民收入特征的正部（首层放大调税输入 15 倍）。目标为相对 RULES 的 32 个观测量，不是直接优化行动分数。逐输出穷举有符号整数系数，Huber 转折为 8 个 Q12 单位，加平方惩罚，按训练世界等权，生产缺项不拟合。只支持当前等幅 ±41 的配对数据。两组都沿用训练支持区间、用旧验证集重算门槛。

```powershell
& $py $dir/income_response.py $tax/combined $tax/delta_fusion $income/weights
$comparisonSha = (Get-FileHash $income/weights/comparison.json).Hash.ToLower()
$spec = @("$tax/combined","$income/weights/conditioned","$income/panel")
$panelSha = & $py $dir/validation_panel.py @spec --register 33004 33009 33020 33025 33026 33032 --day 94
# 采集前另存两个 SHA；不同实验须选未使用的验证世界。
& $py $dir/collect.py --godot $godot --project $project --build $build --validation $income/panel/protocol.json $panelSha --out $income/panel/branches --workers 3
& $py $dir/validation_panel.py @spec --freeze $panelSha
& $py $dir/income_audit.py $tax/combined $tax/delta_fusion $income $panelSha $comparisonSha $stressScan
```

逐步检查返回值。`$stressScan` 是训练世界的 RULES 输入轨迹，仅验证未调所得税候选逐项不变。`summary` 为匹配三臂的方向和 Q12 误差，`full` 为全包强制排名诊断（默认权重、共同观测轴，非实际改选）。

在无其他测试负载时用 `& $py $dir/order_probe.py $godot $runtimeProject $tax/combined $income/weights/conditioned $singleWorldScan $income/order` 检测执行顺序影响。`$singleWorldScan` 只含一个训练世界，和运行工程同构建，天数包括 5 天预热。正序、反序和全部间隔合池分别报告，四次预定运行不能当作四个独立世界，不替代正式验收。

`opportunities` 按强制预测选择相对实际最优臂的损失从高到低排列，`loss_vs_rules` 只算相对 RULES 的下行损失。每项的 `components` 使用同包共同观测掩码，给出事后最优臂减强制选择臂的分项贡献，不将其解读成正式命令的效果。

### 营业税与撤补的四臂诊断

`joint_windows.py` 和 `joint_audit.py` 研究科研完成附近的单项政策，不能由此推导组合结果。以下独立实验中，`$root/scan/survey.json` 为旧构建对照，`$root/newscan/survey.json` 为含组合候选的新构建，同样的训练种子和模拟天数，两者都必须保留原日志。`$models` 是固定的父模型目录，`$original` 是其原始训练数据集，仅核对来源与世界隔离。新分叉仅使用 `$project` 的 `$build`，不得拼入旧数据集。

```powershell
$scan = "$root/newscan/survey.json"
$sha = & $py $dir/factorial.py $scan $models $root/factor.json
if ($LASTEXITCODE) { throw 'registration failed' }
$sha | Set-Content $root/factor.sha
& $py $dir/collect.py --godot $godot --project $project --build $build --plan $root/factor.json --survey $scan --out $root/factorbranches --workers 3
if ($LASTEXITCODE) { throw 'incomplete capture' }
& $py $dir/factor_audit.py $root $models $sha $original
if ($LASTEXITCODE) { throw 'invalid factorial evidence' }
& $py $dir/factor_fit.py $root $models $sha $original
if ($LASTEXITCODE) { throw 'invalid residual fit' }
```

`factor_audit.json` 的四项依次为保持、降营业税、撤补、联合，Q12 效用使用共同掩码及默认权重。`unsupported_columns` 按整个候选包判断。`factor_fit.json` 每次排除一个完整训练世界，仅拟合其余世界，记录交互误差和四臂强制选择损失，`full` 同时保留所有竞争候选的最优臂、预测选择和损失，不代表线上改选。探针在本批扫描上检查非联合臂是否受影响，不能保证所有其他地图也成立。无权重发布。

### 完整候选排序：固定日与条件验证

下例 `$root` 是上节包含 `factorbranches` 的实验根，`$models`、`$original` 是其固定父模型和来源。`$rank` 为新的空输出目录。以下各条指令均须确认退出码为零后再执行下一条，哈希应写入独立记录，恢复时不可从待核验文件重新计算替代。采集阶段共用 18 分钟预算，条件分支的 `--seconds` 取剩余预算上限。

```powershell
$h = & $py $dir/fiscal_rank.py $root $models (gc $root/factor.sha) $original $rank/locked 122 35109 35111 35121 35123 35130 35133
$live = @('--godot',$godot,'--project',$project,'--build',$build)
& $py $dir/collect.py @live --validation $rank/locked/protocol.json $h --out $rank/branches --workers 3
& $py $dir/rank_panel.py $root $models $original $rank $h
& $py $dir/rank_panel.py $root $models $original $rank $h --export
$panel = @("$rank/marked","$rank/locked",$h,154,35206,35210,35211,35217,35223,35235)
$c = & $py $dir/rank_matched.py register @panel
$s = & $py $dir/rank_matched.py scan @panel @live --sha $c
& $py $dir/rank_matched.py collect @panel @live --sha $c --plan $s --seconds 520
& $py $dir/rank_matched.py audit @panel --sha $c --plan $s
```

`rank_panel.py --export` 导出真实输入向量到 `vectors`，用于 `check_vectors.ps1` 和 `browser_test.py`。在 `$rank/replay` 使用同构建种子 34102 的 245 日 RULES 扫描（可从原扫描提取完整单种子日志和筛选后的 `survey.json`）。运行 `benchmark.py` 时连接参数只传 `--project` 和 `--godot`，不传 `--build`，该脚本自行核验构建：

```powershell
& $py $dir/benchmark.py --godot $godot --project $project --models $rank/vectors --out $rank/native --seeds 34102 --days 240
& $py $dir/packet_audit.py $rank/replay/survey.json $rank/vectors $rank/native
& $py $dir/rank_strategy.py $rank $h $rank/marked $c
```

`rank_report.json` 与 `marked/report.json` 是默认效用下的整包强制排名，`rank_strategy.json` 是使用真实性格、议程与整数舍入的离线复核。`announced_regret` 表示模拟门槛后的选择损失，非真实发生的改选。该实验沿用父模型边界和阈值，不能部署，亦不以条件验证子集替代独立年度验收。

事后复核：在 `$rank/joint` 下将 `locked` 中的 `linear_parent.pkml`、`tiny_joint.pkml`、`small_joint.pkml` 分别复制成 `linear.pkml`、`tiny.pkml`、`small.pkml`。用 `$rank/joint` 和 `$rank/vectors` 各执行一次 `benchmark.py --godot $godot --project $project --models $rank/$v --groups $rank/marked/branches --out $rank/probe_$v --seeds 35217 --days 149`，其中 `$v` 分别为 `joint` 和 `vectors`。再运行 `& $py $dir/rank_probe.py $rank $rank/marked $h $s 35217`，核对两版模型的 154 日完整采样、分叉基准、整数排序、回退和默认效用损失分项。不可将该事后定位的单例作为新增独立样本。

### 人口风险与撤补反事实

同一构建下先用 `survey.py` 扫描训练种子 36101、36102、36104、36105、36106、36107、36109、36110、36111、36112、36114、36115、36116、36118、36121 各 245 日至 `$pop/scan`。`$rank` 是已冻结的整包排名目录，`$h` 为其原始登记 SHA，`$root/factorbranches` 保留父模型六个训练世界的完整分叉。每步先检查退出码。计划仅根据 RULES 观察生成，采集前保存 `$plan`。以下 910 秒仅为本机扣除扫描后剩余采集预算的上限。

```powershell
$scan = "$pop/scan/survey.json"
$plan = & $py $dir/population_plan.py $scan $rank/locked $h $pop/plan.json
& $py $dir/collect.py @live --plan $pop/plan.json --survey $scan --out $pop/branches --workers 3 --seconds 910
& $py $dir/population_data.py $pop $rank/locked $plan
& $py $dir/population_eval.py $pop $rank $plan $root/factorbranches $pop/models
$report = (Get-FileHash $pop/models/report.json -Algorithm SHA256).Hash.ToLowerInvariant()
& $py $dir/population_vectors.py $pop $rank $plan $root/factorbranches $report cautious $pop/vectors
```

`constant`、`conditioned` 和 `cautious` 分别使用常量、状态条件和对过度乐观误差加倍惩罚的状态条件拟合。仅改两个时域的人口输出。训练为每个世界等权的定点 Huber，按序搜索 INT8 系数。报告的留一折只排除新训练世界中的一个，父模型旧训练窗口始终保留，不属于独立验证。误差单位为 Q12；`missed_loss`、`false_alarm` 分别计数漏报和误报。`impact.activation` 是可能受反向影响的开启候选数；非零时不能视为撤补专用修正。模型沿用原门槛与支持界限，仅用于复现实验。

### PKML4：用保持臂区分粮食补贴方向

在支持格式 4 的隔离工程中，先用 `survey.py` 对训练种子 36106 运行 245 日至 `$direction/scan`。`$pop`、`$rank`、`$report` 沿用上一节锁定证据，不跨构建混合标签。每步检查退出码。

```powershell
& $py $dir/food_direction.py $pop $rank $report $direction/scan/survey.json $direction/models
$weights = "$direction/models/cautious"
& $py $dir/benchmark.py --godot $godot --project $project --models $weights --out $direction/native --seeds 36106 --days 240
& $py $dir/packet_audit.py $direction/scan/survey.json $weights $direction/native
```

`food_context.decode/pack/infer` 是格式 4 入口，原 `train.py` 不接受上下文对象作为普通 PKML3。模型文件使用 schema 3 的 160 维原始输入，119 在线上必须为 0；只有整包首层在此位置广播保持臂的 120 列。`models/report.json` 统计每版的误触发；导出时关闭→开启和维持臂必须逐元素等于原始父模型，开启→关闭必须逐元素等于未隔离的修正版。`cautious` 目录包含三种模型的跨平台验证向量，供 `check_vectors.ps1`、`browser_test.py` 使用。仅复核方向隔离，不改变模型支持范围和门槛，不能视作收益或发布验收。

### 后期补贴双向实验（PKML4，非发布）

在此目录运行。`R` 为全新实验目录，含 `scan/survey.json` 和逐种子日志（训练集、365 日），`D` 为同构建的方向隔离实验目录，含 `models/cautious`、`scan` 和 `native`。`LIVE` 代表同一组 `--project ... --godot ... --build ...` 实参。每步失败即停止，两个 SHA 均需在启动对应分叉前独立保留。

```text
python late_plan.py R/scan/survey.json D/models R/plan.json
python collect.py LIVE --plan R/plan.json --survey R/scan/survey.json --out R/branches --workers 3 --seconds 910
python late_data.py R D/models PLAN_SHA
python late_train.py R D PLAN_SHA R/locked 229 37200 37202 37206 37207 37214 37218
python collect.py LIVE --validation R/locked/protocol.json LOCK_SHA --out R/validation --workers 3 --seconds 280
python late_audit.py R D LOCK_SHA export
python late_audit.py R D LOCK_SHA evaluate
```

以上秒数为该轮上限，复跑时按剩余采集预算缩短。`evidence.json` 区分原始、按世界留一与全量范围。`protocol.json` 固定线性父模型、Tiny/Small 父模型与两种拟合，并预选 economic 导出供 `check_vectors.ps1` 和 `browser_test.py`。`audit.json` 仅用新验证组：`forced_regret` 是不应用门槛的排序损失（Q12），`realized_if_selected` 是对已模拟分叉施加门槛后相对规则的差值，不是整局收益。`diagnostic_margin` 只作误差诊断，不写回模型；不足 19 个验证世界时不报告有限的 95% 世界误差上界。

`python late_influence.py R D LOCK_SHA` 只在原训练面板上逐世界省略重拟合，输出 `influence.json` 的 32 项共同掩码效用贡献及性格打分变化。只做敏感性诊断，不导出删样本权重，不用验证世界选取剔除对象。

### 同范围稳健校正（实验）

`S` 为已建空目录；`R`、`D`、`LIVE`、`LOCK_SHA` 同上。训练只读取 `R` 中 13 个训练窗口及父模型，不读取 `R/validation` 标签。`control` 只换范围，`economic` 为旧经济校正，`stable` 为按方向的输出校正，三者同规格同范围同门槛。每个输出以对称定点舍入后的 Huber 损失（转折 4 Q12）比较所有合法系数，优化最差留一世界平均改善减去系数平方 / 128，零系数也是候选，不删除异常世界。预先保存 `register` 打印的 `STABLE_SHA`，不得在看到验证结果后更换协议。

```text
python stable_train.py register S R D LOCK_SHA 197 38103 38110 38116 38120 38135 38136 38140 38141 38153 38155 38179 38184 38195 38198 38199 38210 38212 38220 38224 38235 38239
python collect.py LIVE --validation S/locked/protocol.json STABLE_SHA --out S/validation --workers 3 --seconds 1000
python stable_train.py export S R D STABLE_SHA
python stable_train.py evaluate S R D STABLE_SHA
python benchmark.py --project PROJECT --godot GODOT --models S/vectors --groups S/validation --seeds 38103 38110 --days 365 --out S/native
python stable_compare.py S STABLE_SHA
```

`audit.json` 覆盖全部验证世界；`comparison.json` 比较控制组与稳健组，并从第一、第二个验证世界的五组 365 日原生记录复核干预窗口。原生记录仅用于诊断，不是 30 个独立测试世界的正式验收；同一天的全部决策不能外推到其他日期。

`python stable_risk.py S R D STABLE_SHA` 在 evaluate 后从完整验证分叉复算误差门槛，生成 `risk.json`。`above_stored_margin` 是单输出误差诊断，不是策略是否越过收益门槛。`unseen_food_effects` 只比较保持臂与孤立补贴臂，限本轮校正训练窗口，不能推断早期父模型从未见过该类事件。

### 补贴开启与科研、人口事件分层（实验）

`E` 为新目录，`E/scan` 由 `survey.py` 在同构建 12 个训练世界运行 365 日生成。`R`、`S` 和 `LIVE` 同上。先在训练轨迹挑选接近第 90 日科技完成的窗口，再补充人口变化窗口。标签均为实际执行候选与保持的差值；原版未来事件只用于分层选窗。按剩余总预算限制采集秒数，保存 `PLAN_SHA` 和 `EVENT_SHA`，失败保留原目录，不补零。

```text
python event_food.py E/scan/survey.json 18 E/plan.json
python collect.py LIVE --plan E/plan.json --survey E/scan/survey.json --out E/branches --workers 3 --seconds 850
python event_data.py E PLAN_SHA
python event_train.py register E S PLAN_SHA STABLE_SHA DAY SEED1 SEED2 ...
python collect.py LIVE --validation E/locked/protocol.json EVENT_SHA --out E/validation --workers 3 --seconds REMAINING
python event_train.py export E S EVENT_SHA
python event_train.py evaluate E S EVENT_SHA
python event_replay.py E S R EVENT_SHA
```

`evidence.json` 的 `strata` 可重叠，不按分层总数累加样本。`event_head` 用 5 个与粮食补贴开启幅度相交的截断线性特征，分别对应研究采购、饥饿、居民收入、研究市场请求和现金流；每次拟合只在该特征有响应且输出有标签的训练世界中优化最差留一改善。`protocol.json` 同范围对照和校正模型使用相同门槛。`audit.json` 仅含预登记的新验证面板；`retrospective.json` 分开记录两个历史验证面板，不作为独立验证。

`python event_safety.py E EVENT_SHA` 仅适用于每组都为保持和单独开启补贴的验证面板。输出 `safety.json`，单列 30 日饥饿下降、90 日人口相对减少或饥饿上升的组。预测顺序为 30 日人口、饥饿、90 日人口、饥饿（Q12），真实人口用人数差，饥饿用 Q16 差。两端点不能证明期间没有饥荒。

### 同预算科研权重候选（PKAI 7）

`L` 为新目录，`OLD` 是同配置旧版训练轨迹 `survey.json`，仅用于检查原版观测及已有候选不变，不混用旧标签。`LIVE` 展开为新版 `--project PROJECT --godot GODOT --build BUILD`。用 `survey.py` 扫描 39000、39003、39011 各 365 日到 `L/scan`，长期扫描同种子 1000 日到 `L/long`。按剩余采集预算分配秒数，先保存每次登记打印的 SHA；某步失败保留现场并停止。

```text
python lane_plan.py OLD L/scan/survey.json L/plan.json
python collect.py LIVE --plan L/plan.json --survey L/scan/survey.json --research --out L/branches --workers 3 --seconds SECONDS
python lane_audit.py L OLD PROJECT SHA
python lane_long.py L/long/survey.json L/long/plan.json
python collect.py LIVE --plan L/long/plan.json --survey L/long/survey.json --research --out L/long/branches --workers 3 --seconds REMAINING
python lane_audit.py L/long --long PROJECT LONG_SHA
```

`allocation.json` 将权重变化与调序、前插、调整总份额分开。逐臂从 `AI_RESEARCH` 日志核对结算发布，按同一科技追踪两侧队首进度；仅双方仍为排队态才相减。后期只按训练世界原版时间线选择靠近 30 日终点之后的完成事件，不把未来完成日送入模型。

### 科研换队首预测与全轨迹配对

`python lane_train.py L OLD_SCAN PROJECT PRIOR PARENT_SHA EARLY_SHA LONG_SHA OUT`：从 `PRIOR/locked` 读取冻结权重，复核两批同构建训练分叉，整世界留一，输出 `report.json`、三组 PKML 和向量。`completion` 分开统计 MOVE 和其他非保持行动，损失指相对保持少完成科技，单位 Q12。不是独立验证。只在训练观测的单一领域上拟合 90 日完成差，禁止从其他领域无响应推断安全。

基于训练调查的配对必须给 `benchmark.py` 同时传 `--groups BRANCHES --survey SURVEY_JSON`，种子、构建、源码和总天数（含 5 天预热）一致。先验证调查原始日志，再对比所有国家每条 RULES 决策的非 trace 字段，遇到差异即停。`packet_audit.py` 仍须独立复核完整对照。失败目录不能用于验收或拼接成新对照。

### 控制命令与历史样本隔离

AI 分叉、连续基线、冷恢复、调查和 `country_ai_perf.gd` 都不替玩家回应建家邀请。普通 settlement soak 仍按原流程选第一张卡。分叉继续等前一日家族视图发布，并断言没有玩家代选。若需要有玩家命令的实验，应在两条路径回放相同命令和生效日期，不能仅改一端。

`benchmark.py` 绑定 `collect.revision`，含实际分叉和 soak 驱动摘要。带科研发布的样本还要匹配当前 `:rv1:` 探针。即使二进制和游戏内容未变，旧代选驱动的标签也不能与新驱动配对。旧权重只能作为冻结诊断输入。按原始日志和模型核验推理不能替代吞吐关卡；`--waterfall` 分段计时不作为发布证据。

`python lane_validation.py RUN PROTOCOL_SHA FROZEN_MODELS LOCKED_PARENT`：在采样前用 `RUN/validation.json` 固定验证种子、日期、当前采集版本、旧训练版本、三份模型与训练报告 SHA256。按 `collect.py --validation RUN/validation.json PROTOCOL_SHA --out RUN/validation` 采集，拒绝缺组、无选择组、错误划分或冻结文件变化。只在完整面板比较同输入范围父模型与科研交互；未出现目标事件时零漏报不表示已验证召回。

### 前瞻科研验证与扩张分项诊断

`progress_panel.py` 只读验证种子，和只允许训练种子的 `survey.py` 分开。先核对本机历史登记，使用从未采过的新种子，锁定日期上限、驱动、模型和选样代码。逐个世界只取第一次满足以下条件的观察：原版与保持一致、领域 2 队首进度至少 90%（3687/4096）且有该领域的合法 MOVE。选样不使用实际完成日、后续人口或模型评分。无命中写入 `missing`，不替换种子。干预分叉仍跑满 90 日。

```text
python progress_panel.py register RUN FROZEN PROJECT GODOT BUILD 1200 SEED1 SEED2 ...
python progress_panel.py scan RUN FROZEN PROJECT GODOT PROTOCOL_SHA
python progress_panel.py capture RUN FROZEN PROJECT GODOT PROTOCOL_SHA REMAINING_SECONDS
python progress_audit.py RUN PROTOCOL_SHA FROZEN PROJECT PARENT_LOCKED
```

`FROZEN` 是 `lane_train.py` 导出目录，`PARENT_LOCKED` 按训练报告里的父锁摘要校验。`REMAINING_SECONDS` 从总采集限额中扣除扫描等耗时。审计按原始日志重选、核对分支、存档与恢复证据，列出逐世界的预测、同范围父模型、越界列和实际选择收益。`completion.move` 包括同包其他领域 MOVE，结合 `move_domains` 区分。模型不可用时，强制排序只供诊断。

`python land_rank.py LAND PLAN_SHA FROZEN TRAINING_REPORT_SHA PARENT_LOCKED` 读取 `LAND/survey.json`、原世界子目录、`plan.json` 和 `branches/`。全包评分和只换地块的目标排名分别输出。后者排除无目标、继承地块的税收或补贴变体，要求至少两个非领土特征一致的不同目标。按真实收益非平局对计分，预测打平算半分，不能据一个世界认定可部署。

### 在途采购续算回归

使用同一新构建重新运行 `continuity.py --project PROJECT --godot GODOT --seed 940 --day 3059 --baseline 1 --out NEW_DIR --verify-packet`。该窗口同时覆盖在途采购和多个合法扩张目标。检查连续轨与冷恢复轨的逐日域、候选包、30/90 日结果。D7T1 v2 数据仅用于故障取证，不可跨版本复用旧存档或训练锁。

### 地块预测覆盖率

`python land_coverage.py LAND PLAN_SHA FROZEN TRAINING_REPORT_SHA PARENT_LOCKED` 按 `land_rank.py` 相同参数验证采集、候选、日志和冻结权重，生成 `coverage.json`。对非领土策略一致的不同目标，报告输入特征实际区间与模型校准区间、区间外目标数、预测得分去重数、排序正确/错误/同分对数及变化的领土标签索引（14/15 为 30 日，30/31 为 90 日）。不计入实际效用相同的对；若全为同分，50% 是同分计半分的结果，不代表识别了任意一对。不能靠放宽模型支持范围解决样本缺失。

### 扩张预测实验（不启用）

```text
python land_train.py MODELS PARENT_REPORT_SHA LOCKED NEW_OUT --source ROOT1 PLAN_SHA1 --source ROOT2 PLAN_SHA2
```

每个 ROOT 都按 `land_rank.py` 的原始扫描、完整声明计划、逐臂日志、存档和 91 份逐日哈希核对。不同 ROOT 必须同构建、同驱动、同内容，不能重复窗口，不能从失败计划摘出部分样本。训练只取原版扩张与相同其他政策的不同扩张目标，排除继承同一目标的跨政策方案。只接受相对保持臂的 30/90 日领土与启动减失败四个标签，按世界、窗口、目标三级等权。仅两个训练世界时只有样本内报告；至少三个世界才对新增输出做逐世界留一，父模型未按此重训，不代替独立测试。

`land_head.py` 在 Tiny 和 Small 各层使用两个完全断开的单元。扩张标记控制通道，价值、距离、规则评分之一及其缩放、方向由训练数据选取；按标量路径的舍入和饱和枚举有符号权重对，最小化带正则的 Huber 损失。增援与无目标不激活。只写 14/15/30/31 四个输出，其他输出须逐位相同。线性对照为原冻结文件，支持范围和误差门槛保持不变。`report.json` 的 `order` 为只看目标的诊断，`chosen` 是包含回退的全包结果。导出的三个模型及向量可用 `check_vectors.ps1` 和 `browser_test.py` 核验。

`--pairwise` 在绝对 Huber 之外，加同一窗口内不同目标间的结果差 Huber（实际平局亦保留）；`--require-spread` 排除量化后在任一训练窗口所有目标激活完全相同的基函数。它不保证最终整数评分可区分或排序正确，亦不能仅按稳定平局规则选中最优地块就宣称预测正确。导出目录以最后发布且校验匹配的 `report.json` 为准，拒绝复用已有目录。

`report.json` 各模型的 `world_balanced` 分开汇总冻结对照、样本内和只重训地块读出的逐世界留一（不足三个世界时为 `null`）。先在每个窗口内比较不同地块，再按窗口、世界等权。`target_accuracy` 排除实际平局，预测平局计半分；没有可比对的世界不进入准确率分母，全部不可比时为 `null`，另列 `ranked_worlds` 和 `target_pairs`。`target_regret_q12` 是限于地块的最优效用减强制首选效用，不是游戏收益。`gated_changes` 与 `gated_gain_q12` 是离线对全包应用支持范围及误差门槛后相对原版的改选次数和收益，回退计零；不能当作在线运行证据。`outside_windows_by_feature` 每个窗口的每项越界特征只计一次，不能将各列相加作为窗口总数。

### 单特征与联合地块投影对照

同一份 `--source` 全量列表、同一父报告与锁文件分别运行 `land_train.py ... --pairwise --require-spread` 和 `land_train.py ... --pairwise --require-spread --joint`，输出到不同新目录。后者只在断开的第一层通道写入三项 INT8 系数，使用价值、距离、原版评分的联合投影及其补值，不新增输入、不用地块编号。`basis` 单项为列、倍率、方向；联合为三项系数及方向。`fold_readouts` 保存各折基与权重。每个基按世界缓存损失和可用性，合并时直接排除留出世界，禁止从总损失减去留出项，避免浮点抵消或留出世界的可区分性影响拟合。

`resolution` 仅比较实际效用不相同的目标对，按输入相同、32 项整数预测相同、最终除法丢失差异、分组除法丢失差异、加权抵消进行互斥归因。`tied_pairs_by_stage` 是对数，`exact_diagnostic_accuracy` 是反事实地保留分组与最终除法前精度、按原性格权重计算的世界等权准确率；没有改变模型输出、运行时评分、误差门槛或执行策略。降低同分数不代表降低选择损失。

### 全网络逐世界重训（仅离线诊断）

`land_network.py` 不加载历史权重。输入为固定 SHA 的地块训练报告、同批原生 `AI_PREFERENCES=` 日志及报告 `sources` 顺序的全量采集目录。每个世界对应一行偏好，按种子升序，表必须相同。至少四个训练世界；外层留出一个，排序中的下一个（末位回绕）只用于早停，余下用于拟合和范围计算。每折按相同的原始完整行动包拟合零变化、相对保持臂的掩码岭回归、Tiny、Small；MLP 使用固定种子、Huber、PKML 2 整数预测早停。未观测标签不参与损失。**不使用独立验证或测试世界，不提供生产校准**，门槛固定 65535 禁止干预。

```powershell
# $roots 是有序目录数组；三个 SHA 须从各自冻结记录读取，不能由待验文件自签。
$env:OPENBLAS_NUM_THREADS='1'
& $py $dir/land_network.py $manifest $manifestSha $catalog $catalogSha $folds @roots
# 记录输出的 $reportSha，在已加载 MSVC 和 Emscripten 的终端执行；只传绝对工具路径。
& $dir/check_land_folds.ps1 -Folder $folds -ReportSha $reportSha -Python $py -Browser $edge -Compiler $emcc *> $platformLog
if ($LASTEXITCODE) { throw 'platform checks failed' }
& $py $dir/verify_land_network.py $folds $reportSha $platformLog $manifest $catalog $verified @roots
```

`folds/report.json` 的 `models.*.full` 是完整行动包，`land` 只比较其他政策不变的地块。`forced_regret` 是最优臂与无视门槛的首选臂之差；`rules_regret` 以原版为首选。两者均按可观测共同目标计算 Q12 损失，越小越好。`coverage` 是除留出世界外所有训练世界可提供的范围诊断，实际 `full.supported` 更严格，还排除了早停世界。每折导出三个非零基准/模型及留出臂向量，根报告最后发布。复核器重新训练并比较整个文件集合，核对每折本机、浏览器日志中的条数、大小、模型身份和顺序。仅用于同工具链复现，不是 Android 或实际游戏决策验收。

### 首选损失与经济混合场景

`economy_windows.py` 复核训练种子的整条 RULES 扫描，从第 366 日起只取同时有税收、粮食补贴、科研备选且还剩 90 日的决策。按种子顺序交替取各自饥饿较高、较低的极值，同值取最早日；高低是相对各世界而言，不表示发生饥荒。一个世界缺窗就拒绝整批。先固定计划再分叉，不能从采集失败的计划取子集。

```powershell
# $sample 为 survey.py 的全新输出目录，$catalog 记录同构建各种子原生 AI_PREFERENCES。
$planSha = & $py $dir/economy_windows.py $sample/survey.json $sample/plan.json
if ($LASTEXITCODE) { throw 'plan failed' }
& $py $dir/collect.py --godot $g --project $project --build $build --plan $sample/plan.json --survey $sample/survey.json --out $sample/branches --workers 4 --seconds $remaining
if ($LASTEXITCODE) { throw 'capture failed' }
& $py $dir/objective_matrix.py economy $sample/plan.json $planSha $catalog $catalogSha $matrix $sample
```

同一命令的 `land` 模式改用冻结地块报告、报告 SHA 和对应的多个目录。两个域分别报告，不混合内容版本。`land_network.py --domain economy --objective combined` 可独立训练一组。四组分别为 `huber` 原版、`regret` 加首选损失、`selection` 以整数策略首选损失优先早停、`combined` 两者同时启用。首选损失只比较同包，取非最佳中对实际效用高估最多者，与真实最佳组的平均误差做正部 Huber；平局均分梯度，缺失输出按同包公共掩码排除。早停使用另一训练世界的真实性格权重、整数舍入与稳定同分顺序，损失一致才比较原配对误差。`comparison.json` 要求四组折、来源、零预测与线性对照、实际标签和回退一致，区分强制排名和真正改选；安全计数是强制首选相对规则在 30/90 日端点的人口下降、饥饿上升窗口数，不是年度事故率。

在 x64 MSVC + Emscripten 环境下，`python batch_vectors.py FOLDS REPORT_SHA --compiler EMCC --browser EDGE` 将本机及浏览器各编译一次，并让同一 `vectors.cpp` 依次逐模型运行全部检查；默认非批量入口仍只接受一个模型。将标准输出存到新日志，按上节 `verify_land_network.py` 命令复训核对，经济模式的 manifest 为计划文件、目录为 `$sample`。拒绝缺行、乱序、错误退出或哈希不符的证据。

## 后续战略学习

见[分层设计、轨迹字段和实验关卡](../../docs/architecture/country-ai-strategy.md)。当前分叉数据是监督预测样本，不是连续强化学习轨迹；不要把不同候选的终点串成一个国家的发展历史。

## 家族事件冷恢复回归

PKEC75/ECP2 74 需使用匹配的最新家族目录和二进制，不得沿用旧训练锁。先运行 `tests/family/family_event_subscription_restore_test.gd`，再按实际调查得到的原版下标运行 `continuity.py --project PROJECT --godot GODOT --seed 39003 --day 1937 --baseline 0 --out NEW_DIR --verify-packet`（下标 0 仅针对 `276CEE41:catalog-941979E0`）。新版本相同种子可能没有原来的事件；必须额外检查定向晋升用例，不以未触发的 91 日窗口代替。

## 同源补采与配对复核

先保存原经济矩阵 `comparison.json` 的 SHA-256（`$oldSha`），保留原扫描、分支、目录和性格日志。`$ext` 是全新空目录，以下示例预算为 96 个模拟进程，不是 96 个样本。每一步若非零退出立即停止。

```powershell
$extraSha = & $py $dir/coverage_windows.py $sample $planSha 96 $ext/plan.json
if ($LASTEXITCODE) { throw 'registration failed' }
& $py $dir/collect.py --godot $g --project $project --build $build --plan $ext/plan.json --survey $sample/survey.json --out $ext/branches --workers 4 --seconds $remaining
if ($LASTEXITCODE) { throw 'collection failed' }
& $py $dir/objective_matrix.py coverage $ext/plan.json $extraSha $catalog $catalogSha $ext/matrix $sample $ext
if ($LASTEXITCODE) { throw 'training failed' }
$newSha = (Get-FileHash $ext/matrix/comparison.json).Hash
& $py $dir/coverage_audit.py $matrix $oldSha $ext/matrix $newSha $sample $ext $catalog $ext/audit.json
if ($LASTEXITCODE) { throw 'audit failed' }
```

`audit.json` 中 `all_windows` 和 `supported_after` 分别按补采前、后排列。后者在同一批补采后受支持的窗口上比较强制首选；实际未校准模型始终使用原版。该复核不替代平台检查：四组都按前述 `batch_vectors.py` 生成日志，`verify_land_network.py` 使用 `$ext/plan.json`，末尾目录按 `$sample $ext` 传入。

## 危机场景敏感性与独立验证

以下 `$ext` 是完整补采目录，`$sample` 是原经济扫描与分支目录，`$parentSha` 为提前保存的 `$ext/matrix/combined/report.json` 的 SHA-256。使用隔离环境及 `OPENBLAS_NUM_THREADS=1`，每步检查退出码；输出均用新路径。不要在验证后改变模型、删除失败世界或按支持情况筛选数据。

```powershell
$matrixSha = & $py $dir/balanced_panel.py $sample $ext $catalog $parentSha $panel
if ($LASTEXITCODE) { throw 'panel failed' }
# 用前述 batch_vectors.py 对 matrix.json 中四份报告分别运行，将输出存入 $logs/<variant>.log。
& $py $dir/balanced_panel.py $sample $ext $catalog $parentSha $panel --verify $matrixSha $logs $proof
if ($LASTEXITCODE) { throw 'panel verification failed' }
# $seeds 是预先指定的至少 19 个未使用验证种子，按升序传入，$day 为固定决策日。
$sha = & $py $dir/balanced_freeze.py $sample $ext $catalog $parentSha $frozen $day @seeds
if ($LASTEXITCODE) { throw 'registration failed' }
& $py $dir/collect.py --project $project --godot $g --build $build --validation $frozen/protocol.json $sha --out $capture --seconds $remaining --workers $workers
if ($LASTEXITCODE) { throw 'incomplete validation' }
$reportSha = & $py $dir/balanced_validation.py $sample $ext $catalog $frozen $sha $capture $results
if ($LASTEXITCODE) { throw 'evaluation failed' }
& $py $dir/balanced_vectors.py $frozen $sha $capture $results $reportSha $vectorProof --compiler $emcc --browser $edge
if ($LASTEXITCODE) { throw 'platform mismatch' }
```

四组为 `uniform`、`balanced`、`tight`、`balanced_tight`；均重新拟合输出层，另附原父模型结果。最终预登记比较零预测、线性、Tiny/Small 父模型及各自 `tight`。`score_error.gap_bound` 使用实际整数政策评分与规则的差，`supported_gap_bound` 只用范围内世界；`full.validation_bound` 则使用共同掩码下的预测效用差。三者不能混用。`forced_*` 均为忽略门槛的离线诊断，非真实政策收益。

## 科研已提交向量与财政配对

`research_panel.py` 直接读取已冻结的独立验证目录（包含 `frozen`、`validation`、`results`）。复用采集时相同项目和构建，运行前固定 protocol.json 与 results/report.json 的 SHA-256。命令打印计划及报告的摘要；仅复核时将 `--godot $g` 换为 `--plan-sha $replaySha`，报告使用回放目录外的新文件。

```powershell
& $py $dir/research_panel.py $validationRoot $project $protocolSha $reportSha $replay $build $replayReport --godot $g
if ($LASTEXITCODE) { throw 'research replay failed' }
# $control 是 balanced_panel.py 的原四组输出目录；$tightSha 固定其 tight/report.json。
$fiscalSha = & $py $dir/fiscal_contrasts.py $sample $ext $catalog $control $tightSha $fiscal
if ($LASTEXITCODE) { throw 'fiscal fit failed' }
# 按 matrix.json 的 reports 对 tax / food / both 分别执行 batch_vectors.py，标准输出放入 $logs/<key>.log。
& $py $dir/verify_fiscal_contrasts.py $sample $ext $catalog $control $tightSha $fiscal $fiscalSha $logs $proof
if ($LASTEXITCODE) { throw 'fiscal refit or vectors failed' }
```

`by_endpoint` 依次对应提交当日、30 日、90 日，`changed_progress` 统计有任一科技进度不同的行动数，不是科技数量或净增益。财政对照报告的 `metrics.<model>.all_windows`、`modules` 分别按 tight 基准与新训练结果排列。该实验只读取训练组，不要将科研回放或独立验证终点输入拟合器。

## 财政联合输出层：下一批独立验证

保持原验证日，事先确认 `$newSeeds` 未用于过往实验，`$previous` 为旧 `frozen` 目录，`$previousSha` 是旧协议摘要，不读取旧验证标签。`$bothSha` 是财政矩阵中 `both/report.json` 的摘要。构建、项目和性格表须与原训练一致。

```powershell
$sha = & $py $dir/fiscal_freeze.py $sample $ext $catalog $previous $previousSha $fiscal $bothSha $frozen @newSeeds
if ($LASTEXITCODE) { throw 'registration failed' }
& $py $dir/collect.py --project $project --godot $g --build $build --validation $frozen/protocol.json $sha --out $capture --seconds $remaining --workers $workers *> $log
if ($LASTEXITCODE) { throw 'incomplete validation' }
$reportSha = & $py $dir/fiscal_validation.py $sample $ext $catalog $previous $fiscal $frozen $sha $capture $results
if ($LASTEXITCODE) { throw 'unmatched fiscal panel' }
& $py $dir/balanced_vectors.py $frozen $sha $capture $results $reportSha $vectorProof --compiler $emcc --browser $edge
if ($LASTEXITCODE) { throw 'platform mismatch' }
```

`pairs.tiny.rules` 等比较的是财政联合模型强制首选相对基准的实际观测收益。每世界一个窗口，正值更好；报告 10,000 次世界配对重采样的百分位区间，不是上线证据。

若整个批次因预算耗尽而停止，确认无进程继续写入并保留完整日志。`validation_checkpoint.py CAPTURE PROTOCOL SHA LOG NEW_MANIFEST` 只核对，不追加采集。下一批另计预算，使用相同参数追加 `--stage MANIFEST_SHA NEW_CAPTURE` 在新目录准备已核验的证据，随后原样使用登记协议运行 `collect.py`。已完成臂从日志重验，因中断未生成检查点的臂从原始 PKSV 完整执行。不得针对模拟失败或一致性失败使用此流程。

## 扩展财政训练世界

先用 `survey.py` 和相同内容版本扫描 12 个全新训练种子。`$frozen` 和 `$sha` 为财政联合登记目录和协议摘要，`$sample`、`$ext`、`$catalog` 为父训练输入。以下 `$fresh/sample` 是新的扫描目录。前 8 个世界参与取样，后 4 个只用于检查未见输入，不读验证结果。

```powershell
$planSha = & $py $dir/diverse_windows.py $fresh/sample/survey.json $frozen $sha $fresh/plan.json
if ($LASTEXITCODE) { throw 'new world registration failed' }
& $py $dir/collect.py --project $project --godot $g --build $build --plan $fresh/plan.json --survey $fresh/sample/survey.json --out $fresh/branches --seconds $remaining --workers 4
if ($LASTEXITCODE) { throw 'incomplete interventions' }
$fitSha = & $py $dir/diverse_fit.py $sample $ext $catalog $frozen $fresh $planSha $fresh/models
if ($LASTEXITCODE) { throw 'coverage fit failed' }
& $py $dir/verify_diverse.py $sample $ext $catalog $frozen $fresh $fresh/models $fitSha $fresh/verified.json --compiler $emcc --browser $edge
if ($LASTEXITCODE) { throw 'refit or platform mismatch' }
```

`coverage.selection` 是选样世界混合决策范围，`coverage.probe` 是另外四个训练种子的输入检查。两者的 `missing` 按特征上限和下限分别累计。`diagnostics` 只比较新增八个有完整结果的窗口，逐折排除被评估世界并从零重训。不能把训练内结果与独立验证集的收益直接合并。

跨年性能基准：`benchmark.py` 每个模式启动前和结束后核对 `country_ai_perf.gd`、`headless_perf_record.gd`，哈希写入 `paired.json` 的 `perf_driver`。`compare_runs.py` 拒绝单侧缺失、格式错误或指纹不一致；两份历史报告都未记录时仅标 `perf_bound=false`，不能用作已锁定驱动的性能证据。测量天数加 5 日预热计算年界，恰逢末日也要确认。

### 编辑器 GUARDED 核验（非发布模型）

F5 的 `--country-ai-guarded` 已接入。命令行使用当前 Windows 调试版及已构建 DLL，使用独立输出目录。`PK_AI_POLICY=RULES` 可覆盖试用。相同策略与模型才能恢复实验档。无任何玩家遥测。

```powershell
$root = (New-Item -ItemType Directory -Path Build/guarded-local).FullName
foreach ($tag in 'first','rules','second') {
    $folder = (New-Item -ItemType Directory -Path "$root/$tag").FullName
    $mode = if ($tag -eq 'rules') {'rules'} else {'guarded'}
    $env:PK_AI_POLICY = if ($mode -eq 'rules') {'RULES'} else {''}
    & $g --headless --path Project/project-keynes --use_data_core --use_data_core_weather --country-ai-guarded --script res://tests/game/country_ai_perf.gd -- economy_auto_pod=true days=555 seed=1100014 width=40 height=28 speed=50 foreign_count=3 population_scale=0 "label=$mode" "output_dir=$folder" country_ai=ACTIVE *> "$folder/stdout.log"
    if ($LASTEXITCODE) { throw 'simulation failed' }
}
& $py tools/country_ai_train/guarded_smoke.py $root/first $root/rules $root/second
```

检查完整重复记录、对照首次分歧、两期预测安全条件及下一次同国记录中的税率生效。单一世界仅作接线回归，不可当作校准或年度验收。
