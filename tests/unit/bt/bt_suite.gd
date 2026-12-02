extends RefCounted

const RecordingAction = preload("res://tests/support/bt_fixtures/recording_action.gd")
const SUCCESS: int = GmgfBTStatus.SUCCESS
const FAILURE: int = GmgfBTStatus.FAILURE
const RUNNING: int = GmgfBTStatus.RUNNING


class FakeClock extends RefCounted:
	var now: float = 0.0

	func seconds() -> float:
		return now


## 验证七种节点、实际跨帧推进和装配边界。
static func run(frames: SceneTree, check: Callable) -> void:
	_short_circuit(check)
	await _resume_sequence(frames, check)
	await _resume_selector(frames, check)
	_inverter_and_leaves(check)
	await _repeat(frames, check)
	_cooldown(check)
	_limits(check)
	_reset_and_context(check)
	_blackboard(check)


static func _short_circuit(check: Callable) -> void:
	var log: Array[String] = []
	var first: RecordingAction = RecordingAction.new("first", [SUCCESS], log)
	var second: RecordingAction = RecordingAction.new("second", [SUCCESS], log)
	var sequence: GmgfBTSequence = GmgfBTSequence.new([first, second])
	check.call(sequence.tick({}) == SUCCESS, "Sequence 全成功返回 SUCCESS")
	check.call(log == ["first", "second"], "Sequence 全成功执行顺序 %s" % [log])
	check.call(sequence.status() == SUCCESS, "Sequence 记录 SUCCESS")
	check.call(sequence.tick({}) == SUCCESS and first.tick_count == 2, "Sequence 结束后下轮从头开始")

	log.clear()
	var rejection: RecordingAction = RecordingAction.new("rejection", [FAILURE], log)
	var later: RecordingAction = RecordingAction.new("later", [SUCCESS], log)
	sequence = GmgfBTSequence.new([first, rejection, later])
	check.call(sequence.tick({}) == FAILURE, "Sequence 中途失败返回 FAILURE")
	check.call(log == ["first", "rejection"], "Sequence 短路执行顺序 %s" % [log])
	check.call(later.tick_count == 0, "失败后的 Sequence 兄弟未执行")

	log.clear()
	var selector: GmgfBTSelector = GmgfBTSelector.new([rejection, first, later])
	check.call(selector.tick({}) == SUCCESS, "Selector 首个成功返回 SUCCESS")
	check.call(log == ["rejection", "first"], "Selector 短路执行顺序 %s" % [log])
	check.call(later.tick_count == 0, "成功后的 Selector 兄弟未执行")
	log.clear()
	var another: RecordingAction = RecordingAction.new("another", [FAILURE], log)
	selector = GmgfBTSelector.new([rejection, another])
	check.call(selector.tick({}) == FAILURE, "Selector 全失败返回 FAILURE")
	check.call(log == ["rejection", "another"], "Selector 全失败执行顺序 %s" % [log])
	check.call(GmgfBTSequence.new([]).tick({}) == SUCCESS, "空 Sequence 返回 SUCCESS")
	check.call(GmgfBTSelector.new([]).tick({}) == FAILURE, "空 Selector 返回 FAILURE")


static func _resume_sequence(frames: SceneTree, check: Callable) -> void:
	var log: Array[String] = []
	var first: RecordingAction = RecordingAction.new("first", [SUCCESS], log)
	var active: RecordingAction = RecordingAction.new("active", [RUNNING, RUNNING, SUCCESS], log)
	var last: RecordingAction = RecordingAction.new("last", [SUCCESS], log)
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	var context: Dictionary = {}
	check.call(tree.set_root(GmgfBTSequence.new([first, active, last])).ok, "安装 Sequence")
	check.call(tree.tick(context) == RUNNING, "Sequence 第 1 帧停在 RUNNING 子节点")
	var first_frame: Array[int] = [first.tick_count, active.tick_count, last.tick_count]
	check.call(first_frame == [1, 1, 0], "Sequence 第 1 帧计数 %s" % [first_frame])
	await frames.process_frame
	check.call(tree.tick(context) == RUNNING, "Sequence 第 2 帧仍在同一个 RUNNING 子节点")
	var second_frame: Array[int] = [first.tick_count, active.tick_count, last.tick_count]
	check.call(second_frame == [1, 2, 0], "Sequence 第 2 帧计数 %s" % [second_frame])
	check.call(active.reset_count == 0 and active.status() == RUNNING, "两帧 RUNNING 未误重置 Action")
	await frames.process_frame
	check.call(tree.tick(context) == SUCCESS, "Action 第 3 帧成功，Sequence 继续执行尾节点")
	check.call(log == ["first", "active", "active", "active", "last"], "Sequence 跨帧执行顺序 %s" % [log])
	check.call(active.tick_count == 3 and active.status() == SUCCESS, "Action 三帧计数正确并记录最终结果")
	check.call(active.reset_count == 0 and active.reset_calls == 0, "Action 完成后仍未被隐式重置")


