class_name GmgfDataRegistry
extends RefCounted
## 调用方拥有的同步定义索引。索引保留定义原引用。

var _definitions: Dictionary[String, Variant] = {}


## 校验并登记单条定义。成功时返回定义原引用。
func register(id: String, definition: Variant, schema: GmgfSchema = null) -> GmgfResult:
	var result: GmgfResult = _validate_entry(id, definition, schema)
	if result.ok:
		_definitions[id] = definition
	return result


## 校验整批后发布。部分模式允许发布合法项，有拒绝时仍返回失败和全部诊断。
## 全部成功时返回本次登记的 ID，顺序与输入一致。
func register_many(items: Dictionary, schema: GmgfSchema = null, allow_partial: bool = false) -> GmgfResult:
	var accepted: Dictionary[String, Variant] = {}
	var accepted_ids: PackedStringArray = []
	var diagnostics: Array[GmgfDiagnostic] = []
	var first_failure: GmgfResult
	for key: Variant in items:
		var result: GmgfResult = _validate_entry(key, items[key], schema)
		if result.ok:
			var id: String = String(key)
			accepted[id] = items[key]
			accepted_ids.append(id)
		else:
			if first_failure == null:
				first_failure = result
			diagnostics.append_array(result.errors)
	if first_failure == null or allow_partial:
		_definitions.merge(accepted)
	if first_failure != null:
		return GmgfResult.failure(first_failure.code, first_failure.message, diagnostics)
	return GmgfResult.success(accepted_ids)


## 返回 ID 是否已登记。
func has(id: String) -> bool:
	return _definitions.has(id)


## 返回按 ID 升序排列的当前索引快照。
func ids() -> PackedStringArray:
	var sorted: PackedStringArray = PackedStringArray(_definitions.keys())
	sorted.sort()
	return sorted


## 返回索引中的定义数量。
func count() -> int:
	return _definitions.size()


## 释放索引持有的全部定义引用。
func clear() -> void:
	_definitions.clear()


## 为原生 Object.get(id) 提供定义查询。用 has(id) 判断 ID 是否已登记。
func _get(property: StringName) -> Variant:
	return _definitions.get(String(property))


func _validate_entry(key: Variant, definition: Variant, schema: GmgfSchema) -> GmgfResult:
	if not (key is String or key is StringName) or String(key).is_empty():
		var subject: String = "[%s]" % var_to_str(key)
		var message: String = "定义 ID 必须是非空字符串"
		return GmgfResult.failure(&"invalid_id", message, [GmgfDiagnostic.new(&"invalid_id", message, subject)])

	var id: String = String(key)
	var path: String = id if id.is_valid_identifier() else "[%s]" % var_to_str(id)
	var diagnostics: Array[GmgfDiagnostic] = []
	if has(id):
		var message: String = "定义 ID 已登记：%s" % id
		diagnostics.append(GmgfDiagnostic.new(&"duplicate_id", message, path))
	if schema != null:
		var validation: GmgfResult = schema.validate(definition, path)
		diagnostics.append_array(validation.errors)
	if not diagnostics.is_empty():
		var first: GmgfDiagnostic = diagnostics[0]
		if first.code == &"duplicate_id":
			return GmgfResult.failure(first.code, first.message, diagnostics)
		return GmgfResult.failure(&"schema_invalid", "定义 %s 校验失败" % id, diagnostics)
	return GmgfResult.success(definition)
