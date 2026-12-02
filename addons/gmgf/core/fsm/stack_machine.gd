class_name GmgfStackMachine
extends RefCounted
## 在主线程驱动栈顶状态，挂起的帧保留各自的状态 ID 和待处理请求。

## 启动、转换、压栈或弹栈成功提交后，通知当时的栈顶 ID。
signal state_changed(path: StringName)

## 栈深达到上限。
const STACK_OVERFLOW: StringName = &"stack_overflow"
## 没有可弹出的临时状态。
const STACK_UNDERFLOW: StringName = &"stack_underflow"
## 非弹栈回调期间禁止重入压栈。
const REENTRANT_PUSH: StringName = &"reentrant_push"
## 压栈目标未登记。
const UNKNOWN_STACK_STATE: StringName = &"unknown_stack_state"
## 含底层初始状态在内的最大层数。
const MAX_DEPTH: int = 8


class Frame extends RefCounted:
	var id: StringName
	var context: Variant
	var pending: Array[Dictionary] = []
	var child: Dictionary = {}


var _machine: GmgfStateMachine = GmgfStateMachine.new()
var _suspended: Array[Frame] = []
var _deferred_pushes: Array[Dictionary] = []
var _busy: bool = false
var _popping: bool = false


func _init() -> void:
	_machine.state_changed.connect(_on_machine_state_changed)


## 按普通机的规则登记状态。
func add_state(id: StringName, state: GmgfState) -> GmgfResult:
	if _busy:
		return _busy_error("登记状态")
	return _machine.add_state(id, state)


## 按普通机的规则校验并登记转换。
func add_transition(t: GmgfTransition, allow_self: bool = false) -> GmgfResult:
	if _busy:
		return _busy_error("登记转换")
	return _machine.add_transition(t, allow_self)


## 进入第一层，成功后提交初始状态。
func start(initial: StringName, context: Variant = null) -> GmgfResult:
	if _busy:
		return _busy_error("启动")
	_busy = true
	var result: GmgfResult = _machine.start(initial, context)
	_busy = false
	return result


## 退出当前栈顶并进入临时状态，返回提交记录。弹栈回调中的调用仅入队。
func push(state_id: StringName, context: Variant = null) -> GmgfResult:
	if _busy and not _popping:
		return GmgfStateMachine._failure(REENTRANT_PUSH, "执行回调期间不能重入压栈", state_id)
	if not _machine.is_running():
		return GmgfStateMachine._failure(GmgfStateMachine.NOT_RUNNING, "状态栈尚未运行", state_id)
	if not _machine._states.has(state_id):
		return GmgfStateMachine._failure(UNKNOWN_STACK_STATE, "压栈目标未登记", state_id)
	if _popping:
		if _deferred_pushes.size() >= GmgfStateMachine.MAX_PENDING:
			return GmgfStateMachine._failure(GmgfStateMachine.QUEUE_FULL, "待压栈队列已满", state_id)
		_deferred_pushes.append({"state": state_id, "context": context})
		return GmgfResult.success(null)
	return _push(state_id, context)


func _push(state_id: StringName, context: Variant) -> GmgfResult:
	if depth() >= MAX_DEPTH:
		return GmgfStateMachine._failure(STACK_OVERFLOW, "状态栈深度已达上限 %d" % MAX_DEPTH, state_id)
	_busy = true
	_machine._busy = true
	var checkpoint: Dictionary = _machine._queue_sizes()
	var target: GmgfState = _machine._states[state_id]
	var result: GmgfResult = _machine._check_entry(target.can_enter, context, "can_enter", state_id)
	if result.ok:
		result = _machine._check_children(state_id)
	if result.ok:
		var source: Frame = _capture_top()
		result = _switch_top(source, state_id, context)
		if result.ok:
			_suspended.append(source)
			_record(result, context)
			state_changed.emit(top())
	if not result.ok:
		GmgfStateMachine._trim_queues(checkpoint)
	_machine._busy = false
	_busy = false
	return result


## 退出临时状态，向下一层传入本次上下文并恢复，返回提交记录。
func pop(context: Variant = null) -> GmgfResult:
	if _busy:
		return _busy_error("弹栈")
	if _suspended.is_empty():
		return GmgfStateMachine._failure(STACK_UNDERFLOW, "状态栈没有可弹出的临时层", top())
	_busy = true
	_machine._busy = true
	_popping = true
	var queued_before: int = _deferred_pushes.size()
	var checkpoint: Dictionary = _machine._queue_sizes()
	var target: Frame = _suspended.back()
	var result: GmgfResult = _switch_top(_capture_top(), target.id, context, target)
	if result.ok:
		_suspended.pop_back()
		_record(result, context)
	else:
		_deferred_pushes.resize(queued_before)
		GmgfStateMachine._trim_queues(checkpoint)
	_popping = false
	if result.ok:
		state_changed.emit(top())
	_machine._busy = false
	_busy = false
	return result


## 返回已提交的栈顶 ID。状态栈为空时返回空 ID。
func top() -> StringName:
	if _machine.is_running():
		return _machine.current()
	return _suspended.back().id if not _suspended.is_empty() else &""


