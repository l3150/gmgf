class_name GmgfCommandQueue
extends RefCounted
## 由调用方显式推进的单作用域、同步命令队列。

const INVALID_COMMAND: StringName = &"invalid_command"
const BUSY: StringName = &"busy"
const INVALID_CONSUMER: StringName = &"invalid_consumer"
const INVALID_CONSUMER_RESULT: StringName = &"invalid_consumer_result"
const DISPOSED: StringName = &"disposed"
const _TRACE_CAPACITY: int = 32

var _pending: Array[Dictionary] = []
var _trace: Array[Dictionary] = []
var _next_sequence: int = 1
var _head: int = 0
var _ticking: bool = false
var _disposed: bool = false


## 校验命令并按调用顺序入队。成功 value 为队列内的提交序号。
func submit(command: GmgfCommand) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "命令队列已释放")

	var entry: Dictionary = {
		"sequence": _next_sequence,
		"action": command.action if command != null else &"",
		"submitter_id": command.submitter_id if command != null else &"",
		"target_id": command.target_id if command != null else &"",
	}
	_next_sequence += 1
	if command == null:
		return _reject(entry, INVALID_COMMAND, "命令为空")
	if String(command.action).strip_edges().is_empty():
		return _reject(entry, GmgfResult.MISSING_FIELD, "action 不能为空或仅含空白")
	if String(command.submitter_id).strip_edges().is_empty():
		return _reject(entry, GmgfResult.MISSING_FIELD, "submitter_id 不能为空或仅含空白")
	if String(command.target_id).strip_edges().is_empty():
		return _reject(entry, GmgfResult.MISSING_FIELD, "target_id 不能为空或仅含空白")

	_pending.append(entry)
	_record(entry, &"accepted", GmgfResult.OK)
	return GmgfResult.success(entry["sequence"])


## 同步交付 tick 开始时已入队的命令。consume 接收一个 GmgfCommand，返回 GmgfResult。
## 成功 value 是交付次数。每条结果写入诊断，消费者拒绝的命令也计一次交付。
func tick(consume: Callable) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "命令队列已释放")
	if _ticking:
		return GmgfResult.failure(BUSY, "当前 tick 尚未结束")
	if not consume.is_valid() or consume.get_argument_count() != 1:
		return GmgfResult.failure(INVALID_CONSUMER, "消费者必须接收一个命令")

	_ticking = true
	var batch_end: int = _pending.size()
	while _head < batch_end and consume.is_valid():
		var entry: Dictionary = _pending[_head]
		_head += 1
		var command: GmgfCommand = GmgfCommand.new(entry["action"], entry["submitter_id"], entry["target_id"])
		var outcome: Variant = consume.call(command)
		if _disposed:
			_ticking = false
			return GmgfResult.failure(DISPOSED, "消费期间命令队列已释放")
		var code: StringName = outcome.code if outcome is GmgfResult else INVALID_CONSUMER_RESULT
		_record(entry, &"consumed", code)

	var delivered: int = _head
	if delivered > 0:
		_pending = _pending.slice(delivered)
	_head = 0
	_ticking = false
	if delivered < batch_end:
		return GmgfResult.failure(INVALID_CONSUMER, "消费期间消费者失效，尚未交付的命令仍在队列中")
	return GmgfResult.success(delivered)


## 返回尚未交付的命令数。
func pending_count() -> int:
	return _pending.size() - _head


## 按发生顺序返回最近的诊断副本，每条包含提交序号、三个 ID、阶段和结果码。
func diagnostics() -> Array[Dictionary]:
	return _trace.duplicate(true)


## 永久关闭队列，清空待处理命令与诊断。可重复调用。
func dispose() -> void:
	_disposed = true
	_pending.clear()
	_trace.clear()
	_head = 0


func _reject(entry: Dictionary, code: StringName, message: String) -> GmgfResult:
	_record(entry, &"rejected", code)
	return GmgfResult.failure(code, message)


func _record(entry: Dictionary, stage: StringName, code: StringName) -> void:
	var diagnostic: Dictionary = entry.duplicate()
	diagnostic["stage"] = stage
	diagnostic["code"] = code
	if _trace.size() == _TRACE_CAPACITY:
		_trace.pop_front()
	_trace.append(diagnostic)
