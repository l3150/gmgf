class_name GmgfState
extends RefCounted
## 由调用方创建并登记到状态机的状态实例。

## 请求目标状态的信号，由调用方按需要监听和映射到触发器。
signal transition_requested(target_state: StringName)

var _child: GmgfStateMachine
var _initial_child: StringName
var _entered: bool = false


## 返回此状态持有的子机，未配置时为空。
func child_machine() -> GmgfStateMachine:
	return _child


## 为未进入的状态配置唯一子机。初始 ID 在父状态进入前校验。
func set_child_machine(machine: GmgfStateMachine, initial_child: StringName) -> GmgfResult:
	if _entered or _child != null:
		return GmgfStateMachine._failure(GmgfStateMachine.CHILD_ALREADY_RUNNING,
			"状态已进入或已配置子机", initial_child)
	if machine == null:
		return GmgfStateMachine._failure(GmgfStateMachine.UNKNOWN_CHILD, "缺少子机", initial_child)
	var bound: GmgfResult = machine._bind_parent(self, initial_child)
	if bound.ok:
		_child = machine
		_initial_child = initial_child
	return bound


## 进入状态，接收本次进入的上下文。
## 若需 await，挂起前捕获所属机器的 active_token()，恢复后校验才可写数据。
func enter(_context: Variant) -> void:
	pass


## 弹栈后恢复此状态，默认沿用进入行为。
func resume(context: Variant) -> void:
	enter(context)


## 退出状态，释放本次进入所持有的资源。
func exit() -> void:
	pass


## 响应状态机的普通更新。
func update(_delta: float) -> void:
	pass


## 响应状态机的物理更新。
func physics_update(_delta: float) -> void:
	pass


## 检查当前上下文能否进入本状态，默认允许。
func can_enter(_context: Variant) -> bool:
	return true
