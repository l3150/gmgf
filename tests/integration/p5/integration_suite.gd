extends RefCounted

const Demo = preload("res://examples/minimal_demo/main.gd")
const DemoAI = preload("res://examples/minimal_demo/modules/ai.gd")
const DemoBattle = preload("res://examples/minimal_demo/modules/battle.gd")
const Scene = preload("res://examples/minimal_demo/reaction_demo.tscn")
const ACTION: StringName = &"demo.complete_action"
const BONUS: StringName = &"demo.bonus_action"


class RecordingSink extends RefCounted:
	var calls: Array[Array] = []

	func travel(name: StringName) -> void:
		calls.append([&"travel", name])

	func set_param(path: StringName, value: Variant) -> void:
		calls.append([&"set_param", path, value])


## 验证动画桥与真实战斗宿主的无头集成。
static func run(tree: SceneTree, record: Callable, earlier_passes: int = -1) -> void:
	if earlier_passes >= 0:
		record.call(earlier_passes >= 1242, "前序套件通过 %d 条" % earlier_passes)
	record.call(GmgfStateMachine.new().has_signal(&"state_changed"), "普通与层级机器提供已提交路径的订阅信号")
	record.call(GmgfStackMachine.new().has_signal(&"state_changed"), "栈式机器提供已提交栈顶的订阅信号")
	_check_hierarchy_bridge(record)
	_check_stack_bridge(record)
	_check_battle_frames(tree, record)
	await _check_optional_paths(tree, record)


static func _check_hierarchy_bridge(record: Callable) -> void:
	var child: GmgfStateMachine = GmgfStateMachine.new()
	var parent: GmgfState = GmgfState.new()
	var root: GmgfStateMachine = GmgfStateMachine.new()
	var configured: Array[GmgfResult] = [
		child.add_state(&"leaf", GmgfState.new()),
		child.add_state(&"unknown", GmgfState.new()),
		child.add_transition(GmgfTransition.create(&"leaf", &"leaf", &"repeat"), true),
		child.add_transition(GmgfTransition.create(&"leaf", &"unknown", &"leave")),
		child.add_transition(GmgfTransition.create(&"unknown", &"leaf", &"return")),
		parent.set_child_machine(child, &"leaf"),
		root.add_state(&"parent", parent),
	]
	for result: GmgfResult in configured:
		if not result.ok:
			record.call(false, "层级桥夹具配置失败，%s" % result.code)
			return
	var sink: RecordingSink = RecordingSink.new()
	var bridge: GmgfAnimationBridge = GmgfAnimationBridge.new({
		"parent.leaf": {"travel": &"leaf_pose", "params": {&"pose/z": false, &"pose/a": 2}},
	}, sink)
	_equal(record, bridge.bind(root), OK, "桥绑定层级根机")
	_equal(record, root.start(&"parent").code, &"ok", "层级根机进入初始分支")
	_equal(record, sink.calls.size(), 0, "启动后等待桥 flush")
	_equal(record, bridge.flush().size(), 0, "最深路径命中映射")
	var mapped: Array[Array] = [[&"travel", &"leaf_pose"], [&"set_param", &"pose/a", 2], [&"set_param", &"pose/z", false]]
	_equal(record, sink.calls, mapped, "层级初始调用序列")

	root.request(&"repeat")
	root.request(&"repeat")
	var batch: GmgfResult = root.flush()
	_equal(record, [batch.code, batch.value.size()], [&"ok", 2], "同路径提交两次自转换")
	var before: int = sink.calls.size()
	_equal(record, before, 3, "重复进入在桥 flush 前的调用数")
	_equal(record, bridge.flush().size(), 0, "重复路径分别命中映射")
	_equal(record, [before, sink.calls.size()], [3, 9], "重复进入在桥 flush 前后的调用数")
	_equal(record, sink.calls.slice(before), mapped + mapped, "重复进入的两组独立调用")

	root.request(&"leave")
	root.request(&"missing")
	root.request(&"return")
	batch = root.flush()
	_equal(record, [batch.code, batch.value.size(), root.active_path()],
		[&"no_matching_transition", 2, &"parent.leaf"], "同批拒绝一项，其余两次转换提交")
	var diagnostics: Array[GmgfDiagnostic] = bridge.flush()
	_equal(record, sink.calls.slice(9), [[&"travel", &""]] + mapped, "按每次提交路径交付缺失映射和下一次进入")
	var diagnostic_codes: Array[StringName] = []
	var diagnostic_paths: PackedStringArray = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		diagnostic_codes.append(diagnostic.code)
		diagnostic_paths.append(diagnostic.subject)
	_equal(record, diagnostic_codes, [&"animation_unmapped"], "未映射路径诊断码")
	_equal(record, diagnostic_paths, PackedStringArray(["parent.unknown"]), "未映射诊断定位最深路径")
	_equal(record, bridge.flush().size(), 0, "空批无重复诊断")

	root.request(&"leave")
	_equal(record, root.flush().code, &"ok", "解绑前有待交付状态")
	bridge.unbind()
	root.request(&"return")
	_equal(record, root.flush().code, &"ok", "解绑后机器仍提交状态变化")
	_equal(record, bridge.flush().size(), 0, "解绑丢弃待交付诊断")
	_equal(record, sink.calls.size(), 13, "解绑前后计数保持不变")
	root.stop()


