extends RefCounted
## 存档 JSON 的数字保真、字段校验与完整性校验。

const _CHECKSUM_PREFIX: String = "{\"checksum\":\""
const _CHECKSUM_END: String = "\","
const _CHECKSUM_LENGTH: int = 64
const _MAX_DEPTH: int = 256
const _MODULE_DATA_DEPTH: int = 3
const _MAX_FLOAT_BITS: int = 0x7fefffffffffffff
const _TOKEN_PATTERN: String = r'"(?:\\.|[^"\\])*"|(?<number>-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)'

var _tokens: RegEx = RegEx.create_from_string(_TOKEN_PATTERN)
var _control_characters: RegEx = RegEx.create_from_string(r"[\x00-\x1f]")
var _parse_count: int = 0


## 将信封编码为 JSON，校验和覆盖移除 checksum 字段后的 UTF-8 正文。
func encode(envelope: Dictionary, path: String) -> GmgfResult:
	var errors: Array[GmgfDiagnostic] = []
	var body: String = _encode_value(envelope, path, 0, [], errors)
	if not errors.is_empty():
		return GmgfResult.failure(errors[0].code, errors[0].message, errors)
	return GmgfResult.success(_CHECKSUM_PREFIX + body.sha256_text() + _CHECKSUM_END + body.substr(1))


## 校验单个模块快照，收集数据树中全部无法序列化的字段。
func validate_data(data: Variant, path: String) -> Array[GmgfDiagnostic]:
	var errors: Array[GmgfDiagnostic] = []
	_encode_value(data, path, _MODULE_DATA_DEPTH, [], errors)
	return errors


## 解析一次并核对正文。Godot 将所有 JSON 数字读成 float，按原始字面量恢复 int。
func decode(source: String) -> GmgfResult:
	var parser: JSON = JSON.new()
	_parse_count += 1
	if parser.parse(source) != OK:
		return GmgfResult.failure(&"json_parse_failed", "第 %d 行：%s" % [
			parser.get_error_line() + 1, parser.get_error_message(),
		])
	if not parser.data is Dictionary:
		return GmgfResult.failure(&"invalid_envelope", "存档根值必须是字典")

	if not verify_checksum(source):
		return GmgfResult.failure(&"checksum_mismatch", "checksum 校验和不符")

	var numbers: PackedStringArray = []
	for token: RegExMatch in _tokens.search_all(source):
		var literal: String = token.get_string("number")
		if not literal.is_empty():
			numbers.append(literal)
	var cursor: Array[int] = [0]
	var errors: Array[GmgfDiagnostic] = []
	var envelope: Dictionary = parser.data
	_restore_numbers(envelope, "", 0, numbers, cursor, errors)
	if cursor[0] != numbers.size():
		_add_error(errors, &"invalid_number", "$", "数字字面量与解析结果不一致")
	return GmgfResult.success({"document": envelope, "errors": errors})


## 重算磁盘正文的校验和，保持原始字节的完整性检查与解析相互独立。
func verify_checksum(source: String) -> bool:
	var checksum_end: int = _CHECKSUM_PREFIX.length() + _CHECKSUM_LENGTH
	var body: String = "{" + source.substr(checksum_end + _CHECKSUM_END.length())
	var expected: String = _CHECKSUM_PREFIX + body.sha256_text() + _CHECKSUM_END
	return source.begins_with(expected)


func _encode_value(
	value: Variant, path: String, depth: int, ancestors: Array, errors: Array[GmgfDiagnostic]
) -> String:
	match typeof(value):
		TYPE_DICTIONARY, TYPE_ARRAY:
			if depth >= _MAX_DEPTH:
				_add_error(errors, &"invalid_data", path, "JSON 容器嵌套过深")
				return ""
			for parent: Variant in ancestors:
				if is_same(parent, value):
					_add_error(errors, &"invalid_data", path, "JSON 容器存在循环引用")
					return ""

			ancestors.append(value)
			var text: String = _encode_container(value, path, depth, ancestors, errors)
			ancestors.pop_back()
			return text
		TYPE_FLOAT:
			var literal: String = _float_literal(value)
			if not is_finite(value) or _recover_float(literal, literal.to_float()) != value:
				_add_error(errors, &"invalid_number", path, "数字超出可无损读回的 JSON 范围")
			return literal
		TYPE_STRING:
			return _quote(value)
		TYPE_NIL, TYPE_BOOL, TYPE_INT:
			return JSON.stringify(value)
		_:
			_add_error(errors, &"invalid_data", path, "JSON 无法保存类型 %s，请导出必要数据或稳定 ID" % type_string(typeof(value)))
			return ""


func _encode_container(
	value: Variant, path: String, depth: int, ancestors: Array, errors: Array[GmgfDiagnostic]
) -> String:
	var fields: PackedStringArray = []
	if value is Array:
		for index: int in range(value.size()):
			fields.append(_encode_value(value[index], "%s[%d]" % [path, index], depth + 1, ancestors, errors))
		return "[" + ",".join(fields) + "]"

	var keys: Array[String] = []
	for key: Variant in value:
		if key is String:
			keys.append(key)
		else:
			_add_error(errors, &"invalid_data", path + "[%s]" % type_string(typeof(key)), "JSON 字典键必须为字符串")
	keys.sort()
	for key: String in keys:
		var field: Variant = value[key]
		var field_path: String = _field_path(path, key)
		if depth >= _MODULE_DATA_DEPTH:
			_check_instance_id(key, field, field_path, errors)
		fields.append(_quote(key) + ":" + _encode_value(field, field_path, depth + 1, ancestors, errors))
	return "{" + ",".join(fields) + "}"


