extends RefCounted

const DEMO_SCRIPT: String = "res://examples/visual_demo/main.gd"
const Demo = preload(DEMO_SCRIPT)
const DEMO_SCENE: PackedScene = preload("res://examples/visual_demo/main.tscn")
const CAPTURES: PackedStringArray = ["idle.png", "move.png", "hit.png", "inspector.png"]


## 验证真实场景的 Inspector 接线、布局、释放以及截图工件。
static func run(scene: SceneTree, check: Callable) -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(960, 600)
	scene.root.add_child(viewport)
	var demo: Demo = DEMO_SCENE.instantiate() as Demo
	check.call(demo != null, "实例化真实 VisualDemo")
	if demo != null:
		viewport.add_child(demo)
		demo.set_process(false)
		_check_inspector(demo, check)
		var bus: GmgfEventBus = demo._bus
		var model: GmgfInspectorModel = demo._inspector_model
		var entry: GmgfStartResult.Entry = demo._start_result.entry if demo._start_result != null else null
		var total_before_exit: int = model.events_total()
		viewport.free()
		check.call(entry != null and entry.get_service(Demo.BattleModule.SERVICE) == null
			and entry.get_service(Demo.ReactionModule.SERVICE) == null
			and entry.get_service(Demo.ScoreModule.SERVICE) == null, "退出场景后宿主撤销三个服务")
		check.call(bus.publish(Demo.STATE_TOPIC) == OK, "场景释放后总线仍接受发布")
		check.call(model.events_total() == total_before_exit, "场景释放后已取消状态订阅")
		check.call(bus.publish(Demo.SCORE_TOPIC) == OK, "场景释放后总线仍接受计分发布")
		check.call(model.events_total() == total_before_exit, "场景释放后已取消计分订阅")
	else:
		viewport.free()
	_check_literal_count(check)
	_check_score_disabled(scene, check)
	_check_captures(check)


static func _check_inspector(demo: Demo, check: Callable) -> void:
	var panel: GmgfInspectorPanel = demo.get_node_or_null("InspectorPanel") as GmgfInspectorPanel
	check.call(panel != null, "真实 Demo 已挂载 InspectorPanel")
	if panel == null:
		return
	print("INFO InspectorPanel visible=%s parent=%s" % [panel.visible, panel.get_parent().name])
	check.call(panel.is_inside_tree(), "InspectorPanel 在场景树中")
	check.call(panel.visible, "InspectorPanel 默认可见")
	check.call(panel.get_parent() == demo and panel.get_parent().name == &"VisualDemo", "直接挂在 VisualDemo 下")
	var surface: Panel = panel.get_node_or_null("Inspector") as Panel
	check.call(surface != null, "找到 Inspector 的 Panel 控件")
	if surface == null:
		return
	check.call(surface.is_visible_in_tree(), "Inspector 表面在场景树中可见")
	check.call(surface.mouse_filter == Control.MOUSE_FILTER_IGNORE, "面板表面不拦截鼠标")
	_check_layout(demo, surface, "静止", check)

	var modules: Label = surface.get_node_or_null("Content/Modules") as Label
	var rate: Label = surface.get_node_or_null("Content/EventsPerSecond") as Label
	var errors: Label = surface.get_node_or_null("Content/Errors") as Label
	var title: Label = surface.get_node_or_null("Content/TimelineTitle") as Label
	var first: Label = surface.get_node_or_null("Content/TimelineRows/Event1") as Label
	var second: Label = surface.get_node_or_null("Content/TimelineRows/Event2") as Label
	check.call(modules != null and "运行模块" in modules.text, "面板包含运行模块标题")
	check.call(rate != null and "事件每秒" in rate.text, "面板包含事件每秒标题")
	check.call(errors != null and "异常" in errors.text, "面板包含异常标题")
	check.call(title != null and "事件追踪" in title.text, "面板包含事件追踪标题")
	check.call(first != null and second != null, "存在首两行追踪标签")
	if modules == null or rate == null or errors == null or first == null or second == null:
		return

	var model: GmgfInspectorModel = demo._inspector_model
	var modules_before: int = model.module_count()
	var rate_before: String = rate.text
	var row_before: String = second.text
	_check_module_count(demo, modules, 3, check)
	check.call(errors.text == "异常  0", "正常启动后的异常数为零")
	check.call(demo.battle_path() == &"battle.round.active", "切换前战斗层级已启动")
	check.call(model.events_total() == 1, "初始状态提交已通过总线到达 model")
	check.call(first.text == "1  vis.state_changed  VisualDemo", "首行显示收到的主题与来源")
	check.call(row_before.is_empty(), "切换前第二行事件为空")

	demo.advance_frame(0.0, &"toggle")
	print("INFO 状态切换前文字 [%s] [%s]，切换后文字 [%s] [%s]" % [rate_before, row_before, rate.text, second.text])
	print("INFO module_count before=%d after=%d" % [modules_before, model.module_count()])
	check.call(demo.battle_path() == &"standby", "真实状态切换到 standby")
	check.call(rate_before != rate.text or row_before != second.text, "切换后速率或事件序号文字变化")
	check.call(second.text == "2  vis.state_changed  VisualDemo", "刷新显示第二条真实通知")
	check.call(model.events_total() == 2, "状态切换只记录一次")
	check.call(demo._bus.trace_lines() == ["publish sequence=1 event=vis.state_changed",
		"publish sequence=2 event=vis.state_changed"], "总线只发布两次状态通知，Inspector 无额外发布")
	check.call(model.module_count() == modules_before, "切换前后 model.module_count 不变")
	check.call(_displayed_module_count(modules) == modules_before, "面板显示的模块数保持一致")

	var timeline: Array[Dictionary] = model.timeline()
	demo.advance_frame(0.0)
	check.call(model.timeline() == timeline, "无状态变化的推进与刷新保持追踪记录")
	demo.advance_frame(0.0, &"toggle")
	demo.advance_frame(0.0, &"move")
	for frame: int in range(12):
		demo.advance_frame(Demo.SEQUENCE_STEP)
	check.call(demo.character_rect().end.x > surface.position.x, "角色向右移动到面板横向范围内")
	_check_layout(demo, surface, "向右移动", check)
	demo.advance_frame(0.0, &"hit")
	demo.advance_frame(Demo.SEQUENCE_STEP)
	_check_layout(demo, surface, "受击", check)
	var topics: Array[StringName] = _timeline_topics(model)
	print("INFO timeline topics=%s" % str(topics))
	check.call(topics.size() >= 2 and Demo.STATE_TOPIC in topics and Demo.SCORE_TOPIC in topics,
		"时间线收到状态和计分主题")
	var score_row: Label = surface.get_node_or_null("Content/TimelineRows/Event4") as Label
	check.call(score_row != null and score_row.text == "5  vis.score_changed  VisualDemo", "时间线标签显示计分通知")


