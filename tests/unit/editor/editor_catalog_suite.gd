extends RefCounted

const Catalog = preload("res://addons/gmgf/editor/module_catalog_model.gd")
const MODEL_PATH: String = "res://addons/gmgf/editor/module_catalog_model.gd"
const INDEX_PATH: String = "docs/04-modules/MODULE_INDEX.md"
const FIXTURE_INDEX: String = """# 模块
| ID | 能力 | 阶段 | 路径 |
|---|---|---|---|
| `kit.beta` | 扩展 | F043 | |
| `core.zeta` | 核心 | Phase 1 | `addons/gmgf/core/renamed` |
| `gameplay.echo` | 玩法 | F023 | |
| `service.clock` | 服务 | Phase 8 | |
| `core.alpha` | 规划 | Phase 2 | |
"""
const CASE_DIRS: Array[String] = [
	"docs", "docs/04-modules", "addons", "addons/gmgf", "addons/gmgf/core",
	"addons/gmgf/core/renamed", "addons/gmgf/core/renamed/nested", "addons/gmgf/core/unlisted",
	"addons/gmgf/core/service", "addons/gmgf/core/service/clock", "addons/gmgf/gameplay",
	"addons/gmgf/gameplay/echo", "addons/gmgf/kits", "addons/gmgf/kits/beta", "empty",
]
const ARTIFACTS: Array[String] = [
	"addons/gmgf/core/icon.png.import", "addons/gmgf/core/script.gd.uid", "addons/gmgf/core/script.gd",
]
const CACHE_DIR: String = "addons/gmgf/core/.godot"


static func run(record: Callable) -> void:
	var outcomes: Array[bool] = []
	var check: Callable = func(passed: bool, name: String, observation: String) -> void:
		outcomes.append(passed)
		record.call(passed, "F053-%s %s" % [name, observation])
	_check_fixture(check)
	_check_repository(check)
	_check_source(check)
	var passed: int = outcomes.count(true)
	record.call(passed == outcomes.size() and passed >= 22,
		"F053-A13-suite-count pass=%d fail=%d（前置断言）" % [passed, outcomes.size() - passed])


