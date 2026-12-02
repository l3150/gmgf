extends RefCounted

const DomainPair = preload("res://tests/support/parallel_fixtures/domain_pair.gd")
const Branch = preload("res://tests/support/hfsm_fixtures/branch.gd")


static func run(record: Callable) -> void:
	_registration(record)
	_transitions_and_history(record)
	_queue_and_unknown_domain(record)
	_frame_dispatch_and_stop(record)
	_reentrant_lifecycle(record)
	_single_domain(record)
	_hierarchical_domain(record)
	_callback_errors(record)


static func _registration(record: Callable) -> void:
	var pair: DomainPair = DomainPair.new()
	var parallel: GmgfParallelMachine = pair.parallel
	_equal(record, pair.setup_codes, [&"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok"],
		"状态、转换和两个域均登记成功")
	_equal(record, parallel.domains(), PackedStringArray(["west", "east"]), "域按登记顺序列出")
	_equal(record, parallel.domain(&"west"), pair.west, "按名称取到西域原机")
	_equal(record, parallel.domain(&"east"), pair.east, "按名称取到东域原机")
	_equal(record, parallel.domain(&"missing"), null, "未知域查询返回空")
	_equal(record, parallel.add_domain(&"west", GmgfStateMachine.new()).code, &"duplicate_domain", "拒绝重复域名")
	_equal(record, parallel.domain(&"west"), pair.west, "重复登记保留原机器")
	_equal(record, parallel.add_domain(&"alias", pair.west).code, &"domain_failed", "拒绝为同一机器登记别名")
	var other: GmgfParallelMachine = GmgfParallelMachine.new()
	_equal(record, other.add_domain(&"west", pair.west).code, &"domain_failed", "拒绝两个并行实例驱动同一机器")
	_equal(record, parallel.add_domain(&"absent", null).code, &"domain_failed", "拒绝空机器")
	_equal(record, parallel.add_domain(&"", GmgfStateMachine.new()).code, &"unknown_domain", "拒绝空域名")
	_equal(record, parallel.active_paths(), {&"west": &"", &"east": &""}, "未启动域保留键且路径为空")

	var invalid: GmgfResult = parallel.start({"third": "a", "west": 0})
	_equal(record, invalid.code, &"unknown_domain", "初始映射拒绝未知域")
	_equal(record, invalid.errors.size(), 3, "收集额外域、类型错误和缺失域")
	_equal(record, pair.calls, [], "初始映射形状错误时未调用任何回调")
	var partial: GmgfResult = parallel.start({"west": "absent", "east": "a"})
	_equal(record, [partial.code, partial.errors.size()], [&"domain_failed", 1], "未知初始状态报告域失败")
	_equal(record, parallel.active_paths(), {&"west": &"", &"east": &"a"}, "另一域在启动失败后仍启动")
	_equal(record, parallel.stop().code, &"ok", "可停止部分启动的并行实例")

	_equal(record, parallel.start(DomainPair.INITIAL).code, &"ok", "按 String 和 StringName 映射启动双域")
	_equal(record, parallel.active_paths(), {&"west": &"a", &"east": &"a"}, "活动路径包含两个正确键和值")
	_equal(record, pair.calls_for(&"enter"), [&"east.a", &"west.a", &"east.a"], "有效启动按域登记顺序进入")
	var west_token: int = pair.west.active_token()
	var east_token: int = pair.east.active_token()
	_equal(record, pair.west.is_token_valid(west_token), true, "西域 token 在本域有效")
	_equal(record, pair.east.is_token_valid(east_token), true, "东域 token 在本域有效")
	_equal(record, pair.east.is_token_valid(west_token), false, "西域 token %d 在东域 %d 无效" % [west_token, east_token])
	_equal(record, pair.west.is_token_valid(east_token), false, "东域 token 在西域无效")
	_equal(record, parallel.stop().code, &"ok", "双域停止成功")


