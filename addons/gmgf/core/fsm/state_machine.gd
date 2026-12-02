class_name GmgfStateMachine
extends RefCounted
## 由调用方持有并驱动的普通状态机，按转换表统一消化请求。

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
## 同一实例最多保留的待处理请求数。
const MAX_PENDING: int = 8

const _MAX_HISTORY: int = 32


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
var _active_id: StringName = &""
var _active_context: Variant
var _last_token: int = 0
var _active_token: int = 0
var _entering_token: int = 0
var _busy: bool = false


## 登记给定 ID 的状态实例。空输入或重复 ID 保留现有登记。
func add_state(id: StringName, state: GmgfState) -> GmgfResult:
	if _busy:
		return _failure(STATE_ERROR, "执行回调期间不能登记状态", id)
	if id.is_empty() or state == null:
		return _failure(NO_STATE, "登记需要非空 ID 和有效状态实例", id)
	if _states.has(id):
		return _failure(DUPLICATE_STATE, "状态 ID 已登记", id)
	_states[id] = state
	return GmgfResult.success(null)


## 校验引用及唯一性并复制定义，自转换需要显式允许。
func add_transition(t: GmgfTransition, allow_self: bool = false) -> GmgfResult:
	if _busy:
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


## 通过 can_enter 后进入初始状态，回调全部成功后才发布当前状态。
func start(initial: StringName, context: Variant = null) -> GmgfResult:
	if _busy or is_running():
		return _failure(STATE_ERROR, "状态机已启动或正在执行回调", initial)
	if _states.is_empty():
		return _failure(NO_STATE, "启动前须登记状态", initial)
	if not _states.has(initial):
		return _failure(UNKNOWN_STATE, "初始状态未登记", initial)

	_busy = true
	var state: GmgfState = _states[initial]
	var result: GmgfResult = _check_entry(state.can_enter, context, "can_enter", initial)
	if result.ok:
		result = _enter(state, context, "enter", initial)
		if not result.ok:
			var cleaned: GmgfResult = _invoke(state.exit, [], "exit（失败进入清理）", initial)
			result.errors.append_array(cleaned.errors)
	if result.ok:
		_active_id = initial
		_active_context = context
	else:
		_pending.clear()
	_busy = false
	return result


## 只向队尾加入请求。匹配及所有回调发生在消化队列时。
func request(trigger: StringName, context: Variant = null) -> GmgfResult:
	# 启动回调也可请求后续转换，启动失败时由 start 清空。
	if not is_running() and not _busy:
		return _failure(NOT_RUNNING, "状态机尚未运行", current())
	if _pending.size() >= MAX_PENDING:
		return _failure(QUEUE_FULL, "待处理请求已达上限 %d" % MAX_PENDING, trigger)
	_pending.append({"trigger": trigger, "context": context})
	return GmgfResult.success(null)


## 消化调用开始时的请求，按当前可匹配的优先级降序及到达顺序处理。
## 返回已提交的转换数组。若有失败，code 为首个失败码，errors 保留全部诊断。
func flush() -> GmgfResult:
	var records: Array[Dictionary] = []
	if _busy:
		var rejected: GmgfResult = _failure(STATE_ERROR, "执行回调期间不能消化队列", current())
		rejected.value = records
		return rejected

	_busy = true
	var batch: GmgfResult = GmgfResult.success(records)
	for remaining: int in range(_pending.size(), 0, -1):
		var index: int = 0
		var selected: GmgfTransition
		for candidate_index: int in range(remaining):
			var candidate: GmgfTransition = _find_transition(_pending[candidate_index]["trigger"])
			if candidate != null and (selected == null or candidate.priority > selected.priority):
				selected = candidate
				index = candidate_index

		var pending: Dictionary = _pending.pop_at(index)
		var pending_count: int = _pending.size()
		var outcome: GmgfResult
		if selected == null:
			outcome = _failure(NO_MATCHING_TRANSITION, "状态 %s 无此触发器" % current(), pending["trigger"])
		else:
			var record: Dictionary = selected.materialize(pending["context"])
			outcome = _run_transition_callbacks(selected, record["context"])
			if outcome.ok:
				_active_id = selected.to_state
				_active_context = record["context"]
				records.append(record)
				_history.append(record.duplicate())
				if _history.size() > _MAX_HISTORY:
					_history.pop_front()
		if not outcome.ok:
			_pending.resize(pending_count)
			if batch.ok:
				batch.ok = false
				batch.code = outcome.code
				batch.message = outcome.message
			batch.errors.append_array(outcome.errors)
	_busy = false
	return batch