static func _resume_selector(frames: SceneTree, check: Callable) -> void:
	var log: Array[String] = []
	var first: RecordingAction = RecordingAction.new("first", [FAILURE], log)
	var active: RecordingAction = RecordingAction.new("active", [RUNNING, FAILURE], log)
	var last: RecordingAction = RecordingAction.new("last", [SUCCESS], log)
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	var context: Dictionary = {}
	check.call(tree.set_root(GmgfBTSelector.new([first, active, last])).ok, "安装 Selector")
	check.call(tree.tick(context) == RUNNING, "Selector 第 1 帧停在 RUNNING 子节点")
	var first_frame: Array[int] = [first.tick_count, active.tick_count, last.tick_count]
	check.call(first_frame == [1, 1, 0], "Selector 第 1 帧计数 %s" % [first_frame])
	await frames.process_frame
	check.call(tree.tick(context) == SUCCESS, "Selector 第 2 帧当前子节点失败后选择下一节点")
	var second_frame: Array[int] = [first.tick_count, active.tick_count, last.tick_count]
	check.call(second_frame == [1, 2, 1], "Selector 第 2 帧计数 %s" % [second_frame])
	check.call(log == ["first", "active", "active", "last"], "Selector 跨帧执行顺序 %s" % [log])


static func _inverter_and_leaves(check: Callable) -> void:
	var condition: GmgfBTCondition = GmgfBTCondition.new(func(board: Dictionary) -> bool: return board["enabled"])
	check.call(condition.tick({"enabled": true}) == SUCCESS, "Condition true 返回 SUCCESS")
	check.call(condition.tick({"enabled": false}) == FAILURE, "Condition false 返回 FAILURE")
	var inverter: GmgfBTInverter = GmgfBTInverter.new(condition)
	check.call(inverter.tick({"enabled": true}) == FAILURE, "Inverter 把 SUCCESS 反转为 FAILURE")
	check.call(inverter.tick({"enabled": false}) == SUCCESS, "Inverter 把 FAILURE 反转为 SUCCESS")
	var log: Array[String] = []
	var action: RecordingAction = RecordingAction.new("nested", [SUCCESS], log)
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	check.call(tree.set_root(GmgfBTSequence.new([inverter, action])).ok, "装配嵌套 Sequence")
	check.call(tree.tick({"enabled": false}) == SUCCESS, "Sequence 中的 Inverter 放行后继 Action")
	check.call(log == ["nested"], "嵌套 Action 执行轨迹 %s" % [log])
	check.call(tree.depth() == 3 and tree.node_count() == 4, "嵌套树深度为 3，节点数为 4")

	var running: RecordingAction = RecordingAction.new("running", [RUNNING, SUCCESS], log)
	var running_inverter: GmgfBTInverter = GmgfBTInverter.new(running)
	var context: Dictionary = {}
	check.call(running_inverter.tick(context) == RUNNING, "Inverter 原样透传 RUNNING")
	check.call(running_inverter.status() == RUNNING and running.status() == RUNNING, "Inverter 和子节点都记录 RUNNING")
	check.call(running_inverter.tick(context) == FAILURE, "Inverter 续跑后反转子节点成功结果")
	check.call(running.tick_count == 2 and running.reset_count == 0, "Inverter 续跑始终只推进同一子节点")


