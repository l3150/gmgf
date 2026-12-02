class_name GmgfStateMachine
extends RefCounted
## 由调用方驱动的表驱动状态机，状态可持有同类型子机。

## 根机成功进入初始状态或提交转换后，通知当时最深的活动点路径。
signal state_changed(path: StringName)

## 没有可登记或启动的状态。
const NO_STATE: StringName = &"no_state"
## 状态 ID 已登记。
const DUPLICATE_STATE: StringName = &"duplicate_state"
## 启动时指定的状态不存在。
const UNKNOWN_STATE: StringName = &"unknown_state"
## 转换为空或引用了未登记状态。
const UNKNOWN_TRANSITION_STATE: StringName = &"unknown_transition_state"
## 自转换需要显式允许。
const SELF_TRANSITION_FORBIDDEN: StringName = &"self_transition_forbidden"
## 来源、触发器及优先级相同的转换已经登记。
const DUPLICATE_TRANSITION: StringName = &"duplicate_transition"
## 状态机尚未启动或已停止。
const NOT_RUNNING: StringName = &"not_running"
## 当前状态下找不到请求的触发器。
const NO_MATCHING_TRANSITION: StringName = &"no_matching_transition"
## 守卫或目标状态拒绝进入。
const GUARD_REJECTED: StringName = &"guard_rejected"
## 待处理队列已满。
const QUEUE_FULL: StringName = &"queue_full"
## 回调发生错误或操作与当前执行阶段冲突。
const STATE_ERROR: StringName = &"state_error"
## 子机初始 ID 为空或未登记。
const UNKNOWN_CHILD: StringName = &"unknown_child"
## 子机已使用，或当前状态无法再挂接子机。
const CHILD_ALREADY_RUNNING: StringName = &"child_already_running"
## 所属父状态未启动本子机。
const PARENT_UNAVAILABLE: StringName = &"parent_unavailable"
## 同一实例最多保留的待处理请求数。
const MAX_PENDING: int = 8

const _MAX_HISTORY: int = 32

static var _token_sequence: int = 0
static var _token_lock: Mutex = Mutex.new()


class CallbackErrorMonitor extends Logger:
	var failed: bool = false
	var _thread_id: int = OS.get_thread_caller_id()

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if OS.get_thread_caller_id() != _thread_id:
			return
		if error_type == Logger.ERROR_TYPE_SCRIPT or error_type == Logger.ERROR_TYPE_ERROR:
			failed = true


var _states: Dictionary[StringName, GmgfState] = {}
var _transitions: Array[GmgfTransition] = []
var _pending: Array[Dictionary] = []
var _history: Array[Dictionary] = []
var _last_errors: Array[GmgfDiagnostic] = []
var _active_id: StringName = &""
var _active_context: Variant
var _active_token: int = 0
var _entering_token: int = 0
var _busy: bool = false
var _run_id: int = 0
var _parent_state: WeakRef
var _parent_machine: WeakRef
var _parent_path: StringName
var _parallel_owner: WeakRef


## 登记给定 ID 的状态实例。空输入或重复 ID 保留现有登记。
func add_state(id: StringName, state: GmgfState) -> GmgfResult:
	if _root()._busy:
		return _failure(STATE_ERROR, "执行回调期间不能登记状态", id)
	if id.is_empty() or state == null:
		return _failure(NO_STATE, "登记需要非空 ID 和有效状态实例", id)
	if _states.has(id):
		return _failure(DUPLICATE_STATE, "状态 ID 已登记", id)
	var child: GmgfStateMachine = state.child_machine()
	if child != null and child._contains(self):
		return _failure(STATE_ERROR, "状态登记会形成子机环", id)
	_states[id] = state
	return GmgfResult.success(null)