static func _displayed_module_count(label: Label) -> int:
	if label == null or not label.text.begins_with("运行模块  "):
		return -1
	var value: String = label.text.trim_prefix("运行模块  ").strip_edges()
	return value.to_int() if value.is_valid_int() else -1


static func _check_module_count(demo: Demo, label: Label, expected: int, check: Callable) -> void:
	var result: GmgfStartResult = demo._start_result
	var started: int = result.started.size() if result != null else -1
	var displayed: int = _displayed_module_count(label)
	var modeled: int = demo._inspector_model.module_count()
	print("INFO module_count expected=%d displayed=%d model=%d host_started=%d" % [
		expected, displayed, modeled, started,
	])
	check.call(result != null and result.ok and started == expected, "宿主实际启动 %d 个模块" % expected)
	check.call(displayed == started and modeled == started, "面板与 model 的模块数等于宿主启动数")


static func _timeline_topics(model: GmgfInspectorModel) -> Array[StringName]:
	var topics: Array[StringName] = []
	for entry: Dictionary in model.timeline():
		var topic: StringName = entry["topic"]
		if topic not in topics:
			topics.append(topic)
	return topics


static func _check_literal_count(check: Callable) -> void:
	var source: String = FileAccess.get_file_as_string(DEMO_SCRIPT)
	var pattern: RegEx = RegEx.create_from_string(
		"\\bset_module_count\\s*\\(\\s*[+-]?(?:0[xX][0-9A-Fa-f_]+|0[bB][01_]+|[0-9][0-9_]*)\\s*\\)"
	)
	var hits: Array[String] = []
	var lines: PackedStringArray = source.split("\n")
	for found: RegExMatch in pattern.search_all(source):
		var line_number: int = source.left(found.get_start()).count("\n") + 1
		hits.append("%d: %s" % [line_number, lines[line_number - 1].strip_edges()])
	print("INFO literal set_module_count matches=%s" % str(hits))
	check.call(not source.is_empty() and hits.is_empty(), "主脚本可读取且无 set_module_count 数字字面量")


static func _check_score_disabled(scene: SceneTree, check: Callable) -> void:
	var demo: Demo = DEMO_SCENE.instantiate() as Demo
	check.call(demo != null, "实例化双模块 Profile 的 Demo")
	if demo == null:
		return
	var profile: GmgfProfile = Demo.DEFAULT_PROFILE.duplicate() as GmgfProfile
	profile.overrides = {String(Demo.ScoreModule.SERVICE): false}
	demo.module_profile = profile
	scene.root.add_child(demo)
	demo.set_process(false)
	var modules: Label = demo.get_node_or_null("InspectorPanel/Inspector/Content/Modules") as Label
	_check_module_count(demo, modules, 2, check)
	if modules != null:
		demo.advance_frame(0.0, &"move")
		var topics: Array[StringName] = _timeline_topics(demo._inspector_model)
		check.call(topics == [Demo.STATE_TOPIC] and demo.reaction_snapshot() == [&"move"],
			"禁用计分后仍提交移动状态，时间线只有状态主题")
	demo.free()


static func _check_layout(demo: Demo, surface: Panel, state: String, check: Callable) -> void:
	var panel_rect: Rect2 = surface.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, surface.size)
	var character_rect: Rect2 = demo.character_rect()
	var view_rect: Rect2 = demo.get_viewport_rect()
	print("INFO %s panel_rect=%s character_rect=%s" % [state, panel_rect, character_rect])
	check.call(panel_rect.has_area() and character_rect.has_area(), "%s时面板与角色均有面积" % state)
	check.call(not panel_rect.intersects(character_rect), "%s时面板不遮挡角色" % state)
	check.call(view_rect.encloses(panel_rect) and is_equal_approx(view_rect.end.x - panel_rect.end.x, 16.0)
		and is_equal_approx(panel_rect.position.y, 16.0), "%s时面板在视口右上角" % state)


static func _check_captures(check: Callable) -> void:
	var hashes: Dictionary[String, String] = {}
	for filename: String in CAPTURES:
		var path: String = Demo.CAPTURE_DIRECTORY.path_join(filename)
		check.call(FileAccess.file_exists(path), "截图存在 %s" % filename)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		check.call(file != null and file.get_length() > 0, "截图非空 %s" % filename)
		var sha256: String = FileAccess.get_sha256(path)
		print("INFO %s sha256=%s" % [filename, sha256.left(8)])
		check.call(sha256.length() == 64, "已读取 SHA-256 %s" % filename)
		hashes[sha256] = filename
	check.call(hashes.size() == CAPTURES.size(), "四张截图的 SHA-256 互不相同")
