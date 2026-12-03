class_name GmgfInspectorModel
extends RefCounted
## 记录单个运行会话的诊断计数和最近事件。

var _capacity: int
var _clock: Callable
var _modules: int = 0
var _services: int = 0
var _events_total: int = 0
var _errors: int = 0
var _entries: Array[Dictionary] = []


## 容量最小为 1。可注入返回单调微秒数的无参时钟，默认使用引擎时钟。
func _init(capacity: int = 200, clock: Callable = Callable()) -> void:
	_capacity = maxi(1, capacity)
	_clock = clock if clock.is_valid() else Time.get_ticks_usec


## 写入当前运行模块数，负数按 0 处理。
func set_module_count(n: int) -> void:
	_modules = maxi(0, n)


## 返回当前运行模块数。
func module_count() -> int:
	return _modules


## 写入当前可解析的服务数，负数按 0 处理。
func set_service_count(count: int) -> void:
	_services = maxi(0, count)


## 返回调用方最近一次写入的服务数。
func service_count() -> int:
	return _services


## 记录一次观察到的事件。仅在 tick_us 为负数时读取时钟。
func record_event(topic: StringName, source: StringName, tick_us: int = -1) -> void:
	var tick: int = tick_us if tick_us >= 0 else int(_clock.call())
	var index: int = _events_total % _capacity
	_events_total += 1
	var entry: Dictionary = {
		"seq": _events_total,
		"topic": topic,
		"source": source,
		"tick_us": tick,
	}
	if _entries.size() < _capacity:
		_entries.append(entry)
	else:
		_entries[index] = entry


## 按调用次数累计异常。同一错误码可重复记录。
func record_error(_code: StringName) -> void:
	_errors += 1


## 返回累计异常数。
func error_count() -> int:
	return _errors


## 返回累计事件数，包括已被覆盖的事件。
func events_total() -> int:
	return _events_total


## 计数仍保留在时间线且落在 (当前时刻 - 窗口, 当前时刻] 内的事件。
func events_per_second(window_us: int = 1_000_000) -> int:
	if window_us <= 0 or _entries.is_empty():
		return 0
	var now_us: int = _clock.call()
	var cutoff: int = now_us - window_us
	var count: int = 0
	for entry: Dictionary in _entries:
		var tick: int = entry["tick_us"]
		if tick > cutoff and tick <= now_us:
			count += 1
	return count


## 从最旧到最新返回事件记录。数组及记录字典都可由调用方独立修改。
func timeline() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	var oldest: int = overwrites() % _capacity
	for offset: int in range(_entries.size()):
		copy.append(_entries[(oldest + offset) % _capacity].duplicate())
	return copy


## 返回累计被环形缓冲覆盖的事件数。
func overwrites() -> int:
	return _events_total - _entries.size()


## 返回当前计数、最近一秒事件数和时间线容量。
func snapshot() -> Dictionary:
	return {
		"modules": _modules,
		"services": _services,
		"events_total": _events_total,
		"eps": events_per_second(),
		"errors": _errors,
		"timeline_size": _entries.size(),
		"overwrites": overwrites(),
		"capacity": _capacity,
	}


## 清空本轮计数和时间线，保留容量及时钟，下一条事件从序号 1 开始。
func clear() -> void:
	_modules = 0
	_services = 0
	_events_total = 0
	_errors = 0
	_entries.clear()
