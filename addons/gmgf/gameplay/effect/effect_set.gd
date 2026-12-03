class_name GmgfEffectSet
extends RefCounted
## 每个实体持有一组持续效果，由显式注入的游戏时钟负责到期调度。

const ENDED: StringName = &"effect_ended"
const ComponentEvents = preload("../event_bus_injection/component_events.gd")


class ActiveEffect extends RefCounted:
	var duration_seconds: float
	var max_stacks: int
	var stack_count: int = 0
	var expires_at: float
	var timer: int


var _time: GmgfTimeService
var _active: Dictionary[Array, ActiveEffect] = {}
var _events: ComponentEvents = ComponentEvents.new()
var _notifying: bool = false


func _init(time: GmgfTimeService) -> void:
	_time = time


## 在首次组件订阅前绑定一次外部总线。总线由调用方管理。
func bind_events(bus: GmgfEventBus) -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _notifying:
		return ERR_BUSY
	return _events.bind_events(bus)


## 同一定义和来源合并为一项，增加一层至上限并刷新整项的截止时间。
func apply(definition: GmgfEffectDefinition, source_id: StringName) -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _notifying:
		return ERR_BUSY
	if _time == null:
		return ERR_UNCONFIGURED
	if definition == null or definition.id.is_empty() or source_id.is_empty():
		return ERR_INVALID_PARAMETER
	var duration: float = definition.duration_seconds
	if not is_finite(duration) or duration <= 0.0 or definition.max_stacks < 1:
		return ERR_INVALID_PARAMETER
	var key: Array[StringName] = [definition.id, source_id]
	key.make_read_only()
	var effect: ActiveEffect = _active.get(key)
	if effect != null and (duration != effect.duration_seconds or definition.max_stacks != effect.max_stacks):
		return ERR_ALREADY_IN_USE
	var now: float = _time.game_time()
	var expires_at: float = now + duration
	if not is_finite(expires_at) or expires_at <= now:
		return ERR_PARAMETER_RANGE_ERROR
	var timer: int = _time.after(duration, _expire.bind(key))
	if timer == 0:
		return ERR_UNAVAILABLE

	if effect == null:
		effect = ActiveEffect.new()
		effect.duration_seconds = duration
		effect.max_stacks = definition.max_stacks
		_active[key] = effect
	else:
		_time.cancel(effect.timer)
	if effect.stack_count < effect.max_stacks:
		effect.stack_count += 1
	effect.expires_at = expires_at
	effect.timer = timer
	return OK


func active_count() -> int:
	return _active.size()


func stack_count(effect_id: StringName, source_id: StringName) -> int:
	var effect: ActiveEffect = _active.get([effect_id, source_id])
	return 0 if effect == null else effect.stack_count


func remaining_time(effect_id: StringName, source_id: StringName) -> float:
	var effect: ActiveEffect = _active.get([effect_id, source_id])
	return 0.0 if effect == null else maxf(0.0, effect.expires_at - _time.game_time())


## 回调同步接收一个只读 GmgfEvent。令牌仅在当前容器内有效。
func subscribe_ended(callback: Callable) -> int:
	return _events.subscribe(ENDED, callback) if _events != null else 0


func unsubscribe(token: int) -> bool:
	return _events != null and _events.unsubscribe(token)


## 静默清除存量效果和自有计时器，释放时钟、总线引用与自身订阅。可重复调用。
func dispose() -> Error:
	if _notifying:
		return ERR_BUSY
	for effect: ActiveEffect in _active.values():
		_time.cancel(effect.timer)
	_active.clear()
	_time = null
	if _events != null:
		_events.dispose()
	_events = null
	return OK


func _expire(key: Array[StringName]) -> void:
	var effect: ActiveEffect = _active[key]
	_active.erase(key)
	_notifying = true
	_events.publish(ENDED, {
		"effect_id": key[0], "source_id": key[1],
		"stack_count": effect.stack_count, "expires_at": effect.expires_at,
	})
	_notifying = false
