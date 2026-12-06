class_name GmgfHealthComponent
extends RefCounted
## 由调用方持有的实体生命状态。上限由显式注入的属性提供。

const HEALTH_CHANGED: StringName = &"health_changed"
const DIED: StringName = &"entity_died"
const REVIVED: StringName = &"entity_revived"
const ComponentEvents = preload("../event_bus_injection/component_events.gd")

var _attributes: GmgfAttributeSet
var _maximum_attribute: StringName
var _health: float = NAN
var _maximum_health: float = NAN
var _events: ComponentEvents = ComponentEvents.new()
var _notifying: bool = false
var _mismatch_total: int = 0


## 在首次组件订阅前绑定一次外部总线。总线由调用方管理。
func bind_events(bus: GmgfEventBus) -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _notifying:
		return ERR_BUSY
	return _events.bind_events(bus)


## 绑定一个已声明的上限属性并设置初始生命值。配置成功时保持静默。
func configure(attributes: GmgfAttributeSet, maximum_attribute: StringName, initial_health: float) -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _notifying:
		return ERR_BUSY
	if _attributes != null:
		return ERR_ALREADY_IN_USE
	if attributes == null or maximum_attribute.is_empty():
		return ERR_INVALID_PARAMETER
	var maximum: float = attributes.get_value(maximum_attribute)
	if is_nan(maximum):
		return ERR_DOES_NOT_EXIST
	if not is_finite(maximum) or not is_finite(initial_health) or initial_health < 0.0 or initial_health > maximum:
		return ERR_PARAMETER_RANGE_ERROR
	_attributes = attributes
	_maximum_attribute = maximum_attribute
	_maximum_health = maximum
	_health = initial_health
	return OK


func current_health() -> float:
	return _health


func maximum_health() -> float:
	return _maximum_health


func is_dead() -> bool:
	return _health == 0.0


## 用调用方算出的期望值核对权威值。只读：不改状态、不发事件。
## 返回 {"ok": bool, "expected": float, "actual": float, "mismatch_total": int}。
## 不一致时 mismatch_total 自增（单调），作为「影子写入」的检测证据。
func verify(expected: float) -> Dictionary:
	if _attributes == null or is_nan(_health):
		return {"ok": false, "expected": expected, "actual": NAN, "mismatch_total": _mismatch_total}
	var actual: float = _health
	var matched: bool = expected == actual
	if not matched:
		_mismatch_total += 1
	return {"ok": matched, "expected": expected, "actual": actual, "mismatch_total": _mismatch_total}


## 累计发现的期望值与权威值不一致次数。只读、单调增，释放后保留历史值。
func mismatch_total() -> int:
	return _mismatch_total


## 应用已经确定的非负扣血量。死亡状态下合法扣血保持静默。
func apply_damage(amount: float, source_id: StringName) -> Error:
	var status: Error = _write_status()
	if status != OK:
		return status
	if not is_finite(amount) or amount < 0.0:
		return ERR_INVALID_PARAMETER
	_commit(maxf(0.0, _health - amount), _maximum_health, source_id)
	return OK


## 治疗存活实体，最多补至已提交的生命上限。
func heal(amount: float, source_id: StringName) -> Error:
	var status: Error = _write_status()
	if status != OK:
		return status
	if not is_finite(amount) or amount < 0.0:
		return ERR_INVALID_PARAMETER
	if not is_dead():
		_commit(minf(_health + amount, _maximum_health), _maximum_health, source_id)
	return OK


## 复活到精确指定的正生命值。失败时保留现状。
func revive(value: float, source_id: StringName) -> Error:
	var status: Error = _write_status()
	if status != OK:
		return status
	if not is_dead():
		return ERR_ALREADY_IN_USE
	if not is_finite(value) or value <= 0.0 or value > _maximum_health:
		return ERR_PARAMETER_RANGE_ERROR
	_commit(value, _maximum_health, source_id)
	return OK


## 显式提交最新属性上限。下降时裁剪当前值，上升时保留当前值。
func refresh_maximum(source_id: StringName) -> Error:
	var status: Error = _write_status()
	if status != OK:
		return status
	var maximum: float = _attributes.get_value(_maximum_attribute)
	if is_nan(maximum):
		return ERR_DOES_NOT_EXIST
	if not is_finite(maximum) or maximum < 0.0:
		return ERR_PARAMETER_RANGE_ERROR
	_commit(minf(_health, maximum), maximum, source_id)
	return OK


## 回调同步接收一个只读 GmgfEvent。令牌仅在当前组件内有效，失败返回 0。
func subscribe(event_name: StringName, callback: Callable) -> int:
	if _events == null:
		return 0
	if event_name != HEALTH_CHANGED and event_name != DIED and event_name != REVIVED:
		return 0
	return _events.subscribe(event_name, callback)


func unsubscribe(token: int) -> bool:
	return _events != null and _events.unsubscribe(token)


## 永久关闭并释放属性引用、总线引用与自身订阅，重复调用安全。
func dispose() -> Error:
	if _notifying:
		return ERR_BUSY
	if _events != null:
		_events.dispose()
	_events = null
	_attributes = null
	_maximum_attribute = &""
	_health = NAN
	_maximum_health = NAN
	return OK


func _write_status() -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _notifying:
		return ERR_BUSY
	if _attributes == null:
		return ERR_UNCONFIGURED
	return OK


func _commit(health: float, maximum: float, source_id: StringName) -> void:
	var old_health: float = _health
	var old_maximum: float = _maximum_health
	if health == old_health and maximum == old_maximum:
		return
	_health = health
	_maximum_health = maximum
	_notifying = true
	_events.publish(HEALTH_CHANGED, {
		"old_health": old_health, "current_health": health,
		"old_maximum_health": old_maximum, "maximum_health": maximum, "source_id": source_id,
	})
	if (old_health == 0.0) != is_dead():
		_events.publish(DIED if is_dead() else REVIVED, {
			"current_health": health, "maximum_health": maximum, "source_id": source_id,
		})
	_notifying = false
