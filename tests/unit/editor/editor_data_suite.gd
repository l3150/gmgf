extends RefCounted

const Model = preload("res://addons/gmgf/editor/data_check_model.gd")
const MODEL_PATH: String = "res://addons/gmgf/editor/data_check_model.gd"
const DEMO_PATH: String = "res://examples/card_demo/data"
const BROKEN_JSON: String = "{\n  \"count\": ]\n}"


static func run(record: Callable) -> void:
	var outcomes: Array[bool] = []
	var check: Callable = func(name: String, actual: Variant, expected: Variant) -> void:
		outcomes.append(actual == expected)
		record.call(outcomes.back(), "F057-%s actual=%s expected=%s" % [name, str(actual), str(expected)])

	var root: String = "user://editor-data-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var created: Error = DirAccess.make_dir_absolute(root)
	check.call("fixture-directory", [root.begins_with("user://"), created], [true, OK])
	if created == OK:
		_check_files(check, root)
		_check_dirs(check, root)
		check.call("fixture-cleanup", [DirAccess.remove_absolute(root), DirAccess.dir_exists_absolute(root)], [OK, false])
	_check_demo(check)
	_check_source(check)

	var passed: int = outcomes.count(true)
	var failed: int = outcomes.size() - passed
	record.call(passed >= 20 and failed == 0,
		"F057-A12-suite-count preceding_pass=%d preceding_fail=%d min_pass=20" % [passed, failed])


static func _check_files(check: Callable, root: String) -> void:
	var item: GmgfSchema = GmgfSchema.new().field("c", TYPE_BOOL, true)
	var branch: GmgfSchema = GmgfSchema.new().field("b", TYPE_ARRAY, true, {"element_schema": item})
	var nested: GmgfSchema = GmgfSchema.new().field("a", TYPE_DICTIONARY, true, {"element_schema": branch})
	var model: Model = Model.new({"fixture.json": _root_schema(TYPE_DICTIONARY, _count_fields()),
		"nested.json": _root_schema(TYPE_DICTIONARY, nested)})
	var path: String = root.path_join("fixture.json")
	var nested_path: String = root.path_join("nested.json")
	var missing_path: String = root.path_join("absent.json")
	var absent: Dictionary = model.check_file(missing_path)
	check.call("A06-missing-file-status", [absent["ok"], absent["path"], _problem_values(absent, "file")],
		[false, missing_path, [missing_path]])
	check.call("A06-missing-file-diagnostic", [_problem_values(absent, "line"), _problem_values(absent, "message")],
		[[0], [error_string(ERR_FILE_NOT_FOUND)]])

	check.call("fixture-broken-write", _write(path, BROKEN_JSON), OK)
	var broken: Dictionary = model.check_file(path)
	check.call("A01-syntax-line", [BROKEN_JSON, broken["ok"], _problem_values(broken, "line")],
		[BROKEN_JSON, false, [2]])
	check.call("A01-syntax-location", [_problem_values(broken, "path"), _problem_values(broken, "file")], [["$"], [path]])
	check.call("A01-syntax-message", not _problem_values(broken, "message").filter(
		func(message: String) -> bool: return not message.is_empty()).is_empty(), true)
	check.call("A09-repeat-syntax", model.check_file(path), broken)

	check.call("fixture-missing-write", _write(path, '{"label":"valid"}'), OK)
	var missing: Dictionary = model.check_file(path)
	check.call("A02-required-field", [missing["ok"], missing["problems"]],
		[false, [{"file": path, "line": 0, "path": "count", "message": "缺少必填字段"}]])

	check.call("fixture-type-write", _write(path, '{"count":"7","label":"valid"}'), OK)
	var wrong_type: Dictionary = model.check_file(path)
	check.call("A03-number-as-string", [wrong_type["ok"], _problem_values(wrong_type, "path"),
		_problem_values(wrong_type, "message")], [false, ["count"], ['需要 int，实际为 String（"7"）']])
	check.call("A09-repeat-schema", model.check_file(path), wrong_type)
	check.call("A04-without-schema", Model.new().check_file(path), {"path": path, "ok": true, "problems": []})

	check.call("fixture-valid-write", _write(path, '{"count":7,"label":"valid"}'), OK)
	var valid: Dictionary = model.check_file(path)
	check.call("A04-valid-file-after-edit", valid, {"path": path, "ok": true, "problems": []})
	check.call("A09-repeat-valid", model.check_file(path), valid)

	check.call("fixture-nested-write", _write(nested_path, '{"a":{"b":[{"c":true},{"c":false},{"c":1}]}}'), OK)
	var deep: Dictionary = model.check_file(nested_path)
	check.call("A08-nested-path", [deep["ok"], _problem_values(deep, "path"), _problem_values(deep, "line")],
		[false, ["a.b[2].c"], [0]])
	check.call("A08-nested-type-message", _problem_values(deep, "message"), ["需要 bool，实际为 float（1.0）"])
	check.call("fixture-wrong-root-write", _write(nested_path, "[]"), OK)
	var wrong_root: Dictionary = model.check_file(nested_path)
	check.call("A08-root-path", [wrong_root["ok"], _problem_values(wrong_root, "path")], [false, ["$"]])
	check.call("fixture-file-cleanup", [DirAccess.remove_absolute(path), DirAccess.remove_absolute(nested_path)], [OK, OK])


