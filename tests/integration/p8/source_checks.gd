extends RefCounted

const SERVICE_ROOT: String = "res://addons/gmgf/core/service"
const FORBIDDEN: PackedStringArray = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://"]


## 检查服务的引擎边界、其他服务构造和示例面板的数字字面量。
static func run(check: Callable) -> void:
	var scripts: PackedStringArray = _scripts(SERVICE_ROOT, check)
	check.call(scripts.size() >= 19, "服务源码扫描覆盖 %d 个脚本" % scripts.size())
	var construction: RegEx = RegEx.create_from_string("\\b(Gmgf[A-Za-z0-9_]*Service)\\s*\\.\\s*new\\s*\\(")
	var d36_hits: PackedStringArray = []
	var service_hits: PackedStringArray = []
	for path: String in scripts:
		var owner: String = path.get_base_dir().get_file().to_pascal_case()
		var local_class: String = "Gmgf%sService" % owner
		var source: String = _read(path, check)
		var lines: PackedStringArray = source.split("\n")
		for index: int in range(lines.size()):
			for token: String in FORBIDDEN:
				if lines[index].contains(token):
					d36_hits.append("%s:%d %s" % [path, index + 1, token])
		for match_result: RegExMatch in construction.search_all(source):
			var target: String = match_result.get_string(1)
			if target != local_class:
				var line: int = source.left(match_result.get_start()).count("\n") + 1
				service_hits.append("%s:%d %s" % [path, line, target])
	check.call(d36_hits.is_empty(), "D36 命中=%s" % str(d36_hits))
	check.call(service_hits.is_empty(), "跨服务构造命中=%s" % str(service_hits))
	_check_literals(check)


static func _check_literals(check: Callable) -> void:
	for root: String in ["res://examples/visual_demo", "res://examples/service_demo"]:
		var scripts: PackedStringArray = _scripts(root, check)
		var hits: PackedStringArray = _literal_hits(scripts, "set_service_count", check)
		check.call(not scripts.is_empty() and hits.is_empty(), "%s 服务计数字面量命中=%s" % [root, str(hits)])
	var examples: PackedStringArray = _scripts("res://examples", check)
	for setter: String in ["set_service_count", "set_module_count"]:
		var hits: PackedStringArray = _literal_hits(examples, setter, check)
		check.call(not examples.is_empty() and hits.is_empty(),
			"examples/** %s 数字字面量命中=%s" % [setter, str(hits)])


static func _literal_hits(scripts: PackedStringArray, setter: String, check: Callable) -> PackedStringArray:
	var literal: RegEx = RegEx.create_from_string(
		"\\b%s\\s*\\(\\s*[+-]?(?:0[xX][0-9A-Fa-f_]+|0[bB][01_]+|[0-9][0-9_]*)\\s*\\)" % setter
	)
	var hits: PackedStringArray = []
	for path: String in scripts:
		var source: String = _read(path, check)
		for match_result: RegExMatch in literal.search_all(source):
			hits.append("%s: %s" % [path, match_result.get_string()])
	return hits


static func _scripts(path: String, check: Callable) -> PackedStringArray:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		check.call(false, "无法读取源码目录 %s" % path)
		return []
	directory.include_hidden = true
	var scripts: PackedStringArray = []
	for file: String in directory.get_files():
		if file.ends_with(".gd"):
			scripts.append(path.path_join(file))
	for child: String in directory.get_directories():
		scripts.append_array(_scripts(path.path_join(child), check))
	return scripts


static func _read(path: String, check: Callable) -> String:
	var source: FileAccess = FileAccess.open(path, FileAccess.READ)
	if source == null:
		check.call(false, "无法读取源码 %s" % path)
		return ""
	return source.get_as_text()
