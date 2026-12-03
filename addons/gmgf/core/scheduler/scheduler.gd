class_name GmgfScheduler
extends RefCounted
## 按调用方提供的游戏时间增量派发单次与周期任务。


class ScheduledTask extends RefCounted:
	var deadline: float
	var interval: float
	var callback: Callable


var _tasks: Dictionary[int, ScheduledTask] = {}
var _next_handle: int = 1
var _game_time: float = 0.0
var _paused: bool = false
var _dispatching: bool = false
var _disposed: bool = false


## 登记单次任务。零延迟在下一次派发时触发。失败返回 0。
func after(delay_sec: float, callback: Callable) -> int:
	return _schedule(delay_sec, 0.0, callback)


## 登记周期任务。首次触发经过一个周期，周期必须为正。失败返回 0。
func every(interval_sec: float, callback: Callable) -> int:
	if interval_sec <= 0.0:
		return 0
	return _schedule(interval_sec, interval_sec, callback)


## 取消当前实例的待执行句柄，返回是否移除任务。
func cancel(handle: int) -> bool:
	return _tasks.erase(handle)


func game_time() -> float:
	return _game_time


func pending() -> int:
	return _tasks.size()


func is_paused() -> bool:
	return _paused


## 冻结游戏时间并中止当前批次的后续派发。
func pause() -> void:
	_paused = true


## 恢复后在冻结时刻派发已到期任务。回调内调用返回 ERR_BUSY。
func resume() -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _dispatching:
		return ERR_BUSY
	if _paused:
		_paused = false
		_dispatch_due()
	return OK


## 提交游戏时间增量并派发到期任务。暂停期间丢弃有效增量。
func advance(delta_sec: float) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _dispatching:
		return ERR_BUSY
	if not is_finite(delta_sec) or delta_sec < 0.0:
		return ERR_INVALID_PARAMETER
	if _paused:
		return OK
	var target: float = _game_time + delta_sec
	if not is_finite(target):
		return ERR_INVALID_PARAMETER
	_game_time = target
	_dispatch_due()
	return OK


## 永久关闭实例并释放所有待执行回调。
func dispose() -> void:
	_disposed = true
	_paused = true
	_tasks.clear()


func _schedule(delay_sec: float, interval_sec: float, callback: Callable) -> int:
	if _disposed or not is_finite(delay_sec) or delay_sec < 0.0:
		return 0
	if not callback.is_valid() or callback.get_argument_count() != 0:
		return 0
	var deadline: float = _game_time + delay_sec
	if not is_finite(deadline) or (delay_sec > 0.0 and deadline <= _game_time):
		return 0
	var handle: int = _next_handle
	_next_handle += 1
	var task: ScheduledTask = ScheduledTask.new()
	task.deadline = deadline
	task.interval = interval_sec
	task.callback = callback
	_tasks[handle] = task
	return handle


func _dispatch_due() -> void:
	var due: Array[int] = []
	for handle: int in _tasks:
		if _tasks[handle].deadline <= _game_time:
			due.append(handle)
	due.sort_custom(func(a: int, b: int) -> bool:
		var first: float = _tasks[a].deadline
		var second: float = _tasks[b].deadline
		return a < b if first == second else first < second
	)

	_dispatching = true
	for handle: int in due:
		if _paused:
			break
		var task: ScheduledTask = _tasks.get(handle)
		if task == null:
			continue
		if not task.callback.is_valid():
			_tasks.erase(handle)
			continue
		if task.interval == 0.0:
			_tasks.erase(handle)
		else:
			# 跳过已错过的周期，保持登记时的周期相位。
			var elapsed: float = _game_time - task.deadline
			var next_deadline: float = _game_time + (task.interval - fmod(elapsed, task.interval))
			if is_finite(next_deadline) and next_deadline > _game_time:
				task.deadline = next_deadline
			else:
				_tasks.erase(handle)
		task.callback.call()
	_dispatching = false