## 校验引用及唯一性并复制定义，自转换需要显式允许。
func add_transition(t: GmgfTransition, allow_self: bool = false) -> GmgfResult:
	if _root()._busy:
		return _failure(STATE_ERROR, "执行回调期间不能登记转换", current())
	if t == null:
		return _failure(UNKNOWN_TRANSITION_STATE, "缺少转换定义", &"")
	if not _states.has(t.from_state):
		return _failure(UNKNOWN_TRANSITION_STATE, "转换引用了未知来源状态", t.from_state)
	if not _states.has(t.to_state):
		return _failure(UNKNOWN_TRANSITION_STATE, "转换引用了未知目标状态", t.to_state)
	if t.from_state == t.to_state and not allow_self:
		return _failure(SELF_TRANSITION_FORBIDDEN, "自转换需要显式允许", t.from_state)
	for existing: GmgfTransition in _transitions:
		if existing.from_state == t.from_state and existing.trigger == t.trigger and existing.priority == t.priority:
			return _failure(DUPLICATE_TRANSITION, "来源、触发器及优先级相同的转换已登记", t.from_state)
	var registered: GmgfTransition = GmgfTransition.create(t.from_state, t.to_state, t.trigger, t.guard, t.priority)
	registered.context = t.context
	_transitions.append(registered)
	return GmgfResult.success(null)


## 启动根机。已挂接的子机由父状态自动启动。
func start(initial: StringName, context: Variant = null) -> GmgfResult:
	if _parent_state != null:
		return _failure(PARENT_UNAVAILABLE, "子机由父状态启动", initial)
	if _busy or is_running():
		return _failure(STATE_ERROR, "状态机已启动或正在执行回调", initial)
	if _states.is_empty():
		return _failure(NO_STATE, "启动前须登记状态", initial)
	if not _states.has(initial):
		return _failure(UNKNOWN_STATE, "初始状态未登记", initial)

	var checked: GmgfResult = _check_children(initial)
	if not checked.ok:
		return checked
	_busy = true
	var result: GmgfResult = _start(initial, context)
	if result.ok:
		state_changed.emit(active_path())
	_busy = false
	return result


func _start(initial: StringName, context: Variant, restored: Dictionary = {}) -> GmgfResult:
	var state: GmgfState = _states[initial]
	var result: GmgfResult = GmgfResult.success(null)
	if restored.is_empty():
		result = _check_entry(state.can_enter, context, "can_enter", initial)
	if result.ok:
		result = _enter(state, context, "enter", initial, restored)
	if result.ok:
		_active_id = initial
		_active_context = context
		_run_id = _active_token
		if not restored.is_empty():
			_run_id = restored["run_id"]
			_pending.assign(restored["pending"])
	else:
		_pending.clear()
	return result


## 只向本机队尾加入请求，消化时从最深活动子机向上匹配。
func request(trigger: StringName, context: Variant = null) -> GmgfResult:
	# 启动回调也可请求后续转换，启动失败时由 start 清空。
	if _parent_state != null and _root()._parent_state != null:
		return _failure(PARENT_UNAVAILABLE, "所属父状态尚未启动本子机", current())
	if not is_running() and not _root()._busy:
		return _failure(NOT_RUNNING, "状态机尚未运行", current())
	if _pending.size() >= MAX_PENDING:
		return _failure(QUEUE_FULL, "待处理请求已达上限 %d" % MAX_PENDING, trigger)
	_pending.append({"trigger": trigger, "context": context})
	return GmgfResult.success(null)


## 从根机开始消化整条活动分支，先处理子机队列。
## 返回已提交的转换数组及本批诊断。
func flush() -> GmgfResult:
	var records: Array[Dictionary] = []
	if _parent_state != null and _parent() == null:
		var unavailable: GmgfResult = _failure(PARENT_UNAVAILABLE, "所属父状态尚未启动本子机", current())
		unavailable.value = records
		return unavailable
	var root: GmgfStateMachine = _root()
	if root != self:
		return root.flush()
	if _busy:
		var rejected: GmgfResult = _failure(STATE_ERROR, "执行回调期间不能消化队列", current())
		rejected.value = records
		return rejected

	_busy = true
	var batch: GmgfResult = GmgfResult.success(records)
	_drain(batch, records)
	_busy = false
	return batch


