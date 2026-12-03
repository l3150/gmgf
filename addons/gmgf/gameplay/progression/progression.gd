class_name GmgfProgression
extends RefCounted
## 单个所有者的经验、等级及成长，所有操作在同一线程同步完成。

signal _level_up(reached_level: int)

var _thresholds: PackedInt64Array = []
var _growth: Dictionary[int, Dictionary] = {}
var _attributes: GmgfAttributeSet
var _changes: Dictionary[int, Array] = {}
var _level: int = 0
var _experience: int = 0
var _writing: bool = false
var _closed: bool = false


## 复制曲线与成长配置。成长为空时可省略属性集。
func configure(definition: GmgfProgressionDefinition, attributes: GmgfAttributeSet = null) -> Error:
	if _closed:
		return ERR_UNAVAILABLE
	if _writing:
		return ERR_BUSY
	if _level != 0:
		return ERR_ALREADY_IN_USE
	if definition == null:
		return ERR_INVALID_PARAMETER
	var thresholds: PackedInt64Array = definition.experience_thresholds
	if thresholds.is_empty() or thresholds[0] != 0:
		return ERR_INVALID_PARAMETER
	for index: int in range(1, thresholds.size()):
		if thresholds[index] <= thresholds[index - 1]:
			return ERR_INVALID_PARAMETER

	var growth: Dictionary[int, Dictionary] = {}
	for target_level: int in definition.growth_by_level:
		if target_level < 2 or target_level > thresholds.size():
			return ERR_PARAMETER_RANGE_ERROR
		var bonuses: Dictionary[StringName, float] = {}
		var configured: Dictionary = definition.growth_by_level[target_level]
		for key: Variant in configured:
			if not (key is String or key is StringName):
				return ERR_INVALID_PARAMETER
			var attribute_name: StringName = StringName(key)
			var amount: Variant = configured[key]
			if attribute_name.is_empty() or not (amount is float or amount is int) or not is_finite(float(amount)):
				return ERR_INVALID_PARAMETER
			if attributes == null or attributes.explain(attribute_name).is_empty():
				return ERR_DOES_NOT_EXIST
			bonuses[attribute_name] = float(amount)
		if not bonuses.is_empty():
			var names: Array[StringName] = bonuses.keys()
			names.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
			var ordered: Dictionary[StringName, float] = {}
			for attribute_name: StringName in names:
				ordered[attribute_name] = bonuses[attribute_name]
			growth[target_level] = ordered

	_thresholds = thresholds.duplicate()
	_growth = growth
	_attributes = attributes if not growth.is_empty() else null
	_level = 1
	return OK


## 经验钳制在满级阈值，提交整笔成长后按升序逐级通知。
func grant_experience(amount: int) -> Error:
	if _writing:
		return ERR_BUSY
	if _level == 0:
		return ERR_UNAVAILABLE
	if amount < 0:
		return ERR_PARAMETER_RANGE_ERROR
	var cap: int = _thresholds[_thresholds.size() - 1]
	# 先限制增量，避免在 64 位整数边界处溢出。
	var next_experience: int = _experience + mini(amount, cap - _experience)
	var next_level: int = _level
	while next_level < _thresholds.size() and next_experience >= _thresholds[next_level]:
		next_level += 1
	var first_level: int = _level + 1
	var status: Error = _check_modifiers(first_level, next_level)
	if status != OK:
		return status

	_writing = true
	status = _apply_growth(first_level, next_level)
	if status == OK:
		_experience = next_experience
		_level = next_level
		for target_level: int in range(first_level, next_level + 1):
			_level_up.emit(target_level)
	_writing = false
	return status


func level() -> int:
	return _level


func experience() -> int:
	return _experience


func max_level() -> int:
	return _thresholds.size()


