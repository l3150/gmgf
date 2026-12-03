extends RefCounted

const Demo = preload("res://examples/service_demo/main.gd")
const DEMO_SCENE: PackedScene = preload("res://examples/service_demo/main.tscn")
const VisualDemo = preload("res://examples/visual_demo/main.gd")
const VISUAL_SCENE: PackedScene = preload("res://examples/visual_demo/main.tscn")
static var _service_types: Dictionary = {
	&"service.random": GmgfRandomService,
	&"service.time": GmgfTimeService,
	&"service.settings": GmgfSettingsService,
	&"service.pool": GmgfPoolService,
	&"service.input": GmgfInputService,
	&"service.localization": GmgfLocalizationService,
	&"service.audio": GmgfAudioService,
	&"service.scene": GmgfSceneService,
}


class TracedModule extends GmgfModuleInstance:
	var module: GmgfModuleInstance
	var id: String
	var disposed: Array[String]

	func _init(instance: GmgfModuleInstance, module_id: String, trace: Array[String]) -> void:
		module = instance
		id = module_id
		disposed = trace

	func initialize() -> Error:
		return module.initialize()

	func activate() -> Error:
		return module.activate()

	func services() -> Dictionary:
		return module.services()

	func deactivate() -> Error:
		return module.deactivate()

	func dispose() -> Error:
		var error: Error = module.dispose()
		disposed.append(id)
		return error


## 从真实场景入口验证装配，并验证回收和源码边界。
static func run(tree: SceneTree, check: Callable) -> void:
	_check_service_model(check)
	_check_service_demo(tree, check)
	_check_service_disabled(tree, check)
	_check_dispose(check)
	_check_visual_demo(tree, check)
	preload("res://tests/integration/p8/source_checks.gd").run(check)
	_check_captures(check)


static func _check_service_model(check: Callable) -> void:
	var model: GmgfInspectorModel = GmgfInspectorModel.new()
	model.set_service_count(8)
	var snapshot_count: Variant = model.snapshot().get("services")
	check.call(snapshot_count == 8, "服务快照写入 8 后 services=%s" % snapshot_count)
	model.set_service_count(-1)
	snapshot_count = model.snapshot().get("services")
	var count: int = model.service_count()
	check.call(count == 0 and snapshot_count == 0,
		"负数服务数钳到 0，service_count()=%d，services=%s" % [count, snapshot_count])


static func _check_service_demo(tree: SceneTree, check: Callable) -> void:
	var demo: Demo = DEMO_SCENE.instantiate() as Demo
	check.call(demo != null, "真实服务 Demo 场景可实例化")
	if demo == null:
		return
	tree.root.add_child(demo)
	var result: GmgfStartResult = demo._start_result
	check.call(result != null and result.ok and result.errors.is_empty(), "服务 Demo 宿主启动无诊断")
	if result == null or not result.ok:
		demo.free()
		return
	check.call(Demo.DEFAULT_PROFILE.modules.size() == 8, "独立 Profile 包含八个模块")
	check.call(result.started.size() == 8, "service_demo started.size()=%d" % result.started.size())
	var entry: GmgfStartResult.Entry = result.entry
	var registry: GmgfServiceModuleRegistry = demo._registry
	var references: Dictionary[StringName, WeakRef] = {}
	for service_name: StringName in _service_types:
		var service: Object = entry.get_service(service_name)
		check.call(service != null and is_instance_of(service, _service_types[service_name]), "解析服务 %s 到预期类型" % service_name)
		check.call(service != null and registry.get(service_name) == service, "%s 的宿主发布与模块登记是同一实例" % service_name)
		references[service_name] = weakref(service)
	_check_results(demo, check)
	_check_inspector(demo, _resolved_count(entry), result.started.size(), check)
	var service_label: Label = _service_label(demo)
	var service_text: String = service_label.text if service_label != null else ""
	check.call(service_text == "服务  8", "ServiceDemo 服务行精确文本=[%s]" % service_text)
	var visible: bool = service_label != null and service_label.is_visible_in_tree()
	check.call(visible, "ServiceDemo 服务行控件存在且 visible=%s" % visible)
	var audio_sink: Demo.AudioSink = demo._audio_sink
	var scene_sink: Demo.SceneSink = demo._scene_sink
	check.call(audio_sink.played == [Demo.SAMPLE], "假音频 sink play=%d ids=%s" % [audio_sink.played.size(), audio_sink.played])
	check.call(scene_sink.swapped == [Demo.SAMPLE], "假场景 sink swap_scene=%d targets=%s" % [scene_sink.swapped.size(), scene_sink.swapped])
	demo.free()
	check.call(_resolved_count(entry) == 0, "退出服务 Demo 后剩余服务=%d" % _resolved_count(entry))
	check.call(registry.names().is_empty(), "退出后模块登记表为空")
	check.call(audio_sink.stopped == [Demo.SAMPLE], "退出时假音频 sink 收到停止")
	check.call(scene_sink.swap_failed.get_connections().is_empty(), "退出后场景 sink 的失败回调已解除")
	for service_name: StringName in references:
		check.call(references[service_name].get_ref() == null, "%s 在退出后已释放" % service_name)