static func _check_dirs(check: Callable, root: String) -> void:
	var schema: GmgfSchema = _root_schema(TYPE_DICTIONARY, _count_fields())
	var model: Model = Model.new({"alpha.json": schema, "middle.json": schema, "zulu.JSON": schema})
	var absent_path: String = root.path_join("absent")
	var absent: Dictionary = model.check_dir(absent_path)
	check.call("A06-missing-directory", [absent["ok"], absent["files"], absent["problem_count"], _problem_values(absent, "file")],
		[false, [], 1, [absent_path]])
	var empty: Dictionary = model.check_dir(root)
	check.call("A07-empty-directory-intentionally-valid", empty,
		{"files": [], "ok": true, "problem_count": 0, "problems": []})

	var sample: Dictionary[String, String] = {"zulu.JSON": '{"count":"bad","label":"end"}',
		"middle.json": '{"count":1,"label":"middle"}', "alpha.json": '{}',
		"ignore.txt": BROKEN_JSON, "nested.json/ignored.json": BROKEN_JSON}
	var nested: String = root.path_join("nested.json")
	check.call("fixture-nested-directory", DirAccess.make_dir_absolute(nested), OK)
	var order: Array[String] = ["zulu.JSON", "middle.json", "alpha.json", "ignore.txt", "nested.json/ignored.json"]
	var first: Dictionary = {}
	for iteration: int in range(2):
		var writes: Array[int] = []
		for name: String in order:
			writes.append(_write(root.path_join(name), sample[name]))
		check.call("fixture-order-%d" % iteration, [order, writes], [sample.keys() if iteration == 0 else
			["nested.json/ignored.json", "ignore.txt", "alpha.json", "middle.json", "zulu.JSON"], [OK, OK, OK, OK, OK]])
		var report: Dictionary = model.check_dir(root)
		if iteration == 0:
			first = report
			check.call("A10-sorted-json-files", _file_values(report, "path").map(func(path: String) -> String: return path.get_file()),
				["alpha.json", "middle.json", "zulu.JSON"])
			check.call("A10-mixed-file-statuses", [report["ok"], _file_values(report, "ok"), report["problem_count"]],
				[false, [false, true, false], 3])
			var problems: Array = _problem_values(report, "file").map(func(path: String) -> String: return path.get_file())
			check.call("A10-sorted-problems", [problems, _problem_values(report, "path")],
				[["alpha.json", "alpha.json", "zulu.JSON"], ["count", "label", "count"]])
		else:
			check.call("A10-reversed-creation-order", report, first)
		var removals: Array[int] = []
		for name: String in order:
			removals.append(DirAccess.remove_absolute(root.path_join(name)))
		check.call("fixture-order-cleanup-%d" % iteration, removals, [OK, OK, OK, OK, OK])
		order.reverse()
	check.call("fixture-nested-cleanup", DirAccess.remove_absolute(nested), OK)


