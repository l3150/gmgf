extends RefCounted

const CARD_PROFILE: String = "res://examples/card_demo/profile.tres"
const MODEL_PATHS: Array[String] = [
	"res://addons/gmgf/editor/assembly_model.gd",
	"res://addons/gmgf/editor/dependency_graph_model.gd",
	"res://addons/gmgf/editor/profile_declarations_model.gd",
]


static func run(record: Callable) -> void:
	var outcomes: Array[bool] = []
	var check: Callable = func(passed: bool, name: String, observation: String) -> void:
		outcomes.append(passed)
		record.call(passed, "F055-%s %s" % [name, observation])
	_check_real_profile(check)
	_check_assembly_diagnostics(check)
	_check_cycles(check)
	_check_disabled_and_orphan(check)
	_check_bad_profile(check)
	_check_source(check)
	var passed: int = outcomes.count(true)
	record.call(passed >= 22 and passed == outcomes.size(),
		"F055-A16-suite-count pass=%d fail=%d（前置断言）" % [passed, outcomes.size() - passed])


static func _check_real_profile(check: Callable) -> void:
	var profile: GmgfProfile = ResourceLoader.load(CARD_PROFILE) as GmgfProfile
	check.call(profile != null, "A01-real-profile-loaded", "path=%s loaded=%s" % [CARD_PROFILE, profile != null])
	if profile == null:
		return
	var enabled: Dictionary[String, GmgfModule] = {}
	var services: Dictionary = {}
	for module: GmgfModule in profile.modules:
		if profile.overrides.get(module.id, module.enabled):
			enabled[module.id] = module
			for service: String in module.provides:
				if not services.has(service):
					services[service] = []
				if not services[service].has(module.id):
					services[service].append(module.id)
	for service: String in services:
		services[service].sort()

	var summary: Dictionary = GmgfAssemblyModel.new().assemble(profile)
	check.call(summary["ok"] and summary["ordered"].size() == enabled.size() and not enabled.is_empty(),
		"A01-real-assembly-count", "ok=%s ordered=%d enabled=%d" %
		[summary["ok"], summary["ordered"].size(), enabled.size()])
	var plan: GmgfPlan = GmgfDependency.plan(profile)
	check.call(plan.ok and summary["ordered"] == plan.ordered, "A02-planner-order",
		"assembly=%s plan=%s" % [summary["ordered"], plan.ordered])
	check.call(not services.is_empty() and summary["services"] == services and summary["duplicate_services"].is_empty(),
		"A03-real-service-providers", "services=%s expected=%s duplicates=%s" %
		[summary["services"], services, summary["duplicate_services"]])

	var model: GmgfDependencyGraphModel = GmgfDependencyGraphModel.new()
	var graph: Dictionary = model.build(profile)
	var nodes: Dictionary = {}
	for node: Dictionary in graph["nodes"]:
		nodes[node["id"]] = node
	check.call(graph["nodes"].size() == enabled.size() and nodes.size() == enabled.size()
		and nodes.keys().all(func(id: String) -> bool: return enabled.has(id)),
		"A06-real-node-count", "nodes=%d enabled=%d ids=%s" % [graph["nodes"].size(), enabled.size(), nodes.keys()])
	_check_real_edges(check, graph, enabled, services, nodes, plan.ordered)
	check.call(graph["cycles"].is_empty() and not model.has_cycle() and model.cycle_path().is_empty(),
		"A10-real-no-cycle", "cycles=%s has_cycle=%s path=%s" %
		[graph["cycles"], model.has_cycle(), model.cycle_path()])
	var repeated: Dictionary = model.build(profile)
	check.call(graph["layers"] == repeated["layers"] and graph["edges"] == repeated["edges"],
		"A14-repeat-build-order", "first_layers=%s second_layers=%s first_edges=%s second_edges=%s" %
		[graph["layers"], repeated["layers"], graph["edges"], repeated["edges"]])


