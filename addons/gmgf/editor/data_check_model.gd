class_name GmgfDataCheckModel
extends RefCounted
## Reads current JSON files and optionally validates them against caller-supplied schemas.

const Schema = preload("../core/data/schema/schema.gd")
const ROOT_FIELD: String = "value"

var _schemas: Dictionary[String, Schema]


## Keys are filenames including the extension. Each schema describes a single
## "value" field so that it can validate any JSON root type.
func _init(schemas: Dictionary[String, Schema] = {}) -> void:
	_schemas = schemas.duplicate()


func check_file(path: String) -> Dictionary:
	var problems: Array[Dictionary] = []
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		problems.append(_problem(path, 0, "$", error_string(FileAccess.get_open_error())))
	else:
		var source: String = file.get_as_text()
		file.close()
		var parser: JSON = JSON.new()
		var schema: Schema = _schemas.get(path.get_file())
		if parser.parse(source) != OK:
			problems.append(_problem(path, parser.get_error_line() + 1, "$", parser.get_error_message()))
		elif schema != null:
			var result: GmgfResult = schema.validate({ROOT_FIELD: parser.data})
			for diagnostic: GmgfDiagnostic in result.errors:
				var subject: String = diagnostic.subject.trim_prefix(ROOT_FIELD).trim_prefix(".")
				problems.append(_problem(path, 0, subject if not subject.is_empty() else "$", diagnostic.message))
	return {"path": path, "ok": problems.is_empty(), "problems": problems}


func check_dir(dir_path: String) -> Dictionary:
	var files: Array[Dictionary] = []
	var problems: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	var scan_error: Error = DirAccess.get_open_error() if dir == null else dir.list_dir_begin()
	if scan_error != OK:
		problems.append(_problem(dir_path, 0, "$", error_string(scan_error)))
	else:
		var names: Array[String] = []
		var filename: String = dir.get_next()
		while not filename.is_empty():
			if not dir.current_is_dir() and filename.get_extension().to_lower() == "json":
				names.append(filename)
			filename = dir.get_next()
		dir.list_dir_end()
		names.sort()
		for name: String in names:
			var report: Dictionary = check_file(dir_path.path_join(name))
			files.append(report)
			problems.append_array(report["problems"])
	return {"files": files, "ok": problems.is_empty(), "problem_count": problems.size(), "problems": problems}


static func _problem(file: String, line: int, path: String, message: String) -> Dictionary:
	return {"file": file, "line": line, "path": path, "message": message}