static func _check_fixture(check: Callable) -> void:
	var root: String = "user://editor-catalog-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var created: Error = DirAccess.make_dir_absolute(root)
	check.call(created == OK, "fixture-root", "path=%s error=%d" % [root, created])
	if created != OK:
		return
	var setup: Dictionary[String, int] = {}
	for directory: String in CASE_DIRS:
		setup[directory] = DirAccess.make_dir_absolute(root.path_join(directory))
	var index_error: Error = _write(root.path_join(INDEX_PATH), FIXTURE_INDEX)
	check.call(setup.values().count(OK) == CASE_DIRS.size() and index_error == OK,
		"fixture-setup", "dirs=%s index_error=%d" % [setup, index_error])

	var model: Catalog = Catalog.new()
	var result: Dictionary = model.scan(root)
	var modules: Array = result["modules"]
	check.call(result["ok"] and result["problems"].is_empty(),
		"A01-fixture-scan", "ok=%s problems=%s" % [result["ok"], result["problems"]])
	check.call(modules.size() == 5 and model.module_count() == modules.size(),
		"A01-fixture-count", "rows=%d module_count=%d" % [modules.size(), model.module_count()])
	var by_id: Dictionary = {}
	for module: Dictionary in modules:
		by_id[module["id"]] = module
	var expected_row: Dictionary = {
		"id": "core.zeta", "category": "core", "status": "Phase 1",
		"path": "addons/gmgf/core/renamed", "exists": true,
	}
	var renamed: Dictionary = by_id.get("core.zeta", {})
	check.call(renamed == expected_row, "A01-explicit-path", "row=%s" % renamed)
	var clock: Dictionary = by_id.get("service.clock", {})
	check.call(clock.get("path") == "addons/gmgf/core/service/clock" and clock.get("status") == "Phase 8"
		and clock.get("exists") == true, "A01-inferred-path", "row=%s" % clock)
	check.call(result["doc_only"] == ["core.alpha"], "A02-doc-only", "doc_only=%s" % [result["doc_only"]])
	var missing: Dictionary = by_id.get("core.alpha", {})
	check.call(missing.get("exists") == false and missing.get("path") == "addons/gmgf/core/alpha",
		"A02-missing-row", "row=%s" % missing)
	check.call(result["dir_only"] == ["addons/gmgf/core/unlisted"],
		"A03-dir-only", "dir_only=%s" % [result["dir_only"]])

	var categories: Array[String] = []
	for module: Dictionary in modules:
		categories.append(module["category"])
	check.call(categories == ["kit", "core", "gameplay", "service", "core"],
		"A05-categories", "categories=%s" % [categories])
	var ids: Array[String] = model.module_ids()
	check.call(ids == ["core.alpha", "core.zeta", "gameplay.echo", "kit.beta", "service.clock"],
		"A06-lexical-order", "ids=%s" % [ids])
	ids.clear()
	check.call(model.module_count() == 5 and model.module_ids().size() == 5,
		"A06-ids-snapshot", "caller_size=%d model_ids=%s" % [ids.size(), model.module_ids()])
	var repeated: Dictionary = model.scan(root)
	check.call(repeated == result, "A07-repeat-fixture", "same=%s rows=%d" % [repeated == result, modules.size()])

	var artifact_errors: Array[int] = []
	for path: String in ARTIFACTS:
		artifact_errors.append(_write(root.path_join(path), "fixture"))
	var cache_error: Error = DirAccess.make_dir_absolute(root.path_join(CACHE_DIR))
	check.call(artifact_errors.count(OK) == ARTIFACTS.size() and cache_error == OK,
		"A08-artifact-samples", "files=%s errors=%s cache_error=%d" % [ARTIFACTS, artifact_errors, cache_error])
	var with_artifacts: Dictionary = model.scan(root)
	check.call(with_artifacts == result, "A08-ignore-artifacts",
		"same=%s rows=%d dir_only=%s" % [with_artifacts == result, with_artifacts["modules"].size(), with_artifacts["dir_only"]])

	var absent: Dictionary = model.scan(root.path_join("absent"))
	check.call(not absent["ok"] and not absent["problems"].is_empty(),
		"A09-missing-root", "ok=%s problems=%s" % [absent["ok"], absent["problems"]])
	check.call(model.module_count() == 0 and model.module_ids().is_empty(),
		"A09-reset-after-error", "count=%d ids=%s" % [model.module_count(), model.module_ids()])
	var empty: Dictionary = model.scan(root.path_join("empty"))
	check.call(not empty["ok"] and empty["modules"].is_empty() and empty["dir_only"].is_empty(),
		"A10-empty-root", "ok=%s rows=%d dir_only=%s" % [empty["ok"], empty["modules"].size(), empty["dir_only"]])
	check.call(not empty["problems"].is_empty(), "A10-missing-index", "problems=%s" % [empty["problems"]])
	var empty_index_error: Error = _write(root.path_join(INDEX_PATH), "# 模块\n")
	var empty_index: Dictionary = model.scan(root)
	check.call(empty_index_error == OK and not empty_index["ok"] and empty_index["modules"].is_empty()
		and not empty_index["problems"].is_empty(), "A10-empty-index",
		"write_error=%d ok=%s problems=%s" % [empty_index_error, empty_index["ok"], empty_index["problems"]])

	var delete_errors: Array[int] = []
	for path: String in ARTIFACTS + [INDEX_PATH, CACHE_DIR]:
		delete_errors.append(DirAccess.remove_absolute(root.path_join(path)))
	for index: int in range(CASE_DIRS.size() - 1, -1, -1):
		delete_errors.append(DirAccess.remove_absolute(root.path_join(CASE_DIRS[index])))
	delete_errors.append(DirAccess.remove_absolute(root))
	check.call(delete_errors.count(OK) == delete_errors.size() and not DirAccess.dir_exists_absolute(root),
		"fixture-cleanup", "removed=%d/%d remaining=%s" % [delete_errors.count(OK), delete_errors.size(), DirAccess.dir_exists_absolute(root)])


