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
- 坏包不会被挂载，错误写进日志（`[mod] E_XXX …`），不会拦住游戏启动。
- 关闭方式：删掉 `project.godot` 里 `ModHost` 那条 autoload，或清空 mods 目录。
- Web 版不支持：浏览器没有可写的用户目录。

装载器会把「是否改了模拟内容」算成 `needs_catalog_rebuild`。为真时，`ModHost` 会把
`LoadingCatalogCache.bypass_prebake` 置位，之后所有 `prepare()` 调用都早退，目录改由
源编译器现场构建——这就是下面那个坑，接线已经处理，作者不需要关心。

## 现在能做什么

| 能 | 不能 |
|---|---|
| 追加商品、建筑、科技、事件等 `.tres` 内容 | 新增原生状态（要改 C++ 与存档） |
| 与自己包的其它内容互相依赖、指定加载顺序 | 改动既有条目的定义（会改 `base_hash`，旧档拒绝） |
| 只装展示类内容（UI、本地化）而不影响存档 | 让包里的脚本跑起来（没有脚本入口） |

## 包长什么样

```
my_mod/
  manifest.json            手写
  data/goods/coffee.tres   -> res://data/goods/coffee.tres
  assets/ui/coffee.png     -> res://assets/ui/coffee.png
```

内容必须落在 `res://data/**`：游戏的目录扫描用的是写死路径，只有与基础内容同路径，
才会被现有的 Economy / Effect / Technology 编译器看到。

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

工具会把 `data/`、`assets/`、`locale/` 按原路径打进 `pack.pck`，并把 pck 的 sha256
回填到清单的 `files` 里。`entry` 字段会被移除——数据包没有可执行入口。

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
  "capabilities": ["data"],
  "requires": [],
  "optional": [],
  "load_after": [],
  "files": [{"path": "pack.pck", "sha256": "…"}]
}
```

- `api` 必须与装载器一致，不做兼容猜测。
- `game` 声明适配的游戏版本范围；装载器会拿它和游戏实际版本比对，超出范围直接拒绝
  （构建里没写 `application/config/version` 时跳过比对，不误报）。
- `save_impact`：`none` 展示类 / `additive` 只追加内容 / `state` 带原生状态。
  玩家存档记着这个值；`state` 包一旦被存档引用就不能卸载。
- `requires` 缺失会拒绝，并且**依赖链会传递**：必需依赖被拦下时，依赖它的包也不挂载——
  挂一半的内容比不挂更难查。
- `load_after` 只影响顺序，缺失不报错。

## 加载顺序与失败

排序是稳定的：每轮按「来源优先级 + id」取就绪节点，同一组包每次跑出的顺序完全一致——
确定性回放依赖这点。依赖关系永远排在来源优先级之前，`load_after` 不能用来违反依赖。

校验未通过的包**不会被挂载**，避免把错误推到更远的地方。

常见错误码：

| 码 | 含义 |
|---|---|
| `E_MANIFEST_MISSING` / `E_MANIFEST_JSON` | 清单缺失或 JSON 坏了 |
| `E_SCHEMA` / `E_API` / `E_VERSION` | 版本与装载器不匹配 |
| `E_GAME_VERSION` | 包声明适配的游戏版本与当前游戏不符 |
| `E_ID_FORMAT` / `E_DEP_FORMAT` | id 必须是 `vendor.name` 小写形式 |
| `E_HASH_MISMATCH` | pck 的 sha256 与清单不符（重新打包即可） |
| `E_DEP_MISSING` / `E_DEP_CYCLE` | 缺依赖 / 循环依赖 |
| `E_PACK_MISSING` | 缺少 `pack.pck` |
| `W_PACK_OVERRIDDEN` | 同 id 被高优先级来源覆盖（正常用法，仅提示） |
| `W_PACK_NOT_MOUNTED` | 校验或依赖没过，已跳过挂载 |

## 存档兼容：三级内容

| 级别 | 内容 | 影响 | 能否中途加 |
|---|---|---|---|
| L0 | UI、本地化、图标 | 不进哈希 | 随时 |
| L1 | 新商品 / 建筑 / 科技 / 事件 | 只改 `ext_hash` | 可以 |
| L2 | 原生状态、对既有条目的 patch | 改 `base_hash` | 不可以 |

规则很直接：**追加可以，删改不行**。删掉一个已经进过存档的条目，旧档会被拒绝——
存量数据失去定义，硬读只会更糟。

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

## 自检

```bash
godot --headless --path Project/project-keynes --script res://tools/verify_mod_loader.gd
godot --headless --path Project/project-keynes --script res://tools/verify_content_identity.gd
godot --headless --path Project/project-keynes --script res://tools/verify_mod_host.gd
godot --headless --path Project/project-keynes --script res://tools/verify_pack_roundtrip.gd
```

前三个直接在 `user://` 下造素材、跑完自动清理，不碰工程内文件。`verify_pack_roundtrip`
要先跑一次 `pack_mod.gd` 产出包（见上面"打包"一节），再跑它验证「打包 → 校验 → 挂载 →
内容可见」整条链路。
