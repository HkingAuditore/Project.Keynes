# 工程与运维手册

本目录集中存放构建环境、多平台导出、崩溃诊断与开发协作指南。

| 主题 | 文档 | 说明 |
|---|---|---|
| **从源码构建（主手册）** | [build-from-source.md](../build-from-source.md) | 各平台工具链版本、原生扩展编译、SoundBank 拉取与检查清单（保留在 `docs/` 根目录供脚本引用） |
| **新设备一键构建** | [bootstrap.md](bootstrap.md) | 新机器环境初始化流程 |
| **打包分发** | [packaging.md](packaging.md) | 一键编译与桌面端出包 |
| **Web 导出** | [web-export.md](web-export.md) | Project.Keynes → 浏览器导出完整指南 |
| **Web 云部署** | [web-deploy-cloud.md](web-deploy-cloud.md) | 云端托管与发布配置 |
| **Web 拆包与懒加载** | [web-pck-split.md](web-pck-split.md) | PCK 体积拆分与按需加载 |
| **Android 打包与排查** | [android-build.md](android-build.md) | 安卓构建流程与常见问题诊断 |
| **原生崩溃诊断** | [native-crash-diagnosis.md](native-crash-diagnosis.md) | GDExtension / `dots_ext` 崩溃定位手册 |
| **C++ / GDScript 协作** | [cpp-gdscript-best-practices.md](cpp-gdscript-best-practices.md) | 面向开发者的双语协作最佳实践 |
| **AI Skills 分发** | [ai-skills.md](ai-skills.md) | `skills/` 单一真源与多 AI 工具目录链接机制 |
