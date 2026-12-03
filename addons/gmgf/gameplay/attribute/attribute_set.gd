class_name GmgfAttributeSet
extends RefCounted
## 一个所有者的基础属性、修改器及派生值。所有操作在同一线程同步完成。

enum Operation { ADD, MULTIPLY, OVERRIDE }

const VALUE_CHANGED: StringName = &"attribute_changed"
const ComponentEvents = preload("../event_bus_injection/component_events.gd")


class Modifier extends RefCounted:
	var id: String
	var operation: Operation
	var amount: float

	func _init(modifier_id: StringName, kind: Operation, operand: float) -> void:
		id = String(modifier_id)
		operation = kind
		amount = operand


class AttributeState extends RefCounted:
	var minimum: float
	var maximum: float
	var base: float
	var value: float
	var unclamped_value: float
	var modifiers: Dictionary[StringName, Modifier] = {}
	var steps: Array[Dictionary] = []

	func _init(definition: GmgfAttributeDefinition) -> void:
		minimum = definition.minimum
		maximum = definition.maximum
		base = definition.default_value
		value = base
		unclamped_value = base


var _attributes: Dictionary[StringName, AttributeState] = {}
var _events: ComponentEvents = ComponentEvents.new()
var _notifying: bool = false


## 在首次组件订阅前绑定一次外部总线。总线由调用方管理。
func bind_events(bus: GmgfEventBus) -> Error:
	var status: Error = _write_status()
	return _events.bind_events(bus) if status == OK else status


## 声明属性及初始值，无变化事件。定义的值和边界必须有限，范围为闭区间。
func declare(definition: GmgfAttributeDefinition) -> Error:
	var availability: Error = _write_status()
	if availability != OK:
		return availability
	if definition == null or definition.id.is_empty():
		return ERR_INVALID_PARAMETER
	if _attributes.has(definition.id):
		return ERR_ALREADY_EXISTS
	if (not is_finite(definition.minimum) or not is_finite(definition.maximum)
		or definition.minimum > definition.maximum):
		return ERR_INVALID_PARAMETER
	if not _is_in_range(definition.default_value, definition.minimum, definition.maximum):
		return ERR_PARAMETER_RANGE_ERROR
	_attributes[definition.id] = AttributeState.new(definition)
	return OK


## 写入有限、在界内的基础值。每次派生值实际改变后同步发布一次事件。
func set_base(attribute_name: StringName, value: float) -> Error:
	var availability: Error = _write_status()
	if availability != OK:
		return availability
	var state: AttributeState = _attributes.get(attribute_name)
	if state == null:
		return ERR_DOES_NOT_EXIST
	if not _is_in_range(value, state.minimum, state.maximum):
		return ERR_PARAMETER_RANGE_ERROR
	if state.base != value:
		state.base = value
		_commit(attribute_name, state)
	return OK


## 添加一个在该属性内具有唯一 ID 的修改器。覆盖值必须位于属性边界内。
func add_modifier(attribute_name: StringName, id: StringName, operation: Operation, amount: float) -> Error:
	var availability: Error = _write_status()
	if availability != OK:
		return availability
	var state: AttributeState = _attributes.get(attribute_name)
	if state == null:
		return ERR_DOES_NOT_EXIST
	if id.is_empty() or operation < Operation.ADD or operation > Operation.OVERRIDE or not is_finite(amount):
		return ERR_INVALID_PARAMETER
	if state.modifiers.has(id):
		return ERR_ALREADY_EXISTS
	if operation == Operation.OVERRIDE and not _is_in_range(amount, state.minimum, state.maximum):
		return ERR_PARAMETER_RANGE_ERROR
	state.modifiers[id] = Modifier.new(id, operation, amount)
	_commit(attribute_name, state)
	return OK


## 移除指定修改器，并重新从基础值计算剩余修改器的结果。
func remove_modifier(attribute_name: StringName, id: StringName) -> Error:
	var availability: Error = _write_status()
	if availability != OK:
		return availability
	var state: AttributeState = _attributes.get(attribute_name)
	if state == null or not state.modifiers.erase(id):
		return ERR_DOES_NOT_EXIST
	_commit(attribute_name, state)
	return OK


## 返回派生值。属性未声明或已释放时返回 NAN。
func get_value(attribute_name: StringName) -> float:
	var state: AttributeState = _attributes.get(attribute_name)
	return state.value if state != null else NAN


## 返回当前计算依据与每步结果的副本。属性不存在时返回空字典。
func explain(attribute_name: StringName) -> Dictionary:
	var state: AttributeState = _attributes.get(attribute_name)
	if state == null:
		return {}
	return {
		"base": state.base,
		"minimum": state.minimum,
		"maximum": state.maximum,
		"steps": state.steps.duplicate(true),
		"unclamped_value": state.unclamped_value,
		"value": state.value,
	}


## 返回以属性名为键的派生值副本。
func snapshot() -> Dictionary[StringName, float]:
	var values: Dictionary[StringName, float] = {}
	for attribute_name: StringName in _attributes:
		values[attribute_name] = _attributes[attribute_name].value
	return values


## 接收一个只读 GmgfEvent 的同步回调。返回订阅令牌，失败时返回 0。
func subscribe_changed(callback: Callable) -> int:
	return _events.subscribe(VALUE_CHANGED, callback) if _events != null else 0


## 取消当前属性集内的订阅。令牌不存在或实例已关闭时返回 false。
func unsubscribe_changed(token: int) -> bool:
	return _events != null and _events.unsubscribe(token)


## 永久关闭并释放状态、总线引用及自身订阅。重复释放安全，事件派发期间返回 ERR_BUSY。
func dispose() -> Error:
	if _notifying:
		return ERR_BUSY
	if _events != null:
		_events.dispose()
	_events = null
	_attributes.clear()
	return OK


func _write_status() -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _notifying:
		return ERR_BUSY
	return OK


static func _is_in_range(value: float, minimum: float, maximum: float) -> bool:
	return is_finite(value) and value >= minimum and value <= maximum


func _commit(attribute_name: StringName, state: AttributeState) -> void:
	var old_value: float = state.value
	var value: float = state.base
	var modifiers: Array[Modifier] = state.modifiers.values()
	modifiers.sort_custom(func(a: Modifier, b: Modifier) -> bool:
		if a.operation != b.operation:
			return a.operation < b.operation
		return a.id < b.id
	)
	state.steps.clear()
	for modifier: Modifier in modifiers:
		match modifier.operation:
			Operation.ADD:
				value += modifier.amount
			Operation.MULTIPLY:
				# 零因子也能将浮点溢出后的无穷值归零。
				value = 0.0 if modifier.amount == 0.0 else value * modifier.amount
			Operation.OVERRIDE:
				value = modifier.amount
		state.steps.append({
			"id": StringName(modifier.id), "operation": modifier.operation,
			"amount": modifier.amount, "result": value,
		})
	state.unclamped_value = value
	state.value = clampf(value, state.minimum, state.maximum)
	if state.value != old_value:
		# 本实例通知期间拒绝重入写入和释放。
		_notifying = true
		_events.publish(VALUE_CHANGED, {
			"attribute_name": attribute_name, "old_value": old_value, "new_value": state.value,
		})
		_notifying = false
