extends SceneTree

const DomainPair = preload("res://tests/support/parallel_fixtures/domain_pair.gd")

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var pair: DomainPair = DomainPair.new(_broken_guard)
	var parallel: GmgfParallelMachine = pair.parallel
	_equal(parallel.start(DomainPair.INITIAL).code, &"ok", "故障验证启动双域")
	var east_before: int = _east_updates(pair)
	_equal(parallel.request(&"west", &"go").code, &"ok", "西域故障守卫请求入队")
	_equal(parallel.request(&"east", &"go").code, &"ok", "东域同帧转换请求入队")
	var guarded: GmgfResult = parallel.tick(0.1)
	_equal([guarded.ok, guarded.code], [false, &"domain_failed"], "守卫脚本错误返回域失败")
	_equal(_locations(guarded.errors), [[&"domain_failed", "west.b"]], "守卫帧诊断定位到西域转换目标")
	_equal(pair.west.current(), &"a", "守卫抛错时西域保留来源")
	_equal(pair.east.current(), &"c", "西域守卫抛错后东域仍提交转换")
	var east_after: int = _east_updates(pair)
	_equal(east_after - east_before, 1, "守卫故障帧东域 tick 计数 %d → %d" % [east_before, east_after])
	_equal(_locations(pair.west.last_errors()), [[&"state_error", "b"]], "西域帧快照保留原生诊断")
	_equal(pair.east.last_errors(), [], "东域帧诊断为空")
	var snapshot: Array[GmgfDiagnostic] = pair.west.last_errors()
	snapshot.clear()
	_equal(pair.west.last_errors().size(), 1, "清空诊断副本不影响机器")
	_equal(parallel.tick(0.1).code, &"ok", "守卫故障后下一帧成功")
	_equal(pair.west.last_errors(), [], "下一帧清除西域上一轮诊断")

	pair.west_initial.hooks[&"update"] = _broken_update
	parallel.request(&"east", &"missing")
	var updated: GmgfResult = parallel.tick(0.1)
	_equal(updated.code, &"domain_failed", "普通更新和队列均可产生帧诊断")
	_equal(_locations(updated.errors), [[&"domain_failed", "west.a"], [&"domain_failed", "east.missing"]],
		"帧诊断按登记顺序汇总两个失败域")
	_equal(updated.errors.front().message.contains("update"), true, "普通更新诊断保留回调位置")
	_equal(_east_updates(pair), east_before + 3, "西域普通更新故障后东域仍每帧更新")

	pair.west_initial.hooks[&"physics_update"] = _broken_physics
	var physics: GmgfResult = parallel.tick(0.2, true)
	_equal(physics.code, &"domain_failed", "物理更新脚本错误也进入汇总")
	_equal(_locations(physics.errors), [[&"domain_failed", "west.a"]], "物理帧仅包含当前诊断")
	_equal(pair.calls_for(&"physics_update"), [&"west.a", &"east.c"], "西域物理更新抛错后东域仍执行物理更新")

	var west_token: int = pair.west.active_token()
	var east_token: int = pair.east.active_token()
	var prior_exits: int = pair.calls_for(&"exit").size()
	pair.west_initial.hooks[&"exit"] = _broken_exit
	var stopped: GmgfResult = parallel.stop()
	_equal(stopped.code, &"domain_failed", "退出脚本错误导致并行停止返回域失败")
	_equal(_locations(stopped.errors), [[&"domain_failed", "west.a"]], "并行停止恰好汇总一条退出诊断")
	_equal(pair.calls_for(&"exit").slice(prior_exits), [&"west.a", &"east.c"], "西域 exit 抛错后仍按顺序退出东域")
	_equal(parallel.active_paths(), {&"west": &"a", &"east": &""}, "失败域保留来源，东域已停止")
	_equal([pair.west.is_token_valid(west_token), pair.east.is_token_valid(east_token)], [false, false],
		"失败退出和成功退出都使原 token 失效")
	pair.west_initial.hooks.clear()
	parallel.stop()
	quit(1 if _failed else 0)


func _broken_guard(_context: Variant) -> bool:
	assert(false, "P4-02 guard")
	return true


func _broken_update() -> void:
	assert(false, "P4-02 update")


func _broken_physics() -> void:
	assert(false, "P4-02 physics_update")


func _broken_exit() -> void:
	assert(false, "P4-02 exit")


func _east_updates(pair: DomainPair) -> int:
	var updates: Array[StringName] = pair.calls_for(&"update")
	return updates.count(&"east.a") + updates.count(&"east.c")


func _locations(errors: Array[GmgfDiagnostic]) -> Array:
	var locations: Array = []
	for diagnostic: GmgfDiagnostic in errors:
		locations.append([diagnostic.code, diagnostic.subject])
	return locations


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	var passed: bool = actual == expected
	_failed = _failed or not passed
	var observation: String = "%s，实际为 %s" % [label, str(actual)]
	print("PARALLEL_ERROR_CHECK %s %s" % ["PASS" if passed else "FAIL", Marshalls.utf8_to_base64(observation)])
