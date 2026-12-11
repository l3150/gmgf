extends RefCounted
## F068 套件 A：值类型与身份、生命周期（含放弃）、策略拒绝、批次级拒绝、
## Outcome 五态与不变量、Context 无全局状态、深度骨架边界。
## 覆盖 SPEC V1.0 §1.3 / §1.5 / §1.6 / §2 / §3 / §5.6 / §6.2 / §8。


## 覆写 expand() 的动作：Runner 必须以覆写结果为准（SPEC §5.3）。
class FanoutAction:
	extends GmgfAction
	var extra: Array = []

	func _init(id_value: int, kids: Array, extra_kids: Array) -> void:
		super(id_value, &"fanout", {}, kids)
		extra = extra_kids

	func expand() -> Array:
		return children + extra


## expand() 覆写内部再次调用同一 Runner：必须被重入拒绝，不得跑出第二批。
class ReenteringAction:
	extends GmgfAction
	var runner_ref: GmgfActionRunner = null
	var inner: Array = []

	func _init(id_value: int) -> void:
		super(id_value, &"reentrant", {}, [])

	func expand() -> Array:
		if runner_ref != null and inner.is_empty():
			inner = runner_ref.begin(GmgfAction.new(999, &"inner", {"result": 1}, []))
		return children


## expand() 内调用 abandon() 后返回非法子项：ABANDONED 必须保留，不得被校验失败回退成 IDLE。
class AbandonInExpandAction:
	extends GmgfAction
	var runner_ref: GmgfActionRunner = null
	var abandoned_in_expand: bool = false

	func _init(id_value: int) -> void:
		super(id_value, &"abandon_in_expand", {}, ["not-an-action"])

	func expand() -> Array:
		if runner_ref != null:
			abandoned_in_expand = runner_ref.abandon()
		return children


static func run(record: Callable) -> void:
	_check_value_type(record)
	_check_identity_and_duplicate(record)
	_check_lifecycle(record)
	_check_abandon(record)
	_check_policy(record)
	_check_rejection(record)
	_check_runtime_failure(record)
	_check_outcome_states(record)
	_check_context(record)
	_check_malformed_and_boundaries(record)


static func _check_value_type(record: Callable) -> void:
	var leaf: GmgfAction = GmgfAction.new(9, &"leaf", {"result": 5}, [])
	var branch: GmgfAction = GmgfAction.new(8, &"branch", {}, [leaf])
	var root: GmgfAction = GmgfAction.new(7, &"hit", {"result": 11}, [branch])
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var batch: Array = runner.begin(root)
	var first: GmgfActionOutcome = batch[0]
	record.call(root.action_id == 7 and root.kind == &"hit" and root.expand().size() == 1,
		"F068-A1 构造值原样保留 id=%d kind=%s children=%d" % [
			root.action_id, root.kind, root.expand().size()])
	record.call(runner.order_log() == [7, 8],
		"F068-A1 Runner 不改写 id，执行序 order=%s" % [runner.order_log()])
	record.call(first.value == 11 and first.is_ok(),
		"F068-A1 payload.result 作为结果值 value=%s" % [first.value])
	var child_outcome: GmgfActionOutcome = batch[1]
	record.call(child_outcome.parent_id == 7,
		"F068-A1 子动作 Outcome 的 parent_id=%d" % child_outcome.parent_id)
	var deep: GmgfActionOutcome = batch[2]
	record.call(deep.status == GmgfActionOutcome.Status.FAILED
		and deep.error == GmgfActionRunner.MAX_DEPTH_EXCEEDED,
		"F068-D1 深度 2 节点未执行 status=%s error=%s" % [deep.status_name(), deep.error])
	record.call(int(deep.meta.get("depth", -1)) == 2 and int(deep.meta.get("limit", -1)) == 1,
		"F068-D1 深度骨架 depth=%s limit=%s" % [deep.meta.get("depth"), deep.meta.get("limit")])


