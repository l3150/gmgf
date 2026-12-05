extends RefCounted

const EDITOR: String = "res://addons/gmgf/editor/"
const DOCKS: Array[String] = [
	"module_catalog", "module_install", "assembly", "profile_config",
	"dependency_graph", "event_feed", "fsm_feed", "data_check",
]
const PLACEHOLDER: String = "Awaiting model data"
const RUNTIME_READS: int = 20


static func run(record: Callable) -> void:
	var fixture: DirAccess = DirAccess.create_temp("gmgf-f060-fixture")
	_expect(record, "fixture-directory", fixture != null, true)
	if fixture == null:
		return
	var root: String = ProjectSettings.globalize_path("res://")
	var directory: String = fixture.get_current_dir()
	var path_a: String = directory.path_join("a.tres")
	var path_b: String = directory.path_join("b.tres")
	var saved_a: Error = _save_profile(path_a, 1)
	var saved_b: Error = _save_profile(path_b, 3)
	_expect(record, "fixture-profiles", [saved_a, saved_b], [OK, OK])
	if saved_a != OK or saved_b != OK:
		return
	_check_cache(record, root, directory, path_a, path_b)
	_check_readers(record, root, directory, path_a)
	_check_docks(record, root, directory, path_a)
	_check_source(record)
	fixture = null
	_expect(record, "fixture-removed", DirAccess.dir_exists_absolute(directory), false)


static func _check_cache(record: Callable, root: String, directory: String, path_a: String, path_b: String) -> void:
	var calls: Array[String] = []
	var feed: GmgfPanelFeed = GmgfPanelFeed.new(root, path_a, directory)
	feed.runtime_reader = func(path: String) -> Dictionary:
		calls.append(path.get_file())
		return GmgfPanelFeed._read_declarations(path)
	var first: Dictionary = feed.refresh()
	var reads_after_first: int = feed.read_count()
	var second: Dictionary = feed.refresh()
	_expect(record, "A01-unchanged-profile", {"reads": [reads_after_first, feed.read_count()], "calls": calls},
		{"reads": [1, 1], "calls": ["a.tres"]})
	record.call(first == second, "F060-A09-deep-equality equal=%s sections=%s problems=%s" % [
		first == second, second["sections"].keys(), second["problems"]])

	var size_before: int = FileAccess.get_size(path_a)
	var rewritten: Error = _save_profile(path_a, 2)
	var size_after: int = FileAccess.get_size(path_a)
	var changed: Dictionary = feed.refresh()
	var changed_count: int = _ordered_count(changed)
	record.call(rewritten == OK and size_before > 0 and size_after > size_before
			and feed.read_count() == 2 and calls == ["a.tres", "a.tres"] and changed_count == 2,
		"F060-A02-profile-rewrite write=%d sizes=%s reads=%d calls=%s modules=%d" % [
			rewritten, [size_before, size_after], feed.read_count(), calls, changed_count])

	calls.clear()
	var switched: GmgfPanelFeed = GmgfPanelFeed.new(root, path_a, directory)
	switched.runtime_reader = feed.runtime_reader
	var a_count: int = _ordered_count(switched.refresh())
	switched.set_paths(path_b, directory)
	var b_count: int = _ordered_count(switched.refresh())
	_expect(record, "A03-path-switch", {"reads": switched.read_count(), "calls": calls, "modules": [a_count, b_count]},
		{"reads": 2, "calls": ["a.tres", "b.tres"], "modules": [2, 3]})
	switched.set_paths(path_a, directory)
	var a_again: int = _ordered_count(switched.refresh())
	_expect(record, "A04-alternating-paths", {"reads": switched.read_count(), "calls": calls, "modules": a_again},
		{"reads": 3, "calls": ["a.tres", "b.tres", "a.tres"], "modules": 2})


