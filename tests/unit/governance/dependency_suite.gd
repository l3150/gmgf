extends RefCounted

const Scanner = preload("res://tools/analysis/dependency_scanner.gd")
const RepoScan = preload("res://tools/analysis/scan_repo.gd")
const SOURCE: String = "res://addons/gmgf/core/synthetic/consumer.gd"
const FOO: String = "res://addons/gmgf/gameplay/synthetic/foo.gd"
const BAR: String = "res://addons/gmgf/gameplay/synthetic/bar.gd"
const RESOURCE: String = "res://addons/gmgf/core/synthetic/item.tres"


static func run(record: Callable) -> void:
	_check_extraction(record)
	_check_exclusions(record)
	_check_matrix(record)
	_check_repo(record)
	_check_is_negation(record)


static func _check_extraction(record: Callable) -> void:
	var cases: Array = [
		["A01-preload", 'const F = preload("%s")' % FOO, "preload"],
		["A02-load", 'var f = load("%s")' % FOO, "load"],
		["A03-extends-path", 'extends "%s"' % FOO, "extends_path"],
		["A04-extends-class", "extends Foo", "extends_class"],
		["A05-type-annotation", "var f: Foo", "type_annotation"],
		["A06-cast", "var f = value as Foo", "cast"],
		["A07-is-check", "var f = value is Foo", "is_check"],
		["A08-array-generic", "var f: Array[Foo]", "generic"],
		["A09-dictionary-generic", "var f: Dictionary[String, Foo]", "generic"],
		["A12-export-type", "@export var f: Foo", "type_annotation"],
	]
	for example: Array in cases:
		var result: Dictionary = _scan("# comment\n\n" + example[1])
		_expect(record, example[0], _observations(result), {
			"edges": [_edge(SOURCE, FOO, example[2], 3)], "unresolved": [],
		})

	var signature: Dictionary = _scan("\nfunc f(a: Foo) -> Bar:\n\treturn null")
	_expect(record, "A10-parameter-return", signature["edges"],
		[_edge(SOURCE, FOO, "type_annotation", 2), _edge(SOURCE, BAR, "type_annotation", 2)])
	var multiline: Dictionary = _scan("func f(\n\ta: Foo,\n\tb: String = \",\",\n) -> Bar:\n\treturn null")
	_expect(record, "A13-multiline-signature", multiline["edges"],
		[_edge(SOURCE, FOO, "type_annotation", 2), _edge(SOURCE, BAR, "type_annotation", 4)])
	var dictionary: Dictionary = _scan("var f: Dictionary[Foo, Bar]")
	_expect(record, "A14-dictionary-key-value", dictionary["edges"],
		[_edge(SOURCE, FOO, "generic", 1), _edge(SOURCE, BAR, "generic", 1)])

	var resource_text: String = (
		'[gd_resource type="Resource" format=3]\n\n'
		+ '[ext_resource type="Script" uid="uid://synthetic" path="%s" id="1_script"]\n' % FOO
		+ '\n[resource]\nscript = ExtResource("1_script")\n'
	)
	for form: String in ["load", "preload"]:
		var result: Dictionary = _scan('var item = %s("%s")' % [form, RESOURCE], {RESOURCE: resource_text})
		_expect(record, "A11-tres-second-hop-" + form, {
			"edges": result["edges"], "violations": Scanner.violations(result),
		}, {
			"edges": [_edge(SOURCE, RESOURCE, form, 1), _edge(RESOURCE, FOO, "res", 3)],
			"violations": [_edge(RESOURCE, FOO, "res", 3)],
		})

	var relative: Dictionary = _scan("\nconst It = preload('../../gameplay/synthetic/foo.gd')")
	_expect(record, "A15-relative-path", relative["edges"], [_edge(SOURCE, FOO, "preload", 2)])
	var resource_loader: Dictionary = _scan('\nvar f = ResourceLoader.load(\n\t"%s", "Script")' % FOO)
	_expect(record, "A16-resource-loader", resource_loader["edges"], [_edge(SOURCE, FOO, "load", 2)])


