extends RefCounted

const RecordingState = preload("res://tests/support/stack_fixtures/recording_state.gd")
const ResumingState = preload("res://tests/support/stack_fixtures/resuming_state.gd")
const AwaitingState = preload("res://tests/support/stack_fixtures/awaiting_state.gd")


class Fixture:
	var machine: GmgfStackMachine = GmgfStackMachine.new()
	var trace: Array[String] = []
	var check: Callable

	func _init(record: Callable) -> void:
		check = record

	func add(id: StringName, can_resume: bool = true) -> RecordingState:
		var state: RecordingState = ResumingState.new(id, trace) if can_resume else RecordingState.new(id, trace)
		state.machine = weakref(machine)
		check.call(machine.add_state(id, state).ok, "登记状态 %s" % id)
		return state


static func run(check: Callable) -> void:
	_lifecycle(check)
	_default_resume_and_rejections(check)
	_capacity_and_stop(check)
	_deferred_push(check)
	_top_transitions(check)
	_async_lifecycle(check)
	_callback_failures(check)


static func _lifecycle(check: Callable) -> void:
	var fixture: Fixture = Fixture.new(check)
	var stack: GmgfStackMachine = fixture.machine
	var base: ResumingState = fixture.add(&"base") as ResumingState
	var overlay: ResumingState = fixture.add(&"overlay") as ResumingState
	var modal: RecordingState = fixture.add(&"modal")
	check.call(stack.start(&"base", "初始上下文").ok, "启动底层")
	check.call(stack.depth() == 1, "启动深度为 1")
	check.call(stack.top() == &"base", "初始栈顶为底层")
	check.call(stack.snapshot().size() == 1, "初始快照只有一层")
	check.call(base.enter_contexts == ["初始上下文"], "初始上下文传给 enter")
	var base_token: int = base.token
	check.call(stack.is_token_valid(base_token), "底层 enter 捕获的 token 有效")

	var layers: Array[StringName] = [&"overlay", &"modal"]
	var ordered_ids: Array[StringName] = [&"base"]
	var sequence: Array[String] = ["base.enter"]
	for id: StringName in layers:
		var context: String = "压栈 %s" % id
		var pushed: GmgfResult = stack.push(id, context)
		sequence.append("%s.exit" % ordered_ids.back())
		sequence.append("%s.enter" % id)
		ordered_ids.append(id)
		check.call(pushed.ok, "压栈 %s 成功" % id)
		check.call(stack.depth() == ordered_ids.size(), "压栈后深度为 %d" % ordered_ids.size())
		check.call(stack.snapshot() == ordered_ids, "压栈后底→顶 %s" % [stack.snapshot()])
		check.call(fixture.trace == sequence, "压栈实际调用序列 %s" % [fixture.trace])
		_check_record(check, pushed, id, context, ordered_ids.size())
	check.call(base.exit_count == 1 and overlay.enter_contexts.size() == 1,
		"首次压栈底层 exit=%d，临时层 enter=%d" % [base.exit_count, overlay.enter_contexts.size()])
	check.call(not stack.is_token_valid(base_token), "压栈退出底层时撤销原 token")
	check.call(stack.is_token_valid(modal.token), "最上层 enter 捕获的 token 有效")
	var external: Array[StringName] = stack.snapshot()
	external.append(&"external")
	check.call(external.size() == 4 and stack.snapshot() == ordered_ids,
		"改过的快照 %s，重新读取 %s" % [external, stack.snapshot()])

	var returning: Array[ResumingState] = [overlay, base]
	var leaving: Array[RecordingState] = [modal, overlay]
	for index: int in range(returning.size()):
		var resumed: ResumingState = returning[index]
		var departed: RecordingState = leaving[index]
		var old_token: int = departed.token
		var context: String = "恢复 %s" % resumed.id
		var popped: GmgfResult = stack.pop(context)
		ordered_ids.pop_back()
		sequence.append("%s.exit" % departed.id)
		sequence.append("%s.resume" % resumed.id)
		check.call(popped.ok, "弹出 %s 成功" % departed.id)
		check.call(fixture.trace == sequence, "弹栈实际调用序列 %s" % [fixture.trace])
		check.call(stack.snapshot() == ordered_ids and stack.top() == resumed.id,
			"弹栈后底→顶 %s" % [stack.snapshot()])
		check.call(resumed.enter_contexts.size() == 1 and resumed.resume_contexts == [context],
			"%s 恢复后的 enter=%d，resume=%d" % [resumed.id, resumed.enter_contexts.size(), resumed.resume_contexts.size()])
		check.call(not stack.is_token_valid(old_token), "已弹出 %s 的 token %d 失效" % [departed.id, old_token])
		check.call(stack.is_token_valid(resumed.token), "恢复的 %s 持有新有效 token %d" % [resumed.id, resumed.token])
		_check_record(check, popped, resumed.id, context, ordered_ids.size())
	check.call(base.token != base_token and not stack.is_token_valid(base_token), "恢复没有复用底层进入时的 token")
	stack.tick(0.25)
	check.call(base.updates == [0.25] and overlay.updates.is_empty() and modal.updates.is_empty(),
		"恢复后 tick 仅更新底层，计数 %s" % [[base.updates.size(), overlay.updates.size(), modal.updates.size()]])
	check.call(stack.stop().ok, "生命周期验证后停机")


