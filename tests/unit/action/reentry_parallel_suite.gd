extends RefCounted
## F068 套件 B：重入拒绝与双 Runner 并行（SPEC V1.0 §4、§5.2）。
## 执行权唯一由 begin() 持有；RUNNING 期间的任何入口都必须是可读拒绝，不得递归执行。


static func run(record: Callable) -> void:
	_check_reentry(record)
	_check_parallel(record)


static func _check_reentry(record: Callable) -> void:
	var runner: GmgfActionRunner = GmgfActionRunner.new()
	var nested_result: Array = []
	var nested: GmgfAction = GmgfAction.new(99, &"nested", {"result": &"inner"}, [])
	var probe: GmgfAction = GmgfAction.new(1, &"probe", {}, [])
	probe.payload["on_execute"] = func(_action: GmgfAction, _context: GmgfActionContext) -> Variant:
		var inner: Array = runner.begin(nested)
		for item: Variant in inner:
			var outcome: GmgfActionOutcome = item
			nested_result.append(outcome)
		return &"outer"
	var batch: Array = runner.begin(probe)
	record.call(nested_result.size() == 1, "F068-A4 重入入口返回单条 Outcome n=%d" % nested_result.size())
	var rejection: GmgfActionOutcome = nested_result[0]
	record.call(rejection.status == GmgfActionOutcome.Status.FAILED,
		"F068-A4 重入被拒状态=%s" % rejection.status_name())
	record.call(rejection.error == GmgfActionRunner.REENTRANT_RUN,
		"F068-A4 重入错误码=%s" % rejection.error)
	record.call(str(rejection.meta.get("batch_rejection", "")) == "reentrant_run",
		"F068-A4 重入拒绝标记 batch_rejection=%s" % rejection.meta.get("batch_rejection"))
	record.call(not runner.order_log().has(99),
		"F068-A4 被拒动作执行 0 次 order=%s" % [runner.order_log()])
	record.call(runner.execution_count(99) == 0,
		"F068-A4 execution_count(99)=%d" % runner.execution_count(99))
	record.call(batch.size() == 1 and batch[0].is_ok() and batch[0].value == &"outer",
		"F068-A4 外层批次不受影响 size=%d value=%s" % [batch.size(), batch[0].value])
	record.call(runner.outcomes().size() == 1,
		"F068-A4 重入拒绝不入账 outcomes=%d" % runner.outcomes().size())
	record.call(runner.state_id() == GmgfActionRunner.State.FINISHED,
		"F068-A4 外层结束后状态=%d" % runner.state_id())


