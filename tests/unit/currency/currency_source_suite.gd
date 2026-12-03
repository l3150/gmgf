extends RefCounted

const ADDON_ROOT: String = "res://addons/gmgf"


static func run(record: Callable) -> void:
	var declaration: RegEx = RegEx.create_from_string(r"\b([A-Za-z_]\w*)\h*:\s*Array\s*\[\s*StringName\s*\]")
	var direct_sort: RegEx = RegEx.create_from_string(r"\b([A-Za-z_]\w*)\h*\.\h*sort\h*\(")
	if not declaration.is_valid() or not direct_sort.is_valid():
		record.call(false, "F034-D7 源码扫描正则 实测=%s，期望=[true, true]"
			% str([declaration.is_valid(), direct_sort.is_valid()]))
		return

	var unsafe: String = "var ids: Array [ StringName ] = costs.keys()\n\nids . sort ()"
	var detected: Array[String] = _direct_sorts(unsafe, declaration, direct_sort)
	record.call(detected == ["3:ids"], "F034-D7 扫描命中 StringName 数组直接排序 实测=%s，期望=[3:ids]" % str(detected))
	var safe: String = "var ids: Array[StringName] = []\nvar names: Array[String] = []\nnames.sort()\n"
	safe += "ids.sort_custom(func(a, b): return String(a) < String(b))"
	detected = _direct_sorts(safe, declaration, direct_sort)
	record.call(detected.is_empty(), "F034-D8 扫描允许字符串排序及显式比较 实测=%s，期望=[]" % str(detected))

	var violations: Array[String] = []
	var scanned: int = _scan(ADDON_ROOT, declaration, direct_sort, violations)
	record.call(scanned > 0 and violations.is_empty(),
		"F034-D9 addon 源码无 StringName 数组直接排序 实测文件数=%d，命中=%s，期望文件数>0 且命中=[]"
		% [scanned, str(violations)])


static func _scan(directory: String, declaration: RegEx, direct_sort: RegEx, violations: Array[String]) -> int:
	var folder: DirAccess = DirAccess.open(directory)
	if folder == null:
		violations.append("%s 无法打开目录（%s）" % [directory, error_string(DirAccess.get_open_error())])
		return 0
	var scanned: int = 0
	for name: String in folder.get_files():
		if name.get_extension() != "gd":
			continue
		var path: String = directory.path_join(name)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			violations.append("%s 无法读取（%s）" % [path, error_string(FileAccess.get_open_error())])
			continue
		scanned += 1
		for hit: String in _direct_sorts(file.get_as_text(), declaration, direct_sort):
			violations.append("%s:%s" % [path, hit])
	for name: String in folder.get_directories():
		scanned += _scan(directory.path_join(name), declaration, direct_sort, violations)
	return scanned


static func _direct_sorts(source: String, declaration: RegEx, direct_sort: RegEx) -> Array[String]:
	var typed_names: Dictionary[String, bool] = {}
	for found: RegExMatch in declaration.search_all(source):
		typed_names[found.get_string(1)] = true
	var hits: Array[String] = []
	for found: RegExMatch in direct_sort.search_all(source):
		var receiver: String = found.get_string(1)
		if typed_names.has(receiver):
			var line: int = 1 + source.count("\n", 0, found.get_start()) if found.get_start() > 0 else 1
			hits.append("%d:%s" % [line, receiver])
	return hits
