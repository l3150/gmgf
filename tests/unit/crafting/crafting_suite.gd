extends RefCounted

const ALPHA: StringName = &"alpha"
const BETA: StringName = &"beta"
const PRODUCT: StringName = &"product"
const OTHER: StringName = &"other"
const MAX_QUANTITY: int = 9223372036854775807


static func run(record: Callable) -> void:
	_check_success(record)
	_check_shortages(record)
	_check_repeated_crafting(record)
	_check_output_rejection(record)
	_check_recipe_validation(record)
	_check_ownership(record)


static func _check_success(record: Callable) -> void:
	var inventory: GmgfInventory = _inventory()
	inventory.add(ALPHA, 7)
	inventory.add(BETA, 3)
	inventory.add(PRODUCT, 1)
	var before: Array[int] = _counts(inventory)
	var result: GmgfResult = GmgfCrafting.craft(_recipe(), inventory)
	_expect(record, "F038-A1 材料充足时扣料并产出",
		[result.ok, result.code, result.value, before, _counts(inventory)],
		[true, GmgfResult.OK, {PRODUCT: 2}, [7, 3, 1], [5, 2, 3]])
	_expect(record, "从尾部扣料并向已有产物堆叠入库", inventory.snapshot(),
		[_slot(ALPHA, 4), _slot(ALPHA, 1), _slot(BETA, 2), _slot(PRODUCT, 3)])

	inventory = _inventory(2)
	inventory.add(ALPHA, 2)
	inventory.add(BETA, 1)
	var used_before: int = inventory.used_slots()
	result = GmgfCrafting.craft(_recipe(), inventory)
	_expect(record, "满背包可用扣料腾出的槽位容纳产物",
		[result.code, used_before, inventory.snapshot()], [GmgfResult.OK, 2, [_slot(PRODUCT, 2)]])

	var recipe: GmgfRecipeDefinition = _recipe()
	recipe.ingredients = {PRODUCT: 2}
	result = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "同一物品可作为材料与产物，返回实际产出量",
		[result.code, result.value, inventory.quantity(PRODUCT)], [GmgfResult.OK, {PRODUCT: 2}, 2])
	recipe.ingredients[PRODUCT] = 3
	result = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "材料校验基于制作前库存，预期产物无法抵扣当前缺口",
		[result.code, result.value, inventory.quantity(PRODUCT)],
		[GmgfCrafting.INSUFFICIENT_MATERIALS, {PRODUCT: 1}, 2])


static func _check_shortages(record: Callable) -> void:
	var inventory: GmgfInventory = _inventory()
	inventory.add(ALPHA, 1)
	inventory.add(PRODUCT, 2)
	var before: Array[Dictionary] = inventory.snapshot()
	var result: GmgfResult = GmgfCrafting.craft(_recipe(), inventory)
	_expect(record, "F038-A2 缺料拒绝并列出所有材料缺口",
		[result.ok, result.code, result.value, result.message, inventory.snapshot()],
		[false, GmgfCrafting.INSUFFICIENT_MATERIALS, {ALPHA: 1, BETA: 1}, "材料不足：alpha 缺 1、beta 缺 1", before])
	_expect(record, "缺口报告按 ID 文本排序", result.value.keys(), [ALPHA, BETA])
	var recipe: GmgfRecipeDefinition = _recipe()
	recipe.ingredients = {ALPHA: 2, BETA: 1}
	var forward: GmgfResult = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "材料定义顺序变化时缺口报告一致",
		[forward.value, forward.message], [result.value, result.message])
	result.value[ALPHA] = 99
	inventory.add(ALPHA, 1)
	result = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "补齐部分缺口后只报告仍欠的材料且保留已足材料",
		[result.code, result.value, _counts(inventory)], [GmgfCrafting.INSUFFICIENT_MATERIALS, {BETA: 1}, [2, 0, 2]])
	recipe.ingredients[&"unknown"] = 3
	result = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "背包无库存的物品按零件计算缺口", result.value, {BETA: 1, &"unknown": 3})
	recipe.ingredients.erase(&"unknown")
	inventory.add(BETA, 1)
	result = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "补齐所有缺口后可重试成功",
		[result.code, _counts(inventory)], [GmgfResult.OK, [0, 0, 4]])


