# 专项开发约束（总索引）

本页只做按业务域的入口索引（行数上限 300 行，由 `tools/ci/check_docs_hygiene.py` 机检）。
跨模块通用规则见 [development-guide.md](development-guide.md)；改到具体功能时，直接进入对应业务域的 `constraints.md`。

| 业务域 | 专项约束文档 | 涵盖主题示例 |
|---|---|---|
| **经济与社会系统** | [docs/systems/economy/constraints.md](../systems/economy/constraints.md) | 跨市场路线和每日多商品结算、黄金采购与铸币、启动生产者的原料与建设材料、生产者选择计时与报价对照、就业匹配的建筑引用 等 26 项 |
| **军事系统** | [docs/systems/military/constraints.md](../systems/military/constraints.md) | 军事摘要的市场报价和国有建筑清单、军团人员、训练和交割、战争指挥与军团调度、军事 3.0：军团、战线与评估（2026-12-23）、军事财政与工作区 等 22 项 |
| **外交系统** | [docs/systems/diplomacy/constraints.md](../systems/diplomacy/constraints.md) | 外交档案的条约国、宣战确认、双边条约谈判 |
| **国家 AI 系统** | [docs/systems/ai/constraints.md](../systems/ai/constraints.md) | （预留域约束入口） |
| **科技与时代系统** | [docs/systems/technology/constraints.md](../systems/technology/constraints.md) | 地方议会与时代门槛、时代晋升、科技详情栏效果优先级、科技前置、科技内容节奏审计（2026-11-08） 等 7 项 |
| **世界与气候系统** | [docs/systems/world/constraints.md](../systems/world/constraints.md) | 山地起伏调参与验收、季节输入日期与经济恢复周期、物种出现保底（2026-11-20）、天气场分类与降水频率（2026-11-20）、土地承载力 等 6 项 |
| **渲染与视觉系统** | [docs/systems/rendering/constraints.md](../systems/rendering/constraints.md) | 聚落与行政区道路、近景氛围、海岸平移性能复测、地图自然点缀、天气与光照 Shader 等 16 项 |
| **界面（UI）系统** | [docs/systems/ui/constraints.md](../systems/ui/constraints.md) | 氏族的黎明教学战役与氏族纪事手册、国家面板按进程开放、玩家操作反馈、移动端帧预算与分块显示、移动端滚动窗口 等 17 项 |
| **音频系统** | [docs/systems/audio/constraints.md](../systems/audio/constraints.md) | （预留域约束入口） |
| **核心运行时系统** | [docs/systems/runtime/constraints.md](../systems/runtime/constraints.md) | 国家业务快照列校验、脚本原生访问边界、原生扩展握手、主线程服务完成与工作线程唤醒、加载期目录准备 等 9 项 |

## 新增约束规则

- 新增某功能的专项开发约束或回归入口时，**直接写入对应业务域的 `docs/systems/<domain>/constraints.md`**，不要再往本页追加正文。
- 如单域 `constraints.md` 超过 600 行，按子主题在同域下拆分并更新域内 `README.md`。
