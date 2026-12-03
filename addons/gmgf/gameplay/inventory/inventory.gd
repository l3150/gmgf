class_name GmgfInventory
extends RefCounted
## 单个所有者的物品容器。容量以堆叠槽位为单位，操作在同一线程同步完成。

const CAPACITY_EXCEEDED: StringName = &"capacity_exceeded"
const ITEM_NOT_DECLARED: StringName = &"item_not_declared"
const ITEM_ALREADY_DECLARED: StringName = &"item_already_declared"
const ITEM_NOT_FOUND: StringName = &"item_not_found"
const INSUFFICIENT_QUANTITY: StringName = &"insufficient_quantity"
const NOT_CONFIGURED: StringName = &"not_configured"
const ALREADY_CONFIGURED: StringName = &"already_configured"
const DISPOSED: StringName = &"disposed"

const _MAX_QUANTITY: int = 9223372036854775807


class Stack extends RefCounted:
	var item_id: StringName
	var quantity: int

	func _init(id: StringName, initial_quantity: int) -> void:
		item_id = id
		quantity = initial_quantity


var _capacity: int = -1
var _disposed: bool = false
var _stack_limits: Dictionary[StringName, int] = {}
var _stacks: Array[Stack] = []


## 一次性设置非负槽位容量。零容量容器可声明定义，无法放入物品。
func configure(slot_capacity: int) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "容器已释放")
	if _capacity >= 0:
		return GmgfResult.failure(ALREADY_CONFIGURED, "容器容量已配置")
	if slot_capacity < 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "槽位容量必须非负")
	_capacity = slot_capacity
	return GmgfResult.success(_capacity)


## 注册具有独立 ID 的物品定义，返回登记的 ID。
func declare(definition: GmgfItemDefinition) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if definition == null or definition.id.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "物品定义必须有 ID")
	if definition.stack_limit <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "物品堆叠上限必须为正数")
	if _stack_limits.has(definition.id):
		return GmgfResult.failure(ITEM_ALREADY_DECLARED, "物品 ID 已声明：%s" % definition.id)
	_stack_limits[definition.id] = definition.stack_limit
	return GmgfResult.success(definition.id)


## 按现有槽位顺序填充同物品，再追加新堆叠。成功返回放入数量。
func add(item_id: StringName, amount: int) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if amount <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "放入数量必须为正数")
	if not _stack_limits.has(item_id):
		return GmgfResult.failure(ITEM_NOT_DECLARED, "物品 ID 未声明：%s" % item_id)
	var stack_limit: int = _stack_limits[item_id]
	var current_quantity: int = 0
	var remaining: int = amount
	for stack: Stack in _stacks:
		if stack.item_id == item_id:
			current_quantity += stack.quantity
			remaining -= mini(remaining, stack_limit - stack.quantity)
	# 向上取整，避免计算槽位与堆叠上限的乘积。
	@warning_ignore("integer_division")
	var needed_slots: int = (remaining - 1) / stack_limit + 1 if remaining > 0 else 0
	var free_slots: int = _capacity - _stacks.size()
	if needed_slots > free_slots:
		return GmgfResult.failure(CAPACITY_EXCEEDED, "需要 %d 个新槽位，空闲 %d 个" % [needed_slots, free_slots])
	if amount > _MAX_QUANTITY - current_quantity:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "物品总量超出整数范围")

	remaining = amount
	for stack: Stack in _stacks:
		if remaining == 0:
			break
		if stack.item_id == item_id:
			var added: int = mini(remaining, stack_limit - stack.quantity)
			stack.quantity += added
			remaining -= added
	while remaining > 0:
		var added: int = mini(remaining, stack_limit)
		_stacks.append(Stack.new(item_id, added))
		remaining -= added
	return GmgfResult.success(amount)


## 从末尾向前扣减同物品堆叠，移除空槽。成功返回扣减数量。
func remove(item_id: StringName, amount: int) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if amount <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "移除数量必须为正数")
	var available: int = quantity(item_id)
	if available == 0:
		return GmgfResult.failure(ITEM_NOT_FOUND, "容器中没有物品：%s" % item_id)
	if amount > available:
		return GmgfResult.failure(INSUFFICIENT_QUANTITY, "请求移除 %d 件，现有 %d 件" % [amount, available])

	var remaining: int = amount
	for index: int in range(_stacks.size() - 1, -1, -1):
		if remaining == 0:
			break
		var stack: Stack = _stacks[index]
		if stack.item_id == item_id:
			var removed: int = mini(remaining, stack.quantity)
			stack.quantity -= removed
			remaining -= removed
			if stack.quantity == 0:
				_stacks.remove_at(index)
	return GmgfResult.success(amount)


func capacity() -> int:
	return maxi(_capacity, 0)


func used_slots() -> int:
	return _stacks.size()


func quantity(item_id: StringName) -> int:
	var total: int = 0
	for stack: Stack in _stacks:
		if stack.item_id == item_id:
			total += stack.quantity
	return total


## 按槽位顺序返回独立副本。
func snapshot() -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	for stack: Stack in _stacks:
		slots.append({"item_id": stack.item_id, "quantity": stack.quantity})
	return slots


## 永久关闭容器并清空定义与运行时堆叠。可重复调用。
func dispose() -> void:
	_disposed = true
	_capacity = -1
	_stack_limits.clear()
	_stacks.clear()


func _unavailable() -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "容器已释放")
	if _capacity < 0:
		return GmgfResult.failure(NOT_CONFIGURED, "容器尚未配置")
	return null
