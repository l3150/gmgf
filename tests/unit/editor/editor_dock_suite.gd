extends RefCounted

const EDITOR: String = "res://addons/gmgf/editor/"
const PLUGIN: String = "res://addons/gmgf/plugin.gd"
const EVIDENCE: String = "res://docs/evidence/editor/"
const DOCKS: Array[String] = [
	"module_catalog", "module_install", "assembly", "profile_config",
	"dependency_graph", "event_feed", "fsm_feed", "data_check",
]
const METRICS: Array[String] = [
	"Modules", "Installed", "Ordered modules", "Overrides",
	"Edges", "Events", "Transitions", "Problems",
]


static func run(record: Callable) -> void:
	_check_refresh(record)
	_check_source(record)
	_check_import(record)
	_check_capture(record)


static func _check_refresh(record: Callable) -> void:
	var profile: GmgfProfile = GmgfProfile.new()
	var editor: GmgfProfileEditorModel = GmgfProfileEditorModel.new()
	_add_module(profile, editor, "fixture.source")
	_add_module(profile, editor, "fixture.consumer", ["fixture.source"])
	var catalog: GmgfModuleCatalogModel = GmgfModuleCatalogModel.new()
	var events: GmgfEventFeedModel = GmgfEventFeedModel.new()
	events.record(&"before", &"fixture", 100)
	var fsm: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	machine.add_state(&"idle", GmgfState.new())
	machine.add_state(&"ready", GmgfState.new())
	machine.add_transition(GmgfTransition.create(&"idle", &"ready", &"advance"))
	machine.start(&"idle")
	fsm.attach(&"Fixture", machine)
	fsm.poll()

	var validation_dir: String = "res://examples/editor_preview/validation"
	var catalog_before: Dictionary = catalog.scan("")
	var plan_before: Dictionary = GmgfAssemblyModel.new().assemble(profile)
	var graph_before: Dictionary = GmgfDependencyGraphModel.new().build(profile)
	var data_before: Dictionary = GmgfDataCheckModel.new().check_dir(validation_dir)
	var before_models: Array = [catalog_before, editor, plan_before, editor, graph_before, events, fsm, data_before]
	var before_values: Array = [
		catalog_before["modules"].size(), editor.module_ids().size(), plan_before["ordered"].size(),
		editor.overrides().size(), graph_before["edges"].size(), events.snapshot()["total"],
		fsm.transitions().size(), data_before["problem_count"],
	]
	var docks: Array[Control] = []
	var before_text: Array[String] = []
	for index: int in DOCKS.size():
		var script: GDScript = load(EDITOR + DOCKS[index] + "_dock.gd")
		var dock: Control = script.new() if script != null and script.can_instantiate() else null
		docks.append(dock)
		var children: int = dock.get_child_count() if dock != null else 0
		record.call(children >= 3, "F058-A01-%s children=%d" % [DOCKS[index], children])
		before_text.append(_refresh(dock, before_models[index]))
		_check_metric(record, "A02", index, before_text[index], before_values[index])

	_add_module(profile, editor, "fixture.report", ["fixture.consumer"])
	editor.set_override("fixture.report", true)
	profile.overrides = editor.overrides()
	events.record(&"after", &"fixture", 200)
	machine.request(&"advance")
	machine.flush()
	fsm.poll()
	var fields: GmgfSchema = GmgfSchema.new().field("limit", TYPE_INT, true)
	var schema: GmgfSchema = GmgfSchema.new().field("value", TYPE_DICTIONARY, true, {"element_schema": fields})
	var catalog_after: Dictionary = catalog.scan(ProjectSettings.globalize_path("res://"))
	var plan_after: Dictionary = GmgfAssemblyModel.new().assemble(profile)
	var graph_after: Dictionary = GmgfDependencyGraphModel.new().build(profile)
	var data_after: Dictionary = GmgfDataCheckModel.new({"sample.json": schema}).check_dir(validation_dir)
	var after_models: Array = [catalog_after, editor, plan_after, editor, graph_after, events, fsm, data_after]
	var after_values: Array = [
		catalog_after["modules"].size(), editor.module_ids().size(), plan_after["ordered"].size(),
		editor.overrides().size(), graph_after["edges"].size(), events.snapshot()["total"],
		fsm.transitions().size(), data_after["problem_count"],
	]
	for index: int in DOCKS.size():
		var after_text: String = _refresh(docks[index], after_models[index])
		_check_metric(record, "A03-model", index, after_text, after_values[index])
		record.call(before_values[index] != after_values[index] and before_text[index] != after_text,
			"F058-A03-%s values=%s→%s before=%s after=%s" % [
				DOCKS[index], before_values[index], after_values[index],
				JSON.stringify(before_text[index]), JSON.stringify(after_text)])
		if docks[index] != null:
			docks[index].free()