## 先消化队列，再更新当前状态。隐式消化及更新失败写入引擎日志。
func tick(delta: float) -> void:
	if _busy or not is_running():
		return
	_report(flush())
	var state: GmgfState = _states[_active_id]
	_step(state.update, delta, "update")


## 转发物理更新，待处理请求由 flush 或 tick 消化。
func physics_tick(delta: float) -> void:
	if _busy or not is_running():
		return
	var state: GmgfState = _states[_active_id]
	_step(state.physics_update, delta, "physics_update")


## 读取最后一次已提交的当前状态，停止时为空。
func current() -> StringName:
	return _active_id


## 查询是否已成功启动且尚未停止。
func is_running() -> bool:
	return not _active_id.is_empty()


## 从本实例的单调序列签发新值。只有状态机提交的进入 token 可以通过校验。
func issue_token() -> int:
	_last_token += 1
	return _last_token



## 只有当前已提交且尚未退出的进入 token 有效。
func is_token_valid(token: int) -> bool:
	return token != 0 and token == _active_token



## 读取当前进入的 token。enter 内可先捕获待提交值，停机时返回 0。
func active_token() -> int:
	if _entering_token != 0:
		return _entering_token
	return _active_token



## 按提交顺序复制最近 32 条成功转换的字典，上下文保留原引用。
func history() -> Array:
	var records: Array[Dictionary] = []
	for record: Dictionary in _history:
		records.append(record.duplicate())
	return records


## 退出当前状态。成功后清除待处理请求，保留登记及历史。
func stop() -> GmgfResult:
	if _busy:
		return _failure(STATE_ERROR, "执行回调期间不能停止", current())
	if not is_running():
		return GmgfResult.success(null)
	_busy = true
	var pending_count: int = _pending.size()
	var state: GmgfState = _states[_active_id]
	var result: GmgfResult = _exit(state, _active_id)
	if result.ok:
		_active_id = &""
		_active_context = null
		_pending.clear()
	else:
		_pending.resize(pending_count)
	_busy = false
	return result


func _find_transition(trigger: StringName) -> GmgfTransition:
	var selected: GmgfTransition
	for candidate: GmgfTransition in _transitions:
		if candidate.from_state != _active_id or candidate.trigger != trigger:
			continue
		if selected == null or candidate.priority > selected.priority:
			selected = candidate
	return selected


func _run_transition_callbacks(t: GmgfTransition, context: Variant) -> GmgfResult:
	if not t.guard.is_null():
		var guarded: GmgfResult = _check_entry(t.guard, context, "guard", t.to_state)
		if not guarded.ok:
			return guarded
	var target: GmgfState = _states[t.to_state]
	var allowed: GmgfResult = _check_entry(target.can_enter, context, "can_enter", t.to_state)
	if not allowed.ok:
		return allowed

	var source: GmgfState = _states[t.from_state]
	var exited: GmgfResult = _exit(source, t.from_state)
	if not exited.ok:
		return exited
	var entered: GmgfResult = _enter(target, context, "enter", t.to_state)
	if not entered.ok:
		# 失败的目标可能已经取得资源，来源也已经执行过退出。
		var cleaned: GmgfResult = _invoke(target.exit, [], "exit（失败进入清理）", t.to_state)
		var restored: GmgfResult = _enter(source, _active_context, "enter（恢复）", t.from_state)
		entered.errors.append_array(cleaned.errors)
		entered.errors.append_array(restored.errors)
	return entered


func _enter(state: GmgfState, context: Variant, phase: String, id: StringName) -> GmgfResult:
	_entering_token = issue_token()
	var result: GmgfResult = _invoke(state.enter, [context], phase, id)
	if result.ok:
		_active_token = _entering_token
	_entering_token = 0
	return result


func _exit(state: GmgfState, id: StringName) -> GmgfResult:
	# 即使退出失败而保留当前状态，退出前的异步任务也不可恢复写入。
	_active_token = 0
	return _invoke(state.exit, [], "exit", id)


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


func _step(callback: Callable, delta: float, phase: String) -> void:
	_busy = true
	var pending_count: int = _pending.size()
	var outcome: GmgfResult = _invoke(callback, [delta], phase, _active_id)
	if not outcome.ok:
		_pending.resize(pending_count)
	_busy = false
	_report(outcome)


func _report(result: GmgfResult) -> void:
	for diagnostic: GmgfDiagnostic in result.errors:
		push_warning("%s [%s] %s" % [diagnostic.code, diagnostic.subject, diagnostic.message])


func _failure(code: StringName, message: String, id: StringName) -> GmgfResult:
	return GmgfResult.failure(code, message, [GmgfDiagnostic.new(code, message, id)])
