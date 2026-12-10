class_name GmgfActionOutcome
extends RefCounted
## 动作结果值（SPEC V1.0 §1.5/§8）。五态固定；非 ok 必须带 error。
## 内部以 int 枚举存放以便比较；对外表示（status_name() / to_dict()）为 SPEC §8 的
## StringName 字符串，转换边界只在本文件内。


enum Status { OK, FAILED, SKIPPED, CANCELLED, TIMEOUT }

const UNSCOPED_ERROR: StringName = &"child_failed"

var action_id: int = 0
var parent_id: int = 0
var kind: StringName = &""
var status: int = Status.OK
var value: Variant = null
var error: StringName = &""
var meta: Dictionary = {}


## 构造入口。非 ok 却未给 error 时 fail-closed：降级为 failed/child_failed 并打
## meta.invalid_outcome，绝不产出「无原因的非 ok」（SPEC §6.5、§14 纪律）。
static func make(
	action_id_value: int,
	kind_value: StringName,
	status_value: int,
	value_value: Variant = null,
	error_value: StringName = &"",
	meta_value: Dictionary = {},
	parent_id_value: int = 0
) -> GmgfActionOutcome:
	var outcome: GmgfActionOutcome = GmgfActionOutcome.new()
	outcome.action_id = action_id_value
	outcome.parent_id = parent_id_value
	outcome.kind = kind_value
	outcome.status = status_value
	outcome.value = value_value
	outcome.error = error_value
	outcome.meta = meta_value.duplicate(true)
	if status_value != Status.OK and status_value != Status.FAILED \
			and status_value != Status.SKIPPED and status_value != Status.CANCELLED \
			and status_value != Status.TIMEOUT:
		outcome.status = Status.FAILED
		outcome.error = UNSCOPED_ERROR
		outcome.value = null
		outcome.meta["invalid_outcome"] = true
		outcome.meta["requested_status"] = str(status_value)
		return outcome
	if status_value == Status.OK and error_value != &"":
		# ok 与 error 互斥：保留状态、把矛盾信息移入 meta，避免产出自相矛盾结果。
		outcome.error = &""
		outcome.meta["dropped_error"] = String(error_value)
		return outcome
	if status_value != Status.OK and error_value == &"":
		outcome.status = Status.FAILED
		outcome.error = UNSCOPED_ERROR
		outcome.value = null
		outcome.meta["invalid_outcome"] = true
		outcome.meta["requested_status"] = String(_status_label(status_value))
	return outcome


func status_name() -> StringName:
	return _status_label(status)


static func _status_label(status_value: int) -> StringName:
	match status_value:
		Status.OK:
			return &"ok"
		Status.FAILED:
			return &"failed"
		Status.SKIPPED:
			return &"skipped"
		Status.CANCELLED:
			return &"cancelled"
		Status.TIMEOUT:
			return &"timeout"
	return &"unknown"


func is_ok() -> bool:
	return status == Status.OK


func to_dict() -> Dictionary:
	return {
		"action_id": action_id,
		"parent_id": parent_id,
		"kind": String(kind),
		"status": String(status_name()),
		"value": value,
		"error": String(error),
		"meta": meta.duplicate(true),
	}