static func _check_readers(record: Callable, root: String, directory: String, profile: String) -> void:
	var feed: GmgfPanelFeed = GmgfPanelFeed.new(root, profile, directory)
	var real_assembly: Dictionary = feed.refresh()["sections"]["assembly"]
	var fake_values: Dictionary = {"overrides": {}, "modules": [
		{"id": "fixture.source", "version": "1.0.0", "provides": PackedStringArray(["source"]),
			"requires": PackedStringArray(), "enabled": true, "provided_capabilities": PackedStringArray(),
			"required_capabilities": PackedStringArray(), "optional_capabilities": PackedStringArray()},
		{"id": "fixture.consumer_1", "version": "1.0.0", "provides": PackedStringArray(),
			"requires": PackedStringArray(["source"]), "enabled": true, "provided_capabilities": PackedStringArray(),
			"required_capabilities": PackedStringArray(), "optional_capabilities": PackedStringArray()},
	]}
	feed.runtime_reader = func(_path: String) -> Dictionary: return fake_values
	var fake_assembly: Dictionary = feed.refresh()["sections"]["assembly"]
	_expect(record, "A06-reader-parity", {
		"equal": fake_assembly == real_assembly, "ordered": [real_assembly["ordered"], fake_assembly["ordered"]],
		"services": [real_assembly["services"].size(), fake_assembly["services"].size()], "reads": feed.read_count(),
	}, {"equal": true, "ordered": [["fixture.source", "fixture.consumer_1"], ["fixture.source", "fixture.consumer_1"]],
		"services": [1, 1], "reads": 2})

	var before: Dictionary = _temp_counts()
	feed.runtime_reader = func(_path: String) -> Dictionary: return {}
	var failed: Dictionary = feed.refresh()
	var problems: Array = failed["problems"]
	var catalog_ok: bool = failed["sections"]["catalog"]["ok"]
	record.call(catalog_ok and problems.size() == 1 and str(problems[0]).contains(profile) and feed.read_count() == 3,
		"F060-A05-empty-reader problems=%s catalog_ok=%s reads=%d" % [problems, catalog_ok, feed.read_count()])
	_expect(record, "A08-injected-failure-temp", _temp_counts(), before)
	var retried: Dictionary = feed.refresh()
	_expect(record, "failed-read-retried", [feed.read_count(), retried == failed], [4, true])

	var runtime: GmgfPanelFeed = GmgfPanelFeed.new(root, profile, directory)
	before = _temp_counts()
	var successful: int = 0
	for attempt: int in RUNTIME_READS:
		if runtime._read_in_runtime(profile) == fake_values:
			successful += 1
	_expect(record, "A07-real-reader-results", {"successful": successful, "attempts": RUNTIME_READS},
		{"successful": 20, "attempts": 20})
	_expect(record, "A07-real-reader-temp", _temp_counts(), before)
	var missing: Dictionary = runtime._read_in_runtime(directory.path_join("missing.tres"))
	_expect(record, "A08-real-reader-failure-temp", {"values": missing, "directories": _temp_counts()},
		{"values": {}, "directories": before})


static func _check_docks(record: Callable, root: String, directory: String, profile: String) -> void:
	var feed: GmgfPanelFeed = GmgfPanelFeed.new(root, profile, directory)
	feed.refresh()
	feed.refresh()
	var docks: Array[Control] = []
	for name: String in DOCKS:
		var script: GDScript = load(EDITOR + name + "_dock.gd")
		docks.append(script.new())
	_expect(record, "A10-dock-count", feed.push_to(docks), DOCKS.size())
	for index: int in docks.size():
		var label: Label = docks[index].get_node("Summary")
		var summary: String = label.text
		record.call(not summary.is_empty() and not summary.contains(PLACEHOLDER),
			"F060-A10-panel-%s summary=%s" % [DOCKS[index], JSON.stringify(summary)])
	var catalog: Label = docks[0].get_node("Summary")
	var metric: RegExMatch = RegEx.create_from_string("(?m)^Modules: ([0-9]+)$").search(catalog.text)
	var index_source: String = FileAccess.get_file_as_string(root.path_join(GmgfModuleCatalogModel.INDEX_PATH))
	var index_rows: int = _matches("(?m)^\\|\\s*`[a-z][a-z0-9_-]*(\\.[a-z][a-z0-9_-]*)+`\\s*\\|", index_source).size()
	var displayed: int = int(metric.get_string(1)) if metric != null else -1
	record.call(index_rows > 0 and displayed == index_rows,
		"F060-A10-index-rows displayed=%d index_rows=%d" % [displayed, index_rows])
	for dock: Control in docks:
		dock.free()


