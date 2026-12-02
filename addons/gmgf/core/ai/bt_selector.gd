class_name GmgfBTSelector
extends "res://addons/gmgf/core/ai/bt_composite.gd"
## 依序执行，首个成功即返回 SUCCESS。空选择器返回 FAILURE。

## 使用给定顺序创建选择器。
func _init(children: Array[GmgfBTNode]) -> void:
	super(children, GmgfBTStatus.FAILURE)
