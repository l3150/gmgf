class_name GmgfEquipmentSet
extends RefCounted
## 一个所有者的装备槽。通过注入的属性集同步应用装备加成。

const SLOT_NOT_FOUND: StringName = &"slot_not_found"
const SLOT_ALREADY_DECLARED: StringName = &"slot_already_declared"
const SLOT_EMPTY: StringName = &"slot_empty"
const SLOT_TYPE_MISMATCH: StringName = &"slot_type_mismatch"
const ATTRIBUTE_NOT_FOUND: StringName = &"attribute_not_found"
const MODIFIER_CONFLICT: StringName = &"modifier_conflict"
const ATTRIBUTE_WRITE_FAILED: StringName = &"attribute_write_failed"
const BUSY: StringName = &"busy"
const DISPOSED: StringName = &"disposed"


class Slot extends RefCounted:
	var accepted_type: StringName
	var item_id: StringName
	var bonuses: Dictionary[StringName, float] = {}

	func _init(kind: StringName) -> void:
		accepted_type = kind


var _attributes: GmgfAttributeSet
var _slots: Dictionary[StringName, Slot] = {}
var _writing: bool = false


func _init(attributes: GmgfAttributeSet) -> void:
	_attributes = attributes


## 声明初始为空的槽位。多个槽位可以接受相同类型。
func declare_slot(slot_id: StringName, accepted_type: StringName) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if slot_id.is_empty() or accepted_type.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "槽位 ID 和类型必须非空")
	if _slots.has(slot_id):
		return GmgfResult.failure(SLOT_ALREADY_DECLARED, "槽位已声明：%s" % slot_id)
	_slots[slot_id] = Slot.new(accepted_type)
	return GmgfResult.success(slot_id)


## 穿戴或替换装备。成功时返回槽位和属性变化明细。
func equip(slot_id: StringName, definition: GmgfEquipmentDefinition) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	var slot: Slot = _slots.get(slot_id)
	if slot == null:
		return GmgfResult.failure(SLOT_NOT_FOUND, "槽位未声明：%s" % slot_id)
	if definition == null or definition.id.is_empty() or definition.slot_type.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "装备 ID 和类型必须非空")
	if definition.slot_type != slot.accepted_type:
		return GmgfResult.failure(SLOT_TYPE_MISMATCH, "槽位 %s 接受 %s，装备类型为 %s" % [
			slot_id, slot.accepted_type, definition.slot_type,
		])
	return _change_slot(slot_id, slot, definition.id, definition.bonuses.duplicate())


## 脱下装备。成功时返回与穿戴相同形状的变化明细。
func unequip(slot_id: StringName) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	var slot: Slot = _slots.get(slot_id)
	if slot == null:
		return GmgfResult.failure(SLOT_NOT_FOUND, "槽位未声明：%s" % slot_id)
	if slot.item_id.is_empty():
		return GmgfResult.failure(SLOT_EMPTY, "槽位没有已穿戴装备：%s" % slot_id)
	return _change_slot(slot_id, slot, &"", {})


## 返回穿戴的物品 ID。未知和空槽位均返回空 ID。
func equipped_item(slot_id: StringName) -> StringName:
	var slot: Slot = _slots.get(slot_id)
	return slot.item_id if slot != null else &""


## 返回已声明槽位及其当前物品 ID 的副本。
func snapshot() -> Dictionary[StringName, StringName]:
	var items: Dictionary[StringName, StringName] = {}
	for slot_id: StringName in _slots:
		items[slot_id] = _slots[slot_id].item_id
	return items


## 移除本组件的修改器，释放属性集引用并永久关闭。属性通知期间可稍后重试。
func dispose() -> GmgfResult:
	if _writing:
		return GmgfResult.failure(BUSY, "装备操作正在进行")
	if _attributes == null:
		return GmgfResult.success(null)
	_writing = true
	var slot_ids: Array[StringName] = _slots.keys()
	slot_ids.sort_custom(_id_precedes)
	for slot_id: StringName in slot_ids:
		var result: GmgfResult = _apply_bonuses(slot_id, _slots[slot_id].bonuses, {})
		if not result.ok:
			_writing = false
			return result
	_slots.clear()
	_attributes = null
	_writing = false
	return GmgfResult.success(null)


func _unavailable() -> GmgfResult:
	if _writing:
		return GmgfResult.failure(BUSY, "装备操作正在进行")
	if _attributes == null:
		return GmgfResult.failure(DISPOSED, "装备组件已关闭")
	return null


func _change_slot(
	slot_id: StringName, slot: Slot, item_id: StringName, bonuses: Dictionary[StringName, float]
) -> GmgfResult:
	_writing = true
	var result: GmgfResult = _apply_bonuses(slot_id, slot.bonuses, bonuses)
	if result.ok:
		result.value = {
			"slot_id": slot_id, "old_item_id": slot.item_id, "new_item_id": item_id,
			"attribute_changes": result.value,
		}
		slot.item_id = item_id
		slot.bonuses = bonuses
	_writing = false
	return result


func _apply_bonuses(
	slot_id: StringName, previous: Dictionary[StringName, float], next: Dictionary[StringName, float]
) -> GmgfResult:
	var modifier_id: StringName = StringName("equipment:%s" % slot_id)
	var affected: Dictionary[StringName, float] = previous.duplicate()
	affected.merge(next, true)
	var names: Array[StringName] = affected.keys()
	names.sort_custom(_id_precedes)
	var installed: Dictionary[StringName, float] = {}
	var before: Dictionary[StringName, float] = {}
	# 在首个修改器写入前验证所有新加成，避免替换失败时拆掉旧装备。
	for name: StringName in names:
		var trace: Dictionary = _attributes.explain(name)
		if next.has(name):
			if name.is_empty() or not is_finite(next[name]):
				return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "无效的装备加成：%s" % name)
			if trace.is_empty():
				return GmgfResult.failure(ATTRIBUTE_NOT_FOUND, "属性未声明：%s" % name)
		if trace.is_empty():
			continue
		before[name] = trace["value"]
		for step: Dictionary in trace["steps"]:
			if step["id"] != modifier_id:
				continue
			if (previous.has(name) and step["operation"] == GmgfAttributeSet.Operation.ADD
				and step["amount"] == previous[name]):
				installed[name] = previous[name]
			elif next.has(name):
				return GmgfResult.failure(MODIFIER_CONFLICT, "属性 %s 已占用修改器 %s" % [name, modifier_id])
			break

	var changes: Array[Dictionary] = []
	for name: StringName in names:
		if not before.has(name):
			continue
		var unchanged: bool = installed.has(name) and next.has(name) and installed[name] == next[name]
		if installed.has(name) and not unchanged:
			var error: Error = _attributes.remove_modifier(name, modifier_id)
			if error != OK:
				return _attribute_failure(name, error)
		if next.has(name) and not unchanged:
			var error: Error = _attributes.add_modifier(name, modifier_id, GmgfAttributeSet.Operation.ADD, next[name])
			if error != OK:
				return _attribute_failure(name, error)
		changes.append({"attribute_name": name, "old_value": before[name], "new_value": _attributes.get_value(name)})
	return GmgfResult.success(changes)


static func _id_precedes(a: StringName, b: StringName) -> bool:
	return String(a) < String(b)


static func _attribute_failure(name: StringName, error: Error) -> GmgfResult:
	var code: StringName = BUSY if error == ERR_BUSY else ATTRIBUTE_WRITE_FAILED
	return GmgfResult.failure(code, "写入属性 %s 失败，错误 %d" % [name, error])