static func _default_resume_and_rejections(check: Callable) -> void:
	var fixture: Fixture = Fixture.new(check)
	var stack: GmgfStackMachine = fixture.machine
	var base: RecordingState = fixture.add(&"base", false)
	var overlay: RecordingState = fixture.add(&"overlay")
	_check_code(check, stack.pop(), &"stack_underflow", "停机时拒绝弹栈")
	_check_code(check, stack.push(&"overlay"), &"not_running", "启动前拒绝压栈")
	check.call(stack.start(&"base", "首次进入").ok, "启动使用默认 resume 的状态")
	_check_code(check, stack.start(&"overlay"), &"state_error", "拒绝重复启动")
	_check_code(check, stack.add_state(&"base", overlay), &"duplicate_state", "普通机拒绝重复登记")
	_check_code(check, stack.pop(), &"stack_underflow", "底层不可弹出")
	_check_code(check, stack.push(&"missing"), &"unknown_stack_state", "拒绝未知压栈 ID")
	overlay.allowed = false
	_check_code(check, stack.push(&"overlay"), &"guard_rejected", "压栈目标 can_enter 拒绝")
	check.call(stack.snapshot() == [&"base"] and fixture.trace == ["base.enter"],
		"拒绝后栈与回调保持原样 %s / %s" % [stack.snapshot(), fixture.trace])
	check.call(stack.is_token_valid(base.token), "压栈目标拒绝时保留原 token")
	overlay.allowed = true
	check.call(stack.push(&"overlay").ok, "目标放行后可压栈")
	check.call(stack.pop("默认恢复").ok, "默认 resume 状态可恢复")
	check.call(base.enter_contexts == ["首次进入", "默认恢复"],
		"默认 resume 退化为 enter，次数=%d，上下文=%s" % [base.enter_contexts.size(), base.enter_contexts])
	check.call(fixture.trace == ["base.enter", "base.exit", "overlay.enter", "overlay.exit", "base.enter"],
		"默认恢复的实际序列 %s" % [fixture.trace])
	check.call(stack.stop().ok, "退化路径验证后停机")


static func _capacity_and_stop(check: Callable) -> void:
	var fixture: Fixture = Fixture.new(check)
	var stack: GmgfStackMachine = fixture.machine
	var states: Array[RecordingState] = []
	for index: int in range(9):
		states.append(fixture.add(StringName("frame_%d" % index)))
	check.call(GmgfStackMachine.MAX_DEPTH == 8, "栈深上限为 8")
	check.call(stack.start(states[0].id).ok, "启动容量验证栈")
	var expected: Array[StringName] = [states[0].id]
	for index: int in range(1, 8):
		var state: RecordingState = states[index]
		var previous: RecordingState = states[index - 1]
		var first_call: int = fixture.trace.size()
		var pushed: GmgfResult = stack.push(state.id)
		expected.append(state.id)
		check.call(pushed.ok and stack.snapshot() == expected, "容量验证第 %d 层 %s" % [index + 1, stack.snapshot()])
		check.call(fixture.trace.slice(first_call) == ["%s.exit" % previous.id, "%s.enter" % state.id],
			"第 %d 层实际压栈序列 %s" % [index + 1, fixture.trace.slice(first_call)])
	var trace_before: Array[String] = fixture.trace.duplicate()
	_check_code(check, stack.push(states[8].id), &"stack_overflow", "拒绝第 9 层")
	check.call(stack.snapshot() == expected and stack.snapshot().size() == 8 and stack.top() == states[7].id,
		"溢出后仍为八层，栈顶 %s，快照 %s" % [stack.top(), stack.snapshot()])
	check.call(fixture.trace == trace_before, "溢出没有执行回调")
	var exit_counts: Array[int] = []
	var expected_stop: Array[String] = []
	for index: int in range(7, -1, -1):
		exit_counts.append(states[index].exit_count)
		expected_stop.append("%s.exit" % states[index].id)
	check.call(stack.stop().ok, "停止八层栈")
	for index: int in range(7, -1, -1):
		check.call(states[index].exit_count == exit_counts[7 - index] + 1,
			"停止时 %s 的 exit 正好增加一次" % states[index].id)
	var stopped: Array[String] = fixture.trace.slice(trace_before.size())
	check.call(stopped == expected_stop, "停止的实际退出顺序 %s" % [stopped])
	check.call(stack.top() == &"" and stack.depth() == 0 and stack.snapshot().is_empty(), "停止清空栈")
	check.call(stack.stop().ok and fixture.trace.slice(trace_before.size()) == stopped, "再次停止不调用 exit")
	check.call(stack.start(states[0].id).ok and stack.depth() == 1, "停止后保留登记，支持重启")
	check.call(stack.stop().ok, "容量与停止验证后停机")


