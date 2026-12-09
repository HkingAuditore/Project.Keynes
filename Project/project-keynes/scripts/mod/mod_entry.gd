## 内容包入口脚本的基类（可选）。
##
## 包内脚本写成：
##
##     extends "res://scripts/mod/mod_entry.gd"
##
##     func on_mod_load(ctx: Dictionary) -> void:
##         # 此时 pck 已挂载，可以 load() 包内资源；其它包还不一定挂上。
##         print("加载 %s" % ctx["id"])
##
##     func on_mod_ready() -> void:
##         # 下一帧触发：所有包都已挂载，可以安全引用别的包。
##         pass
##
## 不强制继承：装载器只看有没有 `on_mod_load`，作者可以自带基类。
## 继承本类只是省去写空实现，并让编辑器能补全。
extends RefCounted


## ctx: {id: String, dir: String, manifest: Dictionary, host: Node}
## 抛出的错误不会中断装载：脚本坏了只影响它自己。
func on_mod_load(_ctx: Dictionary) -> void:
	pass


## 所有包挂载完后的下一帧。适合做"探测别的包是否存在再决定行为"这种事。
func on_mod_ready() -> void:
	pass
