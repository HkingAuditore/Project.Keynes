# 俯视 360° 动漫斑驳 GPU Instanced 簇状插片草渲染方案

> 状态：active
> 关联域：rendering
> 落地去向：完成后结论合入 `docs/systems/rendering/`


设计方案 · 2026-12-18

---

## 1. 目标、美术方向与既有方案诊断

### 1.1 核心视觉与工程目标
- **TA 完全可控的插片级工作流**：支持像编辑传统插片草一样，通过手绘/烘焙贴图与网格直接控制单簇草的**叶片轮廓剪影、瓣面微体积、彩色 AO、子叶片色差、野花点缀与受光过渡**，告别纯程序化噪声黑盒。
- **正俯视 360° 展开植株形态**：针对游戏近正交俯视视角，单实例采用**360° 放射展开的莲座/星芒簇（Radial Rosette Tuft）**，无风时饱满舒展，起风时随风场 **360° 任意方向流线偏摆与指向**。
- **柔和融地与零死黑动漫色彩**：
  - 草根通过项目标准 `cell_index_tex` 间接寻址采样同源 **`bounce_lut`**（按 `cell_id` 精确取值，每日随雪盖/物候同步，彻底避免低分辨率 `128×96` `ptt_albedo_tex` 线性采样在海岸/河岸产生的海洋蓝边渗色），配合草根柔边过渡实现自然融地。
  - 彻底消灭物理连乘导致的“死黑洞/黑胡椒点”；采用**多尺度世界空间卡通斑驳色块（Mottled Toon Patches）+ 冷青绿/蓝绿彩色暗部偏移（Hue-Shifted Shadows）+ 暗部亮度硬保底（Shadow Floor）**。
- **静态锚定位置 + 零 CPU 动态生态刷新**：草的世界位置由世界坐标确定性生成、整局永不漂移；而草的**显隐、高度/冠幅大小、干枯发黄、四季物候与积雪掩埋**完全由 GPU 在顶点阶段实时采样项目现有全局 LUT/贴图驱动，**每日气候演进的草层 CPU 刷新成本严格为 `0.00 ms`**（仅随 `renderer_material_publish.gd` 每日 LUT 双缓冲重绑同步指针）。

### 1.2 既有方案为什么无法满足要求（源码级复盘）

| 维度 | 现有 Compute 草 (`grass_generate.glsl` / `grass_unpack.glsl`) | 现有 Shell 壳层草 (`grass_shell_layer.gdshader`) | 本方案：视口锚定 GPU Instanced 360° 簇状插片草 |
|---|---|---|---|
| **几何形态** | 屏幕空间固定朝 `-Y` 逐像素画 `1~3px` Bresenham 竖线，本质是侧视细面条，俯视下退化为毛刺毯 | 10 层全屏半透明 Quad 切片画圆锥截面圆点，俯视下退化为胡椒麻点，风大时裂成糖葫芦断层 | 9 顶点（备选 7 顶点）中心锚定径向星芒扇网格 + 手绘 `4×2` 簇状图集，饱满圆瓣剪影 |
| **360° 风动** | 写了 55% 固定波浪轴 `wave_fwd = (0.866, 0.500)`，无法随真实风向 360° 自由指向 | 仅做层间纹理坐标偏移，无真实叶瓣舒展与迎风/顺风非对称形变 | 中心根部钉死地面，外圈顶点随 `surface_wind_tex` 360° 顺风拉长、迎风微收 + 双分叉风浪 |
| **TA 美术控制权** | 极低；`atomicMax` 每像素仅 32 bit 打包数据，无 UV、无贴图通道，只能盲调公式系数 | 低；仅能控制圆锥粗细与噪声频率，无法绘制叶片形状与点缀花草 | **100% 可控**；标准 RGBA 四通道贴图（高度/体积/子叶与花朵遮罩/剪影）+ 直观 TA 材质滑条 |
| **色彩与死黑问题** | 七重乘法连乘（斑块×明度×根AO×漫反射×全局光×`cloud_vis²`），暗部直接塌缩至 `0.01~0.03` 死黑 | 无同源地表底色继承，圆点根部压暗后形成全屏黑点噪波 | 草根精确继承同源 `bounce_lut` 地表色（零海岸渗色）；暗部/AO/云影走冷青蓝色相偏移 + 硬保底色阶 |
| **带宽与性能** | 每帧 2 个全屏 Compute Pass + 原子竞争 + 气候变化时 CPU 分帧重写数组上传贴图 | 10 层全屏 Alpha Blend = **10x 视口像素级 Overdraw**，1440p/4K 带宽压力大 | **1 次 Draw Call**、显存恒定 `~4.3 MB`、无效草顶点 early-return 坍缩 0 片元开销、平均 Overdraw 仅 `1.4x~2.2x` |

### 1.3 参考项目（`Dylearn-3D-Pixel-Art-Grass-Demo`）核心技法提炼与俯视化改造
拆解参考项目与目标参考图，真正决定“动漫清透草甸感”的五大核心支柱在本方案中的落地映射如下：
1. **MultiMesh 独立草簇实例 + 点缀株（Accent Grass）** → 采用 `4×2` 图集：6 个主草簇变体 + 2 个野花/高挑亮叶点缀变体（按确定性哈希抽取 `4%~6%` 实例）。
2. **草地与地表共享底色（Ground Color Match）** → 通过 `cell_index_tex` 精确采样 `bounce_lut` 地表代表色，草簇中心 `h=0` 处与脚下地块底色同源一致，配合柔边过渡实现根部零接缝且无岸边渗色。
3. **世界空间多尺度斑驳色块（World-Space Color Patches）** → 双尺度连续噪声配合可控卡通色阶锐度，切出“深翠阴凉区 / 标准草绿区 / 暖黄绿受光区”三大斑驳色带。
4. **混合卡通着色（Hybrid Toon Shading）** → 摒弃物理黑 AO，采用冷青绿暗部色偏与波峰暖黄绿受光面光泽（Wave Sheen）。
5. **正负偏转双滚动风噪 + 可选抽帧律动（Divergent Wind + Stepped FPS）** → 将实时风向偏转 `±12°` 双路采样消除条纹重复感，并支持可选 `12~16 FPS` 局部微颤抽帧增强手绘动画感。