func _restore_numbers(
	value: Variant, path: String, depth: int, numbers: PackedStringArray, cursor: Array[int],
	errors: Array[GmgfDiagnostic]
) -> Variant:
	if depth >= _MAX_DEPTH and (value is Dictionary or value is Array):
		_add_error(errors, &"invalid_data", path, "JSON 容器嵌套过深")
		return value
	if value is Dictionary:
		# Godot 字典保留 JSON 的插入顺序，数字 token 按相同顺序消费。
		for key: String in value:
			var field_path: String = _field_path(path, key)
			if depth >= _MODULE_DATA_DEPTH:
				_check_instance_id(key, value[key], field_path, errors)
			value[key] = _restore_numbers(value[key], field_path, depth + 1, numbers, cursor, errors)
	elif value is Array:
		for index: int in range(value.size()):
			value[index] = _restore_numbers(value[index], "%s[%d]" % [path, index], depth + 1, numbers, cursor, errors)
	elif value is float:
		if cursor[0] >= numbers.size():
			_add_error(errors, &"invalid_number", path, "找不到数字字面量")
			return value
		var literal: String = numbers[cursor[0]]
		cursor[0] += 1
		if literal.is_valid_int():
			var integer: int = literal.to_int()
			if str(integer) != literal and literal != "-0":
				_add_error(errors, &"invalid_number", path, "整数超出 64 位范围")
			return integer
		var number: float = _recover_float(literal, value)
		if not is_finite(number):
			_add_error(errors, &"invalid_number", path, "数字超出可读范围")
		return number
	return value


func _quote(value: String) -> String:
	var quoted: String = JSON.stringify(value)
	var pieces: PackedStringArray = []
	var start: int = 0
	# Godot 不转义全部 C0 控制字符，补齐标准 JSON 的转义。
	for character: RegExMatch in _control_characters.search_all(quoted):
		var offset: int = character.get_start()
		pieces.append(quoted.substr(start, offset - start))
		pieces.append("\\u%04x" % quoted.unicode_at(offset))
		start = character.get_end()
	if start == 0:
		return quoted
	pieces.append(quoted.substr(start))
	return "".join(pieces)


func _float_literal(value: float) -> String:
	var literal: String = String.num_scientific(value)
	if not "." in literal and not "e" in literal:
		literal += ".0"
	return literal


func _recover_float(literal: String, approximate: float) -> float:
	if is_finite(approximate) and _float_literal(approximate) == literal:
		return approximate
	var magnitude: float = absf(approximate)
	var exponent_start: int = literal.find("e")
	if exponent_start >= 0:
		var exponent: int = literal.substr(exponent_start + 1).to_int()
		# 缓和原生解析器对极小指数的直接下溢，再从相邻浮点值恢复字面量。
		if exponent < -290:
			var scaled: String = literal.left(exponent_start + 1) + str(exponent + 128)
			magnitude = absf(scaled.to_float() * 1e-128)
	else:
		var digits: String = literal.trim_prefix("-")
		if digits.begins_with("0."):
			var first: int = 2
			while first < digits.length() and digits[first] == "0":
				first += 1
			if first < digits.length():
				# 前导零占用了原生解析器的有效位预算，先转换为科学计数法。
				var normalized: String = "%s.%se%d" % [digits[first], digits.substr(first + 1), 1 - first]
				magnitude = normalized.to_float()

	var bits: PackedByteArray = PackedByteArray()
	bits.resize(8)
	bits.encode_double(0, magnitude)
	var center: int = mini(bits.decode_s64(0), _MAX_FLOAT_BITS)
	var sign_value: float = -1.0 if literal.begins_with("-") else 1.0
	# 原生读取可能舍入到相邻值。写入时使用同一规则检查可逆性。
	for offset: int in range(-8, 9):
		var candidate_bits: int = center + offset
		if candidate_bits < 0 or candidate_bits > _MAX_FLOAT_BITS:
			continue
		bits.encode_s64(0, candidate_bits)
		var candidate: float = bits.decode_double(0) * sign_value
		if _float_literal(candidate) == literal:
			return candidate
	return approximate


func _check_instance_id(
	key: String, value: Variant, path: String, errors: Array[GmgfDiagnostic]
) -> void:
	if key == "instance_id" and not value is String:
		_add_error(errors, &"invalid_data", path, "instance_id 必须是稳定字符串")


func _field_path(parent: String, key: String) -> String:
	if not key.is_valid_identifier():
		return parent + "[" + _quote(key) + "]"
	return key if parent.is_empty() else parent + "." + key


func _add_error(errors: Array[GmgfDiagnostic], code: StringName, path: String, reason: String) -> void:
	errors.append(GmgfDiagnostic.new(code, "%s：%s" % [path, reason], path))