static func _repeat(frames: SceneTree, check: Callable) -> void:
	var log: Array[String] = []
	var child: RecordingAction = RecordingAction.new("child", [SUCCESS], log)
	var fixed: GmgfBTRepeat = GmgfBTRepeat.new(child, 3)
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	var context: Dictionary = {}
	check.call(tree.set_root(fixed).ok, "安装 Repeat(3)")
	check.call(tree.tick(context) == RUNNING, "Repeat(3) 第一轮成功后返回 RUNNING")
	check.call(child.tick_count == 1 and child.reset_calls == 1, "Repeat(3) 第一轮调用一次子节点 reset")
	await frames.process_frame
	check.call(tree.tick(context) == RUNNING, "Repeat(3) 第二轮成功后返回 RUNNING")
	await frames.process_frame
	check.call(tree.tick(context) == SUCCESS, "Repeat(3) 第三轮成功后结束")
	check.call(child.tick_count == 3 and child.reset_calls == 3, "Repeat(3) 实际推进 %d 次、重置 %d 次" % [child.tick_count, child.reset_calls])
	check.call(log == ["child", "reset:child", "child", "reset:child", "child", "reset:child"], "Repeat(3) 推进和重置顺序 %s" % [log])

	var endless_child: RecordingAction = RecordingAction.new("endless", [SUCCESS], log)
	var endless: GmgfBTRepeat = GmgfBTRepeat.new(endless_child, -1)
	check.call(tree.set_root(endless).ok, "安装 Repeat(-1)")
	var results: Array[int] = []
	for frame: int in range(8):
		await frames.process_frame
		results.append(tree.tick(context))
	check.call(results == [RUNNING, RUNNING, RUNNING, RUNNING, RUNNING, RUNNING, RUNNING, RUNNING], "Repeat(-1) 连续 8 帧返回 %s" % [results])
	check.call(endless_child.tick_count == 8 and endless_child.reset_calls == 8, "无限重复每帧推进并重置一次")

	var variable: RecordingAction = RecordingAction.new("variable", [RUNNING, SUCCESS], log)
	var repeat_running: GmgfBTRepeat = GmgfBTRepeat.new(variable, 2)
	check.call(repeat_running.tick(context) == RUNNING and variable.reset_count == 0, "Repeat 子节点运行中保留本轮断点")
	check.call(repeat_running.tick(context) == RUNNING and variable.reset_count == 1, "Repeat 子节点成功后才重置")
	check.call(repeat_running.tick(context) == RUNNING and variable.reset_count == 1, "Repeat 下一轮重新执行子节点")
	check.call(repeat_running.tick(context) == SUCCESS and variable.reset_count == 2, "Repeat 在第二次完整迭代后结束")

	var failing: RecordingAction = RecordingAction.new("failing", [FAILURE], log)
	check.call(GmgfBTRepeat.new(failing, 3).tick(context) == FAILURE, "Repeat 传播子节点失败")
	check.call(failing.tick_count == 1 and failing.reset_count == 0, "失败迭代直接结束")
	check.call(GmgfBTRepeat.new(failing, 0).tick(context) == SUCCESS and failing.tick_count == 1, "Repeat(0) 直接成功且跳过子节点")