static func _check_identity_and_duplicate(record: Callable) -> void:
	var first_two: GmgfAction = GmgfAction.new(2, &"cast", {"result": &"a"}, [])
	var second_two: GmgfAction = GmgfAction.new(2, &"cast", {"result": &"b"}, [])
	var third: GmgfAction = GmgfAction.new(3, &"cast", {"result": &"c"}, [])
	var root: GmgfAction = GmgfAction.new(1, &"root", {}, [first_two, second_two, third])
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var batch: Array = runner.begin(root)
	var log: Array[int] = runner.order_log()
	record.call(log == [1, 2, 3], "F068-A2 前序执行且重复 id 只入账一次 order=%s" % [log])
	record.call(runner.execution_count(2) == 2,
		"F068-A2 execution_count(2)=%d（执行 + 跳过双计数）" % runner.execution_count(2))
	record.call(batch.size() == 4, "F068-A2 每个出现都产生 Outcome size=%d" % batch.size())
	var skipped: GmgfActionOutcome = batch[2]
	record.call(skipped.status == GmgfActionOutcome.Status.SKIPPED
		and skipped.error == GmgfActionRunner.DUPLICATE_ACTION_ID,
		"F068-A2 第二次出现 status=%s error=%s" % [skipped.status_name(), skipped.error])
	record.call(int(skipped.meta.get("attempt", 0)) == 2
		and skipped.parent_id == 1,
		"F068-A2 跳过条目 attempt=%s parent=%d" % [
			skipped.meta.get("attempt"), skipped.parent_id])
	var executed: GmgfActionOutcome = batch[1]
	record.call(executed.is_ok() and executed.value == &"a",
		"F068-A2 首次出现正常执行 value=%s" % [executed.value])
	record.call(runner.execution_count(1) == 1 and runner.execution_count(3) == 1,
		"F068-A2 唯一 id 各执行一次 root=%d third=%d" % [
			runner.execution_count(1), runner.execution_count(3)])


static func _check_lifecycle(record: Callable) -> void:
	var observed: Array = []
	var holder: Array = []
	var probe: GmgfAction = GmgfAction.new(5, &"probe", {}, [])
	probe.payload["on_execute"] = func(_action: GmgfAction, _context: GmgfActionContext) -> Variant:
		var runner: GmgfActionRunner = holder[0]
		observed.append(runner.state_id())
		return &"running"
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	holder.append(runner)
	record.call(runner.state_id() == GmgfActionRunner.State.IDLE and not runner.is_running(),
		"F068-A3 初始状态 IDLE state=%d" % runner.state_id())
	var batch: Array = runner.begin(probe)
	record.call(observed.size() == 1 and int(observed[0]) == GmgfActionRunner.State.RUNNING,
		"F068-A3 执行期间状态 RUNNING observed=%s" % [observed])
	record.call(runner.state_id() == GmgfActionRunner.State.FINISHED and not runner.is_running(),
		"F068-A3 批次结束状态 FINISHED state=%d" % runner.state_id())
	var order_before: Array[int] = runner.order_log()
	var outcomes_before: int = runner.outcomes().size()
	var again: Array = runner.begin(probe)
	record.call(again.size() == 1 and again[0].error == GmgfActionRunner.RUNNER_CONSUMED
		and again[0].status == GmgfActionOutcome.Status.FAILED,
		"F068-A3 再次 begin 返回单条 failed/runner_consumed error=%s" % again[0].error)
	record.call(str(again[0].meta.get("batch_rejection", "")) == "runner_consumed",
		"F068-A3 批次级拒绝带 meta.batch_rejection=%s" % again[0].meta.get("batch_rejection"))
	record.call(runner.order_log() == order_before,
		"F068-A3 被拒后 order_log 不变 order=%s" % [runner.order_log()])
	record.call(runner.outcomes().size() == outcomes_before,
		"F068-A3 被拒后 outcomes 不变 n=%d" % runner.outcomes().size())
	record.call(batch.size() == 1 and batch[0].is_ok(),
		"F068-A3 首次批次结果可读 status=%s" % batch[0].status_name())


