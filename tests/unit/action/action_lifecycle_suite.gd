extends RefCounted
## F068 套件 A：值类型与身份、生命周期与消费、批量级拒绝、Outcome 五态、Context 无全局状态。
## 覆盖 SPEC V1.0 §1.3 / §1.5 / §1.6 / §2 / §3.2。


static func run(record: Callable) -> void:
	_check_value_type(record)
	_check_identity_and_duplicate(record)
	_check_lifecycle(record)
	_check_rejection(record)
	_check_outcome_states(record)
	_check_context(record)


static func _check_value_type(record: Callable) -> void:
	var leaf: GmgfAction = GmgfAction.new(9, &"leaf", {"result": 5}, [])
	var branch: GmgfAction = GmgfAction.new(8, &"branch", {}, [leaf])
	var root: GmgfAction = GmgfAction.new(7, &"hit", {"result": 11}, [branch])
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var batch: Array = runner.begin(root)
	var first: GmgfActionOutcome = batch[0]
	record.call(root.action_id == 7 and root.kind == &"hit",
		"F068-A1 构造值原样保留 id=%d kind=%s" % [root.action_id, root.kind])
	var order: Array[int] = runner.order_ids()
	record.call(root.action_id == 7 and order.size() == 3 and order[0] == 7,
		"F068-A1 Runner 不分配不改写 action_id order=%s" % [order])
	record.call(first.value == 11 and first.is_ok(),
		"F068-A1 payload.result 作为结果值 value=%s" % [first.value])
	record.call(root.children.size() == 1 and root.expand().size() == 1,
		"F068-A1 children 与 expand() 一致 n=%d" % root.expand().size())
	record.call(root.expand()[0].children.size() == 1,
		"F068-A1 expand() 只返回直接子，不递归展开 depth2=%d" % root.expand()[0].children.size())
	record.call(branch.action_id == 8 and leaf.action_id == 9,
		"F068-A1 子动作保持自身 id branch=%d leaf=%d" % [branch.action_id, leaf.action_id])


static func _check_identity_and_duplicate(record: Callable) -> void:
	var first_two: GmgfAction = GmgfAction.new(2, &"cast", {"result": &"a"}, [])
	var second_two: GmgfAction = GmgfAction.new(2, &"cast", {"result": &"b"}, [])
	var third: GmgfAction = GmgfAction.new(3, &"cast", {"result": &"c"}, [])
	var root: GmgfAction = GmgfAction.new(1, &"root", {}, [first_two, second_two, third])
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var batch: Array = runner.begin(root)
	var log: Array[StringName] = runner.order_log()
	record.call(log.size() == 3 and log == [&"1", &"2", &"3"],
		"F068-A2 前序执行且重复 id 只入账一次 order=%s" % [log])
	var occurrences: int = 0
	for entry: StringName in log:
		if entry == &"2":
			occurrences += 1
	record.call(occurrences == 1, "F068-A2 order_log 中 id=2 出现 %d 次" % occurrences)
	record.call(runner.execution_count(2) == 2,
		"F068-A2 execution_count(2)=%d（执行 + 跳过双计数）" % runner.execution_count(2))
	record.call(batch.size() == 4, "F068-A2 每个出现都产生 Outcome size=%d" % batch.size())
	var skipped: GmgfActionOutcome = batch[2]
	record.call(skipped.status == GmgfActionOutcome.Status.SKIPPED
		and skipped.error == GmgfActionRunner.DUPLICATE_ACTION_ID,
		"F068-A2 第二次出现 status=%s error=%s" % [skipped.status_name(), skipped.error])
	record.call(int(skipped.meta.get("attempt", 0)) == 2,
		"F068-A2 跳过条目记录 attempt=%s" % [skipped.meta.get("attempt")])
	var executed: GmgfActionOutcome = batch[1]
	record.call(executed.is_ok() and executed.value == &"a",
		"F068-A2 首次出现正常执行 value=%s" % [executed.value])
	record.call(runner.execution_count(1) == 1 and runner.execution_count(3) == 1,
		"F068-A2 唯一 id 各执行一次 root=%d third=%d" % [
			runner.execution_count(1), runner.execution_count(3)])


