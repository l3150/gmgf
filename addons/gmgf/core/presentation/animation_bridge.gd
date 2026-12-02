class_name GmgfAnimationBridge
extends RefCounted
## 将已提交的状态路径排队，并显式交付给调用方注入的表现入口。

var _mapping: Dictionary
var _sink: Object
var _source: Object
var _pending: Array[StringName] = []
var _flushing: bool = false


## 复制路径映射。sink 提供 travel(StringName) 和 set_param(StringName, Variant)。
func _init(mapping: Dictionary, sink: Object) -> void:
	_mapping = mapping.duplicate(true)
	_sink = sink


## 订阅根机、栈或其他提供 state_changed(StringName) 的来源。只接收绑定后的通知。
func bind(machine: Object) -> Error:
	if not is_instance_valid(machine) or not machine.has_signal(&"state_changed"):
		return ERR_INVALID_PARAMETER
	if not is_instance_valid(_sink) or not _sink.has_method(&"travel") or not _sink.has_method(&"set_param"):
		return ERR_INVALID_PARAMETER
	if is_same(machine, _source):
		return OK
	var connected: Error = machine.connect(&"state_changed", _enqueue)
	if connected == OK:
		unbind()
		_source = machine
	return connected


## 断开来源并丢弃尚未开始交付的通知。可以重复调用。
func unbind() -> void:
	if is_instance_valid(_source):
		_source.disconnect(&"state_changed", _enqueue)
	_source = null
	_pending.clear()


## 按提交顺序交付本批，每次先 travel，再按路径排序设置参数。
## 未映射路径调用空 travel，返回包含原路径的诊断。交付中新增的通知留到下一批。
func flush() -> Array[GmgfDiagnostic]:
	var diagnostics: Array[GmgfDiagnostic] = []
	if _flushing:
		return diagnostics
	_flushing = true
	var batch: Array[StringName] = _pending
	_pending = []
	for path: StringName in batch:
		if not _mapping.has(path):
			_sink.call(&"travel", &"")
			diagnostics.append(GmgfDiagnostic.new(&"animation_unmapped", "状态路径没有动画映射", String(path)))
			continue
		var entry: Dictionary = _mapping[path]
		_sink.call(&"travel", StringName(entry["travel"]))
		var params: Dictionary = entry.get("params", {})
		var paths: PackedStringArray = PackedStringArray(params.keys())
		paths.sort()
		for param: String in paths:
			_sink.call(&"set_param", StringName(param), params[param])
	_flushing = false
	return diagnostics


func _enqueue(path: StringName) -> void:
	_pending.append(path)