static func _check_repeated_crafting(record: Callable) -> void:
	var inventory: GmgfInventory = _inventory()
	inventory.add(ALPHA, 6)
	inventory.add(BETA, 3)
	var recipe: GmgfRecipeDefinition = _recipe()
	var outcomes: Array[Array] = []
	var deltas: Array[Array] = []
	for attempt: int in range(3):
		var before: Array[int] = _counts(inventory)
		var result: GmgfResult = GmgfCrafting.craft(recipe, inventory)
		var after: Array[int] = _counts(inventory)
		outcomes.append([result.code, result.value])
		deltas.append([after[0] - before[0], after[1] - before[1], after[2] - before[2]])
	var expected_outcome: Array = [GmgfResult.OK, {PRODUCT: 2}]
	_expect(record, "F038-A3 连续三次制作返回相同产物与消耗差值",
		[outcomes, deltas], [[expected_outcome, expected_outcome, expected_outcome], [[-2, -1, 2], [-2, -1, 2], [-2, -1, 2]]])
	_expect(record, "重复制作准确用尽材料并在堆叠上限分槽",
		inventory.snapshot(), [_slot(PRODUCT, 3), _slot(PRODUCT, 3)])
	var exhausted: GmgfResult = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "重复制作耗尽后按当前库存重新校验",
		[exhausted.code, exhausted.value, _counts(inventory)],
		[GmgfCrafting.INSUFFICIENT_MATERIALS, {ALPHA: 2, BETA: 1}, [0, 0, 6]])


static func _check_output_rejection(record: Callable) -> void:
	var inventory: GmgfInventory = _inventory(5)
	inventory.add(OTHER, 1)
	inventory.add(ALPHA, 4)
	inventory.add(BETA, 2)
	inventory.add(ALPHA, 1)
	inventory.add(PRODUCT, 3)
	var before: Array[Dictionary] = inventory.snapshot()
	var recipe: GmgfRecipeDefinition = _recipe()
	recipe.product_quantity = 5
	var rejected: GmgfResult = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "产物超容量时恢复被扣材料的数量、槽位和顺序",
		[rejected.code, rejected.message, inventory.snapshot()],
		[GmgfInventory.CAPACITY_EXCEEDED, "需要 2 个新槽位，空闲 1 个", before])
	recipe.product_quantity = 2
	var result: GmgfResult = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "缩小产出后重试，逐槽验证消耗和入库",
		[result.code, inventory.snapshot()],
		[GmgfResult.OK, [_slot(OTHER, 1), _slot(ALPHA, 3), _slot(BETA, 1), _slot(PRODUCT, 3), _slot(PRODUCT, 2)]])

	inventory = _inventory(2, 3, false)
	inventory.add(ALPHA, 2)
	inventory.add(BETA, 1)
	before = inventory.snapshot()
	rejected = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "未声明产物导致入库拒绝时恢复全部材料",
		[rejected.code, inventory.snapshot()], [GmgfInventory.ITEM_NOT_DECLARED, before])
	_declare(inventory, PRODUCT, 3)
	_expect(record, "声明产物后可重试",
		[GmgfCrafting.craft(recipe, inventory).code, inventory.snapshot()], [GmgfResult.OK, [_slot(PRODUCT, 2)]])

	inventory = _inventory(4, MAX_QUANTITY)
	inventory.add(ALPHA, 2)
	inventory.add(PRODUCT, MAX_QUANTITY)
	inventory.add(BETA, 1)
	before = inventory.snapshot()
	rejected = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "产物总量溢出时恢复原槽位并保留整数上限库存",
		[rejected.code, rejected.message, inventory.snapshot()],
		[GmgfResult.OUT_OF_RANGE, "物品总量超出整数范围", before])
	recipe.ingredients = {PRODUCT: 2}
	result = GmgfCrafting.craft(recipe, inventory)
	_expect(record, "先扣再加允许材料与产物为同一物品且最终数量等于整数上限",
		[result.code, result.value, inventory.snapshot()], [GmgfResult.OK, {PRODUCT: 2}, before])