static func _check_abandon(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	record.call(runner.abandon() == false and runner.state_id() == GmgfActionRunner.State.IDLE,
		"F068-A8 IDLE 不可放弃 abandon=%s" % runner.state_id())
	var holder: Array = []
	holder.append([runner])
	var inner_abandon: Array = []
	var target: GmgfAction = GmgfAction.new(6, &"to_abandon", {}, [])
	target.payload["on_execute"] = func(_action: GmgfAction, _context: GmgfActionContext) -> Variant:
		var ran: GmgfActionRunner = holder[0][0]
		inner_abandon.append(ran.abandon())
		return &"still_returns"
	runner.begin(target)
	record.call(inner_abandon.size() == 1 and inner_abandon[0] == true,
		"F068-A8 RUNNING 期间 abandon()=%s" % [inner_abandon])
	record.call(runner.state_id() == GmgfActionRunner.State.ABANDONED,
		"F068-A8 放弃后状态=ABANDONED state=%d" % runner.state_id())
	var after: Array = runner.begin(target)
	record.call(after.size() == 1 and after[0].error == GmgfActionRunner.RUNNER_ABANDONED,
		"F068-A8 放弃后再 begin error=%s" % after[0].error)
	record.call(runner.order_log() == [6],
		"F068-A8 放弃不撤销已执行记录 order=%s" % [runner.order_log()])
	record.call(runner.abandon() == false,
		"F068-A8 已放弃不可再次放弃")
	var mid_runner: GmgfActionRunner = GmgfActionRunner.new()
	var mid_holder: Array = [mid_runner]
	var sibling_a: GmgfAction = GmgfAction.new(61, &"a", {"result": 1}, [])
	var sibling_b: GmgfAction = GmgfAction.new(62, &"b", {"result": 2}, [])
	var stopper: GmgfAction = GmgfAction.new(60, &"stop", {}, [sibling_a, sibling_b])
	stopper.payload["on_execute"] = func(_a: GmgfAction, _c: GmgfActionContext) -> Variant:
		var ran: GmgfActionRunner = mid_holder[0]
		ran.abandon()
		return &"stopped"
	var mid_batch: Array = mid_runner.begin(stopper)
	record.call(mid_runner.state_id() == GmgfActionRunner.State.ABANDONED,
		"F068-A8 批次中放弃后状态不被覆盖为 FINISHED state=%d" % mid_runner.state_id())
	record.call(mid_runner.order_log() == [60],
		"F068-A8 放弃后不再执行兄弟动作 order=%s" % [mid_runner.order_log()])
	var abandoned_child: GmgfActionOutcome = mid_batch[1]
	record.call(mid_batch.size() == 3
		and abandoned_child.status == GmgfActionOutcome.Status.SKIPPED
		and abandoned_child.error == GmgfActionRunner.CANCELLED_CODE
		and abandoned_child.meta.get("abandoned_batch") == true,
		"F068-A8 未执行动作为 skipped/%s（取消≠失败）n=%d" % [
			abandoned_child.error, mid_batch.size()])


static func _check_policy(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	record.call(runner.policy() == GmgfActionRunner.POLICY_CONTINUE,
		"F068-A8 默认策略=%s" % runner.policy())
	var refused: StringName = runner.set_policy(&"abort_all")
	record.call(refused == GmgfActionRunner.UNSUPPORTED_POLICY,
		"F068-A8 set_policy(abort_all) 返回=%s" % refused)
	record.call(runner.policy() == GmgfActionRunner.POLICY_CONTINUE,
		"F068-A8 策略未被悄悄改变=%s" % runner.policy())
	var action: GmgfAction = GmgfAction.new(11, &"noop", {"result": 1}, [])
	var batch: Array = runner.begin(action)
	record.call(batch.size() == 1 and batch[0].error == GmgfActionRunner.UNSUPPORTED_POLICY,
		"F068-A8 忽略返回值时 begin 仍拒绝 error=%s" % batch[0].error)
	record.call(runner.order_log().is_empty() and runner.outcomes().is_empty(),
		"F068-A8 策略拒绝不执行任何动作 order=%s" % [[runner.order_log()]])
	record.call(runner.state_id() == GmgfActionRunner.State.IDLE,
		"F068-A8 策略拒绝不消耗生命周期 state=%d" % runner.state_id())
	var accepted: StringName = runner.set_policy(&"continue")
	record.call(accepted == GmgfActionRunner.UNSUPPORTED_POLICY,
		"F068-A8 粘滞后 set_policy(continue) 如实返回拒绝 errors=%s" % accepted)
	var sticky: Array = runner.begin(action)
	record.call(sticky.size() == 1 and sticky[0].error == GmgfActionRunner.UNSUPPORTED_POLICY,
		"F068-A8 策略拒绝粘滞：改回 continue 仍需新建 Runner error=%s" % sticky[0].error)


static func _check_rejection(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var rejected: Array = runner.begin(null)
	record.call(rejected.size() == 1 and rejected[0].status == GmgfActionOutcome.Status.FAILED,
		"F068-A8 空根返回单条 Outcome n=%d" % rejected.size())
	record.call(rejected[0].error == GmgfActionRunner.INVALID_INPUT
		and str(rejected[0].meta.get("reason", "")) == "invalid_root",
		"F068-A8 空根 error=%s reason=%s" % [rejected[0].error, rejected[0].meta.get("reason")])
	var valid: GmgfAction = GmgfAction.new(4, &"ok", {"result": 1}, [])
	var accepted: Array = runner.begin(valid)
	record.call(accepted.size() == 1 and accepted[0].is_ok(),
		"F068-A8 空根拒绝后仍可接收合法根 status=%s" % accepted[0].status_name())
	var bad_runner: GmgfActionRunner = GmgfActionRunner.new()
	var mixed: GmgfAction = GmgfAction.new(21, &"mixed", {}, [valid, {"oops": 1}])
	var mixed_batch: Array = bad_runner.begin(mixed)
	record.call(mixed_batch.size() == 1
		and mixed_batch[0].error == GmgfActionRunner.INVALID_INPUT,
		"F068-A8 非法子项整批拒绝 n=%d error=%s" % [mixed_batch.size(), mixed_batch[0].error])
	record.call(str(mixed_batch[0].meta.get("reason", "")).begins_with("invalid_child:"),
		"F068-A8 非法子项定位 reason=%s" % mixed_batch[0].meta.get("reason"))
	record.call(bad_runner.order_log().is_empty() and bad_runner.state_id() == GmgfActionRunner.State.IDLE,
		"F068-A8 非法子项不执行任何动作 order=%s state=%d" % [
			[bad_runner.order_log()], bad_runner.state_id()])
	var after_reject: Array = bad_runner.begin(valid)
	record.call(after_reject.size() == 1 and after_reject[0].is_ok()
		and bad_runner.state_id() == GmgfActionRunner.State.FINISHED,
		"F068-A8 拒绝后可正常执行 status=%s state=%d" % [
			after_reject[0].status_name(), bad_runner.state_id()])


static func _check_runtime_failure(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var dict_fail: GmgfAction = GmgfAction.new(31, &"cast", {}, [])
	dict_fail.payload["on_execute"] = func(_a: GmgfAction, _c: GmgfActionContext) -> Variant:
		return {"error": &"timeout", "value": 0}
	var outcome_fail: GmgfAction = GmgfAction.new(32, &"cast", {}, [])
	outcome_fail.payload["on_execute"] = func(_a: GmgfAction, _c: GmgfActionContext) -> Variant:
		return GmgfActionOutcome.make(32, &"cast", GmgfActionOutcome.Status.CANCELLED, null, &"cancelled")
	var declared: GmgfAction = GmgfAction.new(33, &"cast", {"error": &"child_failed"}, [])
	var root: GmgfAction = GmgfAction.new(30, &"root", {"result": 1}, [dict_fail, outcome_fail, declared])
	var batch: Array = runner.begin(root)
	record.call(batch.size() == 4, "F068-A6 运行时失败不吞：每条动作都有 Outcome n=%d" % batch.size())
	var first: GmgfActionOutcome = batch[1]
	record.call(first.status == GmgfActionOutcome.Status.FAILED and first.error == &"timeout"
		and first.meta.get("runtime_failure") == true,
		"F068-A6 钩子返回 {error} → failed/%s" % first.error)
	var second: GmgfActionOutcome = batch[2]
	record.call(second.status == GmgfActionOutcome.Status.CANCELLED
		and second.error == &"cancelled" and second.meta.get("from_execute") == true,
		"F068-A6 钩子返回 Outcome → 沿用 %s" % second.status_name())
	var third: GmgfActionOutcome = batch[3]
	record.call(third.status == GmgfActionOutcome.Status.FAILED
		and third.error == &"child_failed",
		"F068-A6 构造期声明失败 → failed/%s" % third.error)
	record.call(runner.order_log() == [30, 31, 32, 33],
		"F068-A6 CONTINUE：子失败不阻断兄弟 order=%s" % [runner.order_log()])


static func _check_outcome_states(record: Callable) -> void:
	var out_of_range: GmgfActionOutcome = GmgfActionOutcome.make(7, &"k", 99, 1, &"")
	record.call(out_of_range.status == GmgfActionOutcome.Status.FAILED
		and out_of_range.error == GmgfActionOutcome.UNSCOPED_ERROR
		and out_of_range.meta.get("invalid_outcome") == true,
		"F068-A6 五态之外的 status 被 fail-closed status=%d error=%s" % [
			out_of_range.status, out_of_range.error])
	var ok_with_error: GmgfActionOutcome = GmgfActionOutcome.make(
		8, &"k", GmgfActionOutcome.Status.OK, 3, &"boom")
	record.call(ok_with_error.is_ok() and ok_with_error.error == &""
		and ok_with_error.meta.get("dropped_error") == "boom",
		"F068-A6 ok 态携带 error 被移入 meta error=%s" % ok_with_error.error)
	var ok: GmgfActionOutcome = GmgfActionOutcome.make(1, &"k", GmgfActionOutcome.Status.OK, 3)
	var failed: GmgfActionOutcome = GmgfActionOutcome.make(
		2, &"k", GmgfActionOutcome.Status.FAILED, null, &"boom", {"why": "x"})
	var skipped: GmgfActionOutcome = GmgfActionOutcome.make(
		3, &"k", GmgfActionOutcome.Status.SKIPPED, null, &"duplicate_action_id")
	var cancelled: GmgfActionOutcome = GmgfActionOutcome.make(
		4, &"k", GmgfActionOutcome.Status.CANCELLED, null, &"cancelled")
	var timed_out: GmgfActionOutcome = GmgfActionOutcome.make(
		5, &"k", GmgfActionOutcome.Status.TIMEOUT, null, &"timeout")
	record.call(ok.status_name() == &"ok" and ok.is_ok() and ok.error == &"",
		"F068-A6 ok 态无错误 error=%s" % ok.error)
	record.call(failed.status_name() == &"failed" and failed.error == &"boom",
		"F068-A6 failed 必带 error=%s" % failed.error)
	record.call(skipped.status_name() == &"skipped" and skipped.error != &"",
		"F068-A6 skipped 带原因=%s" % skipped.error)
	record.call(cancelled.status_name() == &"cancelled" and timed_out.status_name() == &"timeout",
		"F068-A6 cancelled/timeout 状态名 %s/%s" % [
			cancelled.status_name(), timed_out.status_name()])
	var unscoped: GmgfActionOutcome = GmgfActionOutcome.make(
		6, &"k", GmgfActionOutcome.Status.SKIPPED, null, &"")
	record.call(unscoped.status == GmgfActionOutcome.Status.FAILED
		and unscoped.error == GmgfActionOutcome.UNSCOPED_ERROR
		and unscoped.meta.get("invalid_outcome") == true,
		"F068-A6 非 ok 无原因构造被 fail-closed 为 failed/%s" % unscoped.error)
	var failed_dict: Dictionary = failed.to_dict()
	record.call(failed_dict.get("error") == "boom" and failed_dict.get("value") == null
		and failed_dict.get("status") == "failed",
		"F068-A6 to_dict 保全 failed 的 error/value")
	var meta_copy: Dictionary = failed_dict.get("meta", {})
	meta_copy["why"] = "mutated"
	record.call(failed.meta.get("why") == "x",
		"F068-A6 to_dict 返回 meta 深拷贝")
	record.call(ok.to_dict().get("parent_id") == 0 and ok.to_dict().has("parent_id"),
		"F068-A6 to_dict 含 parent_id")


static func _check_context(record: Callable) -> void:
	var context: GmgfActionContext = GmgfActionContext.new()
	record.call(context.transforms.is_empty() and context.vetoes.is_empty(),
		"F068-A7 新 Context 链为空 transforms=%d vetoes=%d" % [
			context.transforms.size(), context.vetoes.size()])
	record.call(not context.has_pump() and not context.has_random(),
		"F068-A7 pump/random 默认未注入")
	var sizes: Dictionary = context.chain_sizes()
	record.call(sizes.get("transforms") == 0 and sizes.get("vetoes") == 0,
		"F068-A7 chain_sizes=%s" % [sizes])
	var other: GmgfActionContext = GmgfActionContext.new()
	context.transforms.append(func(value: Variant, _kind: StringName) -> Variant: return value)
	record.call(context.transforms.size() == 1 and other.transforms.is_empty(),
		"F068-A7 两个 Context 互不影响（无全局注册表） first=%d second=%d" % [
			context.transforms.size(), other.transforms.size()])
	var runner: GmgfActionRunner = GmgfActionRunner.new(context)
	var owner_runner: GmgfActionRunner = GmgfActionRunner.new()
	record.call(runner.context() == context and owner_runner.context() != context,
		"F068-A5 Runner 使用注入的 Context，缺省各自新建")
	record.call(owner_runner.context() != GmgfActionRunner.new().context(),
		"F068-A5 两个缺省 Runner 的 Context 不是同一实例")

## 第二轮审查 C1/C3/C7 的回归：畸形输入不得 fail-open，expand() 覆写必须生效，
## 深度拒绝不得占用 id，非法孙项不得静默丢弃，快照字典结构独立（meta 深拷贝；
## value 原样引用——本例 value 为 int，只证值类型不回写，引用类型不在本组覆盖范围内）。
static func _check_malformed_and_boundaries(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var bad_declared: GmgfAction = GmgfAction.new(41, &"k", {"error": 42}, [])
	var bad_runtime: GmgfAction = GmgfAction.new(42, &"k", {}, [])
	bad_runtime.payload["on_execute"] = func(_a: GmgfAction, _c: GmgfActionContext) -> Variant:
		return {"error": 42}
	var bad_hook: GmgfAction = GmgfAction.new(43, &"k", {"on_execute": 5}, [])
	var good: GmgfAction = GmgfAction.new(44, &"k", {"result": &"fine"}, [])
	var root: GmgfAction = GmgfAction.new(40, &"root", {}, [bad_declared, bad_runtime, bad_hook, good])
	var batch: Array = runner.begin(root)
	record.call(batch.size() == 5, "F068-A9 畸形动作仍各自产生 Outcome n=%d" % batch.size())
	var declared_out: GmgfActionOutcome = batch[1]
	record.call(declared_out.status == GmgfActionOutcome.Status.FAILED
		and declared_out.error == GmgfActionRunner.INVALID_INPUT
		and str(declared_out.meta.get("reason", "")) == "malformed_declared_error",
		"F068-A9 非字符串声明错误 fail-closed reason=%s" % declared_out.meta.get("reason"))
	var runtime_out: GmgfActionOutcome = batch[2]
	record.call(runtime_out.status == GmgfActionOutcome.Status.FAILED
		and str(runtime_out.meta.get("reason", "")) == "malformed_runtime_error",
		"F068-A9 非字符串运行时错误 fail-closed reason=%s" % runtime_out.meta.get("reason"))
	var hook_out: GmgfActionOutcome = batch[3]
	record.call(hook_out.status == GmgfActionOutcome.Status.FAILED
		and str(hook_out.meta.get("reason", "")) == "hook_not_callable",
		"F068-A9 非 Callable 钩子 fail-closed reason=%s" % hook_out.meta.get("reason"))
	record.call(batch[4].is_ok() and batch[4].value == &"fine"
		and runner.order_log() == [40, 41, 42, 43, 44],
		"F068-A9 CONTINUE 下畸形兄弟不影响正常动作 order=%s" % [runner.order_log()])
	# EL-009 D3（Owner 批准 +1）：同一批次内 child_failed 的两类以上语义必须由 meta.reason
	# 区分——这里断言三条畸形通道的 reason 两两不同，且正常项不带 reason。
	var reasons: Array = [
		str(declared_out.meta.get("reason", "")),
		str(runtime_out.meta.get("reason", "")),
		str(hook_out.meta.get("reason", ""))]
	record.call(reasons[0] != reasons[1] and reasons[1] != reasons[2] and reasons[0] != reasons[2]
		and str(batch[4].meta.get("reason", "")).is_empty(),
		"F068-A8/D3 同批次 child_failed 的 reason 两两可区分 reasons=%s" % [reasons])

	# expand() 覆写：extra 子动作必须被执行（Runner 不得直读 children）
	var hidden: GmgfAction = GmgfAction.new(51, &"hidden", {"result": 1}, [])
	var base: GmgfAction = GmgfAction.new(52, &"base", {"result": 2}, [])
	var fanout: FanoutAction = FanoutAction.new(50, [base], [hidden])
	var fanout_runner: GmgfActionRunner = GmgfActionRunner.new()
	var fanout_batch: Array = fanout_runner.begin(fanout)
	record.call(fanout_runner.order_log() == [50, 52, 51] and fanout_batch.size() == 3,
		"F068-A9 expand() 覆写生效 order=%s" % [fanout_runner.order_log()])

	# 深度拒绝不得占用 id：同 id 的深度 1 节点仍须执行
	var deep_node: GmgfAction = GmgfAction.new(61, &"deep", {"result": 1}, [])
	var branch: GmgfAction = GmgfAction.new(62, &"branch", {}, [deep_node])
	var shallow_same_id: GmgfAction = GmgfAction.new(61, &"shallow", {"result": 2}, [])
	var order_root: GmgfAction = GmgfAction.new(60, &"root", {}, [branch, shallow_same_id])
	var order_runner: GmgfActionRunner = GmgfActionRunner.new()
	var order_batch: Array = order_runner.begin(order_root)
	record.call(order_runner.order_log() == [60, 62, 61],
		"F068-A9 深度拒绝不占用 id，同 id 深 1 仍执行 order=%s" % [order_runner.order_log()])
	record.call(order_batch[2].status == GmgfActionOutcome.Status.FAILED
		and order_batch[2].error == GmgfActionRunner.MAX_DEPTH_EXCEEDED
		and order_batch[3].is_ok(),
		"F068-A9 深 2 拒绝 + 深 1 执行 status=%s/%s" % [
			order_batch[2].status_name(), order_batch[3].status_name()])

	# 非法孙项不得静默丢弃
	var bad_grandchild_root: GmgfAction = GmgfAction.new(70, &"root", {}, [])
	var mid: GmgfAction = GmgfAction.new(71, &"mid", {}, [{"not": "action"}])
	bad_grandchild_root.children.append(mid)
	var gc_runner: GmgfActionRunner = GmgfActionRunner.new()
	var gc_batch: Array = gc_runner.begin(bad_grandchild_root)
	var gc_failed: bool = false
	for outcome: GmgfActionOutcome in gc_batch:
		if outcome.error == GmgfActionRunner.INVALID_INPUT \
				and str(outcome.meta.get("reason", "")) == "invalid_child":
			gc_failed = true
	record.call(gc_failed, "F068-A9 非法孙项产生可读失败而非静默跳过 n=%d" % gc_batch.size())

	# 快照：outcome_dicts() 的字典结构独立（改快照不回写）。
	# 边界（R7-7）：只有 meta 深拷贝，value 原样引用；本例 value 为 int，故只证值类型不回写，
	# 引用类型结果值不在本断言覆盖范围内。
	var snap_runner: GmgfActionRunner = GmgfActionRunner.new()
	var snap_action: GmgfAction = GmgfAction.new(80, &"k", {"result": 1}, [])
	snap_runner.begin(snap_action)
	var snapshot: Array = snap_runner.outcome_dicts()
	snapshot[0]["value"] = 777
	record.call(snapshot.size() == 1
		and snap_runner.outcomes()[0].value == 1
		and snap_runner.outcome_dicts()[0]["value"] == 1,
		"F068-A9 outcome_dicts 改动不回写 Runner value=%s" % [snap_runner.outcomes()[0].value])

	# expand() 内 abandon() 后校验失败：放弃不被撤销
	var loser: AbandonInExpandAction = AbandonInExpandAction.new(110)
	var loser_runner: GmgfActionRunner = GmgfActionRunner.new()
	loser.runner_ref = loser_runner
	var rejected: Array = loser_runner.begin(loser)
	record.call(loser.abandoned_in_expand == true,
		"F068-A8 expand() 内 abandon() 返回 true")
	record.call(rejected.size() == 1
		and rejected[0].error == GmgfActionRunner.INVALID_INPUT,
		"F068-A8 非法子项仍被拒绝 error=%s" % [rejected[0].error])
	record.call(loser_runner.state_id() == GmgfActionRunner.State.ABANDONED,
		"F068-A8 校验失败不回退已发生的放弃 state=%d" % loser_runner.state_id())
	record.call(loser_runner.begin(GmgfAction.new(111, &"k", {"result": 1}, []))[0].error
		== GmgfActionRunner.RUNNER_ABANDONED,
		"F068-A8 放弃后 Runner 不可复用")

	# 运行时 error 为空串 / null：与声明通道同口径，视为「无错误」而非畸形
	var empty_err: GmgfAction = GmgfAction.new(45, &"k", {}, [])
	empty_err.payload["on_execute"] = func(_a: GmgfAction, _c: GmgfActionContext) -> Variant:
		return {"error": "", "value": 7}
	var null_err: GmgfAction = GmgfAction.new(46, &"k", {}, [])
	null_err.payload["on_execute"] = func(_a: GmgfAction, _c: GmgfActionContext) -> Variant:
		return {"error": null, "value": 8}
	var ok_runner: GmgfActionRunner = GmgfActionRunner.new()
	var ok_batch: Array = ok_runner.begin(
		GmgfAction.new(47, &"root", {}, [empty_err, null_err]))
	record.call(ok_batch[1].is_ok() and ok_batch[1].value == 7
		and ok_batch[1].meta.get("empty_runtime_error") == true,
		"F068-A9 空串运行时错误按 ok 处理 status=%s" % ok_batch[1].status_name())
	record.call(ok_batch[2].is_ok() and ok_batch[2].value == 8,
		"F068-A9 null 运行时错误按 ok 处理 status=%s" % ok_batch[2].status_name())

	# expand() 内部重入：必须被重入拒绝，不得跑出第二批
	var reenter: ReenteringAction = ReenteringAction.new(100)
	var reenter_runner: GmgfActionRunner = GmgfActionRunner.new()
	reenter.runner_ref = reenter_runner
	var outer_batch: Array = reenter_runner.begin(reenter)
	record.call(reenter.inner.size() == 1
		and reenter.inner[0].error == GmgfActionRunner.REENTRANT_RUN,
		"F068-A4 expand() 内重入被拒 error=%s" % [reenter.inner[0].error])
	record.call(reenter_runner.order_log() == [100] and outer_batch.size() == 1
		and reenter_runner.state_id() == GmgfActionRunner.State.FINISHED,
		"F068-A4 一次 begin 只跑一批 order=%s state=%d" % [
			[reenter_runner.order_log()], reenter_runner.state_id()])

	# action.to_dict 仍被使用（A1 对外表示）
	var dict_action: GmgfAction = GmgfAction.new(90, &"k", {"result": 1}, [snap_action])
	record.call(int(dict_action.to_dict().get("action_id", -1)) == 90
		and dict_action.to_dict().get("kind") == "k"
		and int(dict_action.to_dict().get("children", -1)) == 1,
		"F068-A1 action.to_dict 字段完整")
