extends RefCounted
## Extracts source-level dependencies using only the supplied project texts.

const _LAYER_PREFIXES: Dictionary = {
	"res://addons/gmgf/core/service/": "service",
	"res://addons/gmgf/core/": "core",
	"res://addons/gmgf/debug/": "core",
	"res://addons/gmgf/gameplay/": "gameplay",
	"res://addons/gmgf/kits/": "kits",
	"res://addons/gmgf/editor/": "editor",
	"res://examples/": "examples",
	"res://tests/": "tests_tools",
	"res://tools/": "tests_tools",
}
const _MATRIX: Dictionary = {
	"core": ["core", "service"],
	"service": ["core", "service"],
	"gameplay": ["core", "service", "gameplay"],
	"kits": ["core", "service", "gameplay", "kits"],
	"editor": ["core", "service", "editor"],
	"examples": ["core", "service", "gameplay", "kits", "editor", "examples"],
	"tests_tools": ["core", "service", "gameplay", "kits", "editor", "examples", "tests_tools"],
}
const _NATIVE_TYPES: String = (
	" void Variant bool int float String StringName NodePath RID Callable Signal Dictionary Array "
	+ "Vector2 Vector2i Rect2 Rect2i Vector3 Vector3i Transform2D Vector4 Vector4i Plane "
	+ "Quaternion AABB Basis Transform3D Projection Color "
	+ "PackedByteArray PackedInt32Array PackedInt64Array PackedFloat32Array PackedFloat64Array "
	+ "PackedStringArray PackedVector2Array PackedVector3Array PackedVector4Array PackedColorArray "
	+ "Object RefCounted Resource Script GDScript PackedScene MainLoop SceneTree "
	+ "Node Node2D Node3D CanvasItem CanvasLayer Control Container CenterContainer "
	+ "BoxContainer VBoxContainer HBoxContainer MarginContainer Panel PanelContainer "
	+ "Label RichTextLabel BaseButton Button CheckButton CheckBox LineEdit TextEdit "
	+ "Window Popup PopupPanel AcceptDialog ConfirmationDialog EditorPlugin EditorScript "
	+ "Timer AnimationPlayer AnimationTree AnimationNode AnimationNodeStateMachine "
	+ "Area2D Area3D CharacterBody2D CharacterBody3D RigidBody2D RigidBody3D "
	+ "StaticBody2D StaticBody3D Sprite2D Sprite3D Camera2D Camera3D Texture2D TextureRect "
	+ "FileAccess DirAccess ConfigFile RegEx RegExMatch JSON RandomNumberGenerator Logger "
)
# The lexer emits an entire quoted string before looking for comments or identifiers.
const _TOKEN_PATTERN: String = (
	"(?<string>\"\"\"(?:\\\\[\\s\\S]|(?!\"\"\"|\\\\)[\\s\\S])*\"\"\""
	+ "|'''(?:\\\\[\\s\\S]|(?!'''|\\\\)[\\s\\S])*'''"
	+ "|\"(?:\\\\[\\s\\S]|[^\"\\\\\\r\\n])*\"|'(?:\\\\[\\s\\S]|[^'\\\\\\r\\n])*')"
	+ "|#[^\\r\\n]*|\\s+|(?<name>[\\p{L}_][\\p{L}\\p{N}\\p{M}_]*)|->|[^\\s]"
)


class Token:
	var text: String
	var line: int
	var is_name: bool
	var is_string: bool

	func _init(value: String, row: int, name_token: bool, string_token: bool) -> void:
		text = value
		line = row
		is_name = name_token
		is_string = string_token

	func string_value() -> String:
		var quotes: int = 3 if text.begins_with("\"\"\"") or text.begins_with("'''") else 1
		return text.substr(quotes, text.length() - 2 * quotes).c_unescape()


class Scan:
	var edges: Array[Dictionary] = []
	var unresolved: Array[Dictionary] = []
	var classes: Dictionary = {}
	var duplicate_classes: Dictionary = {}

	func add_unresolved(path: String, line: int, kind: String, detail: String) -> void:
		unresolved.append({"from": path, "line": line, "kind": kind, "detail": detail})