static func _transitions_and_history(record: Callable) -> void:
	var pair: DomainPair = DomainPair.new()
	var parallel: GmgfParallelMachine = pair.parallel
	_equal(record, parallel.start(DomainPair.INITIAL).code, &"ok", "启动历史测试双域")
	var east_token: int = pair.east.active_token()
	for step: int in range(3):
		_equal(record, parallel.request(&"west", &"go").code, &"ok", "西域第 %d 次请求入队" % (step + 1))
		_equal(record, parallel.tick(0.1).code, &"ok", "西域第 %d 次转换已推进" % (step + 1))
	_equal(record, parallel.active_paths(), {&"west": &"b", &"east": &"a"}, "西域三次转换后的双域活动路径")
	_equal(record, pair.east.active_token(), east_token, "西域转换期间东域保留原 token")
	_equal(record, [pair.west.history().size(), pair.east.history().size()], [3, 0], "西域已有三条历史，东域没有历史")

	for step: int in range(2):
		_equal(record, parallel.request(&"west", &"go", "west context").code, &"ok", "同帧请求西域 go")
		_equal(record, parallel.request(&"east", &"go", "east context").code, &"ok", "同帧请求东域 go")
		var expected: Dictionary = {&"west": &"a", &"east": &"c"} if step == 0 else {&"west": &"b", &"east": &"a"}
		_equal(record, parallel.tick(0.1).code, &"ok", "同帧处理两域 go")
		_equal(record, parallel.active_paths(), expected, "相同触发器按各域的转换表提交")
	_equal(record, pair.west.history().size(), 5, "西域独立历史有五条")
	_equal(record, pair.east.history().size(), 2, "东域独立历史有两条")
	_equal(record, pair.west.history().back(),
		{"from": &"a", "to": &"b", "trigger": &"go", "guard": Callable(), "priority": 2,
			"context": "west context", "path": &"b"},
		"西域物化记录含点路径与六个转换字段")
	_equal(record, pair.east.history().back().get("context"), "east context", "东域历史保存本域上下文")
	parallel.stop()


static func _queue_and_unknown_domain(record: Callable) -> void:
	var pair: DomainPair = DomainPair.new()
	var parallel: GmgfParallelMachine = pair.parallel
	parallel.start(DomainPair.INITIAL)
	var accepted: Array[StringName] = []
	for index: int in range(8):
		accepted.append(parallel.request(&"west", &"go", index).code)
	_equal(record, accepted, [&"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok", &"ok"], "西域八个请求填满自身队列")
	_equal(record, parallel.request(&"west", &"go").code, &"queue_full", "西域第九个请求返回 queue_full")
	_equal(record, parallel.request(&"missing", &"go").code, &"unknown_domain", "未知域请求明确拒绝")
	_equal(record, parallel.active_paths(), {&"west": &"a", &"east": &"a"}, "所有请求仍待处理，活动路径保持")
	_equal(record, parallel.request(&"east", &"go").code, &"ok", "西域队列满时东域仍可入队")
	_equal(record, parallel.tick(0.1).code, &"ok", "入队拒绝未遗留为帧诊断")
	_equal(record, parallel.active_paths(), {&"west": &"a", &"east": &"c"}, "饱和西域与东域各自消化请求")
	_equal(record, [pair.west.history().size(), pair.east.history().size()], [8, 1], "队满及未知域的请求均未进入任一历史")
	parallel.stop()


static func _frame_dispatch_and_stop(record: Callable) -> void:
	var pair: DomainPair = DomainPair.new()
	var parallel: GmgfParallelMachine = pair.parallel
	parallel.start(DomainPair.INITIAL)
	_equal(record, parallel.tick(0.1).code, &"ok", "双域普通帧成功")
	_equal(record, pair.calls_for(&"update"), [&"west.a", &"east.a"], "普通帧实际更新顺序及调用次数")
	_equal(record, pair.calls_for(&"physics_update").size(), 0, "普通帧的物理更新计数为零")
	_equal(record, parallel.request(&"east", &"go").code, &"ok", "物理帧前为东域入队")
	_equal(record, parallel.tick(0.2, true).code, &"ok", "双域物理帧成功")
	_equal(record, pair.calls_for(&"physics_update"), [&"west.a", &"east.a"], "物理帧实际更新顺序及调用次数")
	_equal(record, pair.calls_for(&"update").size(), 2, "物理帧后普通更新计数保持")
	_equal(record, pair.east.history().size(), 0, "物理帧仍保留待处理请求")
	_equal(record, pair.west.stop().code, &"ok", "西域单独停止")
	_equal(record, parallel.request(&"west", &"go").code, &"not_running", "已停的西域拒绝请求")
	_equal(record, parallel.active_paths(), {&"west": &"", &"east": &"a"}, "已停西域以空路径保留在字典")
	_equal(record, parallel.tick(0.1).code, &"ok", "西域停止后东域继续普通帧")
	_equal(record, pair.calls_for(&"update"), [&"west.a", &"east.a", &"east.c"], "东域再更新一次，西域更新计数保持")
	_equal(record, pair.east.current(), &"c", "东域在普通帧消化物理帧期间保留的请求")
	_equal(record, parallel.stop().code, &"ok", "并行停止接受已停的域")
	_equal(record, parallel.active_paths(), {&"west": &"", &"east": &""}, "两域停止后都保留空路径")
	_equal(record, parallel.stop().code, &"ok", "重复停止成功")


