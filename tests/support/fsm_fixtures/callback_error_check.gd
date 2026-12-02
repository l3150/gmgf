extends SceneTree

const RecordingState = preload("res://tests/support/fsm_fixtures/recording_state.gd")
const A: StringName = &"a"
const B: StringName = &"b"
const GO: StringName = &"go"

var _failed: bool = false


func _initialize() -> void:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	var calls: Array = []
	var source: RecordingState = RecordingState.new(A, calls)
	var target: RecordingState = RecordingState.new(B, calls)
	machine.add_state(A, source)
	machine.add_state(B, target)
	machine.add_transition(GmgfTransition.create(A, B, GO))
	machine.add_transition(GmgfTransition.create(A, B, &"guarded", _broken_guard))

	var started_requests: Array[StringName] = []
	source.hooks[&"enter"] = func() -> void:
		started_requests.append(machine.request(GO).code)
		_raise("initial enter")
	_error(machine.start(A), A, "enter")
	_equal([machine.current(), machine.is_running(), machine.history(), calls[-1], started_requests, machine.flush().value],
		[&"", false, [], [3, A, &"exit", null], [&"ok"], []], "初始进入失败调用清理并丢弃重入请求")
	source.hooks.clear()
	_equal(machine.start(A, "original").code, &"ok", "初始进入失败后仍可启动")

	machine.request(&"guarded")
	_error(machine.flush(), B, "guard")
	_equal([machine.current(), machine.history(), calls.size()], [A, [], 5], "守卫错误保持状态且不调用进入退出")

	source.hooks[&"exit"] = _raise.bind("transition exit")
	machine.request(GO)
	_error(machine.flush(), A, "exit")
	_equal([machine.current(), machine.history(), calls[-1]],
		[A, [], [7, A, &"exit", null]], "退出错误保持来源且未尝试进入目标")
	machine.request(&"retained")
	_error(machine.stop(), A, "exit")
	source.hooks.clear()
	_equal([machine.current(), machine.flush().code], [A, &"no_matching_transition"], "失败的停止保留当前状态和原队列")

	var reentry: Array[StringName] = []
	target.hooks[&"enter"] = func() -> void:
		reentry.append(machine.request(GO).code)
		_raise("transition enter")
	machine.request(GO)
	var before: int = calls.size()
	_error(machine.flush(), B, "enter")
	_equal([machine.current(), machine.history(), reentry], [A, [], [&"ok"]], "目标错误保持来源且回调请求曾入队")
	_equal(calls.slice(before), [
		[9, B, &"can_enter", null], [10, A, &"exit", null], [11, B, &"enter", null],
		[12, B, &"exit", null], [13, A, &"enter", "original"],
	], "目标进入错误后的清理与来源恢复回调")
	_equal(machine.flush().value, [], "回调失败后丢弃由该回调产生的请求")
	target.hooks.clear()
	_equal(machine.request(GO).code, &"ok", "进入错误后同一请求可重新入队")
	_equal(machine.flush().code, &"ok", "进入错误后仍可切换")
	_equal(machine.current(), B, "重试转换提交目标")
	_equal([machine.stop().code, machine.start(A).code], [&"ok", &"ok"], "错误恢复后仍可停止及重启")

	source.hooks[&"update"] = func() -> void:
		machine.request(GO)
		_raise("update")
	machine.tick(0.25)
	_equal([machine.current(), machine.history().size(), calls[-1][-2]],
		[A, 1, &"update"], "普通更新错误保留当前状态与历史")
	_equal(machine.flush().value, [], "普通更新错误丢弃其重入请求")
	source.hooks[&"physics_update"] = func() -> void:
		machine.request(GO)
		_raise("physics update")
	machine.physics_tick(0.5)
	_equal([machine.current(), machine.history().size(), calls[-1][-2]],
		[A, 1, &"physics_update"], "物理更新错误保留当前状态与历史")
	_equal(machine.flush().value, [], "物理更新错误丢弃其重入请求")
	source.hooks.clear()
	_equal([machine.request(GO).code, machine.flush().code], [&"ok", &"ok"], "更新错误后仍可入队及切换")
	_equal([machine.current(), machine.history().size()], [B, 2], "失败后的最终状态与成功历史")
	quit(1 if _failed else 0)


func _broken_guard(_context: Variant) -> bool:
	_raise("guard")
	# 即使内层失败后仍返回 true，断言错误也必须拒绝这条转换。
	return true


func _raise(phase: String) -> void:
	assert(false, "P3-01 callback assertion: %s" % phase)


func _error(result: GmgfResult, subject: StringName, phase: String) -> void:
	var diagnostics: Array = []
	for diagnostic: GmgfDiagnostic in result.errors:
		diagnostics.append([diagnostic.code, diagnostic.subject, diagnostic.message])
	_equal([result.ok, result.code, diagnostics],
		[false, &"state_error", [[&"state_error", String(subject), "%s 回调发生引擎或脚本错误" % phase]]],
		"%s 错误及定位诊断" % phase)


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	var matched: bool = actual == expected
	if not matched:
		_failed = true
	# Windows 的 OS.execute 按系统代码页解码子进程输出，用 ASCII 传递 UTF-8 观测。
	var observation: String = "%s，实际为 %s" % [label, str(actual)]
	print("FSM_ERROR_CHECK %s %s" % ["PASS" if matched else "FAIL", Marshalls.utf8_to_base64(observation)])