static func _check_real_edges(
	check: Callable, graph: Dictionary, enabled: Dictionary[String, GmgfModule],
	services: Dictionary, nodes: Dictionary, ordered: Array[String]
) -> void:
	var expected: Array[Array] = []
	var consumers: Dictionary[String, bool] = {}
	for consumer: String in enabled:
		for requirement: String in enabled[consumer].requires:
			var provider: String = requirement if enabled.has(requirement) else services[requirement][0]
			var edge: Array = [provider, consumer]
			if not expected.has(edge):
				expected.append(edge)
			consumers[consumer] = true
	var edges: Array = graph["edges"]
	check.call(not expected.is_empty() and edges.size() == expected.size()
		and expected.all(func(edge: Array) -> bool: return edges.has(edge)),
		"A06-real-directed-edges", "edges=%s expected=%s" % [edges, expected])
	var layers: Array = graph["layers"]
	var roots: Array = layers[0] if not layers.is_empty() else []
	var expected_roots: Array[String] = []
	var flattened: Array[String] = []
	var mislayered: Array[String] = []
	for module_id: String in enabled:
		if not consumers.has(module_id):
			expected_roots.append(module_id)
	expected_roots.sort()
	for index: int in range(layers.size()):
		for module_id: String in layers[index]:
			flattened.append(module_id)
			if nodes.get(module_id, {}).get("layer", -1) != index:
				mislayered.append(module_id)
	check.call(not roots.is_empty() and roots == expected_roots, "A07-layer-zero-roots",
		"roots=%s expected_no_dependencies=%s" % [roots, expected_roots])
	check.call(flattened == ordered and mislayered.is_empty(),
		"A07-layer-membership", "layers=%s mislayered=%s" % [layers, mislayered])
	for edge: Array in edges:
		var from_layer: int = nodes.get(edge[0], {}).get("layer", -1) if edge.size() == 2 else -1
		var to_layer: int = nodes.get(edge[1], {}).get("layer", -1) if edge.size() == 2 else -1
		check.call(from_layer >= 0 and from_layer < to_layer, "A07-forward-edge",
			"edge=%s from_layer=%d to_layer=%d" % [edge, from_layer, to_layer])


static func _check_assembly_diagnostics(check: Callable) -> void:
	var model: GmgfAssemblyModel = GmgfAssemblyModel.new()
	var alpha: GmgfModule = _module("test.alpha")
	var beta: GmgfModule = _module("test.beta")
	alpha.provides = ["test.shared", "test.shared"]
	beta.provides = ["test.shared"]
	var profile: GmgfProfile = _profile([beta, alpha])
	var assembly: Dictionary = model.assemble(profile)
	check.call(assembly["services"] == {"test.shared": ["test.alpha", "test.beta"]},
		"A03-shared-service-providers", "services=%s" % assembly["services"])
	check.call(assembly["duplicate_services"] == ["test.shared"] and assembly["ok"],
		"A03-duplicate-service", "duplicates=%s plan_ok=%s" % [assembly["duplicate_services"], assembly["ok"]])
	var consumer: GmgfModule = _module("test.consumer", ["test.shared"])
	profile.modules.append(consumer)
	assembly = model.assemble(profile)
	var codes: Array[StringName] = _codes(assembly["errors"])
	check.call(not assembly["ok"] and codes == [GmgfDiagnostic.AMBIGUOUS_SERVICE]
		and assembly["missing_requires"].is_empty(), "A03-required-ambiguous-service",
		"ok=%s errors=%s missing=%s" % [assembly["ok"], codes, assembly["missing_requires"]])

	consumer.requires = ["test.absent"]
	assembly = model.assemble(profile)
	codes = _codes(assembly["errors"])
	check.call(not assembly["ok"] and assembly["ordered"].is_empty() and codes == [GmgfDiagnostic.UNKNOWN_ID]
		and assembly["missing_requires"] == [{"module": "test.consumer", "needs": "test.absent"}],
		"A04-missing-requirement", "ok=%s ordered=%s errors=%s missing=%s" %
		[assembly["ok"], assembly["ordered"], codes, assembly["missing_requires"]])

	consumer.requires = []
	consumer.required_capabilities = ["test.required"]
	consumer.optional_capabilities = ["test.optional"]
	alpha.provided_capabilities = ["test.required"]
	profile.overrides = {"test.alpha": false}
	assembly = model.assemble(profile)
	var gaps: Array[String] = _describe(assembly["capability_gaps"])
	check.call(not assembly["ok"] and _codes(assembly["capability_gaps"]) == [GmgfDiagnostic.MISSING_REQUIRED_CAPABILITY]
		and gaps[0].contains("test.consumer") and gaps[0].contains("test.required"),
		"A05-required-capability-gap", "ok=%s gaps=%s" % [assembly["ok"], gaps])
	var warnings: Array[String] = _describe(assembly["warnings"])
	check.call(_codes(assembly["warnings"]) == [GmgfDiagnostic.MISSING_OPTIONAL_CAPABILITY]
		and warnings[0].contains("test.optional"),
		"A05-optional-capability-warning", "warnings=%s" % [warnings])
	profile.overrides.clear()
	assembly = model.assemble(profile)
	check.call(assembly["ok"] and assembly["capability_gaps"].is_empty(), "A05-capability-satisfied",
		"ok=%s gaps=%s warnings=%s" % [assembly["ok"], _describe(assembly["capability_gaps"]), _describe(assembly["warnings"])])