---

## 2. 核心渲染架构与数据流

### 2.1 视口滑动窗口 + 2× 离散倍率 Clipmap + 世界绝对网格锚定
若要在近景铺出参考图级别的浓密草毯，单个六边形地块需要 `100 ~ 250` 簇草；按全图 `80×60` 至 `200×120` 格静态常驻计算，实例总数将达 **100 万 ~ 300 万**（占用 `50~150 MB` 显存且增加建图耗时）。

而草在 `zoom <= 1.5` 的战略远景中本就平滑淡出交由地表斑驳纹理表现。因此采用**「固定容量视口实例池 + 2× 离散倍率世界网格锚定（Camera-Windowed Clipmap MultiMesh）」**：
- **CPU 零重建、零遍历**：全场仅维护 **1 个 `MultiMeshInstance2D`**（PC 高画质默认 `200 × 136 = 27,200` 个实例）。初始化时把二维槽位坐标 `(ix, iy)` 写入 `INSTANCE_CUSTOM` **仅一次**，游戏运行全程永不修改 MultiMesh 缓冲区。
- **2× 离散倍率 Clipmap 解决「缩放覆盖范围 vs 近景密度」矛盾**：
  - 若全缩放区间共用单一常量 `grid_step`，在 1080p/1440p 下要么近景稀疏（`grid_step ≈ 6.8` 时每格仅约 `27` 簇），要么中景屏幕四周出现矩形裁切秃边。
  - 本方案采用两档严格 `2×` 整数倍的世界步长：`near_step = S`（例如 `zoom >= 3.2` 时 `S ≈ 2.8`，单格约 `160` 簇）与 `mid_step = 2S`（`zoom ∈ [1.55, 3.2)` 时 `2S ≈ 5.6`，覆盖完整 1080p/1440p 视口及 10% 裕量）。
  - 在过渡区间（如 `zoom ∈ [3.2, 3.8]`）将处于奇数行列 `(world_cell.x & 1) != 0 || (world_cell.y & 1) != 0` 的草簇平滑缩放至 `0`，偶数行列草簇保持 `2S` 网格坐标完全不动，切档瞬间**零位置跳变、零闪烁**。
- **Godot 2D 视锥剔除保护（`position` + `custom_aabb`）**：
  - 由于 MultiMesh 实例初始 Transform 均在局部原点，若不更新节点位置与包围盒，相机离开原点后 Godot 2D 裁剪会直接整批剔除草地。
  - 每帧同步 `_mmi.position = cam_rect.get_center()`，并在初始化时将 `_mm.custom_aabb` 设为覆盖最大可见视口世界尺寸的局部 AABB；Shader 内部以 `world_pos - node_origin_world` 写回 `VERTEX`，彻底杜绝视锥误剔除。
- **世界位置永久钉死 & 东西环绕接缝哈希连续性**：
  - 建图时按 `wrap_period_x` 将基准步长微调为精确约数：`S = wrap_period_x / max(round(wrap_period_x / target_S), 1.0)`（保证 `2S` 也整除周期，即 `period_cells` 取偶数）。
  - 每帧 CPU 将视口左下角对齐到当前档位 `grid_step`，算出整数起点 `snapped_cell_origin` 传给 Shader。`vertex()` 计算 `world_cell = snapped_cell_origin + ivec2(ix, iy)`，并对 `world_cell.x` 按 `period_cells` 取正整数模 `wrapped_cell_x = ((world_cell.x % period_cells) + period_cells) % period_cells` 后再输入 `pcg2d(ivec2(wrapped_cell_x, world_cell.y))`——不仅贴图 UV 无缝跨经线，草簇随机抖动、旋转与图集帧在东西接缝两侧也 **100% 连续无突变**。
- **天然硬件级俯视前后遮挡（免排序 Y-Sort）**：实例池初始化时严格按 `iy` 从北向南（`-Y → +Y`）外层递增、`ix` 内层递增写入。GPU 顺序绘制 `0 .. N-1` 号实例时，**南侧（下方）草簇天然覆盖在北侧（上方）草簇之上**，无需深度缓冲或每帧排序。

### 2.2 渲染管线数据流图

```mermaid
flowchart TD
    subgraph StaticBake["建图一次性烘焙 (configure_world)"]
        M1["MapData 生物群系 + 水陆数组\n+ forest_canopy_city_mask 城镇避让"] --> SB["烘焙 grass_static_mask_tex (RGBA8)\nR: 海岸/河道/城镇安全掩码\nG: 群系基准草高权重\nBA: 静态地形坡度法线 XY"]
        M2["WorldData 连续高度场 height_buffer\n+ 河道流场 flow_buffer"] --> SB
        M3["静态 9 顶点（备选 7 顶点）径向扇面网格\n+ 27,200 槽位 MultiMesh + custom_aabb"] --> POOL["MultiMeshInstance2D 常驻实例池\n(整局零 CPU Buffer 写入)"]
    end

    subgraph SharedRuntime["HexRenderer 已有全局实时贴图 (零额外 CPU 刷新)"]
        T0["cell_index_tex + lut_dims\n(visual_tile_sampling 间接寻址)"]
        T1["dyn_lut (每日双缓冲重绑同步)\n(R:温度 G:湿度 B:积雪 A:生态活力)"]
        T2["bounce_lut (每日随雪盖/物候更新)\n(RGB: 按 cell_id 精确地表代表色)"]
        T3["enum_lut.A (战争迷雾探索知识度 k)"]
        T4["surface_wind_tex (实时 360° 表面风场)"]
        T5["world_lighting_tex + cloud_shadow_tex\n(线性昼夜辐照度 + 飘动云影)"]
    end

    subgraph FrameDraw["每帧单次 Draw Call (grass_tuft_instanced.gdshader)"]
        CAM["当前帧相机视口 Rect + 2× Clipmap 档位\n同步 _mmi.position & snapped_cell_origin"] --> VS["Vertex Stage (按顶点执行，前置 Early-Return)\n1. world_cell + wrap 整数取模 → PCG2D 哈希\n2. 优先采样 static_mask + cell_index → enum_lut\n3. 水体/城镇/黑雾/雪埋/枯死 → VERTEX=vec2(0) 提前退出\n4. 存活顶点再采 dyn_lut/bounce_lut/surface_wind_tex\n5. 计算动态冠幅 + 360° 非对称形变 + 三层斑驳色 → flat varying"]
        SB --> VS
        POOL --> VS
        T0 --> VS
        T1 --> VS
        T2 --> VS
        T3 --> VS
        T4 --> VS
        VS --> FS["Fragment Stage (仅存活草簇像素执行)\n1. 采样 4×2 簇状图集 RGBA (高度/瓣体积/子叶花朵/剪影)\n2. 草根 bounce_lut 地表色 → 叶尖斑驳色柔和过渡\n3. 瓣间冷青绿彩色 AO + 360° 风浪波峰暖黄光泽\n4. sRGB→Linear 接入全局光 + 云影青蓝色偏 → sRGB 保底 Floor + 迷雾压暗"]
        T5 --> FS
    end
```

