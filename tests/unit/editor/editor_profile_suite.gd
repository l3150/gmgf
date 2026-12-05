extends RefCounted

const ProfileEditor = preload("res://addons/gmgf/editor/profile_editor_model.gd")
const MODEL_PATH: String = "res://addons/gmgf/editor/profile_editor_model.gd"
const EXAMPLES_PATH: String = "res://examples"
const CARD_PROFILE: String = "res://examples/card_demo/profile.tres"
const EXTRA_ID: String = "test.profile_extra"
const TYPO_ID: String = "test.profile_extrra"


static func run(record: Callable) -> void:
	var outcomes: Array[bool] = []
	var check: Callable = func(passed: bool, name: String, observation: String) -> void:
		outcomes.append(passed)
		record.call(passed, "F054-%s %s" % [name, observation])
	var base: String = "user://editor-profile-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var profile_path: String = base + ".tres"
	var typo_path: String = base + "-typo.tres"
	var bad_path: String = base + "-bad.tres"
	var examples_before: Dictionary = _file_snapshot(EXAMPLES_PATH)
	_check_edits(check, profile_path, bad_path)
	_check_unknown_overrides(check, typo_path)
	_check_source(check)
	var examples_after: Dictionary = _file_snapshot(EXAMPLES_PATH)
	var changed: Array[String] = []
	for path: String in examples_before:
		if examples_before[path] != examples_after.get(path):
			changed.append(path)
	for path: String in examples_after:
		if not examples_before.has(path):
			changed.append(path)
	check.call(examples_before.has(CARD_PROFILE) and changed.is_empty(), "A14-examples-read-only",
		"files_before=%d files_after=%d changed=%s" % [examples_before.size(), examples_after.size(), changed])
	for path: String in [profile_path, typo_path, bad_path]:
		var cleanup: Error = DirAccess.remove_absolute(path) if FileAccess.file_exists(path) else OK
		check.call(cleanup == OK and not FileAccess.file_exists(path), "fixture-cleanup",
			"path=%s result=%s remaining=%s" % [path, error_string(cleanup), FileAccess.file_exists(path)])
	var passed: int = outcomes.count(true)
	record.call(passed == outcomes.size() and passed >= 24,
		"F054-A15-suite-count pass=%d fail=%d（前置断言）" % [passed, outcomes.size() - passed])


