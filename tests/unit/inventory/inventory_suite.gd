extends RefCounted

const HERB: StringName = &"herb"
const ORE: StringName = &"ore"


static func run(check: Callable) -> void:
	_check_capacity(check)
	_check_stacking(check)
	_check_removal(check)
	_check_lifecycle(check)
	_check_integer_bounds(check)


static func _check_capacity(check: Callable) -> void:
	var inventory: GmgfInventory = _inventory(2)
	_declare(inventory, HERB, 5)
	_declare(inventory, ORE, 2)
	var before: Array[Dictionary] = inventory.snapshot()
	var result: GmgfResult = inventory.add(HERB, 11)
	check.call(
		not result.ok and result.code == GmgfInventory.CAPACITY_EXCEEDED and not result.message.is_empty(),
		"F030-A1 超容量拒绝并返回原因 ok=%s code=%s message=%s" % [result.ok, result.code, result.message]
	)
	check.call(inventory.snapshot() == before and inventory.used_slots() == 0,
		"F030-A1 超量放入未创建部分堆叠 slots=%d snapshot=%s" % [inventory.used_slots(), inventory.snapshot()])

	inventory.add(HERB, 4)
	inventory.add(ORE, 2)
	before = inventory.snapshot()
	result = inventory.add(HERB, 2)
	check.call(
		not result.ok and result.code == GmgfInventory.CAPACITY_EXCEEDED and inventory.snapshot() == before,
		"F030-A1 满槽超量拒绝且未填充原堆叠 code=%s message=%s snapshot=%s" % [
			result.code, result.message, inventory.snapshot(),
		]
	)
	result = inventory.add(HERB, 1)
	check.call(result.ok and result.value == 1 and inventory.quantity(HERB) == 5 and inventory.used_slots() == 2,
		"F030 满槽仍可填满现有堆叠 ok=%s added=%s quantity=%d slots=%d" % [
			result.ok, result.value, inventory.quantity(HERB), inventory.used_slots(),
		])
	before = inventory.snapshot()
	result = inventory.add(&"unknown", 1)
	check.call(not result.ok and result.code == GmgfInventory.ITEM_NOT_DECLARED and inventory.snapshot() == before,
		"F030 未声明物品返回规则原因 code=%s message=%s snapshot=%s" % [
			result.code, result.message, inventory.snapshot(),
		])
	result = inventory.add(HERB, 0)
	check.call(not result.ok and result.code == GmgfResult.OUT_OF_RANGE and inventory.snapshot() == before,
		"F030 零数量放入被拒绝 code=%s snapshot=%s" % [result.code, inventory.snapshot()])

	var empty: GmgfInventory = _inventory(0)
	_declare(empty, HERB, 5)
	result = empty.add(HERB, 1)
	check.call(not result.ok and result.code == GmgfInventory.CAPACITY_EXCEEDED and empty.used_slots() == 0,
		"F030 零容量拒绝放入 code=%s capacity=%d slots=%d" % [result.code, empty.capacity(), empty.used_slots()])


static func _check_stacking(check: Callable) -> void:
	var inventory: GmgfInventory = _inventory(4)
	_declare(inventory, HERB, 5)
	_declare(inventory, ORE, 2)
	var result: GmgfResult = inventory.add(HERB, 4)
	check.call(result.ok and result.value == 4 and inventory.used_slots() == 1,
		"F030 首次放入形成一格 ok=%s added=%s slots=%d" % [result.ok, result.value, inventory.used_slots()])
	result = inventory.add(HERB, 1)
	check.call(result.ok and inventory.quantity(HERB) == 5 and inventory.used_slots() == 1,
		"F030-A2 达到堆叠上限仍占原格 ok=%s quantity=%d slots=%d" % [
			result.ok, inventory.quantity(HERB), inventory.used_slots(),
		])
	result = inventory.add(HERB, 2)
	var split: Array[Dictionary] = [_slot(HERB, 5), _slot(HERB, 2)]
	check.call(result.ok and result.value == 2 and inventory.snapshot() == split and inventory.used_slots() == 2,
		"F030-A2 同物品达到上限后新占一格 ok=%s added=%s slots=%d snapshot=%s" % [
			result.ok, result.value, inventory.used_slots(), inventory.snapshot(),
		])
	result = inventory.add(ORE, 3)
	var mixed: Array[Dictionary] = [_slot(HERB, 5), _slot(HERB, 2), _slot(ORE, 2), _slot(ORE, 1)]
	check.call(result.ok and inventory.snapshot() == mixed and inventory.quantity(ORE) == 3,
		"F030 不同物品各按其上限堆叠 ok=%s ore=%d snapshot=%s" % [
			result.ok, inventory.quantity(ORE), inventory.snapshot(),
		])
	var copy: Array[Dictionary] = inventory.snapshot()
	copy[0]["quantity"] = 0
	copy.pop_back()
	check.call(inventory.snapshot() == mixed and copy != mixed,
		"F030 修改查询副本不影响库存 copy=%s snapshot=%s" % [copy, inventory.snapshot()])

	var replay: GmgfInventory = _inventory(4)
	_declare(replay, ORE, 2)
	_declare(replay, HERB, 5)
	replay.add(HERB, 4)
	replay.add(HERB, 1)
	replay.add(HERB, 2)
	replay.add(ORE, 3)
	check.call(replay.snapshot() == inventory.snapshot(),
		"F030 重放产生相同槽位顺序 snapshot=%s replay=%s" % [inventory.snapshot(), replay.snapshot()])


