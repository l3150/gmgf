class_name GmgfBTSequence
extends "res://addons/gmgf/core/ai/bt_composite.gd"
## 依序执行，首个失败即返回 FAILURE。空序列返回 SUCCESS。

## 使用给定顺序创建序列。
func _init(children: Array[GmgfBTNode]) -> void:
	super(children, GmgfBTStatus.SUCCESS)