static func _check_edits(check: Callable, path: String, bad_path: String) -> void:
	var model: ProfileEditor = ProfileEditor.new()
	var result: Error = model.open(CARD_PROFILE)
	var original_ids: Array[String] = model.module_ids()
	var first: String = original_ids[0] if not original_ids.is_empty() else ""
	check.call(result == OK and not first.is_empty(), "A01-open-card-profile",
		"result=%s module_count=%d first_id=%s" % [error_string(result), original_ids.size(), first])
	if result != OK or original_ids.is_empty():
		return
	var source: GmgfProfile = ResourceLoader.load(CARD_PROFILE) as GmgfProfile
	var extra: GmgfModule = _extra_module()
	var expected_ids: Array[String] = original_ids.duplicate()
	expected_ids.append(EXTRA_ID)
	result = model.install_module(extra)
	check.call(result == OK and model.module_ids() == expected_ids, "A02-install-appends",
		"result=%s ids=%s" % [error_string(result), model.module_ids()])
	result = model.install_module(_extra_module())
	var copies: int = model.module_ids().count(EXTRA_ID)
	check.call(result == ERR_ALREADY_EXISTS and copies == 1 and model.module_ids() == expected_ids,
		"A02-duplicate-rejected", "result=%s copies=%d ids=%s" % [error_string(result), copies, model.module_ids()])
	result = model.uninstall_module(TYPO_ID)
	check.call(result == ERR_DOES_NOT_EXIST and model.module_ids() == expected_ids, "A03-uninstall-absent",
		"result=%s ids=%s" % [error_string(result), model.module_ids()])

	result = model.set_override(EXTRA_ID, false)
	var expected_overrides: Dictionary = source.overrides.duplicate()
	expected_overrides[EXTRA_ID] = false
	check.call(result == OK and model.overrides() == expected_overrides, "A05-set-disabled",
		"result=%s overrides=%s" % [error_string(result), model.overrides()])
	result = model.set_override(TYPO_ID, true)
	check.call(result == ERR_INVALID_PARAMETER and model.overrides() == expected_overrides, "A04-reject-unknown-override",
		"result=%s overrides=%s" % [error_string(result), model.overrides()])
	var copy: Dictionary = model.overrides()
	copy.clear()
	check.call(copy.is_empty() and model.overrides() == expected_overrides, "overrides-snapshot",
		"caller=%s model=%s" % [copy, model.overrides()])
	_check_plan(check, model, path, "A05-disabled-plan", false)
	result = model.clear_override(EXTRA_ID)
	check.call(result == OK and model.overrides() == source.overrides, "A06-clear-override",
		"result=%s overrides=%s" % [error_string(result), model.overrides()])
	_check_plan(check, model, path, "A06-default-enabled-plan", true)

	var name_text: String = "编辑后的配置"
	var name_result: Error = model.set_profile_name(name_text)
	model.set_override(EXTRA_ID, false)
	result = model.save(path)
	check.call(result == OK and FileAccess.file_exists(path), "A09-save",
		"path=%s result=%s exists=%s" % [path, error_string(result), FileAccess.file_exists(path)])
	var restored: ProfileEditor = ProfileEditor.new()
	result = restored.open(path)
	check.call(result == OK, "A09-reopen", "result=%s" % error_string(result))
	var saved: GmgfProfile = _load_profile(path)
	check.call(saved != null, "A09-resource-type", "is_profile=%s" % (saved != null))
	if saved == null:
		return
	check.call(saved.modules.size() == expected_ids.size(), "A09-module-count",
		"saved_count=%d expected_count=%d" % [saved.modules.size(), expected_ids.size()])
	check.call(restored.module_ids() == expected_ids, "A09-module-order",
		"ids=%s expected=%s" % [restored.module_ids(), expected_ids])
	var expected_provides: Array[PackedStringArray] = _provides(source)
	expected_provides.append(extra.provides)
	var saved_provides: Array[PackedStringArray] = _provides(saved)
	check.call(saved_provides == expected_provides, "A09-module-provides",
		"provides=%s expected=%s" % [saved_provides, expected_provides])
	check.call(restored.overrides() == expected_overrides, "A09-overrides", "overrides=%s" % restored.overrides())
	check.call(name_result == OK and saved.name == name_text, "A11-name-round-trip",
		"result=%s name=%s" % [error_string(name_result), saved.name])
	_check_open_failure(check, restored, bad_path)
	var deleted: Error = DirAccess.remove_absolute(path)
	check.call(deleted == OK and not FileAccess.file_exists(path), "A12-delete-saved-file",
		"result=%s exists=%s" % [error_string(deleted), FileAccess.file_exists(path)])
	check.call(restored.module_ids() == expected_ids and restored.overrides() == expected_overrides,
		"A12-loaded-model-survives", "ids=%s overrides=%s" % [restored.module_ids(), restored.overrides()])
	name_result = restored.set_profile_name("")
	var save_result: Error = restored.save(path)
	var empty_name: GmgfProfile = _load_profile(path)
	check.call(name_result == OK and save_result == OK and empty_name != null and empty_name.name.is_empty(),
		"A11-empty-name-round-trip", "set=%s save=%s name=%s" % [error_string(name_result),
			error_string(save_result), var_to_str(empty_name.name) if empty_name != null else "<missing>"])


static func _check_plan(check: Callable, model: ProfileEditor, path: String, name: String, enabled: bool) -> void:
	var saved: Error = model.save(path)
	var plan: GmgfPlan = GmgfDependency.plan(_load_profile(path))
	check.call(saved == OK and plan.ok and not plan.ordered.is_empty() and plan.ordered.has(EXTRA_ID) == enabled,
		name, "save=%s plan_ok=%s ordered=%s errors=%s" %
		[error_string(saved), plan.ok, plan.ordered, _diagnostic_codes(plan)])


static func _check_open_failure(check: Callable, model: ProfileEditor, bad_path: String) -> void:
	var before_ids: Array[String] = model.module_ids()
	var before_overrides: Dictionary = model.overrides()
	var result: Error = model.open(bad_path)
	check.call(result == ERR_FILE_NOT_FOUND and model.module_ids() == before_ids and model.overrides() == before_overrides,
		"A10-missing-open-preserves-edits", "result=%s ids=%s overrides=%s" %
		[error_string(result), model.module_ids(), model.overrides()])
	var file: FileAccess = FileAccess.open(bad_path, FileAccess.WRITE)
	var written: bool = false
	if file != null:
		written = file.store_string("invalid resource header\n")
		file.close()
	print("OBSERVE F054-A10 Godot 应报告坏资源的解析错误 path=%s" % bad_path)
	result = model.open(bad_path)
	check.call(written and result == ERR_FILE_UNRECOGNIZED
		and model.module_ids() == before_ids and model.overrides() == before_overrides,
		"A10-invalid-open-preserves-edits", "fixture_written=%s result=%s ids=%s overrides=%s" %
		[written, error_string(result), model.module_ids(), model.overrides()])


