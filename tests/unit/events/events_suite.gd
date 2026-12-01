extends RefCounted

const Fixture = preload("res://tests/support/fixtures/event_fixture.gd")
const EVENT: StringName = DemoEvents.ACTION_COMPLETED


static func run(record: Callable) -> void:
	_expect_single_subscriber(record)
	_expect_order_and_tokens(record)
	_expect_sequence(record)
	_expect_reentrancy_rejected(record)
	_expect_scope_toggle(record)
	_expect_trace_bound(record)
	_expect_error_isolation(record)
	_expect_script_error_isolation(record)
	_expect_subscription_changes(record)
	_expect_committed_state(record)


static func _expect_single_subscriber(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var events: Array[GmgfEvent] = []
	var payload: Dictionary = {"id": &"fixture", "value": {"points": 7}}
	bus.subscribe(EVENT, func(event: GmgfEvent) -> void: events.append(event))
	record.call(bus.publish(EVENT, payload) == OK, "单订阅发布成功")
	record.call(events.size() == 1, "publish 返回时恰好通知一次")
	record.call(events.size() == 1 and events[0].name == EVENT, "订阅者收到指定事件名")
	record.call(events.size() == 1 and events[0].payload == payload, "订阅者读取原样 payload")


static func _expect_order_and_tokens(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var order: Array[int] = []
	var first: Callable = func(_event: GmgfEvent) -> void: order.append(1)
	var first_token: int = bus.subscribe(EVENT, first)
	var second_token: int = bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: order.append(2))
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: order.append(3))
	record.call(bus.publish(EVENT) == OK, "多订阅发布成功")
	record.call(order == [1, 2, 3], "三个订阅者按订阅先后同步执行")
	record.call(bus.unsubscribe(second_token), "有效 token 解除订阅")
	record.call(not bus.unsubscribe(second_token), "重复解除返回 false")
	order.clear()
	record.call(bus.publish(EVENT) == OK, "解除订阅后仍可发布")
	record.call(order == [1, 3], "已移除 token 不再收到通知")

	var repeated_token: int = bus.subscribe(EVENT, first)
	record.call(first_token != repeated_token, "同一 Callable 的两次订阅分别持有 token")
	order.clear()
	record.call(bus.publish(EVENT) == OK, "重复订阅可正常发布")
	record.call(order == [1, 3, 1], "重复订阅触发两次并保留先后顺序")


static func _expect_sequence(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var sequences: Array[int] = []
	bus.subscribe(EVENT, func(event: GmgfEvent) -> void: sequences.append(event.sequence))
	record.call(bus.trace_lines().is_empty(), "新总线的 trace 为空")
	record.call(bus.publish(EVENT) == OK, "第一次事实发布成功")
	record.call(bus.publish(GmgfEvents.MODULE_READY) == OK, "无匹配订阅者的发布成功")
	record.call(bus.publish(EVENT) == OK, "发布不同事件后仍可继续发布")
	record.call(sequences == [1, 3], "序号从 1 开始，跨事件名及无监听的发布递增")
	record.call(bus.trace_lines() == [
		"publish sequence=1 event=demo.action_completed",
		"publish sequence=2 event=core.module_ready",
		"publish sequence=3 event=demo.action_completed",
	], "正常发布每次写入一条按序 trace")


static func _expect_reentrancy_rejected(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var nested_errors: Array[Error] = []
	var inner_events: Array[int] = []
	var inner: StringName = GmgfEvents.MODULE_STOPPED
	var outer_token: int = bus.subscribe(EVENT, func(_event: GmgfEvent) -> void:
		nested_errors.append(bus.publish(inner))
	)
	bus.subscribe(inner, func(event: GmgfEvent) -> void: inner_events.append(event.sequence))
	record.call(bus.publish(EVENT) == OK, "重入拒绝不改变外层发布成功结果")
	record.call(nested_errors == [ERR_BUSY], "外层只调用一次，内部发布返回 ERR_BUSY")
	record.call(inner_events.is_empty(), "被拒绝的重入没有通知任何内层订阅者")
	record.call(bus.trace_lines() == [
		"publish sequence=1 event=demo.action_completed",
		"reentrant_publish sequence=1 event=core.module_stopped",
	], "重入只写入一条定位到外层序号和内层事件名的诊断")
	record.call(bus.unsubscribe(outer_token), "解除捕获总线的外层回调")
	record.call(bus.publish(inner) == OK, "广播返回后同一总线可继续发布")
	record.call(inner_events == [2], "重入未占用序号，也没有排队到后续发布")


static func _expect_scope_toggle(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var calls: Array[StringName] = []
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: calls.append(&"ui"), &"ui")
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: calls.append(&"audit"), &"audit")
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: calls.append(&"default"))
	record.call(bus.publish(EVENT) == OK, "作用域默认启用时可发布")
	record.call(calls == [&"ui", &"audit", &"default"], "三个作用域默认都收到通知")
	calls.clear()
	bus.set_scope_enabled(&"ui", false)
	record.call(bus.publish(EVENT) == OK, "禁用作用域后可发布")
	record.call(calls == [&"audit", &"default"], "只跳过被禁用作用域的订阅者")
	calls.clear()
	bus.set_scope_enabled(&"ui", true)
	record.call(bus.publish(EVENT) == OK, "恢复作用域后可发布")
	record.call(calls == [&"ui", &"audit", &"default"], "恢复后原订阅按原顺序执行")


