class_name GmgfCrafting
extends RefCounted
## 通过同一个背包完成一次同步制作。调用结束后不保留引用。

const INSUFFICIENT_MATERIALS: StringName = &"insufficient_materials"
const INVENTORY_RESTORE_FAILED: StringName = &"inventory_restore_failed"


## 成功时 value 为产出数量表，缺料时为缺口数量表，均以物品 ID 为键。
static func craft(recipe: GmgfRecipeDefinition, inventory: GmgfInventory) -> GmgfResult:
	if recipe == null or inventory == null:
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "制作需要配方和背包")
	if recipe.product_id.is_empty() or recipe.ingredients.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "配方必须指定产物和至少一种材料")
	if recipe.product_quantity <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "产物数量必须为正数")

	var item_ids: Array[StringName] = recipe.ingredients.keys()
	item_ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var missing: Dictionary[StringName, int] = {}
	var descriptions: PackedStringArray = []
	for item_id: StringName in item_ids:
		if item_id.is_empty():
			return GmgfResult.failure(GmgfResult.MISSING_FIELD, "配方材料必须有物品 ID")
		var required: int = recipe.ingredients[item_id]
		if required <= 0:
			return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "材料 %s 的数量必须为正数" % item_id)
		var deficit: int = required - inventory.quantity(item_id)
		if deficit > 0:
			missing[item_id] = deficit
			descriptions.append("%s 缺 %d" % [item_id, deficit])
	if not missing.is_empty():
		var rejection: GmgfResult = GmgfResult.failure(INSUFFICIENT_MATERIALS, "材料不足：%s" % "、".join(descriptions))
		rejection.value = missing
		return rejection

	var before: Array[Dictionary] = inventory.snapshot()
	for item_id: StringName in item_ids:
		var removed: GmgfResult = inventory.remove(item_id, recipe.ingredients[item_id])
		if not removed.ok:
			return _reject(inventory, before, removed)
	var added: GmgfResult = inventory.add(recipe.product_id, recipe.product_quantity)
	if not added.ok:
		return _reject(inventory, before, added)
	var products: Dictionary[StringName, int] = {recipe.product_id: recipe.product_quantity}
	return GmgfResult.success(products)


static func _reject(inventory: GmgfInventory, before: Array[Dictionary], rejection: GmgfResult) -> GmgfResult:
	var after: Array[Dictionary] = inventory.snapshot()
	var prefix_size: int = 0
	while prefix_size < mini(before.size(), after.size()) and before[prefix_size] == after[prefix_size]:
		prefix_size += 1
	# 背包从尾部扣减、从头部填充。重放变化后的后缀可保留原槽位顺序。
	for index: int in range(after.size() - 1, prefix_size - 1, -1):
		var slot: Dictionary = after[index]
		var removed: GmgfResult = inventory.remove(slot["item_id"], slot["quantity"])
		if not removed.ok:
			return GmgfResult.failure(INVENTORY_RESTORE_FAILED, "%s；恢复背包失败：%s" % [rejection.message, removed.message])
	for index: int in range(prefix_size, before.size()):
		var slot: Dictionary = before[index]
		var added: GmgfResult = inventory.add(slot["item_id"], slot["quantity"])
		if not added.ok:
			return GmgfResult.failure(INVENTORY_RESTORE_FAILED, "%s；恢复背包失败：%s" % [rejection.message, added.message])
	return rejection
