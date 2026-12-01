extends RefCounted

const Demo = preload("res://examples/minimal_demo/main.gd")
const SCENE: PackedScene = preload("res://examples/minimal_demo/main.tscn")
const PROFILE: GmgfProfile = preload("res://examples/minimal_demo/default_profile.tres")
const DEFINITION: GmgfDemoActionDefinition = preload("res://examples/minimal_demo/complete_action.tres")
const SCORE_MANIFEST: GmgfModule = preload("res://examples/minimal_demo/modules/score.tres")
const EVENT: StringName = GmgfEvents.ACTION_COMPLETED


static func run(tree: SceneTree, record: Callable) -> void:
	_expect_feature_sources(record)
	_expect_single_completion(tree, record)
	_expect_profile_points(tree, record)
	_expect_hidden_completion(tree, record)
	_expect_score_only_and_isolation(tree, record)
	_expect_scene_button(tree, record)


static func _expect_feature_sources(record: Callable) -> void:
	var flags: Dictionary = {"show_completion": false}
	var feature: GmgfFeatureConfig = GmgfFeatureConfig.new(flags)
	record.call(feature.source_of(&"missing") == &"default", "未配置开关的来源为默认值")
	record.call(feature.get_flag(&"missing", true), "未配置开关使用调用方默认值")
	record.call(not feature.get_flag(&"show_completion", true), "Profile 的 false 覆盖默认 true")
	flags["show_completion"] = true
	record.call(not feature.get_flag(&"show_completion", true), "启动期快照与原字典隔离")
	feature.set_override(&"show_completion", true)
	record.call(feature.get_flag(&"show_completion", false), "运行期覆盖优先于 Profile")
	record.call(feature.source_of(&"show_completion") == &"runtime", "运行期覆盖的来源可查")


