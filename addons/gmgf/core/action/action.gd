class_name GmgfAction
extends RefCounted
## 执行层动作值类型（SPEC V1.0 §1/§5/§8）。
## action_id 由构造者提供且必传，Runner 只读不改（OD-01）；本类型不持有执行器引用。
##
## 失败通道（F068 骨架）：execute() 可返回三态之一 ——
##   1) 普通值（含 null）：视为 ok 的结果值；
##   2) GmgfActionOutcome：按其 status/error 判定；
##   3) Dictionary 且 error 非空：按该 error 判定为 failed。
## 另：构造时 payload["error"] 非空 = 该动作声明失败（先于 execute 判定）。


var action_id: int = 0
var kind: StringName = &"action"
var payload: Dictionary = {}
var children: Array = []


func _init(
	action_id_value: int,
	kind_value: StringName = &"action",
	payload_value: Dictionary = {},
	children_value: Array = []
) -> void:
	action_id = action_id_value
	kind = kind_value
	payload = payload_value
	children = children_value


## 直接子动作。F068 只执行到这一层（深度 1）；多层遍历由 F069 承接。
func expand() -> Array:
	return children


## 同步执行钩子：语义全由值（kind + payload）驱动，不访问全局状态。
## payload.result 为返回值；payload.on_execute 为可选 Callable(self, context) 覆写。
func execute(context: GmgfActionContext) -> Variant:
	var hook: Variant = payload.get("on_execute", null)
	if hook is Callable:
		var callable: Callable = hook
		return callable.call(self, context)
	return payload.get("result", null)


## payload.error 非空即视为声明失败（不抛异常；错误码见 SPEC §14）。
func error_code() -> StringName:
	var raw: Variant = payload.get("error", &"")
	if raw is StringName:
		return raw
	if raw is String:
		return StringName(raw)
	return &""


func to_dict() -> Dictionary:
	return {
		"action_id": action_id,
		"kind": String(kind),
		"payload_keys": payload.keys(),
		"children": children.size(),
	}
