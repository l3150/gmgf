class_name GmgfModuleHost
extends RefCounted
## 同步装配模块，管理一轮运行的启动、发布与回收。

## Profile 上按模块 ID 保存配置字典的元数据键。
const MODULE_CONFIGS: StringName = &"module_configs"

enum State { IDLE, STARTING, RUNNING, STOPPING }


class ScriptErrorMonitor extends Logger:
	var count: int = 0
	var _thread_id: int = OS.get_thread_caller_id()

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT and OS.get_thread_caller_id() == _thread_id:
			count += 1


var _state: State = State.IDLE
var _profile: GmgfProfile
var _factories: Dictionary = {}
var _registry: GmgfServiceRegistry = GmgfServiceRegistry.new()
var _instances: Dictionary[String, GmgfModuleInstance] = {}
var _initialized_count: int = 0
var _entry: GmgfStartResult.Entry


## 配置 Profile 和按模块 ID 索引的单参数工厂。仅空闲时可配置。
func configure(profile: GmgfProfile, factories: Dictionary) -> Error:
	if _state != State.IDLE:
		return ERR_BUSY
	_profile = profile
	_factories = factories.duplicate()
	return OK


## 检查能力与依赖顺序，核对启用模块的工厂与配置形状。此过程零构造。
func preflight() -> GmgfPlan:
	var plan: GmgfPlan = GmgfDependency.plan(_profile)
	if not plan.ok:
		return plan

	var configs: Variant = _profile.get_meta(MODULE_CONFIGS, {})
	if configs is Dictionary:
		var modules: Dictionary[String, GmgfModule] = _index_modules()
		for key: Variant in configs:
			if (
				not (key is String or key is StringName)
				or not modules.has(String(key))
				or not configs[key] is Dictionary
			):
				plan.errors.append(GmgfDiagnostic.new(
					&"invalid_module_config", "模块配置须用已声明模块 ID 索引字典", str(key)
				))
	else:
		plan.errors.append(GmgfDiagnostic.new(&"invalid_module_config", "模块配置集合须为字典"))
	for module_id: String in plan.ordered:
		var factory: Variant = _factories.get(module_id)
		if not factory is Callable or not factory.is_valid() or factory.get_argument_count() != 1:
			plan.errors.append(GmgfDiagnostic.new(
				&"invalid_factory", "启用模块须绑定可接收一个上下文参数的工厂", module_id
			))
	if not plan.errors.is_empty():
		plan.ok = false
		plan.ordered.clear()
	return plan


## 按预检顺序启动，全部成功后发布入口。失败时同步回滚并可重试。
func start() -> GmgfStartResult:
	var result: GmgfStartResult = GmgfStartResult.new()
	if _state != State.IDLE:
		result.errors.append(GmgfDiagnostic.new(&"host_busy", "宿主当前无法启动"))
		return result
	var plan: GmgfPlan = preflight()
	result.warnings = plan.warnings
	if not plan.ok:
		result.errors = plan.errors
		return result

	_state = State.STARTING
	var modules: Dictionary[String, GmgfModule] = _index_modules()
	var configs: Dictionary = _profile.get_meta(MODULE_CONFIGS, {}).duplicate(true)
	# 脚本错误可能中断回调并返回默认值，_init 失败时甚至仍返回实例。
	var monitor: ScriptErrorMonitor = ScriptErrorMonitor.new()
	OS.add_logger(monitor)
	for module_id: String in plan.ordered:
		var module: GmgfModule = modules[module_id]
		var context: GmgfModuleContext = GmgfModuleContext.new()
		context.config = configs.get(module_id, {})
		for requirement: String in module.requires:
			if not modules.has(requirement) and _registry.has(requirement):
				context.services[requirement] = _registry.get(requirement) as Object
		context.services.make_read_only()
		var failure: GmgfDiagnostic = _start_module(module, context, result, monitor)
		if failure != null:
			result.errors.append(failure)
			result.errors.append_array(context.diagnostics)
			_cleanup(result.errors, monitor)
			OS.remove_logger(monitor)
			_state = State.IDLE
			return result

	OS.remove_logger(monitor)
	_entry = GmgfStartResult.Entry.new()
	for service_name: StringName in _registry.names():
		_entry._services[service_name] = _registry.get(service_name) as Object
	result.entry = _entry
	result.ok = true
	_state = State.RUNNING
	return result