static func _expect_single_completion(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = _open(tree)
	var score: GmgfDemoScore = _score(demo)
	var action: GmgfDemoAction = _action(demo)
	record.call(score != null and action != null, "双模块由宿主发布")
	if score == null or action == null:
		demo.free()
		return
	record.call(score.value() == 0, "计分服务初始为 0")
	record.call(_label(demo).text == "0", "分数标签初始为 0")
	var events: Array[GmgfEvent] = []
	var committed_scores: Array[int] = []
	var reentrant_results: Array[bool] = []
	var token: int = demo.event_bus.subscribe(EVENT, func(event: GmgfEvent) -> void:
		events.append(event)
		committed_scores.append(score.value())
		reentrant_results.append(action.perform().ok)
	)
	var result: GmgfActionResult = action.perform()
	record.call(result.ok and result.new_score == 3, "直接调用动作一次返回成功及新分数 3")
	record.call(score.value() == 3, "一次动作提交 3 分")
	record.call(events.size() == 1 and events[0].name == EVENT, "恰好收到一次指定完成事件")
	record.call(events.size() == 1 and events[0].payload.get("new_score") == 3, "完成事件携带新分数 3")
	record.call(events.size() == 1 and events[0].payload.get("definition_id") == DEFINITION.id,
		"完成事件的 ID 来自动作定义")
	record.call(committed_scores == [3], "观察者在通知中读取已提交的分数")
	record.call(reentrant_results == [false], "通知中的同实例重入返回失败")
	record.call(not action.perform().ok, "同实例重复动作返回失败")
	record.call(score.value() == 3, "重复动作保留 3 分")
	record.call(events.size() == 1, "重复动作未再发布完成事件")
	demo.event_bus.unsubscribe(token)
	demo.free()


static func _expect_profile_points(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = _open(tree, _profile({"score_per_action": 5}))
	var events: Array[GmgfEvent] = []
	var token: int = _observe(demo.event_bus, events)
	var result: GmgfActionResult = demo.perform_action()
	var score: GmgfDemoScore = _score(demo)
	record.call(result.ok and result.new_score == 5, "Profile 覆盖后动作结果为 5")
	record.call(score != null and score.value() == 5, "Profile 覆盖后计分服务为 5")
	record.call(events.size() == 1 and events[0].payload.get("new_score") == 5, "完成事件携带覆盖后的 5 分")
	record.call(DEFINITION.score_per_action == 3, "Profile 覆盖后共享动作定义仍为 3")
	demo.event_bus.unsubscribe(token)
	demo.free()


static func _expect_hidden_completion(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = _open(tree, _profile({"show_completion": false}))
	var events: Array[GmgfEvent] = []
	# 新总线从 1 分配 token，首位留给观察者证明装配未建立提示订阅。
	var token: int = _observe(demo.event_bus, events)
	record.call(token == 1, "关闭时装配在总线上建立的完成提示订阅数为 0")
	record.call(demo.feature.source_of(&"show_completion") == &"profile", "关闭开关的来源为 Profile")
	record.call(not demo.feature.get_flag(&"show_completion", true), "装配读取到关闭值")
	record.call(demo.perform_action().ok, "关闭完成提示时动作仍成功")
	record.call(events.size() == 1, "关闭完成提示时观察者仍收到一次完成事件")
	record.call(demo.event_bus.trace_lines() == ["publish sequence=1 event=demo.action_completed"],
		"关闭完成提示时总线记录一次正常发布")
	record.call(_status(demo).text.is_empty(), "关闭时没有产生完成提示")
	demo.event_bus.unsubscribe(token)
	demo.free()


static func _expect_score_only_and_isolation(tree: SceneTree, record: Callable) -> void:
	var profile: GmgfProfile = _profile()
	profile.overrides = {"demo.action": false}
	var before: Dictionary = _manifest_snapshot(SCORE_MANIFEST)
	var first: Demo = _open(tree, profile)
	var second: Demo = _open(tree, profile)
	var first_score: GmgfDemoScore = _score(first)
	var second_score: GmgfDemoScore = _score(second)
	record.call(first.start_result.ok and first.start_result.started == ["demo.score"], "Profile 只启动计分模块")
	record.call(first_score != null and first_score.value() == 0, "仅启用计分时可查询初始 0")
	record.call(first.start_result.entry != null and first.start_result.entry.get_service(&"demo.action") == null,
		"仅启用计分时宿主入口没有动作服务")
	record.call(not first.perform_action().ok, "动作缺席时宿主调用路径返回失败")
	record.call(profile.modules.has(SCORE_MANIFEST), "两轮宿主装配使用同一计分清单资源")
	record.call(first_score != null and second_score != null and first_score != second_score,
		"共享清单装配出两个独立计分实例")
	if first_score != null and second_score != null:
		record.call(first_score.add(4) == 4 and second_score.value() == 0, "第一个实例加分独立")
		record.call(second_score.add(7) == 7 and first_score.value() == 4, "第二个实例加分独立")
	var after: Dictionary = _manifest_snapshot(SCORE_MANIFEST)
	record.call(before == after and after["score"] == null, "计分清单字段及 score 快照保持不变")
	first.free()
	second.free()


static func _expect_scene_button(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = _open(tree)
	var button: Button = demo.get_node("%ActionButton") as Button
	record.call(demo.is_node_ready() and demo.start_result.ok and demo.start_result.entry != null,
		"场景入树后完成宿主装配")
	record.call(_label(demo).text == "0", "场景就绪后标签显示 0")
	record.call(button.text == "完成动作", "场景包含完成动作按钮")
	button.emit_signal("pressed")
	record.call(_label(demo).text == "3", "发送按钮 pressed 后标签显示 3")
	record.call(_status(demo).text == "动作已完成", "默认配置收到并显示完成提示")
	button.emit_signal("pressed")
	record.call(_label(demo).text == "3", "再次发送 pressed 后仍显示 3")
	record.call(_status(demo).text == "无法重复计分", "场景显示重复动作拒绝")
	var bus: GmgfEventBus = demo.event_bus
	var entry: GmgfStartResult.Entry = demo.start_result.entry
	demo.free()
	record.call(entry != null and entry.get_service(&"demo.action") == null, "退树时宿主撤销入口")
	record.call(bus.publish(EVENT) == OK and bus.trace_lines().size() == 2, "退树后发布不会调用已释放的场景")


static func _open(tree: SceneTree, profile: GmgfProfile = PROFILE) -> Demo:
	var demo: Demo = SCENE.instantiate() as Demo
	demo.profile = profile
	tree.root.add_child(demo)
	return demo


static func _profile(config: Dictionary = {}) -> GmgfProfile:
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = PROFILE.modules.duplicate()
	profile.set_meta(GmgfModuleHost.MODULE_CONFIGS, {GmgfDemoAction.SERVICE: config})
	return profile


static func _observe(bus: GmgfEventBus, events: Array[GmgfEvent]) -> int:
	return bus.subscribe(EVENT, func(event: GmgfEvent) -> void: events.append(event))


static func _score(demo: Demo) -> GmgfDemoScore:
	if demo.start_result.entry == null:
		return null
	return demo.start_result.entry.get_service(&"demo.score") as GmgfDemoScore


static func _action(demo: Demo) -> GmgfDemoAction:
	if demo.start_result.entry == null:
		return null
	return demo.start_result.entry.get_service(&"demo.action") as GmgfDemoAction


static func _label(demo: Demo) -> Label:
	return demo.get_node("%ScoreLabel") as Label


static func _status(demo: Demo) -> RichTextLabel:
	return demo.get_node("%Status") as RichTextLabel


static func _manifest_snapshot(manifest: GmgfModule) -> Dictionary:
	return {
		"id": manifest.id,
		"version": manifest.version,
		"provides": manifest.provides.duplicate(),
		"requires": manifest.requires.duplicate(),
		"enabled": manifest.enabled,
		"score": manifest.get("score"),
	}
