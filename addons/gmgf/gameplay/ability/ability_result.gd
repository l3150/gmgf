class_name GmgfAbilityResult
extends RefCounted
## 一次同步施放的结果。失败时 reason 可用于程序分支。

var status: Error
var reason: StringName
var remaining_seconds: float
var resource_id: StringName


func _init(
	cast_status: Error = OK, cast_reason: StringName = &"",
	seconds: float = 0.0, failed_resource: StringName = &"",
) -> void:
	status = cast_status
	reason = cast_reason
	remaining_seconds = seconds
	resource_id = failed_resource