static func _check_removal(check: Callable) -> void:
	var inventory: GmgfInventory = _inventory(3)
	_declare(inventory, HERB, 5)
	_declare(inventory, ORE, 2)
	inventory.add(HERB, 3)
	inventory.add(ORE, 1)
	var before: Array[Dictionary] = inventory.snapshot()
	var result: GmgfResult = inventory.remove(&"unknown", 1)
	check.call(
		not result.ok and result.code == GmgfInventory.ITEM_NOT_FOUND and not result.message.is_empty()
			and inventory.snapshot() == before,
		"F030-A3 移除不存在的物品被拒绝 ok=%s code=%s message=%s snapshot=%s" % [
			result.ok, result.code, result.message, inventory.snapshot(),
		]
	)
	result = inventory.remove(HERB, 4)
	check.call(not result.ok and result.code == GmgfInventory.INSUFFICIENT_QUANTITY and inventory.snapshot() == before,
		"F030 超量移除未扣减库存 code=%s message=%s snapshot=%s" % [
			result.code, result.message, inventory.snapshot(),
		])
	result = inventory.remove(HERB, -1)
	check.call(not result.ok and result.code == GmgfResult.OUT_OF_RANGE and inventory.snapshot() == before,
		"F030 负数量移除被拒绝 code=%s snapshot=%s" % [result.code, inventory.snapshot()])

	inventory.add(HERB, 4)
	var before_remove: Array[Dictionary] = [_slot(HERB, 5), _slot(ORE, 1), _slot(HERB, 2)]
	check.call(inventory.snapshot() == before_remove,
		"F030 先填旧堆叠再追加至尾部 snapshot=%s" % [inventory.snapshot()])
	result = inventory.remove(HERB, 3)
	var after_remove: Array[Dictionary] = [_slot(HERB, 4), _slot(ORE, 1)]
	check.call(result.ok and result.value == 3 and inventory.snapshot() == after_remove,
		"F030 从后向前跨堆叠移除并清空尾格 ok=%s removed=%s snapshot=%s" % [
			result.ok, result.value, inventory.snapshot(),
		])
	result = inventory.add(ORE, 2)
	check.call(result.ok and inventory.used_slots() == 3 and inventory.quantity(ORE) == 3,
		"F030 释放的槽位可重新使用 ok=%s slots=%d ore=%d" % [
			result.ok, inventory.used_slots(), inventory.quantity(ORE),
		])
	inventory.remove(HERB, 4)
	result = inventory.remove(HERB, 1)
	check.call(not result.ok and result.code == GmgfInventory.ITEM_NOT_FOUND and inventory.quantity(HERB) == 0
		and inventory.used_slots() == 2,
		"F030-A3 已声明但库存归零时拒绝移除 code=%s quantity=%d slots=%d" % [
			result.code, inventory.quantity(HERB), inventory.used_slots(),
		])


