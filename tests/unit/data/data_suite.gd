extends RefCounted
## 从任务入口验证文件读取、缓存、Schema 校验与索引发布。

const DEFINITIONS: String = "res://tests/support/data_fixtures/definitions.json"
const NULL_DEFINITION: String = "res://tests/support/data_fixtures/null_definition.json"
const BAD_TOKEN: String = "res://tests/support/data_fixtures/invalid_token.json"
const BAD_SEPARATOR: String = "res://tests/support/data_fixtures/missing_separator.json"
const BAD_ESCAPE: String = "res://tests/support/data_fixtures/invalid_escape.json"
const BAD_MULTILINE_TOKEN: String = "res://tests/support/data_fixtures/unexpected_multiline_token.json"
const RESOURCE: String = "res://tests/support/data_fixtures/definition.tres"
const MISSING_JSON: String = "res://tests/support/data_fixtures/missing.json"
const MISSING_RESOURCE: String = "res://tests/support/data_fixtures/missing.tres"


static func run(record: Callable) -> void:
	var loader: GmgfDataLoader = GmgfDataLoader.new()
	var json: GmgfResult = _load_json(loader, record)
	var resource: GmgfResult = _load_resource(loader, record)
	_register(json.value, resource.value, record)
	_register_many(record)
	_clear_cache(loader, json.value, resource.value, record)


static func _load_json(loader: GmgfDataLoader, record: Callable) -> GmgfResult:
	var first: GmgfResult = loader.load_json(DEFINITIONS)
	record.call(first.ok, "合法 JSON 加载成功")
	record.call(first.value is Dictionary, "合法 JSON 的值为 Dictionary")
	record.call(loader.parse_count(DEFINITIONS) == 1, "首次加载后解析次数为 1")
	var another_loader: GmgfDataLoader = GmgfDataLoader.new()
	var second: GmgfResult = loader.load_json(DEFINITIONS)
	record.call(second.ok and is_same(first.value, second.value), "同路径二次加载返回同一字典")
	record.call(is_same(first.value, another_loader.load_json(DEFINITIONS).value), "不同加载器共享同一字典")
	record.call(loader.parse_count(DEFINITIONS) == 1, "缓存命中后解析次数仍为 1")

	var missing: GmgfResult = loader.load_json(MISSING_JSON)
	record.call(not missing.ok and missing.code == &"file_open_failed", "缺失 JSON 返回文件打开失败")
	record.call(missing.errors.size() == 1 and missing.errors[0].subject == MISSING_JSON,
		"缺失 JSON 的诊断定位文件（实际 %s）" % missing.message)
	record.call(loader.parse_count(MISSING_JSON) == 0, "缺失文件没有进入解析器")

	_check_json_error(loader, BAD_TOKEN, 3, 12, "Unexpected character", record)
	_check_json_error(loader, BAD_SEPARATOR, 3, 3, "Expected '}' or ','", record)
	_check_json_error(loader, BAD_ESCAPE, 2, 12, "Invalid escape sequence", record)
	_check_json_error(loader, BAD_MULTILINE_TOKEN, 2, 8, "Expected ':'", record)
	var failed_again: GmgfResult = loader.load_json(BAD_TOKEN)
	record.call(not failed_again.ok and loader.parse_count(BAD_TOKEN) == 1, "坏 JSON 复读沿用首次诊断")

	var null_root: GmgfResult = loader.load_json(NULL_DEFINITION)
	record.call(null_root.ok and null_root.value == null, "合法 JSON 可以使用 null 根值")
	record.call(loader.load_json(NULL_DEFINITION).ok, "缓存命中时 null 仍为合法根值")
	record.call(loader.parse_count(DEFINITIONS) == 1 and loader.parse_count(NULL_DEFINITION) == 1,
		"不同 JSON 路径的解析次数独立且各为 1")
	return first


static func _check_json_error(
	loader: GmgfDataLoader, path: String, line: int, column: int, native_error: String, record: Callable
) -> void:
	var result: GmgfResult = loader.load_json(path)
	record.call(not result.ok and result.code == &"json_parse_failed",
		"坏 JSON 记录语法失败（实际 %s）" % result.message)
	var expected_message: String = "%s：第 %d 行，第 %d 列：%s" % [path, line, column, native_error]
	record.call(result.errors.size() == 1 and result.errors[0].subject == path
		and result.errors[0].message == expected_message,
		"坏 JSON 定位和 Godot 原始错误（实际 %s）" % result.message)


