extends RefCounted

const AwaitingState = preload("res://tests/support/fsm_async_fixtures/awaiting_state.gd")
const RuntimeState = preload("res://tests/support/fsm_async_fixtures/runtime_state.gd")
const A: StringName = &"a"
const B: StringName = &"b"
const GO: StringName = &"go"


static func run(tree: SceneTree, record: Callable) -> void:
	await _awaited_write(tree, record, true)
	await _awaited_write(tree, record, false)
	_token_lifecycle(record)
	await _frame_updates(tree, record)
	_queue_batches(record)
	_callback_errors(record)


static func _awaited_write(tree: SceneTree, record: Callable, leave: bool) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var awaiting: AwaitingState = AwaitingState.new(tree, machine)
	var label: String = "提前退出" if leave else "持续运行"
	_equal(record, [machine.add_state(A, awaiting).code, machine.add_state(B, GmgfState.new()).code,
		machine.add_transition(GmgfTransition.create(A, B, GO)).code], [&"ok", &"ok", &"ok"], "%s夹具登记" % label)
	_equal(record, machine.start(A).code, &"ok", "%s时 start 无需等待两帧" % label)
	var old_token: int = machine.active_token()
	_equal(record, [old_token > 0, awaiting.entered_token == old_token, machine.is_token_valid(old_token)],
		[true, true, true], "%s的进入 token 已提交（%d）" % [label, old_token])
	_equal(record, awaiting.valid_in_enter, false, "%s的进入 token 在回调提交前无效" % label)
	_equal(record, [awaiting.frames_waited, awaiting.resumed, awaiting.points], [0, 0, 0], "%s尚未跨帧写入" % label)
	await tree.process_frame
	_equal(record, awaiting.points, 0, "%s等待期间仍未写入" % label)
	if leave:
		_equal(record, machine.request(GO).code, &"ok", "外部请求在挂起期间入队")
		_equal(record, [machine.current(), machine.is_token_valid(old_token)], [A, true], "入队后仍处于来源")
		_equal(record, machine.flush().code, &"ok", "外部请求在挂起期间切换")
		var new_token: int = machine.active_token()
		_equal(record, [machine.current(), machine.is_token_valid(old_token), machine.is_token_valid(new_token), new_token > old_token],
			[B, false, true, true], "转换后的 token 旧=%d 新=%d" % [old_token, new_token])
		_equal(record, [awaiting.exit_count, awaiting.valid_in_exit, awaiting.exit_token], [1, false, 0], "调用 exit 前撤销旧 token")
	# 再跨两帧，确保断言在两个等待均恢复后执行。
	await tree.process_frame
	await tree.process_frame
	_equal(record, [awaiting.frames_waited, awaiting.resumed], [2, 1], "%s的异步回调确实跨两帧恢复" % label)
	_equal(record, [awaiting.blocked, awaiting.points], [1, 0] if leave else [0, 3], "%s后的拦截次数和实际写入" % label)
	_equal(record, machine.is_token_valid(old_token), not leave, "%s在恢复后的进入 token 有效性" % label)
	_equal(record, [machine.stop().code, machine.active_token(), machine.is_token_valid(old_token)],
		[&"ok", 0, false], "%s组停止后 token 失效" % label)