static func _check_exclusions(record: Callable) -> void:
	var comments: Dictionary = _scan('# class_name Bar\n# preload("%s")\n# var f: Foo' % FOO)
	_expect(record, "B01-comments", _observations(comments), {"edges": [], "unresolved": []})
	var logs: Dictionary = _scan('print("%s", "load(\\"%s\\")")' % [FOO, BAR])
	_expect(record, "B02-log-string", _observations(logs), {"edges": [], "unresolved": []})
	var ordinary: Dictionary = _scan('const PATH = "%s"\nvar data = { "key": Foo }' % FOO)
	_expect(record, "B03-ordinary-string", _observations(ordinary), {"edges": [], "unresolved": []})
	var quoted: Dictionary = _scan(
		'var text = """a # b\nextends Foo\npreload("%s")\n"""\nvar f: Foo' % FOO)
	_expect(record, "B04-multiline-string-and-hash", _observations(quoted), {
		"edges": [_edge(SOURCE, FOO, "type_annotation", 5)], "unresolved": [],
	})
	var hash: Dictionary = _scan('const MESSAGE = "a # b"; var f: Foo')
	_expect(record, "B05-hash-inside-string", hash["edges"], [_edge(SOURCE, FOO, "type_annotation", 1)])
	var dynamic: Dictionary = _scan('\nvar f = load("res://addons/gmgf/" + suffix)')
	_expect(record, "B06-dynamic-load", {
		"edges": dynamic["edges"], "violations": Scanner.violations(dynamic), "unresolved": dynamic["unresolved"],
	}, {
		"edges": [], "violations": [],
		"unresolved": [_unresolved(SOURCE, 2, "dynamic_load", 'load("res://addons/gmgf/" + suffix)')],
	})
	var unknown: Dictionary = _scan("\n\nextends MissingSymbol")
	_expect(record, "B07-unknown-base", _observations(unknown), {
		"edges": [], "unresolved": [_unresolved(SOURCE, 3, "unknown_class", "MissingSymbol")],
	})
	var original: Dictionary = Scanner.scan({SOURCE: "var f: Foo", FOO: "class_name Foo"})
	var moved: Dictionary = Scanner.scan({
		SOURCE: "var f: Foo", "res://addons/gmgf/core/synthetic/foo.gd": "class_name Foo",
	})
	_expect(record, "B08-equivalent-compliant", {
		"violations": [Scanner.violations(original).size(), Scanner.violations(moved).size()],
		"edges": [original["edges"].size(), moved["edges"].size()],
	}, {"violations": [1, 0], "edges": [1, 1]})
	var builtins: Dictionary = _scan(
		"extends Node\nfunc f(s: String, n: int) -> Array[Vector2]:\n"
		+ "\tvar data: Dictionary[StringName, Variant]\n\treturn []")
	_expect(record, "B09-built-in-types", _observations(builtins), {"edges": [], "unresolved": []})
	var duplicate: Dictionary = _scan("extends Foo", {BAR: "\nclass_name Foo"})
	_expect(record, "B10-duplicate-class", _observations(duplicate), {
		"edges": [],
		"unresolved": [_unresolved(FOO, 1, "duplicate_class", "Foo (first declared at %s:2)" % BAR)],
	})
	var method: Dictionary = _scan('func load(path: String):\n\treturn defaults.load("%s")' % FOO)
	_expect(record, "B11-unrelated-load-method", _observations(method), {"edges": [], "unresolved": []})

	var sources: Dictionary = {SOURCE: "extends Foo", FOO: "class_name Foo"}
	var before: Dictionary = sources.duplicate(true)
	var result: Dictionary = Scanner.scan(sources)
	_expect(record, "B12-pure-synthetic-input", {
		"unchanged": sources == before, "consumer_exists": FileAccess.file_exists(SOURCE),
		"target_exists": FileAccess.file_exists(FOO), "stats": result["stats"], "edges": result["edges"],
	}, {
		"unchanged": true, "consumer_exists": false, "target_exists": false,
		"stats": {"files": 2, "edges": 1, "unresolved": 0}, "edges": [_edge(SOURCE, FOO, "extends_class", 1)],
	})
	var reversed: Dictionary = Scanner.scan({FOO: sources[FOO], SOURCE: sources[SOURCE]})
	_expect(record, "B13-input-order", {"equal": result == reversed, "stats": reversed["stats"]},
		{"equal": true, "stats": {"files": 2, "edges": 1, "unresolved": 0}})


