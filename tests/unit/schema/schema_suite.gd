extends RefCounted


## 经公共入口校验结果、数值规整、字段路径和容器所有权。
static func run(record: Callable) -> void:
	_expect_result(record)
	_expect_defaults(record)
	_expect_numeric_types(record)
	_expect_constraints(record)
	_expect_unknown_fields(record)
	_expect_nested_fields(record)
	_expect_all_errors(record)
	_expect_empty_schema(record)


static func _expect_result(record: Callable) -> void:
	var success: GmgfResult = GmgfResult.success(17)
	_expect(record, "成功结果", [success.ok, success.code, success.message, success.value, success.errors.size()],
		[true, &"ok", "", 17, 0])
	var failure: GmgfResult = GmgfResult.failure(&"fixture_error", "失败说明")
	_expect(record, "仅传码与说明的失败结果",
		[failure.ok, failure.code, failure.message, failure.value, failure.errors.size()],
		[false, &"fixture_error", "失败说明", null, 0])
	var diagnostic: GmgfDiagnostic = GmgfDiagnostic.new(&"fixture_error", "字段出错", "data.value")
	var diagnostics: Array[GmgfDiagnostic] = [diagnostic]
	failure = GmgfResult.failure(diagnostic.code, diagnostic.message, diagnostics)
	diagnostics.clear()
	_expect(record, "失败结果保存传入诊断", _diagnostic_rows(failure), [[&"fixture_error", "data.value"]])


static func _expect_defaults(record: Callable) -> void:
	var schema: GmgfSchema = GmgfSchema.new()
	_expect(record, "field 返回当前 Schema", schema.field("label", TYPE_STRING, true) == schema, true)
	schema.field("count", TYPE_INT, false, {"default": 3.0}).field(
		"settings", TYPE_DICTIONARY, false, {"default": {"values": [1]}}
	).field("optional", TYPE_STRING)
	var input: Dictionary = {"label": "示例"}
	var result: GmgfResult = schema.validate(input)
	_expect(record, "合法字典通过", [result.ok, result.code, result.errors.size()], [true, &"ok", 0])
	var output: Dictionary = _dictionary_value(result)
	_expect(record, "填入默认值并省略缺失的可选字段", output,
		{"label": "示例", "count": 3, "settings": {"values": [1]}})
	_expect(record, "数值默认值也规整为 int", type_string(typeof(output.get("count"))), "int")
	_expect(record, "填默认值后原始输入保持原样", input, {"label": "示例"})
	output["label"] = "已改"
	_expect(record, "结果字典可以独立修改", input.get("label"), "示例")
	var settings: Dictionary = output.get("settings", {})
	var values: Array = settings.get("values", [])
	values.append(9)
	var next: Dictionary = _dictionary_value(schema.validate(input))
	_expect(record, "下一次校验仍使用原始容器默认值", next.get("settings"), {"values": [1]})
	var missing: GmgfResult = schema.validate({})
	_expect(record, "缺必填字段的结果码", missing.code, &"missing_field")
	_expect(record, "缺必填字段的路径", _diagnostic_rows(missing), [[&"missing_field", "label"]])
	var wrong_type: GmgfResult = schema.validate({"label": 5})
	_expect(record, "字段类型不符的结果码", wrong_type.code, &"type_mismatch")
	_expect(record, "字段类型不符的路径", _diagnostic_rows(wrong_type), [[&"type_mismatch", "label"]])
	var required: GmgfSchema = GmgfSchema.new().field("label", TYPE_STRING, true, {"default": "预设"})
	_expect(record, "必填字段要求输入显式提供", _diagnostic_rows(required.validate({})), [[&"missing_field", "label"]])


static func _expect_numeric_types(record: Callable) -> void:
	var integers: GmgfSchema = GmgfSchema.new().field("quantity", TYPE_INT, true)
	var whole: GmgfResult = integers.validate({"quantity": 3.0})
	_expect(record, "整数值浮点数 3.0 通过", [whole.ok, whole.code], [true, &"ok"])
	var whole_value: Variant = _dictionary_value(whole).get("quantity")
	_expect(record, "3.0 规整为 int 3", [type_string(typeof(whole_value)), whole_value], ["int", 3])
	var from_json: Dictionary = JSON.parse_string('{"quantity":3}')
	var normalized_json: Variant = _dictionary_value(integers.validate(from_json)).get("quantity")
	_expect(record, "JSON 整数字面量从 float 规整为 int",
		[type_string(typeof(from_json["quantity"])), type_string(typeof(normalized_json)), normalized_json], ["float", "int", 3])
	var fraction: GmgfResult = integers.validate({"quantity": 3.5})
	_expect(record, "TYPE_INT 拒绝 3.5", [fraction.ok, fraction.code, _diagnostic_rows(fraction)],
		[false, &"type_mismatch", [[&"type_mismatch", "quantity"]]])
	var numeric_text: GmgfResult = integers.validate({"quantity": "3"})
	_expect(record, "TYPE_INT 拒绝字符串 3", [numeric_text.ok, numeric_text.code], [false, &"type_mismatch"])
	var overflow: GmgfResult = integers.validate({"quantity": 9223372036854775808.0})
	_expect(record, "TYPE_INT 拒绝超出 64 位整数范围的浮点数", overflow.code, &"type_mismatch")
	var minimum: GmgfResult = integers.validate({"quantity": -9223372036854775808.0})
	var minimum_value: Variant = _dictionary_value(minimum).get("quantity")
	_expect(record, "TYPE_INT 接受 64 位整数下界", [minimum.ok, type_string(typeof(minimum_value)), minimum_value],
		[true, "int", -9223372036854775807 - 1])
	var floats: GmgfSchema = GmgfSchema.new().field("quantity", TYPE_FLOAT, true)
	var promoted: GmgfResult = floats.validate({"quantity": 3})
	_expect(record, "TYPE_FLOAT 接受整数 3", [promoted.ok, promoted.code], [true, &"ok"])
	var promoted_value: Variant = _dictionary_value(promoted).get("quantity")
	_expect(record, "整数 3 提升为 float 3.0", [type_string(typeof(promoted_value)), promoted_value], ["float", 3.0])