static func _add_module(profile: GmgfProfile, editor: GmgfProfileEditorModel, id: String,
		dependencies: PackedStringArray = []) -> void:
	var module: GmgfModule = GmgfModule.new()
	module.id = id
	module.version = "0.1.0"
	module.requires = dependencies
	profile.modules.append(module)
	editor.install_module(module)


static func _refresh(dock: Control, model: Variant) -> String:
	if dock == null:
		return ""
	dock.refresh(model)
	var lines: PackedStringArray = []
	for child: Node in dock.get_children():
		if child is Label:
			lines.append(child.text)
	return "\n".join(lines)


static func _check_metric(record: Callable, criterion: String, index: int, label_text: String, value: int) -> void:
	var metric: String = "%s: %d" % [METRICS[index], value]
	record.call(metric in label_text.split("\n"), "F058-%s-%s from_model=%s labels=%s" % [
		criterion, DOCKS[index], metric, JSON.stringify(label_text)])


static func _check_source(record: Callable) -> void:
	var non_code: RegEx = RegEx.create_from_string(
		r'''(?s:""".*?"""|\x27\x27\x27.*?\x27\x27\x27)|"(?:\\.|[^"\\])*"|\x27(?:\\.|[^\x27\\])*\x27|#[^\r\n]*''')
	var numbers: RegEx = RegEx.create_from_string(
		"(?<!\\w)(?:0[xX][\\da-fA-F_]+|0[bB][01_]+|(?:\\d[\\d_]*(?:\\.[\\d_]*)?|\\.[\\d_]+)(?:[eE][+-]?[\\d_]+)?)(?!\\w)")
	var arithmetic: RegEx = RegEx.create_from_string("[+*/]|-(?!>)|(?<!\" )%")
	var forbidden: RegEx = RegEx.create_from_string(
		"\\b(?:EditorInterface|EditorPlugin|FileAccess|DirAccess|ResourceLoader|ResourceSaver|SceneTree|get_tree|load)\\b")
	var fixture: String = 'var count = 0 + 1 + 23 - .5 + 0xB + 0b10 + 1e3\nvar comment = "88 is text" # 99\n'
	var fixture_code: String = non_code.sub(fixture, '\"\"', true)
	var illegal: Array[String] = _matches(numbers, fixture_code).filter(func(value: String) -> bool:
		return value != "0" and value != "1")
	record.call(illegal == ["23", ".5", "0xB", "0b10", "1e3"], "F058-A04-numbers-positive actual=%s" % [illegal])
	var operators: Array[String] = _matches(arithmetic, fixture_code)
	record.call(operators == ["+", "+", "-", "+", "+", "+"], "F058-A04-arithmetic-positive actual=%s" % [operators])
	var apis: Array[String] = _matches(forbidden, "EditorInterface EditorPlugin FileAccess ResourceLoader load")
	record.call(apis == ["EditorInterface", "EditorPlugin", "FileAccess", "ResourceLoader", "load"],
		"F058-A05-api-positive actual=%s" % [apis])

	var sources: Array[String] = ["dock_view.gd"]
	for dock: String in DOCKS:
		sources.append(dock + "_dock.gd")
	for filename: String in sources:
		var source: String = FileAccess.get_file_as_string(EDITOR + filename)
		var code: String = non_code.sub(source, '\"\"', true)
		var unexpected: Array[String] = _matches(numbers, code).filter(func(value: String) -> bool:
			return value != "0" and value != "1")
		var operations: Array[String] = _matches(arithmetic, code)
		var accesses: Array[String] = _matches(forbidden, source)
		record.call(not code.is_empty() and unexpected.is_empty() and operations.is_empty(),
			"F058-A04-dock-numbers filename=%s chars=%d numbers=%s arithmetic=%s" % [
				filename, code.length(), unexpected, operations])
		record.call(not source.is_empty() and accesses.is_empty(),
			"F058-A05-dock-boundaries filename=%s chars=%d matches=%s" % [filename, source.length(), accesses])

	var plugin: GDScript = load(PLUGIN)
	var base_type: StringName = plugin.get_instance_base_type() if plugin != null else &""
	var loadable: bool = plugin != null and plugin.can_instantiate()
	record.call(loadable and base_type == &"EditorPlugin",
		"F058-A06-plugin-type loadable=%s base=%s" % [loadable, base_type])
	var entry: String = FileAccess.get_file_as_string(PLUGIN).trim_suffix("\n")
	var registrations: int = _matches(RegEx.create_from_string("\\badd_control_to_dock\\s*\\("), entry).size()
	var lines: int = entry.split("\n").size()
	record.call(registrations == DOCKS.size(), "F058-A07-plugin-registrations actual=%d" % registrations)
	record.call(not entry.is_empty() and lines <= 40, "F058-A08-plugin-lines actual=%d" % lines)