## Returns edges, unresolved references and counts. Each input key counts as one file.
static func scan(sources: Dictionary) -> Dictionary:
	var state := Scan.new()
	var lexer: RegEx = RegEx.create_from_string(_TOKEN_PATTERN)
	var scripts: Dictionary = {}
	var paths: Array = sources.keys()
	paths.sort()
	for path: String in paths:
		if path.get_extension() != "gd":
			continue
		var tokens: Array[Token] = _tokenize(sources[path], lexer)
		scripts[path] = tokens
		_index_classes(path, tokens, state)
	for path: String in scripts:
		_scan_script(path, scripts[path], state)

	var resources: Dictionary = {}
	for edge: Dictionary in state.edges:
		var target: String = edge["to"]
		if target.get_extension() == "tres" and sources.has(target):
			resources[target] = true
	for path: String in resources:
		_scan_resource(path, _tokenize(sources[path], lexer), state)
	return {
		"edges": state.edges,
		"unresolved": state.unresolved,
		"stats": {"files": sources.size(), "edges": state.edges.size(), "unresolved": state.unresolved.size()},
	}


static func violations(result: Dictionary) -> Array:
	return result["edges"].filter(func(edge: Dictionary) -> bool: return not edge["ok"])


static func layer_of(path: String) -> String:
	var normalized: String = path.simplify_path()
	if normalized == "res://addons/gmgf/plugin.gd":
		return "editor"
	for prefix: String in _LAYER_PREFIXES:
		if normalized.begins_with(prefix):
			return _LAYER_PREFIXES[prefix]
	return "unknown"


static func allowed(source_layer: String, target_layer: String) -> bool:
	return target_layer in _MATRIX.get(source_layer, [])


static func describe_violation(edge: Dictionary) -> String:
	return "%s → %s | %s:%d → %s (%s)" % [
		edge["source_layer"], edge["target_layer"], edge["from"], edge["line"], edge["to"], edge["form"],
	]


static func _tokenize(source: String, lexer: RegEx) -> Array[Token]:
	var tokens: Array[Token] = []
	var line: int = 1
	for match_result: RegExMatch in lexer.search_all(source):
		var value: String = match_result.get_string()
		if not value.begins_with("#") and not value.strip_edges().is_empty():
			tokens.append(Token.new(value, line, match_result.get_start("name") >= 0,
				match_result.get_start("string") >= 0))
		line += value.count("\n")
	return tokens


static func _index_classes(path: String, tokens: Array[Token], state: Scan) -> void:
	for index: int in range(tokens.size() - 1):
		var name_token: Token = tokens[index + 1]
		if tokens[index].text != "class_name" or not name_token.is_name:
			continue
		var name: String = name_token.text
		if state.classes.has(name):
			var first: Dictionary = state.classes[name]
			state.duplicate_classes[name] = true
			state.add_unresolved(path, name_token.line, "duplicate_class",
				"%s (first declared at %s:%d)" % [name, first["path"], first["line"]])
		else:
			state.classes[name] = {"path": path, "line": name_token.line}


static func _scan_script(path: String, tokens: Array[Token], state: Scan) -> void:
	for index: int in tokens.size():
		var token: Token = tokens[index]
		match token.text:
			"preload", "load":
				_scan_load(path, tokens, index, state)
			"extends":
				_scan_extends(path, tokens, index + 1, state)
			"var", "const", "for":
				_scan_annotation(path, tokens, index + 1, state)
			"func", "signal":
				_scan_parameters(path, tokens, index + 1, state)
			"->":
				_scan_named_type(path, tokens, index + 1, "type_annotation", state)
			"as":
				_scan_named_type(path, tokens, index + 1, "cast", state)
			"is":
				var type_index: int = index + 1
				if _text_at(tokens, type_index) == "not":
					type_index += 1
				_scan_named_type(path, tokens, type_index, "is_check", state)
			"Array", "Dictionary":
				if _text_at(tokens, index + 1) == "[" and _text_at(tokens, index - 1) != ".":
					_scan_generic(path, tokens, index + 2, state)


static func _scan_load(path: String, tokens: Array[Token], index: int, state: Scan) -> void:
	if _text_at(tokens, index + 1) != "(" or _text_at(tokens, index - 1) == "func":
		return
	var qualified: bool = _text_at(tokens, index - 1) == "."
	if qualified and (_text_at(tokens, index - 2) != "ResourceLoader" or tokens[index].text != "load"):
		return
	var argument: int = index + 2
	if argument >= tokens.size():
		return
	var end: String = _text_at(tokens, argument + 1)
	if tokens[argument].is_string and (end == ")" or (qualified and end == ",")):
		_add_path(path, tokens[argument].string_value(), tokens[index].text, tokens[index].line, state)
	else:
		var name: String = "ResourceLoader.load" if qualified else tokens[index].text
		var detail: String = "%s(%s)" % [name, _first_argument(tokens, argument)]
		state.add_unresolved(path, tokens[index].line, "dynamic_load", detail)


