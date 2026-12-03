class_name GmgfDependency
extends RefCounted
## 从显式 Profile 计算模块依赖顺序。


## 返回完整顺序或失败诊断。预检只读取 Profile 与模块声明。
static func plan(profile: GmgfProfile) -> GmgfPlan:
	var result: GmgfPlan = GmgfPlan.new()
	if profile == null:
		result.errors.append(GmgfDiagnostic.new(GmgfDiagnostic.INVALID_PROFILE, "缺少 Profile"))
		return result

	var id_pattern: RegEx = RegEx.create_from_string("\\A[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+\\z")
	var modules: Dictionary[String, GmgfModule] = _index_modules(profile, id_pattern, result.errors)
	if not result.errors.is_empty():
		return result
	var enabled_by_id: Dictionary[String, bool] = _read_enabled(profile, modules, result.errors)
	if not result.errors.is_empty():
		return result

	var module_ids: Array[String] = modules.keys()
	module_ids.sort()
	var enabled_ids: Array[String] = []
	var enabled_modules: Array[GmgfModule] = []
	var service_providers: Dictionary[String, PackedStringArray] = {}
	for module_id: String in module_ids:
		var module: GmgfModule = modules[module_id]
		var enabled: bool = enabled_by_id[module_id]
		if enabled:
			enabled_ids.append(module_id)
			enabled_modules.append(module)
		for service: String in module.provides:
			if not service_providers.has(service):
				service_providers[service] = PackedStringArray()
			var providers: PackedStringArray = service_providers[service]
			if enabled and (providers.is_empty() or providers[-1] != module_id):
				providers.append(module_id)

	var dependencies: Dictionary[String, PackedStringArray] = {}
	for module_id: String in enabled_ids:
		var providers: PackedStringArray = []
		var seen: Dictionary[String, bool] = {}
		for requirement: String in modules[module_id].requires:
			if seen.has(requirement):
				result.errors.append(GmgfDiagnostic.new(
					GmgfDiagnostic.DUP_DEP, "重复声明依赖 %s" % requirement, module_id
				))
				continue
			seen[requirement] = true
			var provider: String = _resolve(
				module_id, requirement, id_pattern, enabled_by_id, service_providers, result.errors
			)
			if not provider.is_empty() and not providers.has(provider):
				providers.append(provider)
		providers.sort()
		dependencies[module_id] = providers
	GmgfCapability.check(enabled_modules, result.errors, result.warnings)
	if not result.errors.is_empty():
		return result

	_order_modules(enabled_ids, dependencies, result)
	return result


static func _index_modules(
	profile: GmgfProfile, id_pattern: RegEx, errors: Array[GmgfDiagnostic]
) -> Dictionary[String, GmgfModule]:
	var modules: Dictionary[String, GmgfModule] = {}
	for index: int in range(profile.modules.size()):
		var module: GmgfModule = profile.modules[index]
		if module == null:
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.INVALID_MANIFEST, "modules[%d] 缺少清单资源" % index
			))
		elif id_pattern.search(module.id) == null:
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.INVALID_MANIFEST, "modules[%d] 的模块 ID 须使用点分小写格式" % index, module.id
			))
		elif modules.has(module.id):
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.DUP_ID, "模块 ID %s 重复" % module.id, module.id
			))
		else:
			modules[module.id] = module
	return modules


static func _read_enabled(
	profile: GmgfProfile, modules: Dictionary[String, GmgfModule], errors: Array[GmgfDiagnostic]
) -> Dictionary[String, bool]:
	var enabled_by_id: Dictionary[String, bool] = {}
	for module_id: String in modules:
		enabled_by_id[module_id] = modules[module_id].enabled
	for key: Variant in profile.overrides:
		if not (key is String or key is StringName):
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.INVALID_PROFILE, "覆盖键必须是模块 ID，实际类型为 %s" % type_string(typeof(key))
			))
			continue
		var module_id: String = String(key)
		var value: Variant = profile.overrides[key]
		if not enabled_by_id.has(module_id):
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.UNKNOWN_ID, "覆盖引用了未知模块 %s" % module_id, module_id
			))
		elif not value is bool:
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.INVALID_PROFILE, "模块 %s 的启用覆盖必须是布尔值" % module_id, module_id
			))
		else:
			enabled_by_id[module_id] = value
	return enabled_by_id


