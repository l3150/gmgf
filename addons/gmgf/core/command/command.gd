class_name GmgfCommand
extends RefCounted
## 一次操作意图。队列提交时复制这三个值。

var action: StringName
var submitter_id: StringName
var target_id: StringName


func _init(action_id: StringName, submitter: StringName, target: StringName) -> void:
	action = action_id
	submitter_id = submitter
	target_id = target
