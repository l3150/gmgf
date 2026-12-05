extends RefCounted

const EDITOR: String = "res://addons/gmgf/editor/"
const DEFAULTS: String = "docs/04-modules/editor_defaults.cfg"
const PLACEHOLDER: String = "Awaiting model data"
const DOCKS: Array[String] = [
	"module_catalog", "module_install", "assembly", "profile_config",
	"dependency_graph", "event_feed", "fsm_feed", "data_check",
]
const KEYS: Array[String] = ["assembly", "catalog", "config", "data", "events", "fsm", "graph", "install"]


static func run(record: Callable) -> void:
	var root: String = ProjectSettings.globalize_path("res://")
	var temp: String = OS.get_temp_dir().path_join("gmgf-f059-%s" % OS.get_process_id())
	var result: Error = DirAccess.make_dir_recursive_absolute(temp)
	_expect(record, "fixture-directory", result, OK)
	if result != OK:
		return
	var path: String = temp.path_join("profile.tres")
	var sample: String = temp.path_join("sample.json")
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [_module("fixture.consumer", ["fixture.source"]), _module("fixture.source")]
	_expect(record, "fixture-profile", ResourceSaver.save(profile, path), OK)
	_check_reports(record, root, temp, path, sample, profile)
	_check_docks(record, root)
	_check_source(record)
	for file: String in [sample, path, temp]:
		_expect(record, "fixture-cleanup", [file.get_file(), DirAccess.remove_absolute(file)], [file.get_file(), OK])


static func _check_reports(record: Callable, root: String, temp: String, path: String,
		sample: String, profile: GmgfProfile) -> void:
	var feed: GmgfPanelFeed = GmgfPanelFeed.new(root, path, temp, DEFAULTS)
	_expect(record, "fixture-bad-json", _write(sample, "{\n  \"count\": invalid\n}\n"), OK)
	var first: Dictionary = feed.refresh()
	var sections: Dictionary = feed.section()
	var keys: Array = sections.keys()
	keys.sort()
	_expect(record, "A01-section-keys", keys, KEYS)
	_expect(record, "A02-topological-order", [sections["assembly"]["ok"], sections["assembly"]["ordered"]],
		[true, GmgfDependency.plan(profile).ordered])
	_expect(record, "A02-configured-inputs", [sections["install"]["modules"], sections["data"]["files"][0]["path"]],
		[["fixture.consumer", "fixture.source"], sample])

	var missing_path: String = temp.path_join("missing.tres")
	var missing: GmgfPanelFeed = GmgfPanelFeed.new(root, missing_path, temp)
	var unavailable: Dictionary = missing.refresh()
	var problems: Array = unavailable["problems"]
	record.call(not problems.is_empty() and str(problems).contains(missing_path)
			and unavailable["sections"]["catalog"]["ok"],
		"F059-A03-missing-profile problems=%s catalog_ok=%s" % [problems, unavailable["sections"]["catalog"]["ok"]])
	_expect(record, "A18-missing-refresh-repeat", missing.refresh(), unavailable)
	var missing_docks: Array[Control] = _new_docks()
	missing.push_to(missing_docks)
	for index: int in range(1, 5):
		var details: String = _label(missing_docks[index], "Details")
		record.call(details.begins_with("Profile: not loaded\n") and details.contains(missing_path),
			"F059-A03-missing-%s details=%s" % [DOCKS[index], JSON.stringify(details)])
	_free_docks(missing_docks)

	var fallback: GmgfPanelFeed = GmgfPanelFeed.new(root, missing_path, temp.path_join("missing-data"), DEFAULTS)
	var recovered: Dictionary = fallback.refresh()
	var default_inputs: Dictionary = GmgfPanelFeed.new(root, "", "", DEFAULTS).refresh()["sections"]
	_expect(record, "A03-profile-fallback", recovered["sections"]["install"], default_inputs["install"])
	_expect(record, "A17-directory-fallback", recovered["sections"]["data"], default_inputs["data"])

	var bad: Dictionary = sections["data"]
	var line_pattern: RegEx = RegEx.create_from_string("^Line [1-9][0-9]*:")
	var located: bool = false
	for problem: Dictionary in bad["problems"]:
		located = located or (problem["line"] == 2 and line_pattern.search(problem["message"]) != null
			and problem["message"].begins_with("Line 2:"))
	record.call(not bad["ok"] and bad["problem_count"] >= 1 and located,
		"F059-A17-invalid-json problems=%s" % [bad["problems"]])
	var again: Dictionary = feed.refresh()
	record.call(again == first, "F059-A18-refresh-repeat equal=%s sections=%s problems=%s" % [
		again == first, keys, again["sections"]["data"]["problems"]])
	_expect(record, "fixture-valid-json", _write(sample, "{\n  \"count\": 3\n}\n"), OK)
	var good: Dictionary = feed.refresh()["sections"]["data"]
	_expect(record, "A17-valid-json", [good["ok"], good["problem_count"], good["problems"], good["files"].size()],
		[true, 0, [], 1])