## 撤销入口并逆序回收。返回关停诊断，空闲时重复调用安全。
func stop() -> Array[GmgfDiagnostic]:
	var errors: Array[GmgfDiagnostic] = []
	if _state == State.IDLE:
		return errors
	if _state != State.RUNNING:
		errors.append(GmgfDiagnostic.new(&"host_busy", "宿主当前无法停止"))
		return errors

	_state = State.STOPPING
	_entry._services.clear()
	_entry = null
	var monitor: ScriptErrorMonitor = ScriptErrorMonitor.new()
	OS.add_logger(monitor)
	_cleanup(errors, monitor)
	OS.remove_logger(monitor)
	_state = State.IDLE
	return errors


func _index_modules() -> Dictionary[String, GmgfModule]:
	var modules: Dictionary[String, GmgfModule] = {}
	for module: GmgfModule in _profile.modules:
		modules[module.id] = module
	return modules


func _start_module(
	module: GmgfModule, context: GmgfModuleContext, result: GmgfStartResult,
	monitor: ScriptErrorMonitor
) -> GmgfDiagnostic:
	var factory: Callable = _factories[module.id]
	var before: int = monitor.count
	var created: Variant = factory.call(context)
	if not created is GmgfModuleInstance or _instances.values().has(created):
		return GmgfDiagnostic.new(&"factory_failed", "工厂须返回新的模块实例", module.id)
	var instance: GmgfModuleInstance = created
	_instances[module.id] = instance
	if monitor.count != before:
		return GmgfDiagnostic.new(&"factory_failed", "构造模块时发生脚本错误", module.id)

	_initialized_count += 1
	var error: Error = instance.initialize()
	var failure: GmgfDiagnostic = _phase_failure(&"initialize_failed", "初始化", module.id, error, monitor.count != before)
	if failure != null:
		return failure
	error = instance.activate()
	failure = _phase_failure(&"activate_failed", "激活", module.id, error, monitor.count != before)
	if failure != null:
		return failure
	result.started.append(module.id)

	var services: Dictionary = instance.services()
	if monitor.count != before:
		return GmgfDiagnostic.new(&"service_registration_failed", "读取服务时发生脚本错误", module.id)
	for service_name: String in module.provides:
		if not services.has(service_name):
			return GmgfDiagnostic.new(&"service_registration_failed", "未提供声明的服务 %s" % service_name, module.id)
	for key: Variant in services:
		if not (key is String or key is StringName) or not module.provides.has(String(key)):
			return GmgfDiagnostic.new(&"service_registration_failed", "返回了未声明的服务 %s" % str(key), module.id)
		var service: Variant = services[key]
		if (
			not service is Object or service is GmgfServiceRegistry or service is GmgfModuleHost
			or _registry.register(StringName(key), service) != OK
		):
			return GmgfDiagnostic.new(
				&"service_registration_failed", "无法登记服务 %s，需提供有效且独占名称的服务对象" % key, module.id
			)
	return null


func _cleanup(errors: Array[GmgfDiagnostic], monitor: ScriptErrorMonitor) -> void:
	var module_ids: Array[String] = _instances.keys()
	for index: int in range(module_ids.size() - 1, -1, -1):
		var module_id: String = module_ids[index]
		var instance: GmgfModuleInstance = _instances[module_id]
		var before: int = monitor.count
		if index < _initialized_count:
			var deactivate_error: Error = instance.deactivate()
			var deactivate_failure: GmgfDiagnostic = _phase_failure(
				&"deactivate_failed", "停用", module_id, deactivate_error, monitor.count != before
			)
			if deactivate_failure != null:
				errors.append(deactivate_failure)
		before = monitor.count
		var dispose_error: Error = instance.dispose()
		var dispose_failure: GmgfDiagnostic = _phase_failure(
			&"dispose_failed", "释放", module_id, dispose_error, monitor.count != before
		)
		if dispose_failure != null:
			errors.append(dispose_failure)
	_instances.clear()
	_initialized_count = 0
	_registry._clear()


func _phase_failure(
	code: StringName, phase: String, module_id: String, error: Error, script_error: bool
) -> GmgfDiagnostic:
	if script_error:
		return GmgfDiagnostic.new(code, "%s时发生脚本错误" % phase, module_id)
	if error != OK:
		return GmgfDiagnostic.new(code, "%s返回错误 %d（%s）" % [phase, error, error_string(error)], module_id)
	return null
