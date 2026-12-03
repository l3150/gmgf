class_name GmgfTagSet
extends RefCounted
## 单个对象的运行时挂载集合。调用方显式注入标签注册表。

const ALREADY_ATTACHED: StringName = &"already_attached"
const NOT_ATTACHED: StringName = &"not_attached"
const EXCLUSIVE_CONFLICT: StringName = &"exclusive_conflict"
const DISPOSED: StringName = &"disposed"

var _registry: GmgfTagRegistry
var _attached: Dictionary[StringName, StringName] = {}


func _init(registry: GmgfTagRegistry) -> void:
	_registry = registry


## 挂载已注册的标签。重复或互斥时保留现有挂载。成功 value 为标签 ID。
func attach(tag_id: StringName) -> GmgfResult:
	if _registry == null:
		return GmgfResult.failure(DISPOSED, "标签集合没有可用的注册表")
	var definition: GmgfResult = _registry.exclusive_group(tag_id)
	if not definition.ok:
		return definition
	if _attached.has(tag_id):
		return GmgfResult.failure(ALREADY_ATTACHED, "标签已挂载：%s" % tag_id)
	var group_id: StringName = definition.value
	if not group_id.is_empty():
		var conflict: Variant = _attached.find_key(group_id)
		if conflict != null:
			return GmgfResult.failure(EXCLUSIVE_CONFLICT,
				"标签 %s 与已挂载的 %s 同属互斥组 %s" % [tag_id, conflict, group_id])
	_attached[tag_id] = group_id
	return GmgfResult.success(tag_id)


## 移除显式挂载的标签，释放它占用的互斥组。成功 value 为标签 ID。
func detach(tag_id: StringName) -> GmgfResult:
	if _registry == null:
		return GmgfResult.failure(DISPOSED, "标签集合没有可用的注册表")
	if not _attached.erase(tag_id):
		return GmgfResult.failure(NOT_ATTACHED, "标签未挂载：%s" % tag_id)
	return GmgfResult.success(tag_id)


## 查询标签是否显式挂载。
func has_exact(tag_id: StringName) -> bool:
	return _attached.has(tag_id)


## 查询自身或任意后代是否已挂载。可查询未显式注册的祖先。
func matches(query_id: StringName) -> bool:
	if has_exact(query_id):
		return true
	var prefix: String = String(query_id) + "."
	for tag_id: StringName in _attached:
		if String(tag_id).begins_with(prefix):
			return true
	return false


## 按成功挂载顺序返回显式标签 ID 的副本。
func tag_ids() -> Array[StringName]:
	return _attached.keys()


## 永久关闭集合，清空挂载并释放注册表引用。可重复调用。
func dispose() -> void:
	_attached.clear()
	_registry = null
