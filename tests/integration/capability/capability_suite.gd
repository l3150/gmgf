extends RefCounted


static func run(record: Callable) -> void:
	_check_required_gaps(record)
	_check_optional_gaps(record)
	_check_matching(record)


static func _check_required_gaps(record: Callable) -> void:
	var consumer: GmgfModule = _module("test.alpha")
	consumer.required_capabilities = ["cap.first", "cap.second", "cap.first"]
	consumer.optional_capabilities = ["cap.first"]
	var other: GmgfModule = _module("test.beta")
	other.required_capabilities = ["cap.second"]
	var provider: GmgfModule = _module("test.provider", ["cap.first"])
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [provider, other, consumer]
	profile.overrides = {&"test.provider": false}
	var calls: Array[String] = []
	var instances: Array[WeakRef] = []
	var host: GmgfModuleHost = GmgfModuleHost.new()
	_expect(record, "F022-A1 工厂配置成功",
		host.configure(profile, _factories(profile.modules, calls, instances)), OK)

	var plan: GmgfPlan = host.preflight()
	var gaps: Array[Array] = [
		[&"missing_required_capability", "test.alpha", '缺少必需能力 "cap.first"'],
		[&"missing_required_capability", "test.alpha", '缺少必需能力 "cap.second"'],
		[&"missing_required_capability", "test.beta", '缺少必需能力 "cap.second"'],
	]
	_expect(record, "F022-A1 预检拒绝缺少必需能力的 Profile", plan.ok, false)
	_expect(record, "F022-A1 预检列出全部缺口及消费者", _diagnostics(plan.errors), gaps)
	_expect(record, "F022-A1 必需声明优先于同名可选声明", _diagnostics(plan.warnings), [])
	_expect(record, "F022-A1 拒绝的计划没有启动顺序", plan.ordered, [])
	profile.modules.reverse()
	_expect(record, "F022-A1 清单反序后诊断顺序一致", _diagnostics(host.preflight().errors), gaps)
	var start: GmgfStartResult = host.start()
	_expect(record, "F022-A1 启动返回相同缺口", _diagnostics(start.errors), gaps)
	_expect(record, "F022-A1 启动被拒且无入口和已启动模块",
		[start.ok, start.entry == null, start.started], [false, true, []])
	_expect(record, "F022-A1 拒绝前后工厂调用为零", calls, [])
	_expect(record, "F022-A1 拒绝后宿主可空闲停止", _diagnostics(host.stop()), [])


static func _check_optional_gaps(record: Callable) -> void:
	var consumer: GmgfModule = _module("test.consumer")
	consumer.required_capabilities = ["cap.base"]
	consumer.optional_capabilities = ["cap.preview", "cap.preview", "cap.base"]
	var base: GmgfModule = _module("test.base", ["cap.base"])
	var provider: GmgfModule = _module("test.preview", ["cap.preview"])
	provider.enabled = false
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [provider, consumer, base]
	var calls: Array[String] = []
	var instances: Array[WeakRef] = []
	var host: GmgfModuleHost = GmgfModuleHost.new()
	host.configure(profile, _factories(profile.modules, calls, instances))
	var warnings: Array[Array] = [
		[&"missing_optional_capability", "test.consumer", '缺少可选能力 "cap.preview"'],
	]
	var plan: GmgfPlan = host.preflight()
	_expect(record, "F022-A2 预检通过且无错误", [plan.ok, _diagnostics(plan.errors)], [true, []])
	_expect(record, "F022-A2 预检返回一条可选缺口警告", _diagnostics(plan.warnings), warnings)
	_expect(record, "F022-A2 警告由零构造的预检产生", calls, [])

	var start: GmgfStartResult = host.start()
	var ordered: Array[String] = ["test.base", "test.consumer"]
	_expect(record, "F022-A2 可选缺口不阻断启动或发布入口",
		[start.ok, start.entry != null, _diagnostics(start.errors)], [true, true, []])
	_expect(record, "F022-A2 启动返回同一可选缺口警告", _diagnostics(start.warnings), warnings)
	_expect(record, "F022-A2 启动和构造顺序仅包含启用模块", [start.started, calls], [ordered, ordered])
	_expect(record, "F022-A2 停止前实例仍存活", _live_instances(instances), [true, true])
	_expect(record, "F022-A2 有警告的启动可正常停止", _diagnostics(host.stop()), [])
	_expect(record, "F022-A2 停止后实例均释放", _live_instances(instances), [false, false])

	profile.overrides = {&"test.preview": true}
	calls.clear()
	var retry: GmgfStartResult = host.start()
	_expect(record, "F022-A2 覆盖启用提供者后成功且无警告",
		[retry.ok, _diagnostics(retry.warnings)], [true, []])
	_expect(record, "F022-A2 重启重新读取当前启用集合",
		retry.started, ["test.base", "test.consumer", "test.preview"])
	_expect(record, "F022-A2 重启保留上一轮返回的警告", _diagnostics(start.warnings), warnings)
	_expect(record, "F022-A2 重启后正常停止", _diagnostics(host.stop()), [])

	profile.overrides.clear()
	host.configure(profile, {})
	var invalid_factory: GmgfStartResult = host.start()
	var error_codes: Array = invalid_factory.errors.map(
		func(diagnostic: GmgfDiagnostic) -> StringName: return diagnostic.code
	)
	_expect(record, "F022-A2 工厂错误仍阻断并保留警告", [
		invalid_factory.ok, error_codes, _diagnostics(invalid_factory.warnings),
	], [false, [&"invalid_factory", &"invalid_factory"], warnings])