static func _check_service_disabled(tree: SceneTree, check: Callable) -> void:
	var demo: Demo = DEMO_SCENE.instantiate() as Demo
	tree.root.add_child(demo)
	var label: Label = _service_label(demo)
	var before: String = label.text if label != null else ""
	var partial: GmgfProfile = Demo.DEFAULT_PROFILE.duplicate() as GmgfProfile
	partial.overrides = {GmgfSceneModule.MODULE_ID: false}
	var host: GmgfModuleHost = demo._host
	var registry: GmgfServiceModuleRegistry = demo._registry
	var stopped: Array[GmgfDiagnostic] = host.stop()
	var configured: Error = host.configure(partial, Demo.Assembly.factories(registry, demo._audio_sink, demo._scene_sink))
	var reduced: GmgfStartResult = host.start()
	# Runner 同步执行此套件，直接驱动真实场景使用的帧回调。
	demo._process(0.0)
	var after: String = label.text if label != null else ""
	check.call(stopped.is_empty() and configured == OK and reduced.ok
		and reduced.started.size() == 7 and registry.get(GmgfSceneModule.SERVICE_NAME) == null
		and before == "服务  8" and after == "服务  7",
		"ServiceDemo 停用场景模块前=[%s] 刷新后=[%s]，启动模块=%d，关停诊断=%d，配置=%s，启动成功=%s" %
		[before, after, reduced.started.size(), stopped.size(), error_string(configured), reduced.ok])
	demo.free()


static func _check_results(demo: Demo, check: Callable) -> void:
	var values: Dictionary[String, Variant] = demo._results
	var rolled: int = values.get("random.next_int", 0)
	check.call(rolled >= 1 and rolled <= 10, "random.next_int=%d" % rolled)
	check.call(is_equal_approx(values.get("time.advance", -1.0), 0.25), "time.advance=%s" % values.get("time.advance"))
	check.call(values.get("settings.get") == true, "settings.get=%s" % values.get("settings.get"))
	check.call(values.get("pool.acquire") == true, "pool.acquire=%s" % values.get("pool.acquire"))
	check.call(is_equal_approx(values.get("input.axis", -1.0), 0.375), "input.axis=%s" % values.get("input.axis"))
	check.call(values.get("localization.t") == "服务已就绪", "localization.t=%s" % values.get("localization.t"))
	check.call(values.get("audio.play_oneshot") == true, "audio.play_oneshot=%s" % values.get("audio.play_oneshot"))
	check.call(values.get("scene.plan") == error_string(OK), "scene.plan=%s" % values.get("scene.plan"))
	var shown: Label = demo.get_node("Results") as Label
	var lines: PackedStringArray = shown.text.split("\n")
	check.call(lines.size() == 8, "屏幕显示八行服务结果")
	for method: String in values:
		check.call("%s  %s" % [method, values[method]] in lines, "屏幕显示实际调用结果 %s" % method)
	var pool: GmgfPoolService = demo._start_result.entry.get_service(&"service.pool") as GmgfPoolService
	check.call(pool != null and pool.outstanding() == 0, "示例已归还借出的对象")
	var scene: GmgfSceneService = demo._start_result.entry.get_service(&"service.scene") as GmgfSceneService
	check.call(scene != null and scene.state() == &"idle" and scene.result().ok
		and scene.result().target == Demo.SAMPLE, "场景过渡完成后回到空闲且结果保留目标")