static func _check_import(record: Callable) -> void:
	var engine: String = OS.get_executable_path()
	if OS.get_name() == "Windows":
		var console: String = engine.get_basename() + "_console.exe"
		if FileAccess.file_exists(console):
			engine = console
	var output: Array = []
	var result: int = OS.execute(engine, [
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "--editor", "--import",
	], output, true)
	var log: String = String(output.front()) if not output.is_empty() else ""
	var errors: RegEx = RegEx.create_from_string("(?im)^.*SCRIPT ERROR.*$")
	var control: Array[String] = _matches(errors, "Godot Engine\nSCRIPT ERROR: intentional fixture\nDone")
	record.call(control == ["SCRIPT ERROR: intentional fixture"], "F058-A09-import-scan-positive lines=%s" % [control])
	var error_lines: Array[String] = _matches(errors, log)
	var scanned: bool = log.contains("first_scan_filesystem")
	record.call(result == 0 and scanned and error_lines.is_empty(),
		"F058-A09-import-scan exit=%d first_scan_filesystem=%s error_lines=%s" % [result, scanned, error_lines])


static func _check_capture(record: Callable) -> void:
	var names: Array[String] = ["baseline.png", "assembly.png", "validation.png"]
	var notes: String = FileAccess.get_file_as_string(EVIDENCE + "README.md")
	var script: String = FileAccess.get_file_as_string("res://tools/capture_editor.sh")
	var arguments: Array[String] = _matches(RegEx.create_from_string("--rendering-driver opengl3|--headless"), script)
	var window: Array[String] = _matches(RegEx.create_from_string("EDITOR_WINDOW display=\\w+ driver=opengl3"), notes)
	var completed: Array[String] = _matches(RegEx.create_from_string("EDITOR_CAPTURE exit=0"), notes)
	var saved: Array[String] = _matches(RegEx.create_from_string("EDITOR_CAPTURE saved=\\w+\\.png"), notes)
	var expected: Array[String] = []
	for filename: String in names:
		expected.append("EDITOR_CAPTURE saved=" + filename)
	record.call(arguments == ["--rendering-driver opengl3"] and window.size() == 1
			and not window.front().contains("Headless") and completed.size() == 1 and saved == expected,
		"F058-A10-window-capture args=%s window=%s exit=%s saved=%s" % [arguments, window, completed, saved])
	var hashes: Dictionary = {}
	for filename: String in names:
		var path: String = ProjectSettings.globalize_path(EVIDENCE + filename)
		var frame: Image = Image.load_from_file(path)
		var size: Vector2i = frame.get_size() if frame != null else Vector2i.ZERO
		var hash: String = FileAccess.get_sha256(path)
		var varied: bool = frame != null and not frame.is_empty() and _has_pixel_variation(frame)
		record.call(size.x > 100 and size.y > 100 and not hash.is_empty() and varied,
			"F058-A11-image file=%s size=%s sha256=%s non_solid=%s" % [filename, size, hash, varied])
		hashes[hash] = filename
	record.call(hashes.size() == names.size(), "F058-A11-distinct-hashes actual=%s" % [hashes])
	var headings: Array[String] = [
		"Module Browser", "Module Install", "Project Assembly", "Profile Config",
		"Dependency Graph", "Event Monitor", "State Machine Monitor", "Data Validation",
	]
	var observed: Array[String] = []
	for heading: String in headings:
		if notes.contains(heading):
			observed.append(heading)
	var review: bool = notes.contains("看图核对")
	record.call(review and observed == headings, "F058-A12-image-review section=%s headings=%s" % [review, observed])


static func _has_pixel_variation(frame: Image) -> bool:
	var first: Color = frame.get_pixel(0, 0)
	for y: int in frame.get_height():
		for x: int in frame.get_width():
			if frame.get_pixel(x, y) != first:
				return true
	return false


static func _matches(pattern: RegEx, source: String) -> Array[String]:
	var matches: Array[String] = []
	for result: RegExMatch in pattern.search_all(source):
		matches.append(result.get_string())
	return matches
