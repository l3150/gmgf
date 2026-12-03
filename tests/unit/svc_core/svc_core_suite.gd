extends RefCounted

const RandomChecks = preload("res://tests/unit/svc_core/random_checks.gd")
const TimeChecks = preload("res://tests/unit/svc_core/time_checks.gd")
const SERVICE_ROOT: String = "res://addons/gmgf/core/service"


static func run(check: Callable) -> void:
	RandomChecks.run(check)
	TimeChecks.run(check)
	_check_modules(check)
	_check_host(check)
	_check_service_boundary(check)


static func _check_modules(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var random_module: GmgfRandomModule = GmgfRandomModule.new(registry, 55)
	var time_module: GmgfTimeModule = GmgfTimeModule.new(registry)
	check.call(random_module.activate() == OK and time_module.activate() == OK, "两个模块激活并登记")
	var random: GmgfRandomService = registry.get(&"service.random") as GmgfRandomService
	var time: GmgfTimeService = registry.get(&"service.time") as GmgfTimeService
	check.call(random != null and time != null, "注入登记表可解析两种服务的具体类型")
	check.call(random_module.services().get(&"service.random") == random
		and time_module.services().get(&"service.time") == time, "模块返回已登记的原实例")
	check.call(random_module.activate() == ERR_ALREADY_IN_USE, "重复激活不会替换现有服务")
	var duplicate: GmgfRandomModule = GmgfRandomModule.new(registry)
	check.call(duplicate.activate() == ERR_ALREADY_EXISTS and duplicate.services().is_empty(),
		"服务名冲突返回错误且无半激活实例")
	duplicate.dispose()
	check.call(registry.get(&"service.random") == random, "冲突模块释放时保留原服务")
	check.call(random_module.deactivate() == OK and not registry.has(&"service.random")
		and random_module.services().is_empty(), "停用随机模块只撤销自身登记")
	check.call(random != null and random.snapshot().is_empty(), "停用释放仍被调用方引用的随机服务")
	check.call(registry.get(&"service.time") == time, "随机模块停用不影响时间服务")
	check.call(random_module.activate() == OK and registry.get(&"service.random") != random,
		"停用后可用新实例重新激活")
	check.call(time_module.dispose() == OK and not registry.has(&"service.time")
		and time_module.services().is_empty(), "直接释放时间模块撤销登记且置空")
	check.call(time != null and time.advance(1.0) == ERR_UNAVAILABLE, "时间模块释放时失效旧服务实例")
	random_module.dispose()
	check.call(registry.names().is_empty(), "两个模块释放后注入登记表为空")


static func _check_host(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var profile: GmgfProfile = GmgfProfile.new()
	var random_manifest: GmgfModule = GmgfRandomModule.manifest()
	var time_manifest: GmgfModule = GmgfTimeModule.manifest()
	check.call(random_manifest.provides == PackedStringArray(["service.random"]),
		"随机模块清单声明服务")
	check.call(time_manifest.provides == PackedStringArray(["service.time"]), "时间模块清单声明服务")
	var consumer: GmgfModule = GmgfModule.new()
	consumer.id = "fixture.consumer"
	consumer.requires = PackedStringArray(["service.random", "service.time"])
	profile.modules = [consumer, random_manifest, time_manifest]
	var received: Dictionary[StringName, Object] = {}
	var factories: Dictionary = {
		random_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfRandomModule.new(registry, 55),
		time_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfTimeModule.new(registry, func() -> int: return 750000),
		consumer.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			received.merge(context.services, true)
			return GmgfModuleInstance.new(),
	}
	var host: GmgfModuleHost = GmgfModuleHost.new()
	check.call(host.configure(profile, factories) == OK, "宿主接受两个服务清单和显式工厂")
	var started: GmgfStartResult = host.start()
	check.call(started.ok, "宿主成功装载两个服务及消费者")
	if not started.ok:
		return
	var random: GmgfRandomService = started.entry.get_service(&"service.random") as GmgfRandomService
	var time: GmgfTimeService = started.entry.get_service(&"service.time") as GmgfTimeService
	check.call(random != null and time != null, "宿主入口可按服务名解析两个实例")
	check.call(random != null and random.snapshot().get("seed") == 55, "工厂配置的种子生效")
	check.call(time != null and time.real_time() == 0.75, "工厂注入的时钟生效")
	check.call(received.get(&"service.random") == random and received.get(&"service.time") == time,
		"声明服务依赖的消费者获得同一对实例")
	check.call(host.stop().is_empty(), "宿主关停无需额外清理")
	check.call(started.entry.get_service(&"service.random") == null
		and started.entry.get_service(&"service.time") == null, "停止后宿主撤销对外发布")
	check.call(registry.names().is_empty(), "停止后注入登记表也为空")

	profile.overrides = {random_manifest.id: false, consumer.id: false}
	var only_time: GmgfStartResult = host.start()
	check.call(only_time.ok and only_time.entry.get_service(&"service.random") == null
		and only_time.entry.get_service(&"service.time") is GmgfTimeService, "随机模块可单独关闭")
	check.call(host.stop().is_empty(), "仅加载时间模块时也能清理")
	profile.overrides = {time_manifest.id: false, consumer.id: false}
	var only_random: GmgfStartResult = host.start()
	check.call(only_random.ok and only_random.entry.get_service(&"service.time") == null
		and only_random.entry.get_service(&"service.random") is GmgfRandomService, "时间模块可单独关闭")
	check.call(host.stop().is_empty() and registry.names().is_empty(), "单服务启停后登记无残留")


static func _check_service_boundary(check: Callable) -> void:
	var files: PackedStringArray = _service_files(SERVICE_ROOT)
	check.call(files.has(SERVICE_ROOT.path_join("random/random_service.gd"))
		and files.has(SERVICE_ROOT.path_join("time/time_service.gd")), "引擎边界扫描覆盖两个真实服务")
	var forbidden: PackedStringArray = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://"]
	var banned_calls: RegEx = RegEx.create_from_string(
		"(?<![.\\w])(randi|randf|randomize)\\s*\\(|\\bTimer\\b|OS\\s*\\.\\s*get_ticks_usec"
	)
	var violations: Array[String] = []
	for path: String in files:
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			violations.append("%s 无法打开" % path)
			continue
		var source: String = file.get_as_text()
		for token: String in forbidden:
			if source.contains(token):
				violations.append("%s %s" % [path, token])
		for found: RegExMatch in banned_calls.search_all(source):
			violations.append("%s %s" % [path, found.get_string()])
	check.call(violations.is_empty(), "服务目录通过 D36 与 RNG、计时节点静态扫描 %s" % [violations])


static func _service_files(directory: String) -> PackedStringArray:
	var paths: PackedStringArray = []
	for name: String in DirAccess.get_files_at(directory):
		paths.append(directory.path_join(name))
	for name: String in DirAccess.get_directories_at(directory):
		paths.append_array(_service_files(directory.path_join(name)))
	return paths
