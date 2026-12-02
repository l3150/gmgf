extends RefCounted

const Fixture = preload("res://tests/support/animtree_fixtures/tree_fixture.gd")


## 验证原生播放对象、参数读回、失败诊断和状态提交后的桥接。
static func run(scene: SceneTree, record: Callable) -> void:
	var missing: GmgfAnimationTreeSink = _check_invalid_trees(record)
	var owner: Node = Fixture.create(scene)
	var tree: AnimationTree = owner.get_node(^"Tree") as AnimationTree
	var sink: GmgfAnimationTreeSink = GmgfAnimationTreeSink.new(tree)
	_check_engine(tree, sink, missing, record)
	owner.free()
	_equal(record, sink.is_ready(), false, "场景释放后适配器检查节点有效性")
	_equal(record, sink.travel(&"move").code, &"tree_missing", "树已释放时拒绝请求")
	_check_bridge(scene, record)


static func _check_engine(tree: AnimationTree, sink: GmgfAnimationTreeSink,
		missing: GmgfAnimationTreeSink, record: Callable) -> void:
	_equal(record, sink.is_ready(), true, "新建适配器接受有效动画树")
	_equal(record, missing.is_ready(), false, "原空树实例仍未就绪，有效树使用新实例")
	_equal(record, sink.errors(), [], "新实例没有继承原实例的诊断")
	var machine: AnimationNodeStateMachine = tree.tree_root as AnimationNodeStateMachine
	for state: StringName in [&"idle", &"move", &"hit"]:
		_equal(record, machine.get_node(state) is AnimationNodeAnimation, true, "%s 为原生动画节点" % state)
	var raw_playback: Variant = tree.get("parameters/playback")
	_equal(record, raw_playback is AnimationNodeStateMachinePlayback, true, "树提供原生播放对象")
	if not raw_playback is AnimationNodeStateMachinePlayback:
		return
	var playback: AnimationNodeStateMachinePlayback = raw_playback
	_equal(record, sink.current_state(), &"", "首次推进前当前节点为空")
	playback.start(&"idle")
	tree.advance(Fixture.STEP)
	_equal(record, playback.get_current_node(), &"idle", "初始化推进一次后的节点")

	_equal(record, sink.travel(&"move").code, &"ok", "接受 move 请求")
	_equal(record, playback.get_current_node(), &"idle", "推进前引擎仍在 idle")
	tree.advance(Fixture.STEP)
	_equal(record, playback.get_current_node(), &"move", "推进一次后的引擎节点")
	_equal(record, sink.current_state(), &"move", "适配器查询实际 move 节点")

	# 前进两个时间步，取一个非零播放位置作为重复请求的比较基线。
	tree.advance(Fixture.STEP)
	tree.advance(Fixture.STEP)
	var before_repeats: float = playback.get_current_play_position()
	var observed: Array[StringName] = []
	var codes: Array[StringName] = []
	for index: int in 3:
		codes.append(sink.travel(&"move").code)
		tree.advance(Fixture.STEP)
		observed.append(playback.get_current_node())
	_equal(record, codes, [&"ok", &"ok", &"ok"], "三次同名请求均成功")
	_equal(record, observed, [&"move", &"move", &"move"], "三次推进的引擎节点")
	var after_repeats: float = playback.get_current_play_position()
	record.call(before_repeats > 0.0 and is_equal_approx(after_repeats - before_repeats, 3.0 * Fixture.STEP),
		"同名请求保持播放进度，实际 %.6f → %.6f" % [before_repeats, after_repeats])
	_equal(record, playback.get_travel_path().size(), 0, "同名请求未留下引擎路径")

	_equal(record, sink.travel(&"hit").code, &"ok", "接受 hit 请求")
	tree.advance(Fixture.STEP)
	_equal(record, playback.get_current_node(), &"hit", "推进一次后的引擎节点")
	_equal(record, sink.current_state(), &"hit", "适配器查询实际 hit 节点")
	_equal(record, tree.get("parameters/pose/intensity"), 1.0, "引擎参数默认值")
	_equal(record, sink.set_param(&"pose/intensity", 0.5).code, &"ok", "接受已声明的参数写入")
	_equal(record, tree.get("parameters/pose/intensity"), 0.5, "引擎读回 pose/intensity")

	var before: StringName = playback.get_current_node()
	_equal(record, sink.travel(&"").code, &"ok", "空名请求成功")
	tree.advance(Fixture.STEP)
	_equal(record, [before, playback.get_current_node()], [&"hit", &"hit"], "空名请求前后的引擎节点")
	_equal(record, sink.errors(), [], "空名请求没有诊断")

	before = playback.get_current_node()
	var unknown: GmgfResult = sink.travel(&"nope")
	_equal(record, unknown.ok, false, "拒绝未知状态")
	_equal(record, unknown.code, &"unknown_animation_state", "未知状态结果码")
	_equal(record, _diagnostic_subjects(unknown.errors), PackedStringArray(["nope"]), "未知状态诊断定位")
	tree.advance(Fixture.STEP)
	_equal(record, [before, playback.get_current_node()], [&"hit", &"hit"], "未知状态请求前后的引擎节点")
	var missing_param: GmgfResult = sink.set_param(&"pose/nope", 7)
	_equal(record, missing_param.ok, false, "拒绝不存在的参数")
	_equal(record, missing_param.code, &"param_missing", "缺失参数结果码")
	_equal(record, _diagnostic_subjects(missing_param.errors), PackedStringArray(["parameters/pose/nope"]), "缺失参数诊断定位")
	_equal(record, tree.get("parameters/pose/intensity"), 0.5, "拒绝写入后引擎保留合法参数值")
	_equal(record, _diagnostic_codes(sink.errors()), [&"unknown_animation_state", &"param_missing"], "适配器按顺序记录两次失败")
	_equal(record, sink.travel(&"idle").code, &"ok", "原有效实例仍接受合法请求")
	tree.advance(Fixture.STEP)
	_equal(record, playback.get_current_node(), &"idle", "失败后合法请求切换引擎节点")
	sink.clear_errors()
	_equal(record, sink.errors(), [], "清空诊断")
	_equal(record, sink.is_ready(), true, "清空后仍就绪")


