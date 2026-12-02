extends RefCounted
## 加载 Demo 的动作定义并在整批通过后发布索引。


## 校验实际 JSON 文件。显式的 Profile 分值覆盖只应用于本轮索引的选中定义。
static func load_into(
	path: String, registry: GmgfDataRegistry, definition_id: String, power_override: int
) -> GmgfResult:
	var loaded: GmgfResult = GmgfDataLoader.new().load_json(path)
	if not loaded.ok:
		return loaded
	if not loaded.value is Array:
		return _invalid([GmgfDiagnostic.new(&"invalid_actions", "动作定义须为数组", path)])

	var schema: GmgfSchema = GmgfSchema.new()
	schema.field("id", TYPE_STRING, true)
	schema.field("power", TYPE_INT, true, {"min": 1, "max": GmgfDemoScore.MAX_SCORE})
	schema.field("label", TYPE_STRING, true)
	schema.field("cooldown", TYPE_FLOAT, false, {"min": 0.0})

	var definitions: Dictionary = {}
	var seen: Dictionary[String, bool] = {}
	var errors: Array[GmgfDiagnostic] = []
	var items: Array = loaded.value
	for index: int in range(items.size()):
		var subject: String = "%s:actions[%d]" % [path, index]
		var item: Variant = items[index]
		var checked: GmgfResult = schema.validate(item, subject)
		errors.append_array(checked.errors)
		if item is Dictionary and item.get("id") is String:
			var id: String = item["id"]
			if id.strip_edges().is_empty():
				errors.append(GmgfDiagnostic.new(&"invalid_id", "定义 ID 不能为空", subject + ".id"))
			elif seen.has(id):
				errors.append(GmgfDiagnostic.new(&"duplicate_id", "重复定义 ID " + id, subject + ".id"))
			else:
				seen[id] = true
				if checked.ok:
					var definition: Dictionary = checked.value
					if id == definition_id and power_override > 0:
						definition["power"] = power_override
					definition.make_read_only()
					definitions[id] = definition

	if not definition_id.is_empty() and not seen.has(definition_id):
		errors.append(GmgfDiagnostic.new(&"missing_definition", "缺少动作定义 " + definition_id, path))
	if not errors.is_empty():
		return _invalid(errors)
	return registry.register_many(definitions)


static func _invalid(errors: Array[GmgfDiagnostic]) -> GmgfResult:
	return GmgfResult.failure(errors[0].code, "动作定义校验失败", errors)