func _drain(batch: GmgfResult, records: Array[Dictionary]) -> void:
	var count: int = _pending.size()
	var run_id: int = _run_id
	var child: GmgfStateMachine = _active_child()
	if child != null:
		child._drain(batch, records)
	for remaining: int in range(count, 0, -1):
		# 冒泡的转换可能已退出本子机，此次进入的剩余请求随之清除。
		if _run_id != run_id:
			break
		var index: int = 0
		var handler: GmgfStateMachine
		var selected: GmgfTransition
		var selected_depth: int = -1
		for candidate_index: int in range(remaining):
			var trigger: StringName = _pending[candidate_index]["trigger"]
			var candidate_handler: GmgfStateMachine = _find_handler(trigger)
			if candidate_handler == null:
				continue
			var candidate: GmgfTransition = candidate_handler._find_transition(trigger)
			var depth: int = candidate_handler._depth()
			if depth > selected_depth or (depth == selected_depth and candidate.priority > selected.priority):
				selected = candidate
				handler = candidate_handler
				selected_depth = depth
				index = candidate_index

		var pending: Dictionary = _pending.pop_at(index)
		var outcome: GmgfResult
		if selected == null:
			outcome = _failure(NO_MATCHING_TRANSITION, "状态 %s 无此触发器" % current(), pending["trigger"])
		else:
			var record: Dictionary = selected.materialize(pending["context"])
			var checkpoint: Dictionary = _queue_sizes()
			outcome = handler._run_transition_callbacks(selected, record["context"])
			if outcome.ok:
				handler._active_id = selected.to_state
				handler._active_context = record["context"]
				if handler._uses_paths():
					record["path"] = handler._qualified(selected.to_state)
				records.append(record)
				handler._remember(record)
				var root: GmgfStateMachine = handler._root()
				root.state_changed.emit(root.active_path())
			else:
				_trim_queues(checkpoint)
		if not outcome.ok:
			if batch.ok:
				batch.ok = false
				batch.code = outcome.code
				batch.message = outcome.message
		batch.errors.append_array(outcome.errors)


## 根机先消化队列，再从外到内更新活动状态。失败写入引擎日志和本轮诊断。
func tick(delta: float) -> void:
	if _parent_state != null or _busy:
		return
	_last_errors.clear()
	if not is_running():
		return
	var batch: GmgfResult = flush()
	_last_errors.append_array(batch.errors)
	_report(batch)
	_update_branch(delta, false)


## 根机从外到内转发物理更新，待处理请求由 flush 或 tick 消化。
func physics_tick(delta: float) -> void:
	if _parent_state != null or _busy:
		return
	_last_errors.clear()
	if is_running():
		_update_branch(delta, true)


## 返回根机最近一轮帧驱动的诊断数组副本，含活动子机的诊断。
func last_errors() -> Array[GmgfDiagnostic]:
	return _last_errors.duplicate()


func _update_branch(delta: float, physics: bool) -> void:
	_busy = true
	_step_branch(delta, physics, _last_errors)
	_busy = false


## 读取最后一次已提交的当前状态，停止时为空。
func current() -> StringName:
	return _active_id


## 读取最深活动状态的点路径，停机时为空。
func active_path() -> StringName:
	var child: GmgfStateMachine = _active_child()
	if child != null:
		return child.active_path()
	return _qualified(_active_id) if is_running() else &""


## 查询是否已成功启动且尚未停止。
func is_running() -> bool:
	return not _active_id.is_empty()


## 签发跨机器唯一的递增值。只有本机提交的进入 token 可以通过校验。
func issue_token() -> int:
	_token_lock.lock()
	_token_sequence += 1
	var token: int = _token_sequence
	_token_lock.unlock()
	return token



## 只有当前已提交且尚未退出的进入 token 有效。
func is_token_valid(token: int) -> bool:
	return token != 0 and token == _active_token