### 2.3 场景树挂载、平台解耦与 Z 层级遮挡契约
- **独立挂载与平台解耦**：本层作为纯 2D `MultiMeshInstance2D` 节点**独立挂载于 `HexRenderer`**，不归属 `GrassComputeLayer._is_platform_supported()` 的渲染器门禁（旧 Compute 层因依赖 `RenderingDevice` Compute 会屏蔽 Mobile / Web / Compatibility）；仅在 `F9` 实时调试面板保留模式切换与参数对比入口。同时接入 `set_mobile_quality_tier()`（遵循项目植被规范，避免移动端 `visual_quality = 0` 时误判画质档位）。
- **每日 LUT 重绑契约**：在 `renderer_material_publish.gd` 的 `_apply_cell_lut_rebind()` 与 `_push_cell_lut_dims()` 中同步推送草层材质的 `dyn_lut` / `enum_lut` / `bounce_lut` 与 `lut_dims`（与 `forest_canopy_layer` 保持一致），确保跨游戏日气候与迷雾不冻结在旧快照上。
- **严格遵循项目绝对 Z 口径（`z_as_relative = false`）**：
  - 主地形 `_world_quad`：`z_index = 0`
  - **本方案草地层 `GrassTuftInstancedLayer`：`z_index = 0`（挂在主地形与 `ResourceGroundCover` 之后）**
  - 道路网 `RoadNetworkLayer` / 树冠投影 / 建筑投影 / 芦苇贴花：`z_index = 1`（自动压在草地上方）
  - 建筑主体 `BuildingVisualLayer`：`z_index = 2`
  - 灌木与森林树冠 `VegetationFamilyLayer (CANOPY)`：`z_index = 3`
  - 战争迷雾 `FogOfWarLayer`：`z_index = 12`

---

## 3. TA 美术资产与网格规范

### 3.1 9 顶点中心锚定径向扇面网格（Radial Fan Mesh）
为解决俯视平板插片在风吹时整块贴图“在地面滑步”的缺陷，PC 高画质（Q2）使用程序生成的 **9 顶点、8 三角形径向八角扇网格**：

```text
          v3 (0, -1)
       v4     |     v2
         \    |    /
   v5 ---- v0(0,0) ---- v1 (1, 0)
         /    |    \
       v6     |     v8
          v7 (0, +1)
```

- **中心锚点 `v0`**：局部坐标 `(0, 0)`，`UV = (0.5, 0.5)`，顶点颜色 `COLOR.r = 0.0`（风动变形权重为 `0`，永远锁死在草根世界坐标）。
- **外圈顶点 `v1 .. v8`**：位于单位圆周 $\theta_k = k \cdot \frac{\pi}{4}$，`UV = (0.5 + 0.5\cos\theta_k, 0.5 + 0.5\sin\theta_k)`，顶点颜色 `COLOR.r = 1.0`（完整承受 360° 风向拉伸与偏摆）。
- **7 顶点六角扇备选优化**：`vertex()` 按顶点数执行，外圈改为 6 个顶点（共 7 顶点、6 三角形）可直接削减约 **22%** 的顶点计算与 VTF 纹理采样量，阶段 2 将与 9 顶点版本做画质/帧耗 A/B 实测。
- **中画质（Q1）降级网格**：自动退化为标准 4 顶点、2 三角形 `QuadMesh`，在片元阶段通过 UV 径向偏移模拟风动弯曲。

### 3.2 `4×2` 草簇变体图集（`grass_tuft_atlas.png`）
- **推荐分辨率**：手绘柔和风 `512 × 256`（单格 `128 × 128`）；像素动漫风 `256 × 128`（单格 `64 × 64`）。
- **8 槽位分配**：
  - **槽位 `0 ~ 5`（主草簇，权重 94%）**：6 种 360° 放射展开的莲座状草丛，每簇由 5~8 片圆润宽厚的叶瓣组成（参考手绘星芒剪影，避免细碎尖针），涵盖丰满大簇、中等疏朗簇、偏侧簇等自然差异。
  - **槽位 `6 ~ 7`（点缀株 Accent Grass，权重 6%）**：三叶草宽叶簇或带 2~3 朵小野花/亮色草穗的点缀簇，用于打破大面积草毯的单调感。

### 3.3 贴图 RGBA 四通道规范（TA 制作契约）

