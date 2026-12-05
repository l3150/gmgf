class_name GmgfFsmFeedModel
extends RefCounted
## 轮询调用方登记的状态机，只保留弱引用和监控用的值。


class Attachment extends RefCounted:
	var machine: WeakRef
	var history: Array[Dictionary] = []
	var active_state: StringName
	var frame_errors: Array[String] = []
	var result_errors: Array[String] = []


var _attachments: Dictionary[StringName, Attachment] = {}
var _transitions: Array[Dictionary] = []
var _capacity: int
var _sequence: int = 0


func _init(capacity: int = 200) -> void:
	_capacity = maxi(1, capacity)


## 路径是调用方提供的标识。登记不会启动状态机。
## 在参数边界接收 Variant，以便已释放的对象也能返回错误码。
func attach(path: StringName, machine: Variant) -> Error:
	if machine == null:
		return ERR_DOES_NOT_EXIST
	if typeof(machine) != TYPE_OBJECT:
		return ERR_INVALID_PARAMETER
	if not is_instance_valid(machine):
		return ERR_DOES_NOT_EXIST
	if path.is_empty() or not machine is GmgfStateMachine:
		return ERR_INVALID_PARAMETER
	if _attachments.has(path):
		return ERR_ALREADY_EXISTS
	var attachment: Attachment = Attachment.new()
	attachment.machine = weakref(machine)
	attachment.active_state = (machine as GmgfStateMachine).active_path()
	_attachments[path] = attachment
	return OK


## 停止观察该路径，保留已收录的历史转换。
func detach(path: StringName) -> void:
	_attachments.erase(path)


## 记录直接返回给调用方的诊断，例如登记非法转换或启动失败。
## 同一路径保留最近一次显式报告的结果，与帧诊断分别更新。
func observe_result(path: StringName, result: GmgfResult) -> Error:
	var attachment: Attachment = _attachments.get(path)
	if attachment == null:
		return ERR_DOES_NOT_EXIST
	if result == null:
		return ERR_INVALID_PARAMETER
	attachment.result_errors = _describe_errors(path, result.errors)
	return OK


## 更新各机活动路径、帧诊断和可观察到的新转换，移除已释放的机器。
func poll() -> void:
	for path: StringName in machines():
		var attachment: Attachment = _attachments[path]
		var machine: GmgfStateMachine = attachment.machine.get_ref() as GmgfStateMachine
		if machine == null:
			detach(path)
			continue
		attachment.active_state = machine.active_path()
		attachment.frame_errors = _describe_errors(path, machine.last_errors())
		var current: Array[Dictionary] = []
		for record: Dictionary in machine.history():
			var row: Dictionary = {
				"from": record["from"], "to": record["to"], "trigger": record["trigger"],
			}
			if record.has("path"):
				row["path"] = record["path"]
			current.append(row)
		var retained: int = _history_overlap(attachment.history, current)
		for index: int in range(retained, current.size()):
			_sequence += 1
			var entry: Dictionary = current[index].duplicate()
			entry["machine"] = path
			entry["seq"] = _sequence
			_transitions.append(entry)
		attachment.history = current
	if _transitions.size() > _capacity:
		_transitions = _transitions.slice(_transitions.size() - _capacity)


func machines() -> Array[StringName]:
	return _attachments.keys()


func current_states() -> Dictionary:
	var states: Dictionary[StringName, StringName] = {}
	for path: StringName in _attachments:
		states[path] = _attachments[path].active_state
	return states


func transitions() -> Array[Dictionary]:
	return _transitions.duplicate(true)


func errors() -> Array[String]:
	var messages: Array[String] = []
	for path: StringName in _attachments:
		var attachment: Attachment = _attachments[path]
		messages.append_array(attachment.frame_errors)
		messages.append_array(attachment.result_errors)
	return messages


## 原生历史为滑动窗口。最长的旧后缀与新前缀重叠部分已收录。
static func _history_overlap(previous: Array[Dictionary], current: Array[Dictionary]) -> int:
	for size: int in range(mini(previous.size(), current.size()), 0, -1):
		if previous.slice(previous.size() - size) == current.slice(0, size):
			return size
	return 0


static func _describe_errors(path: StringName, diagnostics: Array[GmgfDiagnostic]) -> Array[String]:
	var messages: Array[String] = []
	for diagnostic: GmgfDiagnostic in diagnostics:
		messages.append("%s: %s [%s] %s" % [path, diagnostic.code, diagnostic.subject, diagnostic.message])
	return messages