static func _check_cycles(check: Callable) -> void:
	var model: GmgfDependencyGraphModel = GmgfDependencyGraphModel.new()
	var a: GmgfModule = _module("test.a", ["test.b"])
	var b: GmgfModule = _module("test.b", ["test.a"])
	var profile: GmgfProfile = _profile([b, a])
	var graph: Dictionary = model.build(profile)
	var path: Array[String] = model.cycle_path()
	check.call(model.has_cycle() and path.has(a.id) and path.has(b.id) and path.front() == path.back()
		and graph["cycles"] == [path], "A08-two-node-cycle",
		"has_cycle=%s path=%s cycles=%s" % [model.has_cycle(), path, graph["cycles"]])
	var codes: Array[StringName] = _codes(graph["errors"])
	check.call(codes == [GmgfDiagnostic.CYCLE] and graph["layers"].is_empty(),
		"A08-cycle-plan-error", "errors=%s layers=%s" % [codes, graph["layers"]])
	path.clear()
	check.call(model.has_cycle() and not model.cycle_path().is_empty(),
		"A08-cycle-path-copy", "caller_path=%s model_path=%s" % [path, model.cycle_path()])
	a.requires = ["test.a"]
	graph = model.build(_profile([a]))
	check.call(model.has_cycle() and model.cycle_path() == [a.id, a.id] and graph["edges"] == [[a.id, a.id]],
		"A09-self-cycle", "has_cycle=%s path=%s edges=%s" % [model.has_cycle(), model.cycle_path(), graph["edges"]])

	# 预检先拒绝必需项缺失，图仍能沿已解析的边显示环。
	a.requires = ["test.b", "test.absent"]
	b.requires = ["test.c"]
	var c: GmgfModule = _module("test.c", ["test.a"])
	graph = model.build(_profile([c, a, b]))
	codes = _codes(graph["errors"])
	check.call(codes == [GmgfDiagnostic.UNKNOWN_ID] and model.cycle_path() == [a.id, c.id, b.id, a.id],
		"A08-cycle-with-unresolved-requirement", "errors=%s path=%s edges=%s" %
		[codes, model.cycle_path(), graph["edges"]])
	var good: Dictionary = model.build(_profile([_module("test.clear")]))
	check.call(not model.has_cycle() and model.cycle_path().is_empty() and good["cycles"].is_empty(),
		"A10-cycle-state-reset", "has_cycle=%s path=%s cycles=%s" %
		[model.has_cycle(), model.cycle_path(), good["cycles"]])


static func _check_disabled_and_orphan(check: Callable) -> void:
	var standalone: GmgfModule = _module("test.standalone")
	var provider: GmgfModule = _module("test.provider")
	provider.enabled = false
	provider.provides = ["test.alias"]
	var consumer: GmgfModule = _module("test.consumer", ["test.provider", "test.alias"])
	var disabled: GmgfModule = _module("test.disabled", ["test.standalone", "test.absent"])
	disabled.provides = ["test.alias"]
	var profile: GmgfProfile = _profile([standalone, disabled, consumer, provider])
	profile.overrides = {&"test.disabled": false, &"test.provider": true}
	var model: GmgfDependencyGraphModel = GmgfDependencyGraphModel.new()
	var graph: Dictionary = model.build(profile)
	var nodes: Dictionary = {}
	for node: Dictionary in graph["nodes"]:
		nodes[node["id"]] = node
	var orphan: Dictionary = nodes.get(standalone.id, {})
	check.call(orphan.get("orphan") == true and orphan.get("layer") == 0,
		"A11-orphan-node", "node=%s edges=%s" % [orphan, graph["edges"]])
	var disabled_node: Dictionary = nodes.get(disabled.id, {})
	check.call(disabled_node.get("enabled") == false and disabled_node.get("layer") == -1
		and graph["layers"] == [[provider.id, standalone.id], [consumer.id]],
		"A12-disabled-node-excluded", "node=%s layers=%s" % [disabled_node, graph["layers"]])
	check.call(graph["edges"] == [[provider.id, consumer.id]] and graph["errors"].is_empty()
		and nodes.get(provider.id, {}).get("orphan") == false,
		"A12-enabled-provider-edge", "edges=%s provider=%s errors=%s" %
		[graph["edges"], nodes.get(provider.id, {}), _describe(graph["errors"])])
	var assembly: Dictionary = GmgfAssemblyModel.new().assemble(profile)
	check.call(assembly["services"] == {"test.alias": [provider.id]} and assembly["duplicate_services"].is_empty(),
		"A12-disabled-service-excluded", "services=%s duplicates=%s" % [assembly["services"], assembly["duplicate_services"]])

	disabled.provides = [provider.id]
	profile.overrides = {provider.id: false}
	profile.modules = [provider, _module("test.consumer", [provider.id]), disabled]
	disabled.requires = []
	assembly = GmgfAssemblyModel.new().assemble(profile)
	graph = model.build(profile)
	check.call(assembly["services"] == {provider.id: [disabled.id]}
		and assembly["missing_requires"] == [{"module": consumer.id, "needs": provider.id}]
		and graph["edges"].is_empty() and _codes(graph["errors"]) == [GmgfDiagnostic.MISSING_DEP],
		"A12-disabled-id-precedes-service", "services=%s missing=%s edges=%s errors=%s" %
		[assembly["services"], assembly["missing_requires"], graph["edges"], _describe(graph["errors"])])


