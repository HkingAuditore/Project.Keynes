# 作者地图语言（给 AI 整份贴进上下文）

受限 Python，不是新语法。权威河湖/植被/地貌在 **headless Godot 加载的同一份 `dots_ext.dll`** 里跑 `run_native_world_generate_post_base_pass`。本目录只写软目标：海拔、湿度、河谷下切、湖盆、高地 paint。

## 命令

```text
python tools/map_authoring/compile.py tools/map_authoring/examples/two_continents.py --width 60 --height 40 --seed 1 --sea-level 0.50 --out tmp/two_continents.pkmap
```

只要 PKAUTH（在 `Project.Keynes` 根目录）：

```text
python tools/map_authoring/compile.py tools/map_authoring/examples/two_continents.py --auth-only --auth tmp/map.pkauth
```

改过 C++ 后必须先 `gdext/rebuild.bat`，与玩游戏同一纪律。禁止 `ctypes` 直接 LoadLibrary `dots_ext.dll`。

环境变量 `GODOT_EXE` 指向 `Godot_v4.6.2-stable_win64_console.exe`。缺省回退 headless-perf 常用路径。

主菜单新游戏选择「作者地图」。Windows、Android 和 iOS 导出预设收录 `res://data/world/maps/*_Relief.pkmap`，内置地图直接从资源包读取。自定义文件可放进 `user://maps/`，桌面端也可浏览本地文件。同名同内容只列内置项，同名不同内容保留自定义项。存档记录选中的路径，读档需要该路径仍可访问。

## 脚本契约

```python
def generate(ctx) -> dict:
    return {
        "elevation": [...],          # 必填，长度 width*height
        "sea_level": 0.50,
        "hints": {
            "carve_rivers": [{"cells": [[c, r], ...], "depth": 0.04, "width": 1}],
            "lake_basins": [{"cells": [[c, r], ...], "depth": 0.08}],
            "moisture_paint": {"values": [...], "mix": 0.5},
            "highland_paint": {"values": [...], "mix": 0.4},
        },
    }
```

`ctx` 白名单：`width` `height` `seed` `sea_level`、`index(col,row)`、`nx(col)` `ny(row)`、`cells()`、`fbm` `ridged`、`clamp` `lerp` `smoothstep`、`cyl_dist`。

执行前按 Python 语法树逐项检查：允许普通函数、赋值、分支、循环、数值运算、
列表/字典和推导式；属性只开放上面的 `ctx` 接口及常用容器操作。
禁止导入、类、装饰器、属性赋值、动态查找属性、对象内部信息、生成器栈、
字符串 `format` 和未列入许可表的新语法。代码中的注释和普通字符串不按关键词误判。
不支持任意 Python 库。现有 5 秒执行超时保持不变。

工作进程只通过 JSON 传回数据，不使用 `pickle`，也不接受返回对象或函数。
这是一门受限的地图编写语言；子进程本身没有操作系统级隔离，也没有内存用量隔离，
不能把它当成通用的陌生 Python 程序运行服务。

## 坐标系（与 C++ `index_for_qr` 一致）

- `index = row * width + col`
- `q = col - ((row - (row & 1)) / 2)`，`r = row`
- `row=0` 北极，`row=height-1` 南极
- 东西环绕、南北硬边
- `elevation ∈ [0,1]`，`< sea_level` 为海
- 噪声必须圆柱采样：`(cos(2π·col/width), sin(2π·col/width), ny)`

## 禁止作者写

`has_river`、最终 `terrain=` 枚举、`vegetation=`、`landform=`、`bio_occupancy_bits`、资源储量。

植被/地貌/资源/生物通过湿度、海拔、陆块形状间接达到。第一期不保证格子级命中。

## 按地理资料标定河湖

需要固定主要河网时，在 hints 中提供非空的 `surveyed_rivers`。例如 `[[[4, 3], [4, 2], [4, 1]], [[3, 3], [4, 3]]]` 表示干流流向水格 [4, 1]，支流在 [4, 3] 汇入。路径使用相邻的整数坐标，从上游写到下游，可流入水格、内流终点或另一条路径。回环、跳格、分叉和悬空终点会被拒绝。

此模式适用于已标定完整主要水系的底图。将湖面画在海平面以下，四周用陆地与海洋隔开。单格湖也会保留，陆地盆底维持在海平面以上即可保持干燥。河源取自路径起点，未标定的支流不会自动生成。不要同时使用 `carve_rivers` 或 `lake_basins`。编译需要支持 PKAUTH v3 的原生库。

## 失败码

`size_mismatch` `nan_elevation` `land_ratio_out_of_range`（0.18–0.72）`wrap_seam_cliff` `river_no_outlet` `sandbox_forbidden` `sandbox_timeout`

河路径末格须邻海、入海或命中内流终点。湖盆至少 8 格，深度/体积对齐 post_base 默认 `0.018 / 8 / 0.22`。

内流盆地可在 hints 里写 `"inland_sinks": [[col, row]]`。每个终点须为非极行的陆地格，坐标为整数、在界内、互不重复且不与湖种子重叠。将终点放在盆底，沿预期河谷逐渐降低海拔。终点接受汇水，是否形成可见河流取决于汇水面积。含终点的脚本输出 PKAUTH v2，需要支持内流河的原生库编译。

## 不合格示例

- `examples/bad_europe_on_row0.py`：把陆地画在第 0 行（北极）
- `examples/bad_no_wrap.py`：东西不接缝
- `examples/bad_direct_forest.py`：直接赋 FOREST

合格示例：`examples/two_continents.py`。

Cursor skill（给写图的 AI 自动加载）：`authored-map-authoring`。
