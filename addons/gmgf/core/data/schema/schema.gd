class_name GmgfSchema
extends RefCounted
## 按声明的字段规则校验字典并收集带完整路径的诊断。

var _fields: Dictionary[String, Dictionary] = {}


## 声明或替换字段规则并返回当前 Schema。规则选项在注册时复制。
## 子 Schema 用于字典值或数组里的每个字典元素。
func field(name: String, type: int, required: bool = false, options: Dictionary = {}) -> GmgfSchema:
	_fields[name] = {"type": type, "required": required, "options": options.duplicate(true)}
	return self


## 校验字典。成功时返回独立容器，失败时返回全部诊断并以首条的码为结果码。
## path 是本次校验的定位前缀，例如某个数据定义的来源。
func validate(value: Variant, path: String = "") -> GmgfResult:
	var errors: Array[GmgfDiagnostic] = []
	var normalized: Dictionary = _validate_dictionary(value, path, true, errors)
	if errors.is_empty():
		return GmgfResult.success(normalized)
	return GmgfResult.failure(errors[0].code, errors[0].message, errors)


func _validate_dictionary(
	value: Variant, path: String, is_root: bool, errors: Array[GmgfDiagnostic]
) -> Dictionary:
	if not value is Dictionary:
		var subject: String = "$" if path.is_empty() else path
		errors.append(GmgfDiagnostic.new(GmgfResult.NOT_A_DICTIONARY,
			"需要 Dictionary，实际为 %s" % type_string(typeof(value)), subject))
		return {}
	var input: Dictionary = value
	if _fields.is_empty():
		return input.duplicate(true)

	var key_type: int = input.get_typed_key_builtin()
	var supports_field_names: bool = key_type == TYPE_NIL or key_type == TYPE_STRING or key_type == TYPE_STRING_NAME
	var normalized: Dictionary = {}
	var allow_unknown: bool = false
	for name: String in _fields:
		var rule: Dictionary = _fields[name]
		var options: Dictionary = rule["options"]
		if is_root and options.get("allow_unknown", false) == true:
			allow_unknown = true
		var subject: String = _field_path(path, name)
		if supports_field_names and input.has(name):
			normalized[name] = _validate_field(input[name], rule["type"], options, subject, errors)
		elif rule["required"]:
			errors.append(GmgfDiagnostic.new(GmgfResult.MISSING_FIELD, "缺少必填字段", subject))
		elif options.has("default"):
			normalized[name] = _validate_field(options["default"], rule["type"], options, subject, errors)

	for key: Variant in input:
		if (key is String or key is StringName) and _fields.has(String(key)):
			continue
		if allow_unknown:
			normalized[key] = _copy_container(input[key])
		else:
			errors.append(GmgfDiagnostic.new(GmgfResult.UNKNOWN_FIELD, "未声明的字段", _field_path(path, key)))
	return normalized


func _validate_field(
	value: Variant, type: int, options: Dictionary, path: String, errors: Array[GmgfDiagnostic]
) -> Variant:
	if type == TYPE_FLOAT and value is int:
		value = float(value)
	elif type == TYPE_INT and value is float:
		var number: float = value
		# 浮点值必须能精确转成有符号 64 位整数。上界本身已超出范围。
		if number >= -9223372036854775808.0 and number < 9223372036854775808.0 and floorf(number) == number:
			value = int(number)

	if typeof(value) != type:
		errors.append(GmgfDiagnostic.new(GmgfResult.TYPE_MISMATCH,
			"需要 %s，实际为 %s（%s）" % [type_string(type), type_string(typeof(value)), var_to_str(value)], path))
		return null

	if type == TYPE_INT or type == TYPE_FLOAT:
		if options.has("min") and not (value >= options["min"]):
			errors.append(GmgfDiagnostic.new(GmgfResult.OUT_OF_RANGE,
				"实际值 %s 小于下界或不可比较，下界为 %s" % [var_to_str(value), var_to_str(options["min"])], path))
		if options.has("max") and not (value <= options["max"]):
			errors.append(GmgfDiagnostic.new(GmgfResult.OUT_OF_RANGE,
				"实际值 %s 大于上界或不可比较，上界为 %s" % [var_to_str(value), var_to_str(options["max"])], path))
	if options.has("enum"):
		var allowed: Array = options["enum"]
		if not allowed.has(value):
			errors.append(GmgfDiagnostic.new(GmgfResult.NOT_IN_ENUM,
				"实际值 %s 不在枚举 %s 中" % [var_to_str(value), var_to_str(allowed)], path))

	var child: GmgfSchema = options.get("element_schema")
	if child != null:
		if value is Dictionary:
			return child._validate_dictionary(value, path, false, errors)
		if value is Array:
			var elements: Array = []
			for index: int in range(value.size()):
				var item_path: String = "%s[%d]" % [path, index]
				elements.append(child._validate_dictionary(value[index], item_path, false, errors))
			return elements
	return _copy_container(value)


static func _field_path(parent: String, key: Variant) -> String:
	if (key is String or key is StringName) and String(key).is_valid_identifier():
		var name: String = String(key)
		return name if parent.is_empty() else "%s.%s" % [parent, name]
	return "%s[%s]" % [parent, var_to_str(key)]


static func _copy_container(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value
