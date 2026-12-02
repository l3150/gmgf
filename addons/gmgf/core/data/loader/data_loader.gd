class_name GmgfDataLoader
extends RefCounted
## 主线程同步读取定义。同进程内的加载器共享缓存与解析计数。

const JsonErrorPosition = preload("json_error_position.gd")

static var _json_values: Dictionary[String, Variant] = {}
static var _json_errors: Dictionary[String, String] = {}
static var _resources: Dictionary[String, Resource] = {}
static var _parse_counts: Dictionary[String, int] = {}


## 读取 JSON，成功时交付共享的原始解析值。语法失败报告文件、行列与原始错误。
func load_json(path: String) -> GmgfResult:
	if _json_values.has(path):
		return GmgfResult.success(_json_values[path])
	if _json_errors.has(path):
		return _failure(&"json_parse_failed", path, _json_errors[path])

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure(&"file_open_failed", path, error_string(FileAccess.get_open_error()))
	var source: String = file.get_as_text()
	file.close()

	var parser: JSON = JSON.new()
	_count_parse(path)
	if parser.parse(source) != OK:
		var position: Vector2i = JsonErrorPosition.locate(source)
		_json_errors[path] = "第 %d 行，第 %d 列：%s" % [position.x, position.y, parser.get_error_message()]
		return _failure(&"json_parse_failed", path, _json_errors[path])
	_json_values[path] = parser.data
	return GmgfResult.success(parser.data)


## 同步读取 .tres 或 .res。成功时交付共享的原始 Resource。
func load_resource(path: String) -> GmgfResult:
	if path.get_extension().to_lower() not in ["tres", "res"]:
		return _failure(&"unsupported_resource_format", path, "需要 .tres 或 .res 资源")
	if not _resources.has(path):
		if not ResourceLoader.exists(path):
			return _failure(&"resource_not_found", path, "资源路径不存在或不可用")
		_count_parse(path)
		_resources[path] = ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_IGNORE)

	var resource: Resource = _resources[path]
	if resource == null:
		return _failure(&"resource_load_failed", path, "Godot 无法读取或反序列化资源，请检查文件及依赖")
	return GmgfResult.success(resource)


## 返回该路径从进程启动以来实际交给解析器的次数。
func parse_count(path: String) -> int:
	return _parse_counts.get(path, 0)


## 释放指定路径的缓存；传入空字符串则清空共享缓存。保留累计计数。
func clear_cache(path: String = "") -> void:
	if path.is_empty():
		_json_values.clear()
		_json_errors.clear()
		_resources.clear()
	else:
		_json_values.erase(path)
		_json_errors.erase(path)
		_resources.erase(path)


static func _count_parse(path: String) -> void:
	_parse_counts[path] = _parse_counts.get(path, 0) + 1


static func _failure(code: StringName, path: String, reason: String) -> GmgfResult:
	var message: String = "%s：%s" % [path, reason]
	return GmgfResult.failure(code, message, [GmgfDiagnostic.new(code, message, path)])
