extends RefCounted

const RecordingState = preload("res://tests/support/fsm_fixtures/recording_state.gd")
const A: StringName = &"a"
const B: StringName = &"b"
const C: StringName = &"c"
const D: StringName = &"d"
const GO: StringName = &"go"


static func run(record: Callable) -> void:
	_registration(record)
	_single_transition(record)
	_guards_and_priority(record)
	_dispatch_order(record)
	_queue_limit_and_history(record)
	_steps_and_reentry(record)
	_callback_errors(record)


static func _registration(record: Callable) -> void:
	var calls: Array = []
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	_code(record, machine.request(GO), &"not_running", "未启动不接受请求")
	_code(record, machine.start(A), &"no_state", "空机器不能启动")
	_code(record, machine.add_state(&"", GmgfState.new()), &"no_state", "状态 ID 不能为空")
	_code(record, machine.add_state(A, null), &"no_state", "状态实例不能为空")
	var original: RecordingState = RecordingState.new(A, calls)
	var replacement: RecordingState = RecordingState.new(B, calls)
	_code(record, machine.add_state(A, original), &"ok", "登记首个状态")
	_code(record, machine.add_state(A, replacement), &"duplicate_state", "重复 ID 拒绝覆盖")
	_code(record, machine.start(B), &"unknown_state", "拒绝未知初始状态")
	var unknown_from: GmgfTransition = GmgfTransition.create(B, A, GO)
	var unknown_to: GmgfTransition = GmgfTransition.create(A, B, GO)
	_code(record, machine.add_transition(unknown_from), &"unknown_transition_state", "拒绝未知来源")
	_code(record, machine.add_transition(unknown_to), &"unknown_transition_state", "拒绝未知目标")
	_code(record, machine.add_state(B, replacement), &"ok", "登记第二个状态")
	_code(record, machine.add_transition(unknown_from), &"ok", "先前拒绝的来源转换未入表")
	_code(record, machine.add_transition(unknown_to), &"ok", "先前拒绝的目标转换未入表")
	_code(record, machine.add_transition(GmgfTransition.create(A, A, GO), true),
		&"duplicate_transition", "来源、触发器及优先级重复时目标差异无效")
	var same: GmgfTransition = GmgfTransition.create(A, A, &"repeat")
	_code(record, machine.add_transition(same), &"self_transition_forbidden", "自转换默认拒绝")
	_code(record, machine.add_transition(same, true), &"ok", "显式允许自转换")
	_code(record, machine.start(A), &"ok", "启动登记的原始状态")
	_equal(record, calls, [[1, A, &"can_enter", null], [2, A, &"enter", null]], "重复登记后的实际回调")
	_equal(record, machine.is_running(), true, "启动后运行标志")
	_code(record, machine.start(B), &"state_error", "运行中不能再次启动")
	_equal(record, machine.current(), A, "再次启动未替换当前状态")
	_code(record, machine.request(&"repeat"), &"ok", "自转换请求入队")
	var flushed: GmgfResult = machine.flush()
	_code(record, flushed, &"ok", "显式登记的自转换成功")
	_equal(record, calls.slice(2), [
		[3, A, &"can_enter", null], [4, A, &"exit", null], [5, A, &"enter", null],
	], "自转换重新进入同一状态")
	_equal(record, machine.current(), A, "自转换后的当前状态")