static func _check_dispose(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var factories: Dictionary = Demo.Assembly.factories(registry, null, null)
	var disposed: Array[String] = []
	for id: String in factories:
		var factory: Callable = factories[id]
		factories[id] = func(context: GmgfModuleContext) -> GmgfModuleInstance:
			return TracedModule.new(factory.call(context), id, disposed)
	var host: GmgfModuleHost = GmgfModuleHost.new()
	check.call(host.configure(Demo.DEFAULT_PROFILE, factories) == OK, "配置真实模块的释放记录")
	var result: GmgfStartResult = host.start()
	check.call(result.ok and result.started.size() == 8, "释放顺序夹具启动八个真实模块")
	if not result.ok:
		return
	var reverse_order: Array[String] = result.started.duplicate()
	reverse_order.reverse()
	check.call(host.stop().is_empty(), "宿主停止无诊断")
	check.call(disposed == reverse_order, "实际 dispose 反序=%s" % str(disposed))
	for service_name: StringName in _service_types:
		check.call(result.entry.get_service(service_name) == null and not registry.has(service_name),
			"dispose 后两处均无法解析 %s" % service_name)
	check.call(_resolved_count(result.entry) == 0, "反序 dispose 后剩余服务=%d" % _resolved_count(result.entry))
	check.call(host.stop().is_empty() and disposed == reverse_order, "再次停止不会重复释放")

	var partial: GmgfProfile = Demo.DEFAULT_PROFILE.duplicate() as GmgfProfile
	partial.overrides = {GmgfSceneModule.MODULE_ID: false}
	check.call(host.configure(partial, factories) == OK, "配置禁用场景服务的 Profile")
	var reduced: GmgfStartResult = host.start()
	check.call(reduced.ok and reduced.started.size() == 7 and reduced.entry.get_service(&"service.scene") == null,
		"禁用场景后另外七项仍可装配")
	if reduced.ok:
		var model: GmgfInspectorModel = GmgfInspectorModel.new()
		model.set_service_count(Demo.Assembly.count_services(reduced.entry.get_service))
		var panel: GmgfInspectorPanel = GmgfInspectorPanel.new(model)
		var label: Label = panel.get_node("Inspector/Content/Services") as Label
		var count: int = _resolved_count(reduced.entry)
		check.call(count == 7 and label.text == "服务  %d" % count, "有禁用覆盖时 Inspector 显示 %s" % label.text)
		check.call(host.stop().is_empty(), "部分装配可正常停止")
		model.set_service_count(Demo.Assembly.count_services(reduced.entry.get_service))
		panel.refresh()
		check.call(label.text == "服务  %d" % _resolved_count(reduced.entry), "撤销发布后可重新读取 %s" % label.text)
		panel.free()


static func _check_visual_demo(tree: SceneTree, check: Callable) -> void:
	var demo: VisualDemo = VISUAL_SCENE.instantiate() as VisualDemo
	check.call(demo != null, "真实 VisualDemo 场景可实例化")
	if demo == null:
		return
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(960, 600)
	tree.root.add_child(viewport)
	viewport.add_child(demo)
	var result: GmgfStartResult = demo._start_result
	check.call(demo.module_profile.modules.size() == 3, "visual_demo 的 Profile 仍声明三个模块")
	check.call(result != null and result.ok, "visual_demo 宿主启动成功")
	if result != null and result.ok:
		check.call(result.started.size() == 3, "visual_demo started.size()=%d" % result.started.size())
		var count: int = _resolved_count(result.entry)
		check.call(count == 0, "visual_demo 解析到 %d 个 Phase 8 服务" % count)
		_check_inspector(demo, count, result.started.size(), check)
		var label: Label = _service_label(demo)
		var service_text: String = label.text if label != null else ""
		check.call(service_text == "服务  0", "VisualDemo 服务行精确文本=[%s]" % service_text)
		_check_service_layout(demo, label, check)
	viewport.free()


static func _check_service_layout(demo: VisualDemo, label: Label, check: Callable) -> void:
	var service_rect: Rect2
	var errors_y: float = -1.0
	var timeline_y: float = -1.0
	if label != null:
		var content: VBoxContainer = label.get_parent() as VBoxContainer
		# Runner 在当前帧读几何信息，先执行容器排版。
		content.notification(Container.NOTIFICATION_SORT_CHILDREN)
		var errors: Label = content.get_node("Errors") as Label
		var timeline: Label = content.get_node("TimelineTitle") as Label
		errors_y = errors.position.y
		timeline_y = timeline.position.y
		service_rect = label.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, label.size)
	var service_y: float = label.position.y if label != null else -1.0
	check.call(errors_y < service_y and service_y < timeline_y,
		"VisualDemo 服务行位于异常与事件追踪之间，局部 y=[%s, %s, %s]" % [errors_y, service_y, timeline_y])
	demo.advance_frame(0.0, &"move")
	for frame: int in range(12):
		demo.advance_frame(VisualDemo.SEQUENCE_STEP)
	var character_rect: Rect2 = demo.character_rect()
	check.call(service_rect.has_area() and character_rect.has_area() and not service_rect.intersects(character_rect),
		"VisualDemo 服务行与角色矩形不相交，service_rect=%s character_rect=%s" % [service_rect, character_rect])


