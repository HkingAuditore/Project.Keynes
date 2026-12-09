# 内容包（Mod）作者指南

本页写给**做内容包的人**，不是改引擎的人。装载器是 `scripts/mod/mod_loader.gd`，
只做四件事：扫描、校验、排序、挂载。它不参与模拟，也不需要改 C++。

## 已经接进游戏

`ModHost` 是启动期 autoload，会扫描 `user://mods` 与 `res://mods` 并挂载其中的内容包。
玩家把包放进 `user://mods/<id>/`（Windows 在 `%APPDATA%\Godot\app_userdata\ProjectKeynes\mods\`）
就能在下次启动时生效，不需要改工程文件。

- 挂载顺序：`user://mods` 优先。它既在排序时优先，也**后挂载**（`load_resource_pack`
  是后来者覆盖同名文件），所以玩家用 `user://mods` 能真正覆盖随包分发的 `res://mods`。
  同 id 的包以 `user://` 版本为准，只记一条 `W_PACK_OVERRIDDEN` 警告，不算错误。
- 坏包不会被挂载，错误写进日志，不会拦住游戏启动。
- 关闭方式：删掉 `project.godot` 里 `ModHost` 那条 autoload，或清空 mods 目录。
- Web 版不支持：浏览器没有可写的用户目录。

装载器会把「是否改了模拟内容」算成 `needs_catalog_rebuild`。为真时，`ModHost` 会把
`LoadingCatalogCache.bypass_prebake` 置位，之后所有 `prepare()` 调用都早退，目录改由
源编译器现场构建——这就是下面那个坑，接线已经处理，作者不需要关心。

## 玩家侧：关掉、排序、看日志

游戏里「暂停菜单 → 内容包」列出所有扫描到的包。一行三个按钮：点包名关闭或重新启用，
右边的 ↑ ↓ 调换与相邻包的位置。

- 开关与排序都**重启后生效**：pck 挂上就卸不掉，这是引擎限制。
- 关闭（`disabled`）与删目录是两回事：关掉的包仍在存档身份里，只是这次不加载。
  带原生状态的包被删掉会让旧档读不回来，被关掉则只是拒绝加载并说明原因。
- 排序只在**彼此没有依赖关系**的包之间起作用。行首的上移、行末的下移会置灰。
- 设置存在 `user://mods.cfg`，纯文本，玩家也能直接改：

```ini
[mods]
disabled=PackedStringArray("acme.broken")
order=PackedStringArray("acme.core", "acme.more")
```

`order` 只约束**相对顺序**，是软约束：与 `requires` 冲突时依赖优先，并记一条
`W_ORDER_IGNORED`；它不能用来让一个包排在自己的依赖前面。

装载报告追加写入 `user://mods.log`（超过 256 KB 轮转为 `mods.log.1`）。文件里逐包列出
挂载与否、每条问题、是否需要重建目录。导出成游戏后没有控制台，玩家反馈"装了没反应"
时先要这份文件。

## 现在能做什么

| 能 | 不能 |
|---|---|
| 追加商品、建筑、科技、事件等 `.tres` 内容 | 新增原生状态（要改 C++ 与存档） |
| 用 `entry` 脚本扩展行为（挂载期/就绪后各一个钩子） | 改既有 C++ 原型 |
| 声明依赖、可选依赖、顺序、互不兼容 | 卸载已挂载的包（只能重启） |
| 只装展示类内容（UI、本地化）而不影响存档 | 在 Web 版运行 |

## 包长什么样

```
my_mod/
  manifest.json            手写
  data/goods/coffee.tres   -> res://data/goods/coffee.tres
  assets/ui/coffee.png     -> res://assets/ui/coffee.png
  locale/zh.csv            -> res://locale/zh.csv
  scripts/main.gd          -> res://mod_scripts/<包id>/main.gd
  config.json              -> res://mod_config/<包id>/defaults.json
```

内容必须落在 `res://data/**`：游戏的目录扫描用的是写死路径，只有与基础内容同路径，
才会被现有的 Economy / Effect / Technology 编译器看到。

脚本与配置刻意放进带包 id 的专用前缀。pck 挂载后与基础内容平铺在同一个 `res://`，
不加前缀的话，一个包就能覆盖游戏自己的 `res://scripts` 与 `res://data`。

打包后的分发形态（清单在 pck 外面）：

```
mods/
  acme.more/
    manifest.json          先读它，才知道挂不挂、排第几
    pack.pck
```