static func _check_docks(record: Callable, root: String) -> void:
	var feed: GmgfPanelFeed = GmgfPanelFeed.new(root, "", "", DEFAULTS)
	var docks: Array[Control] = _new_docks()
	var empty: Array[Control] = []
	_expect(record, "A07-empty-docks", feed.push_to(empty), 0)
	_expect(record, "A04-docks-refreshed", feed.push_to(docks), DOCKS.size())
	var first: Array[String] = []
	for index: int in DOCKS.size():
		var summary: String = _label(docks[index], "Summary")
		var details: String = _label(docks[index], "Details")
		first.append(summary + "\n" + details)
		record.call(not summary.is_empty() and summary != PLACEHOLDER,
			"F059-A04-%s heading=%s summary=%s details=%s" % [DOCKS[index],
				_label(docks[index], "Heading"), JSON.stringify(summary), JSON.stringify(details)])
	var sections: Dictionary = feed.section()
	_expect(record, "A05-module-count", _metric(first.front(), "Modules"), sections["catalog"]["modules"].size())
	var refreshed: int = feed.push_to(docks)
	var repeated: Array[String] = []
	for index: int in DOCKS.size():
		repeated.append(_label(docks[index], "Summary") + "\n" + _label(docks[index], "Details"))
		_expect(record, "A06-repeat-" + DOCKS[index], repeated[index], first[index])
	_expect(record, "A06-repeat-count", refreshed, DOCKS.size())

	var prefix_docks: Array[Control] = _new_docks()
	var prefix: Array[Control] = prefix_docks.slice(0, 3)
	_expect(record, "A08-prefix-count", feed.push_to(prefix), prefix.size())
	for index: int in DOCKS.size():
		var expected: String = first[index].get_slice("\n", 0) if index < prefix.size() else PLACEHOLDER
		_expect(record, "A08-prefix-" + DOCKS[index], _label(prefix_docks[index], "Summary").get_slice("\n", 0), expected)
	_free_docks(prefix_docks)

	docks.front().refresh({"modules": [{"id": "one"}, {"id": "two"}, {"id": "three"}],
		"doc_only": [], "dir_only": [], "problems": ["fixture diagnostic"], "ok": false})
	_expect(record, "A09-fake-module-count", _metric(_label(docks.front(), "Summary"), "Modules"), 3)
	_expect(record, "A09-fake-problem-count", _metric(_label(docks.front(), "Details"), "Diagnostics"), 1)
	_free_docks(docks)


static func _check_source(record: Callable) -> void:
	var panel_tokens: RegEx = RegEx.create_from_string(
		"\\b(?:FileAccess|DirAccess|ResourceLoader|ResourceSaver|load)\\b")
	var model_tokens: RegEx = RegEx.create_from_string("res://|EditorPlugin|EditorInterface|get_tree|SceneTree")
	var plugin_tokens: RegEx = RegEx.create_from_string("FileAccess|JSON|GmgfDependency|\\bplan\\s*\\(")
	_expect(record, "A10-panel-reader-positive", _matches(panel_tokens, 'func read():\n\tFileAccess.open("local.txt", 1)'),
		["FileAccess"])
	_expect(record, "A11-model-path-positive", _matches(model_tokens, 'const BAD = "res://local.txt"'), ["res://"])
	var model: String = FileAccess.get_file_as_string(EDITOR + "panel_feed.gd")
	var plugin: String = FileAccess.get_file_as_string("res://addons/gmgf/plugin.gd").trim_suffix("\n")
	_expect(record, "A12-model-boundary", [not model.is_empty(), _matches(model_tokens, model)], [true, []])
	_expect(record, "A13-plugin-boundary", [not plugin.is_empty(), _matches(plugin_tokens, plugin)], [true, []])
	var registrations: int = _matches(RegEx.create_from_string("\\badd_control_to_dock\\s*\\("), plugin).size()
	var lines: int = plugin.split("\n").size()
	record.call(lines <= 40 and registrations == DOCKS.size(),
		"F059-A14-plugin-shape lines=%d registrations=%d" % [lines, registrations])
	_expect(record, "A15-plugin-wiring", [plugin.contains("panel_feed"), plugin.contains(".push_to(_docks)"),
		plugin.contains(".filesystem_changed.connect(_refresh_panels)"),
		plugin.contains(".filesystem_changed.disconnect(_refresh_panels)")], [true, true, true, true])
	for name: String in DOCKS:
		var path: String = EDITOR + name + "_dock.gd"
		var source: String = FileAccess.get_file_as_string(path)
		_expect(record, "A10-panel-boundary-" + name, [not source.is_empty(), _matches(panel_tokens, source)], [true, []])
		var script: GDScript = load(path)
		var arguments: Array[int] = []
		for method: Dictionary in script.get_script_method_list():
			if method["name"] == &"refresh":
				arguments.append(method["args"].size())
		_expect(record, "A16-refresh-arity-" + name, arguments, [1])


static func _new_docks() -> Array[Control]:
	var docks: Array[Control] = []
	for name: String in DOCKS:
		var script: GDScript = load(EDITOR + name + "_dock.gd")
		docks.append(script.new())
	return docks


static func _free_docks(docks: Array[Control]) -> void:
	for dock: Control in docks:
		dock.free()


static func _module(id: String, needs: PackedStringArray = []) -> GmgfModule:
	var module: GmgfModule = GmgfModule.new()
	module.id = id
	module.version = "1.0.0"
	module.requires = needs
	return module


static func _label(dock: Control, name: String) -> String:
	var label: Label = dock.get_node(name)
	return label.text


static func _metric(text: String, name: String) -> int:
	var match_result: RegExMatch = RegEx.create_from_string("(?m)^%s: ([0-9]+)$" % name).search(text)
	return int(match_result.get_string(1)) if match_result != null else -1


static func _matches(regex: RegEx, source: String) -> Array[String]:
	var matches: Array[String] = []
	for match_result: RegExMatch in regex.search_all(source):
		matches.append(match_result.get_string())
	return matches


static func _write(path: String, source: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(source)
	var result: Error = file.get_error()
	file.close()
	return result


static func _expect(record: Callable, id: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "F059-%s actual=%s expected=%s" % [id, JSON.stringify(actual), JSON.stringify(expected)])