static func _check_unknown_overrides(check: Callable, path: String) -> void:
	var fixture: GmgfProfile = GmgfProfile.new()
	fixture.modules.append(_extra_module())
	fixture.overrides = {StringName(EXTRA_ID): true, TYPO_ID: false}
	var saved: Error = ResourceSaver.save(fixture, path)
	var model: ProfileEditor = ProfileEditor.new()
	var result: Error = model.open(path)
	check.call(saved == OK and result == OK, "A07-typo-fixture", "save=%s open=%s" %
		[error_string(saved), error_string(result)])
	var unknown: Array[String] = model.unknown_overrides()
	check.call(unknown == [TYPO_ID], "A07-typo-reported",
		"unknown=%s。覆盖项拼错不会匹配任何模块，编辑时报告未知键以防静默无效。" % [unknown])
	var plan: GmgfPlan = GmgfDependency.plan(_load_profile(path))
	var codes: Array[StringName] = _diagnostic_codes(plan)
	check.call(not plan.ok and codes == [GmgfDiagnostic.UNKNOWN_ID], "A07-planner-rejects-typo",
		"plan_ok=%s errors=%s" % [plan.ok, codes])
	model.clear_override(TYPO_ID)
	result = model.uninstall_module(EXTRA_ID)
	check.call(result == OK and model.module_ids().is_empty(), "A08-uninstall-present",
		"result=%s ids=%s" % [error_string(result), model.module_ids()])
	unknown = model.unknown_overrides()
	check.call(unknown == [EXTRA_ID] and model.overrides() == {StringName(EXTRA_ID): true},
		"A08-orphan-override-reported", "unknown=%s overrides=%s" % [unknown, model.overrides()])
	result = model.clear_override(EXTRA_ID)
	check.call(result == OK and model.overrides().is_empty() and model.unknown_overrides().is_empty(),
		"A08-orphan-override-cleared", "result=%s unknown=%s overrides=%s" %
		[error_string(result), model.unknown_overrides(), model.overrides()])


static func _check_source(check: Callable) -> void:
	var source: String = FileAccess.get_file_as_string(MODEL_PATH)
	var forbidden: Array[String] = ["res://", "EditorPlugin", "EditorInterface", "get_tree", "SceneTree"]
	var sample: String = 'extends EditorPlugin\nvar api: EditorInterface\nvar tree: SceneTree = get_tree()\nconst PATH = "res://forbidden"'
	var sample_hits: Array[String] = forbidden.filter(func(token: String) -> bool: return sample.contains(token))
	var model_hits: Array[String] = forbidden.filter(func(token: String) -> bool: return source.contains(token))
	check.call(sample_hits == forbidden, "A13-source-positive-control", "matches=%s" % [sample_hits])
	check.call(not source.is_empty() and model_hits.is_empty(), "A13-source-boundaries",
		"bytes=%d forbidden_matches=%s" % [source.to_utf8_buffer().size(), model_hits])


static func _extra_module() -> GmgfModule:
	var module: GmgfModule = GmgfModule.new()
	module.id = EXTRA_ID
	module.provides = PackedStringArray(["test.profile_first", "test.profile_second"])
	return module


static func _load_profile(path: String) -> GmgfProfile:
	if not FileAccess.file_exists(path):
		return null
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as GmgfProfile


static func _provides(profile: GmgfProfile) -> Array[PackedStringArray]:
	var provides: Array[PackedStringArray] = []
	for module: GmgfModule in profile.modules:
		provides.append(module.provides)
	return provides


static func _diagnostic_codes(plan: GmgfPlan) -> Array[StringName]:
	var codes: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in plan.errors:
		codes.append(diagnostic.code)
	return codes


static func _file_snapshot(path: String) -> Dictionary:
	var snapshot: Dictionary = {}
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return snapshot
	directory.include_hidden = true
	for file: String in directory.get_files():
		var full_path: String = path.path_join(file)
		snapshot[full_path] = [FileAccess.get_sha256(full_path), FileAccess.get_modified_time(full_path)]
	for child: String in directory.get_directories():
		snapshot.merge(_file_snapshot(path.path_join(child)))
	return snapshot