清单不能放进 pck：要读 `api` / `game` / `requires` 才能决定挂载，那时 pck 还没挂上；
而且挂载后 pck 里的文件与基础内容平铺在同一个 `res://`，无法按路径追溯来源。

## 打包

```bash
godot --headless --path Project/project-keynes --script res://tools/pack_mod.gd \
    -- --src=res://mod_src/my_mod --out=user://mods/my_mod
```

工具（`scripts/mod/mod_packer.gd`）会把 `data/`、`assets/`、`locale/` 按原路径打进
`pack.pck`，把 `scripts/` 打到 `res://mod_scripts/<包id>/`，把 `config.json` 打到
`res://mod_config/<包id>/defaults.json`，最后把 pck 的 sha256 回填到清单的 `files`。

有 `scripts/main.gd` 时自动把 `entry` 设成 `res://mod_scripts/<包id>/main.gd`；作者自己
写了 `entry` 则以清单为准（装载器会校验前缀）。

## 清单字段

```json
{
  "schema": 1,
  "id": "acme.more",
  "name": "更多商品",
  "version": "0.1.0",
  "content_version": 1,
  "game": {"min": "0.9.0", "max": "0.10.x"},
  "api": 1,
  "save_impact": "additive",
  "requires": [],
  "optional": [],
  "load_after": [],
  "load_before": [],
  "incompatibilities": [],
  "files": [{"path": "pack.pck", "sha256": "…"}]
}
```

- `schema`：清单结构版本，当前只认 `1`。
- `id`：`vendor.name` 形式的小写标识，同时决定脚本/配置的前缀。
- `version`：包自己的 `major.minor.patch`。**仅作记录**，不参与任何判定。
- `content_version`：包内容结构版本，见「版本演进」一节。它参与存档判定。
- `game`：`{"min", "max"}`，声明适配的游戏版本范围（支持 `0.10.x` 这种写法）。
  装载器会与 `application/config/version` 真正比对；构建里没写版本时跳过，不误报。
- `api`：必须与装载器一致，不一致直接拒绝，不做兼容猜测。
- `save_impact`：`none` 展示类 / `additive` 只追加内容 / `state` 带原生状态。
  玩家存档记着这个值；`state` 包一旦被存档引用就不能卸载。
- `files`：pck 的路径与 sha256；sha256 不符会拒绝挂载（重新打包即可）。
- `entry`：可选，包内脚本入口，必须位于 `res://mod_scripts/<id>/` 下且是 `.gd`。
- `patches`：可选数字，声明"本包改了 N 处既有内容"。装载器**无法验证**这个数字，
  它只用来把 `save_impact` 抬到 `state`——这是作者自述，不是可信输入。

清单里出现未知字段会得到 `W_FIELD_UNKNOWN`。这不是洁癖：`require` 拼成 `requiers`
时若静默忽略，作者会以为是装载器不认依赖。

## 依赖、顺序与冲突

四条约束，两条硬的、两条软的：

| 字段 | 语义 | 缺失时 | 成环时 |
|---|---|---|---|
| `requires` | 硬依赖，必须装 | 拒绝挂载，且**沿依赖链传递** | 报错，整组不排 |
| `optional` | 装了才排在它后面 | 正常，不报错 | 忽略该顺序要求 |
| `load_after` | 排它之后（软） | 正常，不报错 | 忽略该顺序要求 |
| `load_before` | 排它之前（软） | 正常，不报错 | 忽略该顺序要求 |
| `incompatibilities` | 与它互不兼容 | 正常 | — |

- 依赖链传递：`A requires B`、`B` 因缺依赖或校验失败不挂载时，`A` 也不挂。
  挂一半的内容比不挂更难查。
- `incompatibilities` 单向声明即可：A 声明与 B 不兼容，**两个都不挂**，各报一条
  `E_INCOMPATIBLE`。作者不用两边都写。
- 同一个包对同一个 id 既要求"排在之前"又要求"排在之后"是清单自相矛盾，报
  `E_ORDER_CONFLICT`。
- 软约束与硬约束打架时依赖优先，丢掉软的那条并记 `W_ORDER_IGNORED`——
  顺序偏好没实现，不该让整组包失效。
- 软约束自己成环时，丢掉全部软约束重排一次，记 `W_SOFT_CYCLE`，包照常挂载。

排序是稳定的：每轮按「来源优先级 + id」取就绪节点，同一组包每次跑出的顺序完全一致，
确定性回放依赖这点。依赖关系永远排在来源优先级之前。

## 脚本入口

`entry` 指向的脚本在**挂载之后**实例化，两个钩子：