static func _cooldown(check: Callable) -> void:
	var clock: FakeClock = FakeClock.new()
	var log: Array[String] = []
	var child: RecordingAction = RecordingAction.new("timed", [SUCCESS], log)
	var context: Dictionary = {}
	var cooldown: GmgfBTCooldown = GmgfBTCooldown.new(child, 0.5, clock.seconds)
	check.call(cooldown.tick(context) == SUCCESS and child.tick_count == 1, "Cooldown(0.5) 首次放行")
	clock.now = 0.49
	var before: int = child.tick_count
	check.call(cooldown.tick(context) == FAILURE, "Cooldown(0.5) 时间 0.49 秒拒绝推进")
	var blocked_ticks: int = child.tick_count - before
	check.call(blocked_ticks == 0, "冷却期内子节点新增 tick 次数为 %d" % blocked_ticks)
	clock.now = 0.5
	check.call(cooldown.tick(context) == SUCCESS and child.tick_count == 2, "到达 0.5 秒边界时再次放行")
	check.call(cooldown.tick(context) == FAILURE, "第二次放行后重新开始冷却")
	cooldown.reset()
	check.call(cooldown.tick(context) == SUCCESS and child.tick_count == 3, "reset 清除冷却期限并再次放行")

	var active: RecordingAction = RecordingAction.new("active", [RUNNING, FAILURE, SUCCESS], log)
	cooldown = GmgfBTCooldown.new(active, 0.5, clock.seconds)
	check.call(cooldown.tick(context) == RUNNING, "Cooldown 首次放行 RUNNING 子节点")
	clock.now = 0.6
	check.call(cooldown.tick(context) == FAILURE and active.tick_count == 2, "运行中的子节点在间隔内继续推进并返回失败")
	clock.now = 1.0
	check.call(cooldown.tick(context) == FAILURE and active.tick_count == 2, "冷却从子节点结束时开始计时")
	clock.now = 1.1
	check.call(cooldown.tick(context) == SUCCESS and active.tick_count == 3, "子节点失败后的冷却到点重新放行")
	var disabled: GmgfBTCooldown = GmgfBTCooldown.new(active, 0.0, Callable())
	check.call(disabled.tick(context) == SUCCESS and disabled.tick(context) == SUCCESS, "零秒冷却连续放行")


static func _limits(check: Callable) -> void:
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	check.call(tree.tick({}) == FAILURE, "空树 tick 返回 FAILURE")
	check.call(tree.diagnostic_code() == &"tree_empty", "空树诊断 %s" % tree.diagnostic_code())
	check.call(tree.depth() == 0 and tree.node_count() == 0, "空树深度与节点数均为 0")
	var root: GmgfBTNode = GmgfBTAction.new(func(_board: Dictionary) -> int: return SUCCESS)
	for level: int in range(1, 32):
		root = GmgfBTInverter.new(root)
	check.call(tree.set_root(root).ok, "set_root 接受恰好 32 层")
	check.call(tree.depth() == 32 and tree.node_count() == 32, "32 层窄树的深度与节点数均为 32")
	var context: Dictionary = {}
	check.call(tree.tick(context) == FAILURE and tree.diagnostic_code() == &"", "32 层有效树完成整条路径")
	var too_deep: GmgfResult = tree.set_root(GmgfBTInverter.new(root))
	check.call(not too_deep.ok and too_deep.code == &"tree_too_deep", "set_root 拒绝 33 层，诊断 %s" % too_deep.code)
	check.call(tree.diagnostic_code() == &"tree_too_deep" and tree.depth() == 32, "超深候选保留原树及诊断")
	check.call(tree.tick(context) == FAILURE and tree.diagnostic_code() == &"", "拒绝后原根仍可执行并清除上次诊断")

	var children: Array[GmgfBTNode] = []
	for index: int in range(511):
		children.append(GmgfBTCondition.new(func(_board: Dictionary) -> bool: return true))
	check.call(tree.set_root(GmgfBTSequence.new(children)).ok, "set_root 接受恰好 512 个节点")
	check.call(tree.depth() == 2 and tree.node_count() == 512, "宽树包含根和 511 个子节点")
	children.append(GmgfBTCondition.new(func(_board: Dictionary) -> bool: return true))
	check.call(tree.tick({}) == SUCCESS and tree.node_count() == 512, "已装配节点列表独立于构造数组")
	var too_wide: GmgfResult = tree.set_root(GmgfBTSequence.new(children))
	check.call(not too_wide.ok and too_wide.code == &"node_limit", "set_root 拒绝 513 个节点，诊断 %s" % too_wide.code)
	check.call(tree.node_count() == 512 and tree.diagnostic_code() == &"node_limit", "超宽候选保留已装配节点")
	var shared: GmgfResult = tree.set_root(GmgfBTSequence.new([children[0], children[0]]))
	check.call(not shared.ok and shared.code == &"node_reused", "同一节点不能同时占用两个子节点位置")
	var other: GmgfBehaviorTree = GmgfBehaviorTree.new()
	check.call(other.set_root(children[0]).code == &"node_reused", "另一棵树无法取得已装配节点")
	check.call(tree.set_root(GmgfBTInverter.new(null)).code == &"invalid_child", "候选树的空子节点在安装前被拒绝")
	check.call(tree.set_root(null).ok and tree.node_count() == 0 and tree.depth() == 0, "传 null 清除树")
	check.call(other.set_root(children[0]).ok, "清除根后可把节点装配到另一棵树")