| 通道 | 名称 | 取值范围与含义 | Shader 用途与 TA 调整手感 |
|---|---|---|---|
| **`R`** | 径向生长高度 `h` | `0.0`（株心草根）→ `1.0`（叶瓣尖端） | 控制**草根融地过渡曲线**、根尖明度/色相渐变、风浪高光权重；把 `R` 中心画软一点，草就能更深地融进地表 |
| **`G`** | 瓣面微体积 `dome` | `0.5` 中性；叶脊隆起 `0.65~1.0`，叶缝凹陷 `0.0~0.35` | 控制单簇草的**球面饱满感与叶缝彩色软 AO**；无需法线贴图开销即可赋予俯视叶片厚实的动漫肉感 |
| **`B`** | 子叶色差与花朵遮罩 `sub_id` | `0.0~0.80`：同簇不同叶瓣的分片灰度 ID<br>`0.85~1.0`：**野花像素专属标记** | `<=0.80` 时让同一簇内的几片叶子产生微妙冷暖错落；`>0.85` 时跳过草叶绿黄渐变，直接套用群系野花调色板（奶白/鹅黄/淡粉紫） |
| **`A`** | 轮廓剪影遮罩 `mask` | `0.0` 透明背景，`1.0` 叶片实心（支持 1~2px 柔和边缘或 SDF） | 支持切换两种风格：**卡通硬切模式（`Alpha Scissor`）**零半透明混合成本、像素感极强；**柔边手绘模式**用 `fwidth` 自适应抗锯齿平滑融合 |

> **开箱即用保障**：实现时附带离线/初始化程序化图集生成器，按上述四通道契约自动生成一套高质量默认 `4×2` 圆瓣星芒草 + 野花图集；同时在节点 Inspector 暴露 `@export var custom_tuft_atlas: Texture2D`，TA 在 PS / Substance Designer / Blender 中导出的自定义贴图拖入即可实时替换。

---

## 4. GPU 实时环境响应契约（气候 / 水文 / 生态 / 积雪 / 迷雾）

### 4.1 绑定的全局权威数据源

| Uniform 贴图 | 项目现有来源 | 通道语义与采样契约 | 更新频率与草层 CPU 成本 |
|---|---|---|---|
| `grass_static_mask_tex` | `configure_world` 基于 `WorldData.height_buffer` / `flow_buffer` / `MapData.terrain_arr` + `forest_canopy_city_mask` 烘焙一次 | `R`: 海岸线 4 邻域退避 × 河道流场退避 × 城镇基底避让 × 适宜度<br>`G`: 群系基准高度系数<br>`BA`: 静态地形坡度法线 `N.xy` | 仅建图/读档/城镇格局变化时更新；常规帧 **0 开销** |
| `cell_index_tex` + `lut_dims` | `visual_tile_sampling.gdshaderinc` (`#define VT_USE_MAP_INDEX`) | 由世界坐标解码当前地块的整数 `cell_id`，作为 `dyn_lut` / `enum_lut` / `bounce_lut` 的唯一间接寻址键 | 随 `HexRenderer` 统一绑定，`_push_cell_lut_dims` 同步校验 |
| `dyn_lut` | `HexRenderer` 已有动态气候表（经 `cell_index_tex` 间接寻址） | `R`: 温度 `temp`<br>`G`: 湿度 `moisture`<br>`B`: 积雪覆盖 `snow`<br>`A`: 植被生态活力 `vegetation_vitality` | 引擎每日自动更新；草层 **0.00 ms 额外计算**，由 `_apply_cell_lut_rebind()` 同步双缓冲纹理指针 |
| `bounce_lut` | `WorldData.bounce_lut_tex`（经 `cell_index_tex` 间接寻址） | `RGB`: 当前地块精确地表代表色（含每日雪盖与物候枯荣）<br>*注：不直接采样 `128×96` 的 `ptt_albedo_tex`，避免低分线性插值导致海岸/河岸草根发蓝渗色* | 引擎每日自动维护；随 `_apply_cell_lut_rebind()` 同步 |
| `enum_lut` | `HexRenderer` 枚举与迷雾状态表（经 `cell_index_tex` 间接寻址） | `A`: 玩家探索知识度 `k`（`0` 未探索 / `0.5` 迷雾记忆 / `1.0` 可见） | 随视野变化自动同步 |
| `road_mask`（阶段 2 可选增强） | `RoadNetworkLayer.geometry_changed` | 注：`RoadNetworkLayer` 当前仅输出几何网格，尚无现成栅格掩码纹理；阶段 1 依赖 `z_index = 1` 道路压草，阶段 2 再评估将道路线段 SDF 局部光栅化扣入 `grass_static_mask_tex.R` | 仅道路新建/升级时局部更新 |

### 4.2 顶点阶段（`vertex()`）前置剔除（Early-Return）、Clipmap 过渡与尺寸公式

注意 `vertex()` 是按顶点数（每簇 9 或 7 个顶点）执行的，因此必须把**最轻量的剔除判断放在最前面**，避免退化草簇白白消耗风场与色板纹理采样（VTF）：

1. **硬件零成本前置剔除（Early-Return Degenerate Triangle Culling）**：
   ```glsl
   // 0. 东西环绕整数取模，保证跨经线接缝哈希 100% 连续
   ivec2 world_cell = snapped_cell_origin + ivec2(slot_ix, slot_iy);
   int wrapped_x = wrap_period_cells > 0
       ? ((world_cell.x % wrap_period_cells) + wrap_period_cells) % wrap_period_cells
       : world_cell.x;
   uint h = pcg2d(uvec2(uint(wrapped_x), uint(world_cell.y)));

   // 1. 优先查静态地理/城镇掩码与战争迷雾：水体、河道中心、城镇底座、未探索黑雾直接坍缩并提前返回
   vec4 static_mask = textureLod(grass_static_mask_tex, map_uv, 0.0);
   if (static_mask.r <= 0.01) {
       VERTEX = vec2(0.0);
       return;
   }
   int cid = decode_cell_index(map_uv);
   float fog_k = (cid >= 0) ? textureLod(enum_lut, cell_lut_uv(cid), 0.0).a : 0.0;
   if (fog_k <= 0.02) {
       VERTEX = vec2(0.0);
       return;
   }

   // 2. 2× Clipmap 档位平滑过渡：奇数行列在缩远过渡带平滑淡出为 0，偶数行列位置不动
   bool is_odd_slot = ((world_cell.x & 1) != 0) || ((world_cell.y & 1) != 0);
   float clipmap_scale = is_odd_slot ? clipmap_odd_fade : 1.0;
   if (clipmap_scale <= 0.01) {
       VERTEX = vec2(0.0);
       return;
   }

   // 3. 采样动态气候 LUT，计算存活率并执行确定性哈希剔除（未存活草簇不执行后续风场与色板采样）
   vec4 dyn = textureLod(dyn_lut, cell_lut_uv(cid), 0.0);
   float vit_norm = clamp((dyn.a - vitality_dead_threshold) /
                          max(vitality_healthy_threshold - vitality_dead_threshold, 0.001), 0.0, 1.0);
   float vit_presence = pow(vit_norm, vitality_density_power);
   float snow_free = 1.0 - smoothstep(snow_hide_start, snow_hide_full, dyn.b);
   float cold_stress = 1.0 - smoothstep(0.06, 0.20, dyn.r) * 0.35;

   float live_density = static_mask.r * vit_presence * snow_free * cold_stress * density_scale * zoom_fade;
   if (survive_rnd > live_density) {
       VERTEX = vec2(0.0);
       return;
   }
   ```

