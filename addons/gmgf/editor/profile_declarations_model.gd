class_name GmgfEditorProfileDeclarations
extends RefCounted
## 将公开清单投影为编辑器可展示的启用状态和依赖关系。

var module_ids: Array[String] = []
var enabled_by_id: Dictionary[String, bool] = {}
var services: Dictionary[String, Array] = {}
var dependencies: Dictionary[String, PackedStringArray] = {}
var missing_requires: Array[Dictionary] = []


func _init(profile: GmgfProfile) -> void:
	if profile == null:
		return
	var modules: Dictionary[String, GmgfModule] = {}
	for module: GmgfModule in profile.modules:
		if module == null or module.id.is_empty() or modules.has(module.id):
			continue
		modules[module.id] = module
		var override: Variant = profile.overrides.get(module.id)
		enabled_by_id[module.id] = override if override is bool else module.enabled

	module_ids = modules.keys()
	module_ids.sort()
	for module_id: String in module_ids:
		if enabled_by_id[module_id]:
			for service: String in modules[module_id].provides:
				if not services.has(service):
					services[service] = []
				var providers: Array = services[service]
				if providers.is_empty() or providers[-1] != module_id:
					providers.append(module_id)

	for module_id: String in module_ids:
		if enabled_by_id[module_id]:
			_read_requirements(modules[module_id])


func _read_requirements(module: GmgfModule) -> void:
	var providers: PackedStringArray = []
	var seen: Dictionary[String, bool] = {}
	for requirement: String in module.requires:
		if seen.has(requirement):
			continue
		seen[requirement] = true
		var provider: String
		if enabled_by_id.has(requirement):
			# 已声明模块 ID 优先于同名服务，即使该模块已禁用。
			if enabled_by_id[requirement]:
				provider = requirement
		else:
			var service_providers: Array = services.get(requirement, [])
			if service_providers.size() > 1:
				continue
			if service_providers.size() == 1:
				provider = service_providers[0]
		if provider.is_empty():
			missing_requires.append({"module": module.id, "needs": requirement})
		elif not providers.has(provider):
			providers.append(provider)
	providers.sort()
	dependencies[module.id] = providers
