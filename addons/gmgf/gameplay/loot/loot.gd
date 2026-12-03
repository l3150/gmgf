class_name GmgfLoot
extends RefCounted
## 单张掉落表的运行时抽取器，使用宿主注入的随机流。

var _random: GmgfRandomService
var _guaranteed: Array[Dictionary] = []
var _optional: Array[Dictionary] = []
var _disposed: bool = false


## 校验整张表并复制奖励值。配置失败时允许重试。
func configure(definition: GmgfLootTableDefinition, random: GmgfRandomService) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _random != null:
		return ERR_ALREADY_IN_USE
	if definition == null or random == null:
		return ERR_INVALID_PARAMETER
	var guaranteed: Array[Dictionary] = []
	var optional: Array[Dictionary] = []
	for entry: GmgfLootEntry in definition.entries:
		if entry == null or entry.item == null or entry.item.id == &"" or entry.quantity <= 0:
			return ERR_INVALID_PARAMETER
		var reward: Dictionary = {"item_id": entry.item.id, "quantity": entry.quantity}
		if entry.guaranteed:
			guaranteed.append(reward)
		elif not is_finite(entry.weight) or entry.weight < 0.0:
			return ERR_INVALID_PARAMETER
		elif entry.weight > 0.0:
			optional.append({"weight": entry.weight, "value": reward})
	_guaranteed = guaranteed
	_optional = optional
	_random = random
	return OK


## 返回独立的奖励列表，先列出全部必掉项，再追加至多一个加权选中的可选项。
func roll() -> Array[Dictionary]:
	var rewards: Array[Dictionary] = _guaranteed.duplicate(true)
	if _optional.is_empty():
		return rewards
	var selected: Variant = _random.pick_weighted(_optional)
	if selected is Dictionary:
		rewards.append(selected.duplicate())
	return rewards


## 清空掉落表及借用的随机流引用，并关闭当前实例。
func dispose() -> void:
	_disposed = true
	_random = null
	_guaranteed.clear()
	_optional.clear()