static func _check_matching(record: Callable) -> void:
	var consumer: GmgfModule = _module("test.consumer", ["cap.shared"])
	consumer.required_capabilities = ["cap.shared", "cap.case"]
	var provider: GmgfModule = _module("test.provider", ["cap.shared", "cap.case", "cap.parent.child", ""])
	provider.provides = ["cap.service"]
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [provider, consumer]
	var plan: GmgfPlan = GmgfDependency.plan(profile)
	_expect(record, "F022 多个提供者可满足同一能力", [plan.ok, _diagnostics(plan.errors)], [true, []])
	_expect(record, "F022 能力匹配不添加依赖边", plan.ordered, ["test.consumer", "test.provider"])
	provider.provided_capabilities = provider.provided_capabilities.slice(1)
	plan = GmgfDependency.plan(profile)
	_expect(record, "F022 自身声明可单独满足能力", [plan.ok, _diagnostics(plan.errors)], [true, []])
	consumer.requires = ["cap.service"]
	_expect(record, "F022 显式服务依赖仍决定启动顺序",
		GmgfDependency.plan(profile).ordered, ["test.provider", "test.consumer"])

	consumer.required_capabilities = ["cap.Case", "cap.parent", "cap.service", "test.provider", ""]
	plan = GmgfDependency.plan(profile)
	_expect(record, "F022 按非空能力 ID 精确匹配", _diagnostics(plan.errors), [
		[&"missing_required_capability", "test.consumer", '缺少必需能力 "cap.Case"'],
		[&"missing_required_capability", "test.consumer", '缺少必需能力 "cap.parent"'],
		[&"missing_required_capability", "test.consumer", '缺少必需能力 "cap.service"'],
		[&"missing_required_capability", "test.consumer", '缺少必需能力 "test.provider"'],
		[&"missing_required_capability", "test.consumer", '缺少必需能力 ""'],
	])
	profile.overrides = {&"test.consumer": false}
	plan = GmgfDependency.plan(profile)
	_expect(record, "F022 禁用消费者跳过能力需求",
		[plan.ok, plan.ordered, _diagnostics(plan.errors)], [true, ["test.provider"], []])


static func _module(id: String, capabilities: PackedStringArray = []) -> GmgfModule:
	var module: GmgfModule = GmgfModule.new()
	module.id = id
	module.provided_capabilities = capabilities
	return module


static func _factories(
	modules: Array[GmgfModule], calls: Array[String], instances: Array[WeakRef]
) -> Dictionary:
	var factories: Dictionary = {}
	for module: GmgfModule in modules:
		var id: String = module.id
		factories[id] = func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			calls.append(id)
			var instance: GmgfModuleInstance = GmgfModuleInstance.new()
			instances.append(weakref(instance))
			return instance
	return factories


static func _live_instances(instances: Array[WeakRef]) -> Array[bool]:
	var alive: Array[bool] = []
	for instance: WeakRef in instances:
		alive.append(instance.get_ref() != null)
	return alive


static func _diagnostics(diagnostics: Array[GmgfDiagnostic]) -> Array[Array]:
	var details: Array[Array] = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		details.append([diagnostic.code, diagnostic.subject, diagnostic.message])
	return details


static func _expect(record: Callable, label: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s 期望=%s" % [label, str(actual), str(expected)])