static func _check_source(record: Callable) -> void:
	var model: String = FileAccess.get_file_as_string(EDITOR + "panel_feed.gd")
	var plugin: String = FileAccess.get_file_as_string("res://addons/gmgf/plugin.gd").trim_suffix("\n")
	_expect(record, "A11-feed-boundary", [not model.is_empty(), _matches("res://|EditorPlugin|EditorInterface|get_tree|SceneTree", model)],
		[true, []])
	var execute_count: int = _matches("\\bOS\\.execute\\b", model).size()
	record.call(not model.is_empty() and execute_count <= 1, "F060-A12-execute-count calls=%d" % execute_count)
	var lines: int = plugin.split("\n").size()
	var connected: bool = plugin.contains(".filesystem_changed.connect(_refresh_panels)")
	record.call(lines <= 40 and connected, "F060-A13-plugin-shape lines=%d connected=%s" % [lines, connected])
	var reads_pattern: String = "\\b(?:FileAccess|DirAccess|ResourceLoader|ResourceSaver|load)\\b"
	_expect(record, "A14-source-scan-positive", _matches(reads_pattern, "func read():\n\tFileAccess.open(\"bad.txt\", 1)"),
		["FileAccess"])
	var files: PackedStringArray = DirAccess.get_files_at(EDITOR)
	var scanned: Array[String] = []
	for file: String in files:
		if file.ends_with("_dock.gd"):
			var source: String = FileAccess.get_file_as_string(EDITOR + file)
			_expect(record, "A14-dock-read-" + file, [not source.is_empty(), _matches(reads_pattern, source)], [true, []])
			scanned.append(file)
	_expect(record, "A14-scanned-dock-count", scanned.size(), DOCKS.size())


static func _ordered_count(report: Dictionary) -> int:
	return report["sections"]["assembly"]["ordered"].size()


static func _temp_counts() -> Dictionary:
	return {"user_data": _temp_count(OS.get_user_data_dir()), "os_temp": _temp_count(OS.get_temp_dir())}


static func _temp_count(path: String) -> int:
	var count: int = 0
	for name: String in DirAccess.get_directories_at(path):
		if name.begins_with("gmgf-profile"):
			count += 1
	return count


static func _save_profile(path: String, module_count: int) -> Error:
	var profile: GmgfProfile = GmgfProfile.new()
	var source: GmgfModule = GmgfModule.new()
	source.id = "fixture.source"
	source.version = "1.0.0"
	source.provides = ["source"]
	profile.modules.append(source)
	for index: int in range(1, module_count):
		var consumer: GmgfModule = GmgfModule.new()
		consumer.id = "fixture.consumer_%d" % index
		consumer.version = "1.0.0"
		consumer.requires = ["source"]
		profile.modules.append(consumer)
	return ResourceSaver.save(profile, path)


static func _matches(pattern: String, source: String) -> Array[String]:
	var matches: Array[String] = []
	for result: RegExMatch in RegEx.create_from_string(pattern).search_all(source):
		matches.append(result.get_string())
	return matches


static func _expect(record: Callable, id: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "F060-%s actual=%s expected=%s" % [id, JSON.stringify(actual), JSON.stringify(expected)])
