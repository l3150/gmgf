class_name GmgfActionRunner
extends RefCounted
## 同步执行器骨架（SPEC V1.0 §1–§6、§8）。F068 的明确边界：
## - 执行深度 0（根）与深度 1（直接子）；深度 2 及其以下返回
##   failed/max_depth_exceeded（动作级失败），**不递归、不栈溢出**；
## - 前序遍历的多层实现、环检测、可配置深度（默认 64）由 F069 承接；
## - 拦截链（transforms/vetoes）由 F070、Recorder 由 F071、异步与泵由 F072 承接。
## 执行权唯一：外部只能通过 begin() 触发；Runner 不反向调用任何泵、不 await。


enum State { IDLE, RUNNING, FINISHED, ABANDONED }

const MAX_DEPTH: int = 1                  # F068 骨架深度；F069 提供 set_max_depth(默认 64)
const POLICY_CONTINUE: StringName = &"continue"

const RUNNER_CONSUMED: StringName = &"runner_consumed"
const REENTRANT_RUN: StringName = &"reentrant_run"
const RUNNER_ABANDONED: StringName = &"runner_abandoned"
const UNSUPPORTED_POLICY: StringName = &"unsupported_policy"
const DUPLICATE_ACTION_ID: StringName = &"duplicate_action_id"
const MAX_DEPTH_EXCEEDED: StringName = &"max_depth_exceeded"
const ABANDONED_CODE: StringName = &"abandoned"   # §14 取消族的动作级码
const INVALID_INPUT: StringName = &"child_failed"   # §14 既有码；细分原因写 meta.reason

var _state: int = State.IDLE
var _context: GmgfActionContext
var _policy: StringName = POLICY_CONTINUE
var _policy_unsupported: bool = false
var _order: Array[int] = []
var _outcomes: Array = []
var _attempts: Dictionary = {}
var _seen: Dictionary = {}


func _init(context_value: GmgfActionContext = null) -> void:
	_context = context_value if context_value != null else GmgfActionContext.new()


func state_id() -> int:
	return _state


func is_running() -> bool:
	return _state == State.RUNNING


func context() -> GmgfActionContext:
	return _context


func policy() -> StringName:
	return _policy


func max_depth() -> int:
	return MAX_DEPTH


## V1 只支持 CONTINUE；其余为 V2 策略，显式拒绝且不改变策略（SPEC §6.2）。
## 拒绝是粘滞的：一旦请求过 V2 策略，本 Runner 不再启动任何批次（要求新建 Runner），
## 以免调用方忽略返回值后按 CONTINUE 静默继续。
func set_policy(policy_value: StringName) -> StringName:
	if policy_value == POLICY_CONTINUE:
		return &""
	_policy_unsupported = true
	return UNSUPPORTED_POLICY


## 泵僵死/宿主放弃的唯一出口（SPEC §3、§11.4）：只有 RUNNING 可放弃。
func abandon() -> bool:
	if _state != State.RUNNING:
		return false
	_state = State.ABANDONED
	return true


## 实际执行过的 action_id 顺序（id 只出现一次；§1.6 的 order_log）。
func order_log() -> Array[int]:
	return _order.duplicate()


## 已产生的动作结果（批量级拒绝不入账）。
func outcomes() -> Array:
	return _outcomes.duplicate()


## 同一 id 的出现次数（执行 + 被跳过/被深度拒绝）。
func execution_count(action_id_value: int) -> int:
	return int(_attempts.get(action_id_value, 0))


## 批次入口。批量级拒绝只返回单条 Outcome，不改变 order_log / outcomes / 生命周期。
func begin(root: GmgfAction) -> Array:
	if _state == State.RUNNING:
		return [_rejection(REENTRANT_RUN, "batch_running")]
	if _state == State.FINISHED:
		return [_rejection(RUNNER_CONSUMED, "batch_finished")]
	if _state == State.ABANDONED:
		return [_rejection(RUNNER_ABANDONED, "batch_abandoned")]
	if _policy_unsupported:
		return [_rejection(UNSUPPORTED_POLICY, "v2_policy_rejected")]
	if root == null:
		return [_rejection(INVALID_INPUT, "invalid_root")]
	for index: int in root.children.size():
		var child: Variant = root.children[index]
		if not (child is GmgfAction):
			return [_rejection(INVALID_INPUT, "invalid_child:%d" % index)]

	_state = State.RUNNING
	var batch: Array = []
	_visit(root, 0, 0, batch)
	if _state == State.RUNNING:
		_state = State.FINISHED
	_outcomes.append_array(batch)
	return batch


func _visit(action: GmgfAction, depth: int, parent_id_value: int, batch: Array) -> void:
	var action_id_value: int = action.action_id
	_attempts[action_id_value] = int(_attempts.get(action_id_value, 0)) + 1
	if _seen.has(action_id_value):
		batch.append(GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.SKIPPED, null,
			DUPLICATE_ACTION_ID, {"attempt": int(_attempts[action_id_value])}, parent_id_value,
		))
		return
	_seen[action_id_value] = true
	if depth > MAX_DEPTH:
		batch.append(GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.FAILED, null,
			MAX_DEPTH_EXCEEDED, {"depth": depth, "limit": MAX_DEPTH}, parent_id_value,
		))
		return
	if _state == State.ABANDONED:
		batch.append(GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.FAILED, null,
			ABANDONED_CODE, {"abandoned_batch": true}, parent_id_value,
		))
		return
	_order.append(action_id_value)
	batch.append(_execute(action, parent_id_value))
	for child: Variant in action.children:
		if child is GmgfAction:
			var child_action: GmgfAction = child
			_visit(child_action, depth + 1, action_id_value, batch)


func _execute(action: GmgfAction, parent_id_value: int) -> GmgfActionOutcome:
	var declared: StringName = action.error_code()
	if declared != &"":
		return GmgfActionOutcome.make(
			action.action_id, action.kind, GmgfActionOutcome.Status.FAILED, null,
			declared, {}, parent_id_value,
		)
	var raw: Variant = action.execute(_context)
	if raw is GmgfActionOutcome:
		var produced: GmgfActionOutcome = raw
		return GmgfActionOutcome.make(
			action.action_id, action.kind, produced.status, produced.value,
			produced.error, produced.meta.merged({"from_execute": true}, true), parent_id_value,
		)
	if raw is Dictionary:
		var data: Dictionary = raw
		var runtime_error: Variant = data.get("error", &"")
		var code: StringName = &""
		if runtime_error is StringName:
			code = runtime_error
		elif runtime_error is String:
			code = StringName(runtime_error)
		if code != &"":
			return GmgfActionOutcome.make(
				action.action_id, action.kind, GmgfActionOutcome.Status.FAILED, null,
				code, {"runtime_failure": true}, parent_id_value,
			)
	return GmgfActionOutcome.make(
		action.action_id, action.kind, GmgfActionOutcome.Status.OK, raw, &"", {}, parent_id_value,
	)


func _rejection(code: StringName, reason: String) -> GmgfActionOutcome:
	return GmgfActionOutcome.make(
		0, &"", GmgfActionOutcome.Status.FAILED, null, code,
		{"batch_rejection": String(code), "reason": reason}, 0,
	)