## 读取当前进入的 token。enter 内可先捕获待提交值，停机时返回 0。
func active_token() -> int:
	if _entering_token != 0:
		return _entering_token
	return _active_token



## 按提交顺序复制本机及其子树最近 32 条成功转换，上下文保留原引用。
func history() -> Array:
	var records: Array[Dictionary] = []
	for record: Dictionary in _history:
		records.append(record.duplicate())
	return records


## 停止根机，先退出活动子机。成功后清除待处理请求，保留登记及历史。
func stop() -> GmgfResult:
	if _parent_state != null and is_running():
		return _failure(PARENT_UNAVAILABLE, "子机由父状态停止", current())
	if _busy:
		return _failure(STATE_ERROR, "执行回调期间不能停止", current())
	if not is_running():
		return GmgfResult.success(null)
	_busy = true
	var checkpoint: Dictionary = _queue_sizes()
	var result: GmgfResult = _stop()
	if not result.ok:
		_trim_queues(checkpoint)
	_busy = false
	return result


func _stop() -> GmgfResult:
	var state: GmgfState = _states[_active_id]
	var result: GmgfResult = _exit(state, _active_id, _child_snapshot())
	if result.ok:
		_active_id = &""
		_active_context = null
		_pending.clear()
		_run_id = 0
		_parent_machine = null
		_parent_path = &""
	return result


func _find_transition(trigger: StringName) -> GmgfTransition:
	var selected: GmgfTransition
	for candidate: GmgfTransition in _transitions:
		if candidate.from_state != _active_id or candidate.trigger != trigger:
			continue
		if selected == null or candidate.priority > selected.priority:
			selected = candidate
	return selected


func _find_handler(trigger: StringName) -> GmgfStateMachine:
	var machine: GmgfStateMachine = self
	var child: GmgfStateMachine = machine._active_child()
	while child != null:
		machine = child
		child = machine._active_child()
	while machine != null:
		if machine._find_transition(trigger) != null:
			return machine
		machine = machine._parent()
	return null


func _run_transition_callbacks(t: GmgfTransition, context: Variant) -> GmgfResult:
	if not t.guard.is_null():
		var guarded: GmgfResult = _check_entry(t.guard, context, "guard", _qualified(t.to_state))
		if not guarded.ok:
			return guarded
	var target: GmgfState = _states[t.to_state]
	var allowed: GmgfResult = _check_entry(target.can_enter, context, "can_enter", _qualified(t.to_state))
	if not allowed.ok:
		return allowed
	var checked: GmgfResult = _check_children(t.to_state)
	if not checked.ok:
		return checked

	var source: GmgfState = _states[t.from_state]
	var snapshot: Dictionary = {"child": _child_snapshot()}
	var exited: GmgfResult = _exit(source, t.from_state, snapshot["child"])
	if not exited.ok:
		return exited
	var entered: GmgfResult = _enter(target, context, "enter", t.to_state)
	if not entered.ok:
		var restored: GmgfResult = _enter(source, _active_context, "enter（恢复）", t.from_state, snapshot)
		entered.errors.append_array(restored.errors)
	return entered


func _enter(state: GmgfState, context: Variant, phase: String, id: StringName, restored: Dictionary = {}) -> GmgfResult:
	if restored.is_empty():
		var checked: GmgfResult = _check_children(id)
		if not checked.ok:
			return checked
	var path: StringName = _qualified(id)
	state._entered = true
	_entering_token = issue_token()
	var result: GmgfResult = _invoke(state.enter, [context], phase, path)
	var token: int = _entering_token
	_entering_token = 0
	if not result.ok:
		var cleaned: GmgfResult = _invoke(state.exit, [], "exit（失败进入清理）", path)
		result.errors.append_array(cleaned.errors)
		state._entered = false
		return result
	if restored.is_empty():
		result.errors.append_array(_start_child(state, id, state._initial_child, context).errors)
	else:
		result.errors.append_array(_restore_child(state, id, restored["child"]).errors)
	_active_token = token
	return result