static func _check_matrix(record: Callable) -> void:
	var paths: Dictionary = {
		"core": "res://addons/gmgf/core/",
		"service": "res://addons/gmgf/core/service/",
		"gameplay": "res://addons/gmgf/gameplay/",
		"kits": "res://addons/gmgf/kits/",
		"editor": "res://addons/gmgf/editor/",
		"examples": "res://examples/",
		"tests_tools": "res://tests/",
	}
	var cases: Array = [
		["C01", "core", "service", true],
		["C02", "service", "service", true],
		["C03", "gameplay", "core", true],
		["C04", "kits", "gameplay", true],
		["C05", "editor", "editor", true],
		["C06", "examples", "kits", true],
		["C07", "tests_tools", "tests_tools", true],
		["C08", "core", "gameplay", false],
		["C09", "service", "kits", false],
		["C10", "gameplay", "examples", false],
		["C11", "editor", "gameplay", false],
		["C12", "kits", "tests_tools", false],
	]
	for example: Array in cases:
		var from: String = paths[example[1]] + "synthetic/consumer.gd"
		var to: String = paths[example[2]] + "synthetic/provider.gd"
		var result: Dictionary = Scanner.scan({from: '\nconst F = preload("%s")' % to})
		var violations: Array = Scanner.violations(result)
		var messages: Array[String] = []
		for edge: Dictionary in violations:
			messages.append(Scanner.describe_violation(edge))
		var expected: Array[String] = []
		if not example[3]:
			expected.append("%s → %s | %s:2 → %s (preload)" % [example[1], example[2], from, to])
		_expect(record, "%s-%s-to-%s" % [example[0], example[1], example[2]], {
			"edges": result["edges"], "violations": messages,
		}, {
			"edges": [{
				"from": from, "to": to, "form": "preload", "line": 2,
				"source_layer": example[1], "target_layer": example[2], "ok": example[3],
			}],
			"violations": expected,
		})

	var matrix: Array[String] = []
	for source: String in paths:
		var row: String = ""
		for target: String in paths:
			row += "1" if Scanner.allowed(source, target) else "0"
		matrix.append(row)
	_expect(record, "C13-complete-matrix", matrix,
		["1100000", "1100000", "1110000", "1111000", "1100100", "1111110", "1111111"])


static func _check_repo(record: Callable) -> void:
	var started: int = Time.get_ticks_usec()
	var first: Dictionary = RepoScan.scan_project()
	var elapsed: int = Time.get_ticks_usec() - started
	var disk_count: int = _count_scripts("res://addons")
	var violations: Array = Scanner.violations(first)
	var stats: Dictionary = first["stats"]
	_expect(record, "D01-repo-violations", violations.map(Scanner.describe_violation), [])
	record.call(first["read_errors"].is_empty() and disk_count > 0
			and stats["files"] >= disk_count and stats["gd_files"] == disk_count,
		"F061-D02-repo-file-coverage disk_gd=%d scanned_gd=%d files=%d edges=%d read_errors=%s" % [
			disk_count, stats["gd_files"], stats["files"], stats["edges"], first["read_errors"],
		])
	var allowlist_errors: Array[String] = []
	var allowlist: Array = RepoScan.read_allowlist(allowlist_errors)
	var unapproved: Array = RepoScan.unapproved_entries(first["unresolved"], allowlist)
	record.call(allowlist_errors.is_empty() and unapproved.is_empty(),
		"F061-D03-repo-unresolved unresolved=%s allowlist_entries=%d unapproved=%s read_errors=%s" % [
			first["unresolved"], allowlist.size(), unapproved, allowlist_errors,
		])
	var second: Dictionary = RepoScan.scan_project()
	record.call(first == second, "F061-D04-repo-deterministic equal=%s first=%s second=%s" % [
		first == second, stats, second["stats"],
	])
	var timing: String = "F061 scan elapsed_usec=%d files=%d" % [elapsed, stats["files"]]
	print(timing)
	var timing_format: RegEx = RegEx.create_from_string("^F061 scan elapsed_usec=[0-9]+ files=[0-9]+$")
	record.call(timing_format.search(timing) != null,
		"F061-D05-repo-timing-diagnostic printed=%s" % timing)
	var pending: Dictionary = _unresolved(SOURCE, 2, "dynamic_load", "load(path)")
	var approved: Dictionary = pending.duplicate()
	approved["reason"] = "The fixture accepts a caller-supplied resource path."
	var missing_reason: Dictionary = approved.duplicate()
	missing_reason["reason"] = " "
	var changed_line: Dictionary = approved.duplicate()
	changed_line["line"] = 3
	var changed_argument: Dictionary = approved.duplicate()
	changed_argument["detail"] = "load(other)"
	_expect(record, "D06-allowlist-matches-site-and-reason", [
		RepoScan.unapproved_entries([pending], [approved]),
		RepoScan.unapproved_entries([pending], [missing_reason]),
		RepoScan.unapproved_entries([pending], [changed_line]),
		RepoScan.unapproved_entries([pending], [changed_argument]),
	], [[], [pending], [pending], [pending]])


