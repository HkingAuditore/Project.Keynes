# Project.Keynes 文档总导航

本仓库文档采用**双主轴“总-分”结构**，并按生命周期严格区分**活文档（当前事实）**与**过程文档（计划/验收/历史）**。

---

## 按主轴查找

| 主轴 | 入口 | 定位与职责 |
|---|---|---|
| **产品玩法线** | [总玩法文档](design/README.md) | 玩家视角的游戏定位、核心循环、时代推进与各分系统玩法规则（活文档） |
| **技术架构总纲** | [模拟内核架构](architecture/README.md) | 跨模块长期宪章：目标架构、当前运行态、模块地图、边界棘轮与开发指南 |
| **技术架构分域** | [业务系统规格](systems/README.md) | 按 10 个业务域组织的当前生效技术规格与专项开发约束 |
| **工程与运维** | [工程运维手册](guides/README.md) | 从源码构建、一键环境配置、桌面/Web/Android 导出、排障与 AI skill |
| **自动化工厂** | [工厂文档](factory/README.md) | PR 自动审查/修复流程、质量门禁与 Qodo 规则覆盖 |
| **活跃计划** | [活跃计划索引](plans/README.md) | **仅放尚未落地的计划与待定决策**；完结后合入活文档并归档 |
| **历史归档** | [归档说明](archive/README.md) | 已落地计划、带日期验收/审计、历史状态月度快照、早期 DOTS 迁移记录 |

---

## 就近文档（随代码/资产存放）

- **原生扩展说明**：[gdext/README.md](../gdext/README.md)
- **数据目录指南**：[Project/project-keynes/data/README.md](../Project/project-keynes/data/README.md)
- **地形 Shader 开发指南**：[Project/project-keynes/shaders/SHADER_DEV_GUIDE.md](../Project/project-keynes/shaders/SHADER_DEV_GUIDE.md)
- **测试套件说明**：[Project/project-keynes/tests/README.md](../Project/project-keynes/tests/README.md)
- **AI Skills 真源**：`skills/*/SKILL.md`（分发方式见 [AI skill 目录](guides/ai-skills.md)）
- **工具目录说明**：`tools/*/README.md`（地图语言、经济工作台、性能基线、AI 训练、桌面启动器等）

---

## 文档体系规范（必守）

1. **活文档只写现状**：`docs/design/`、`docs/architecture/`、`docs/systems/` 只描述当前生效的规则与实现；代码与文档不一致时，以代码和可复现运行结果为准并同步修正文档。
2. **计划完结必归档**：`docs/plans/` 仅存放活跃计划，文档前 15 行必须带状态头（`状态：`、`关联域：`、`落地去向：`）。计划验收完成后，将长期结论合入对应活文档，原计划迁入 `docs/archive/plans/`；一次性 Agent 调试笔记不得提交进 Git。
3. **禁止无限追加巨无霸文件**：
   - 功能专项约束按业务域写入 `docs/systems/<domain>/constraints.md`，`docs/architecture/feature-guides.md` 仅作索引（≤ 300 行）。
   - `docs/architecture/feature-status.md` 仅保留最近 30 天活跃验证记录（≤ 600 行），更早记录按月切分至 `docs/archive/status/YYYY-MM.md`。
   - `docs/architecture/module-map.md` 只维护模块定位表，不再在头尾追加零散 PR 补丁段落。
4. **命名与位置卫生**：
   - `docs/` 下新文件统一使用**英文小写 kebab-case**（如 `trade-route-settlement.md`）。
   - `docs/` 根目录白名单仅允许 `README.md` 与 `build-from-source.md`（历史硬引用保留）。
   - 禁止向已废弃目录（`Project/project-keynes/docs/`、`worklog/`、`references/`、`docs/cpp-dots-runtime/`、`docs/visual-optimization/`）新增文档。
5. **机检兜底**：上述规则由 `tools/ci/check_docs_hygiene.py` 在本地与 CI 静态门禁中强制检查。
