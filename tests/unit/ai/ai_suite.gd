extends RefCounted


static func run(check: Callable) -> void:
	_snapshot_and_replay(check)
	_throttle(check)
	_invalid_input(check)
	_lifecycle(check)


static func _snapshot_and_replay(check: Callable) -> void:
	var fixture: Dictionary = _run_decisions()
	var records: Array[Dictionary] = fixture.records
	var expected: Array[Dictionary] = [
		{"started_at_usec": 100, "tick_at_usec": 100, "status": GmgfBTStatus.RUNNING,
			"decision_id": &""},
		{"started_at_usec": 100, "tick_at_usec": 101, "status": GmgfBTStatus.SUCCESS,
			"decision_id": &"first"},
		{"started_at_usec": 110, "tick_at_usec": 110, "status": GmgfBTStatus.FAILURE,
			"decision_id": &""},
	]
	check.call(fixture.observed == [&"first", &"first"] and fixture.live_id == &"second",
		"F042-A1 感知快照续跑隔离：叶子读取=%s，宿主当前=%s" % [fixture.observed, fixture.live_id])
	check.call(fixture.read_only == [true, true, true],
		"F042-S1 快照根、子数组和子字典均只读：%s" % [fixture.read_only])
	check.call(fixture.condition_calls == [&"first", &"second"],
		"F042-S2 条件仅在新决策执行并读取新快照：%s" % [fixture.condition_calls])
	check.call(fixture.codes == [&"ok", &"ok", &"ok"],
		"F042-S3 续跑保留原黑板并接受到期决策：%s" % [fixture.codes])
	var restored: Variant = bytes_to_var(var_to_bytes(records))
	check.call(records == expected and restored == expected,
		"F042-A3 记录可序列化并按顺序恢复决策结果：%s" % [restored])
	var repeated: Array[Dictionary] = _run_decisions().records
	check.call(repeated == records, "F042-R1 相同时间与感知生成相同回放记录：%s" % [repeated])
	check.call(records.size() == 3,
		"F042-R2 释放实例后宿主持有的回放记录数=%d" % records.size())


static func _run_decisions() -> Dictionary:
	var observed: Array[StringName] = []
	var condition_calls: Array[StringName] = []
	var read_only: Array[bool] = []
	var condition: GmgfBTCondition = GmgfBTCondition.new(func(context: Dictionary) -> bool:
		var snapshot: Dictionary = context[GmgfAiDecision.PERCEPTION]
		var id: StringName = snapshot.targets[0].id
		condition_calls.append(id)
		return id == &"first"
	)
	var action: GmgfBTAction = GmgfBTAction.new(func(context: Dictionary) -> int:
		var snapshot: Dictionary = context[GmgfAiDecision.PERCEPTION]
		var targets: Array = snapshot.targets
		var target: Dictionary = targets[0]
		observed.append(target.id)
		if not context.has(&"started"):
			read_only.assign([snapshot.is_read_only(), targets.is_read_only(), target.is_read_only()])
			context[&"started"] = true
			return GmgfBTStatus.RUNNING
		context[GmgfAiDecision.DECISION_ID] = target.id
		return GmgfBTStatus.SUCCESS
	)
	var ai: GmgfAiDecision = GmgfAiDecision.new()
	ai.configure(GmgfBTSequence.new([condition, action]), 10)
	var live: Dictionary = {"targets": [{"id": &"first"}]}
	var first: GmgfResult = ai.advance(100, live)
	live.targets[0].id = &"second"
	var second: GmgfResult = ai.advance(101, live)
	var third: GmgfResult = ai.advance(110, live)
	var records: Array[Dictionary] = []
	var codes: Array[StringName] = []
	for result: GmgfResult in [first, second, third]:
		codes.append(result.code)
		if result.value is Dictionary:
			records.append(result.value)
	ai.dispose()
	return {"live_id": live.targets[0].id, "observed": observed, "condition_calls": condition_calls,
		"read_only": read_only, "records": records, "codes": codes}


