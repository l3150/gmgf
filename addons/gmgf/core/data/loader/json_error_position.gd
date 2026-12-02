extends RefCounted
## 在 JSON.parse 已失败的文本中定位错误记号，仅计算位置。

enum Expect { VALUE, END, KEY_OR_CLOSE, COLON, OBJECT_SEPARATOR, VALUE_OR_CLOSE, ARRAY_SEPARATOR }

# Godot 4.5 JSON 的嵌套上限与支持的数字形式。
const MAX_DEPTH: int = 1024
const NUMBER_PATTERN: String = "\\G-?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?"

var _source: String
var _offset: int = 0
var _error: int = -1
var _literal: String
var _number_pattern: RegEx = RegEx.create_from_string(NUMBER_PATTERN)


## 返回从 1 起算的行、列，列按 Unicode 码点计。
static func locate(source: String) -> Vector2i:
	var scan := new()
	scan._source = source
	var offset: int = scan._find_error()
	var prefix: String = source.left(offset)
	return Vector2i(prefix.count("\n") + 1, offset - prefix.rfind("\n"))


func _find_error() -> int:
	var pending: Array[Expect] = [Expect.END, Expect.VALUE]
	while not pending.is_empty():
		var expect: Expect = pending.pop_back()
		while _offset < _source.length() and _source.unicode_at(_offset) <= 32:
			_offset += 1
		var start: int = _offset
		var token: String = _read_token()
		if _error >= 0:
			return _error
		match expect:
			Expect.END:
				return start
			Expect.KEY_OR_CLOSE:
				if token == "}":
					continue
				if token != '"':
					return start
				pending.append(Expect.OBJECT_SEPARATOR)
				pending.append(Expect.VALUE)
				pending.append(Expect.COLON)
			Expect.COLON:
				if token != ":":
					return start
			Expect.OBJECT_SEPARATOR:
				if token == ",":
					pending.append(Expect.KEY_OR_CLOSE)
				elif token != "}":
					return start
			Expect.ARRAY_SEPARATOR:
				if token == ",":
					pending.append(Expect.VALUE_OR_CLOSE)
				elif token != "]":
					return start
			Expect.VALUE, Expect.VALUE_OR_CLOSE:
				if expect == Expect.VALUE_OR_CLOSE:
					if token == "]":
						continue
					pending.append(Expect.ARRAY_SEPARATOR)
				if pending.size() > MAX_DEPTH + 1:
					return start
				match token:
					"{":
						pending.append(Expect.KEY_OR_CLOSE)
					"[":
						pending.append(Expect.VALUE_OR_CLOSE)
					'"', "number":
						pass
					"literal":
						if _literal not in ["true", "false", "null"]:
							return start
					_:
						return start
	return _offset


func _read_token() -> String:
	if _offset >= _source.length():
		return ""
	var character: String = _source[_offset]
	if character in ["{", "}", "[", "]", ":", ","]:
		_offset += 1
		return character
	if character == '"':
		_read_string()
		return character
	var codepoint: int = _source.unicode_at(_offset)
	if character == "-" or (codepoint >= 48 and codepoint <= 57):
		var number: RegExMatch = _number_pattern.search(_source, _offset)
		if number != null:
			_offset = number.get_end()
		return "number"
	if _is_ascii_letter(codepoint):
		var start: int = _offset
		while _offset < _source.length() and _is_ascii_letter(_source.unicode_at(_offset)):
			_offset += 1
		_literal = _source.substr(start, _offset - start)
		return "literal"
	_error = _offset
	return ""


func _read_string() -> void:
	_offset += 1
	var lead_surrogate: int = -1
	while _offset < _source.length():
		var start: int = _offset
		var character: String = _source[_offset]
		_offset += 1
		if character == "\\":
			if _offset == _source.length():
				break
			var escape: String = _source[_offset]
			_offset += 1
			if escape == "u":
				if _offset + 4 > _source.length():
					break
				var digits: String = _source.substr(_offset, 4)
				for index: int in range(4):
					if digits[index] not in "0123456789abcdefABCDEF":
						_error = _offset + index
						return
				_offset += 4
				var codepoint: int = digits.hex_to_int()
				if codepoint >= 0xDC00 and codepoint <= 0xDFFF:
					if lead_surrogate == -1:
						_error = start
						return
					lead_surrogate = -1
					continue
				if codepoint >= 0xD800 and codepoint <= 0xDBFF and lead_surrogate == -1:
					lead_surrogate = start
					continue
			elif escape not in ['"', "\\", "/", "b", "f", "n", "r", "t"]:
				_error = _offset - 1
				return
		if lead_surrogate >= 0:
			_error = lead_surrogate
			return
		if character == '"':
			return
	_error = _source.length()


static func _is_ascii_letter(codepoint: int) -> bool:
	return (codepoint >= 65 and codepoint <= 90) or (codepoint >= 97 and codepoint <= 122)
