class_name GmgfSettingsService
extends RefCounted
## 管理一份有类型的设置定义、当前值、脏标记和漏读计数。

signal _changed(key: StringName, value: Variant)

var _defaults: Dictionary[StringName, Variant] = {}
var _values: Dictionary[StringName, Variant] = {}
var _undeclared_reads: int = 0
var _dirty: bool = false
var _disposed: bool = false


## 声明设置。相同类型的重复声明保留原默认值和当前值。
func declare(key: StringName, type: int, default_value: Variant) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if key.is_empty() or type < TYPE_NIL or type >= TYPE_MAX:
		return ERR_INVALID_PARAMETER
	if _defaults.has(key) and typeof(_defaults[key]) != type:
		return ERR_ALREADY_EXISTS
	if typeof(default_value) != type:
		return ERR_INVALID_DATA
	if not _defaults.has(key):
		_defaults[key] = _copy_value(default_value)
	return OK


## 按顺序处理含 key、type 和 default_value 的声明，返回每条错误的索引、键和错误码。
func declare_all(defs: Array[Dictionary]) -> Array[Dictionary]:
	var errors: Array[Dictionary] = []
	for index: int in range(defs.size()):
		var definition: Dictionary = defs[index]
		var key: Variant = definition.get("key")
		var type: Variant = definition.get("type")
		var error: Error = ERR_INVALID_PARAMETER
		if (key is StringName or key is String) and type is int and definition.has("default_value"):
			error = declare(StringName(key), type, definition["default_value"])
		if error != OK:
			var label: StringName = StringName(key) if key is StringName or key is String else &""
			errors.append({"index": index, "key": label, "error": error})
	return errors


## 读取一个设置。未声明时返回 null 并计数，已释放时返回 null。
func get_value(key: StringName) -> Variant:
	if _disposed:
		return null
	if not _defaults.has(key):
		_undeclared_reads += 1
		return null
	return _copy_value(_values.get(key, _defaults[key]))


## 为原生 get() 提供设置读取。与对象属性同名的键应走 get_value()。
func _get(property: StringName) -> Variant:
	return get_value(property)


## 严格按声明类型写入。值改变时先写入并标脏，再通知订阅者。
func set_value(key: StringName, value: Variant) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not _defaults.has(key):
		return ERR_DOES_NOT_EXIST
	var default_value: Variant = _defaults[key]
	if typeof(value) != typeof(default_value):
		return ERR_INVALID_DATA
	if _values.get(key, default_value) == value:
		return OK
	_values[key] = _copy_value(value)
	_dirty = true
	_changed.emit(key, _copy_value(value))
	return OK


## 恢复默认值并标脏，即使原值已等于默认值。
func reset(key: StringName) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not _defaults.has(key):
		return ERR_DOES_NOT_EXIST
	_dirty = true
	return set_value(key, _defaults[key])


## 返回未声明键的累计读取次数。
func undeclared_reads() -> int:
	return _undeclared_reads


## 返回是否有尚未清除的脏标记。
func is_dirty() -> bool:
	return _dirty


## 清除脏标记。
func clear_dirty() -> void:
	_dirty = false


## 导出所有已声明设置的当前值。
func snapshot() -> Dictionary:
	var saved: Dictionary = {}
	for key: StringName in _defaults:
		saved[key] = get_value(key)
	return saved


## 按顺序应用已声明且类型匹配的设置，返回未知键，不增加漏读计数。
func apply(saved: Dictionary) -> Array[StringName]:
	var ignored: Array[StringName] = []
	if _disposed:
		return ignored
	for key: Variant in saved:
		if _disposed:
			break
		if (key is String or key is StringName) and _defaults.has(StringName(key)):
			set_value(StringName(key), saved[key])
		else:
			ignored.append(StringName(str(key)))
	return ignored


## 订阅同步变更通知。回调接收设置键和提交后的值。
func on_changed(callback: Callable) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not callback.is_valid() or callback.get_argument_count() != 2:
		return ERR_INVALID_PARAMETER
	if _changed.is_connected(callback):
		return ERR_ALREADY_EXISTS
	return _changed.connect(callback)


## 清空设置和通知订阅，使实例失效。重复释放安全。
func dispose() -> void:
	_disposed = true
	for connection: Dictionary in _changed.get_connections():
		_changed.disconnect(connection["callable"])
	_defaults.clear()
	_values.clear()
	_undeclared_reads = 0
	_dirty = false


func _copy_value(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	if typeof(value) >= TYPE_PACKED_BYTE_ARRAY:
		return value.duplicate()
	return value