static func _check_parallel(record: Callable) -> void:
	var inner_context: GmgfActionContext = GmgfActionContext.new()
	var outer_context: GmgfActionContext = GmgfActionContext.new()
	var inner_runner: GmgfActionRunner = GmgfActionRunner.new(inner_context)
	var outer_runner: GmgfActionRunner = GmgfActionRunner.new(outer_context)
	var states_during: Array = []
	var inner_batch: Array = []
	var inner_action: GmgfAction = GmgfAction.new(10, &"inner", {"result": &"b"}, [])
	var outer: GmgfAction = GmgfAction.new(1, &"outer", {}, [])
	outer.payload["on_execute"] = func(_action: GmgfAction, _context: GmgfActionContext) -> Variant:
		states_during.append(outer_runner.state_id())
		var produced: Array = inner_runner.begin(inner_action)
		for item: Variant in produced:
			var outcome: GmgfActionOutcome = item
			inner_batch.append(outcome)
		return &"a"
	var outer_batch: Array = outer_runner.begin(outer)
	record.call(inner_batch.size() == 1 and inner_batch[0].is_ok(),
		"F068-A5 内层 Runner 可完整跑一批 n=%d" % inner_batch.size())
	record.call(inner_runner.order_log() == [10],
		"F068-A5 内层 order 独立 order=%s" % [inner_runner.order_log()])
	record.call(outer_runner.order_log() == [1],
		"F068-A5 外层 order 不含内层 id order=%s" % [outer_runner.order_log()])
	record.call(states_during.size() == 1 and int(states_during[0]) == GmgfActionRunner.State.RUNNING,
		"F068-A5 内层运行时外层仍 RUNNING states=%s" % [states_during])
	record.call(inner_runner.state_id() == GmgfActionRunner.State.FINISHED,
		"F068-A5 内层结束后内层状态=%d" % inner_runner.state_id())
	record.call(outer_batch[0].value == &"a" and inner_batch[0].value == &"b",
		"F068-A5 两批结果值互不串扰 outer=%s inner=%s" % [outer_batch[0].value, inner_batch[0].value])
	record.call(outer_runner.execution_count(10) == 0 and inner_runner.execution_count(10) == 1,
		"F068-A5 去重集合按 Runner 隔离 outer=%d inner=%d" % [
			outer_runner.execution_count(10), inner_runner.execution_count(10)])
	record.call(outer_runner.context() != inner_runner.context(),
		"F068-A5 两 Runner Context 不是同一实例")
	inner_context.transforms.append(func(value: Variant, _kind: StringName) -> Variant: return value)
	record.call(inner_context.transforms.size() == 1 and outer_context.transforms.is_empty(),
		"F068-A5 向一方注入 transform 不影响另一方 inner=%d outer=%d" % [
			inner_context.transforms.size(), outer_context.transforms.size()])
	var shared: GmgfAction = GmgfAction.new(5, &"shared", {"result": &"s"}, [])
	var first_runner: GmgfActionRunner = GmgfActionRunner.new()
	var second_runner: GmgfActionRunner = GmgfActionRunner.new()
	first_runner.begin(shared)
	second_runner.begin(shared)
	record.call(first_runner.execution_count(5) == 1 and second_runner.execution_count(5) == 1,
		"F068-A5 同一动作实例可被两个 Runner 各执行一次 first=%d second=%d" % [
			first_runner.execution_count(5), second_runner.execution_count(5)])
	record.call(first_runner.order_log() == second_runner.order_log(),
		"F068-A5 两次运行顺序可复现 %s vs %s" % [
			[first_runner.order_log()], [second_runner.order_log()]])
	record.call(first_runner.outcomes().size() == 1 and second_runner.outcomes().size() == 1,
		"F068-A5 两 Runner outcomes 互不合并 first=%d second=%d" % [
			first_runner.outcomes().size(), second_runner.outcomes().size()])
	record.call(first_runner.order_log() == [5] and second_runner.order_log() == [5],
		"F068-A5 跨 Runner 不共享去重集合")

	# A5a（EL-009 D2 修订后）：只证 Context 注入点在两个 Runner 之间按实例隔离。
	# 泵在 V1 是宿主注入点，Runner 不参与泵调度——所以本段**不断言计数**（计数只由测试自己驱动，
	# 对实现无判别力，第六轮 R6-4 已删除），只断言注入点归属：两个 Context 是不同实例，
	# 且各自持有**宿主注入的那一个**泵（`runner.context().pump == ctx.pump`）。
	# 本段不断言「两个泵 Callable 不同」——泵由本测试自建，该命题无判别力（R8-2）。
	# 本段**不**主张泵联调；真实 Pump 调度由 F072 的独立集成测试验证。
	var pump_a: Array = [0]
	var pump_b: Array = [0]
	var ctx_a: GmgfActionContext = GmgfActionContext.new()
	var ctx_b: GmgfActionContext = GmgfActionContext.new()
	ctx_a.pump = func() -> void: pump_a[0] = int(pump_a[0]) + 1
	ctx_b.pump = func() -> void: pump_b[0] = int(pump_b[0]) + 1
	var runner_a: GmgfActionRunner = GmgfActionRunner.new(ctx_a)
	var runner_b: GmgfActionRunner = GmgfActionRunner.new(ctx_b)
	runner_a.begin(GmgfAction.new(6, &"a", {"result": 1}, []))
	runner_b.begin(GmgfAction.new(7, &"b", {"result": 2}, []))
	# 判别点：Runner 必须持有**注入进来**的那个泵，而不是自建/共用；
	# （`has_pump` 只证明有泵，`== ctx_a.pump` 才证明是宿主注入的那一个。）
	record.call(runner_a.context().has_pump() and runner_b.context().has_pump()
		and runner_a.context().pump == ctx_a.pump
		and runner_b.context().pump == ctx_b.pump
		and runner_a.context() != runner_b.context(),
		"F068-A5a 两个 Runner 各自持有宿主注入的泵（不同 Context 实例）")