2. **气候与水文驱动的动态冠幅缩放**：
   ```glsl
   // 丰水湿润区（河漫滩/雨季）草簇肥厚高大；干旱/严寒/薄雪区草簇矮缩稀疏
   float moist_scale = mix(0.64, 1.26, smoothstep(0.14, 0.72, dyn.g));
   float vit_scale   = mix(0.52, 1.12, vit_norm);
   float snow_scale  = mix(0.42, 1.00, snow_free);

   // 叠加两层连续世界噪声，形成自然界的“高草团簇 + 矮草草坪”生态群落起伏
   float cluster_n   = smoothstep(0.18, 0.84, fbm2_world(wrapped_root * 0.045));
   float accent_boost = is_accent_tuft ? 1.24 : 1.0;

   float tuft_radius = base_tuft_radius_world * static_mask.g
                     * moist_scale * vit_scale * snow_scale * clipmap_scale
                     * mix(0.72, 1.32, cluster_n) * mix(0.85, 1.15, size_rnd) * accent_boost
                     * smoothstep(0.0, 0.35, zoom_fade);
   ```

---

## 5. 俯视 360° 全向风场与非对称形变数学

### 5.1 真实 360° 风向提取与 Dylearn 双分叉风浪（Dual-Divergent Wind Waves）
1. 从项目统一的 `surface_wind_tex` 三带纹理插值采样当前世界坐标的 2D 风速矢量 `wind_vec`：
   - 归一化得到 **360° 实时风向单位向量 `W_dir`** 与风力模长 `W_speed`。
2. 为避免单一噪声滚动产生死板的机械平行条纹，采用正负偏转角（`±12°`）双路滚动采样：
   ```glsl
   const float DIVERGE_RAD = 0.2094; // 12 degrees
   vec2 dir_a = rotate2d(W_dir,  DIVERGE_RAD);
   vec2 dir_b = rotate2d(W_dir, -DIVERGE_RAD);

   vec2 wuv_a = wrapped_root * wind_wave_freq - dir_a * (wind_time * wind_wave_speed);
   vec2 wuv_b = wrapped_root * (wind_wave_freq * 0.71) - dir_b * (wind_time * wind_wave_speed * 0.83);

   float n_a = value_noise(wuv_a);
   float n_b = value_noise(wuv_b);
   float gust_wave = pow(clamp(n_a * 0.58 + n_b * 0.42, 0.0, 1.0), 1.65);
   float wind_power = mix(0.25, 1.0, clamp(W_speed * 1.6, 0.0, 1.0)) * gust_wave;
   ```

### 5.2 中心锚定 9 顶点 360° 非对称展开公式
对于 9 顶点径向扇面网格，`vertex_ring = COLOR.r`（中心 `v0` 为 `0`，外圈 `v1..v8` 为 `1`）：
```glsl
// 1. 先给每簇草施加永久随机旋转角，打散全图草簇朝向
vec2 local_dir = rotate2d(VERTEX.xy, instance_rot_rad);

if (vertex_ring < 0.5) {
    // 中心顶点 v0 死死钉在地面根部，绝不滑步
    world_pos = root_world;
} else {
    vec2 radial_unit = normalize(local_dir);
    // 计算当前外圈叶瓣与 360° 风向的顺逆对齐度 [-1, +1]
    float align = dot(radial_unit, W_dir);

    // 顺风叶瓣 (align > 0) 显著拉长舒展；迎风叶瓣 (align < 0) 适度内收倒伏
    float stretch = 1.0
                  + max(align, 0.0) * (wind_stretch_gain * wind_power)
                  + min(align, 0.0) * (wind_compress_gain * wind_power);

    // 可选手绘动漫抽帧微颤（Stepped Framerate Flutter，设为 0 则为丝滑连续帧率）
    float anim_t = wind_stepped_fps > 0.5
                 ? floor(wind_time * wind_stepped_fps) / wind_stepped_fps
                 : wind_time;
    vec2 W_perp = vec2(-W_dir.y, W_dir.x);
    float flutter = sin(anim_t * 5.8 + instance_phase + dot(radial_unit, W_perp) * 2.6)
                  * sway_amp_world * (0.25 + 0.75 * gust_wave);

    vec2 offset = radial_unit * (tuft_radius * stretch)
                + W_dir * (wind_bend_world * wind_power * tuft_height_factor)
                + W_perp * flutter;
    world_pos = root_world + offset;
}
// 转换回 MultiMeshInstance2D 局部坐标（node_origin_world = cam_rect.get_center()）
VERTEX = world_pos - node_origin_world;
```
- **动态视觉效果**：无风或微风时，草簇呈饱满 360° 星芒状；大风吹过时，草簇外圈顺着任意风向流线拉伸指向下风口，形成极具方向感与呼吸感的草浪。

---

## 6. 无死黑动漫斑驳着色与柔和融地管线

### 6.1 五步着色架构（彻底根除乘法塌缩死黑）

