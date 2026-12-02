extends SceneTree

const ResumingState = preload("res://tests/support/stack_fixtures/resuming_state.gd")

var _failed: int = 0


func _initialize() -> void:
	var stack: GmgfStackMachine = GmgfStackMachine.new()
	var trace: Array[String] = []
	var base: ResumingState = ResumingState.new(&"base", trace)
	var overlay: ResumingState = ResumingState.new(&"overlay", trace)
	base.machine = weakref(stack)
	overlay.machine = weakref(stack)
	_check(stack.add_state(base.id, base).ok and stack.add_state(overlay.id, overlay).ok, "登记两个状态")
	_check(stack.start(base.id, 10).ok, "启动底层")
	var old_token: int = base.token
	overlay.on_enter = _broken
	var failed_push: GmgfResult = stack.push(overlay.id, 20)
	overlay.on_enter = Callable()
	_check(failed_push.code == &"state_error" and failed_push.errors.size() == 1, "压栈进入错误可定位")
	_check(stack.snapshot() == [&"base"] and failed_push.value == null
		and trace == ["base.enter", "base.exit", "overlay.enter", "overlay.exit", "base.resume"],
		"压栈失败回滚，实际序列 %s" % [trace])
	print("STACK_TRACE push ", trace)
	_check(base.resume_contexts == [10] and stack.is_token_valid(base.token) and not stack.is_token_valid(old_token),
		"回滚传入原上下文并签发新 token")
	_check(stack.push(overlay.id, 30).ok, "失败后可重新压栈")
	old_token = overlay.token
	trace.clear()
	base.on_resume = func() -> void:
		stack.push(overlay.id, 40)
		_broken()
	var failed_pop: GmgfResult = stack.pop(50)
	base.on_resume = Callable()
	_check(failed_pop.code == &"state_error" and failed_pop.errors.size() == 1, "弹栈恢复错误可定位")
	_check(stack.snapshot() == [&"base", &"overlay"] and failed_pop.value == null
		and trace == ["overlay.exit", "base.resume", "base.exit", "overlay.resume"],
		"弹栈失败回滚，实际序列 %s" % [trace])
	print("STACK_TRACE pop ", trace)
	_check(overlay.resume_contexts == [30] and stack.is_token_valid(overlay.token) and not stack.is_token_valid(old_token),
		"临时层沿原上下文恢复并替换 token")
	_check(stack.flush().value.is_empty(), "弹栈失败丢弃本次回调排队的压栈项")
	_check(stack.pop(60).ok and stack.top() == base.id and stack.stop().ok, "失败后可弹栈并停机")
	print("STACK_CALLBACK_ERRORS failed=%d" % _failed)
	quit(0 if _failed == 0 else 1)


static func _broken() -> void:
	var absent: Dictionary = {}
	var _value: Variant = absent["预期的栈回调错误"]


func _check(condition: bool, observation: String) -> void:
	print("STACK_CALLBACK ", condition, " ", observation)
	if not condition:
		_failed += 1