## 返回该次升级前后的实际派生值。未达到或没有成长配置的级别返回空数组。
func attribute_changes_at(target_level: int) -> Array[Dictionary]:
	var changes: Array[Dictionary] = []
	if _changes.has(target_level):
		changes.assign(_changes[target_level].duplicate(true))
	return changes


## 同步接收已提交的升级结果。回调接收一个已达到的等级。
func subscribe_level_up(callback: Callable) -> Error:
	if _closed:
		return ERR_UNAVAILABLE
	if not callback.is_valid() or callback.get_argument_count() != 1:
		return ERR_INVALID_PARAMETER
	if _level_up.is_connected(callback):
		return ERR_ALREADY_EXISTS
	return _level_up.connect(callback)


func unsubscribe_level_up(callback: Callable) -> bool:
	if not _level_up.is_connected(callback):
		return false
	_level_up.disconnect(callback)
	return true


## 移除自身仍在的加成，断开信号并永久关闭。属性通知期间可稍后重试。
func dispose() -> Error:
	if _writing:
		return ERR_BUSY
	if _closed:
		return OK
	_writing = true
	var levels: Array[int] = _changes.keys()
	levels.reverse()
	for target_level: int in levels:
		var bonuses: Dictionary = _growth[target_level]
		var modifier_id: StringName = _modifier_id(target_level)
		for attribute_name: StringName in bonuses:
			var modifiers: Array = _attributes.explain(attribute_name).get("steps", [])
			for step: Dictionary in modifiers:
				if (step["id"] == modifier_id and step["operation"] == GmgfAttributeSet.Operation.ADD
					and step["amount"] == bonuses[attribute_name]):
					var status: Error = _attributes.remove_modifier(attribute_name, modifier_id)
					if status != OK:
						_writing = false
						return status
					break
	for connection: Dictionary in _level_up.get_connections():
		_level_up.disconnect(connection["callable"])
	_attributes = null
	_thresholds.clear()
	_growth.clear()
	_changes.clear()
	_level = 0
	_experience = 0
	_closed = true
	_writing = false
	return OK


func _check_modifiers(first_level: int, last_level: int) -> Error:
	var occupied: Dictionary[StringName, Dictionary] = {}
	for target_level: int in range(first_level, last_level + 1):
		var bonuses: Dictionary = _growth.get(target_level, {})
		for attribute_name: StringName in bonuses:
			if not occupied.has(attribute_name):
				var trace: Dictionary = _attributes.explain(attribute_name)
				if trace.is_empty():
					return ERR_DOES_NOT_EXIST
				var ids: Dictionary[StringName, bool] = {}
				for step: Dictionary in trace["steps"]:
					ids[step["id"]] = true
				occupied[attribute_name] = ids
			if occupied[attribute_name].has(_modifier_id(target_level)):
				return ERR_ALREADY_EXISTS
	return OK


func _apply_growth(first_level: int, last_level: int) -> Error:
	var applied: Dictionary[int, Array] = {}
	for target_level: int in range(first_level, last_level + 1):
		var bonuses: Dictionary = _growth.get(target_level, {})
		if bonuses.is_empty():
			continue
		var changes: Array[Dictionary] = []
		var modifier_id: StringName = _modifier_id(target_level)
		for attribute_name: StringName in bonuses:
			var old_value: float = _attributes.get_value(attribute_name)
			# 预检覆盖缺失属性和 ID 冲突。属性集在自身通知期间拒绝所有写入，
			# 因此从属性回调发起的写入会在首个修改器处返回 ERR_BUSY。
			var status: Error = _attributes.add_modifier(
				attribute_name, modifier_id, GmgfAttributeSet.Operation.ADD, bonuses[attribute_name]
			)
			if status != OK:
				return status
			changes.append({
				"attribute_name": attribute_name, "old_value": old_value,
				"new_value": _attributes.get_value(attribute_name),
			})
		applied[target_level] = changes
	_changes.merge(applied)
	return OK


static func _modifier_id(target_level: int) -> StringName:
	return StringName("progression:%020d" % target_level)
