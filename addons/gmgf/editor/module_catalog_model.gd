class_name GmgfModuleCatalogModel
extends RefCounted
## 只读比对模块索引中的声明与 addon 的目录。

const INDEX_PATH: String = "docs/04-modules/MODULE_INDEX.md"
const MODULE_ROOTS: Dictionary[String, String] = {
	"core": "addons/gmgf/core",
	"service": "addons/gmgf/core/service",
	"gameplay": "addons/gmgf/gameplay",
	"kit": "addons/gmgf/kits",
}
const STATUS_HEADERS: Array[String] = [
	"阶段或处置", "处置及潜在输入", "潜在依赖或输入", "交付与证据", "阶段", "状态", "phase", "status",
]

var _module_ids: Array[String] = []


## 扫描调用方提供的工程根。差异单独报告，读取失败或无模块行时 ok 为 false。
func scan(project_root: String) -> Dictionary:
	_module_ids.clear()
	var modules: Array[Dictionary] = []
	var doc_only: Array[String] = []
	var dir_only: Array[String] = []
	var problems: Array[String] = []
	var result: Dictionary = {
		"ok": false,
		"modules": modules,
		"doc_only": doc_only,
		"dir_only": dir_only,
		"problems": problems,
	}
	if project_root.is_empty() or not DirAccess.dir_exists_absolute(project_root):
		problems.append("工程根目录不存在：%s" % project_root)
		return result

	var index: FileAccess = FileAccess.open(project_root.path_join(INDEX_PATH), FileAccess.READ)
	if index == null:
		problems.append("无法读取 %s（%s）" % [INDEX_PATH, error_string(FileAccess.get_open_error())])
	else:
		modules.append_array(_parse_index(index.get_as_text(), project_root, problems))
		index.close()
		if modules.is_empty():
			problems.append("%s 没有模块行" % INDEX_PATH)

	var registered: Dictionary[String, bool] = {}
	for module: Dictionary in modules:
		var id: String = module["id"]
		var path: String = module["path"]
		_module_ids.append(id)
		registered[path] = true
		if not module["exists"]:
			doc_only.append(id)
	_module_ids.sort_custom(func(a: String, b: String) -> bool: return String(a) < String(b))
	doc_only.sort_custom(func(a: String, b: String) -> bool: return String(a) < String(b))

	var module_roots: Array = MODULE_ROOTS.values()
	for module_root: String in module_roots:
		var directory_path: String = project_root.path_join(module_root)
		if not DirAccess.dir_exists_absolute(directory_path):
			continue
		var directory: DirAccess = DirAccess.open(directory_path)
		if directory == null:
			problems.append("无法读取 %s（%s）" % [module_root, error_string(DirAccess.get_open_error())])
			continue
		for name: String in directory.get_directories():
			var path: String = module_root.path_join(name)
			if name.begins_with(".") or module_roots.has(path):
				continue
			if not registered.has(path):
				dir_only.append(path)
	dir_only.sort_custom(func(a: String, b: String) -> bool: return String(a) < String(b))
	result["ok"] = problems.is_empty()
	return result


## 返回最近一次扫描中的文档 ID，按字符串字典序排列。
func module_ids() -> Array[String]:
	return _module_ids.duplicate()


## 返回最近一次扫描的文档行数。
func module_count() -> int:
	return _module_ids.size()


func _parse_index(source: String, project_root: String, problems: Array[String]) -> Array[Dictionary]:
	var modules: Array[Dictionary] = []
	var id_pattern: RegEx = RegEx.create_from_string("^[a-z][a-z0-9_-]*(\\.[a-z][a-z0-9_-]*)+$")
	var id_column: int = -1
	var status_column: int = -1
	var path_column: int = -1
	for raw_line: String in source.split("\n"):
		var line: String = raw_line.strip_edges()
		if not line.begins_with("|"):
			id_column = -1
			continue
		var cells: PackedStringArray = line.trim_prefix("|").trim_suffix("|").split("|")
		for column: int in cells.size():
			cells[column] = cells[column].strip_edges()
		if cells.has("ID"):
			id_column = cells.find("ID")
			path_column = cells.find("路径")
			if path_column < 0:
				path_column = cells.find("Path")
			status_column = -1
			for header: String in STATUS_HEADERS:
				if cells.has(header):
					status_column = cells.find(header)
					break
			continue
		if id_column < 0 or status_column < 0 or cells.size() <= maxi(id_column, status_column):
			continue
		var id: String = cells[id_column].trim_prefix("`").trim_suffix("`")
		if id_pattern.search(id) == null:
			continue
		var category: String = id.get_slice(".", 0)
		var path: String = cells[path_column] if path_column >= 0 and path_column < cells.size() else ""
		path = path.trim_prefix("`").trim_suffix("`").replace("\\", "/").simplify_path()
		if path.is_empty() and MODULE_ROOTS.has(category):
			var module_root: String = MODULE_ROOTS[category]
			path = module_root.path_join(id.substr(category.length() + 1))
		if path.is_empty() or path == "." or path == ".." or path.begins_with("../") or path.is_absolute_path():
			problems.append("%s 的目录路径无效：%s" % [id, path])
			path = ""
		else:
			path = path.trim_suffix("/")
		modules.append({
			"id": id,
			"category": category,
			"status": cells[status_column],
			"path": path,
			"exists": not path.is_empty() and DirAccess.dir_exists_absolute(project_root.path_join(path)),
		})
	return modules
