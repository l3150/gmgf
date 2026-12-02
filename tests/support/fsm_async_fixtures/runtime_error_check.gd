extends SceneTree

const A: StringName = &"a"
const B: StringName = &"b"
const GO: StringName = &"go"


class FaultState extends GmgfState:
	var machine_ref: WeakRef
	var fail_enter: bool = false
	var fail_exit: bool = false
	var fail_update: bool = false
	var fail_physics: bool = false
	var enter_tokens: Array[int] = []
	var exit_tokens: Array[int] = []
	var updates: Array[float] = []
	var physics_updates: Array[float] = []

	func _init(machine: GmgfStateMachine) -> void:
		machine_ref = weakref(machine)

	func enter(_context: Variant) -> void:
		var machine: GmgfStateMachine = machine_ref.get_ref() as GmgfStateMachine
		enter_tokens.append(machine.active_token())
		assert(not fail_enter, "P3-02 enter assertion")

	func exit() -> void:
		var machine: GmgfStateMachine = machine_ref.get_ref() as GmgfStateMachine
		exit_tokens.append(machine.active_token())
		if fail_exit:
			machine.request(GO)
			assert(false, "P3-02 exit assertion")

	func update(delta: float) -> void:
		var machine: GmgfStateMachine = machine_ref.get_ref() as GmgfStateMachine
		if fail_update:
			machine.request(GO)
			assert(false, "P3-02 update assertion")
		updates.append(delta)

	func physics_update(delta: float) -> void:
		var machine: GmgfStateMachine = machine_ref.get_ref() as GmgfStateMachine
		if fail_physics:
			machine.request(GO)
			assert(false, "P3-02 physics_update assertion")
		physics_updates.append(delta)


var _machine: GmgfStateMachine = GmgfStateMachine.new()
var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var source: FaultState = FaultState.new(_machine)
	var target: FaultState = FaultState.new(_machine)
	_machine.add_state(A, source)
	_machine.add_state(B, target)
	_machine.add_transition(GmgfTransition.create(A, B, GO))
	_machine.add_transition(GmgfTransition.create(A, B, &"guarded", _broken_guard))

	target.fail_enter = true
	_error(_machine.start(B), B, "enter")
	var failed_initial_token: int = target.enter_tokens[0]
	_equal([failed_initial_token > 0, _machine.is_token_valid(failed_initial_token), _machine.active_token(), _machine.current(), target.exit_tokens],
		[true, false, 0, &"", [0]], "初始进入出错后候选 token 撤销，清理时无有效 token")
	target.fail_enter = false
	_equal(_machine.start(A).code, &"ok", "初始进入出错后机器仍能启动")
	var started_token: int = _machine.active_token()

	source.fail_update = true
	await process_frame
	_machine.tick(0.25)
	_equal([source.updates, _machine.current(), _machine.active_token()], [[], A, started_token], "普通更新出错中止本轮，当前状态及 token 保持")
	_equal(_machine.flush().value, [], "普通更新失败丢弃其重入请求")
	source.fail_update = false
	await process_frame
	_machine.tick(0.5)
	_equal([source.updates, _machine.current()], [[0.5], A], "下一帧普通更新恢复")

	source.fail_physics = true
	await physics_frame
	_machine.physics_tick(0.25)
	_equal([source.physics_updates, _machine.current(), _machine.active_token()], [[], A, started_token], "物理更新出错中止本轮，当前状态及 token 保持")
	_equal(_machine.flush().value, [], "物理更新失败丢弃其重入请求")
	source.fail_physics = false
	await physics_frame
	_machine.physics_tick(0.5)
	_equal([source.physics_updates, _machine.current()], [[0.5], A], "下一物理帧恢复")

	_machine.request(&"guarded")
	var guarded: GmgfResult = _machine.flush()
	_error(guarded, B, "guard")
	_equal([guarded.value, _machine.current(), source.exit_tokens, _machine.active_token()], [[], A, [], started_token], "守卫出错按拒绝处理，保持状态及 token")
	_equal(_machine.flush().value, [], "守卫出错丢弃其重入请求")

	source.fail_exit = true
	_machine.request(GO)
	var exited: GmgfResult = _machine.flush()
	_error(exited, A, "exit")
	_equal([exited.value, _machine.current(), _machine.history(), target.enter_tokens.size()], [[], A, [], 1],
		"按 Phase 3 契约，来源退出出错保留当前状态，目标未进入")
	_equal([source.exit_tokens, _machine.is_token_valid(started_token), _machine.active_token()],
		[[0], false, 0], "来源退出出错也撤销旧 token")
	_equal(_machine.flush().value, [], "退出出错丢弃其重入请求")
	_machine.tick(0.75)
	_equal(source.updates, [0.5, 0.75], "退出出错后机器仍可更新")

	source.fail_exit = false
	target.fail_enter = true
	_machine.request(GO)
	var enter_failed: GmgfResult = _machine.flush()
	_error(enter_failed, B, "enter")
	var failed_target_token: int = target.enter_tokens[-1]
	var restored_token: int = _machine.active_token()
	_equal([enter_failed.value, _machine.current(), _machine.history(), target.exit_tokens], [[], A, [], [0, 0]],
		"目标进入报错后清理目标并恢复来源")
	_equal([failed_target_token > started_token, restored_token > failed_target_token, source.enter_tokens[-1],
		_machine.is_token_valid(started_token), _machine.is_token_valid(failed_target_token), _machine.is_token_valid(restored_token)],
		[true, true, restored_token, false, false, true], "失败目标与已退出来源的 token 均失效，恢复进入使用新 token")

	target.fail_enter = false
	_equal([_machine.request(GO).code, _machine.flush().code, _machine.current()], [&"ok", &"ok", B], "修复回调后可重新切换")
	var before_stop_token: int = _machine.active_token()
	target.fail_exit = true
	_error(_machine.stop(), B, "exit")
	_equal([_machine.current(), before_stop_token > 0, _machine.is_token_valid(before_stop_token), _machine.active_token(), _machine.flush().value],
		[B, true, false, 0, []], "失败停止保留当前状态而使停止前取得的 token 失效")
	target.fail_exit = false
	_equal([_machine.stop().code, _machine.active_token(), _machine.current()], [&"ok", 0, &""], "恢复后可以成功停止")
	quit(1 if _failed else 0)


func _broken_guard(_context: Variant) -> bool:
	_machine.request(GO)
	assert(false, "P3-02 guard assertion")
	return true


func _error(result: GmgfResult, id: StringName, phase: String) -> void:
	var diagnostics: Array = []
	for diagnostic: GmgfDiagnostic in result.errors:
		diagnostics.append([diagnostic.code, diagnostic.subject, diagnostic.message])
	_equal([result.ok, result.code, diagnostics],
		[false, &"state_error", [[&"state_error", String(id), "%s 回调发生引擎或脚本错误" % phase]]], "%s 错误及定位诊断" % phase)


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	var matched: bool = actual == expected
	if not matched:
		_failed = true
	# Windows 子进程输出由系统代码页解码，以 ASCII 传输 UTF-8 观测。
	var observation: String = "%s，实际为 %s" % [label, str(actual)]
	print("FSM_ASYNC_ERROR_CHECK %s %s" % ["PASS" if matched else "FAIL", Marshalls.utf8_to_base64(observation)])
