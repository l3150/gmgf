class_name GmgfActionRunner
extends RefCounted
## 同步执行器骨架（SPEC V1.0 §1–§6、§8）。F068 的明确边界：
## - 执行深度 0（根）与深度 1（直接子）；深度 2 及其以下返回
##   failed/max_depth_exceeded（动作级失败），**不递归到更深层**；
## - 子动作一律经 `GmgfAction.expand()` 取得（§5.3），子类覆写 expand() 时以覆写结果为准；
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
const ABANDONED_CODE: StringName = &"abandoned"     # §14 取消族：放弃时正在执行的动作
const CANCELLED_CODE: StringName = &"cancelled"     # §14 取消族：放弃后未执行的动作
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
## 以免调用方忽略返回值后按 CONTINUE 静默继续。粘滞状态下再传 continue 亦返回
## UNSUPPORTED_POLICY，避免「返回成功码却仍拒绝」的自相矛盾。
func set_policy(policy_value: StringName) -> StringName:
	if _policy_unsupported:
		return UNSUPPORTED_POLICY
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
## 返回的数组是副本（浅拷贝）：数组本身可安全持有，但**元素是与 Runner 内部共享的 Outcome 引用**。
## V1 只读约定（EL-009 D6）：调用者不得修改任何元素（含其 meta）。
func outcomes() -> Array:
	return _outcomes.duplicate()


## Outcome 的字典快照（逐条 to_dict）。
## 边界（EL-009 D6 补记 + 第六轮 R6-3）：只有 meta 是深拷贝；`value` 原样引用——
## 结果值若是引用类型（Dictionary/Array/对象），快照里的 value 仍与 Runner 内部同一对象，
## 需要独立副本时由调用方自行深拷贝，本方法不承诺值级隔离。
func outcome_dicts() -> Array:
	var snapshot: Array = []
	for outcome: GmgfActionOutcome in _outcomes:
		snapshot.append(outcome.to_dict())
	return snapshot


## 同一 id 的出现次数（执行 + 被跳过 / 被深度拒绝）。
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

	# 先占住生命周期再取子：expand() 可被子类覆写，若它在内部再次调用 begin()，
	# 必须看到 RUNNING 而被重入拒绝（否则一次 begin 会跑两批）。
	_state = State.RUNNING
	# 根部直接子项（深度 1）严格校验：整批拒绝、0 次执行（§5.3、§14 child_failed）。
	# 拒绝不消耗一次性生命周期，故校验失败时回到 IDLE。
	var children: Array = root.expand()
	for index: int in children.size():
		if not (children[index] is GmgfAction):
			# 只回退「仍为 RUNNING」的状态：expand() 内可能已 abandon()，
			# 此时 ABANDONED 必须保留（放弃是既成事实，不得被校验失败静默撤销）。
			if _state == State.RUNNING:
				_state = State.IDLE
			return [_rejection(INVALID_INPUT, "invalid_child:%d" % index)]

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
	# 深度判定先于身份登记：被深度拒绝的节点不占用 id、不进 order_log（§5.6）。
	if depth > max_depth():
		batch.append(GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.FAILED, null,
			MAX_DEPTH_EXCEEDED, {"depth": depth, "limit": max_depth()}, parent_id_value,
		))
		return
	_seen[action_id_value] = true
	if _state == State.ABANDONED:
		# 放弃后到达的动作：以取消族表达「未执行」，不并入失败（§8 五态不可合并）。
		batch.append(GmgfActionOutcome.make(
			action_id_value, action.kind, GmgfActionOutcome.Status.SKIPPED, null,
			CANCELLED_CODE, {"abandoned_batch": true, "reason": String(ABANDONED_CODE)},
			parent_id_value,
		))
		return
	_order.append(action_id_value)
	batch.append(_execute(action, parent_id_value))
	for child: Variant in action.expand():
		if child is GmgfAction:
			var child_action: GmgfAction = child
			_visit(child_action, depth + 1, action_id_value, batch)
		else:
			# 非法子项不静默丢弃：给出可读结论，其余动作按 CONTINUE 继续（§14 纪律）。
			batch.append(GmgfActionOutcome.make(
				0, &"", GmgfActionOutcome.Status.FAILED, null, INVALID_INPUT,
				{"reason": "invalid_child", "parent_id": action_id_value}, action_id_value,
			))


func _execute(action: GmgfAction, parent_id_value: int) -> GmgfActionOutcome:
	var declared: Dictionary = action.declared_error()
	if bool(declared["present"]):
		if bool(declared["malformed"]):
			return GmgfActionOutcome.make(
				action.action_id, action.kind, GmgfActionOutcome.Status.FAILED, null,
				INVALID_INPUT,
				{"reason": "malformed_declared_error", "raw": str(declared["raw"])},
				parent_id_value,
			)
		return GmgfActionOutcome.make(
			action.action_id, action.kind, GmgfActionOutcome.Status.FAILED, null,
			declared["code"], {}, parent_id_value,
		)
	if action.hook_malformed():
		return GmgfActionOutcome.make(
			action.action_id, action.kind, GmgfActionOutcome.Status.FAILED, null,
			INVALID_INPUT, {"reason": "hook_not_callable"}, parent_id_value,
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
		if data.has("error"):
			var runtime_error: Variant = data["error"]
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
			if runtime_error == null or runtime_error is String or runtime_error is StringName:
				# error 为空串/空 StringName/null：与 action.declared_error() 同口径，视为「无错误」。
				return GmgfActionOutcome.make(
					action.action_id, action.kind, GmgfActionOutcome.Status.OK,
					data.get("value", null), &"", {"empty_runtime_error": true}, parent_id_value,
				)
			# 有失败意图但不是字符串错误码：fail-closed，绝不落回 ok。
			return GmgfActionOutcome.make(
				action.action_id, action.kind, GmgfActionOutcome.Status.FAILED, null,
				INVALID_INPUT,
				{"reason": "malformed_runtime_error", "raw": str(runtime_error)},
				parent_id_value,
			)
	return GmgfActionOutcome.make(
		action.action_id, action.kind, GmgfActionOutcome.Status.OK, raw, &"", {}, parent_id_value,
	)


func _rejection(code: StringName, reason: String) -> GmgfActionOutcome:
	return GmgfActionOutcome.make(
		0, &"", GmgfActionOutcome.Status.FAILED, null, code,
		{"batch_rejection": String(code), "reason": reason}, 0,
	)
