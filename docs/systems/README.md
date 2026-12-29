# 业务系统技术规格总表

本目录是**技术架构线的“分域”部分**，按 10 个独立业务域存放**当前生效的系统规格与专项开发约束**。
跨模块的整体架构、十二域调度与模块边界见 [docs/architecture/README.md](../architecture/README.md)。

---

## 10 大业务域

| 业务域 | 入口 | 覆盖范围 |
|---|---|---|
| **经济与社会** | [economy/](economy/README.md) | 原生阶层、本地市场与定价、跨市场贸易、行政区市场、税收财政、满意度、阶层组织度、显赫家族与开拓 |
| **军事** | [military/](military/README.md) | 军事核心运行时、兵员征召与随军人口、军团编制、战线与后勤维护 |
| **外交** | [diplomacy/](diplomacy/README.md) | 双边好感、条约体系、交易桌估值与原子交割、来使事件与宣战资格 |
| **国家 AI** | [ai/](ai/README.md) | Country AI 运行时、长期战略、政策预测与玩家决策经验记录 |
| **科技与时代** | [technology/](technology/README.md) | 科技树与科研经济、环境路线差异化、时代晋升、时代奖励、跨时代经济内容 |
| **世界与气候** | [world/](world/README.md) | 地形生成、计算与渲染交接管线、作者地图管线、运河、视野迷雾与国界线 |
| **渲染与视觉** | [rendering/](rendering/README.md) | 地形 GI 烘焙、Visual Tile、建筑/资源/贸易/告警视觉运行时、光照 Profile 与美术反馈 |
| **界面（UI）** | [ui/](ui/README.md) | 建造/外交/军事/科技工作区、议和窗口、字阶辨识度、货币图标与地图覆盖层 |
| **音频** | [audio/](audio/README.md) | FMOD 集成、自适应局势音乐、UI 纸张/卷轴音效 |
| **核心运行时** | [runtime/](runtime/README.md) | PlayerController 会话、年度发展报告、运行时不变量账本与 `.pkinc` 事故包契约 |

---

## 域内文档约定

1. 每个域固定包含 `README.md`（域内文档索引）与 `constraints.md`（该域的专项开发约束与回归入口，由 `docs/architecture/feature-guides.md` 索引）。
2. 本目录只放**当前生效的规格**；带日期的一次性验收、诊断、平衡实验报告统一放入 `docs/archive/validations/`。