static func _single_transition(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var calls: Array = []
	machine.add_state(A, RecordingState.new(A, calls))
	machine.add_state(B, RecordingState.new(B, calls))
	var guard: Callable = func(_context: Variant) -> bool: return true
	var transition: GmgfTransition = GmgfTransition.create(A, B, GO, guard, 4)
	transition.context = {"kind": "default"}
	var explicit: Dictionary = {"kind": "request", "nested": [7]}
	var definition: Dictionary = transition.materialize(explicit)
	record.call(definition.size() == 6 and definition.has_all(["from", "to", "trigger", "guard", "priority", "context"]),
		"物化记录的六个键实际为 %s" % [definition])
	_equal(record, definition, {
		"from": A, "to": B, "trigger": GO, "guard": guard, "priority": 4, "context": explicit,
	}, "物化定义的六字段实际值")
	_equal(record, transition.materialize(null)["context"], transition.context, "物化默认上下文")
	machine.add_transition(transition)
	transition.to_state = A
	transition.priority = 99
	var initial: Dictionary = {"kind": "start"}
	_code(record, machine.start(A, initial), &"ok", "携带上下文启动")
	var entered: Array = calls[1]
	record.call(is_same(entered[3], initial), "初始 enter 收到原上下文引用，实际为 %s" % [entered])
	_equal(record, machine.history(), [], "初始进入不计转换")
	_equal(record, machine.has_method(&"set_current"), false, "无 set_current 方法")
	var getter: Callable = machine.get(&"current")
	machine.set(&"current", B)
	machine.set(&"_current", B)
	_equal(record, [machine.get(&"current"), machine.get(&"_current"), machine.current()],
		[getter, null, A], "写入 current 与 _current 后方法和状态保持原值")
	_code(record, machine.request(GO, explicit), &"ok", "单跳请求入队")
	_equal(record, machine.current(), A, "入队后当前状态仍为来源")
	_equal(record, calls.size(), 2, "入队阶段没有执行回调")
	var result: GmgfResult = machine.flush()
	_code(record, result, &"ok", "单跳消化")
	_equal(record, machine.current(), B, "消化后当前状态为目标")
	_equal(record, result.value, [definition], "已登记转换不受定义字段重新赋值影响")
	_equal(record, calls.slice(2), [
		[3, B, &"can_enter", explicit], [4, A, &"exit", null], [5, B, &"enter", explicit],
	], "转换回调实际序号，exit 严格早于 enter")
	record.call(is_same(calls[4][3], explicit), "目标 enter 收到原请求上下文引用，实际为 %s" % [calls[4]])
	var prior_calls: Array = calls.duplicate()
	var empty: GmgfResult = machine.flush()
	_code(record, empty, &"ok", "空队列消化成功")
	_equal(record, empty.value, [], "空队列返回空记录数组")
	_equal(record, calls, prior_calls, "空队列无回调副作用")
	_equal(record, machine.history(), [definition], "空队列不改历史")
	machine.request(&"pending")
	_code(record, machine.stop(), &"ok", "停止状态机")
	_equal(record, calls[-1], [6, B, &"exit", null], "停止退出当前状态")
	_equal(record, [machine.current(), machine.is_running()], [&"", false], "停止清空当前状态")
	_code(record, machine.request(GO), &"not_running", "停止后拒绝请求")
	_code(record, machine.stop(), &"ok", "重复停止成功")
	_equal(record, calls.size(), 6, "重复停止不再次退出")
	_equal(record, machine.flush().value, [], "停止后无遗留请求")
	_equal(record, machine.history(), [definition], "停止保留成功历史")


static func _guards_and_priority(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var calls: Array = []
	var guarded: Array = []
	var target: RecordingState = RecordingState.new(C, calls)
	machine.add_state(A, RecordingState.new(A, calls))
	machine.add_state(B, RecordingState.new(B, calls))
	machine.add_state(C, target)
	var low: Callable = func(_value: Variant) -> bool:
		guarded.append("low")
		return true
	var high: Callable = func(value: Variant) -> bool:
		guarded.append(value)
		return value == "allow"
	_code(record, machine.add_transition(GmgfTransition.create(A, B, GO, low, -5)),
		&"ok", "登记低优先级候选")
	var preferred: GmgfTransition = GmgfTransition.create(A, C, GO, high, -2)
	preferred.context = "allow"
	_code(record, machine.add_transition(preferred), &"ok", "同来源触发器允许不同优先级")
	machine.start(A)
	machine.request(GO, "reject")
	var rejected: GmgfResult = machine.flush()
	_code(record, rejected, &"guard_rejected", "高优先级守卫拒绝")
	_equal(record, rejected.value, [], "守卫拒绝无转换记录")
	_equal(record, [machine.current(), machine.history(), calls.size()],
		[A, [], 2], "守卫拒绝保留状态和历史且不调用进入退出")
	_equal(record, guarded, ["reject"], "高优先级守卫拒绝后不回退到低优先级")
	target.allow_entry = false
	machine.request(GO)
	_code(record, machine.flush(), &"guard_rejected", "目标 can_enter 可拒绝转换")
	_equal(record, calls[-1], [3, C, &"can_enter", "allow"], "can_enter 收到默认上下文")
	_equal(record, machine.current(), A, "目标拒绝后来源仍活跃")
	target.allow_entry = true
	_code(record, machine.request(&"unmatched"), &"ok", "未知触发器也先入队")
	_code(record, machine.flush(), &"no_matching_transition", "消化时报告未知触发器")
	_equal(record, machine.current(), A, "无匹配触发器保持来源")
	machine.request(GO)
	var chosen: GmgfResult = machine.flush()
	_code(record, chosen, &"ok", "默认上下文使高优先级候选通过")
	_equal(record, chosen.value, [preferred.materialize(null)], "记录表明选中优先级较大的候选")
	_equal(record, machine.current(), C, "落在高优先级候选目标")
	_equal(record, guarded, ["reject", "allow", "allow"], "守卫收到请求及默认上下文")


static func _dispatch_order(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var calls: Array = []
	for id: StringName in [A, B, C, D]:
		machine.add_state(id, RecordingState.new(id, calls))
	machine.add_transition(GmgfTransition.create(A, B, &"first", Callable(), 1))
	machine.add_transition(GmgfTransition.create(A, D, &"second", Callable(), 9))
	machine.add_transition(GmgfTransition.create(A, C, &"urgent", Callable(), 10))
	machine.add_transition(GmgfTransition.create(C, B, &"first", Callable(), 3))
	machine.add_transition(GmgfTransition.create(C, D, &"second", Callable(), 3))
	machine.add_transition(GmgfTransition.create(B, D, &"second", Callable(), -1))
	machine.start(A)
	var codes: Array[StringName] = [
		machine.request(&"first").code, machine.request(&"second").code, machine.request(&"urgent").code,
	]
	_equal(record, codes, [&"ok", &"ok", &"ok"], "同帧三个请求入队结果")
	_equal(record, [machine.current(), calls.size()], [A, 2], "同帧入队期间无切换")
	var result: GmgfResult = machine.flush()
	_code(record, result, &"ok", "同帧三个请求均已成功消化")
	var sequence: Array = []
	for item: Dictionary in result.value:
		sequence.append([item["from"], item["to"], item["trigger"], item["priority"]])
	_equal(record, sequence, [
		[A, C, &"urgent", 10], [C, B, &"first", 3], [B, D, &"second", -1],
	], "逐跳重算优先级，同级按到达顺序")
	_equal(record, calls.slice(2), [
		[3, C, &"can_enter", null], [4, A, &"exit", null], [5, C, &"enter", null],
		[6, B, &"can_enter", null], [7, C, &"exit", null], [8, B, &"enter", null],
		[9, D, &"can_enter", null], [10, B, &"exit", null], [11, D, &"enter", null],
	], "同帧实际进入退出序号")
	_equal(record, machine.current(), D, "整批最终当前状态")


static func _queue_limit_and_history(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	machine.add_state(A, GmgfState.new())
	machine.add_transition(GmgfTransition.create(A, A, GO), true)
	machine.start(A)
	_equal(record, GmgfStateMachine.MAX_PENDING, 8, "队列上限常量")
	var queued: Array[StringName] = []
	for index: int in range(8):
		queued.append(machine.request(GO, {"index": index}).code)
	_equal(record, queued, [&"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok"], "前八项入队码")
	_code(record, machine.request(GO, {"index": 8}), &"queue_full", "第九项被拒绝")
	var initial: GmgfResult = machine.flush()
	_code(record, initial, &"ok", "队列满后仍能消化已接受请求")
	var contexts: Array[int] = []
	for item: Dictionary in initial.value:
		contexts.append(item["context"]["index"])
	_equal(record, contexts, range(8), "队列满时接受的实际执行序号")
	initial.value[0]["context"] = {"index": -1}
	_equal(record, machine.history()[0]["context"]["index"], 0, "给返回记录的字段重新赋值不改历史")
	var remaining: Array[Array] = []
	for index: int in range(8, 40):
		remaining.append([machine.request(GO, {"index": index}).code, machine.flush().code])
	var expected: Array[Array] = []
	expected.resize(32)
	expected.fill([&"ok", &"ok"])
	_equal(record, remaining, expected, "剩余三十二次入队及消化的结果")
	var snapshot: Array = machine.history()
	_equal(record, snapshot.size(), 32, "运行四十次后的历史上限")
	contexts.clear()
	for item: Dictionary in snapshot:
		contexts.append(item["context"]["index"])
	_equal(record, contexts, range(8, 40), "历史按提交顺序保留最近三十二条")
	snapshot[0]["context"] = {"index": -1}
	snapshot.clear()
	_equal(record, [machine.history().size(), machine.history()[0]["context"]["index"]],
		[32, 8], "修改读取的历史副本无效")


static func _steps_and_reentry(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var calls: Array = []
	var reentry: Array = []
	machine.add_state(A, RecordingState.new(A, calls))
	var target: RecordingState = RecordingState.new(B, calls)
	machine.add_state(B, target)
	machine.add_state(C, RecordingState.new(C, calls))
	machine.add_transition(GmgfTransition.create(A, B, GO))
	machine.add_transition(GmgfTransition.create(B, C, &"next"))
	target.hooks[&"enter"] = func() -> void:
		reentry.append([machine.current(), machine.request(&"next").code, machine.flush().code, machine.stop().code])
	machine.tick(0.25)
	machine.physics_tick(0.5)
	_equal(record, calls, [], "停止时不转发帧更新")
	machine.start(A)
	target.transition_requested.emit(B)
	_equal(record, machine.flush().value, [], "默认信号无机器队列桥接")
	machine.request(GO)
	machine.physics_tick(0.125)
	_equal(record, [machine.current(), calls[-1]], [A, [3, A, &"physics_update", 0.125]], "物理更新转发给当前状态")
	machine.tick(0.25)
	target.hooks.clear()
	_equal(record, reentry, [[A, &"ok", &"state_error", &"state_error"]], "进入时可入队，重入消化和停止被拒绝")
	_equal(record, [machine.current(), calls[-1]], [B, [7, B, &"update", 0.25]], "tick 先切换后更新目标")
	machine.request(&"missing")
	var mixed: GmgfResult = machine.flush()
	_code(record, mixed, &"no_matching_transition", "混合批次报告无匹配请求")
	_equal(record, mixed.value, [GmgfTransition.create(B, C, &"next").materialize(null)],
		"混合批次保留回调重入请求的成功转换")
	_equal(record, [machine.current(), mixed.errors.size()], [C, 1], "混合批次的最终状态和诊断条数")


static func _callback_errors(record: Callable) -> void:
	# 保留真实引擎错误，用独立进程验证后续请求和诊断，主 runner 仍能约束意外错误。
	var output: Array = []
	var exit_code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/support/fsm_fixtures/callback_error_check.gd",
	], output, true)
	var log: String = "".join(output)
	_equal(record, exit_code, 0, "脚本错误隔离进程退出码")
	_equal(record, log.count("SCRIPT ERROR: Assertion failed:"), 7, "真实断言错误数量")
	_equal(record, log.count("ERROR:"), 7, "隔离进程引擎错误总数")
	var warnings: Array[String] = []
	for line: String in log.split("\n"):
		if line.begins_with("FSM_ERROR_CHECK "):
			var fields: PackedStringArray = line.strip_edges().split(" ", false, 2)
			var observation: String = Marshalls.base64_to_utf8(fields[2]) if fields.size() == 3 else line
			record.call(fields.size() == 3 and fields[1] == "PASS", observation)
		if line.contains("WARNING: state_error"):
			warnings.append(line.strip_edges().get_slice(" ", 3))
	_equal(record, log.count("FSM_ERROR_CHECK "), 23, "隔离进程子断言数量")
	_equal(record, warnings, ["update", "physics_update"], "无返回值更新入口的 state_error 回调位置")


static func _code(record: Callable, result: GmgfResult, expected: StringName, label: String) -> void:
	record.call(result.code == expected and result.ok == (expected == &"ok"),
		"%s，实际 ok=%s code=%s message=%s" % [label, result.ok, result.code, result.message])


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际为 %s" % [label, str(actual)])
