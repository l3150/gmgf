extends SceneTree

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var event_name: StringName = GmgfEvents.MODULE_READY
	var sequences: Array[int] = []
	var failing_token: int = bus.subscribe(event_name, _broken_handler)
	bus.subscribe(event_name, func(event: GmgfEvent) -> void: sequences.append(event.sequence))

	_check(bus.publish(event_name) == OK, "断言错误不改变已接受发布的结果")
	_check(sequences == [1], "断言错误后的订阅者仍收到事件")
	_check(bus.trace_lines() == [
		"publish sequence=1 event=core.module_ready",
		"subscriber_error sequence=1 event=core.module_ready token=%d reason=script_error" % failing_token,
	], "脚本错误诊断精确定位到失败 token")
	bus.unsubscribe(failing_token)
	_check(bus.publish(event_name) == OK and sequences == [1, 2], "错误后总线恢复到可发布状态")

	print("P1-04-SCRIPT-CHECK checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _broken_handler(_event: GmgfEvent) -> Error:
	assert(false, "P1-04 subscriber assertion")
	return OK


func _check(condition: bool, observation: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("FAIL ", observation)