static func _expect_trace_bound(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var accepted: int = 0
	for index: int in range(40):
		if bus.publish(EVENT) == OK:
			accepted += 1
	record.call(accepted == 40, "连续 40 次发布全部成功")
	var lines: Array[String] = bus.trace_lines(32)
	record.call(lines.size() == 32, "环形缓冲保留最近 32 条")
	var expected: Array[String] = []
	for sequence: int in range(9, 41):
		expected.append("publish sequence=%d event=demo.action_completed" % sequence)
	record.call(lines == expected, "缓冲按序保留第 9 至第 40 次发布")
	record.call(bus.trace_lines(100) == expected, "较大 limit 不突破容量上限")
	record.call(bus.trace_lines(2) == expected.slice(-2), "较小 limit 返回最近的记录")
	record.call(bus.trace_lines(0).is_empty() and bus.trace_lines(-1).is_empty(), "非正 limit 返回空数组")
	lines.clear()
	record.call(bus.trace_lines() == expected, "调用方编辑返回数组不影响缓冲内容")


static func _expect_error_isolation(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var order: Array[int] = []
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: order.append(1))
	var failing_token: int = bus.subscribe(EVENT, func(_event: GmgfEvent) -> Error:
		order.append(2)
		return ERR_INVALID_DATA
	)
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> Error:
		order.append(3)
		return OK
	)
	record.call(bus.publish(EVENT) == OK, "订阅者返回非零错误码时事实发布仍成功")
	record.call(order == [1, 2, 3], "失败订阅者之后的订阅者仍被通知")
	record.call(bus.trace_lines() == [
		"publish sequence=1 event=demo.action_completed",
		"subscriber_error sequence=1 event=demo.action_completed token=%d reason=result_%d"
			% [failing_token, ERR_INVALID_DATA],
	], "非零返回值留下一条含失败 token 和错误码的诊断")


static func _expect_script_error_isolation(record: Callable) -> void:
	# 冻结的 runner 将脚本错误视为失败。在子进程内保留真实断言错误并核对隔离结果。
	var output: Array = []
	var exit_code: int = OS.execute(
		OS.get_executable_path(),
		["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "res://tests/unit/events/script_error_check.gd"],
		output, true
	)
	var log: String = "".join(output)
	var expected_error: String = "SCRIPT ERROR: Assertion failed: P1-04 subscriber assertion"
	var observed_error: bool = log.count("ERROR:") == 1 and log.contains(expected_error)
	record.call(observed_error, "固定引擎实际报告订阅者的断言错误")
	record.call(exit_code == 0 and log.contains("P1-04-SCRIPT-CHECK checks=4 failures=0"),
		"断言错误有诊断，后续订阅仍执行，当前及下次发布均成功")
	if observed_error and exit_code == 0:
		print(expected_error)
	else:
		print(log)


static func _expect_subscription_changes(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var tokens: Array[int] = []
	var calls: Array[int] = []
	var updating_token: int = bus.subscribe(EVENT, func(_event: GmgfEvent) -> void:
		bus.unsubscribe(tokens[0])
		bus.set_scope_enabled(&"ui", false)
		bus.subscribe(EVENT, func(_later_event: GmgfEvent) -> void: calls.append(3))
	)
	tokens.append(bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: calls.append(1)))
	bus.subscribe(EVENT, func(_event: GmgfEvent) -> void: calls.append(2), &"ui")
	record.call(bus.publish(EVENT) == OK and calls.is_empty(),
		"广播中移除或禁用立即生效，新增订阅从下次发布生效")
	record.call(bus.unsubscribe(updating_token), "解除修改订阅的回调")
	bus.set_scope_enabled(&"ui", true)
	record.call(bus.publish(EVENT) == OK and calls == [2, 3], "下次发布按序调用恢复及新增订阅")


static func _expect_committed_state(record: Callable) -> void:
	var host: GmgfModuleHost = Fixture.make_host()
	var started: GmgfStartResult = host.start()
	record.call(started.ok and started.entry != null, "宿主通过已声明服务装配总线和计数模块")
	if not started.ok or started.entry == null:
		return
	var bus: GmgfEventBus = started.entry.get_service(Fixture.BUS_SERVICE) as GmgfEventBus
	var counter: Fixture.Counter = started.entry.get_service(Fixture.COUNTER_SERVICE) as Fixture.Counter
	record.call(bus != null and counter != null, "宿主向调用方发布总线和计数实例")
	if bus == null or counter == null:
		host.stop()
		return

	var snapshots: Array[int] = []
	var payloads: Array[Dictionary] = []
	var token: int = bus.subscribe(EVENT, func(event: GmgfEvent) -> void:
		snapshots.append(counter.value)
		payloads.append(event.payload)
	)
	record.call(counter.value == 0, "RefCounted 计数器提交前的值为 0")
	record.call(counter.commit(0x123456789abcdef) == OK, "直接 API 写入计数后同步发布事实")
	record.call(snapshots == [0x123456789abcdef], "订阅者读取到位值完整的已提交整数")
	record.call(payloads == [{"value": 0x123456789abcdef}], "事件携带与已提交状态相同的值")
	record.call(bus.unsubscribe(token), "调用方在停止宿主前移除观察者")
	record.call(host.stop().is_empty(), "持有总线的测试宿主正常停止")
