class_name GmgfActionRunner
extends RefCounted
## 同步执行器（SPEC V1.0 §2/§3/§4）。F068 只实现「根 + 直接子」单层批次：
## 多层遍历、环检测、深度上限与失败传播属 F069，异步与泵属 F072。
## 执行权唯一：外部只能通过 begin() 触发执行；Runner 不从内部反向调用任何泵。


enum State { IDLE, RUNNING, FINISHED, ABANDONED }

const DEFAULT_MAX_DEPTH: int = 64

const RUNNER_CONSUMED: StringName = &"runner_consumed"
const REENTRANT_RUN: StringName = &"reentrant_run"
const RUNNER_ABANDONED: StringName = &"runner_abandoned"
const DUPLICATE_ACTION_ID: StringName = &"duplicate_action_id"
const INVALID_ROOT: StringName = &"invalid_root"

var _state: int = State.IDLE
var _context: GmgfActionContext
var _order: Array[int] = []
var _outcomes: Array = []
var _attempts: Dictionary = {}
var _seen: Dictionary = {}


func _init(context_value: GmgfActionContext = null) -> void:
	_context = context_value if context_value != null else GmgfActionContext.new()


func state_id() -> int:
	return _state


func context() -> GmgfActionContext:
	return _context


## 实际执行过的 action_id 顺序（id 只出现一次，对应 §1.6）。
func order_log() -> Array[StringName]:
	var log: Array[StringName] = []
	for action_id_value: int in _order:
		log.append(StringName(str(action_id_value)))
	return log


func order_ids() -> Array[int]:
	return _order.duplicate()


## 已产生的结果（批量级拒绝不入账，见 begin 注释）。
func outcomes() -> Array:
	return _outcomes.duplicate()


## 同一 id 的出现次数（执行 + 被跳过）。
func execution_count(action_id_value: int) -> int:
	return int(_attempts.get(action_id_value, 0))


## 批次入口：返回本批结果。批量级拒绝只返回单条 Outcome，不改变 order_log / outcomes。
func begin(root: GmgfAction) -> Array:
	if _state == State.RUNNING:
		return [_rejection(REENTRANT_RUN)]
	if _state == State.FINISHED:
		return [_rejection(RUNNER_CONSUMED)]
	if _state == State.ABANDONED:
		return [_rejection(RUNNER_ABANDONED)]
	if root == null:
		# 未执行任何动作，不消耗生命周期：拒绝即可，Runner 仍可接收合法根。
		return [_rejection(INVALID_ROOT)]

	_state = State.RUNNING
	var batch: Array = []
	_visit(root, batch)
	_state = State.FINISHED
	_outcomes.append_array(batch)
	return batch


func _visit(action: GmgfAction, batch: Array) -> void:
	var action_id_value: int = action.action_id
	_attempts[action_id_value] = int(_attempts.get(action_id_value, 0)) + 1
	if _seen.has(action_id_value):
		batch.append(GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.SKIPPED, null,
			DUPLICATE_ACTION_ID, {"attempt": int(_attempts[action_id_value])},
		))
		return
	_seen[action_id_value] = true
	_order.append(action_id_value)
	var error: StringName = action.error_code()
	var outcome: GmgfActionOutcome
	if error == &"":
		outcome = GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.OK,
			action.execute(_context), &"", {},
		)
	else:
		outcome = GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.FAILED, null, error, {},
		)
	batch.append(outcome)
	for child: Variant in action.expand():
		if child is GmgfAction:
			var child_action: GmgfAction = child
			_visit(child_action, batch)


func _rejection(code: StringName) -> GmgfActionOutcome:
	return GmgfActionOutcome.make(0, &"", GmgfActionOutcome.Status.FAILED, null, code, {})