static func _check_stack_bridge(record: Callable) -> void:
	var stack: GmgfStackMachine = GmgfStackMachine.new()
	var child: GmgfStateMachine = GmgfStateMachine.new()
	var base: GmgfState = GmgfState.new()
	child.add_state(&"deeper", GmgfState.new())
	base.set_child_machine(child, &"deeper")
	stack.add_state(&"base", base)
	stack.add_state(&"overlay", GmgfState.new())
	stack.add_transition(GmgfTransition.create(&"base", &"base", &"repeat"), true)
	var sink: RecordingSink = RecordingSink.new()
	var bridge: GmgfAnimationBridge = GmgfAnimationBridge.new({
		&"base": {"travel": &"base_pose"},
		&"overlay": {"travel": &"overlay_pose"},
	}, sink)
	_equal(record, bridge.bind(stack), OK, "桥绑定栈")
	_equal(record, stack.start(&"base").code, &"ok", "有子机的栈底启动")
	_equal(record, stack.push(&"overlay").code, &"ok", "栈顶切换到临时层")
	_equal(record, stack.pop().code, &"ok", "栈恢复到底层")
	stack.request(&"repeat")
	stack.request(&"repeat")
	_equal(record, stack.flush().value.size(), 2, "栈内普通机提交两次转换")
	_equal(record, stack.pop().code, &"stack_underflow", "拒绝弹出底层")
	_equal(record, sink.calls.size(), 0, "栈提交后 sink 等待桥 flush")
	_equal(record, bridge.flush().size(), 0, "栈按栈顶而非子路径查找映射")
	_equal(record, sink.calls, [[&"travel", &"base_pose"], [&"travel", &"overlay_pose"],
		[&"travel", &"base_pose"], [&"travel", &"base_pose"], [&"travel", &"base_pose"]], "栈启动、压入、恢复及两次重入的调用顺序")
	bridge.unbind()
	stack.stop()


