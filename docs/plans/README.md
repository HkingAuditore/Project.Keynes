# 活跃计划索引

本目录**仅存放尚未落地的方案、进行中的改造计划与待拍板的玩法决策**。

## 计划文档规范

每篇计划文档前 15 行必须包含以下状态头（由 `tools/ci/check_docs_hygiene.py` 机检）：

```markdown
> 状态：draft | active | blocked | done（准备归档）
> 关联域：economy / military / diplomacy / ai / technology / world / rendering / ui / audio / runtime
> 落地去向：完成后结论合入 `docs/systems/...` 或 `docs/design/...`
```

## 完结归档 SOP

1. 计划验收通过后，将长期有效的业务规则与技术约束合入对应 `docs/design/` 或 `docs/systems/<domain>/`。
2. 将已完成的计划文档与 checklist 移入 `docs/archive/plans/`。
3. Agent 临时调试笔记（如 `agent-notes-*`）不得提交进 Git。

---

## 当前活跃计划

| 计划 | 关联域 | 当前状态 | 说明 |
|---|---|---|---|
| [diplomacy-overhaul-plan.md](diplomacy-overhaul-plan.md) | diplomacy / ui | active | 外交系统逻辑层与 UI 层改造（阶段 1–4 已实现，待真人试玩收尾） |
| [military-v3-plan.md](military-v3-plan.md) | military / ai / ui | active | 军事系统 3.0 规则、AI 与界面修改计划 |
| [family-capital-investment-plan.md](family-capital-investment-plan.md) | economy / ui | active | 家族国内异地独资经营与家族面板 |
| [stylized-instanced-grass-rendering-plan.md](stylized-instanced-grass-rendering-plan.md) | rendering | active | 俯视 360° 动漫斑驳 GPU Instanced 簇状插片草渲染方案 |
| [economy-lean4-formal-verification-plan.md](economy-lean4-formal-verification-plan.md) | economy | active | 经济系统 Lean 4 形式化验证实施计划（进度见 [progress](economy-lean4-formal-verification-progress.md)） |
| [household-need-variant-yield.md](household-need-variant-yield.md) | economy | active | 居民需求满足优化：效率、品质档次与跨需求溢出 |
| [world-difficulty-needs-assessment.md](world-difficulty-needs-assessment.md) | economy / world | draft | 世界难度与居民需求缩放实现评估 |
| [gameplay-pending-decisions.md](gameplay-pending-decisions.md) | design | active | 跨系统玩法待定项汇总 |
| [execution-queue.md](execution-queue.md) | architecture | active | 架构与系统演进执行队列 |