static func _resolve(
	consumer: String, requirement: String, id_pattern: RegEx,
	enabled_by_id: Dictionary[String, bool],
	service_providers: Dictionary[String, PackedStringArray], errors: Array[GmgfDiagnostic]
) -> String:
	if enabled_by_id.has(requirement):
		if enabled_by_id[requirement]:
			return requirement
		errors.append(GmgfDiagnostic.new(
			GmgfDiagnostic.MISSING_DEP, "依赖模块 %s 未启用" % requirement, consumer
		))
	elif service_providers.has(requirement):
		var providers: PackedStringArray = service_providers[requirement]
		if providers.size() == 1:
			return providers[0]
		if providers.is_empty():
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.MISSING_DEP, "服务 %s 的提供者均未启用" % requirement, consumer
			))
		else:
			errors.append(GmgfDiagnostic.new(
				GmgfDiagnostic.AMBIGUOUS_SERVICE,
				"服务 %s 有多个已启用的提供者：%s" % [requirement, ", ".join(providers)], consumer
			))
	elif id_pattern.search(requirement) != null:
		errors.append(GmgfDiagnostic.new(
			GmgfDiagnostic.UNKNOWN_ID, "依赖引用了未知模块 %s" % requirement, consumer
		))
	else:
		errors.append(GmgfDiagnostic.new(
			GmgfDiagnostic.MISSING_DEP, "找不到依赖服务 %s" % requirement, consumer
		))
	return ""


static func _order_modules(
	enabled_ids: Array[String], dependencies: Dictionary[String, PackedStringArray], result: GmgfPlan
) -> void:
	var remaining: Dictionary[String, int] = {}
	var consumers: Dictionary[String, PackedStringArray] = {}
	var ready: Array[String] = []
	for module_id: String in enabled_ids:
		remaining[module_id] = dependencies[module_id].size()
		consumers[module_id] = PackedStringArray()
		if remaining[module_id] == 0:
			ready.append(module_id)
	for module_id: String in enabled_ids:
		for provider: String in dependencies[module_id]:
			consumers[provider].append(module_id)

	var ordered: Array[String] = []
	while not ready.is_empty():
		ready.sort()
		ordered.append_array(ready)
		var next_level: Array[String] = []
		for provider: String in ready:
			for consumer: String in consumers[provider]:
				remaining[consumer] -= 1
				if remaining[consumer] == 0:
					next_level.append(consumer)
		ready = next_level

	for module_id: String in enabled_ids:
		if remaining[module_id] > 0:
			result.errors.append(_find_cycle(module_id, remaining, dependencies))
			return
	result.ordered = ordered
	result.ok = true


static func _find_cycle(
	module_id: String, remaining: Dictionary[String, int],
	dependencies: Dictionary[String, PackedStringArray]
) -> GmgfDiagnostic:
	var path: PackedStringArray = []
	var positions: Dictionary[String, int] = {}
	var current: String = module_id
	# 每个未排入顺序的节点至少有一个尚未排入顺序的依赖。
	while not positions.has(current):
		positions[current] = path.size()
		path.append(current)
		for provider: String in dependencies[current]:
			if remaining[provider] > 0:
				current = provider
				break
	var cycle: PackedStringArray = path.slice(positions[current])
	cycle.append(current)
	return GmgfDiagnostic.new(
		GmgfDiagnostic.CYCLE, "依赖成环：%s" % " -> ".join(cycle), current
	)