static func _check_recipe_validation(record: Callable) -> void:
	var inventory: GmgfInventory = _inventory()
	inventory.add(ALPHA, 2)
	inventory.add(BETA, 1)
	var before: Array[Dictionary] = inventory.snapshot()
	_expect(record, "缺少配方或背包时拒绝制作",
		[GmgfCrafting.craft(null, inventory).code, GmgfCrafting.craft(_recipe(), null).code],
		[GmgfResult.MISSING_FIELD, GmgfResult.MISSING_FIELD])
	var recipe: GmgfRecipeDefinition = _recipe()
	recipe.product_id = &""
	_expect(record, "拒绝空产物 ID", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.MISSING_FIELD)
	recipe = _recipe()
	recipe.ingredients.clear()
	_expect(record, "拒绝空材料表", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.MISSING_FIELD)
	recipe.ingredients[&""] = 1
	_expect(record, "拒绝空材料 ID", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.MISSING_FIELD)
	recipe = _recipe()
	recipe.product_quantity = 0
	_expect(record, "拒绝零产物数量", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.OUT_OF_RANGE)
	recipe.product_quantity = -1
	_expect(record, "拒绝负产物数量", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.OUT_OF_RANGE)
	recipe = _recipe()
	recipe.ingredients[BETA] = 0
	_expect(record, "拒绝零材料数量", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.OUT_OF_RANGE)
	recipe.ingredients[BETA] = -1
	_expect(record, "拒绝负材料数量", GmgfCrafting.craft(recipe, inventory).code, GmgfResult.OUT_OF_RANGE)
	_expect(record, "拒绝无效定义后材料和槽位均保持原样", inventory.snapshot(), before)


static func _check_ownership(record: Callable) -> void:
	var recipe: GmgfRecipeDefinition = _recipe()
	var inventory: GmgfInventory = _inventory()
	var other_inventory: GmgfInventory = _inventory()
	inventory.add(ALPHA, 2)
	inventory.add(BETA, 1)
	other_inventory.add(ALPHA, 2)
	other_inventory.add(BETA, 1)
	var result: GmgfResult = GmgfCrafting.craft(recipe, inventory)
	result.value[PRODUCT] = 99
	_expect(record, "共享配方仅修改参与制作的库存，结果副本可独立编辑",
		[_counts(inventory), _counts(other_inventory), recipe.product_quantity, recipe.ingredients],
		[[0, 0, 2], [2, 1, 0], 2, {BETA: 1, ALPHA: 2}])
	var recipe_ref: WeakRef = weakref(recipe)
	var inventory_ref: WeakRef = weakref(inventory)
	recipe = null
	inventory = null
	_expect(record, "调用结束后保留结果也不会持有配方或背包",
		[recipe_ref.get_ref(), inventory_ref.get_ref(), result.value], [null, null, {PRODUCT: 99}])


static func _recipe() -> GmgfRecipeDefinition:
	var recipe: GmgfRecipeDefinition = GmgfRecipeDefinition.new()
	recipe.ingredients = {BETA: 1, ALPHA: 2}
	recipe.product_id = PRODUCT
	recipe.product_quantity = 2
	return recipe


static func _inventory(capacity: int = 8, product_limit: int = 3, declare_product: bool = true) -> GmgfInventory:
	var inventory: GmgfInventory = GmgfInventory.new()
	inventory.configure(capacity)
	_declare(inventory, ALPHA, 4)
	_declare(inventory, BETA, 2)
	_declare(inventory, OTHER, 1)
	if declare_product:
		_declare(inventory, PRODUCT, product_limit)
	return inventory


static func _declare(inventory: GmgfInventory, item_id: StringName, stack_limit: int) -> void:
	var definition: GmgfItemDefinition = GmgfItemDefinition.new()
	definition.id = item_id
	definition.stack_limit = stack_limit
	inventory.declare(definition)


static func _slot(item_id: StringName, quantity: int) -> Dictionary:
	return {"item_id": item_id, "quantity": quantity}


static func _counts(inventory: GmgfInventory) -> Array[int]:
	return [inventory.quantity(ALPHA), inventory.quantity(BETA), inventory.quantity(PRODUCT)]


static func _expect(record: Callable, label: String, observed: Variant, expected: Variant) -> void:
	record.call(observed == expected, "%s，实测 %s，预期 %s" % [label, str(observed), str(expected)])
