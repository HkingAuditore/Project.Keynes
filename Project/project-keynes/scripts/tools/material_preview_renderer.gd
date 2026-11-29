@tool
extends "res://scripts/rendering/hex_renderer.gd"
class_name MaterialPreviewRenderer

@export var material_preview_mode: bool = true

## 仅供 material_preview.tscn 使用。
## 通过 @tool 让 HexRenderer 的导出 setter 在编辑器 Inspector 中实时推送 shader
## uniform，同时不改变正式 player_game.tscn 的运行时脚本。
