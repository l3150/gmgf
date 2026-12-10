class_name GmgfActionOutcome
extends RefCounted
## 动作结果值（SPEC V1.0 §1.5）。五态固定；非 ok 必须带 error。


enum Status { OK, FAILED, SKIPPED, CANCELLED, TIMEOUT }

var action_id: int = 0
var parent_id: int = 0
var kind: StringName = &""
var status: int = Status.OK
var value: Variant = null
var error: StringName = &""
var meta: Dictionary = {}


static func make(
	action_id_value: int,
	kind_value: StringName,
	status_value: int,
	value_value: Variant = null,
	error_value: StringName = &"",
	meta_value: Dictionary = {}
) -> GmgfActionOutcome:
	var outcome: GmgfActionOutcome = GmgfActionOutcome.new()
	outcome.action_id = action_id_value
	outcome.kind = kind_value
	outcome.status = status_value
	outcome.value = value_value
	outcome.error = error_value
	outcome.meta = meta_value
	return outcome


func status_name() -> StringName:
	match status:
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
		"kind": String(kind),
		"status": String(status_name()),
		"value": value,
		"error": String(error),
		"meta": meta.duplicate(true),
	}