func _exit(state: GmgfState, id: StringName, snapshot: Dictionary) -> GmgfResult:
	var child: GmgfStateMachine = _active_child()
	if child != null:
		var stopped: GmgfResult = child._stop()
		if not stopped.ok:
			return stopped
	# 即使退出失败而保留当前状态，退出前的异步任务也不可恢复写入。
	_active_token = 0
	var result: GmgfResult = _invoke(state.exit, [], "exit", _qualified(id))
	if result.ok:
		state._entered = false
	else:
		result.errors.append_array(_restore_child(state, id, snapshot).errors)
	return result


func _bind_parent(state: GmgfState, initial: StringName) -> GmgfResult:
	if _parent_state != null or _has_parallel_owner() or _busy or is_running():
		return _failure(CHILD_ALREADY_RUNNING, "子机已挂接或正在运行", initial)
	if _contains(state):
		return _failure(STATE_ERROR, "子机挂接会形成环", initial)
	_parent_state = weakref(state)
	return GmgfResult.success(null)


func _bind_parallel(owner: RefCounted) -> bool:
	if _parent_state != null or _has_parallel_owner() or _busy:
		return false
	_parallel_owner = weakref(owner)
	return true


func _has_parallel_owner() -> bool:
	return _parallel_owner != null and _parallel_owner.get_ref() != null


func _contains(node: RefCounted) -> bool:
	if self == node:
		return true
	for state: GmgfState in _states.values():
		if state == node:
			return true
		var child: GmgfStateMachine = state.child_machine()
		if child != null and child._contains(node):
			return true
	return false


func _check_children(id: StringName, path: StringName = &"") -> GmgfResult:
	var state: GmgfState = _states[id]
	var child: GmgfStateMachine = state.child_machine()
	if child == null:
		return GmgfResult.success(null)
	if path.is_empty():
		path = _qualified(id)
	if child._parent() != null and child._parent() != self:
		return _failure(CHILD_ALREADY_RUNNING, "子机正在另一父状态下运行", path)
	var initial: StringName = state._initial_child
	if initial.is_empty() or not child._states.has(initial):
		return _failure(UNKNOWN_CHILD, "子机初始状态未登记：%s" % initial, path)
	return child._check_children(initial, _join_path(path, initial))


func _start_child(state: GmgfState, id: StringName, initial: StringName, context: Variant,
		restored: Dictionary = {}) -> GmgfResult:
	var child: GmgfStateMachine = state.child_machine()
	if child == null:
		return GmgfResult.success(null)
	if child._parent_machine != null:
		return _failure(CHILD_ALREADY_RUNNING, "子机已启动", _qualified(id))
	var checkpoint: Dictionary = _queue_sizes()
	child._parent_machine = weakref(self)
	child._parent_path = _qualified(id)
	var result: GmgfResult = child._start(initial, context, restored)
	if not result.ok:
		child._parent_machine = null
		child._parent_path = &""
		_trim_queues(checkpoint)
	return result


func _restore_child(state: GmgfState, id: StringName, snapshot: Dictionary) -> GmgfResult:
	if snapshot.is_empty():
		return GmgfResult.success(null)
	return _start_child(state, id, snapshot["id"], snapshot["context"], snapshot)


func _child_snapshot() -> Dictionary:
	var child: GmgfStateMachine = _active_child()
	if child == null:
		return {}
	return {
		"id": child._active_id,
		"context": child._active_context,
		"pending": child._pending.duplicate(),
		"run_id": child._run_id,
		"child": child._child_snapshot(),
	}


func _active_child() -> GmgfStateMachine:
	if not is_running():
		return null
	var child: GmgfStateMachine = _states[_active_id].child_machine()
	if child != null and child._parent() == self and child.is_running():
		return child
	return null


func _parent() -> GmgfStateMachine:
	return _parent_machine.get_ref() as GmgfStateMachine if _parent_machine != null else null