static func _load_resource(loader: GmgfDataLoader, record: Callable) -> GmgfResult:
	var result: GmgfResult = loader.load_resource(RESOURCE)
	record.call(result.ok and result.value is Resource, ".tres 文件加载为 Resource")
	record.call(result.value is Curve and result.value.max_value == 10.0, "资源类型为 Curve，保留导出值")
	var again: GmgfResult = loader.load_resource(RESOURCE)
	record.call(again.ok and is_same(result.value, again.value), "同路径再次加载返回同一资源")
	record.call(loader.parse_count(RESOURCE) == 1, "资源缓存命中后解析次数仍为 1")
	var missing: GmgfResult = loader.load_resource(MISSING_RESOURCE)
	record.call(not missing.ok and missing.code == &"resource_not_found", "缺失资源返回失败及原因")
	record.call(missing.errors.size() == 1 and missing.errors[0].subject == MISSING_RESOURCE,
		"缺失资源的诊断给出路径（实际 %s）" % missing.message)
	record.call(loader.parse_count(MISSING_RESOURCE) == 0, "缺失资源未进入加载器")
	var unsupported: GmgfResult = loader.load_resource(DEFINITIONS)
	record.call(not unsupported.ok and unsupported.code == &"unsupported_resource_format",
		"资源加载入口拒绝 JSON 格式")
	return result


static func _register(definition: Variant, resource: Variant, record: Callable) -> void:
	var registry: GmgfDataRegistry = GmgfDataRegistry.new()
	var schema: GmgfSchema = _definition_schema()
	var first: GmgfResult = registry.register("beta", definition, schema)
	record.call(first.ok and is_same(first.value, definition), "校验通过后返回原始定义引用")
	record.call(registry.has("beta"), "has 找到登记 ID")
	record.call(is_same(registry.get("beta"), definition), "get 返回登记定义的原引用")
	record.call(definition is Dictionary and definition.get("power") is float
		and not definition.has("enabled"), "登记保留 JSON 数值类型且未写回 Schema 默认值")
	record.call(registry.register("alpha", resource).ok, "无 Schema 时可登记 Resource")
	record.call(resource is Resource and is_same(registry.get("alpha"), resource), "索引返回 Resource 原引用")
	record.call(registry.count() == 2, "count 返回 2 条登记")
	record.call(registry.ids() == PackedStringArray(["alpha", "beta"]),
		"ids 按升序返回（实际 %s）" % var_to_str(registry.ids()))
	record.call(registry.get("absent") == null, "get 对未登记 ID 返回 null")
	record.call(not registry.has("absent"), "has 对未登记 ID 返回 false")

	var duplicate: GmgfResult = registry.register("beta", {"id": "beta", "power": 2}, schema)
	record.call(not duplicate.ok and duplicate.code == &"duplicate_id", "重复 ID 返回 duplicate_id")
	record.call(duplicate.errors.size() == 1 and duplicate.errors[0].subject == "beta", "重复 ID 诊断定位 ID")
	record.call(is_same(registry.get("beta"), definition) and registry.count() == 2, "重复 ID 保留第一次的定义")
	var invalid_duplicate: GmgfResult = registry.register("beta", {"id": "beta", "power": "2"}, schema)
	record.call(invalid_duplicate.code == &"duplicate_id" and invalid_duplicate.errors.size() == 2
		and _has_error(invalid_duplicate, &"type_mismatch", "beta.power"), "重复项仍收集定义校验错误")
	var invalid: GmgfResult = registry.register("bad", {"id": "bad", "power": "3"}, schema)
	record.call(not invalid.ok and invalid.code == &"schema_invalid", "非法定义返回 schema_invalid")
	record.call(_has_error(invalid, &"type_mismatch", "bad.power"), "非法定义定位到 bad.power")
	record.call(not registry.has("bad"), "非法定义没有进入索引")
	var unknown: GmgfResult = registry.register("foreign", {"id": "foreign", "power": 3, "score": 7},
		GmgfSchema.new().field("id", TYPE_STRING, true).field("power", TYPE_INT, true))
	record.call(_has_error(unknown, &"unknown_field", "foreign.score"), "Schema 对未声明的宿主字段报 unknown_field")
	record.call(not registry.has("foreign"), "带有未知字段的定义没有进入索引")
	registry.clear()
	record.call(registry.count() == 0 and registry.ids().is_empty() and registry.get("beta") == null, "clear 清空索引")