static func _check_battle_frames(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = Scene.instantiate() as Demo
	var sink: RecordingSink = RecordingSink.new()
	demo.save_slot = ""
	demo.animation_sink = sink
	tree.root.add_child(demo)
	demo.set_process(false)
	if not demo.start_result.ok:
		record.call(false, "受击场景启动失败，%s" % str(demo.start_result.errors))
		demo.free()
		return
	var entry: GmgfStartResult.Entry = demo.start_result.entry
	var battle: DemoBattle = entry.get_service(DemoBattle.SERVICE) as DemoBattle
	var ai: DemoAI = entry.get_service(DemoAI.SERVICE) as DemoAI
	var score: GmgfDemoScore = entry.get_service(GmgfDemoScore.SERVICE) as GmgfDemoScore
	var assembled: bool = battle != null and ai != null and score != null
	record.call(assembled and demo.start_result.started.size() == 5, "真实场景启动五个模块并发布战斗、决策、计分服务")
	if not assembled:
		demo.free()
		return
	_equal(record, [demo.definitions.get(BONUS).get("power"), demo.definitions.get(ACTION).get("power")],
		[8, 3], "决策读取真实动作定义")
	_equal(record, score.add(20), 20, "计分服务准备初始分数")
	_equal(record, battle.receive_hit().code, &"battle_not_active", "未开始回合拒绝受击")
	_equal(record, sink.calls.size(), 0, "实际宿主启动后等待帧交付")

	var frames: Array[Array] = []
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, demo.parallel.request(&"battle", &"begin", String(ACTION)).code, &"ok", "按定义请求开始战斗")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, battle.reaction_snapshot(), [&"active"], "活动回合启动一层真实状态栈")
	_equal(record, ai.decide(BONUS).code, &"ok", "接收条件为真的决策")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, ai.counters(), {"ticks": 1, "conditions": 1, "deduct_ticks": 1}, "第一帧 RUNNING 执行计数")
	_equal(record, score.value(), 20, "扣分动作首帧尚未写分")
	_equal(record, ai.decide(ACTION).code, &"decision_unavailable", "暂停前拒绝覆盖正在执行的决策")

	var trace_start: int = battle.lifecycle_trace().size()
	_equal(record, battle.receive_hit(&"impact").value, {"state": &"hit", "context": &"impact", "depth": 2}, "受击压栈提交记录")
	_equal(record, battle.reaction_snapshot(), [&"active", &"hit"], "受击栈从底到顶")
	_equal(record, battle.lifecycle_trace().slice(trace_start), ["active.exit", "hit.enter"], "压栈生命周期顺序")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, sink.calls.slice(3), [[&"travel", &"hit_pose"], [&"set_param", &"pose/intensity", 0.5]], "受击帧的动画名与参数")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, ai.counters(), {"ticks": 1, "conditions": 1, "deduct_ticks": 1}, "两帧受击期间保留决策断点")
	_equal(record, battle.snapshot(), {"state": "battle.round.active"}, "临时受击时沿用稳定的存档路径")
	_equal(record, battle.recover_hit(&"recovered").value, {"state": &"active", "context": &"recovered", "depth": 1}, "受击恢复提交记录")
	_equal(record, battle.lifecycle_trace().slice(trace_start),
		["active.exit", "hit.enter", "hit.exit", "active.resume"], "压栈与恢复实际生命周期")
	_equal(record, battle.lifecycle_trace().count("active.enter"), 1, "恢复后 active.enter 次数")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, ai.counters(), {"ticks": 2, "conditions": 1, "deduct_ticks": 2}, "弹栈后从 RUNNING 断点续跑，前置条件未重跑")
	_equal(record, [frames[2][0], score.value()], [20, 12], "条件为真时恢复扣分的前后值")
	_equal(record, ai.decide(ACTION).code, &"ok", "接收条件为假的决策")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, [frames[5][0], score.value()], [12, 15], "条件为假时另一分支加分的前后值")
	_equal(record, ai.counters(), {"ticks": 3, "conditions": 2, "deduct_ticks": 2}, "加分分支没有推进扣分动作")

	_equal(record, ai.decide(BONUS).code, &"ok", "开始连续两帧决策")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, ai.counters(), {"ticks": 4, "conditions": 3, "deduct_ticks": 3}, "连续两帧的第一帧计数")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, ai.counters(), {"ticks": 5, "conditions": 3, "deduct_ticks": 4}, "连续两帧的第二帧续跑计数")
	_equal(record, [frames[7][0], score.value()], [15, 7], "连续两帧仅在完成时扣分")
	_equal(record, [battle.receive_hit().code, battle.recover_hit().code], [&"ok", &"ok"], "同帧先压入再恢复")
	_equal(record, sink.calls.size(), 7, "同帧两次状态变化尚未交付")
	_frame(demo, record, frames, score, battle, sink)
	_equal(record, frames, [[20, 0, 1], [20, 1, 3], [20, 1, 3], [20, 2, 5], [20, 2, 5],
		[12, 1, 7], [15, 1, 7], [15, 1, 7], [7, 1, 7], [7, 1, 11]], "十帧逐帧分数、栈深度和桥调用次数")
	_equal(record, frames.back(), [7, 1, 11], "十帧收尾分数、栈深度和桥调用次数")
	_equal(record, sink.calls, [[&"travel", &"ready_pose"],
		[&"travel", &"action_pose"], [&"set_param", &"pose/intensity", 1.0],
		[&"travel", &"hit_pose"], [&"set_param", &"pose/intensity", 0.5],
		[&"travel", &"action_pose"], [&"set_param", &"pose/intensity", 1.0],
		[&"travel", &"hit_pose"], [&"set_param", &"pose/intensity", 0.5],
		[&"travel", &"action_pose"], [&"set_param", &"pose/intensity", 1.0]], "战斗三种假动画及参数完整序列")
	_equal(record, battle.lifecycle_trace().count("active.enter"), 1, "两次受击恢复后 active.enter 次数")
	_equal(record, demo.definitions.get(BONUS).get("power"), 8, "决策未写回数据层定义")
	_equal(record, ai.decide(&"missing").code, &"missing_definition", "决策拒绝未登记的动作定义")
	_equal(record, ai.decide(BONUS).code, &"ok", "接收分数不足的扣分决策")
	demo.advance_battle_frame(1.0 / 60.0)
	demo.advance_battle_frame(1.0 / 60.0)
	_equal(record, score.value(), 7, "扣分余额不足时保留分数")
	demo.free()
	_equal(record, ai.decide(ACTION).code, &"decision_unavailable", "停机后的决策服务拒绝请求")
	_equal(record, battle.reaction_snapshot(), [], "场景退出清空运行时栈")
	_equal(record, sink.calls.size(), 11, "场景退出断开表现订阅")


