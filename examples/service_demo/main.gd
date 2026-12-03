extends Control
## 启动八个服务，显示同一轮调用结果与 Inspector 读数。

const Assembly = preload("res://examples/service_demo/assembly.gd")
const DEFAULT_PROFILE: GmgfProfile = preload("res://examples/service_demo/default_profile.tres")
const CAPTURE_PREFIX: String = "--capture="
const SAMPLE: StringName = &"sample"


class AudioSink extends GmgfAudioSink:
	var played: Array[StringName] = []
	var stopped: Array[StringName] = []

	func play(id: StringName) -> void:
		played.append(id)
		print("SERVICE_SINK play id=%s count=%d" % [id, played.size()])

	func stop(id: StringName) -> void:
		stopped.append(id)
		print("SERVICE_SINK stop id=%s count=%d" % [id, stopped.size()])


class SceneSink extends GmgfSceneSink:
	var swapped: Array[StringName] = []

	func swap_scene(target: StringName) -> void:
		swapped.append(target)
		print("SERVICE_SINK swap_scene target=%s count=%d" % [target, swapped.size()])


var _host: GmgfModuleHost = GmgfModuleHost.new()
var _registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
var _start_result: GmgfStartResult
var _audio_sink: AudioSink = AudioSink.new()
var _scene_sink: SceneSink = SceneSink.new()
var _results: Dictionary[String, Variant] = {}
var _inspector_model: GmgfInspectorModel = GmgfInspectorModel.new()
var _inspector_panel: GmgfInspectorPanel


func _ready() -> void:
	if not _check(_host.configure(DEFAULT_PROFILE, Assembly.factories(_registry, _audio_sink, _scene_sink)), "配置宿主"):
		return
	_start_result = _host.start()
	print("SERVICE_DEMO started.size()=%d" % _start_result.started.size())
	if not _start_result.ok:
		_report(_start_result.errors)
		_fail("模块宿主启动失败")
		return
	if not _exercise(_start_result.entry):
		return
	var lines: PackedStringArray = []
	for method: String in _results:
		lines.append("%s  %s" % [method, _results[method]])
	print("SERVICE_DEMO results=", _results)
	$Results.text = "\n".join(lines)
	$SinkCalls.text = "假音频 play  %d 次\n假场景 swap_scene  %d 次" % [_audio_sink.played.size(), _scene_sink.swapped.size()]

	_inspector_model.set_module_count(_start_result.started.size())
	_inspector_panel = GmgfInspectorPanel.new(_inspector_model)
	_inspector_panel.name = &"InspectorPanel"
	add_child(_inspector_panel)
	var surface: Panel = _inspector_panel.get_node("Inspector") as Panel
	surface.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 16)
	_refresh_inspector()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(CAPTURE_PREFIX):
			_capture(argument.trim_prefix(CAPTURE_PREFIX))
			break


func _process(_delta: float) -> void:
	if _inspector_panel != null:
		_refresh_inspector()


func _refresh_inspector() -> void:
	_inspector_model.set_service_count(Assembly.count_services(_registry.get))
	_inspector_panel.refresh()


func _exit_tree() -> void:
	_report(_host.stop())


func _exercise(entry: GmgfStartResult.Entry) -> bool:
	var random: GmgfRandomService = entry.get_service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	var time: GmgfTimeService = entry.get_service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	var settings: GmgfSettingsService = entry.get_service(GmgfSettingsModule.SERVICE_NAME) as GmgfSettingsService
	var pool: GmgfPoolService = entry.get_service(GmgfPoolModule.SERVICE_NAME) as GmgfPoolService
	var input: GmgfInputService = entry.get_service(GmgfInputModule.SERVICE_NAME) as GmgfInputService
	var localization: GmgfLocalizationService = entry.get_service(GmgfLocalizationModule.SERVICE_NAME) as GmgfLocalizationService
	var audio: GmgfAudioService = entry.get_service(GmgfAudioModule.SERVICE_NAME) as GmgfAudioService
	var scene: GmgfSceneService = entry.get_service(GmgfSceneModule.SERVICE_NAME) as GmgfSceneService
	if [random, time, settings, pool, input, localization, audio, scene].has(null):
		_fail("宿主入口缺少服务")
		return false
	_results["random.next_int"] = random.next_int(1, 10)
	if not _check(time.advance(0.25), "推进时间"):
		return false
	_results["time.advance"] = time.game_time()
	if not _check(settings.declare(SAMPLE, TYPE_BOOL, true), "声明设置"):
		return false
	_results["settings.get"] = settings.get(SAMPLE)
	if not _check(pool.configure(func() -> RefCounted: return RefCounted.new(), 1), "配置对象池"):
		return false
	var borrowed: Object = pool.acquire()
	_results["pool.acquire"] = borrowed != null
	if not _check(pool.release(borrowed), "归还对象"):
		return false
	_results["input.axis"] = input.axis(SAMPLE, 0.5)
	if not _check(localization.add_table(&"zh", {SAMPLE: "服务已就绪"}), "登记语言表"):
		return false
	localization.set_language(&"zh")
	_results["localization.t"] = localization.t(SAMPLE)
	_results["audio.play_oneshot"] = audio.play_oneshot(SAMPLE).ok
	var planned: Error = scene.plan(SAMPLE, 0.25, 0.25)
	_results["scene.plan"] = error_string(planned)
	if not _check(planned, "制定场景计划") or not _check(scene.begin(), "开始场景过渡"):
		return false
	# 每次推进只跨过一个过渡阶段。
	for step: int in range(4):
		scene.tick(0.25)
	return true


func _capture(path: String) -> void:
	if path.is_empty() or DisplayServer.get_name() == "headless":
		_fail("截图需要窗口和输出路径")
		return
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_fail("窗口未返回可保存的像素")
		return
	if _check(image.save_png(path), "保存截图 %s" % path):
		print("SERVICE_CAPTURE saved=", path.get_file())
		get_tree().quit()


func _check(error: Error, action: String) -> bool:
	if error != OK:
		_fail("%s：%s" % [action, error_string(error)])
	return error == OK


func _report(diagnostics: Array[GmgfDiagnostic]) -> void:
	for diagnostic: GmgfDiagnostic in diagnostics:
		printerr("[%s] %s：%s" % [diagnostic.code, diagnostic.subject, diagnostic.message])


func _fail(message: String) -> void:
	printerr("服务 Demo：", message)
	get_tree().quit(1)
