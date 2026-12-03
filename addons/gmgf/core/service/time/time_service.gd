class_name GmgfTimeService
extends RefCounted
## 由调用方显式推进游戏时间，按需从注入的时钟读取真实时间。

const USEC_PER_SECOND: float = 1000000.0
## 单个服务的计时回调调用深度上限。
const MAX_CALLBACK_DEPTH: int = 1


class ScheduledCall extends RefCounted:
	var deadline: float
	var interval: float
	var callback: Callable


var _clock: Callable
var _clock_calls: int = 0
var _game_time: float = 0.0
var _scale: float = 1.0
var _paused: bool = false
var _advancing: bool = false
var _disposed: bool = false
var _next_handle: int = 1
var _timers: Dictionary[int, ScheduledCall] = {}


## 接收返回微秒整数的无参时钟。空时钟使用引擎单调时钟。
func _init(clock: Callable = Callable()) -> void:
	_clock = clock


## 替换时钟。空时钟恢复默认来源。此调用不读取时钟。
func set_clock(clock: Callable) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not clock.is_null() and (not clock.is_valid() or clock.get_argument_count() != 0):
		return ERR_INVALID_PARAMETER
	_clock = clock
	return OK


## 返回实际时钟读取次数，包含默认来源与注入来源。
func clock_calls() -> int:
	return _clock_calls


## 返回时钟当前的秒数。失效时钟、无效返回值或释放后返回 0。
func real_time() -> float:
	if _disposed:
		return 0.0
	if _clock.is_null():
		_clock_calls += 1
		return float(Time.get_ticks_usec()) / USEC_PER_SECOND
	if not _clock.is_valid() or _clock.get_argument_count() != 0:
		return 0.0
	_clock_calls += 1
	var usec: Variant = _clock.call()
	return float(usec) / USEC_PER_SECOND if usec is int else 0.0


## 返回累计游戏秒数。
func game_time() -> float:
	return _game_time


## 暂停游戏时间和计时回调。
func pause() -> void:
	_paused = true


## 恢复游戏时间和计时回调。释放后调用无效。
func resume() -> void:
	if not _disposed:
		_paused = false


## 返回游戏时间当前是否暂停。
func is_paused() -> bool:
	return _paused


## 设置有限正倍速。非法值返回 ERR_INVALID_PARAMETER 并保留当前倍速。
func set_scale(value: float) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not is_finite(value) or value <= 0.0:
		return ERR_INVALID_PARAMETER
	_scale = value
	return OK


## 推进游戏时间并按到期顺序执行回调。同截止时刻按句柄顺序执行。
## 回调中新建的计时器留待下次推进，回调重入本方法返回 ERR_BUSY。
func advance(delta_sec: float) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _advancing:
		return ERR_BUSY
	if not is_finite(delta_sec) or delta_sec < 0.0:
		return ERR_INVALID_PARAMETER
	if _paused:
		return OK
	var target: float = _game_time + delta_sec * _scale
	if not is_finite(target):
		return ERR_INVALID_PARAMETER
	_game_time = target

	_advancing = true
	var handles: Array[int] = _timers.keys()
	while not _paused and not _disposed:
		var handle: int = _next_due(handles)
		if handle == 0:
			break
		var timer: ScheduledCall = _timers[handle]
		var next_deadline: float = timer.deadline + timer.interval
		if next_deadline <= timer.deadline or not is_finite(next_deadline) or not timer.callback.is_valid():
			_timers.erase(handle)
		else:
			timer.deadline = next_deadline
		if timer.callback.is_valid():
			timer.callback.call()
	_advancing = false
	return OK


## 在指定游戏秒数后调用一次。零秒在下一次推进时执行，无效请求返回 0。
func after(sec: float, callback: Callable) -> int:
	return _schedule(sec, 0.0, callback)


## 每隔指定游戏秒数调用一次。无效间隔或回调返回 0。
func every(sec: float, callback: Callable) -> int:
	if sec <= 0.0:
		return 0
	return _schedule(sec, sec, callback)


## 删除仍有效的计时器并返回是否删除。句柄作用域为当前服务。
func cancel(handle: int) -> bool:
	return _timers.erase(handle)


## 返回仍有待执行回调的计时器数量。
func pending() -> int:
	return _timers.size()


## 释放时钟和回调引用，永久使本实例的所有句柄失效。
func dispose() -> void:
	_disposed = true
	_paused = true
	_timers.clear()
	_clock = Callable()


func _schedule(sec: float, interval: float, callback: Callable) -> int:
	if _disposed or not is_finite(sec) or sec < 0.0:
		return 0
	if not callback.is_valid() or callback.get_argument_count() != 0:
		return 0
	var deadline: float = _game_time + sec
	if not is_finite(deadline) or (sec > 0.0 and deadline <= _game_time):
		return 0
	var handle: int = _next_handle
	_next_handle += 1
	var timer: ScheduledCall = ScheduledCall.new()
	timer.deadline = deadline
	timer.interval = interval
	timer.callback = callback
	_timers[handle] = timer
	return handle


func _next_due(handles: Array[int]) -> int:
	var next_handle: int = 0
	var next_deadline: float = INF
	for handle: int in handles:
		var timer: ScheduledCall = _timers.get(handle)
		if timer == null or timer.deadline > _game_time:
			continue
		if timer.deadline < next_deadline or (timer.deadline == next_deadline and handle < next_handle):
			next_handle = handle
			next_deadline = timer.deadline
	return next_handle
