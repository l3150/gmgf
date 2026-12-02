extends SceneTree

const Branch = preload("res://tests/support/hfsm_fixtures/branch.gd")
const RecordingState = preload("res://tests/support/fsm_fixtures/recording_state.gd")

var _failed: bool = false


func _initialize() -> void:
	_guard_error()
	_child_enter_error()
	_nested_enter_error()
	_transition_child_error()
	_exit_and_restore_errors()
	quit(1 if _failed else 0)


func _guard_error() -> void:
	var branch: Branch = Branch.new()
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"leave", _broken_guard))
	branch.root.start(&"p")
	var token: int = branch.child.active_token()
	branch.root.request(&"leave")
	var rejected: GmgfResult = branch.root.flush()
	_equal([rejected.ok, rejected.code, rejected.value], [false, &"state_error", []], "父守卫抛错拒绝冒泡转换")
	_equal(_diagnostics(rejected), [[&"state_error", "z", "guard 回调发生引擎或脚本错误"]],
		"父守卫故障诊断定位到目标与回调")
	_equal([branch.root.active_path(), branch.child.current(), branch.child.is_token_valid(token)],
		[&"p.c", &"c", true], "父守卫抛错后子机状态和 token 保持")
	_equal([branch.sequence(), branch.root.history()], [["p.enter", "c.enter"], []], "父守卫抛错未调用退出或提交历史")
	branch.root.stop()


func _child_enter_error() -> void:
	var branch: Branch = Branch.new()
	branch.initial_child.hooks[&"enter"] = _raise.bind("child enter")
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"leave"))
	var started: GmgfResult = branch.root.start(&"p")
	_equal([started.ok, branch.root.current(), branch.root.active_path(), branch.child.is_running()],
		[true, &"p", &"p", false], "子进入报错时父状态已提交，子机清理后停机")
	_equal(_diagnostics(started), [[&"state_error", "p.c", "enter 回调发生引擎或脚本错误"]],
		"子进入错误诊断携带完整路径")
	_equal(branch.sequence(), ["p.enter", "c.enter", "c.exit"], "子进入失败的真实清理顺序")
	branch.root.request(&"leave")
	_equal([branch.root.flush().code, branch.root.active_path()], [&"ok", &"z"], "子进入错误后父机仍可转换")
	branch.root.stop()


func _nested_enter_error() -> void:
	var branch: Branch = Branch.new()
	var leaf: GmgfStateMachine = GmgfStateMachine.new()
	var broken: RecordingState = RecordingState.new(&"g", branch.calls)
	var requests: Array[StringName] = []
	var child_ref: WeakRef = weakref(branch.child)
	broken.hooks[&"enter"] = func() -> void:
		var child: GmgfStateMachine = child_ref.get_ref() as GmgfStateMachine
		requests.append(child.request(&"step").code)
		_raise("grandchild enter")
	leaf.add_state(&"g", broken)
	branch.initial_child.set_child_machine(leaf, &"g")
	branch.child.add_transition(GmgfTransition.create(&"c", &"d", &"step"))
	var started: GmgfResult = branch.root.start(&"p")
	_equal([started.ok, branch.root.active_path(), leaf.is_running()], [true, &"p.c", false],
		"第三层进入错误时外面两层仍提交")
	_equal(_diagnostics(started), [[&"state_error", "p.c.g", "enter 回调发生引擎或脚本错误"]],
		"第三层错误诊断沿启动链返回")
	_equal([requests, branch.root.flush().value, branch.root.active_path()], [[&"ok"], [], &"p.c"],
		"丢弃第三层失败回调向尚在进入的中层加入的请求")
	branch.root.stop()


func _transition_child_error() -> void:
	var branch: Branch = Branch.new()
	branch.initial_child.hooks[&"enter"] = _raise.bind("child enter after transition")
	branch.root.add_transition(GmgfTransition.create(&"z", &"p", &"go"))
	branch.root.start(&"z")
	branch.root.request(&"go")
	var entered: GmgfResult = branch.root.flush()
	_equal([entered.ok, entered.value[0]["path"], branch.root.active_path(), branch.child.is_running()],
		[true, &"p", &"p", false], "转换进入的父状态也在子进入错误后提交")
	_equal(_diagnostics(entered), [[&"state_error", "p.c", "enter 回调发生引擎或脚本错误"]],
		"消化批次保留已提交转换的子进入错误诊断")
	branch.root.stop()


func _exit_and_restore_errors() -> void:
	var branch: Branch = Branch.new()
	branch.child.add_transition(GmgfTransition.create(&"c", &"d", &"step"))
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"leave"))
	branch.root.start(&"p", "initial")
	branch.root.request(&"step", "changed")
	branch.root.flush()
	var token: int = branch.child.active_token()
	branch.parent.hooks[&"exit"] = _raise.bind("parent exit")
	var stopped: GmgfResult = branch.root.stop()
	_equal([stopped.code, branch.root.active_path(), branch.root.active_token(), branch.child.is_token_valid(token)],
		[&"state_error", &"p.d", 0, false], "父退出失败恢复原活动子状态并撤销旧 token")
	_equal(branch.sequence().slice(-3), ["d.exit", "p.exit", "d.enter"], "父退出报错后的实际恢复顺序")
	branch.parent.hooks.clear()
	branch.exit_target.hooks[&"enter"] = _raise.bind("target enter")
	branch.child.request(&"leave")
	var rejected: GmgfResult = branch.root.flush()
	_equal([rejected.code, rejected.value, branch.root.active_path()], [&"state_error", [], &"p.d"],
		"父转换目标进入失败后保留原活动分支")
	_equal(branch.sequence().slice(-6), ["d.exit", "p.exit", "z.enter", "z.exit", "p.enter", "d.enter"],
		"失败目标清理与原分支恢复的实际顺序")
	_equal([branch.calls[-1][3], branch.root.history().size(), branch.root.stop().code],
		["changed", 1, &"ok"], "子状态恢复原上下文和历史且仍可正常停止")


func _broken_guard(_context: Variant) -> bool:
	_raise("parent guard")
	return true


func _raise(phase: String) -> void:
	assert(false, "P4-01 callback assertion: %s" % phase)


func _diagnostics(result: GmgfResult) -> Array:
	var diagnostics: Array = []
	for issue: GmgfDiagnostic in result.errors:
		diagnostics.append([issue.code, issue.subject, issue.message])
	return diagnostics


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	var matched: bool = actual == expected
	if not matched:
		_failed = true
	# 用 ASCII 将 UTF-8 观测传回 Windows OS.execute。
	var observation: String = "%s，实际为 %s" % [label, str(actual)]
	print("HFSM_ERROR_CHECK %s %s" % ["PASS" if matched else "FAIL", Marshalls.utf8_to_base64(observation)])