## 返回已提交的栈深，含初始层。
func depth() -> int:
	return _suspended.size() + int(_machine.is_running())


## 返回从栈底到栈顶的 ID 副本。
func snapshot() -> Array[StringName]:
	var states: Array[StringName] = []
	for frame: Frame in _suspended:
		states.append(frame.id)
	if _machine.is_running():
		states.append(_machine.current())
	return states


## 仅在活动帧入队，匹配结果由 flush 返回。
func request(trigger: StringName, context: Variant = null) -> GmgfResult:
	return _machine.request(trigger, context)


## 执行本轮待压栈项，再消化活动帧的转换。返回已提交的记录及诊断。
func flush() -> GmgfResult:
	if _busy:
		var rejected: GmgfResult = _busy_error("消化队列")
		var records: Array[Dictionary] = []
		rejected.value = records
		return rejected
	var batch: GmgfResult = _drain_pushes()
	_busy = true
	var transitions: GmgfResult = _machine.flush()
	_busy = false
	batch.value.append_array(transitions.value)
	_merge_errors(batch, transitions)
	return batch


## 消化待压栈项，再由普通机处理当前栈顶的转换和更新。
func tick(delta: float) -> void:
	if _busy:
		return
	_machine._report(_drain_pushes())
	_busy = true
	_machine.tick(delta)
	_busy = false


## 读取进入或恢复时签发的 token，供状态在挂起前捕获。
func active_token() -> int:
	return _machine.active_token()


## 校验 token 是否仍属于当前已提交的活动帧。
func is_token_valid(token: int) -> bool:
	return _machine.is_token_valid(token)


## 从栈顶到底逐层调用 exit，清空队列并保留登记。已挂起层也会收到最终退出。
func stop() -> GmgfResult:
	if _busy:
		return _busy_error("停止")
	_busy = true
	var result: GmgfResult = _machine.stop()
	if result.ok:
		while not _suspended.is_empty():
			var frame: Frame = _suspended.back()
			var state: GmgfState = _machine._states[frame.id]
			_merge_errors(result, _machine._invoke(state.exit, [], "exit", frame.id))
			_suspended.pop_back()
		_deferred_pushes.clear()
	_busy = false
	return result


func _capture_top() -> Frame:
	var frame: Frame = Frame.new()
	frame.id = _machine.current()
	frame.context = _machine._active_context
	frame.pending = _machine._pending.duplicate()
	frame.child = _machine._child_snapshot()
	return frame


func _switch_top(source: Frame, id: StringName, context: Variant, restored: Frame = null) -> GmgfResult:
	var state: GmgfState = _machine._states[source.id]
	var result: GmgfResult = _machine._exit(state, source.id, source.child)
	if not result.ok:
		_machine._pending.assign(source.pending)
		return result

	_machine._pending.clear()
	if restored == null:
		result = _machine._enter(_machine._states[id], context, "enter", id)
	else:
		result = _resume(restored, context)
	if result.ok:
		_machine._active_id = id
		_machine._active_context = context
		_machine._run_id = _machine._active_token
	else:
		var rollback: GmgfResult = _resume(source, source.context)
		result.errors.append_array(rollback.errors)
		_machine._pending.assign(source.pending)
		_machine._run_id = _machine._active_token
	return result


func _resume(frame: Frame, context: Variant) -> GmgfResult:
	var state: GmgfState = _machine._states[frame.id]
	_machine._pending.assign(frame.pending)
	state._entered = true
	_machine._entering_token = _machine.issue_token()
	var result: GmgfResult = _machine._invoke(state.resume, [context], "resume", frame.id)
	var token: int = _machine._entering_token
	_machine._entering_token = 0
	if not result.ok:
		var cleanup: GmgfResult = _machine._invoke(state.exit, [], "exit（失败恢复清理）", frame.id)
		result.errors.append_array(cleanup.errors)
		state._entered = false
		return result
	result.errors.append_array(_machine._restore_child(state, frame.id, frame.child).errors)
	_machine._active_token = token
	return result


func _drain_pushes() -> GmgfResult:
	var records: Array[Dictionary] = []
	var result: GmgfResult = GmgfResult.success(records)
	var pending: Array[Dictionary] = _deferred_pushes
	_deferred_pushes = []
	for item: Dictionary in pending:
		var pushed: GmgfResult = _push(item["state"], item["context"])
		if pushed.ok:
			records.append(pushed.value)
		_merge_errors(result, pushed)
	return result


func _record(result: GmgfResult, context: Variant) -> void:
	result.value = {"state": top(), "context": context, "depth": depth()}


func _on_machine_state_changed(_path: StringName) -> void:
	state_changed.emit(top())


static func _merge_errors(batch: GmgfResult, result: GmgfResult) -> void:
	if batch.ok and not result.ok:
		batch.ok = false
		batch.code = result.code
		batch.message = result.message
	batch.errors.append_array(result.errors)


func _busy_error(operation: String) -> GmgfResult:
	return GmgfStateMachine._failure(GmgfStateMachine.STATE_ERROR, "执行回调期间不能%s" % operation, top())
