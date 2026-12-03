extends RefCounted

const InputChecks = preload("res://tests/unit/svc_io/input_checks.gd")
const LocalizationChecks = preload("res://tests/unit/svc_io/localization_checks.gd")
const FORBIDDEN: PackedStringArray = [
	"get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://",
	"InputMap", "InputEvent", "DisplayServer", "TranslationServer", "Font",
	"Engine.get_singleton", "FileAccess", "DirAccess",
]


## 验证行为、宿主装配和服务边界。
static func run(check: Callable) -> void:
	InputChecks.run(check)
	LocalizationChecks.run(check)
	_check_modules(check)
	_check_host(check)
	_check_service_boundary(check)


static func _check_modules(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var registry_reference: WeakRef = weakref(registry)
	var input_module: GmgfInputModule = GmgfInputModule.new(registry)
	var localization_module: GmgfLocalizationModule = GmgfLocalizationModule.new(registry)
	check.call(input_module.activate() == OK, "输入模块激活并登记")
	check.call(localization_module.activate() == OK, "本地化模块激活并登记")
	var input: GmgfInputService = registry.get(&"service.input") as GmgfInputService
	var localization: GmgfLocalizationService = registry.get(&"service.localization") as GmgfLocalizationService
	check.call(input != null and localization != null, "登记表返回两个具体服务类型")
	if input == null or localization == null:
		return

	var duplicate: GmgfInputModule = GmgfInputModule.new(registry)
	check.call(duplicate.activate() == ERR_ALREADY_EXISTS and duplicate.services().is_empty(),
		"登记冲突时模块没有半激活实例")
	check.call(duplicate.dispose() == OK and registry.get(&"service.input") == input,
		"冲突模块释放保留原登记")
	check.call(localization_module.activate() == ERR_ALREADY_IN_USE, "重复激活保留当前实例")

	input.bind(&"sample", [&"key"])
	localization.add_table(&"sample", {"line": "text"})
	var input_reference: WeakRef = weakref(input)
	var localization_reference: WeakRef = weakref(localization)
	check.call(input_module.deactivate() == OK and input.snapshot().is_empty(), "停用清空旧输入服务的映射")
	check.call(not registry.has(&"service.input") and input_module.services().is_empty(), "停用撤销输入登记")
	check.call(registry.get(&"service.localization") == localization, "停用输入保留本地化登记")
	check.call(input_module.activate() == OK and registry.get(&"service.input") != input, "再次激活创建新输入服务")
	input = null
	check.call(input_reference.get_ref() == null, "旧输入服务从模块及登记表释放")
	check.call(localization_module.dispose() == OK and localization.languages().is_empty(),
		"直接释放模块时清空旧本地化服务的文本表")
	localization = null
	check.call(localization_reference.get_ref() == null, "旧本地化服务从模块及登记表释放")
	check.call(localization_module.activate() == ERR_UNAVAILABLE, "已释放模块无法重新激活")
	check.call(input_module.dispose() == OK and registry.names().is_empty(), "全部模块释放后登记表为空")
	registry = null
	check.call(registry_reference.get_ref() == null, "已释放的模块不持有登记表")


static func _check_host(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var input_manifest: GmgfModule = GmgfInputModule.manifest()
	var localization_manifest: GmgfModule = GmgfLocalizationModule.manifest()
	check.call(input_manifest.provides == PackedStringArray(["service.input"]), "输入清单声明服务")
	check.call(localization_manifest.provides == PackedStringArray(["service.localization"]), "本地化清单声明服务")
	check.call(input_manifest.requires.is_empty() and localization_manifest.requires.is_empty(), "服务无模块依赖")
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [input_manifest, localization_manifest]
	var factories: Dictionary = {
		input_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfInputModule.new(registry),
		localization_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfLocalizationModule.new(registry),
	}
	var host: GmgfModuleHost = GmgfModuleHost.new()
	check.call(host.configure(profile, factories) == OK, "宿主接受清单及显式工厂")
	var started: GmgfStartResult = host.start()
	check.call(started.ok, "宿主成功启动两项服务")
	if not started.ok:
		return
	var input: Object = started.entry.get_service(&"service.input")
	var localization: Object = started.entry.get_service(&"service.localization")
	check.call(input is GmgfInputService and input == registry.get(&"service.input"),
		"宿主入口解析已登记的输入服务")
	check.call(localization is GmgfLocalizationService and localization == registry.get(&"service.localization"),
		"宿主入口解析已登记的本地化服务")
	check.call(host.stop().is_empty(), "宿主正常停止")
	check.call(started.entry.get_service(&"service.input") == null
		and started.entry.get_service(&"service.localization") == null and registry.names().is_empty(),
		"停止后撤销两项服务的登记和发布")

	profile.overrides = {input_manifest.id: false}
	var only_localization: GmgfStartResult = host.start()
	check.call(only_localization.ok and only_localization.entry.get_service(&"service.input") == null
		and only_localization.entry.get_service(&"service.localization") is GmgfLocalizationService,
		"禁用输入时仍可单独装载本地化")
	check.call(host.stop().is_empty() and registry.names().is_empty(), "单启本地化时登记也能回收")
	profile.overrides = {localization_manifest.id: false}
	var only_input: GmgfStartResult = host.start()
	check.call(only_input.ok and only_input.entry.get_service(&"service.localization") == null
		and only_input.entry.get_service(&"service.input") is GmgfInputService, "禁用本地化时仍可单独装载输入")
	check.call(host.stop().is_empty() and registry.names().is_empty(), "单启输入时登记也能回收")


static func _check_service_boundary(check: Callable) -> void:
	var root: String = "res://addons/gmgf/core/service"
	for name: String in ["input", "localization"]:
		var directory: String = root.path_join(name)
		var files: PackedStringArray = DirAccess.get_files_at(directory)
		check.call(files.has(name + "_service.gd") and files.has(name + "_module.gd"),
			"静态扫描覆盖 %s 的服务脚本和模块壳" % name)
		_scan_service_scripts(check, directory)


static func _scan_service_scripts(check: Callable, directory: String) -> void:
	for file: String in DirAccess.get_files_at(directory):
		if not file.ends_with(".gd"):
			continue
		var source: String = FileAccess.get_file_as_string(directory.path_join(file))
		var violations: Array[String] = []
		for token: String in FORBIDDEN:
			if source.contains(token):
				violations.append(token)
		check.call(not source.is_empty() and violations.is_empty(),
			"%s 通过 D36、设备及本地化引擎边界静态扫描，命中=%s" % [file, str(violations)])
	for child: String in DirAccess.get_directories_at(directory):
		_scan_service_scripts(check, directory.path_join(child))