```gdscript
extends "res://scripts/mod/mod_entry.gd"

func on_mod_load(ctx: Dictionary) -> void:
	# pck 刚挂上：可以 load() 本包资源；别的包还不一定挂上。
	print("加载 %s" % ctx["id"])

func on_mod_ready() -> void:
	# 下一帧：所有包都已挂载，可以安全引用别的包。
	pass
```

`ctx` 是 `{id, dir, manifest, host}`。`host` 就是 `ModHost`，可用来查
`is_loaded(id)`、读 `mod_config(id)`、取 `issues()`。

- 不强制继承基类：装载器只看有没有 `on_mod_load`。缺了会报 `E_ENTRY_CONTRACT`。
- 脚本必须 `extends RefCounted` 或 `Node`，否则 `E_ENTRY_TYPE`。
- 脚本包每次装载都会记一条 `W_SCRIPT_TRUST`：**内容包里的脚本能执行任意代码**，
  只该装信得过的来源。装载器不提供沙箱。
- 脚本不会自动把 `save_impact` 抬到 `state`：展示型脚本包可以声明 `none`。
  声明值就是作者承诺——装载器无法验证脚本到底改了什么。

## 配置

包内 `config.json` 是默认值，打包后落到 `res://mod_config/<id>/defaults.json`。
首次装载时复制到 `user://mod_config/<id>.json`，之后以用户文件为准（玩家手改优先）。

```gdscript
var cfg := ModHost.mod_config("acme.more")
var speed := float(cfg.get("speed", 1.0))
```

没有 `config.json` 的包返回空字典，不算错误。用户文件里 JSON 坏了会退回默认值并记
`W_CONFIG_BROKEN`——玩家改坏一个文件不该让整个包不工作。

## 存档兼容：三级内容

| 级别 | 内容 | 影响 | 能否中途加 |
|---|---|---|---|
| L0 | UI、本地化、图标 | 不进哈希 | 随时 |
| L1 | 新商品 / 建筑 / 科技 / 事件 | 只改 `ext_hash` | 可以 |
| L2 | 原生状态、对既有条目的 patch | 改 `base_hash` | 不可以 |

规则很直接：**追加可以，删改不行**。删掉一个已经进过存档的条目，旧档会被拒绝——
存量数据失去定义，硬读只会更糟。

判定顺序固定为「基础内容 → 追加内容 → 包集合 → 包的内容版本」，先报最根本的问题：

| 结论 | 码 | 含义 |
|---|---|---|
| reject | `REJECT_BASE_CHANGED` | 基础内容变了（含 patch） |
| reject | `REJECT_EXT_REMOVED` | 存档里的追加条目没了 |
| reject | `REJECT_EXT_MODIFIED` | 追加条目被改写 |
| reject | `REJECT_MOD_STATEFUL_MISSING` | 带原生状态的包被移除 |
| reject | `REJECT_MOD_CONTENT_CHANGED` | 带原生状态的包 `content_version` 变了 |
| rebuild | `REBUILD_EXT` | 追加内容有新增，派生缓存要重建 |
| load | `OK` | 可读；包集合变化只在消息里提示 |

## 版本演进

四个版本号各管一件事，别混：

| 字段 | 何时 +1 | 后果 |
|---|---|---|
| `schema` | 清单结构变了（新增必填字段、改语义） | 旧清单被拒绝，作者必须改 |
| `api` | 装载器/运行时接口有破坏性变更 | `api` 不等的包全部拒绝 |
| `content_version` | **包写进存档的状态结构变了** | 旧档被 `REJECT_MOD_CONTENT_CHANGED` 拒绝 |
| `version` | 每次发布 | 仅记录，不影响判定 |

`content_version` 是最容易搞错的一个：补 bug、改数值、换图标都**不要**动它；
只有"存档里那段状态换了结构"才 +1。动了就意味着旧档必须迁移或新开档。

## 一个必须先知道的坑

新开游戏时，游戏会直接反序列化 `res://data/loading_catalog_v1/*.res` 的预烘快照，
省 4–5 秒。但**快照的指纹校验只在编辑器里跑**：导出包会无条件信任快照。

于是：装了改变模拟内容的包，如果快照仍然命中，新内容不会进入目录——表现为"装了没反应"。

这条已经在接线里处理：`ModHost` 把判断算成 `needs_catalog_rebuild`，为真时把
`LoadingCatalogCache.bypass_prebake` 置位并 `invalidate()`，之后无论哪个调用点进
`prepare()` 都会直接早退，加载路径从 `res://`（含已挂载的 pck）现场编译，
代价是新开游戏多 4–5 秒。

