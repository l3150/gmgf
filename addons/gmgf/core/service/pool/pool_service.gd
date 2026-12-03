class_name GmgfPoolService
extends RefCounted
## 按对象身份记录空闲和借出状态，统一约束总容量。

var _factory: Callable
var _resetter: Callable
var _capacity: int = 0
var _idle: Array[Object] = []
var _borrowed: Dictionary[int, Object] = {}
var _reused: int = 0
var _invoking: bool = false
var _disposed: bool = false


## 配置一次无参工厂及容量。预热全部成功后才提交配置。
func configure(factory: Callable, capacity: int, warmup: int = 0) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _invoking:
		return ERR_BUSY
	if _capacity > 0:
		return ERR_ALREADY_IN_USE
	if (not factory.is_valid() or factory.get_argument_count() != 0
		or capacity <= 0 or warmup < 0 or warmup > capacity):
		return ERR_INVALID_PARAMETER
	var warmed: Dictionary[int, Object] = {}
	for index: int in range(warmup):
		var obj: Object = _create(factory)
		if _disposed:
			return ERR_UNAVAILABLE
		if obj == null or warmed.has(obj.get_instance_id()):
			return ERR_CANT_CREATE
		warmed[obj.get_instance_id()] = obj
	_factory = factory
	_capacity = capacity
	_idle.assign(warmed.values())
	return OK


## 注入接收一个对象的同步重置回调。空 Callable 清除该回调。
func set_resetter(resetter: Callable) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _invoking:
		return ERR_BUSY
	if not resetter.is_null() and (not resetter.is_valid() or resetter.get_argument_count() != 1):
		return ERR_INVALID_PARAMETER
	_resetter = resetter
	return OK


## 优先复用空闲对象。容量用尽、未配置或工厂未返回新对象时返回 null。
func acquire() -> Object:
	if _disposed or _invoking or _capacity == 0:
		return null
	var obj: Object
	if not _idle.is_empty():
		obj = _idle.pop_back()
		_reused += 1
	else:
		if _borrowed.size() == _capacity:
			return null
		obj = _create(_factory)
		if _disposed or obj == null or _borrowed.has(obj.get_instance_id()):
			return null
	_borrowed[obj.get_instance_id()] = obj
	return obj


## 重置并归还借出的对象。重复归还、外来对象和失效对象返回错误。
func release(obj: Object) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _invoking:
		return ERR_BUSY
	if not is_instance_valid(obj):
		return ERR_INVALID_PARAMETER
	var id: int = obj.get_instance_id()
	if not _borrowed.has(id):
		return ERR_ALREADY_EXISTS if _idle.has(obj) else ERR_DOES_NOT_EXIST
	var error: Error = reset_object(obj)
	if error != OK:
		return error
	_borrowed.erase(id)
	_idle.append(obj)
	return OK


## 将有效对象传给已注入的重置回调。
func reset_object(obj: Object) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _invoking:
		return ERR_BUSY
	if not is_instance_valid(obj):
		return ERR_INVALID_PARAMETER
	if _resetter.is_null():
		return OK
	if not _resetter.is_valid():
		return ERR_UNAVAILABLE
	_invoking = true
	_resetter.call(obj)
	_invoking = false
	return ERR_UNAVAILABLE if _disposed else OK


## 返回已借出且未归还的对象数。
func outstanding() -> int:
	return _borrowed.size()


## 报告空闲、借出、创建、复用和容量计数。
func stats() -> Dictionary:
	return {
		"idle": _idle.size(),
		"outstanding": outstanding(),
		"created": _idle.size() + outstanding(),
		"reused": _reused,
		"capacity": _capacity,
	}


## 清空所有对象和回调引用。存在未归还对象时返回对应诊断。
func dispose() -> GmgfDiagnostic:
	var unreturned: int = outstanding()
	_disposed = true
	_factory = Callable()
	_resetter = Callable()
	_idle.clear()
	_borrowed.clear()
	_capacity = 0
	_reused = 0
	if unreturned > 0:
		return GmgfDiagnostic.new(&"pool_outstanding", "对象池释放时 outstanding=%d" % unreturned, "service.pool")
	return null


func _create(factory: Callable) -> Object:
	if not factory.is_valid():
		return null
	_invoking = true
	var result: Variant = factory.call()
	_invoking = false
	if result is Object and is_instance_valid(result):
		return result
	return null