#### 第一步：脚下同源地表底色提取（Seamless Ground Inheritance）
在 `vertex()` 通过已解码的 `cid` 直接采样 `textureLod(bounce_lut, cell_lut_uv(cid), 0.0).rgb` 作为 `v_ground_srgb`。
- 无论是湿润绿草皮、半干旱黄土过渡带还是海岸/河滩岸边，草根起始色均按 `cell_id` 精确取值，**零跨海蓝边渗色**且随每日雪盖/物候同步变化。

#### 第二步：物候调色板 + 三层世界空间卡通斑驳（Mottled Toon Patches）
在 `vertex()` 根据温度 `dyn.r`、湿度 `dyn.g`、活力 `dyn.a` 与积雪 `dyn.b` 计算当前位置的洁净动漫三色锚点：
- **冷调深翠锚点 `C_cool`**：高饱和偏青蓝深绿（如 `sRGB(0.16, 0.46, 0.34)`），严禁使用发黑脏棕绿。
- **主调草绿锚点 `C_mid`**：清亮翡翠草绿（如 `sRGB(0.32, 0.63, 0.25)`）。
- **暖调受光锚点 `C_warm`**：明快柠檬黄绿（如 `sRGB(0.56, 0.77, 0.23)`）。
- **干旱/秋冬季物候平滑迁移**：随干燥度与低温向金麦色 `sRGB(0.78, 0.66, 0.28)` 与枯草暖褐偏移；随薄雪 `dyn.b` 向霜青白 `sRGB(0.76, 0.82, 0.80)` 覆霜过渡。
- **多尺度卡通色带切分**：
  ```glsl
  float p_macro = value_noise(wrapped_root * patch_macro_freq);
  float p_mid   = value_noise(wrapped_root * (patch_macro_freq * 3.1) + vec2(19.3, 41.7));
  float p_val   = p_macro * 0.65 + p_mid * 0.35 + (instance_hue_rnd - 0.5) * 0.14;

  // patch_toon_sharpness 控制色块边界是水彩柔焦过渡 (0.0) 还是参考图 2 式的清晰动漫色阶 (1.0)
  float w1 = smoothstep(0.38 - 0.22 * (1.0 - patch_toon_sharpness),
                        0.38 + 0.22 * (1.0 - patch_toon_sharpness), p_val);
  float w2 = smoothstep(0.68 - 0.20 * (1.0 - patch_toon_sharpness),
                        0.68 + 0.20 * (1.0 - patch_toon_sharpness), p_val);

  vec3 tip_srgb = mix(mix(C_cool, C_mid, w1), C_warm, w2);
  ```

#### 第三步：片元级草根融地 + 子叶微差 + 野花点缀着色
在 `fragment()` 采样图集 `tex = texture(grass_tuft_atlas, v_atlas_uv)`：
```glsl
float h    = tex.r; // 0=根, 1=尖
float dome = tex.g; // 瓣面隆起与叶缝凹陷
float sub  = tex.b; // 子叶片 ID / 野花标记

// 草根 → 叶尖柔和生长融合（root_blend_curve 越小融地越深柔和）
float growth_t = smoothstep(root_blend_start, root_blend_end, h);
vec3 albedo = mix(v_ground_srgb, v_tip_srgb, growth_t);

// 野花像素独立上色 vs 普通子叶片微色差
if (sub > 0.85) {
    albedo = v_accent_flower_srgb;
} else {
    float leaf_shift = (sub - 0.40) * sub_leaf_variation;
    albedo += vec3(leaf_shift * 0.45, leaf_shift * 0.20, -leaf_shift * 0.35);
}
```

#### 第四步：冷青绿彩色 AO + 360° 风浪波峰暖光泽（Wave Sheen）
- **彩色 AO（绝不乘黑）**：当 `dome` 处于叶缝凹陷或 `h` 靠近簇心内侧时，不向 `(0,0,0)` 压暗，而是向**高饱和冷青绿暗部色 `shadow_tint`** 插值：
  ```glsl
  vec3 cool_ao_color = max(albedo * vec3(0.56, 0.80, 0.92) + vec3(0.0, 0.03, 0.05), vec3(shadow_color_floor));
  float cavity = clamp(mix(0.40, 1.0, dome) * mix(0.65, 1.0, h), 0.0, 1.0);
  albedo = mix(cool_ao_color, albedo * mix(0.96, 1.12, dome), mix(1.0, cavity, ao_strength));
  ```
- **顺风波峰受光光泽**：阵风压倒草叶时，叶面展平反射天光与日光，叠加清透暖黄高光：
  ```glsl
  vec3 sheen_color = albedo * vec3(1.24, 1.18, 0.80) + vec3(0.05, 0.06, 0.0);
  albedo = mix(albedo, sheen_color, v_wind_gust * smoothstep(0.25, 0.95, h) * wind_sheen_strength);
  ```

#### 第五步：线性/sRGB 空间转换、地形坡向卡通光照、云影色偏与战争迷雾
- **严格色彩空间边界**：前四步的反照率调色、彩色 AO 与风浪光泽均在 **sRGB 空间**完成以保持直觉与色准；进入光照阶段前执行 `srgb_to_linear(albedo)`，再与线性空间的 `world_lighting_tex` 辐照度、`tod_exposure` 及地形坡向 Wrap Lighting（来自 `static_mask.ba` 与 `tod_sun_dir`）相乘，最后执行 `linear_to_srgb()` 转回显示空间并施加 `anime_min_luma_floor` 托底保护。
- **云影清透化处理**：采样 `cloud_shadow_tex` 时，云影内除了适度降低线性辐照度外，额外向青蓝色微偏（消除脏灰云影），避免云影叠在背阴坡上发黑发闷。
- **战争迷雾收口**：按 `v_fog_k`（未探索 `0` / 已探索迷雾记忆 `0.5` / 可见 `1`）执行与 `vegetation_impostor.gdshaderinc` 完全同口径的去饱和与压暗，杜绝迷雾云层下草地突兀发亮。

---

## 7. 性能预算定量评估与多档分级