开关放在缓存自己身上而不是某一个调用点，是因为 `prepare()` 至少有两个调用方
（会话启动、地图生成）。只改其中一处，另一处会在导出包里重新把旧快照读回来。

## 错误码

| 码 | 含义 |
|---|---|
| `E_MANIFEST_MISSING` / `E_MANIFEST_JSON` / `E_MANIFEST_TYPE` | 清单缺失、JSON 坏了、顶层不是对象 |
| `E_FIELD_MISSING` | 必填字段缺失 |
| `E_SCHEMA` / `E_API` / `E_VERSION` | 与装载器要求的版本不符 |
| `E_GAME` / `E_GAME_RANGE` / `E_GAME_VERSION` | `game` 字段格式错，或与当前游戏版本不符 |
| `E_CONTENT_VERSION` | `content_version` 不是非负整数 |
| `E_ID_FORMAT` / `E_DEP_FORMAT` | id 必须是 `vendor.name` 小写形式 |
| `E_DEP_SELF` | 依赖了自己 |
| `E_LIST` | 依赖类字段必须是数组 |
| `E_SAVE_IMPACT` | `save_impact` 取值非法 |
| `E_PATCH_IMPACT` | 声明了 `patches` 却没把 `save_impact` 设为 `state` |
| `E_ENTRY_PATH` / `E_ENTRY_MISSING` / `E_ENTRY_TYPE` / `E_ENTRY_CONTRACT` | 入口脚本路径不合规 / 包里找不到 / 不是可实例化的 GDScript / 缺 `on_mod_load` |
| `E_FILES` / `E_FILES_ITEM` / `E_FILES_GLOB` / `E_FILE_MISSING` | `files` 结构错、装载期不支持通配符、文件缺失 |
| `E_HASH_MISMATCH` | pck 的 sha256 与清单不符（重新打包即可） |
| `E_DEP_MISSING` / `E_DEP_DISABLED` / `E_DEP_CYCLE` | 缺依赖 / 依赖被玩家关掉 / 循环依赖 |
| `E_INCOMPATIBLE` | 与其他包互不兼容，双方都不挂 |
| `E_ORDER_CONFLICT` | 对同一个包同时要求"之前"和"之后" |
| `E_PACK_DUPLICATE` / `E_PACK_MISSING` / `E_PACK_MOUNT` | 同根重复 id / 缺 `pack.pck` / 挂载失败 |
| `W_FIELD_UNKNOWN` | 清单里有未知字段（多半是拼错） |
| `W_PACK_OVERRIDDEN` | 同 id 被高优先级来源覆盖（正常用法） |
| `W_PACK_NOT_MOUNTED` / `W_PACK_DISABLED` | 校验没过或依赖被拦 / 玩家关掉了 |
| `W_SOFT_CYCLE` / `W_ORDER_IGNORED` | 软约束成环已忽略 / 软约束与依赖冲突已让位 |
| `W_SCRIPT_TRUST` | 包带脚本入口，能执行任意代码 |
| `W_CONFIG_BROKEN` | 玩家改坏了配置文件，本次用默认值 |

## 自检

```bash
godot --headless --path Project/project-keynes --script res://tools/verify_mod_loader.gd
godot --headless --path Project/project-keynes --script res://tools/verify_content_identity.gd
godot --headless --path Project/project-keynes --script res://tools/verify_mod_host.gd
godot --headless --path Project/project-keynes --script res://tools/verify_pack_roundtrip.gd
godot --headless --path Project/project-keynes --script res://tools/verify_mod_ui.gd
```

五个脚本共 158 项断言，都在 `user://` 下造素材、跑完自动清理，不碰工程内文件，也不需要任何手工准备：

- `verify_mod_loader`（58）—— 扫描、字段校验、依赖/冲突/顺序、关停、脚本入口。
- `verify_content_identity`（60）—— 内容分级、聚合哈希、读档判定（含 `content_version` 变化）。
- `verify_mod_host`（11）—— 启动入口：挂载、幂等、关停后重启不挂。
- `verify_pack_roundtrip`（14）—— 自己造源码目录、自己打包，验证「打包 → 校验 → 挂载 →
  内容可见 → 脚本实例化 → 配置落地」整条链路。
- `verify_mod_ui`（15）—— 暂停菜单「内容包」页面渲染、开关与排序落盘（写到临时设置文件）。

打包逻辑本身在 `scripts/mod/mod_packer.gd`，`tools/pack_mod.gd` 只是命令行外壳；
自检走的是同一个类，路径规则不会两处各写一遍。
