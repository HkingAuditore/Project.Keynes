# Project.Keynes

一个基于 **Godot 4.6** 与 **C++ GDExtension（`gdext/`）** 的程序化六边形世界经济与文明模拟游戏。

- **前台（GDScript）**：负责界面展示、画面渲染、玩家输入转发与流程编排（`Project/project-keynes/`）。
- **后台（C++ `dots_ext`）**：负责确定性逐日模拟——气候、经济、市场、贸易、税收、家族、科技、理念、军事、外交与国家 AI（`gdext/src/`）。

---

## 文档总入口

- **[文档总导航](docs/README.md)**：产品玩法线、技术架构线（按业务分域）、工程运维、活跃计划与历史归档的统一入口。
- **[总玩法文档](docs/design/README.md)**：游戏定位、核心循环、11 时代演进与各系统玩法规则。
- **[模拟内核架构](docs/architecture/README.md)**：目标架构、当前运行态、模块地图、边界约束与开发流程。
- **[AI 协作宪章](AGENTS.md)**：核心不变式、静态守卫命令与交付门禁。

---

## 快速开始

### 1. 克隆仓库（含子模块）

```bash
git clone --recurse-submodules <repo-url>
```

> `godot-cpp` 为必需子模块，未初始化会导致原生扩展无法编译。

### 2. 编译原生扩展

- **Windows**：先关闭 Godot，再运行 `gdext\rebuild.bat`
- **macOS**：运行 `gdext/rebuild.sh`

完整工具链版本、Web / Android 导出与新设备一键检查清单见 **[从源码构建](docs/build-from-source.md)** 与 **[工程与运维手册](docs/guides/README.md)**。

### 3. 运行项目

用 **Godot 4.6** 打开 `Project/project-keynes/`，主场景为 `scenes/main_menu.tscn`。

---

## 本地验证

- **静态架构守卫**：按 `.github/workflows/runtime-checks.yml` 中 `Static architecture guards` 运行 `python tools/ci/<guard>.py`。
- **工厂单测**：`python -m unittest discover -s tools/factory/tests`
- **运行时与存档回归**（需 Godot 与已编译扩展）：`python tools/ci/run_regression_checks.py --import --roundtrip`
- **确定性与回放检查**：`python tools/ci/check_golden_determinism.py`、`python tools/ci/check_replay_matrix.py`

> `WebBuild/`、`Build/`、`Exports/` 为本地构建产物，已加入 `.gitignore`，不进版本库；严禁启用 Git LFS，FMOD `.bank` 统一通过 `tools/audio/soundbank_release.py` 管理。