### 7.1 PC 主流分辨率（1080p / 1440p）高画质（Q2）硬指标测算
- **视口实例池规模**：`200 × 136 = 27,200` 簇草（配合 2× 离散倍率 Clipmap，近景高密约 `100~200` 簇/格，中景自动切 `2S` 覆盖完整视口及 `10%` 边缘裕量；每簇含 5~8 片手绘叶瓣，**视觉等效同屏 15 万 ~ 20 万片草叶**）。
- **显存（VRAM）总占用**：
  - `MultiMesh` 缓冲区：`27,200 × 12 floats (48 Bytes) ≈ 1.30 MB`（无论地图是 `80×60` 还是 `500×400`，显存恒定 `1.30 MB`）。
  - `grass_tuft_atlas`（`512×256 RGBA8`）：`0.50 MB`。
  - `grass_static_mask_tex`（`1024×640 RGBA8`）：`2.50 MB`。
  - **合计显存开销：`~4.30 MB`**。
- **CPU 开销**：
  - **常规渲染帧**：同步 `_mmi.position`、计算对齐整数起点与 Clipmap 过渡系数、更新约 10 个动态 Uniform、提交 **1 次 Draw Call**，耗时 **`< 0.03 ms`**。
  - **气候/季节/积雪变化日**：完全复用 `HexRenderer` 既有 `dyn_lut` / `bounce_lut` 更新，仅由 `_apply_cell_lut_rebind()` 同步纹理引用，**草层附加 CPU 计算开销 = `0.00 ms`**。
- **GPU 开销（含顶点纹理采样 VTF 务实评估）**：
  - **Vertex 阶段**：`27,200 × 9 = 244,800` 个 2D 顶点（7 顶点六角扇备选为 `190,400` 个顶点）。由于 `vertex()` 按顶点数执行，存活顶点需采样静态掩码、`cell_index`、`dyn_lut`、`enum_lut`、`bounce_lut` 及双带 `surface_wind_tex`，因此**前置 Early-Return 至关重要**（水域/城镇/黑雾/雪埋区平均剔除 `35%~60%`，跳过后续 VTF 采样）。
  - **Fragment 与带宽阶段**：告别旧 Shell 草 `10x` 全屏混合带宽，存活草簇局部覆盖平均 Overdraw 仅 **`1.4x ~ 2.2x`**（开启 `Alpha Scissor` 卡通硬切时为 `0` 混合开销）。
  - **总 GPU 帧耗时预估**：
    - 桌面独显（RTX 3060 / 4060 级，Q2 档）：**`0.30 ~ 0.65 ms`**（其中 Vertex VTF 约 `0.15 ~ 0.35 ms`，Fragment 约 `0.15 ~ 0.30 ms`）。
    - 核显 / 轻薄本（Iris Xe / Radeon 780M 级，Q1 档 4 顶点 QuadMesh）：**`0.65 ~ 1.10 ms`**。

### 7.2 多画质档位、移动端分级与镜头缩放预算表

| 画质 / 视距状态 | 网格池规模 | 单簇网格拓扑 | 边缘裁剪模式 | 风噪与特效裁剪 | 预期 GPU 耗时 |
|---|---|---|---|---|---|
| **PC 高画质 (`visual_quality = 2`)** | `200 × 136` (`27,200` 簇) | 9 顶点（备选 7 顶点）中心锚定径向扇 | 可选柔边 AA 或像素硬切 | 双分叉风噪 + 抽帧微颤 + 波峰光泽 + 云影色偏 | `0.30 ~ 0.65 ms` |
| **PC 中画质 (`visual_quality = 1`)** | `144 × 96` (`13,824` 簇) | 4 顶点 `QuadMesh` | `Alpha Scissor` 优先 | 单路滚动风噪 + 简化坡向光 | `0.18 ~ 0.35 ms` |
| **移动高档 (`mobile_quality_tier >= 2`)** | `112 × 72` (`8,064` 簇) | 4 顶点 `QuadMesh` | `Alpha Scissor` | 独立由 `set_mobile_quality_tier()` 驱动（不依赖 `visual_quality`） | 视移动 GPU 实测 |
| **低画质 / 移动低中档 / Web 低档** | 关闭 (`0`) | — | — | 完全交由主地形斑驳着色表现 | `0.00 ms` |
| **战略远景 (`camera_zoom <= zoom_fade_start`)** | 节点 `visible = false` | — | — | `zoom` 在 `[1.55, 2.50]` 区间平滑缩小并融回地表，随后零开销休眠 | `0.00 ms` |

---

## 8. 暴露给 TA 的实时可调参数契约（Inspector & `F9` 面板）

所有关键视觉旋钮均同时暴露为 `@export` 属性（支持沉淀为 `GrassVisualProfile` `.tres` 资源）及游戏内 `F9` 实时调试滑条：

1. **资产与剪影组（Shape & Asset）**
   - `custom_tuft_atlas: Texture2D`：自定义 `4×2` RGBA 四通道草簇图集槽位（留空则使用内置程序化高清圆瓣星芒图集）。
   - `base_tuft_radius_world`（`0.6 ~ 4.5`）：单簇草基准世界半径。
   - `density_scale`（`0.2 ~ 2.0`）：全局生态存活密度倍率。
   - `accent_tuft_chance`（`0.0 ~ 0.20`）：野花/高挑亮叶点缀簇出现概率。
   - `alpha_scissor_mode`（`bool`）与 `edge_softness`（`0.01 ~ 0.35`）：一键切换“像素动漫硬边”与“手绘柔焦抗锯齿边缘”。
2. **柔和融地与斑驳色阶组（Ground Blend & Anime Palette）**
   - `root_blend_start` / `root_blend_end`（`0.0 ~ 0.8`）：草根继承脚下 `bounce_lut` 同源地表色的过渡区间。
   - `cool_meadow_tint` / `mid_meadow_tint` / `warm_meadow_tint`：三大草甸色带基准色拾色器。
   - `patch_macro_freq`（`0.01 ~ 0.12`）：世界空间斑驳色块尺度。
   - `patch_toon_sharpness`（`0.0 ~ 1.0`）：斑驳色块边缘的卡通色阶锐度（`0` 水彩渐变，`1` 动漫分明色块）。
   - `sub_leaf_variation`（`0.0 ~ 0.35`）：同簇内部不同叶瓣的个体色差强度。