static func _expect_constraints(record: Callable) -> void:
	var range_schema: GmgfSchema = GmgfSchema.new().field("size", TYPE_INT, true, {"min": 2, "max": 8})
	var low: GmgfResult = range_schema.validate({"size": -7})
	_expect(record, "小于下界", [low.code, _diagnostic_rows(low)],
		[&"out_of_range", [[&"out_of_range", "size"]]])
	var low_message: String = low.errors[0].message if not low.errors.is_empty() else ""
	record.call(low_message.contains("实际值 -7") and low_message.contains("下界为 2"),
		"下界诊断包含实际值和下界（实际 %s）" % low_message)
	var high: GmgfResult = range_schema.validate({"size": 14})
	_expect(record, "大于上界", [high.code, _diagnostic_rows(high)],
		[&"out_of_range", [[&"out_of_range", "size"]]])
	var high_message: String = high.errors[0].message if not high.errors.is_empty() else ""
	record.call(high_message.contains("实际值 14") and high_message.contains("上界为 8"),
		"上界诊断包含实际值和上界（实际 %s）" % high_message)
	_expect(record, "上下界都包含端点", [range_schema.validate({"size": 2}).ok, range_schema.validate({"size": 8}).ok],
		[true, true])
	var enum_schema: GmgfSchema = GmgfSchema.new().field("color", TYPE_STRING, true, {"enum": ["blue", "green"]})
	var outside: GmgfResult = enum_schema.validate({"color": "red"})
	_expect(record, "拒绝枚举外的值", [outside.code, _diagnostic_rows(outside)],
		[&"not_in_enum", [[&"not_in_enum", "color"]]])
	_expect(record, "允许枚举内的值", enum_schema.validate({"color": "green"}).ok, true)


static func _expect_unknown_fields(record: Callable) -> void:
	var schema: GmgfSchema = GmgfSchema.new().field("x", TYPE_INT, true)
	var input: Dictionary = {"x": 1, "score": 10, "demo": {"more": [2]}}
	var rejected: GmgfResult = schema.validate(input)
	_expect(record, "默认拒绝未知字段", rejected.code, &"unknown_field")
	_expect(record, "宿主字段和普通未知字段使用同一规则", _diagnostic_rows(rejected),
		[[&"unknown_field", "score"], [&"unknown_field", "demo"]])
	schema.field("x", TYPE_INT, true, {"allow_unknown": true})
	var allowed: GmgfResult = schema.validate(input)
	_expect(record, "根 Schema 打开 allow_unknown 后通过", [allowed.ok, allowed.code], [true, &"ok"])
	var output: Dictionary = _dictionary_value(allowed)
	_expect(record, "未知字段原样保留", output, input)
	var extra: Dictionary = output.get("demo", {})
	var extras: Array = extra.get("more", [])
	extras.append(3)
	_expect(record, "未知字段的嵌套容器也独立", input.get("demo"), {"more": [2]})
	var child: GmgfSchema = GmgfSchema.new().field("count", TYPE_INT, true, {"allow_unknown": true})
	schema.field("child", TYPE_DICTIONARY, true, {"element_schema": child})
	var nested: GmgfResult = schema.validate({"x": 1, "extra": 2, "child": {"count": 3, "extra": 4}})
	_expect(record, "嵌套字典的未知字段仍被拒绝", _diagnostic_rows(nested), [[&"unknown_field", "child.extra"]])
	_expect(record, "把子 Schema 直接作为根调用时允许未知字段",
		child.validate({"count": 3, "extra": 4}, "source").ok, true)


