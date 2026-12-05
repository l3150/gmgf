class_name GmgfAssemblyModel
extends RefCounted
## 预览启动计划和 Profile 的服务、依赖与能力声明。


func assemble(profile: GmgfProfile) -> Dictionary:
	var plan: GmgfPlan = GmgfDependency.plan(profile)
	var declarations: GmgfEditorProfileDeclarations = GmgfEditorProfileDeclarations.new(profile)
	var duplicate_services: Array[String] = []
	for service: String in declarations.services:
		if declarations.services[service].size() > 1:
			duplicate_services.append(service)
	duplicate_services.sort()
	var capability_gaps: Array[GmgfDiagnostic] = []
	for diagnostic: GmgfDiagnostic in plan.errors:
		if diagnostic.code == GmgfDiagnostic.MISSING_REQUIRED_CAPABILITY:
			capability_gaps.append(diagnostic)
	return {
		"ok": plan.ok,
		"ordered": plan.ordered,
		"services": declarations.services,
		"duplicate_services": duplicate_services,
		"missing_requires": declarations.missing_requires,
		"capability_gaps": capability_gaps,
		"errors": plan.errors,
		"warnings": plan.warnings,
	}