static func _check_demo(check: Callable) -> void:
	var card: GmgfSchema = GmgfSchema.new().field("id", TYPE_STRING, true).field("name", TYPE_STRING, true)
	card.field("cost", TYPE_INT, true).field("effect", TYPE_STRING, true).field("amount", TYPE_INT, true)
	var unit: GmgfSchema = GmgfSchema.new().field("id", TYPE_STRING, true).field("name", TYPE_STRING, true)
	unit.field("max_health", TYPE_INT, true).field("energy_per_turn", TYPE_INT, true)
	var units: GmgfSchema = GmgfSchema.new()
	units.field("player", TYPE_DICTIONARY, true, {"element_schema": unit})
	units.field("enemy", TYPE_DICTIONARY, true, {"element_schema": unit})
	var deck: GmgfSchema = GmgfSchema.new().field("player", TYPE_ARRAY, true).field("enemy", TYPE_ARRAY, true)
	var rules: GmgfSchema = GmgfSchema.new().field("effect_seconds", TYPE_FLOAT, true)
	for name: String in ["seed", "hand_limit", "log_limit", "visible_log_lines", "effect_max_stacks",
		"capture_mid_round", "capture_round_limit"]:
		rules.field(name, TYPE_INT, true)
	var model: Model = Model.new({"cards.json": _root_schema(TYPE_ARRAY, card),
		"deck.json": _root_schema(TYPE_DICTIONARY, deck), "enemy_policy.json": _root_schema(TYPE_ARRAY),
		"rules.json": _root_schema(TYPE_DICTIONARY, rules), "units.json": _root_schema(TYPE_DICTIONARY, units)})
	var report: Dictionary = model.check_dir(DEMO_PATH)
	check.call("A05-card-demo-counts", [report["ok"], report["files"].size(), report["problem_count"], report["problems"]],
		[true, 5, 0, []])
	check.call("A05-card-demo-each-file", [_file_values(report, "path").map(func(path: String) -> String: return path.get_file()),
		_file_values(report, "ok")], [["cards.json", "deck.json", "enemy_policy.json", "rules.json", "units.json"],
		[true, true, true, true, true]])


static func _check_source(check: Callable) -> void:
	var source: String = FileAccess.get_file_as_string(MODEL_PATH)
	var forbidden: RegEx = RegEx.create_from_string("res://|\\b(?:EditorPlugin|EditorInterface|get_tree|SceneTree)\\b")
	check.call("A11-source-positive-control", _matches(forbidden, 'extends EditorPlugin\n"res://fixture"\nget_tree()\nEditorInterface'),
		["EditorPlugin", "res://", "get_tree", "EditorInterface"])
	check.call("A11-model-source-boundaries", [source.length() > 0, _matches(forbidden, source)], [true, []])
	var schema_use: RegEx = RegEx.create_from_string("core/data/schema/schema\\.gd|schema\\.validate\\(")
	check.call("A11-core-schema-reuse", _matches(schema_use, source), ["core/data/schema/schema.gd", "schema.validate("])


static func _matches(pattern: RegEx, source: String) -> Array[String]:
	var found: Array[String] = []
	for match_result: RegExMatch in pattern.search_all(source):
		found.append(match_result.get_string())
	return found


static func _count_fields() -> GmgfSchema:
	return GmgfSchema.new().field("count", TYPE_INT, true).field("label", TYPE_STRING, true)


static func _root_schema(type: int, fields: GmgfSchema = null) -> GmgfSchema:
	return GmgfSchema.new().field("value", type, true, {"element_schema": fields})


static func _file_values(report: Dictionary, key: String) -> Array:
	return report["files"].map(func(file: Dictionary) -> Variant: return file[key])


static func _problem_values(report: Dictionary, key: String) -> Array:
	return report["problems"].map(func(problem: Dictionary) -> Variant: return problem[key])


static func _write(path: String, contents: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_string(contents)
	var error: Error = file.get_error()
	file.close()
	return OK if stored else (error if error != OK else ERR_CANT_CREATE)
