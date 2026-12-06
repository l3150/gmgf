class_name GmgfEventBus
extends RefCounted
## 宿主拥有并显式注入的同步领域事件通道。

const _TRACE_CAPACITY: int = 32


class Subscription extends RefCounted:
	var name: StringName
	var handler: Callable
	var scope: StringName
	var publisher_id: int

	func _init(event_name: StringName, callback: Callable, scope_name: StringName, source: int) -> void:
		name = event_name
		handler = callback
		scope = scope_name
		publisher_id = source


class ScriptErrorMonitor extends Logger:
	var count: int = 0
	var _thread_id: int = OS.get_thread_caller_id()

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT and OS.get_thread_caller_id() == _thread_id:
			count += 1


var _subscriptions: Dictionary[int, Subscription] = {}
var _disabled_scopes: Dictionary[StringName, bool] = {}
var _next_token: int = 1
var _sequence: int = 0
var _publishing: bool = false
var _disposed: bool = false
var _trace: Array[String] = []
var _trace_next: int = 0
var _rejected_total: int = 0
var _last_rejected: Dictionary = {}


## 订阅指定事件。回调同步接收一个 GmgfEvent，可无返回值或返回整数错误码。
## 每次调用返回本总线内独立的 token，重复订阅会分别通知。
func subscribe(name: StringName, handler: Callable, scope: StringName = &"") -> int:
	return subscribe_from(0, name, handler, scope)


## 只接收指定发布者的事件。发布者 ID 为 0 时接收该主题的全部事件。
## ID 可取发布者的 get_instance_id()，总线只保存整数。总线关闭后返回 0。
func subscribe_from(publisher_id: int, name: StringName, handler: Callable, scope: StringName = &"") -> int:
	if _disposed:
		return 0
	var token: int = _next_token
	_next_token += 1
	_subscriptions[token] = Subscription.new(name, handler, scope, publisher_id)
	return token


## 移除本总线内的订阅。token 不存在时返回 false。
func unsubscribe(token: int) -> bool:
	return _subscriptions.erase(token)


## 各作用域初始启用，包括缺省的空作用域。禁用期间保留订阅关系。
func set_scope_enabled(scope: StringName, enabled: bool) -> void:
	if _disposed:
		return
	if enabled:
		_disabled_scopes.erase(scope)
	else:
		_disabled_scopes[scope] = true


## 同步广播已提交的事实。按订阅顺序通知，订阅者错误只留痕。
## 广播期间新增的订阅从下次发布生效。尚未调用的订阅按当时的移除和禁用状态处理。
## 同一总线广播期间再次发布返回 ERR_BUSY，其余已接受的发布返回 OK。
func publish(name: StringName, payload: Dictionary = {}) -> Error:
	return publish_from(0, name, payload)


## 带发布者 ID 广播，载荷形状和全总线顺序与 publish 相同。关闭后返回 ERR_UNAVAILABLE。
func publish_from(publisher_id: int, name: StringName, payload: Dictionary = {}) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _publishing:
		_rejected_total += 1
		_last_rejected = {"event": name, "sequence": _sequence, "rejected_total": _rejected_total}
		_append_trace("reentrant_publish sequence=%d event=%s" % [_sequence, name])
		return ERR_BUSY

	_publishing = true
	_sequence += 1
	var event: GmgfEvent = GmgfEvent.new(name, payload, _sequence)
	_append_trace("publish sequence=%d event=%s" % [_sequence, name])

	var monitor: ScriptErrorMonitor = ScriptErrorMonitor.new()
	OS.add_logger(monitor)
	for token: int in _subscriptions.keys():
		var subscription: Subscription = _subscriptions.get(token)
		if subscription == null or subscription.name != name or _disabled_scopes.has(subscription.scope):
			continue
		if subscription.publisher_id != 0 and subscription.publisher_id != publisher_id:
			continue
		var before: int = monitor.count
		var failure: String = _notify(subscription.handler, event)
		# 脚本错误可中断回调并返回默认值，须在调用边界外核对引擎日志。
		if monitor.count != before:
			failure = "script_error"
		if not failure.is_empty():
			_append_trace("subscriber_error sequence=%d event=%s token=%d reason=%s" % [
				_sequence, name, token, failure,
			])
	OS.remove_logger(monitor)
	_publishing = false
	return OK


func is_disposed() -> bool:
	return _disposed


## 由总线所有者关闭，释放订阅与诊断记录。广播期间返回 ERR_BUSY。可重复调用。
func dispose() -> Error:
	if _publishing:
		return ERR_BUSY
	_disposed = true
	_subscriptions.clear()
	_disabled_scopes.clear()
	_trace.clear()
	_trace_next = 0
	return OK


## 按时间顺序返回最近的记录副本。最多保留 32 条，非正 limit 返回空数组。
func trace_lines(limit: int = 32) -> Array[String]:
	var lines: Array[String] = []
	var size: int = _trace.size()
	var count: int = clampi(limit, 0, size)
	for offset: int in range(count):
		lines.append(_trace[posmod(_trace_next - count + offset, size)])
	return lines


## 被拒绝的发布次数：仅统计「广播期间重入导致的 ERR_BUSY」，不统计 ERR_UNAVAILABLE。
## 实例级只增不减，dispose 后仍可读取历史值。
func rejected_publishes() -> int:
	return _rejected_total


## 最近一次被拒绝的发布。无拒绝时返回 {}；有则返回
## {"event": StringName, "sequence": int, "rejected_total": int} 的副本。
## sequence 是被拒绝时总线已完成的发布序号，被拒绝的事件从未成为事件。
func last_rejected() -> Dictionary:
	return _last_rejected.duplicate(true)


func _notify(handler: Callable, event: GmgfEvent) -> String:
	if not handler.is_valid():
		return "invalid_callable"
	var result: Variant = handler.call(event)
	if result == null:
		return ""
	if not result is int:
		return "invalid_result"
	if result != OK:
		return "result_%d" % result
	return ""


func _append_trace(line: String) -> void:
	if _trace.size() < _TRACE_CAPACITY:
		_trace.append(line)
	else:
		_trace[_trace_next] = line
	_trace_next = (_trace_next + 1) % _TRACE_CAPACITY
