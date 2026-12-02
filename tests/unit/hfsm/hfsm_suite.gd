extends RefCounted

const Branch = preload("res://tests/support/hfsm_fixtures/branch.gd")
const RecordingState = preload("res://tests/support/fsm_fixtures/recording_state.gd")


static func run(record: Callable) -> void:
	_lifecycle(record)
	_routing(record)
	_queue_order(record)
	_three_levels(record)
	_invalid_configuration(record)
	_callback_errors(record)


static func _lifecycle(record: Callable) -> void:
	var branch: Branch = Branch.new()
	_equal(record, branch.codes, [&"ok", &"ok", &"ok", &"ok", &"ok"], "两层夹具登记")
	_equal(record, branch.exit_target.child_machine(), null, "状态默认无子机")
	_equal(record, branch.parent.child_machine(), branch.child, "父状态持有原子机实例")
	_equal(record, branch.child.request(&"go").code, &"parent_unavailable", "父机启动前子机拒绝请求")
	_equal(record, branch.child.start(&"c").code, &"parent_unavailable", "挂接后只由父状态启动子机")
	_equal(record, branch.root.active_path(), &"", "启动前路径为空")
	_equal(record, branch.root.start(&"p", "start").code, &"ok", "启动两层结构")
	_equal(record, branch.root.current(), &"p", "根机当前 ID 是本层 ID")
	_equal(record, branch.child.current(), &"c", "子机当前 ID 是本层 ID")
	_equal(record, branch.root.active_path(), &"p.c", "两层结构活动点路径")
	_equal(record, branch.child.active_path(), &"p.c", "从子机可读取完整路径")
	_equal(record, branch.sequence(), ["p.enter", "c.enter"], "两层实际进入顺序")
	_equal(record, [branch.calls[1][3], branch.calls[3][3]], ["start", "start"], "初始上下文传给两层")
	var parent_token: int = branch.root.active_token()
	var child_token: int = branch.child.active_token()
	_equal(record, [branch.root.is_token_valid(parent_token), branch.child.is_token_valid(child_token)],
		[true, true], "两层各自提交进入 token")
	branch.root.tick(0.25)
	branch.root.physics_tick(0.5)
	_equal(record, branch.sequence([&"update", &"physics_update"]),
		["p.update", "c.update", "p.physics_update", "c.physics_update"], "根机转发两种更新到活动分支")
	_equal(record, branch.root.stop().code, &"ok", "停止两层结构")
	_equal(record, branch.sequence(), ["p.enter", "c.enter", "c.exit", "p.exit"], "两层实际退出顺序")
	_equal(record, [branch.root.active_path(), branch.child.active_path()], [&"", &""], "两层停机后活动路径清空")
	_equal(record, [branch.root.is_token_valid(parent_token), branch.child.is_token_valid(child_token)],
		[false, false], "停止后两层 token 均失效")
	_equal(record, branch.child.request(&"go").code, &"parent_unavailable", "父机停止后子机拒绝请求")
	_equal(record, branch.root.stop().code, &"ok", "重复停止成功")
	_equal(record, branch.sequence().slice(2), ["c.exit", "p.exit"], "重复停止后子父只退出一次")


