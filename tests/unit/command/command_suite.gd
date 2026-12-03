extends RefCounted


static func run(record: Callable) -> void:
	_check_submission(record)
	_check_tick(record)
	_check_diagnostics(record)
	_check_disposal(record)


static func _check_submission(record: Callable) -> void:
	var queue: GmgfCommandQueue = GmgfCommandQueue.new()
	var missing_command: GmgfResult = queue.submit(null)
	record.call(not missing_command.ok and missing_command.code == GmgfCommandQueue.INVALID_COMMAND,
		"F019-A1 空命令被拒绝 ok=%s code=%s" % [missing_command.ok, missing_command.code])
	var invalid: Array[GmgfCommand] = [
		GmgfCommand.new(&"", &"actor-1", &"target-1"),
		GmgfCommand.new(&"first", &" \t", &"target-1"),
		GmgfCommand.new(&"first", &"actor-1", &""),
	]
	var fields: Array[String] = ["action", "submitter_id", "target_id"]
	for index: int in range(invalid.size()):
		var rejected: GmgfResult = queue.submit(invalid[index])
		record.call(not rejected.ok and rejected.code == GmgfResult.MISSING_FIELD
			and rejected.message.begins_with(fields[index]),
			"F019-A1 缺少 %s 被拒绝 ok=%s code=%s message=%s" % [
				fields[index], rejected.ok, rejected.code, rejected.message,
			])
	var pending: int = queue.pending_count()
	record.call(pending == 0, "F019-A1 拒绝后队列为空 pending=%d" % pending)
	var accepted: GmgfResult = queue.submit(GmgfCommand.new(&"first", &"actor-1", &"target-1"))
	record.call(accepted.ok and accepted.code == GmgfResult.OK and accepted.value == 5,
		"F019-A1 合法命令入队 ok=%s code=%s sequence=%s" % [accepted.ok, accepted.code, accepted.value])
	var wrong_arity: GmgfResult = queue.tick(func() -> GmgfResult: return GmgfResult.success(null))
	pending = queue.pending_count()
	record.call(not wrong_arity.ok and wrong_arity.code == GmgfCommandQueue.INVALID_CONSUMER and pending == 1,
		"F019-A2 无效消费者保留队列 code=%s pending=%d" % [wrong_arity.code, pending])


static func _check_tick(record: Callable) -> void:
	var queue: GmgfCommandQueue = GmgfCommandQueue.new()
	var order: Array[StringName] = []
	var results: Array[GmgfResult] = []
	var nested_deliveries: Array[StringName] = []
	var nested_consumer: Callable = func(command: GmgfCommand) -> GmgfResult:
		nested_deliveries.append(command.action)
		return GmgfResult.success(null)
	var consumer: Callable = func(command: GmgfCommand) -> GmgfResult:
		order.append(command.action)
		if command.action == &"first":
			results.append(queue.submit(GmgfCommand.new(&"third", &"actor-2", &"target-1")))
			results.append(queue.tick(nested_consumer))
		if command.action == &"second":
			return GmgfResult.failure(&"declined", "消费方拒绝")
		return GmgfResult.success(null)
	queue.submit(GmgfCommand.new(&"first", &"actor-1", &"target-1"))
	queue.submit(null)
	queue.submit(GmgfCommand.new(&"second", &"actor-2", &"target-2"))
	var first: GmgfResult = queue.tick(consumer)
	record.call(first.ok and first.value == 2,
		"F019-A2 首个 tick 交付两条 ok=%s delivered=%s" % [first.ok, first.value])
	record.call(order == [&"first", &"second"], "F019-A2 首个 tick 按提交顺序交付 order=%s" % [order])
	var callback_codes: Array[StringName] = []
	for result: GmgfResult in results:
		callback_codes.append(result.code)
	record.call(callback_codes == [GmgfResult.OK, GmgfCommandQueue.BUSY],
		"F019-A2 回调内提交成功且重入返回 busy codes=%s" % [callback_codes])
	record.call(nested_deliveries.is_empty(),
		"F019-A2 重入未调用消费者 nested_deliveries=%s" % [nested_deliveries])
	var pending: int = queue.pending_count()
	record.call(pending == 1, "F019-A2 回调新增命令留到下一次 tick pending=%d" % pending)
	var fourth: GmgfResult = queue.submit(GmgfCommand.new(&"fourth", &"actor-1", &"target-2"))
	record.call(fourth.value == 5, "F019-A2 后续提交序号 sequence=%s" % fourth.value)
	var second: GmgfResult = queue.tick(consumer)
	record.call(second.ok and second.value == 2,
		"F019-A2 下一次 tick 交付两条 ok=%s delivered=%s" % [second.ok, second.value])
	record.call(order == [&"first", &"second", &"third", &"fourth"],
		"F019-A2 跨 tick 保持顺序且各交付一次 order=%s" % [order])
	var empty: GmgfResult = queue.tick(consumer)
	record.call(empty.ok and empty.value == 0 and order.size() == 4,
		"F019-A2 空 tick 未交付 ok=%s delivered=%s total=%d" % [empty.ok, empty.value, order.size()])
	var trace: Array[Dictionary] = queue.diagnostics()
	var second_consumed: Dictionary = trace[5] if trace.size() > 5 else {}
	record.call(second_consumed.get("code") == &"declined" and second_consumed.get("sequence") == 3
		and second_consumed.get("stage") == &"consumed",
		"F019-A2 消费拒绝可诊断且未重试 entry=%s" % [second_consumed])
	queue.submit(GmgfCommand.new(&"fifth", &"actor-1", &"target-2"))
	var invalid_result: GmgfResult = queue.tick(func(_command: GmgfCommand) -> void: pass)
	var last: Dictionary = queue.diagnostics().back()
	record.call(invalid_result.value == 1 and last.get("code") == GmgfCommandQueue.INVALID_CONSUMER_RESULT,
		"F019-A2 消费者缺少结果时留痕 delivered=%s entry=%s" % [invalid_result.value, last])