static func _token_lifecycle(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var a: RuntimeState = RuntimeState.new()
	var b: RuntimeState = RuntimeState.new()
	machine.add_state(A, a)
	machine.add_state(B, b)
	machine.add_transition(GmgfTransition.create(A, B, GO))
	machine.add_transition(GmgfTransition.create(B, A, GO))
	machine.add_transition(GmgfTransition.create(A, A, &"repeat"), true)
	_equal(record, [machine.active_token(), machine.is_token_valid(0)], [0, false], "冷启动前无活动 token")
	var first_issued: int = machine.issue_token()
	var second_issued: int = machine.issue_token()
	_equal(record, [first_issued > 0, second_issued > first_issued], [true, true], "主动签发单调递增（%d、%d）" % [first_issued, second_issued])
	_equal(record, [machine.is_token_valid(first_issued), machine.is_token_valid(second_issued), machine.active_token()],
		[false, false, 0], "停机时主动签发不激活 token")
	_equal(record, machine.start(A).code, &"ok", "换代测试启动")
	var initial: int = machine.active_token()
	var issued: int = machine.issue_token()
	_equal(record, [initial > second_issued, issued > initial, machine.active_token(), machine.is_token_valid(issued)],
		[true, true, initial, false], "运行中主动签发不改变已提交 token（当前=%d、签发=%d）" % [initial, issued])

	var tokens: Array[int] = []
	var seen: Dictionary[int, bool] = {initial: true}
	var transitions_ok: bool = true
	var strictly_increasing: bool = true
	var validity_ok: bool = true
	var previous: int = initial
	for index: int in range(100):
		var queued: GmgfResult = machine.request(GO)
		var flushed: GmgfResult = machine.flush()
		var token: int = machine.active_token()
		var expected: StringName = B if index % 2 == 0 else A
		transitions_ok = transitions_ok and queued.ok and flushed.ok and machine.current() == expected
		strictly_increasing = strictly_increasing and token > previous
		validity_ok = validity_ok and not machine.is_token_valid(previous) and machine.is_token_valid(token)
		tokens.append(token)
		seen[token] = true
		previous = token
	_equal(record, transitions_ok, true, "连续 100 次转换均成功到达目标")
	_equal(record, [seen.size(), strictly_increasing, validity_ok], [101, true, true],
		"连续 100 次转换 token 去重和逐跳失效，min=%d max=%d" % [tokens.min(), tokens.max()])
	_equal(record, machine.is_token_valid(initial), false, "回到同一状态 ID 后首次 token 仍无效")
	machine.request(&"repeat")
	_equal(record, machine.flush().code, &"ok", "允许的自转换重新进入状态")
	var repeated: int = machine.active_token()
	_equal(record, [machine.current(), repeated > previous, machine.is_token_valid(previous), machine.is_token_valid(repeated)],
		[A, true, false, true], "自转换也重新签发 token")
	var exits_before_stop: int = a.exit_count
	_equal(record, [machine.stop().code, machine.stop().code, a.exit_count - exits_before_stop],
		[&"ok", &"ok", 1], "连续两次 stop 只退出一次")
	tokens.append_array([first_issued, second_issued, initial, issued, repeated])
	_equal(record, [machine.active_token(), _valid_tokens(machine, tokens)], [0, []], "stop 后所有已取得 token 失效")
	_equal(record, [machine.start(A).code, machine.current()], [&"ok", A], "原实例可重新启动")
	var restarted: int = machine.active_token()
	_equal(record, [restarted > repeated, machine.is_token_valid(restarted), _valid_tokens(machine, tokens)],
		[true, true, []], "重启后新 token=%d，旧 token 永不复活" % restarted)
	_equal(record, machine.stop().code, &"ok", "换代夹具正常停止")


static func _frame_updates(tree: SceneTree, record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var a: RuntimeState = RuntimeState.new()
	var b: RuntimeState = RuntimeState.new()
	machine.add_state(A, a)
	machine.add_state(B, b)
	machine.add_transition(GmgfTransition.create(A, B, GO))
	machine.start(A)
	_equal(record, machine.request(GO).code, &"ok", "帧驱动夹具请求入队")
	for frame: int in range(3):
		await tree.process_frame
		var delta: float = float(frame + 1) * 0.125
		machine.physics_tick(delta)
		machine.tick(delta)
		_equal(record, b.updates.size(), frame + 1, "第 %d 帧恰好一次普通更新" % (frame + 1))
	_equal(record, [a.updates, b.updates, machine.current()], [[], [0.125, 0.25, 0.375], B], "首帧 tick 先切换再更新目标")
	_equal(record, [a.physics_updates, b.physics_updates], [[0.125], [0.25, 0.375]], "每次物理驱动恰好转发一次且不消化队列")
	_equal(record, machine.stop().code, &"ok", "停止帧驱动夹具")
	machine.tick(1.0)
	machine.physics_tick(1.0)
	_equal(record, [a.updates, b.updates, a.physics_updates, b.physics_updates],
		[[], [0.125, 0.25, 0.375], [0.125], [0.25, 0.375]], "停机后两种驱动均不执行回调")
	_equal(record, [machine.current(), machine.is_running()], [&"", false], "停机后的帧驱动不重启机器")


static func _queue_batches(record: Callable) -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var state: RuntimeState = RuntimeState.new()
	machine.add_state(A, state)
	machine.add_transition(GmgfTransition.create(A, A, GO), true)
	machine.start(A)
	var reentered: Array[StringName] = []
	var machine_ref: WeakRef = weakref(machine)
	state.on_enter = func() -> void:
		var active: GmgfStateMachine = machine_ref.get_ref() as GmgfStateMachine
		reentered.append(active.request(GO, "callback").code)
	_equal(record, machine.request(GO, "external").code, &"ok", "重入测试首个请求入队")
	var first: GmgfResult = machine.flush()
	_equal(record, [first.ok, first.value.size(), _contexts(first.value), reentered.duplicate()],
		[true, 1, ["external"], [&"ok"]], "本轮只处理调用开始时的请求")
	var next: GmgfResult = machine.flush()
	_equal(record, [next.ok, next.value.size(), _contexts(next.value), reentered.duplicate()],
		[true, 1, ["callback"], [&"ok", &"ok"]], "下一轮处理回调请求，持续重入也能结束本轮")
	state.on_enter = Callable()
	_equal(record, _contexts(machine.flush().value), ["callback"], "最后一项重入请求仅执行一次")
	_equal(record, machine.flush().value, [], "重入队列完全消化")
	var accepted: Array[StringName] = []
	for index: int in range(8):
		accepted.append(machine.request(GO, index).code)
	_equal(record, accepted, [&"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok"], "队满前接受八项")
	_equal(record, machine.request(GO, 8).code, &"queue_full", "第九项被拒绝")
	var full: GmgfResult = machine.flush()
	_equal(record, [full.ok, _contexts(full.value)], [true, [0, 1, 2, 3, 4, 5, 6, 7]], "拒绝超限后原八项按序执行")
	_equal(record, machine.flush().value, [], "队满拒绝项没有进入后续批次")


static func _valid_tokens(machine: GmgfStateMachine, tokens: Array[int]) -> Array[int]:
	var valid: Array[int] = []
	for token: int in tokens:
		if machine.is_token_valid(token):
			valid.append(token)
	return valid


static func _callback_errors(record: Callable) -> void:
	# 真实脚本错误只在子进程触发，主入口仍会将意外脚本错误判为失败。
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/support/fsm_async_fixtures/runtime_error_check.gd",
	], output, true)
	var log: String = "".join(output)
	_equal(record, code, 0, "真实回调错误子进程退出码")
	_equal(record, [log.count("SCRIPT ERROR: Assertion failed: P3-02"), log.count("ERROR:")], [7, 7],
		"子进程恰好报告七条预期脚本断言错误")
	var checks: int = 0
	var warnings: Array[String] = []
	for line: String in log.split("\n"):
		if line.begins_with("FSM_ASYNC_ERROR_CHECK "):
			var fields: PackedStringArray = line.strip_edges().split(" ", false, 2)
			var observation: String = Marshalls.base64_to_utf8(fields[2]) if fields.size() == 3 else line
			record.call(fields.size() == 3 and fields[1] == "PASS", observation)
			checks += 1
		if line.begins_with("WARNING: state_error"):
			warnings.append(line.get_slice(" ", 2) + " " + line.get_slice(" ", 3))
	_equal(record, checks, 24, "子进程完成全部错误隔离断言")
	_equal(record, warnings, ["[a] update", "[a] physics_update"], "两种帧驱动分别记录 state_error 和回调位置")


static func _contexts(records: Array) -> Array:
	var contexts: Array = []
	for entry: Dictionary in records:
		contexts.append(entry["context"])
	return contexts


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际为 %s" % [label, str(actual)])