static func _check_bad_profile(check: Callable) -> void:
	var model: GmgfDependencyGraphModel = GmgfDependencyGraphModel.new()
	var profile: GmgfProfile = _profile([_module("test.valid")])
	profile.overrides = {"test.valid": "no"}
	var graph: Dictionary = model.build(profile)
	check.call(_codes(graph["errors"]) == [GmgfDiagnostic.INVALID_PROFILE] and graph["layers"].is_empty()
		and graph["nodes"].size() == 1 and graph["cycles"].is_empty(),
		"A13-invalid-profile-errors", "errors=%s nodes=%s layers=%s cycles=%s" %
		[_describe(graph["errors"]), graph["nodes"], graph["layers"], graph["cycles"]])
	graph = model.build(null)
	check.call(_codes(graph["errors"]) == [GmgfDiagnostic.INVALID_PROFILE] and graph["nodes"].is_empty()
		and graph["edges"].is_empty() and not model.has_cycle(),
		"A13-null-profile-errors", "errors=%s nodes=%s edges=%s has_cycle=%s" %
		[_describe(graph["errors"]), graph["nodes"], graph["edges"], model.has_cycle()])
	graph = model.build(_profile([_module("test.valid"), null, _module("test.valid")]))
	check.call(_codes(graph["errors"]) == [GmgfDiagnostic.INVALID_MANIFEST, GmgfDiagnostic.DUP_ID]
		and graph["nodes"].size() == 1 and graph["layers"].is_empty(),
		"A13-invalid-manifest-errors", "errors=%s nodes=%s layers=%s" %
		[_describe(graph["errors"]), graph["nodes"], graph["layers"]])


static func _check_source(check: Callable) -> void:
	var forbidden: PackedStringArray = Engine.get_singleton_list()
	forbidden.append_array(["Engine", "EditorPlugin", "EditorInterface", "get_tree", "SceneTree"])
	var pattern: RegEx = RegEx.create_from_string("res://|\\b(?:%s)\\b" % "|".join(forbidden))
	var sample: String = 'extends EditorPlugin\nEngine.get_singleton("Input")\nget_tree()\nconst PATH = "res://forbidden"'
	var matches: Array[String] = _source_matches(pattern, sample)
	check.call(matches == ["EditorPlugin", "Engine", "Input", "get_tree", "res://"],
		"A15-source-positive-control", "matches=%s" % [matches])
	for path: String in MODEL_PATHS:
		var source: String = FileAccess.get_file_as_string(path)
		matches = _source_matches(pattern, source)
		check.call(not source.is_empty() and matches.is_empty(), "A15-source-boundaries",
			"path=%s bytes=%d forbidden_matches=%s" % [path, source.to_utf8_buffer().size(), matches])


static func _module(id: String, requires: PackedStringArray = []) -> GmgfModule:
	var module: GmgfModule = GmgfModule.new()
	module.id = id
	module.requires = requires
	return module


static func _profile(modules: Array[GmgfModule]) -> GmgfProfile:
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = modules
	return profile


static func _codes(diagnostics: Array[GmgfDiagnostic]) -> Array[StringName]:
	var codes: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		codes.append(diagnostic.code)
	return codes


static func _describe(diagnostics: Array[GmgfDiagnostic]) -> Array[String]:
	var descriptions: Array[String] = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		descriptions.append("%s %s %s" % [diagnostic.code, diagnostic.subject, diagnostic.message])
	return descriptions


static func _source_matches(pattern: RegEx, source: String) -> Array[String]:
	var matches: Array[String] = []
	for match_result: RegExMatch in pattern.search_all(source):
		matches.append(match_result.get_string())
	return matches
