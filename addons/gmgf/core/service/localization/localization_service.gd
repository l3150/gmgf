class_name GmgfLocalizationService
extends RefCounted
## 按当前语言和回退顺序查询文本，记录全链未命中的键。

var _tables: Dictionary[StringName, Dictionary] = {}
var _language: StringName = &""
var _fallback_chain: Array[StringName] = []
var _missing_counts: Dictionary[StringName, int] = {}
var _placeholders: RegEx = RegEx.create_from_string(r"\{([^{}]+)\}")
var _disposed: bool = false


## 复制并登记文本表。重复语言返回 ERR_ALREADY_EXISTS 并保留原表。
## 空语言返回 ERR_INVALID_PARAMETER，键或文本类型不符返回 ERR_INVALID_DATA。
func add_table(lang: StringName, table: Dictionary) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if lang.is_empty():
		return ERR_INVALID_PARAMETER
	if _tables.has(lang):
		return ERR_ALREADY_EXISTS
	var entries: Dictionary[StringName, String] = {}
	for raw_key: Variant in table:
		var text: Variant = table[raw_key]
		if not (raw_key is String or raw_key is StringName) \
				or not (text is String or text is StringName):
			return ERR_INVALID_DATA
		entries[StringName(raw_key)] = String(text)
	_tables[lang] = entries
	return OK


## 切换当前语言。可以先选择语言，再登记对应文本表。
func set_language(lang: StringName) -> void:
	if not _disposed:
		_language = lang


## 返回当前语言，尚未选择语言时返回空名。
func language() -> StringName:
	return _language


## 复制调用方给出的有序回退链。
func set_fallback_chain(chain: Array[StringName]) -> void:
	if not _disposed:
		_fallback_chain = chain.duplicate()


## 返回回退链的独立副本。
func fallback_chain() -> Array[StringName]:
	return _fallback_chain.duplicate()


## 先查当前语言，再按顺序查回退链。全链未命中时记录次数并返回键。
func t(key: StringName, args: Dictionary = {}) -> String:
	if _disposed:
		return String(key)
	var table: Dictionary = _tables.get(_language, {})
	if table.has(key):
		return translate(table[key], args)
	for lang: StringName in _fallback_chain:
		table = _tables.get(lang, {})
		if table.has(key):
			return translate(table[key], args)
	_missing_counts[key] = _missing_counts.get(key, 0) + 1
	return String(key)


## 替换原文中有对应参数的 {name}，保留缺失项。参数值只插入一次。
func translate(text: String, args: Dictionary = {}) -> String:
	if _placeholders == null or args.is_empty():
		return text
	var result: String = ""
	var offset: int = 0
	for placeholder: RegExMatch in _placeholders.search_all(text):
		var name: String = placeholder.get_string(1)
		if args.has(name):
			var start: int = placeholder.get_start()
			result += text.substr(offset, start - offset) + str(args[name])
			offset = placeholder.get_end()
	return result + text.substr(offset)


## 按首次全链未命中的顺序返回去重后的键。
func missing_keys() -> Array[StringName]:
	return _missing_counts.keys()


## 返回该键自实例建立以来全链未命中的次数。
func missing_count(key: StringName) -> int:
	return _missing_counts.get(key, 0)


## 按登记顺序返回已有文本表的语言。
func languages() -> Array[StringName]:
	return _tables.keys()


## 返回指定语言的文本条目数，未登记时为零。
func keys_count(lang: StringName) -> int:
	if not _tables.has(lang):
		return 0
	return _tables[lang].size()


## 清空表、回退链和缺键记录，释放占位符解析器并关闭实例。
func dispose() -> void:
	_tables.clear()
	_language = &""
	_fallback_chain.clear()
	_missing_counts.clear()
	_placeholders = null
	_disposed = true