3. **彩色 AO、光照与防死黑组（Lighting & Anti-Black）**
   - `ao_strength`（`0.0 ~ 1.0`）：瓣间与簇心立体感强度。
   - `ao_cool_hue_shift`（`Color`）：暗部与凹陷的目标冷青绿色偏（替代黑色）。
   - `shadow_color_floor`（`0.08 ~ 0.45`）：**绝对暗部亮度保底锁**，彻底杜绝死黑。
   - `wind_sheen_strength`（`0.0 ~ 1.0`）：顺风波峰叶面暖黄受光光泽强度。
   - `terrain_slope_shade_strength`（`0.0 ~ 1.2`）：跟随山体阴阳坡面受光的耦合度。
4. **360° 风场组（360° Wind Motion）**
   - `wind_bend_world`（`0.0 ~ 6.0`）：顺风整体偏摆幅度。
   - `wind_stretch_gain`（`0.0 ~ 0.85`）：顺风侧叶瓣拉长舒展比例。
   - `wind_wave_freq` / `wind_wave_speed`：双分叉风浪的空间尺度与推进速度。
   - `sway_amp_world`（`0.0 ~ 1.5`）与 `wind_stepped_fps`（`0 / 8 ~ 24`）：叶片微颤幅度与动漫抽帧帧率（`0` 为全帧率丝滑模式）。
5. **气候与积雪响应组（Climate & Snow）**
   - `snow_hide_start` / `snow_hide_full`：积雪开始压低草丛与完全掩埋草丛的雪量阈值。
   - `dry_golden_strength`：干旱与秋冬枯黄响应强度。
   - `vitality_dead_threshold` / `vitality_healthy_threshold`：生态活力驱动草丛稀疏与繁茂的响应区间。

---

## 9. 分阶段实施步骤与验收标准

### 阶段 1：核心渲染器、间接寻址契约、默认四通道图集与 `F9` 面板接入
1. 新增 `Project/project-keynes/scripts/rendering/grass_tuft_instanced_layer.gd`：
   - 实现 9 顶点（及 7 顶点备选）径向扇面网格与 4 顶点 `QuadMesh` 生成、`MultiMeshInstance2D` 初始化与 `custom_aabb` + 相机中心位置同步、2× 离散倍率 Clipmap 步长与 `wrap_period_x` 精确整除对齐、内置 `4×2` RGBA 四通道星芒草簇+野花图集生成器，以及外部自定义贴图热替换入口。
   - `configure_world` 烘焙 `grass_static_mask_tex` 时同步纳入海岸线、河道流场（`flow_buffer`）与城镇避让（`forest_canopy_city_mask`）。
2. 新增 `Project/project-keynes/shaders/grass_tuft_instanced.gdshader`：
   - 接入 `visual_tile_sampling.gdshaderinc`（`#define VT_USE_MAP_INDEX`）通过 `cell_index_tex + lut_dims` 间接寻址采样 `dyn_lut` / `enum_lut` / `bounce_lut`。
   - 完整实现东西环绕整数取模 PCG2D 哈希、`vertex()` 前置 Early-Return 坍缩剔除、2× Clipmap 奇数槽位淡出、360° 双风噪径向形变、`bounce_lut` 草根柔和融地、三层世界卡通斑驳色块、冷青绿彩色 AO、波峰光泽以及 sRGB/线性光照转换边界。
3. 独立挂载于 `HexRenderer`（`renderer_scene_services.gd` / `renderer_material_publish.gd`）：
   - 独立于旧 `GrassComputeLayer` 平台门禁挂载，接入 `set_visual_quality()` 与 `set_mobile_quality_tier()`；
   - 在 `renderer_material_publish.gd` 的 `_apply_cell_lut_rebind()` 与 `_push_cell_lut_dims()` 中同步推送草层材质的 `dyn_lut` / `enum_lut` / `bounce_lut` 与 `lut_dims`；
   - 在 `F9` 实时调试面板接入参数滑条与模式切换入口，支持一键导出调好的参数到剪贴板。

### 阶段 2：生态、水文、跨日重绑、道路可选增强与性能验收
1. **地理边界与环绕验收**：检查海岸线、弯曲河道（`flow_buffer`）与城镇底座草簇自然退避、无水中/屋缝漂浮草；海岸边确认无蓝边渗色；跨东西经线接缝平移镜头确认草簇 ID、朝向与风浪零跳变；全缩放区间（`zoom ∈ [1.55, 6.0]`）在 1080p/1440p 下确认无矩形秃边且 Clipmap 切档无闪烁。
2. **动态气候、跨日 LUT 重绑与积雪验收**：快进游戏时间跨越多个游戏日、春夏秋冬与暴风雪，验证 `dyn_lut` 双缓冲切日后草簇气候与迷雾实时跟随更新（不冻结在旧快照），雨季丰水草簇肥厚翠绿、旱季变矮泛金、大雪覆盖时逐株渐隐且无黑边残留，同时确认每日气候 Tick 时草层无任何 CPU 卡顿尖峰。
3. **360° 风向、零死黑与 VTF 性能实测**：在多风向地带、树影/云影重叠区、黄昏低照度环境下检查草簇 360° 指向自然度与暗部通透青润感；实测 9 顶点 vs 7 顶点六角扇在独显与核显上的 GPU 帧耗并锁定最终默认拓扑。
4. **道路边缘避让（可选增强）**：基于 `RoadNetworkLayer.geometry_changed` 评估将道路线段 SDF 局部光栅化扣入 `grass_static_mask_tex.R`，实现路肩自然退避效果。

### 阶段 3：TA 资产定型与旧试验代码收口
1. TA 导入最终手绘/烘焙版 `grass_tuft_atlas` 并锁定各群系最佳参数，固化为 `Project/project-keynes/data/visual/grass_tuft_default.tres`。
2. 根据最终验收结果，移除不再使用的旧屏幕空间 Compute 草或 Shell 壳层草试验路径，保持渲染管线精简干净。
