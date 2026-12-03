extends RefCounted

const SettingsChecks = preload("res://tests/unit/svc_state/settings_checks.gd")
const PoolChecks = preload("res://tests/unit/svc_state/pool_checks.gd")


static func run(check: Callable) -> void:
	SettingsChecks.run(check)
	PoolChecks.run(check)
	_check_modules(check)
	_check_host(check)
	_check_service_boundary(check)


static func _check_modules(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var settings_module: GmgfSettingsModule = GmgfSettingsModule.new(registry)
	var pool_module: GmgfPoolModule = GmgfPoolModule.new(registry)
	check.call(settings_module.activate() == OK and pool_module.activate() == OK, "两个模块激活并登记")
	var settings: GmgfSettingsService = registry.get(&"service.settings") as GmgfSettingsService
	var pool: GmgfPoolService = registry.get(&"service.pool") as GmgfPoolService
	check.call(settings != null and pool != null, "登记表可解析两种服务的具体类型")
	if settings == null or pool == null:
		return
	var duplicate: GmgfSettingsModule = GmgfSettingsModule.new(registry)
	check.call(duplicate.activate() == ERR_ALREADY_EXISTS and duplicate.services().is_empty(),
		"重复服务名称返回错误且无半激活实例")
	duplicate.dispose()
	check.call(registry.get(&"service.settings") == settings, "登记冲突的模块释放时保留原服务")
	check.call(settings_module.activate() == ERR_ALREADY_IN_USE, "重复激活保留原服务")
	settings.declare(&"value", TYPE_INT, 4)
	check.call(settings_module.deactivate() == OK and not registry.has(&"service.settings")
		and settings.snapshot().is_empty(), "停用模块注销登记并释放设置")
	check.call(registry.get(&"service.pool") == pool, "设置模块停用保留另一服务")
	check.call(settings_module.activate() == OK and registry.get(&"service.settings") != settings,
		"重新激活时创建新实例")
	check.call(pool.configure(func() -> RefCounted: return RefCounted.new(), 1) == OK
		and pool.acquire() != null, "已登记对象池可配置和借出")
	check.call(pool_module.dispose() == ERR_BUSY and not registry.has(&"service.pool")
		and pool.outstanding() == 0, "直接释放模块注销、清空对象池并报告未归还")
	check.call(pool_module.activate() == ERR_UNAVAILABLE, "已释放模块无法重新激活")
	check.call(settings_module.dispose() == OK and registry.names().is_empty(), "两个模块释放后登记表为空")


static func _check_host(check: Callable) -> void:
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var settings_manifest: GmgfModule = GmgfSettingsModule.manifest()
	var pool_manifest: GmgfModule = GmgfPoolModule.manifest()
	check.call(settings_manifest.provides == PackedStringArray(["service.settings"]), "设置模块清单声明服务")
	check.call(pool_manifest.provides == PackedStringArray(["service.pool"]), "对象池模块清单声明服务")
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [settings_manifest, pool_manifest]
	var factories: Dictionary = {
		settings_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfSettingsModule.new(registry),
		pool_manifest.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfPoolModule.new(registry),
	}
	var host: GmgfModuleHost = GmgfModuleHost.new()
	check.call(host.configure(profile, factories) == OK, "宿主接受两个服务清单和显式工厂")
	var started: GmgfStartResult = host.start()
	check.call(started.ok, "宿主启动两个模块")
	if not started.ok:
		return
	var settings: Object = started.entry.get_service(&"service.settings")
	var pool: Object = started.entry.get_service(&"service.pool")
	check.call(settings is GmgfSettingsService and settings == registry.get(&"service.settings"),
		"宿主可解析已登记的设置服务")
	check.call(pool is GmgfPoolService and pool == registry.get(&"service.pool"),
		"宿主可解析已登记的对象池")
	check.call(host.stop().is_empty(), "宿主正常停止")
	check.call(started.entry.get_service(&"service.settings") == null
		and started.entry.get_service(&"service.pool") == null and registry.names().is_empty(),
		"停止后撤销宿主发布与模块登记")

	profile.overrides = {settings_manifest.id: false}
	var only_pool: GmgfStartResult = host.start()
	check.call(only_pool.ok and only_pool.entry.get_service(&"service.settings") == null
		and only_pool.entry.get_service(&"service.pool") is GmgfPoolService, "设置模块可独立关闭")
	check.call(host.stop().is_empty(), "仅对象池启用时也能停止")
	profile.overrides = {pool_manifest.id: false}
	var only_settings: GmgfStartResult = host.start()
	check.call(only_settings.ok and only_settings.entry.get_service(&"service.pool") == null
		and only_settings.entry.get_service(&"service.settings") is GmgfSettingsService, "池模块可独立关闭")
	check.call(host.stop().is_empty() and registry.names().is_empty(), "仅设置启用时可停止且登记无残留")


static func _check_service_boundary(check: Callable) -> void:
	var root: String = "res://addons/gmgf/core/service"
	var forbidden: PackedStringArray = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://"]
	for module_name: String in ["settings", "pool"]:
		var directory: String = root.path_join(module_name)
		var file_names: PackedStringArray = DirAccess.get_files_at(directory)
		check.call(file_names.has("%s_service.gd" % module_name) and file_names.has("%s_module.gd" % module_name),
			"D36 扫描覆盖 %s 服务与模块脚本" % module_name)
		var violations: Array[String] = []
		for file_name: String in file_names:
			if not file_name.ends_with(".gd"):
				continue
			var source: String = FileAccess.get_file_as_string(directory.path_join(file_name))
			for token: String in forbidden:
				if source.contains(token):
					violations.append("%s %s" % [file_name, token])
		check.call(violations.is_empty(), "%s 通过 D36 静态扫描 %s" % [module_name, violations])
