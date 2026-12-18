# 文明编年史 · 彩铅剪纸资产

2026-10-20 由内置 ImageGen 生成，已保存到项目。原始输出留在本会话 generated_images；所有图片无文字，年份、国家、评级、数值由 Godot 绘制。

风格参考由用户提供：ToyEmpires 的 Assets/Arts/Titles（大明、法兰西）及 Resources/Sprites（人物、政府令图标）。提取粗铅笔/炭笔轮廓、平涂土色颜料、纸纤维、象牙白剪纸边与接触阴影，未复制其文字或界面布局。

| 文件 | 时代意象 |
|---|---|
| stone.png | 采集、石器制作、木材和草屋 |
| agrarian.png | 耕作、灌溉、陶器和粮仓 |
| kingdom.png | 市场、营建和城墙 |
| empire.png | 测绘、公共建筑、藏书与交通 |
| exploration.png | 航海、港口、测量与货运 |
| enlightenment.png | 印刷、观测与学术交流 |
| steam.png | 蒸汽铁路、桥梁和工业劳动 |
| electrical.png | 电气、机械和有轨交通 |
| atomic.png | 科研、能源和公共设施 |
| information.png | 通信、计算和技术维护 |
| intelligent.png | 自动化、农业和智能交通 |
| annual_seal.png | 透明朱红干墨印记，中间空白供实时评级 |
| annual_folio.png | 毛边象牙纸页、层叠纸边、装订布签，透明外围 |

## 年度报告彩铅统一层

2026-10-25 二次生图补齐年度报告在封面、章首和评级位置上的视觉语言。此层采用彩铅、石墨轮廓、平涂土色颜料、象牙白手撕纸边与轻微接触阴影，参考用户提供的 Toy Empires 图标和年度报告材质。资产不复制参考项目中的文字、界面或地图内容。

| 文件 | 用途 |
|---|---|
| chronicle_pencil_scene.png | 封面综合文明村落题图；透明剪刀边，Godot 按 alpha 裁切 |
| chronicle_pencil_badge.png | 封面评级奖章；红面、金边和纸片轮廓由贴图提供，评级字母仍由 Godot 实时绘制 |
| chronicle_chapter_emblems.png | 九枚章节徽记；1152×1152 透明九宫格，每格 384×384，按阅读顺序排列 |

九枚章节徽记依次表示：年度总览、国民经济、人口与民生、产业与建设、城乡与国土、科技与文明、市场与财政、资源与年度问题、发展考核。正文通过 `draw_texture_rect_region` 从图集裁取每个章节对应的区域，不把标题、数值或评级烘焙进图像。

**切图不许写死格边长。** 这张图生成时是 1536×1536（每格 512），后为体积降到 1152×1152（每格 384）；凡是把 512 写进代码的地方就会同时切进右邻与下邻——2026-11-17 年度报告的章首徽记因此多出半截麦穗和两座尖顶。三处消费者（`annual_section.gd` / `narrative_chronicle_panel.gd` / `narrative_event_dialog.gd`）现在都按 `texture.get_width() / 3.0` 现算；`annual_report_ui_test` 的 `chapter emblems slice only their own cell` 与 `chapter emblem cells stay isolated from their neighbours` 两条断言守着这件事。

最终封面题图提示：

```text
Use case: stylized-concept
Asset type: transparent game UI cutout illustration
Primary request: a compact parchment chronicle illustration of a lively historic civilization
Style/medium: dense colored-pencil and graphite texture, bold uneven charcoal outlines, warm flat pigment fills, ivory hand-cut paper silhouette, tactile scrapbook sticker
Composition/framing: wide asymmetric village scene entering from the upper edge, transparent background
Constraints: no text, no numerals, no frame, no rectangular backing, real transparent alpha, no 3D render, no vector or flat icon-library look
```

九宫格徽记提示：

```text
Use case: stylized-concept
Asset type: production UI sprite sheet
Primary request: nine chapter emblems for a hand-drawn grand strategy annual report
Style/medium: dense colored-pencil and graphite texture, bold uneven charcoal outlines, warm flat pigment fills, ivory hand-cut paper silhouette around every object, small graphite contact shadow, tactile scrapbook sticker feel
Composition/framing: 3x3 evenly spaced grid, one isolated icon centered in each cell, generous gaps, fully transparent background
Constraints: no text, no numerals, no borders, no grid lines, no background panels, no 3D render, no vector or flat icon-library look
```

