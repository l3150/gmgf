extends SceneTree
## Run with --headless -s res://tools/analysis/scan_repo.gd.

const Scanner = preload("res://tools/analysis/dependency_scanner.gd")
const ALLOWLIST_PATH: String = "res://tools/analysis/unresolved_allowlist.json"
const _ADDONS: String = "res://addons/"
const _SOURCE_DIRS: Array[String] = [_ADDONS, "res://examples", "res://tests", "res://tools"]


func _initialize() -> void:
	var started: int = Time.get_ticks_usec()
	var result: Dictionary = scan_project()
	var elapsed_usec: int = Time.get_ticks_usec() - started
	var violations: Array = Scanner.violations(result)
	var messages: Array[String] = []
	for edge: Dictionary in violations:
		messages.append(Scanner.describe_violation(edge))
	var unapproved: Array = unapproved_entries(result["unresolved"], read_allowlist(result["read_errors"]))
	var report: Dictionary = result.duplicate()
	report["elapsed_usec"] = elapsed_usec
	report["violations"] = messages
	report["unapproved"] = unapproved
	print(JSON.stringify(report, "\t"))
	quit(0 if violations.is_empty() and unapproved.is_empty() and report["read_errors"].is_empty() else 1)


## Scan add-on scripts and their referenced .tres files. Index other project scripts
## so the scanner can resolve class names across the layer boundary.
static func scan_project() -> Dictionary:
	var sources: Dictionary = {}
	var read_errors: Array[String] = []
	for directory: String in _SOURCE_DIRS:
		_read_sources(directory, sources, read_errors)
	var result: Dictionary = Scanner.scan(sources)
	var addons_gd: int = 0
	for path: String in sources:
		if _is_addon_script(path):
			addons_gd += 1

	var resources: Dictionary = {}
	for edge: Dictionary in result["edges"]:
		var target: String = edge["to"]
		if _is_addon_script(edge["from"]) and target.get_extension() == "tres" and sources.has(target):
			resources[target] = true
	var edges: Array = result["edges"].filter(func(edge: Dictionary) -> bool:
		return _is_addon_script(edge["from"]) or resources.has(edge["from"]))
	var unresolved: Array = result["unresolved"].filter(func(entry: Dictionary) -> bool:
		return _is_addon_script(entry["from"]) or resources.has(entry["from"]) or entry["kind"] == "duplicate_class")
	return {
		"edges": edges, "unresolved": unresolved, "read_errors": read_errors,
		"stats": {
			"files": addons_gd + resources.size(), "gd_files": addons_gd,
			"edges": edges.size(), "unresolved": unresolved.size(),
		},
	}


static func read_allowlist(errors: Array[String]) -> Array:
	var file: FileAccess = FileAccess.open(ALLOWLIST_PATH, FileAccess.READ)
	if file == null:
		errors.append("%s: %s" % [ALLOWLIST_PATH, error_string(FileAccess.get_open_error())])
		return []
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		errors.append("%s:%d: %s" % [ALLOWLIST_PATH, json.get_error_line(), json.get_error_message()])
		return []
	if not json.data is Array:
		errors.append("%s: expected an array of unresolved entries with reasons" % ALLOWLIST_PATH)
		return []
	for entry: Variant in json.data:
		if not entry is Dictionary or not _valid_allowlist_entry(entry):
			errors.append("%s: invalid entry %s" % [ALLOWLIST_PATH, entry])
	return json.data


static func unapproved_entries(unresolved: Array, allowlist: Array) -> Array:
	var unapproved: Array = []
	for entry: Dictionary in unresolved:
		var matched: bool = false
		for candidate: Variant in allowlist:
			if candidate is Dictionary and _valid_allowlist_entry(candidate) and (
				candidate["from"] == entry["from"] and candidate["line"] == entry["line"]
				and candidate["kind"] == entry["kind"] and candidate["detail"] == entry["detail"]
			):
				matched = true
				break
		if not matched:
			unapproved.append(entry)
	return unapproved


static func _valid_allowlist_entry(entry: Dictionary) -> bool:
	return (entry.get("from") is String and (entry.get("line") is int or entry.get("line") is float)
		and entry.get("kind") is String and entry.get("detail") is String
		and entry.get("reason") is String and not entry["reason"].strip_edges().is_empty())


static func _read_sources(path: String, sources: Dictionary, errors: Array[String]) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		errors.append("%s: %s" % [path, error_string(DirAccess.get_open_error())])
		return
	for name: String in directory.get_files():
		if name.get_extension() not in ["gd", "tres"]:
			continue
		var file_path: String = path.path_join(name)
		var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
		if file == null:
			errors.append("%s: %s" % [file_path, error_string(FileAccess.get_open_error())])
		else:
			sources[file_path] = file.get_as_text()
	for name: String in directory.get_directories():
		_read_sources(path.path_join(name), sources, errors)


static func _is_addon_script(path: String) -> bool:
	return path.begins_with(_ADDONS) and path.get_extension() == "gd"