static func _routing(record: Callable) -> void:
	var branch: Branch = Branch.new()
	var parent_guards: Array[Variant] = []
	var parent_guard: Callable = func(context: Variant) -> bool:
		parent_guards.append(context)
		return true
	var child_guard: Callable = func(context: Variant) -> bool: return context == "inner"
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"go", parent_guard, 100))
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"leave", parent_guard))
	branch.child.add_transition(GmgfTransition.create(&"c", &"d", &"go", child_guard, 2))
	branch.root.start(&"p")
	_equal(record, branch.root.request(&"go", "reject").code, &"ok", "内层守卫拒绝请求也先入队")
	_equal(record, branch.root.flush().code, &"guard_rejected", "内层命中后的拒绝结束本次请求")
	_equal(record, [branch.root.active_path(), parent_guards], [&"p.c", []], "内层守卫拒绝未冒泡")
	_equal(record, branch.root.request(&"go", "inner").code, &"ok", "根机接受两层都有的 go")
	_equal(record, branch.root.active_path(), &"p.c", "请求本身未切换")
	var inner: GmgfResult = branch.root.flush()
	_equal(record, inner.code, &"ok", "内层命中并提交")
	var expected: Dictionary = {
		"from": &"c", "to": &"d", "trigger": &"go", "guard": child_guard,
		"priority": 2, "context": "inner", "path": &"p.d",
	}
	_equal(record, inner.value, [expected], "内层实际转换记录与选中 path")
	_equal(record, branch.child.history(), [expected], "子机保留内层点路径记录")
	_equal(record, branch.root.history(), [expected], "根机历史保留内层点路径记录")
	_equal(record, [branch.root.current(), branch.root.active_path(), parent_guards],
		[&"p", &"p.d", []], "子机命中时父层守卫未执行")
	_equal(record, branch.sequence().slice(2), ["c.exit", "d.enter"], "内层转换实际回调")

	_equal(record, branch.root.request(&"missing").code, &"ok", "两层无匹配请求仍可入队")
	var missing: GmgfResult = branch.root.flush()
	_equal(record, missing.code, &"no_matching_transition", "两层无匹配的拒绝码")
	_equal(record, [missing.value, missing.errors.size()], [[], 1], "两层无匹配只报告一次")
	_equal(record, [branch.root.current(), branch.child.current(), branch.root.active_path()],
		[&"p", &"d", &"p.d"], "无匹配时两层状态与路径均保持")

	_equal(record, branch.root.request(&"leave", "outer").code, &"ok", "父层专用请求入队")
	var outer: GmgfResult = branch.root.flush()
	_equal(record, outer.code, &"ok", "内层无匹配时冒泡成功")
	_equal(record, outer.value, [{
		"from": &"p", "to": &"z", "trigger": &"leave", "guard": parent_guard,
		"priority": 0, "context": "outer", "path": &"z",
	}], "父层实际转换记录，来源为父状态 ID")
	_equal(record, branch.sequence().slice(4), ["d.exit", "p.exit", "z.enter"], "冒泡实际回调顺序")
	_equal(record, branch.sequence().count("p.enter"), 1, "冒泡期间父状态没有重复进入")
	_equal(record, [branch.root.active_path(), branch.child.is_running(), parent_guards],
		[&"z", false, ["outer"]], "冒泡只调用父守卫一次并停子机")
	_equal(record, branch.root.history(), [expected, outer.value[0]], "历史按跨层提交顺序排列")
	branch.root.stop()


static func _queue_order(record: Callable) -> void:
	var branch: Branch = Branch.new()
	branch.child.add_transition(GmgfTransition.create(&"c", &"d", &"step"))
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"leave", Callable(), 99))
	branch.root.start(&"p")
	_equal(record, branch.root.request(&"leave").code, &"ok", "先入队高优先级父层请求")
	_equal(record, branch.child.request(&"step").code, &"ok", "后入队子机请求")
	var batch: GmgfResult = branch.root.flush()
	_equal(record, batch.code, &"ok", "同批消化子机和根机队列")
	_equal(record, _paths(batch.value), [&"p.d", &"z"], "同批实际路径显示子机队列先消化")
	_equal(record, branch.sequence(), ["p.enter", "c.enter", "c.exit", "d.enter", "d.exit", "p.exit", "z.enter"],
		"跨队列转换实际回调顺序")
	branch.root.stop()
	branch.root.start(&"p")
	branch.root.request(&"leave")
	branch.root.request(&"step")
	_equal(record, _paths(branch.root.flush().value), [&"p.d", &"z"], "根机同一队列先消化匹配到内层的请求")
	branch.root.stop()
	branch.root.start(&"p")
	branch.child.request(&"leave")
	branch.child.request(&"missing")
	var direct: GmgfResult = branch.child.flush()
	_equal(record, [direct.code, _paths(direct.value)], [&"ok", [&"z"]], "子机直接请求也可冒泡并停止原分支")
	branch.root.stop()
	branch.root.start(&"p")
	_equal(record, branch.root.flush().value, [], "父机重启未回放已退出子机的待处理请求")
	branch.root.stop()