static func _throttle(check: Callable) -> void:
	var observed: Array[int] = []
	var root: GmgfBTAction = GmgfBTAction.new(func(context: Dictionary) -> int:
		observed.append(context[GmgfAiDecision.PERCEPTION].sample)
		return GmgfBTStatus.SUCCESS
	)
	var ai: GmgfAiDecision = GmgfAiDecision.new()
	var configured: GmgfResult = ai.configure(root, 10)
	check.call(configured.ok, "F042-T1 配置间隔 10 微秒，结果=%s" % configured.code)
	ai.advance(5, {"sample": 1})
	var early: GmgfResult = ai.advance(14, {"sample": 2})
	var early_samples: Array[int] = observed.duplicate()
	check.call(early.ok and early.value == null and early_samples == [1],
		"F042-A2 到期前 1 微秒未推进：结果=%s 值=%s 读取=%s" % [early.code, early.value, early_samples])
	var backwards: GmgfResult = ai.advance(13, {"sample": 3})
	check.call(backwards.code == &"invalid_time" and observed == [1],
		"F042-T2 跳过节流调用后仍拒绝时间倒退：结果=%s 读取=%s" % [backwards.code, observed])
	var due: GmgfResult = ai.advance(15, {"sample": 4})
	check.call(due.value is Dictionary and due.value.tick_at_usec == 15 and observed == [1, 4],
		"F042-T3 到期时立即推进且使用当前输入：记录=%s 读取=%s" % [due.value, observed])
	var late: GmgfResult = ai.advance(100, {"sample": 5})
	var same_time: GmgfResult = ai.advance(100, {"sample": 6})
	check.call(late.value is Dictionary and same_time.value == null and observed == [1, 4, 5],
		"F042-T4 大步到期仅推进一次：记录=%s 同时刻结果=%s 读取=%s" % [late.value, same_time.value, observed])
	ai.dispose()
	var ungated: GmgfAiDecision = GmgfAiDecision.new()
	ungated.configure(root, 0)
	ungated.advance(0, {"sample": 7})
	ungated.advance(0, {"sample": 8})
	check.call(observed == [1, 4, 5, 7, 8], "F042-T5 零间隔关闭节流：读取=%s" % [observed])
	ungated.dispose()


static func _invalid_input(check: Callable) -> void:
	var seen: Array[Dictionary] = []
	var root: GmgfBTAction = GmgfBTAction.new(func(context: Dictionary) -> int:
		var snapshot: Dictionary = context[GmgfAiDecision.PERCEPTION]
		seen.append(snapshot)
		context[GmgfAiDecision.DECISION_ID] = snapshot.get("output", &"valid")
		return GmgfBTStatus.SUCCESS
	)
	var ai: GmgfAiDecision = GmgfAiDecision.new()
	var negative: GmgfResult = ai.configure(root, -1)
	var empty: GmgfResult = ai.configure(null, 0)
	check.call(negative.code == &"invalid_configuration" and empty.code == &"invalid_configuration",
		"F042-V1 拒绝无效间隔和空根：间隔=%s 根=%s" % [negative.code, empty.code])
	var unconfigured: GmgfResult = ai.advance(0, {})
	check.call(unconfigured.code == &"unconfigured" and seen.is_empty(),
		"F042-V2 未启用时拒绝推进：结果=%s 调用=%d" % [unconfigured.code, seen.size()])
	var occupied: GmgfBehaviorTree = GmgfBehaviorTree.new()
	occupied.set_root(root)
	var reused: GmgfResult = ai.configure(root, 3)
	check.call(reused.code == &"node_reused", "F042-V3 传递原有行为树的归属诊断：%s" % reused.code)
	occupied.set_root(null)
	var retried: GmgfResult = ai.configure(root, 3)
	var duplicate: GmgfResult = ai.configure(GmgfBTAction.new(Callable()), 0)
	check.call(retried.ok and duplicate.code == &"already_configured",
		"F042-V4 配置失败可重试且已启用组件拒绝重配：重试=%s 重配=%s" % [retried.code, duplicate.code])
	var negative_time: GmgfResult = ai.advance(-1, {})
	check.call(negative_time.code == &"invalid_time", "F042-V5 拒绝负时间：%s" % negative_time.code)
	var live_object: GmgfResult = ai.advance(20, {"nested": [RefCounted.new()]})
	check.call(live_object.code == &"invalid_perception" and seen.is_empty(),
		"F042-V6 拒绝嵌套对象引用：结果=%s 调用=%d" % [live_object.code, seen.size()])
	var bad_key: GmgfResult = ai.advance(20, {1: "value"})
	var bad_float: GmgfResult = ai.advance(20, {"number": INF})
	check.call(bad_key.code == &"invalid_perception" and bad_float.code == &"invalid_perception",
		"F042-V7 拒绝非文本键与非有限数：键=%s 数=%s" % [bad_key.code, bad_float.code])
	var cycle: Array = []
	cycle.append(cycle)
	var cyclic: GmgfResult = ai.advance(20, {"cycle": cycle})
	cycle.clear()
	check.call(cyclic.code == &"invalid_perception" and seen.is_empty(),
		"F042-V8 拒绝循环数据且未推进树：结果=%s 调用=%d" % [cyclic.code, seen.size()])
	var valid: GmgfResult = ai.advance(2, {&"sample": [null, false, 4, 2.5, "v", &"id"]})
	check.call(valid.ok and seen == [{"sample": [null, false, 4, 2.5, "v", &"id"]}],
		"F042-V9 非法输入未消耗时间或节流额度：结果=%s 读取=%s" % [valid.code, seen])
	var invalid_output: GmgfResult = ai.advance(5, {"output": 17})
	check.call(invalid_output.code == &"invalid_decision_id",
		"F042-V10 拒绝非文本决策标识：%s" % invalid_output.code)
	var skipped: GmgfResult = ai.advance(6, {})
	var recovery: GmgfResult = ai.advance(8, {"output": "next"})
	check.call(skipped.ok and skipped.value == null and recovery.value is Dictionary
			and recovery.value.decision_id == &"next",
		"F042-V11 非法输出后已推进的决策仍计入节流：跳过=%s 恢复=%s" % [skipped.value, recovery.value])
	ai.dispose()


