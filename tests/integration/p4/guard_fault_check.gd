extends SceneTree
## 在实际战斗模块的域内登记会抛错的守卫，观察同一帧的流程推进。

const Integration = preload("res://tests/integration/p4/integration_suite.gd")

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	if arguments.size() != 1 or not arguments[0].begins_with("GMGF-P4-"):
		quit(1)
		return
	ProjectSettings.set_setting(Integration.CUSTOM_DIR, arguments[0])
	ProjectSettings.set_setting(Integration.USE_CUSTOM_DIR, true)
	var demo: Integration.Demo = Integration.open_demo(self, Integration.FAULT_SLOT)
	var parallel: GmgfParallelMachine = demo.parallel
	var phase: Integration.Phase = Integration.phase_service(demo)
	if parallel == null or phase == null:
		_equal(false, true, "故障验证须启动真实战斗和流程模块")
		demo.free()
		quit(1)
		return
	_equal(parallel.active_paths(), {&"battle": &"battle.round.prepare", &"phase": &"acting"},
		"Phase 3 旧档还原流程，新域进入 prepare")
	parallel.request(&"battle", &"begin", Integration.ACTION_ID)
	_equal(parallel.tick(0.1).code, &"ok", "数据守卫放行后进入待存档的战斗分支")
	var battle: GmgfStateMachine = parallel.domain(&"battle")
	var fault: GmgfTransition = GmgfTransition.create(&"battle", &"battle", &"guard_fault", _broken_guard)
	_equal(battle.add_transition(fault, true).code, &"ok", "在真实战斗域登记必抛错守卫")
	var before: int = phase.tick_count()
	var battle_request: GmgfResult = parallel.request(&"battle", &"guard_fault")
	var phase_request: GmgfResult = parallel.request(&"phase", &"finish", Integration.ACTION_ID)
	_equal([battle_request.code, phase_request.code], [&"ok", &"ok"], "同一帧两域请求入队")
	var frame: GmgfResult = parallel.tick(0.1)
	_equal([frame.ok, frame.code], [false, &"domain_failed"], "故障帧报告并行域失败")
	var diagnostics: Array = []
	for diagnostic: GmgfDiagnostic in frame.errors:
		diagnostics.append([diagnostic.code, diagnostic.subject, diagnostic.message])
	_equal(diagnostics, [[&"domain_failed", "battle.battle", "[state_error] guard 回调发生引擎或脚本错误"]],
		"汇总诊断定位到战斗域及原生 guard 错误")
	_equal(parallel.active_paths(), {&"battle": &"battle.round.active", &"phase": &"finished"}, "故障帧两域实际状态")
	var after: int = phase.tick_count()
	_equal(after - before, 1, "故障帧流程实际 tick 计数 %d → %d" % [before, after])
	_equal(battle.history().size(), 1, "失败守卫未提交转换")
	demo.free()
	quit(1 if _failed else 0)


func _broken_guard(_context: Variant) -> bool:
	assert(false, "P4-03 guard")
	return true


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	var passed: bool = actual == expected
	_failed = _failed or not passed
	var observation: String = "%s，实际 %s" % [label, str(actual)]
	print("BATTLE_GUARD_CHECK %s %s" % ["PASS" if passed else "FAIL", Marshalls.utf8_to_base64(observation)])