static func _reentrant_lifecycle(record: Callable) -> void:
	var pair: DomainPair = DomainPair.new()
	var parallel: GmgfParallelMachine = pair.parallel
	var callback_codes: Array[StringName] = []
	parallel.start(DomainPair.INITIAL)
	pair.west_initial.hooks[&"update"] = func() -> void:
		callback_codes.assign([
			parallel.tick(0.1).code,
			parallel.stop().code,
			parallel.start(DomainPair.INITIAL).code,
			parallel.add_domain(&"new", GmgfStateMachine.new()).code,
			parallel.request(&"west", &"go").code,
		])
	_equal(record, parallel.tick(0.1).code, &"ok", "当前帧完成自己的域遍历")
	_equal(record, callback_codes, [&"domain_failed", &"domain_failed", &"domain_failed", &"domain_failed", &"ok"],
		"回调内拒绝重入驱动及登记，仍允许请求入队")
	_equal(record, pair.calls_for(&"update"), [&"west.a", &"east.a"], "重入请求保留到下一帧，每域只更新一次")
	pair.west_initial.hooks.clear()
	_equal(record, parallel.tick(0.1).code, &"ok", "下一帧消化回调请求")
	_equal(record, parallel.active_paths(), {&"west": &"b", &"east": &"a"}, "回调请求仅在西域提交")
	parallel.stop()


static func _single_domain(record: Callable) -> void:
	var parallel: GmgfParallelMachine = GmgfParallelMachine.new()
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	machine.add_state(&"a", GmgfState.new())
	machine.add_state(&"b", GmgfState.new())
	machine.add_transition(GmgfTransition.create(&"a", &"b", &"go"))
	_equal(record, parallel.add_domain(&"only", machine).code, &"ok", "仅登记单域")
	_equal(record, parallel.start({&"only": &"a"}).code, &"ok", "启动单域")
	_equal(record, parallel.request(&"only", &"go").code, &"ok", "单域请求成功")
	_equal(record, parallel.tick(0.1).code, &"ok", "单域推进成功")
	_equal(record, parallel.active_paths(), {&"only": &"b"}, "单域仍能提交转换")
	_equal(record, parallel.stop().code, &"ok", "单域关闭成功")


static func _hierarchical_domain(record: Callable) -> void:
	var branch: Branch = Branch.new()
	var parallel: GmgfParallelMachine = GmgfParallelMachine.new()
	_equal(record, parallel.add_domain(&"child", branch.child).code, &"domain_failed", "活动树的子机不能再登记为独立域")
	_equal(record, parallel.add_domain(&"tree", branch.root).code, &"ok", "层级根机可作为域")
	_equal(record, GmgfState.new().set_child_machine(branch.root, &"p").code,
		&"child_already_running", "已登记的域不能再挂为另一活动树的子机")
	_equal(record, parallel.start({&"tree": &"p"}).code, &"ok", "并行实例启动域内层级树")
	_equal(record, parallel.active_paths(), {&"tree": &"p.c"}, "活动路径指向域内最深状态")
	_equal(record, parallel.stop().code, &"ok", "并行实例停止域内层级树")


static func _callback_errors(record: Callable) -> void:
	# 子进程触发真实脚本故障，主入口继续监测所有意外脚本错误。
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/support/parallel_fixtures/callback_error_check.gd",
	], output, true)
	var log: String = "".join(output)
	_equal(record, code, 0, "并行故障验证子进程退出码")
	_equal(record, [log.count("SCRIPT ERROR: Assertion failed: P4-02"), log.count("ERROR:")],
		[4, 4], "子进程恰好报告四条预期脚本错误")
	var checks: int = 0
	for line: String in log.split("\n"):
		if line.begins_with("PARALLEL_ERROR_CHECK "):
			var fields: PackedStringArray = line.strip_edges().split(" ", false, 2)
			var observation: String = Marshalls.base64_to_utf8(fields[2]) if fields.size() == 3 else line
			record.call(fields.size() == 3 and fields[1] == "PASS", observation)
			checks += 1
	_equal(record, checks, 25, "子进程完成全部故障隔离断言")


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际为 %s" % [label, str(actual)])