static func _three_levels(record: Callable) -> void:
	var branch: Branch = Branch.new()
	var leaf: GmgfStateMachine = GmgfStateMachine.new()
	leaf.add_state(&"g", RecordingState.new(&"g", branch.calls))
	leaf.add_transition(GmgfTransition.create(&"g", &"g", &"repeat"), true)
	_equal(record, branch.initial_child.set_child_machine(leaf, &"g").code, &"ok", "为中层状态挂接同类型子机")
	_equal(record, branch.root.start(&"p").code, &"ok", "启动三层结构")
	_equal(record, branch.root.active_path(), &"p.c.g", "三层最深活动路径")
	_equal(record, branch.sequence(), ["p.enter", "c.enter", "g.enter"], "三层实际进入顺序")
	_equal(record, branch.root.request(&"repeat").code, &"ok", "从根机向第三层发送请求")
	var batch: GmgfResult = branch.root.flush()
	_equal(record, [batch.code, _paths(batch.value)], [&"ok", [&"p.c.g"]], "第三层转换记录实际路径")
	_equal(record, [branch.root.active_path(), _paths(branch.root.history())],
		[&"p.c.g", [&"p.c.g"]], "三层活动路径与根机历史路径")
	_equal(record, [branch.child.history(), leaf.history()], [batch.value, batch.value], "各级历史均保留第三层记录")
	_equal(record, branch.root.stop().code, &"ok", "停止三层结构")
	_equal(record, branch.sequence().slice(-3), ["g.exit", "c.exit", "p.exit"], "三层实际退出顺序")


static func _invalid_configuration(record: Callable) -> void:
	for initial: StringName in [&"", &"absent"]:
		var branch: Branch = Branch.new(initial)
		var rejected: GmgfResult = branch.root.start(&"p")
		_equal(record, rejected.code, &"unknown_child", "拒绝子机初始 ID '%s'" % initial)
		_equal(record, [rejected.errors.size(), rejected.errors[0].subject], [1, "p"], "未知子状态诊断定位到父路径")
		_equal(record, [branch.root.is_running(), branch.child.is_running(), branch.root.active_path()],
			[false, false, &""], "无效初始 ID 后无半启动状态")
		_equal(record, branch.calls, [], "无效初始 ID 在任何进入回调之前拒绝")
		_equal(record, branch.root.start(&"z").code, &"ok", "拒绝后可启动其他状态")
		branch.root.stop()
	var branch: Branch = Branch.new()
	var rival: GmgfStateMachine = GmgfStateMachine.new()
	_equal(record, branch.parent.set_child_machine(rival, &"c").code, &"child_already_running", "重复挂接被拒绝")
	_equal(record, branch.parent.child_machine(), branch.child, "重复挂接保留原配置")
	_equal(record, branch.exit_target.set_child_machine(branch.child, &"c").code,
		&"child_already_running", "同一子机不能配置到另一个父状态")
	_equal(record, branch.initial_child.set_child_machine(branch.root, &"p").code,
		&"state_error", "拒绝可能形成循环的挂接")
	_hole_in_target(record)


static func _hole_in_target(record: Callable) -> void:
	var branch: Branch = Branch.new()
	var hole: GmgfStateMachine = GmgfStateMachine.new()
	hole.add_state(&"k", GmgfState.new())
	branch.exit_target.set_child_machine(hole, &"absent")
	branch.root.add_transition(GmgfTransition.create(&"p", &"z", &"leave"))
	branch.root.start(&"p")
	branch.root.request(&"leave")
	_equal(record, branch.root.flush().code, &"unknown_child", "转换目标的初始子状态无效时拒绝")
	_equal(record, [branch.root.active_path(), branch.sequence(), hole.is_running()],
		[&"p.c", ["p.enter", "c.enter"], false], "目标空洞未退出现有分支或启动目标")
	branch.root.stop()


static func _callback_errors(record: Callable) -> void:
	# 在子进程保留真实脚本错误，主 runner 继续检查所有意外错误。
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/support/hfsm_fixtures/callback_error_check.gd",
	], output, true)
	var log: String = "".join(output)
	_equal(record, code, 0, "层级错误隔离子进程退出码")
	_equal(record, [log.count("SCRIPT ERROR: Assertion failed: P4-01"), log.count("ERROR:")],
		[6, 6], "子进程恰好报告六条预期脚本错误")
	var checks: int = 0
	for line: String in log.split("\n"):
		if line.begins_with("HFSM_ERROR_CHECK "):
			var fields: PackedStringArray = line.strip_edges().split(" ", false, 2)
			var observation: String = Marshalls.base64_to_utf8(fields[2]) if fields.size() == 3 else line
			record.call(fields.size() == 3 and fields[1] == "PASS", observation)
			checks += 1
	_equal(record, checks, 18, "子进程完成全部错误隔离断言")


static func _paths(records: Array) -> Array[StringName]:
	var paths: Array[StringName] = []
	for item: Dictionary in records:
		paths.append(item["path"])
	return paths


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际为 %s" % [label, str(actual)])
