extends RefCounted
## F068 套件 A：值类型与身份、生命周期（含放弃）、策略拒绝、批次级拒绝、
## Outcome 五态与不变量、Context 无全局状态、深度骨架边界。
## 覆盖 SPEC V1.0 §1.3 / §1.5 / §1.6 / §2 / §3 / §5.6 / §6.2 / §8。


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
	record.call(runner.max_depth() == 1 and GmgfActionRunner.MAX_DEPTH == 1,
		"F068-D1 骨架深度常量 max_depth=%d" % runner.max_depth())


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
		and abandoned_child.error == GmgfActionRunner.ABANDONED_CODE
		and abandoned_child.meta.get("abandoned_batch") == true,
		"F068-A8 未执行动作为显式 failed/%s n=%d" % [abandoned_child.error, mid_batch.size()])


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
	record.call(accepted == &"", "F068-A8 set_policy(continue) 返回空 errors=%s" % accepted)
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
	record.call(mixed.children.size() == 2,
		"F068-A8 用例树含 2 个子项 n=%d" % mixed.children.size())
	var mixed_batch: Array = bad_runner.begin(mixed)
	record.call(mixed_batch.size() == 1
		and mixed_batch[0].error == GmgfActionRunner.INVALID_INPUT,
		"F068-A8 非法子项整批拒绝 n=%d error=%s" % [mixed_batch.size(), mixed_batch[0].error])
	record.call(str(mixed_batch[0].meta.get("reason", "")).begins_with("invalid_child:"),
		"F068-A8 非法子项定位 reason=%s" % mixed_batch[0].meta.get("reason"))
	record.call(bad_runner.order_log().is_empty() and bad_runner.state_id() == GmgfActionRunner.State.IDLE,
		"F068-A8 非法子项不执行任何动作 order=%s state=%d" % [
			[bad_runner.order_log()], bad_runner.state_id()])
	record.call(bad_runner.begin(valid).size() == 1,
		"F068-A8 拒绝后 Runner 仍可用")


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
	record.call(GmgfActionOutcome.Status.size() == 5,
		"F068-A6 Outcome 五态数量=%d" % GmgfActionOutcome.Status.size())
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