static func _register_many(record: Callable) -> void:
	var registry: GmgfDataRegistry = GmgfDataRegistry.new()
	var schema: GmgfSchema = _definition_schema()
	var first: Dictionary = {"id": "alpha", "power": 2}
	var last: Dictionary = {"id": "omega", "power": 5}
	var items: Dictionary = {"alpha": first, "bad": {"id": "bad", "power": "5"}, "omega": last}

	var atomic: GmgfResult = registry.register_many(items, schema)
	record.call(not atomic.ok and atomic.code == &"schema_invalid", "整批校验有非法项时返回失败")
	record.call(registry.count() == 0 and registry.ids().is_empty(), "默认全有或全无")
	record.call(atomic.errors.size() == 1 and _has_error(atomic, &"type_mismatch", "bad.power"),
		"整批失败收集非法项的字段诊断")

	var partial: GmgfResult = registry.register_many(items, schema, true)
	record.call(not partial.ok and partial.errors.size() == 1, "部分登记仍报告一条拒绝诊断")
	record.call(registry.count() == 2 and not registry.has("bad"), "部分登记只发布两条合法项")
	record.call(is_same(registry.get("alpha"), first) and is_same(registry.get("omega"), last),
		"部分登记保留两条原始引用")

	var invalid_batch: Dictionary = {
		"alpha": {"id": "alpha", "power": 9},
		"next": {"id": "next", "power": 6},
		"wrong": {"power": "6"},
		7: {"id": "numeric", "power": 3},
	}
	var all_errors: GmgfResult = registry.register_many(invalid_batch, schema)
	record.call(not all_errors.ok and all_errors.code == &"duplicate_id" and all_errors.errors.size() == 4,
		"整批收集重复 ID、两个字段错误和非法键")
	record.call(_has_error(all_errors, &"duplicate_id", "alpha")
		and _has_error(all_errors, &"missing_field", "wrong.id")
		and _has_error(all_errors, &"type_mismatch", "wrong.power")
		and _has_error(all_errors, &"invalid_id", "[7]"), "批次诊断保留每个错误的码与位置")
	record.call(registry.count() == 2 and not registry.has("next") and is_same(registry.get("alpha"), first),
		"整批失败保留既有索引与定义")

	var success: GmgfResult = registry.register_many({&"next": invalid_batch["next"]}, schema)
	record.call(success.ok and success.errors.is_empty() and success.value == PackedStringArray(["next"]),
		"全合法批次返回本次已登记的 ID")
	record.call(registry.ids() == PackedStringArray(["alpha", "next", "omega"]), "全合法批次发布到索引")


static func _clear_cache(loader: GmgfDataLoader, previous_json: Variant, previous_resource: Variant, record: Callable) -> void:
	loader.clear_cache(DEFINITIONS)
	var json: GmgfResult = loader.load_json(DEFINITIONS)
	record.call(json.ok and not is_same(json.value, previous_json) and loader.parse_count(DEFINITIONS) == 2,
		"清除单个 JSON 路径后重新解析并累计计数")
	record.call(is_same(previous_resource, loader.load_resource(RESOURCE).value) and loader.parse_count(RESOURCE) == 1,
		"清除 JSON 路径保留其他路径的缓存")
	loader.clear_cache()
	var resource: GmgfResult = loader.load_resource(RESOURCE)
	record.call(resource.ok and not is_same(previous_resource, resource.value) and loader.parse_count(RESOURCE) == 2,
		"全清后重新加载资源并累计计数")
	record.call(not loader.load_json(BAD_TOKEN).ok and loader.parse_count(BAD_TOKEN) == 2, "全清也释放坏 JSON 的缓存")


static func _definition_schema() -> GmgfSchema:
	return GmgfSchema.new().field("id", TYPE_STRING, true).field("power", TYPE_INT, true).field(
		"enabled", TYPE_BOOL, false, {"default": true})


static func _has_error(result: GmgfResult, code: StringName, subject: String) -> bool:
	for diagnostic: GmgfDiagnostic in result.errors:
		if diagnostic.code == code and diagnostic.subject == subject:
			return true
	return false