static func _check_is_negation(record: Callable) -> void:
	var contrast_source: String = "res://addons/gmgf/gameplay/synthetic/contrast.gd"
	var flagged: String = "res://examples/synthetic/flagged.gd"
	var contrast: Dictionary = Scanner.scan({
		contrast_source: "var allowed = value is Foo\nvar flagged = value is not Flagged",
		FOO: "class_name Foo", flagged: "class_name Flagged",
	})
	_expect(record, "G01-is-not-keeps-is-check-edge", _observations(contrast), {
		"edges": [
			{"from": contrast_source, "to": FOO, "form": "is_check", "line": 1,
				"source_layer": "gameplay", "target_layer": "gameplay", "ok": true},
			{"from": contrast_source, "to": flagged, "form": "is_check", "line": 2,
				"source_layer": "gameplay", "target_layer": "examples", "ok": false},
		],
		"unresolved": [],
	})
	_expect(record, "G02-is-not-only-the-violation", Scanner.violations(contrast).map(Scanner.describe_violation),
		["gameplay → examples | %s:2 → %s (is_check)" % [contrast_source, flagged]])
	var untouched: Dictionary = _scan(
		"var a = value is not MissingClass\nvar b = value is not String\nvar c = value is not null\n"
		+ '# value is not Foo\nvar d = "value is not Foo"')
	_expect(record, "G03-is-not-no-false-positive", _observations(untouched), {"edges": [], "unresolved": []})
	var nested: Dictionary = _scan("\n\nif not value is Foo:\n\tpass")
	_expect(record, "G04-not-before-identifier-unchanged", _observations(nested), {
		"edges": [_edge(SOURCE, FOO, "is_check", 3)], "unresolved": [],
	})


static func _count_scripts(path: String) -> int:
	var count: int = 0
	for filename: String in DirAccess.get_files_at(path):
		if filename.get_extension() == "gd":
			count += 1
	for directory: String in DirAccess.get_directories_at(path):
		count += _count_scripts(path.path_join(directory))
	return count


static func _scan(source: String, extra: Dictionary = {}) -> Dictionary:
	var sources: Dictionary = {SOURCE: source, FOO: "class_name Foo", BAR: "class_name Bar"}
	sources.merge(extra, true)
	return Scanner.scan(sources)


static func _edge(from: String, to: String, form: String, line: int) -> Dictionary:
	var in_core: bool = to == RESOURCE
	return {
		"from": from, "to": to, "form": form, "line": line, "source_layer": "core",
		"target_layer": "core" if in_core else "gameplay", "ok": in_core,
	}


static func _unresolved(from: String, line: int, kind: String, detail: String) -> Dictionary:
	return {"from": from, "line": line, "kind": kind, "detail": detail}


static func _observations(result: Dictionary) -> Dictionary:
	return {"edges": result["edges"], "unresolved": result["unresolved"]}


static func _expect(record: Callable, name: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "F061-%s actual=%s expected=%s" % [name, actual, expected])