static func _check_lifecycle(check: Callable) -> void:
	var inventory: GmgfInventory = GmgfInventory.new()
	var result: GmgfResult = inventory.add(HERB, 1)
	check.call(not result.ok and result.code == GmgfInventory.NOT_CONFIGURED,
		"F030 配置前拒绝放入 ok=%s code=%s" % [result.ok, result.code])
	result = inventory.configure(-1)
	check.call(not result.ok and result.code == GmgfResult.OUT_OF_RANGE,
		"F030 负槽位容量被拒绝 ok=%s code=%s" % [result.ok, result.code])
	result = inventory.configure(2)
	check.call(result.ok and result.value == 2 and inventory.capacity() == 2,
		"F030 无效配置后可以重试 ok=%s value=%s capacity=%d" % [result.ok, result.value, inventory.capacity()])
	result = inventory.configure(3)
	check.call(not result.ok and result.code == GmgfInventory.ALREADY_CONFIGURED and inventory.capacity() == 2,
		"F030 重复配置保留原容量 code=%s capacity=%d" % [result.code, inventory.capacity()])
	result = _declare(inventory, &"", 1)
	check.call(not result.ok and result.code == GmgfResult.MISSING_FIELD,
		"F030 缺少物品 ID 被拒绝 ok=%s code=%s" % [result.ok, result.code])
	result = _declare(inventory, HERB, 0)
	check.call(not result.ok and result.code == GmgfResult.OUT_OF_RANGE,
		"F030 堆叠上限必须为正数 ok=%s code=%s" % [result.ok, result.code])
	var definition: GmgfItemDefinition = GmgfItemDefinition.new()
	definition.id = HERB
	definition.stack_limit = 2
	result = inventory.declare(definition)
	check.call(result.ok and result.value == HERB,
		"F030 声明返回登记 ID ok=%s value=%s" % [result.ok, result.value])
	var definition_ref: WeakRef = weakref(definition)
	definition.id = ORE
	definition.stack_limit = 1
	definition = null
	var definition_retained: bool = definition_ref.get_ref() != null
	check.call(not definition_retained, "F030 声明只复制值 retained=%s" % definition_retained)
	result = _declare(inventory, HERB, 1)
	check.call(not result.ok and result.code == GmgfInventory.ITEM_ALREADY_DECLARED,
		"F030 重复声明被拒绝 ok=%s code=%s" % [result.ok, result.code])

	var other: GmgfInventory = _inventory(2)
	_declare(other, HERB, 2)
	inventory.add(HERB, 2)
	check.call(inventory.used_slots() == 1 and inventory.quantity(HERB) == 2 and other.quantity(HERB) == 0,
		"F030 声明规则独立于输入且容器实例相互隔离 slots=%d quantity=%d other_quantity=%d" % [
			inventory.used_slots(), inventory.quantity(HERB), other.quantity(HERB),
		])
	other.add(HERB, 1)
	inventory.dispose()
	inventory.dispose()
	check.call(inventory.snapshot().is_empty() and inventory.capacity() == 0 and inventory.quantity(HERB) == 0
		and inventory.used_slots() == 0 and other.quantity(HERB) == 1,
		"F030 重复释放清空本实例 capacity=%d quantity=%d slots=%d other_quantity=%d" % [
			inventory.capacity(), inventory.quantity(HERB), inventory.used_slots(), other.quantity(HERB),
		])
	var closed: Array[StringName] = [
		inventory.add(HERB, 1).code, inventory.remove(HERB, 1).code,
		_declare(inventory, HERB, 2).code, inventory.configure(2).code,
	]
	check.call(closed.count(GmgfInventory.DISPOSED) == closed.size(),
		"F030 释放后拒绝所有写入 codes=%s" % [closed])


static func _check_integer_bounds(check: Callable) -> void:
	const MAX_INT: int = 9223372036854775807
	var inventory: GmgfInventory = _inventory(2)
	_declare(inventory, HERB, MAX_INT)
	var result: GmgfResult = inventory.add(HERB, MAX_INT)
	check.call(result.ok and inventory.used_slots() == 1 and inventory.quantity(HERB) == MAX_INT,
		"F030 最大整数数量可放入单格 ok=%s slots=%d quantity=%d" % [
			result.ok, inventory.used_slots(), inventory.quantity(HERB),
		])
	result = inventory.add(HERB, 1)
	check.call(not result.ok and result.code == GmgfResult.OUT_OF_RANGE and inventory.used_slots() == 1
		and inventory.quantity(HERB) == MAX_INT,
		"F030 总量溢出被拒绝 code=%s message=%s slots=%d quantity=%d" % [
			result.code, result.message, inventory.used_slots(), inventory.quantity(HERB),
		])
	result = inventory.remove(HERB, MAX_INT)
	check.call(result.ok and result.value == MAX_INT and inventory.used_slots() == 0,
		"F030 最大整数数量可完整移除 ok=%s removed=%s slots=%d" % [
			result.ok, result.value, inventory.used_slots(),
		])


static func _inventory(capacity: int) -> GmgfInventory:
	var inventory: GmgfInventory = GmgfInventory.new()
	inventory.configure(capacity)
	return inventory


static func _declare(inventory: GmgfInventory, item_id: StringName, limit: int) -> GmgfResult:
	var definition: GmgfItemDefinition = GmgfItemDefinition.new()
	definition.id = item_id
	definition.stack_limit = limit
	return inventory.declare(definition)


static func _slot(item_id: StringName, quantity: int) -> Dictionary:
	return {"item_id": item_id, "quantity": quantity}