`chronicle_pencil_badge.png` 由 `ui_paper_overlay.gdshader / PK_UI_SEAL` 保留原图 RGB，grit 只作用于 alpha 边缘。不要再把整枚奖章着成单色朱红，否则红面、金边和纸片阴影会同时消失。

最终时代图由各自原始剪纸图作为编辑目标，要求：保持时代、人物与建筑；去除整张棕色矩形背景，替换真实 alpha；外围沿树木、屋顶、人物、岩石与不规则地面形成有白色纸边的自然剪纸轮廓，保留透明安全区；不加框、不加承托纸板、不加文字。不得再用矩形容器裁切/装框。Godot 使用保留比例的透明 TextureRect 与轻微交叠构图，不把文字烘焙进资产。

印记提示：不规则双圆朱红干墨、两侧麦穗/枝叶、小太阳符号，中心 65% 透明，无字、无蜡与金属光泽。纸页提示：竖向手工纤维象牙纸、毛边与轻微卷角、短朱红装订布签、中心空白、透明背景与极轻接触阴影。

真实国情只由统计文字和图表表示；题图不表示本国一定建成其中设施。首次落印/掠光由 shader 和 Godot tween 完成；没有循环播放的装饰。

各时代的 `*_cutout.tres` 是 AtlasTexture 区域元数据，按 alpha > 25/255 的主轮廓界定可用画面，排除远处近乎不可见的像素，原始 PNG 保持不变。透明边沿照常采样；不使用面板框住题图。

## paper_tear_mask.png（撕口蒙版）

长纸**四道**撕口的唯一权威来源，由 `tools/ui/build_paper_tear_mask.py` 从一张 ImageGen 手撕纸（848×1264，纯黑底，`background=opaque`）派生，输出 996×1080。

纸张、投影、页眉遮罩、页脚遮罩四处共用这张图，撕口轮廓因此只有一份，不会各自跑偏。

源纸四边都是手撕的，蒙版就烘四边：

| 行段 | 内容 |
|---|---|
| `[0, 96)` | 源图真实的上撕口，横跨整幅纸宽一遍 |
| `[96, 984)` | 左右两道撕口，做了周期化，可以纵向镜像平铺 |
| `[984, 1080)` | 源图真实的下撕口 |

纸面名义上沿落在第 72 行（`CAP_FAR`），名义下沿落在第 1008 行。着色器按纸层行号在这三段之间切换（`annual_sheet_mask_v`）：头尾 1:1、中段镜像平铺。这三个数（`CAP_ROWS` / `CAP_FAR` / `FAR_PX`）在构建脚本和 `AnnualReportTokens` 里各有一份，改一个必须改另一个 —— `annual_report_ui_test` 的 `mask geometry contract` 会从像素反推着守它们。

**RGB 是数据不是颜色**，四个通道各管一件事：

| 通道 | 内容 |
|---|---|
| A | 硬轮廓覆盖率（4× 超采样降下来，约 1px 抗锯齿） |
| R | 纸内侧到撕口的欧氏距离，`d / 12px` |
| G | 纸外侧到撕口的欧氏距离，`d / 64px` |
| B | 备用（当前恒 255） |

**禁止二次压缩、缩放或重采样这张图**，也禁止打开引擎的 `fix_alpha_border`：它会把不透明邻居的颜色涂满透明像素，距离场被填平后投影在外面会塌成硬边。`.import` 为此破例设了 `process/fix_alpha_border=false` 与 `detect_3d/compress_to=0`。

用距离场而不是模糊：纸缘吸光要 1.4px / 7px 两个窄带，投影要 ~47px 衰减，同一条模糊通道跨不了 30 倍，而且模糊值是距离的 erf 函数，喂进 `pow()` 得到的是错的 S 形。距离场是线性的，`d = 通道值 × range` 就是像素。

重建：`py -3.13 tools/ui/build_paper_tear_mask.py --source <图> [--preview <预览.png>]`。加 `--audit` 只跑门禁不写文件（前景不触边、面积占比、行宽一致性、斜率、一阶差分 std 与超额峰度、背景纯度、无接触阴影，外加纸头纸尾两条毛边 std 与放大后的游走量）。

重建之后**必须**让引擎重新导入：`godot --headless --path . --import`。`--headless --script` 不扫改动过的资源，会拿旧 `.ctex` 跑出一片"全绿"。
