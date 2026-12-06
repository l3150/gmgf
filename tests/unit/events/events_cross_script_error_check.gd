extends SceneTree
## F062 子进程：单个订阅者脚本错误时的隔离与拒绝计数。
## 断言错误必须在子进程内触发，避免污染固定 runner 的脚本错误监控。

const OUTER: StringName = &"cross.outer"

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var received: Array[int] = []
	bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: received.append(1))
	var failing_token: int = bus.subscribe(OUTER, _broken_handler)
	bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: received.append(2))

	var first: Error = bus.publish(OUTER)
	_check(first == OK, "脚本错误不改变已接受发布的结果")
	_check(received == [1, 2], "错误订阅者之前的订阅者仍收到")
	_check(bus.trace_lines() == [
		"publish sequence=1 event=cross.outer",
		"subscriber_error sequence=1 event=cross.outer token=%d reason=script_error" % failing_token,
	], "脚本错误诊断精确定位到失败 token")

	var second: Error = bus.publish(OUTER)
	_check(second == OK and received == [1, 2, 1, 2], "后续发布仍成功且隔离生效")
	_check(bus.rejected_publishes() == 0, "脚本错误不计入拒绝次数")
	_check(bus.last_rejected().is_empty(), "脚本错误不写入 last_rejected")

	for line: String in bus.trace_lines():
		print("F062-CROSS-TRACE ", line)
	print("F062-CROSS-SCRIPT-CHECK checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _broken_handler(_event: GmgfEvent) -> Error:
	assert(false, "F062 cross subscriber assertion")
	return OK


func _check(condition: bool, observation: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("FAIL ", observation)