static func _deferred_push(check: Callable) -> void:
	var fixture: Fixture = Fixture.new(check)
	var stack: GmgfStackMachine = fixture.machine
	var base: ResumingState = fixture.add(&"base") as ResumingState
	var overlay: RecordingState = fixture.add(&"overlay")
	var queued: RecordingState = fixture.add(&"queued")
	var outcomes: Array[GmgfResult] = []
	var observed: Array[int] = []
	overlay.on_exit = func() -> void:
		outcomes.append(stack.push(&"queued", "退出回调"))
		observed.append(stack.depth())
	base.on_resume = func() -> void:
		outcomes.append(stack.flush())
		observed.append(stack.depth())
	check.call(stack.start(&"base").ok and stack.push(&"overlay").ok, "启动弹栈重入验证")
	check.call(stack.pop("弹栈重入").ok, "回调中请求压栈时弹栈正常返回")
	overlay.on_exit = Callable()
	base.on_resume = Callable()
	check.call(outcomes.size() == 2 and outcomes[0].ok and outcomes[0].value == null,
		"退出回调中的 push 只返回入队确认")
	check.call(outcomes.size() == 2 and outcomes[1].code == &"state_error", "恢复回调不能递归 flush")
	check.call(observed == [2, 2] and stack.snapshot() == [&"base"] and queued.enter_contexts.is_empty(),
		"回调观察到的深度 %s，弹栈完成后的快照 %s" % [observed, stack.snapshot()])
	var batch: GmgfResult = stack.flush()
	check.call(batch.ok and batch.value.size() == 1, "下次 flush 提交一条待压栈项")
	check.call(batch.value == [{"state": &"queued", "context": "退出回调", "depth": 2}],
		"待压栈项实际提交记录 %s" % [batch.value])
	check.call(stack.snapshot() == [&"base", &"queued"] and queued.enter_contexts == ["退出回调"],
		"下一轮实际压栈，目标只进入一次")
	check.call(stack.flush().value.is_empty(), "再次 flush 无重复压栈")
	queued.on_exit = func() -> void:
		outcomes.append(stack.push(&"overlay"))
	check.call(stack.stop().ok, "停止带回调的临时层")
	queued.on_exit = Callable()
	check.call(outcomes.size() == 3 and outcomes.back().code == &"reentrant_push",
		"停止期间重入 push 返回 reentrant_push")


