extends RefCounted

const PRIMARY: StringName = &"primary"
const SECONDARY: StringName = &"secondary"
const ACCESSORY: StringName = &"accessory"
const POWER: StringName = &"power"
const SPEED: StringName = &"speed"
const GUARD: StringName = &"guard"
const FIRST: StringName = &"first"
const SECOND: StringName = &"second"


static func run(check: Callable) -> void:
	_check_slot_types(check)
	_check_round_trip(check)
	_check_replacement(check)
	_check_preflight(check)
	_check_notifications_and_dispose(check)


static func _check_slot_types(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _make_attributes()
	var equipment: GmgfEquipmentSet = GmgfEquipmentSet.new(attributes)
	var result: GmgfResult = equipment.declare_slot(PRIMARY, ACCESSORY)
	check.call(result.ok and result.value == PRIMARY and equipment.equipped_item(PRIMARY).is_empty(),
		"F031 声明空槽 ok=%s slot=%s item=%s" % [result.ok, result.value, equipment.equipped_item(PRIMARY)])
	result = equipment.declare_slot(PRIMARY, &"tool")
	check.call(not result.ok and result.code == GmgfEquipmentSet.SLOT_ALREADY_DECLARED,
		"F031 拒绝重复槽位 ok=%s code=%s" % [result.ok, result.code])
	result = equipment.declare_slot(&"", ACCESSORY)
	check.call(not result.ok and result.code == GmgfResult.MISSING_FIELD and equipment.snapshot().size() == 1,
		"F031 拒绝空槽位 ID code=%s slots=%s" % [result.code, equipment.snapshot()])
	var wrong: GmgfEquipmentDefinition = _item(SECOND, {POWER: 4.0})
	wrong.slot_type = &"tool"
	var original: Dictionary[StringName, float] = attributes.snapshot()
	var events: Array[GmgfEvent] = []
	attributes.subscribe_changed(func(event: GmgfEvent) -> void: events.append(event))
	result = equipment.equip(PRIMARY, wrong)
	check.call(not result.ok and result.code == GmgfEquipmentSet.SLOT_TYPE_MISMATCH
		and equipment.equipped_item(PRIMARY).is_empty() and attributes.snapshot() == original and events.is_empty(),
		"F031-A1 空槽拒绝类型不符的装备 ok=%s code=%s detail=%s slots=%s attributes=%s events=%d" % [
			result.ok, result.code, result.message, equipment.snapshot(), attributes.snapshot(), events.size(),
		])
	equipment.equip(PRIMARY, _item(FIRST, {POWER: 3.0}))
	result = equipment.equip(PRIMARY, wrong)
	check.call(not result.ok and result.code == GmgfEquipmentSet.SLOT_TYPE_MISMATCH
		and equipment.equipped_item(PRIMARY) == FIRST and attributes.get_value(POWER) == 13.0 and events.size() == 1,
		"F031-A1 已占槽拒绝类型不符并保留原装备 code=%s item=%s power=%s events=%d" % [
			result.code, equipment.equipped_item(PRIMARY), attributes.get_value(POWER), events.size(),
		])
	result = equipment.equip(SECONDARY, wrong)
	check.call(not result.ok and result.code == GmgfEquipmentSet.SLOT_NOT_FOUND,
		"F031 未声明槽位拒绝穿戴 ok=%s code=%s" % [result.ok, result.code])
	equipment.dispose()


static func _check_round_trip(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _make_attributes()
	attributes.add_modifier(POWER, &"external", GmgfAttributeSet.Operation.MULTIPLY, 2.0)
	var original: Dictionary[StringName, float] = attributes.snapshot()
	var original_trace: Dictionary = attributes.explain(POWER)
	var equipment: GmgfEquipmentSet = _make_equipment(attributes)
	var item: GmgfEquipmentDefinition = _item(FIRST, {SPEED: -2.0, POWER: 3.0})
	var item_ref: WeakRef = weakref(item)
	var result: GmgfResult = equipment.equip(PRIMARY, item)
	check.call(result.ok and equipment.equipped_item(PRIMARY) == FIRST
		and attributes.get_value(POWER) == 26.0 and attributes.get_value(SPEED) == 3.0,
		"F031-A2 穿戴应用正负加成及现有乘数 ok=%s item=%s attributes=%s" % [
			result.ok, equipment.equipped_item(PRIMARY), attributes.snapshot(),
		])
	var changes: Dictionary = result.value if result.ok else {}
	var expected: Array[Dictionary] = [_change(POWER, 20.0, 26.0), _change(SPEED, 5.0, 3.0)]
	check.call(changes.get("slot_id") == PRIMARY and changes.get("old_item_id") == &""
		and changes.get("new_item_id") == FIRST and changes.get("attribute_changes") == expected,
		"F031-A2 穿戴返回槽位及属性变化明细 changes=%s" % [changes])
	item.id = SECOND
	item.bonuses.clear()
	item = null
	var retained: bool = item_ref.get_ref() != null
	check.call(not retained and equipment.equipped_item(PRIMARY) == FIRST and attributes.get_value(POWER) == 26.0,
		"F031 穿戴读取定义副本 retained=%s item=%s power=%s" % [
			retained, equipment.equipped_item(PRIMARY), attributes.get_value(POWER),
		])
	result = equipment.unequip(PRIMARY)
	check.call(result.ok and equipment.equipped_item(PRIMARY).is_empty() and attributes.snapshot() == original
		and attributes.explain(POWER) == original_trace,
		"F031-A2 脱下精确恢复属性和修改器轨迹 ok=%s slots=%s before=%s after=%s trace=%s" % [
			result.ok, equipment.snapshot(), original, attributes.snapshot(), attributes.explain(POWER),
		])
	changes = result.value if result.ok else {}
	expected = [_change(POWER, 26.0, 20.0), _change(SPEED, 3.0, 5.0)]
	check.call(changes.get("old_item_id") == FIRST and changes.get("new_item_id") == &""
		and changes.get("attribute_changes") == expected,
		"F031-A2 脱下返回原装备及恢复明细 changes=%s" % [changes])
	result = equipment.unequip(PRIMARY)
	check.call(not result.ok and result.code == GmgfEquipmentSet.SLOT_EMPTY,
		"F031 空槽拒绝脱下 ok=%s code=%s" % [result.ok, result.code])
	equipment.equip(PRIMARY, _item(FIRST, {POWER: 1000.0}))
	check.call(attributes.get_value(POWER) == 100.0,
		"F031 属性值受原有上限约束 power=%s" % attributes.get_value(POWER))
	attributes.set_base(POWER, 11.0)
	equipment.unequip(PRIMARY)
	check.call(attributes.get_value(POWER) == 22.0,
		"F031 脱下按最新基础值和外部修改器复算 power=%s" % attributes.get_value(POWER))
	equipment.dispose()


static func _check_replacement(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _make_attributes()
	var equipment: GmgfEquipmentSet = _make_equipment(attributes)
	equipment.declare_slot(SECONDARY, ACCESSORY)
	equipment.equip(SECONDARY, _item(&"other", {POWER: 2.0}))
	equipment.equip(PRIMARY, _item(FIRST, {POWER: 3.0, SPEED: 4.0}))
	var result: GmgfResult = equipment.equip(PRIMARY, _item(SECOND, {POWER: 7.0, GUARD: 2.0}))
	var changes: Dictionary = result.value if result.ok else {}
	check.call(result.ok and equipment.equipped_item(PRIMARY) == SECOND and changes.get("old_item_id") == FIRST
		and changes.get("new_item_id") == SECOND,
		"F031-A3 同槽替换报告移出和穿入装备 ok=%s slots=%s changes=%s" % [result.ok, equipment.snapshot(), changes])
	var expected: Array[Dictionary] = [_change(GUARD, 2.0, 4.0), _change(POWER, 15.0, 19.0), _change(SPEED, 9.0, 5.0)]
	check.call(changes.get("attribute_changes") == expected and attributes.get_value(POWER) == 19.0
		and attributes.get_value(GUARD) == 4.0 and attributes.get_value(SPEED) == 5.0,
		"F031-A3 替换移除旧加成且保留其他槽位加成 attributes=%s changes=%s" % [attributes.snapshot(), changes])
	var replay_attributes: GmgfAttributeSet = _make_attributes()
	var replay: GmgfEquipmentSet = _make_equipment(replay_attributes)
	replay.declare_slot(SECONDARY, ACCESSORY)
	replay.equip(SECONDARY, _item(&"other", {POWER: 2.0}))
	replay.equip(PRIMARY, _item(FIRST, {SPEED: 4.0, POWER: 3.0}))
	var replay_result: GmgfResult = replay.equip(PRIMARY, _item(SECOND, {GUARD: 2.0, POWER: 7.0}))
	check.call(replay_result.ok and replay_result.value == changes and replay_attributes.snapshot() == attributes.snapshot(),
		"F031 改变加成声明顺序后重放结果一致 ok=%s changes=%s attributes=%s" % [
			replay_result.ok, replay_result.value, replay_attributes.snapshot(),
		])
	replay.dispose()
	var steps: Array = attributes.explain(POWER)["steps"]
	check.call(steps.size() == 2 and attributes.explain(SPEED)["steps"].is_empty(),
		"F031-A3 替换后轨迹仅含有效修改器 power_steps=%s speed_steps=%s" % [
			steps, attributes.explain(SPEED)["steps"],
		])
	var copy: Dictionary[StringName, StringName] = equipment.snapshot()
	copy[PRIMARY] = &"changed"
	check.call(equipment.equipped_item(PRIMARY) == SECOND,
		"F031 修改查询副本保留原装备 copy=%s slots=%s" % [copy, equipment.snapshot()])
	result = equipment.unequip(PRIMARY)
	check.call(result.ok and attributes.get_value(POWER) == 12.0 and attributes.get_value(GUARD) == 2.0
		and equipment.equipped_item(SECONDARY) == &"other",
		"F031-A3 脱下替换装备后旧加成不会回流 attributes=%s slots=%s" % [attributes.snapshot(), equipment.snapshot()])
	equipment.dispose()


static func _check_preflight(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _make_attributes()
	var equipment: GmgfEquipmentSet = _make_equipment(attributes)
	equipment.equip(PRIMARY, _item(FIRST, {POWER: 3.0, SPEED: 4.0}))
	var original: Dictionary[StringName, float] = attributes.snapshot()
	var events: Array[GmgfEvent] = []
	attributes.subscribe_changed(func(event: GmgfEvent) -> void: events.append(event))
	var result: GmgfResult = equipment.equip(PRIMARY, _item(SECOND, {POWER: 8.0, &"unknown": 2.0}))
	check.call(not result.ok and result.code == GmgfEquipmentSet.ATTRIBUTE_NOT_FOUND
		and equipment.equipped_item(PRIMARY) == FIRST and attributes.snapshot() == original and events.is_empty(),
		"F031 未知属性拒绝整笔替换 code=%s slots=%s attributes=%s events=%d" % [
			result.code, equipment.snapshot(), attributes.snapshot(), events.size(),
		])
	result = equipment.equip(PRIMARY, _item(SECOND, {POWER: INF}))
	check.call(not result.ok and result.code == GmgfResult.OUT_OF_RANGE and attributes.snapshot() == original,
		"F031 拒绝非有限加成 code=%s attributes=%s" % [result.code, attributes.snapshot()])
	attributes.add_modifier(GUARD, &"equipment:primary", GmgfAttributeSet.Operation.ADD, 1.0)
	original = attributes.snapshot()
	result = equipment.equip(PRIMARY, _item(SECOND, {POWER: 8.0, GUARD: 3.0}))
	check.call(not result.ok and result.code == GmgfEquipmentSet.MODIFIER_CONFLICT
		and attributes.snapshot() == original and equipment.equipped_item(PRIMARY) == FIRST,
		"F031 修改器冲突保留原装备 code=%s attributes=%s slots=%s" % [
			result.code, attributes.snapshot(), equipment.snapshot(),
		])
	result = equipment.equip(PRIMARY, _item(SECOND, {POWER: 3.0, SPEED: 4.0}))
	check.call(result.ok and events.size() == 1 and equipment.equipped_item(PRIMARY) == SECOND
		and attributes.snapshot() == original,
		"F031 换入相同加成保留现有修改器 ok=%s events=%d slots=%s attributes=%s" % [
			result.ok, events.size(), equipment.snapshot(), attributes.snapshot(),
		])
	equipment.dispose()
	check.call(attributes.get_value(GUARD) == 3.0,
		"F031 释放保留其他修改器 guard=%s trace=%s" % [attributes.get_value(GUARD), attributes.explain(GUARD)])


static func _check_notifications_and_dispose(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _make_attributes()
	var attribute_ref: WeakRef = weakref(attributes)
	var equipment: GmgfEquipmentSet = _make_equipment(attributes)
	var nested: Array[StringName] = []
	var subscription: int = attributes.subscribe_changed(func(_event: GmgfEvent) -> void:
		nested.append(equipment.unequip(PRIMARY).code)
		nested.append(equipment.dispose().code)
	)
	var result: GmgfResult = equipment.equip(PRIMARY, _item(FIRST, {POWER: 3.0}))
	var busy_codes: Array[StringName] = [GmgfEquipmentSet.BUSY, GmgfEquipmentSet.BUSY]
	check.call(result.ok and nested == busy_codes and equipment.equipped_item(PRIMARY) == FIRST,
		"F031 属性回调中拒绝重入装备组件 ok=%s codes=%s slots=%s" % [result.ok, nested, equipment.snapshot()])
	nested.clear()
	attributes.set_base(POWER, 11.0)
	check.call(nested == busy_codes and attributes.get_value(POWER) == 14.0 and equipment.equipped_item(PRIMARY) == FIRST,
		"F031 属性集正在通知时卸装和释放可重试 codes=%s power=%s slots=%s" % [
			nested, attributes.get_value(POWER), equipment.snapshot(),
		])
	attributes.unsubscribe_changed(subscription)
	result = equipment.dispose()
	check.call(result.ok and equipment.snapshot().is_empty() and attributes.get_value(POWER) == 11.0,
		"F031 释放移除已穿戴加成 ok=%s slots=%s attributes=%s" % [
			result.ok, equipment.snapshot(), attributes.snapshot(),
		])
	attributes = null
	var retained: bool = attribute_ref.get_ref() != null
	check.call(not retained, "F031 释放不再持有注入的属性集 retained=%s" % retained)
	result = equipment.dispose()
	check.call(result.ok and equipment.snapshot().is_empty(),
		"F031 重复释放安全 ok=%s slots=%s" % [result.ok, equipment.snapshot()])
	var closed: Array[StringName] = [
		equipment.declare_slot(PRIMARY, ACCESSORY).code,
		equipment.equip(PRIMARY, _item(FIRST, {})).code,
		equipment.unequip(PRIMARY).code,
	]
	check.call(closed.count(GmgfEquipmentSet.DISPOSED) == closed.size(),
		"F031 释放后拒绝写入 codes=%s" % [closed])

	var disposed_attributes: GmgfAttributeSet = _make_attributes()
	var remaining_equipment: GmgfEquipmentSet = _make_equipment(disposed_attributes)
	remaining_equipment.equip(PRIMARY, _item(FIRST, {POWER: 3.0}))
	disposed_attributes.dispose()
	result = remaining_equipment.dispose()
	check.call(result.ok and remaining_equipment.snapshot().is_empty(),
		"F031 属性集先释放时装备仍能清理 ok=%s slots=%s" % [result.ok, remaining_equipment.snapshot()])


static func _make_attributes() -> GmgfAttributeSet:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var bases: Dictionary[StringName, float] = {POWER: 10.0, SPEED: 5.0, GUARD: 2.0}
	for name: StringName in bases:
		var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
		definition.id = name
		definition.default_value = bases[name]
		definition.maximum = 100.0
		attributes.declare(definition)
	return attributes


static func _make_equipment(attributes: GmgfAttributeSet) -> GmgfEquipmentSet:
	var equipment: GmgfEquipmentSet = GmgfEquipmentSet.new(attributes)
	equipment.declare_slot(PRIMARY, ACCESSORY)
	return equipment


static func _item(item_id: StringName, bonuses: Dictionary[StringName, float]) -> GmgfEquipmentDefinition:
	var definition: GmgfEquipmentDefinition = GmgfEquipmentDefinition.new()
	definition.id = item_id
	definition.slot_type = ACCESSORY
	definition.bonuses = bonuses
	return definition


static func _change(name: StringName, old_value: float, new_value: float) -> Dictionary:
	return {"attribute_name": name, "old_value": old_value, "new_value": new_value}