static func _reset_and_context(check: Callable) -> void:
	var log: Array[String] = []
	var first: RecordingAction = RecordingAction.new("first", [SUCCESS], log)
	var active: RecordingAction = RecordingAction.new("active", [RUNNING, FAILURE, RUNNING], log)
	var last: RecordingAction = RecordingAction.new("last", [SUCCESS], log)
	var inverter: GmgfBTInverter = GmgfBTInverter.new(active)
	var sequence: GmgfBTSequence = GmgfBTSequence.new([first, inverter, last])
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	check.call(tree.set_root(sequence).ok, "安装待中断的嵌套树")
	var first_context: Dictionary = {"value": 7}
	var equal_context: Dictionary = {"value": 7}
	check.call(tree.tick(first_context) == RUNNING, "首个黑板驱动树进入跨帧状态")
	check.call(tree.tick(equal_context) == FAILURE, "等值但不同身份的黑板被拒绝")
	check.call(tree.diagnostic_code() == &"context_mismatch", "不同黑板诊断 %s" % tree.diagnostic_code())
	check.call(first.tick_count == 1 and active.tick_count == 1 and last.tick_count == 0, "拒绝其他黑板时推进计数完全保持")
	check.call(sequence.status() == RUNNING and inverter.status() == RUNNING and active.status() == RUNNING, "拒绝其他黑板时保留整条运行路径")
	check.call(tree.tick(first_context) == SUCCESS, "原黑板仍可从运行节点续跑到成功")
	check.call(tree.tick(equal_context) == FAILURE and tree.diagnostic_code() == &"context_mismatch", "完成后仍绑定原黑板直到显式重置")
	check.call(tree.tick(first_context) == RUNNING and tree.diagnostic_code() == &"", "原黑板可以启动新一轮并再次挂起")
	log.clear()
	tree.reset()
	check.call(log == ["reset:first", "reset:active", "reset:last"], "递归重置的叶节点顺序 %s" % [log])
	check.call(first.reset_count == 1 and active.reset_count == 1 and last.reset_count == 1, "所有叶节点均重置一次")
	check.call(sequence.status() == FAILURE and inverter.status() == FAILURE, "重置擦除根和装饰器状态")
	check.call(first.status() == FAILURE and active.status() == FAILURE and last.status() == FAILURE, "重置擦除所有叶节点状态")
	check.call(tree.node_count() == 5 and tree.depth() == 3, "重置保留树结构")
	check.call(tree.tick(equal_context) == RUNNING, "重置后新黑板从头启动")
	check.call(log == ["reset:first", "reset:active", "reset:last", "first", "active"], "重置后重新执行的路径 %s" % [log])


static func _blackboard(check: Callable) -> void:
	var context: Dictionary = {}
	var observed: Array = []
	var writer: GmgfBTAction = GmgfBTAction.new(func(board: Dictionary) -> int:
		observed.append(is_same(board, context))
		board["shared"] = 42
		return SUCCESS
	)
	var reader: GmgfBTCondition = GmgfBTCondition.new(func(board: Dictionary) -> bool:
		observed.append(is_same(board, context))
		observed.append(board.get("shared"))
		return board.get("shared") == 42
	)
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	check.call(tree.set_root(GmgfBTSequence.new([writer, reader])).ok, "安装黑板读写序列")
	check.call(tree.tick(context) == SUCCESS, "下游读到上游写入原黑板的值")
	check.call(observed == [true, true, 42], "黑板身份与下游实读值 %s" % [observed])
	check.call(context == {"shared": 42}, "调用方观察到同一字典 %s" % [context])
	tree.reset()
	check.call(context == {"shared": 42}, "重置解除引用并保留调用方写入 %s" % [context])