static func _check_diagnostics(record: Callable) -> void:
	var queue: GmgfCommandQueue = GmgfCommandQueue.new()
	var command: GmgfCommand = GmgfCommand.new(&"first", &"actor-42", &"target-17")
	var original: WeakRef = weakref(command)
	queue.submit(command)
	command.action = &"changed"
	command.submitter_id = &"changed-actor"
	command.target_id = &"changed-target"
	command = null
	var retained: Variant = original.get_ref()
	record.call(retained == null, "F019-A3 队列只持有值快照 original_ref=%s" % [retained])
	var received: Array[StringName] = []
	queue.tick(func(delivered: GmgfCommand) -> GmgfResult:
		received.append_array([delivered.action, delivered.submitter_id, delivered.target_id])
		delivered.target_id = &"consumer-change"
		return GmgfResult.success(null)
	)
	record.call(received == [&"first", &"actor-42", &"target-17"],
		"F019-A3 交付保留提交时的三个 ID ids=%s" % [received])
	var trace: Array[Dictionary] = queue.diagnostics()
	var expected: Dictionary = {
		"action": &"first", "sequence": 1, "submitter_id": &"actor-42", "target_id": &"target-17",
		"stage": &"accepted", "code": GmgfResult.OK,
	}
	record.call(trace.size() == 2 and trace[0] == expected,
		"F019-A3 接纳诊断还原提交者与目标 trace=%s" % [trace])
	expected["stage"] = &"consumed"
	record.call(trace.size() == 2 and trace[1] == expected,
		"F019-A3 消费诊断还原提交者与目标 trace=%s" % [trace])
	if not trace.is_empty():
		trace[0]["target_id"] = &"changed-trace"
	trace.clear()
	var fresh: Array[Dictionary] = queue.diagnostics()
	record.call(fresh.size() == 2 and fresh[0].get("target_id") == &"target-17",
		"F019-A3 诊断副本可独立修改 trace=%s" % [fresh])
	queue.submit(GmgfCommand.new(&"", &"actor-7", &"target-9"))
	var rejected: Dictionary = queue.diagnostics().back()
	record.call(rejected.get("stage") == &"rejected" and rejected.get("code") == GmgfResult.MISSING_FIELD
		and rejected.get("submitter_id") == &"actor-7" and rejected.get("target_id") == &"target-9",
		"F019-A3 拒绝诊断保留已知身份 entry=%s" % [rejected])
	for index: int in range(33):
		queue.submit(GmgfCommand.new(&"next", &"actor-42", &"target-17"))
	var bounded: Array[Dictionary] = queue.diagnostics()
	var range_start: int = bounded[0]["sequence"] if not bounded.is_empty() else -1
	var range_end: int = bounded.back()["sequence"] if not bounded.is_empty() else -1
	record.call(bounded.size() == 32 and range_start == 4 and range_end == 35,
		"F019-A3 诊断保留最近 32 条 size=%d first=%d last=%d" % [bounded.size(), range_start, range_end])


static func _check_disposal(record: Callable) -> void:
	var queue: GmgfCommandQueue = GmgfCommandQueue.new()
	var other: GmgfCommandQueue = GmgfCommandQueue.new()
	var command: GmgfCommand = GmgfCommand.new(&"first", &"actor-1", &"target-1")
	queue.submit(command)
	queue.submit(command)
	var other_submission: GmgfResult = other.submit(command)
	var deliveries: Array[StringName] = []
	var result: GmgfResult = queue.tick(func(delivered: GmgfCommand) -> GmgfResult:
		deliveries.append(delivered.action)
		queue.dispose()
		return GmgfResult.success(null)
	)
	record.call(not result.ok and result.code == GmgfCommandQueue.DISPOSED and deliveries == [&"first"],
		"F019 释放中止当前批次 code=%s deliveries=%s" % [result.code, deliveries])
	queue.dispose()
	var trace_size: int = queue.diagnostics().size()
	var pending: int = queue.pending_count()
	record.call(trace_size == 0 and pending == 0,
		"F019 重复释放后无待处理项和诊断 pending=%d trace_size=%d" % [pending, trace_size])
	var rejected: GmgfResult = queue.submit(command)
	var stopped: GmgfResult = queue.tick(Callable())
	record.call(rejected.code == GmgfCommandQueue.DISPOSED and stopped.code == GmgfCommandQueue.DISPOSED,
		"F019 关闭后拒绝提交与 tick submit=%s tick=%s" % [rejected.code, stopped.code])
	var other_pending: int = other.pending_count()
	record.call(other_submission.value == 1 and other_pending == 1 and other.diagnostics().size() == 1,
		"F019 队列实例隔离 other_sequence=%s other_pending=%d other_trace=%d" % [
			other_submission.value, other_pending, other.diagnostics().size(),
		])