static func _expect_nested_fields(record: Callable) -> void:
	var attributes: GmgfSchema = GmgfSchema.new().field("attack", TYPE_INT, true)
	var item: GmgfSchema = GmgfSchema.new().field("name", TYPE_STRING, true).field("count", TYPE_INT, false, {"default": 1})
	var schema: GmgfSchema = GmgfSchema.new().field("attributes", TYPE_DICTIONARY, true, {"element_schema": attributes})
	schema.field("items", TYPE_ARRAY, true, {"element_schema": item})
	var invalid: GmgfResult = schema.validate({"attributes": {"attack": "4"}, "items": [{"name": "a"}, {"name": 2}]})
	var paths: Array = _diagnostic_rows(invalid)
	_expect(record, "嵌套字典错误路径", paths.slice(0, 1), [[&"type_mismatch", "attributes.attack"]])
	_expect(record, "嵌套数组索引和字段路径", paths.slice(1), [[&"type_mismatch", "items[1].name"]])
	var mixed: GmgfResult = schema.validate({"attributes": {"attack": 4}, "items": [17, {}]}, "source")
	_expect(record, "数组元素形状错误与后续字段错误都带前缀", _diagnostic_rows(mixed),
		[[&"not_a_dictionary", "source.items[0]"], [&"missing_field", "source.items[1].name"]])
	var typed_items: Array[int] = [5]
	var typed: GmgfResult = schema.validate({"attributes": {"attack": 4}, "items": typed_items})
	_expect(record, "类型化数组的非字典元素也返回诊断", _diagnostic_rows(typed),
		[[&"not_a_dictionary", "items[0]"]])
	var raw: Dictionary = {"attributes": {"attack": 5.0}, "items": [{"name": "a"}]}
	var output: GmgfResult = schema.validate(raw)
	_expect(record, "成功时返回校验后的子字典与数组元素", [output.ok, output.value],
		[true, {"attributes": {"attack": 5}, "items": [{"name": "a", "count": 1}]}])
	var raw_attributes: Dictionary = raw["attributes"]
	_expect(record, "嵌套输入保留原类型与原字段", [type_string(typeof(raw_attributes["attack"])), raw["items"]],
		["float", [{"name": "a"}]])


static func _expect_all_errors(record: Callable) -> void:
	var schema: GmgfSchema = GmgfSchema.new().field("a", TYPE_INT, true).field("b", TYPE_STRING, true)
	schema.field("c", TYPE_INT, true, {"max": 5})
	var errors: GmgfResult = schema.validate({"b": false, "c": 6})
	_expect(record, "一次校验收集三个错误", [errors.ok, errors.errors.size(), errors.value], [false, 3, null])
	_expect(record, "结果码取首条诊断且保留每个错误的路径", [errors.code, _diagnostic_rows(errors)],
		[&"missing_field", [[&"missing_field", "a"], [&"type_mismatch", "b"], [&"out_of_range", "c"]]])


static func _expect_empty_schema(record: Callable) -> void:
	var empty: GmgfSchema = GmgfSchema.new()
	var input: Dictionary = {"free": [9], 7: false}
	var accepted: GmgfResult = empty.validate(input)
	_expect(record, "空 Schema 接受任意字典", [accepted.ok, accepted.value], [true, input])
	_expect(record, "空 Schema 也接受空字典", empty.validate({}).ok, true)
	var rejected: GmgfResult = empty.validate([])
	_expect(record, "空 Schema 拒绝非字典并定位到根", [rejected.code, _diagnostic_rows(rejected)],
		[&"not_a_dictionary", [[&"not_a_dictionary", "$"]]])
	var schema: GmgfSchema = GmgfSchema.new().field("x", TYPE_INT)
	var non_string: GmgfResult = schema.validate({7: false, "a.b": 1})
	_expect(record, "未知非文本键和含点键可准确定位", _diagnostic_rows(non_string),
		[[&"unknown_field", "[7]"], [&"unknown_field", '["a.b"]']])
	var integer_keys: Dictionary[int, bool] = {7: false}
	_expect(record, "类型化字典的非文本键也报告未知字段", _diagnostic_rows(schema.validate(integer_keys)),
		[[&"unknown_field", "[7]"]])
	var named_keys: Dictionary[StringName, int] = {&"x": 3}
	var named_result: GmgfResult = schema.validate(named_keys)
	_expect(record, "StringName 键可以匹配声明", [named_result.ok, _dictionary_value(named_result).get("x")], [true, 3])


static func _dictionary_value(result: GmgfResult) -> Dictionary:
	return result.value if result.value is Dictionary else {}


static func _diagnostic_rows(result: GmgfResult) -> Array:
	var rows: Array = []
	for diagnostic: GmgfDiagnostic in result.errors:
		rows.append([diagnostic.code, diagnostic.subject])
	return rows


static func _expect(record: Callable, label: String, actual: Variant, expected: Variant) -> void:
	var observation: String = var_to_str(actual).replace("\n", " ").replace("\t", "")
	record.call(actual == expected, "%s（实际 %s）" % [label, observation])
