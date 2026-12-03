extends RefCounted
## 组件内部的事件入口。保留本组件订阅令牌，共享总线由调用方持有和关闭。

var _bus: GmgfEventBus = GmgfEventBus.new()
var _tokens: Dictionary[int, bool] = {}
var _binding_locked: bool = false


func bind_events(bus: GmgfEventBus) -> Error:
	if bus == null:
		return ERR_INVALID_PARAMETER
	if bus.is_disposed():
		return ERR_UNAVAILABLE
	if _binding_locked:
		return ERR_ALREADY_IN_USE
	_bus = bus
	_binding_locked = true
	return OK


func subscribe(event_name: StringName, callback: Callable) -> int:
	if not callback.is_valid() or callback.get_argument_count() != 1:
		return 0
	var token: int = _bus.subscribe_from(get_instance_id(), event_name, callback)
	if token != 0:
		_binding_locked = true
		_tokens[token] = true
	return token


func unsubscribe(token: int) -> bool:
	return _tokens.erase(token) and _bus.unsubscribe(token)


func publish(event_name: StringName, payload: Dictionary) -> void:
	_bus.publish_from(get_instance_id(), event_name, payload)


func dispose() -> void:
	for token: int in _tokens:
		_bus.unsubscribe(token)
	_tokens.clear()
	_bus = null