static func _check_repository(check: Callable) -> void:
	var root: String = ProjectSettings.globalize_path("res://")
	var markdown: String = FileAccess.get_file_as_string(root.path_join(INDEX_PATH))
	var row_pattern: RegEx = RegEx.create_from_string("(?m)^\\|\\s*`[^`]+`\\s*\\|")
	var expected_count: int = row_pattern.search_all(markdown).size()
	var model: Catalog = Catalog.new()
	var result: Dictionary = model.scan(root)
	var modules: Array = result["modules"]
	check.call(expected_count > 0 and expected_count == modules.size() and expected_count == model.module_count(),
		"A01-repo-row-count", "markdown_rows=%d parsed_rows=%d module_count=%d" % [expected_count, modules.size(), model.module_count()])
	var incomplete: Array[Dictionary] = []
	for module: Dictionary in modules:
		if module["id"].is_empty() or module["status"].is_empty() or module["path"].is_empty():
			incomplete.append(module)
	check.call(not modules.is_empty() and incomplete.is_empty(),
		"A01-repo-fields", "rows=%d incomplete=%s" % [modules.size(), incomplete])
	check.call(result["ok"] and result["doc_only"] is Array and result["dir_only"] is Array,
		"A04-repo-differences", "ok=%s doc_only=%s dir_only=%s problems=%s" %
			[result["ok"], result["doc_only"], result["dir_only"], result["problems"]])
	var repeated: Dictionary = model.scan(root)
	check.call(repeated == result, "A07-repeat-repo", "same=%s rows=%d" % [repeated == result, modules.size()])


static func _check_source(check: Callable) -> void:
	var source: String = FileAccess.get_file_as_string(MODEL_PATH)
	check.call(not source.is_empty(), "source-readable", "bytes=%d" % source.to_utf8_buffer().size())
	var url_tokens: Array[String] = ["res://"]
	var editor_tokens: Array[String] = ["EditorPlugin", "EditorInterface", "get_tree", "SceneTree"]
	var forbidden_sample: String = 'extends EditorPlugin\nvar api: EditorInterface\nvar tree: SceneTree = get_tree()\nconst PATH = "res://forbidden"'
	var detected_urls: Array[String] = _find_tokens(forbidden_sample, url_tokens)
	var detected_editor: Array[String] = _find_tokens(forbidden_sample, editor_tokens)
	check.call(detected_urls == url_tokens, "A11-source-path-positive", "matches=%s" % [detected_urls])
	check.call(detected_editor == editor_tokens, "A12-source-editor-positive", "matches=%s" % [detected_editor])
	var model_urls: Array[String] = _find_tokens(source, url_tokens)
	var model_editor: Array[String] = _find_tokens(source, editor_tokens)
	check.call(not source.is_empty() and model_urls.is_empty(), "A11-source-path", "matches=%s" % [model_urls])
	check.call(not source.is_empty() and model_editor.is_empty(), "A12-source-editor", "matches=%s" % [model_editor])
	var plugin: GDScript = load("res://addons/gmgf/plugin.gd") as GDScript
	var plugin_base: StringName = plugin.get_instance_base_type() if plugin != null else &""
	check.call(plugin_base == &"EditorPlugin", "plugin-base", "base_type=%s" % plugin_base)


static func _find_tokens(source: String, tokens: Array[String]) -> Array[String]:
	var found: Array[String] = []
	for token: String in tokens:
		if source.contains(token):
			found.append(token)
	return found


static func _write(path: String, contents: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_string(contents)
	var error: Error = file.get_error()
	file.close()
	return OK if stored else (error if error != OK else ERR_CANT_CREATE)
