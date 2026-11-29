@tool
extends "res://scripts/geography/map_generator.gd"
class_name MaterialPreviewGenerator

## 编辑器材质预览专用生成器包装。MapGenerator 的正式生成顺序和 C++ pass 不变，
## 只通过 @tool 允许 material_preview.tscn 在编辑器进程内调用它。
