extends RefCounted

const AudioChecks = preload("res://tests/unit/svc_host/audio_checks.gd")
const SceneChecks = preload("res://tests/unit/svc_host/scene_checks.gd")
const RecordingAudioSink = preload("res://tests/support/svc_host_fixtures/recording_audio_sink.gd")
const RecordingSceneSink = preload("res://tests/support/svc_host_fixtures/recording_scene_sink.gd")
const SERVICE_ROOT: String = "res://addons/gmgf/core/service"
const FORBIDDEN: PackedStringArray = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://"]


## 验证两个服务、宿主装配以及整个服务目录的引擎边界。
static func run(check: Callable) -> void:
	AudioChecks.run(check)
	SceneChecks.run(check)
	_check_modules(check)
	_check_host(check)
	var scanned: int = _scan_scripts(SERVICE_ROOT, check)
	check.call(scanned > 0, "D36 静态扫描覆盖 %d 个服务脚本" % scanned)


static func _check_modules(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var audio_sink: RecordingAudioSink = RecordingAudioSink.new()
	var scene_sink: RecordingSceneSink = RecordingSceneSink.new()
	var registry_ref: WeakRef = weakref(registry)
	var audio_sink_ref: WeakRef = weakref(audio_sink)
	var scene_sink_ref: WeakRef = weakref(scene_sink)
	var audio_module: GmgfAudioModule = GmgfAudioModule.new(registry, audio_sink)
	var scene_module: GmgfSceneModule = GmgfSceneModule.new(registry, scene_sink)
	check.call(audio_module.activate() == OK, "音频壳构造并登记服务")
	check.call(scene_module.activate() == OK, "场景壳构造并登记服务")
	var audio: GmgfAudioService = registry.get(&"service.audio") as GmgfAudioService
	var scene: GmgfSceneService = registry.get(&"service.scene") as GmgfSceneService
	check.call(audio != null and scene != null, "模块登记表返回具体服务类型")
	if audio == null or scene == null:
		return
	check.call(audio_module.activate() == ERR_ALREADY_IN_USE and audio_module.services().get(&"service.audio") == audio,
		"重复激活保留当前音频服务")
	var duplicate: GmgfSceneModule = GmgfSceneModule.new(registry, scene_sink)
	check.call(duplicate.activate() == ERR_ALREADY_EXISTS and duplicate.services().is_empty(),
		"场景登记冲突无半激活实例")
	check.call(scene_sink.swap_failed.get_connections().size() == 1, "登记冲突回收失败的场景通知连接")
	check.call(duplicate.dispose() == OK and registry.get(&"service.scene") == scene, "释放冲突实例保留原登记")

	var audio_ref: WeakRef = weakref(audio)
	var scene_ref: WeakRef = weakref(scene)
	audio.play_oneshot(&"owned")
	check.call(audio_module.deactivate() == OK and audio.active_voices().is_empty(), "停用音频壳时停止声道")
	check.call(audio_sink.calls == [[&"play", &"owned"], [&"stop", &"owned"]], "停用音频壳的调用=%s" % str(audio_sink.calls))
	check.call(not registry.has(&"service.audio") and audio_module.services().is_empty()
		and registry.get(&"service.scene") == scene, "停用音频只撤销自身登记")
	check.call(audio_module.activate() == OK and registry.get(&"service.audio") != audio, "再次激活获得新音频实例")
	audio = null
	check.call(audio_ref.get_ref() == null, "停用后旧音频实例可释放")
	check.call(scene_module.dispose() == OK and scene.state() == &"idle"
		and scene_sink.swap_failed.get_connections().is_empty(), "释放场景壳断开旧服务的失败通知")
	scene = null
	check.call(scene_ref.get_ref() == null, "释放场景壳后旧服务可释放")
	check.call(scene_module.activate() == ERR_UNAVAILABLE, "已释放场景壳无法再激活")
	check.call(audio_module.dispose() == OK and registry.names().is_empty(), "两壳释放后登记表为空")
	audio_sink = null
	scene_sink = null
	registry = null
	check.call(audio_sink_ref.get_ref() == null and scene_sink_ref.get_ref() == null,
		"已释放的模块壳不持有宿主 sink")
	check.call(registry_ref.get_ref() == null, "已释放的模块壳不持有登记表")


static func _check_host(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var audio_manifest: GmgfModule = GmgfAudioModule.manifest()
	var scene_manifest: GmgfModule = GmgfSceneModule.manifest()
	check.call(audio_manifest.provides == PackedStringArray(["service.audio"]), "音频清单声明服务名")
	check.call(scene_manifest.provides == PackedStringArray(["service.scene"]), "场景清单声明服务名")
	check.call(audio_manifest.requires.is_empty() and scene_manifest.requires.is_empty(), "两项服务无模块依赖")
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [audio_manifest, scene_manifest]
	var factories: Dictionary = {
		audio_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfAudioModule.new(registry),
		scene_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfSceneModule.new(registry),
	}
	var host: GmgfModuleHost = GmgfModuleHost.new()
	check.call(host.configure(profile, factories) == OK, "宿主接受两份清单和显式工厂")
	var started: GmgfStartResult = host.start()
	check.call(started.ok, "宿主成功启动两项服务")
	if not started.ok:
		return
	var audio: Object = started.entry.get_service(&"service.audio")
	var scene: Object = started.entry.get_service(&"service.scene")
	check.call(audio is GmgfAudioService and audio == registry.get(&"service.audio"), "宿主入口解析已登记的音频服务")
	check.call(scene is GmgfSceneService and scene == registry.get(&"service.scene"), "宿主入口解析已登记的场景服务")
	check.call(host.stop().is_empty(), "宿主正常停止")
	check.call(started.entry.get_service(&"service.audio") == null and started.entry.get_service(&"service.scene") == null
		and registry.names().is_empty(), "停止后撤销两项服务的登记和发布")

	profile.overrides = {audio_manifest.id: false}
	var only_scene: GmgfStartResult = host.start()
	check.call(only_scene.ok and only_scene.entry.get_service(&"service.audio") == null
		and only_scene.entry.get_service(&"service.scene") is GmgfSceneService, "禁用音频可单独装载场景")
	check.call(host.stop().is_empty() and registry.names().is_empty(), "单启场景时登记可回收")
	profile.overrides = {scene_manifest.id: false}
	var only_audio: GmgfStartResult = host.start()
	check.call(only_audio.ok and only_audio.entry.get_service(&"service.scene") == null
		and only_audio.entry.get_service(&"service.audio") is GmgfAudioService, "禁用场景可单独装载音频")
	check.call(host.stop().is_empty() and registry.names().is_empty(), "单启音频时登记可回收")


static func _scan_scripts(path: String, check: Callable) -> int:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		check.call(false, "D36 无法读取目录 %s" % path)
		return 0
	directory.include_hidden = true
	var scanned: int = 0
	for file: String in directory.get_files():
		if not file.ends_with(".gd"):
			continue
		var filename: String = path.path_join(file)
		var source: FileAccess = FileAccess.open(filename, FileAccess.READ)
		if source == null:
			check.call(false, "D36 无法读取脚本 %s" % filename)
			continue
		scanned += 1
		var lines: PackedStringArray = source.get_as_text().split("\n")
		for line_index: int in range(lines.size()):
			for token: String in FORBIDDEN:
				if lines[line_index].contains(token):
					check.call(false, "D36 %s:%d 命中 %s" % [filename, line_index + 1, token])
	for child: String in directory.get_directories():
		scanned += _scan_scripts(path.path_join(child), check)
	return scanned
