class_name GmgfAction
extends RefCounted
## 执行层动作值类型（SPEC V1.0 §1/§5/§8）。
## action_id 由构造者提供，Runner 只读不改（OD-01）；本类型不持有执行器引用。


var action_id: int = 0
var kind: StringName = &""
var payload: Dictionary = {}
var children: Array = []


func _init(
	action_id_value: int = 0,
	kind_value: StringName = &"",
	payload_value: Dictionary = {},
	children_value: Array = []
) -> void:
	action_id = action_id_value
	kind = kind_value
	payload = payload_value
	children = children_value


## 直接子动作。F068 只取一层；多层深度与环检测由 F069 负责。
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


## payload.error 非空即视为失败路径（不抛异常，SPEC §14 错误码由调用方给）。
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