static func _frame(demo: Demo, record: Callable, frames: Array[Array],
		score: GmgfDemoScore, battle: DemoBattle, sink: RecordingSink) -> void:
	_equal(record, demo.advance_battle_frame(1.0 / 60.0).code, &"ok", "场景第 %d 帧推进结果" % (frames.size() + 1))
	frames.append([score.value(), battle.reaction_snapshot().size(), sink.calls.size()])


static func _check_optional_paths(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = Scene.instantiate() as Demo
	demo.save_slot = ""
	demo.profile = demo.profile.duplicate() as GmgfProfile
	demo.profile.overrides = {DemoAI.SERVICE: false}
	tree.root.add_child(demo)
	var started: bool = demo.start_result.ok and demo.parallel != null
	record.call(started, "关闭 AI 且未注入 sink 时继续装配原战斗和流程域")
	if started:
		var entry: GmgfStartResult.Entry = demo.start_result.entry
		_equal(record, entry.get_service(DemoAI.SERVICE), null, "关闭 AI 后未发布决策服务")
		demo.parallel.request(&"battle", &"begin", String(ACTION))
		await tree.process_frame
		await tree.process_frame
		_equal(record, demo.parallel.active_paths()[&"battle"], &"battle.round.active", "真实 SceneTree 普通帧提交战斗转换")
		var battle: DemoBattle = entry.get_service(DemoBattle.SERVICE) as DemoBattle
		_equal(record, [battle.receive_hit().code, battle.recover_hit().code], [&"ok", &"ok"], "关闭 AI 和动画桥时受击仍可恢复")
	demo.free()


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际 %s" % [label, str(actual)])