static func _first_argument(tokens: Array[Token], index: int) -> String:
	var depth: int = 0
	var parts: PackedStringArray = []
	for cursor: int in range(index, tokens.size()):
		var value: String = tokens[cursor].text
		if depth == 0 and value in [",", ")"]:
			break
		if value in ["(", "[", "{"]:
			depth += 1
		elif value in [")", "]", "}"]:
			depth -= 1
		parts.append(value)
	return " ".join(parts)


static func _scan_extends(path: String, tokens: Array[Token], index: int, state: Scan) -> void:
	if index >= tokens.size():
		return
	if tokens[index].is_string:
		_add_path(path, tokens[index].string_value(), "extends_path", tokens[index].line, state)
	else:
		_scan_named_type(path, tokens, index, "extends_class", state)


static func _scan_annotation(path: String, tokens: Array[Token], index: int, state: Scan) -> void:
	if index < tokens.size() and tokens[index].is_name and _text_at(tokens, index + 1) == ":":
		_scan_named_type(path, tokens, index + 2, "type_annotation", state)


static func _scan_parameters(path: String, tokens: Array[Token], index: int, state: Scan) -> void:
	if index < tokens.size() and tokens[index].is_name:
		index += 1
	if _text_at(tokens, index) != "(":
		return
	_scan_annotation(path, tokens, index + 1, state)
	var depth: int = 0
	for cursor: int in range(index + 1, tokens.size()):
		match tokens[cursor].text:
			"(", "[", "{":
				depth += 1
			")", "]", "}":
				if depth == 0:
					return
				depth -= 1
			",":
				if depth == 0:
					_scan_annotation(path, tokens, cursor + 1, state)


static func _scan_named_type(path: String, tokens: Array[Token], index: int, form: String, state: Scan) -> void:
	if index >= tokens.size() or not tokens[index].is_name:
		return
	var token: Token = tokens[index]
	var name: String = token.text
	if _NATIVE_TYPES.contains(" " + name + " ") or state.duplicate_classes.has(name):
		return
	if state.classes.has(name):
		var target: String = state.classes[name]["path"]
		if target != path:
			_add_edge(path, target, form, token.line, state)
	elif form == "extends_class":
		state.add_unresolved(path, token.line, "unknown_class", name)


static func _scan_generic(path: String, tokens: Array[Token], index: int, state: Scan) -> void:
	_scan_named_type(path, tokens, index, "generic", state)
	while _text_at(tokens, index + 1) == "." and _text_at(tokens, index + 2) != "":
		index += 2
	if _text_at(tokens, index + 1) == ",":
		_scan_named_type(path, tokens, index + 2, "generic", state)


static func _scan_resource(path: String, tokens: Array[Token], state: Scan) -> void:
	var previous_line: int = 0
	for index: int in tokens.size():
		var token: Token = tokens[index]
		if token.line != previous_line and token.text == "[" and _text_at(tokens, index + 1) == "ext_resource":
			for cursor: int in range(index + 2, tokens.size()):
				if tokens[cursor].text in ["]", "["]:
					break
				if tokens[cursor].text == "path" and _text_at(tokens, cursor + 1) == "=":
					if cursor + 2 < tokens.size() and tokens[cursor + 2].is_string:
						var target: Token = tokens[cursor + 2]
						_add_path(path, target.string_value(), "res", target.line, state)
					break
		previous_line = token.line


static func _add_path(path: String, literal: String, form: String, line: int, state: Scan) -> void:
	if literal.begins_with("uid://"):
		state.add_unresolved(path, line, "resource_uid", literal)
		return
	var target: String = literal
	if not literal.is_absolute_path():
		target = path.get_base_dir().path_join(literal)
	_add_edge(path, target.simplify_path(), form, line, state)


static func _add_edge(path: String, target: String, form: String, line: int, state: Scan) -> void:
	var source_layer: String = layer_of(path)
	var target_layer: String = layer_of(target)
	state.edges.append({
		"from": path, "to": target, "form": form, "line": line,
		"source_layer": source_layer, "target_layer": target_layer,
		"ok": allowed(source_layer, target_layer),
	})


static func _text_at(tokens: Array[Token], index: int) -> String:
	if index >= 0 and index < tokens.size():
		return tokens[index].text
	return ""