static func _top_transitions(check: Callable) -> void:
	var fixture: Fixture = Fixture.new(check)
	var stack: GmgfStackMachine = fixture.machine
	var base: RecordingState = fixture.add(&"base")
	var overlay: RecordingState = fixture.add(&"overlay")
	var advanced: RecordingState = fixture.add(&"advanced")
	var destination: RecordingState = fixture.add(&"destination")
	check.call(stack.add_transition(GmgfTransition.create(base.id, destination.id, &"lower_only")).ok,
		"登记仅在底层匹配的触发器")
	check.call(stack.add_transition(GmgfTransition.create(overlay.id, advanced.id, &"advance")).ok,
		"登记栈顶转换")
	var repeat: GmgfTransition = GmgfTransition.create(advanced.id, advanced.id, &"repeat")
	_check_code(check, stack.add_transition(repeat), &"self_transition_forbidden", "转发普通机自转换检查")
	check.call(stack.add_transition(repeat, true).ok, "普通机显式允许自转换")
	check.call(stack.start(base.id).ok, "启动栈顶转换验证")
	check.call(stack.request(&"lower_only", 7).ok, "底层请求入队后暂未消化")
	check.call(stack.push(overlay.id).ok, "挂起尚有待处理请求的底层")
	check.call(stack.request(&"lower_only").ok, "当前栈顶接受入队")
	var unmatched: GmgfResult = stack.flush()
	_check_code(check, unmatched, &"no_matching_transition", "当前栈顶无匹配时拒绝")
	check.call(unmatched.value.is_empty() and stack.snapshot() == [&"base", &"overlay"] and destination.enter_contexts.is_empty(),
		"同名触发器没有冒泡到底层")
	check.call(stack.request(&"advance", 42).ok and stack.top() == overlay.id, "栈顶 request 只入队")
	var advanced_batch: GmgfResult = stack.flush()
	check.call(advanced_batch.ok and advanced_batch.value.size() == 1, "普通机消化栈顶转换")
	check.call(stack.snapshot() == [&"base", &"advanced"] and advanced.enter_contexts == [42],
		"普通转换更新栈顶及快照，并交付上下文")
	check.call(stack.request(&"repeat").ok, "栈顶自转换入队")
	stack.tick(0.5)
	check.call(advanced.enter_contexts == [42, null] and advanced.updates == [0.5] and overlay.updates.is_empty(),
		"tick 先处理栈顶转换，再更新栈顶一次")
	check.call(stack.pop().ok and stack.top() == base.id, "弹栈恢复底层")
	var lower_batch: GmgfResult = stack.flush()
	check.call(lower_batch.ok and lower_batch.value.size() == 1 and stack.top() == destination.id
		and destination.enter_contexts == [7], "恢复后继续处理底层原有的待处理请求")
	check.call(stack.stop().ok, "栈顶转换验证后停机")


static func _async_lifecycle(check: Callable) -> void:
	var fixture: Fixture = Fixture.new(check)
	var stack: GmgfStackMachine = fixture.machine
	var base: AwaitingState = AwaitingState.new(&"base", fixture.trace)
	var overlay: AwaitingState = AwaitingState.new(&"overlay", fixture.trace)
	base.machine = weakref(stack)
	overlay.machine = weakref(stack)
	check.call(stack.add_state(base.id, base).ok and stack.add_state(overlay.id, overlay).ok, "登记异步状态")
	check.call(stack.start(base.id).ok and stack.push(overlay.id).ok, "进入并挂起两个异步回调")
	check.call(stack.pop("恢复异步底层").ok, "默认 resume 恢复异步 enter")
	overlay.release.emit()
	base.release.emit()
	check.call(base.enter_contexts == [null, "恢复异步底层"] and base.writes == 1 and base.blocked == 1,
		"底层两次异步进入的写入与拦截各一次，实际 [%d, %d]" % [base.writes, base.blocked])
	check.call(overlay.writes == 0 and overlay.blocked == 1,
		"弹出的临时层异步写入被拦截，实际 [%d, %d]" % [overlay.writes, overlay.blocked])
	check.call(stack.stop().ok, "异步生命周期验证后停机")


static func _callback_failures(check: Callable) -> void:
	# 在子进程制造真实脚本错误，主入口继续把意外的脚本错误判为失败。
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/support/stack_fixtures/callback_error_check.gd",
	], output, true)
	var log: String = str(output.front()) if not output.is_empty() else ""
	var passed: bool = code == 0 and log.contains("STACK_CALLBACK_ERRORS failed=0")
	check.call(passed, "栈回调故障子进程退出 %d" % code)
	var expected: bool = log.count("SCRIPT ERROR:") == 2 and log.count("STACK_CALLBACK true") == 11
	check.call(expected, "子进程执行 11 个检查，捕获两条预期脚本错误")
	if passed and expected:
		for line: String in log.split("\n"):
			if line.begins_with("STACK_TRACE "):
				print(line.strip_edges())
	else:
		print(log)


static func _check_record(check: Callable, result: GmgfResult, id: StringName, context: Variant, depth: int) -> void:
	check.call(result.value == {"state": id, "context": context, "depth": depth},
		"栈操作实际记录 %s" % [result.value])


static func _check_code(check: Callable, result: GmgfResult, code: StringName, message: String) -> void:
	check.call(not result.ok and result.code == code and result.errors.size() == 1 and result.errors[0].code == code,
		"%s，实际诊断 %s" % [message, result.code])
