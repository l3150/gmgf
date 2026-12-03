class_name GmgfCapability
extends RefCounted
## 对一组已启用的模块声明执行无状态能力匹配。


## 按输入模块顺序追加缺口诊断。同一消费者对同一能力以必需声明优先。
static func check(
	enabled_modules: Array[GmgfModule], errors: Array[GmgfDiagnostic], warnings: Array[GmgfDiagnostic]
) -> void:
	var available: Dictionary[String, bool] = {}
	for module: GmgfModule in enabled_modules:
		for capability: String in module.provided_capabilities:
			if not capability.is_empty():
				available[capability] = true

	for module: GmgfModule in enabled_modules:
		var required_by_capability: Dictionary[String, bool] = {}
		for capability: String in module.required_capabilities:
			required_by_capability[capability] = true
		for capability: String in module.optional_capabilities:
			if not required_by_capability.has(capability):
				required_by_capability[capability] = false
		for capability: String in required_by_capability:
			if available.has(capability):
				continue
			var label: String = JSON.stringify(capability)
			if required_by_capability[capability]:
				errors.append(GmgfDiagnostic.new(
					GmgfDiagnostic.MISSING_REQUIRED_CAPABILITY, "缺少必需能力 %s" % label, module.id
				))
			else:
				warnings.append(GmgfDiagnostic.new(
					GmgfDiagnostic.MISSING_OPTIONAL_CAPABILITY, "缺少可选能力 %s" % label, module.id
				))