static func _check_inspector(demo: Control, count: int, modules: int, check: Callable) -> void:
	var panel: GmgfInspectorPanel = demo.get_node_or_null("InspectorPanel") as GmgfInspectorPanel
	check.call(panel != null and panel.visible, "%s 的 Inspector 可见" % demo.name)
	if panel == null:
		return
	var service_label: Label = _service_label(demo)
	var module_label: Label = panel.get_node_or_null("Inspector/Content/Modules") as Label
	check.call(service_label != null and service_label.text == "服务  %d" % count,
		"%s Inspector 服务行与实际解析数 %d 一致" % [demo.name, count])
	check.call(module_label != null and module_label.text == "运行模块  %d" % modules,
		"%s Inspector 模块行与实际启动数 %d 一致" % [demo.name, modules])


static func _service_label(demo: Control) -> Label:
	return demo.get_node_or_null("InspectorPanel/Inspector/Content/Services") as Label


static func _check_captures(check: Callable) -> void:
	var directory: String = VisualDemo.CAPTURE_DIRECTORY
	var pngs: PackedStringArray = []
	var hashes: Dictionary[String, String] = {}
	for filename: String in DirAccess.get_files_at(directory):
		if filename.get_extension().to_lower() != "png":
			continue
		pngs.append(filename)
		var hash: String = FileAccess.get_sha256(directory.path_join(filename))
		if hash.length() == 64:
			hashes[hash] = filename
	check.call(pngs.size() >= 5, "窗口截图 PNG 张数=%d" % pngs.size())
	check.call(pngs.size() >= 5 and hashes.size() == pngs.size(),
		"窗口截图 SHA-256 去重数=%d，PNG 张数=%d" % [hashes.size(), pngs.size()])
	var capture: FileAccess = FileAccess.open(directory.path_join("service_demo.png"), FileAccess.READ)
	var bytes: int = capture.get_length() if capture != null else 0
	check.call(bytes > 10000, "service_demo.png 存在且字节数=%d" % bytes)


static func _resolved_count(entry: GmgfStartResult.Entry) -> int:
	var count: int = 0
	for service_name: StringName in _service_types:
		if entry.get_service(service_name) != null:
			count += 1
	return count