static func _check_lifecycle(record: Callable) -> void:
	var observed: Array = []
	var runner_holder: Array = []
	var probe: GmgfAction = GmgfAction.new(5, &"probe", {}, [])
	probe.payload["on_execute"] = func(_action: GmgfAction, _context: GmgfActionContext) -> Variant:
		var runner: GmgfActionRunner = runner_holder[0]
		observed.append(runner.state_id())
		return &"running"
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	runner_holder.append(runner)
	record.call(runner.state_id() == GmgfActionRunner.State.IDLE,
		"F068-A3 初始状态 IDLE state=%d" % runner.state_id())
	var batch: Array = runner.begin(probe)
	record.call(observed.size() == 1 and int(observed[0]) == GmgfActionRunner.State.RUNNING,
		"F068-A3 执行期间状态 RUNNING observed=%s" % [observed])
	record.call(runner.state_id() == GmgfActionRunner.State.FINISHED,
		"F068-A3 批次结束状态 FINISHED state=%d" % runner.state_id())
	var order_before: Array[StringName] = runner.order_log()
	var outcomes_before: int = runner.outcomes().size()
	var again: Array = runner.begin(probe)
	record.call(again.size() == 1 and again[0].error == GmgfActionRunner.RUNNER_CONSUMED
		and again[0].status == GmgfActionOutcome.Status.FAILED,
		"F068-A3 再次 begin 返回单条 failed/runner_consumed error=%s" % again[0].error)
	record.call(runner.order_log() == order_before,
		"F068-A3 被拒后 order_log 不变 order=%s" % [runner.order_log()])
	record.call(runner.outcomes().size() == outcomes_before,
		"F068-A3 被拒后 outcomes 不变 n=%d" % runner.outcomes().size())
	record.call(batch.size() == 1 and batch[0].is_ok(),
		"F068-A3 首次批次结果可读 status=%s" % batch[0].status_name())


static func _check_rejection(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var rejected: Array = runner.begin(null)
	record.call(rejected.size() == 1 and rejected[0].status == GmgfActionOutcome.Status.FAILED,
		"F068-A8 空根返回单条 Outcome n=%d" % rejected.size())
	record.call(rejected[0].error == GmgfActionRunner.INVALID_ROOT,
		"F068-A8 空根错误码 error=%s" % rejected[0].error)
	record.call(runner.order_log().is_empty() and runner.outcomes().is_empty(),
		"F068-A8 空根不产生执行记录 order=%s outcomes=%d" % [
			[runner.order_log()], runner.outcomes().size()])
	record.call(runner.state_id() == GmgfActionRunner.State.IDLE,
		"F068-A8 空根不消耗生命周期 state=%d" % runner.state_id())
	var valid: GmgfAction = GmgfAction.new(4, &"ok", {"result": 1}, [])
	var accepted: Array = runner.begin(valid)
	record.call(accepted.size() == 1 and accepted[0].is_ok(),
		"F068-A8 拒绝后仍可接收合法根 status=%s" % accepted[0].status_name())


static func _check_outcome_states(record: Callable) -> void:
	record.call(GmgfActionOutcome.Status.size() == 5,
		"F068-A6 Outcome 五态数量=%d" % GmgfActionOutcome.Status.size())
	var ok: GmgfActionOutcome = GmgfActionOutcome.make(1, &"k", GmgfActionOutcome.Status.OK, 3)
	var failed: GmgfActionOutcome = GmgfActionOutcome.make(
		2, &"k", GmgfActionOutcome.Status.FAILED, null, &"boom")
	var skipped: GmgfActionOutcome = GmgfActionOutcome.make(
		3, &"k", GmgfActionOutcome.Status.SKIPPED, null, &"duplicate_action_id")
	var cancelled: GmgfActionOutcome = GmgfActionOutcome.make(
		4, &"k", GmgfActionOutcome.Status.CANCELLED, null, &"cancelled")
	var timed_out: GmgfActionOutcome = GmgfActionOutcome.make(
		5, &"k", GmgfActionOutcome.Status.TIMEOUT, null, &"step_budget_exhausted")
	record.call(ok.status_name() == &"ok" and ok.is_ok() and ok.error == &"",
		"F068-A6 ok 态无错误 error=%s" % ok.error)
	record.call(failed.status_name() == &"failed" and failed.error == &"boom",
		"F068-A6 failed 必带 error=%s" % failed.error)
	record.call(skipped.status_name() == &"skipped" and skipped.error != &"",
		"F068-A6 skipped 带原因=%s" % skipped.error)
	record.call(cancelled.status_name() == &"cancelled" and timed_out.status_name() == &"timeout",
		"F068-A6 cancelled/timeout 状态名 %s/%s" % [
			cancelled.status_name(), timed_out.status_name()])
	var dict: Dictionary = ok.to_dict()
	record.call(dict.get("action_id") == 1 and dict.get("status") == "ok"
		and dict.has("value") and dict.has("meta") and dict.has("error"),
		"F068-A6 to_dict 字段齐全 keys=%s" % [dict.keys()])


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
