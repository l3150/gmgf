class_name GmgfInputService
extends RefCounted
## 保存动作到按键的映射，接收调用方提供的输入值和按键快照。

var _bindings: Dictionary[StringName, Array] = {}
var _disposed: bool = false


## 替换动作的按键，返回其他动作中与本次绑定重叠的 {action, key}。
## 空动作忽略，空键跳过，重复键只保留第一次出现的位置。
func bind(action: StringName, keys: Array[StringName]) -> Array[Dictionary]:
	var overlaps: Array[Dictionary] = []
	if _disposed or action.is_empty():
		return overlaps
	var unique_keys: Array[StringName] = []
	for key: StringName in keys:
		if not key.is_empty() and not unique_keys.has(key):
			unique_keys.append(key)
	if unique_keys.is_empty():
		unbind(action)
		return overlaps
	_bindings[action] = unique_keys

	for other_action: StringName in _bindings:
		if other_action == action:
			continue
		for key: StringName in _bindings[other_action]:
			if unique_keys.has(key):
				overlaps.append({&"action": other_action, &"key": key})
	return overlaps


## 删除动作的全部绑定。
func unbind(action: StringName) -> void:
	_bindings.erase(action)


## 删除单个绑定，清除最后一个键时一并删除动作。
func unbind_key(action: StringName, key: StringName) -> void:
	if not _bindings.has(action):
		return
	var keys: Array[StringName] = _bindings[action]
	keys.erase(key)
	if keys.is_empty():
		unbind(action)


## 原位替换旧键。旧键缺失返回 ERR_DOES_NOT_EXIST，新键已占用返回
## ERR_ALREADY_EXISTS。失败保留全表，将键重绑为自身是有效的空操作。
func rebind(action: StringName, old_key: StringName, new_key: StringName) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not _bindings.has(action):
		return ERR_DOES_NOT_EXIST
	var keys: Array[StringName] = _bindings[action]
	var index: int = keys.find(old_key)
	if index == -1:
		return ERR_DOES_NOT_EXIST
	if new_key.is_empty():
		return ERR_INVALID_PARAMETER
	if new_key == old_key:
		return OK
	for assigned_keys: Array in _bindings.values():
		if assigned_keys.has(new_key):
			return ERR_ALREADY_EXISTS
	keys[index] = new_key
	return OK


## 按动作和绑定键的登记顺序，列出所有涉及共用键的 {action, key}。
func conflicts() -> Array[Dictionary]:
	var counts: Dictionary[StringName, int] = {}
	for keys: Array in _bindings.values():
		for key: StringName in keys:
			counts[key] = counts.get(key, 0) + 1

	var overlaps: Array[Dictionary] = []
	for action: StringName in _bindings:
		for key: StringName in _bindings[action]:
			if counts[key] > 1:
				overlaps.append({&"action": action, &"key": key})
	return overlaps


## 根据输入值和死区归一化。动作名由调用方用于标识轴，计算与绑定表无关。
@warning_ignore("unused_parameter")
func axis(action: StringName, raw_value: float, deadzone: float = 0.2) -> float:
	return _normalize_axis(raw_value, deadzone)


## 将正向与负向输入相减后应用相同的死区规则。
func combine_axis(pos: float, neg: float, deadzone: float = 0.2) -> float:
	return _normalize_axis(pos - neg, deadzone)


static func _normalize_axis(value: float, deadzone: float) -> float:
	if not is_finite(value) or not is_finite(deadzone) or deadzone >= 1.0:
		return 0.0
	var threshold: float = maxf(deadzone, 0.0)
	var magnitude: float = absf(value)
	if magnitude <= threshold:
		return 0.0
	return signf(value) * (magnitude - threshold) / (1.0 - threshold)


## 任一绑定键在本次快照中为布尔值 true 时返回 true。
func is_pressed(action: StringName, pressed: Dictionary) -> bool:
	if not _bindings.has(action):
		return false
	for key: StringName in _bindings[action]:
		var state: Variant = pressed.get(key, false)
		if state is bool and state:
			return true
	return false


## 返回独立的动作到按键数组的字典，只包含绑定。
func snapshot() -> Dictionary:
	var saved: Dictionary = {}
	for action: StringName in _bindings:
		saved[action] = _bindings[action].duplicate()
	return saved


## 整表恢复绑定，接收 String 或 StringName ID，保留跨动作冲突。
## 格式错误返回 ERR_INVALID_DATA 并保留全表。释放后返回 ERR_UNAVAILABLE。
func apply(saved: Dictionary) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	var restored: Dictionary[StringName, Array] = {}
	for raw_action: Variant in saved:
		if not (raw_action is String or raw_action is StringName):
			return ERR_INVALID_DATA
		var action: StringName = StringName(raw_action)
		var raw_keys: Variant = saved[raw_action]
		if action.is_empty() or not raw_keys is Array or raw_keys.is_empty():
			return ERR_INVALID_DATA
		var keys: Array[StringName] = []
		for raw_key: Variant in raw_keys:
			if not (raw_key is String or raw_key is StringName):
				return ERR_INVALID_DATA
			var key: StringName = StringName(raw_key)
			if key.is_empty() or keys.has(key):
				return ERR_INVALID_DATA
			keys.append(key)
		restored[action] = keys

	_bindings = restored
	return OK


## 清空绑定并关闭实例。纯轴计算仍可调用。
func dispose() -> void:
	_bindings.clear()
	_disposed = true