static func _lifecycle(check: Callable) -> void:
	var ai: GmgfAiDecision = GmgfAiDecision.new()
	var reentry: Array[StringName] = []
	var disposal: Array[int] = []
	var refs: Array[WeakRef] = _install_running_leaf(ai, reentry, disposal)
	var running: GmgfResult = ai.advance(0, {})
	check.call(running.value is Dictionary and running.value.status == GmgfBTStatus.RUNNING,
		"F042-L1 启用实例进入运行态：%s" % running.value)
	check.call(reentry == [&"decision_busy"] and disposal == [ERR_BUSY],
		"F042-L2 回调重入和释放被拒绝：推进=%s 释放=%s" % [reentry, disposal])
	var before: Array[bool] = [refs[0].get_ref() != null, refs[1].get_ref() != null]
	var released: Error = ai.dispose()
	var after: Array[bool] = [refs[0].get_ref() != null, refs[1].get_ref() != null]
	check.call(before == [true, true] and released == OK and after == [false, false],
		"F042-L3 释放运行中的实例解除树与回调捕获引用：之前=%s 释放=%s 之后=%s" % [before, released, after])
	var stopped: GmgfResult = ai.advance(1, {})
	var restart: GmgfResult = ai.configure(GmgfBTAction.new(Callable()), 0)
	var again: Error = ai.dispose()
	check.call(stopped.code == &"disposed" and restart.code == &"disposed" and again == OK,
		"F042-L4 释放后不可推进或重配且可重复释放：推进=%s 重配=%s 重复=%s" % [stopped.code, restart.code, again])


static func _install_running_leaf(
	ai: GmgfAiDecision, reentry: Array[StringName], disposal: Array[int]
) -> Array[WeakRef]:
	var actor: RefCounted = RefCounted.new()
	var leaf: GmgfBTAction = GmgfBTAction.new(func(_context: Dictionary) -> int:
		reentry.append(ai.advance(1, {}).code)
		disposal.append(ai.dispose())
		return GmgfBTStatus.RUNNING if actor != null else GmgfBTStatus.FAILURE
	)
	ai.configure(leaf, 0)
	return [weakref(leaf), weakref(actor)]
