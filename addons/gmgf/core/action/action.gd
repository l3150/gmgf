class_name GmgfAction
extends RefCounted
## 执行层动作值类型（SPEC V1.0 §1/§5/§8）。
## action_id 由构造者提供且必传，Runner 只读不改（OD-01）；本类型不持有执行器引用。
##
## 失败通道（F068 骨架）：execute() 可返回四类 ——
##   1) 普通值（含 null）：视为 ok 的结果值；
##   2) GmgfActionOutcome：按其 status/error 判定；
##   3) Dictionary 含 "error"：error 为 String/StringName 且非空 → failed/<该码>；
##      error 存在但不是字符串 → fail-closed 为 failed/child_failed（meta.reason=malformed_runtime_error）；
##   4) 其余（数组、数字等）：视为 ok 的结果值。
## 另：构造时 payload["error"] 非空 = 该动作声明失败（先于 execute 判定）；
## payload["error"] 存在但不是字符串 → fail-closed 为 failed/child_failed；
## payload["on_execute"] 存在但不是 Callable → fail-closed 为 failed/child_failed。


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


## 直接子动作（SPEC §5.3）。F068 只执行到这一层（深度 1）；多层遍历由 F069 承接。
## Runner 一律经此取子，覆写本方法即可改变子集合。
func expand() -> Array:
	return children


## 同步执行钩子：语义全由值（kind + payload）驱动，不访问全局状态。
## payload.result 为返回值；payload.on_execute 为可选 Callable(self, context) 覆写。
## 钩子内部异常在 GDScript 中不可捕获；返回 null 与「正常返回空值」不可区分，属 V1 已知限制。
func execute(context: GmgfActionContext) -> Variant:
	var hook: Variant = payload.get("on_execute", null)
	if hook is Callable:
		var callable: Callable = hook
		return callable.call(self, context)
	return payload.get("result", null)


## payload["error"] 的存在性/类型/取值，供 Runner 判定，避免「非空但类型错误」被判成功。
## 返回 {present: bool, malformed: bool, code: StringName, raw: Variant}。
func declared_error() -> Dictionary:
	if not payload.has("error"):
		return {"present": false, "malformed": false, "code": &"", "raw": null}
	var raw: Variant = payload["error"]
	if raw is StringName:
		if raw == &"":
			return {"present": false, "malformed": false, "code": &"", "raw": null}
		return {"present": true, "malformed": false, "code": raw, "raw": raw}
	if raw is String:
		if raw == "":
			return {"present": false, "malformed": false, "code": &"", "raw": null}
		return {"present": true, "malformed": false, "code": StringName(raw), "raw": raw}
	if raw == null:
		return {"present": false, "malformed": false, "code": &"", "raw": null}
	return {"present": true, "malformed": true, "code": &"", "raw": raw}


## 简化入口：声明失败时返回错误码，否则返回空 StringName（不区分 malformed）。
func error_code() -> StringName:
	return declared_error()["code"]


## payload["on_execute"] 存在（非 null）却不是 Callable：视为配置错误而非「无钩子」。
func hook_malformed() -> bool:
	if not payload.has("on_execute"):
		return false
	var hook: Variant = payload["on_execute"]
	return hook != null and not (hook is Callable)


func to_dict() -> Dictionary:
	return {
		"action_id": action_id,
		"kind": String(kind),
		"payload_keys": payload.keys(),
		"children": expand().size(),
	}