static func _check_invalid_trees(record: Callable) -> GmgfAnimationTreeSink:
	var missing: GmgfAnimationTreeSink = GmgfAnimationTreeSink.new(null)
	_equal(record, missing.is_ready(), false, "空树实例未就绪")
	_equal(record, _diagnostic_codes(missing.errors()), [&"tree_missing"], "空树构造诊断")
	_equal(record, missing.current_state(), &"", "空树查询返回空名")
	_equal(record, missing.travel(&"").code, &"ok", "空树收到空名也直接成功")
	_equal(record, missing.travel(&"move").code, &"tree_missing", "空树拒绝非空动画请求")
	_equal(record, missing.set_param(&"pose/intensity", 0.5).code, &"tree_missing", "空树拒绝参数写入")

	var blend: AnimationTree = AnimationTree.new()
	blend.tree_root = AnimationNodeBlendTree.new()
	var wrong_root: GmgfAnimationTreeSink = GmgfAnimationTreeSink.new(blend)
	_equal(record, wrong_root.is_ready(), false, "混合树根未就绪")
	_equal(record, _diagnostic_codes(wrong_root.errors()), [&"not_animation_state_machine"], "非状态机根构造诊断")
	_equal(record, wrong_root.travel(&"move").code, &"not_animation_state_machine", "非状态机根拒绝切换")
	blend.free()

	var malformed: AnimationTree = AnimationTree.new()
	malformed.tree_root = Fixture.InvalidPlaybackMachine.new()
	_equal(record, malformed.get("parameters/playback"), -1, "引擎读回无效的播放参数")
	var unready: GmgfAnimationTreeSink = GmgfAnimationTreeSink.new(malformed)
	_equal(record, unready.is_ready(), false, "播放参数类型错误时未就绪")
	_equal(record, _diagnostic_codes(unready.errors()), [&"tree_not_ready"], "播放对象不可用的构造诊断")
	_equal(record, unready.travel(&"move").code, &"tree_not_ready", "播放对象不可用时拒绝切换")
	malformed.free()
	return missing


static func _check_bridge(scene: SceneTree, record: Callable) -> void:
	var owner: Node = Fixture.create(scene)
	var tree: AnimationTree = owner.get_node(^"Tree") as AnimationTree
	var playback: AnimationNodeStateMachinePlayback = tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	if playback == null:
		record.call(false, "桥接夹具缺少原生播放对象")
		owner.free()
		return
	var sink: GmgfAnimationTreeSink = GmgfAnimationTreeSink.new(tree)
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	_equal(record, machine.add_state(&"waiting", GmgfState.new()).code, &"ok", "框架登记初始状态")
	_equal(record, machine.add_state(&"working", GmgfState.new()).code, &"ok", "框架登记目标状态")
	_equal(record, machine.add_transition(GmgfTransition.create(&"waiting", &"working", &"begin")).code, &"ok", "框架登记转换")
	var bridge: GmgfAnimationBridge = GmgfAnimationBridge.new({
		&"waiting": {"travel": &"idle"},
		&"working": {"travel": &"move", "params": {&"pose/intensity": 0.75}},
	}, sink)
	_equal(record, bridge.bind(machine), OK, "原有桥接入口直接绑定新适配器")
	_equal(record, machine.start(&"waiting").code, &"ok", "框架初始状态提交")
	_equal(record, bridge.flush(), [], "桥交付初始映射")
	tree.advance(Fixture.STEP)
	_equal(record, playback.get_current_node(), &"idle", "桥初始交付后的引擎节点")
	_equal(record, machine.request(&"begin").code, &"ok", "框架接收转换请求")
	_equal(record, machine.flush().code, &"ok", "框架提交状态转换")
	_equal(record, machine.active_path(), &"working", "框架当前状态路径")
	_equal(record, playback.get_current_node(), &"idle", "桥交付前的引擎节点")
	_equal(record, bridge.flush(), [], "桥交付目标映射")
	tree.advance(Fixture.STEP)
	_equal(record, playback.get_current_node(), &"move", "框架转换经桥交付后的引擎节点")
	_equal(record, tree.get("parameters/pose/intensity"), 0.75, "桥交付后引擎读回参数")
	_equal(record, sink.errors(), [], "真实桥接无适配器诊断")
	bridge.unbind()
	machine.stop()
	owner.free()


static func _diagnostic_codes(diagnostics: Array) -> Array[StringName]:
	var codes: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		codes.append(diagnostic.code)
	return codes


static func _diagnostic_subjects(diagnostics: Array[GmgfDiagnostic]) -> PackedStringArray:
	var subjects: PackedStringArray = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		subjects.append(diagnostic.subject)
	return subjects


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际 %s" % [label, str(actual)])