func _root() -> GmgfStateMachine:
	var root: GmgfStateMachine = self
	var ancestor: GmgfStateMachine = root._parent()
	while ancestor != null:
		root = ancestor
		ancestor = root._parent()
	return root


func _depth() -> int:
	var depth: int = 0
	var ancestor: GmgfStateMachine = _parent()
	while ancestor != null:
		depth += 1
		ancestor = ancestor._parent()
	return depth


func _uses_paths() -> bool:
	if _parent_state != null or _has_parallel_owner():
		return true
	for state: GmgfState in _states.values():
		if state.child_machine() != null:
			return true
	return false


func _qualified(id: StringName) -> StringName:
	return _join_path(_parent_path, id)


static func _join_path(prefix: StringName, id: StringName) -> StringName:
	return id if prefix.is_empty() else StringName("%s.%s" % [prefix, id])


func _remember(record: Dictionary) -> void:
	_history.append(record.duplicate())
	if _history.size() > _MAX_HISTORY:
		_history.pop_front()
	var parent: GmgfStateMachine = _parent()
	if parent != null:
		parent._remember(record)


func _queue_sizes() -> Dictionary:
	var sizes: Dictionary = {}
	var machine: GmgfStateMachine = self
	while machine != null:
		sizes[machine] = machine._pending.size()
		machine = machine._active_child()
	# 子机进入期间，祖先可能仍在进入，尚未出现在已提交的活动分支上。
	machine = _parent()
	while machine != null:
		sizes[machine] = machine._pending.size()
		machine = machine._parent()
	return sizes


static func _trim_queues(sizes: Dictionary) -> void:
	for machine: GmgfStateMachine in sizes:
		if machine._pending.size() > sizes[machine]:
			machine._pending.resize(sizes[machine])


func _check_entry(callback: Callable, context: Variant, phase: String, id: StringName) -> GmgfResult:
	var outcome: GmgfResult = _invoke(callback, [context], phase, id)
	if not outcome.ok:
		return outcome
	if not outcome.value is bool:
		return _failure(STATE_ERROR, "%s 回调须返回 bool" % phase, id)
	if not outcome.value:
		return _failure(GUARD_REJECTED, "%s 拒绝进入" % phase, id)
	return outcome


func _invoke(callback: Callable, arguments: Array, phase: String, id: StringName) -> GmgfResult:
	if not callback.is_valid():
		return _failure(STATE_ERROR, "%s 回调不可调用" % phase, id)
	# void 回调发生脚本错误时也可能返回 null，须从调用边界外侦测。
	var monitor: CallbackErrorMonitor = CallbackErrorMonitor.new()
	OS.add_logger(monitor)
	var value: Variant = callback.callv(arguments)
	OS.remove_logger(monitor)
	if monitor.failed:
		return _failure(STATE_ERROR, "%s 回调发生引擎或脚本错误" % phase, id)
	return GmgfResult.success(value)


func _step_branch(delta: float, physics: bool, errors: Array[GmgfDiagnostic]) -> void:
	var checkpoint: Dictionary = _queue_sizes()
	var state: GmgfState = _states[_active_id]
	var callback: Callable = state.physics_update if physics else state.update
	var phase: String = "physics_update" if physics else "update"
	var outcome: GmgfResult = _invoke(callback, [delta], phase, _qualified(_active_id))
	if not outcome.ok:
		_trim_queues(checkpoint)
		errors.append_array(outcome.errors)
	_report(outcome)
	var child: GmgfStateMachine = _active_child()
	if child != null:
		child._step_branch(delta, physics, errors)


func _report(result: GmgfResult) -> void:
	for diagnostic: GmgfDiagnostic in result.errors:
		push_warning("%s [%s] %s" % [diagnostic.code, diagnostic.subject, diagnostic.message])


static func _failure(code: StringName, message: String, id: StringName) -> GmgfResult:
	return GmgfResult.failure(code, message, [GmgfDiagnostic.new(code, message, id)])
