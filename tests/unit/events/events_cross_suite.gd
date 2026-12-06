extends RefCounted
## F062 共享事件总线的重入与丢失（跨模块）。
## 覆盖拒绝计数、最近一次拒绝的副本语义、真实 GmgfModuleInstance 装配，
## 以及广播期间订阅变化、批量投递、顺序、错误隔离与 4 条反向对照。

const BUS_SERVICE: StringName = &"core.event_bus"
const OUTER: StringName = &"cross.outer"
const INNER: StringName = &"cross.inner"
const MIDDLE: StringName = &"cross.middle"
const OTHER: StringName = &"cross.other"
const THIRD: StringName = &"cross.third"
const NORMAL: StringName = &"cross.normal"


class BusProvider extends GmgfModuleInstance:
	var bus: GmgfEventBus

	func _init(shared_bus: GmgfEventBus) -> void:
		bus = shared_bus

	func services() -> Dictionary:
		return {BUS_SERVICE: bus}

	func dispose() -> Error:
		if not bus.is_disposed():
			bus.dispose()
		return OK


class Publisher extends GmgfModuleInstance:
	var bus: GmgfEventBus

	func _init(shared_bus: GmgfEventBus) -> void:
		bus = shared_bus

	func send(event_name: StringName, payload: Dictionary = {}) -> Error:
		return bus.publish(event_name, payload)


class ReentrantSubscriber extends GmgfModuleInstance:
	var bus: GmgfEventBus
	var watch: StringName
	var reenter_event: StringName
	var received: Array[GmgfEvent] = []
	var nested_results: Array[Error] = []
	var _token: int = 0

	func _init(shared_bus: GmgfEventBus, event_name: StringName, inner_name: StringName) -> void:
		bus = shared_bus
		watch = event_name
		reenter_event = inner_name

	func activate() -> Error:
		_token = bus.subscribe(watch, _on_event)
		return OK

	func _on_event(event: GmgfEvent) -> void:
		received.append(event)
		if not reenter_event.is_empty():
			nested_results.append(bus.publish(reenter_event))

	func dispose() -> Error:
		if _token != 0:
			bus.unsubscribe(_token)
			_token = 0
		return OK


class PassiveObserver extends GmgfModuleInstance:
	var bus: GmgfEventBus
	var watch: StringName
	var received: Array[GmgfEvent] = []
	var _token: int = 0

	func _init(shared_bus: GmgfEventBus, event_name: StringName) -> void:
		bus = shared_bus
		watch = event_name

	func activate() -> Error:
		_token = bus.subscribe(watch, func(event: GmgfEvent) -> void: received.append(event))
		return OK

	func dispose() -> Error:
		if _token != 0:
			bus.unsubscribe(_token)
			_token = 0
		return OK


class AssemblyRefs extends RefCounted:
	var host: GmgfModuleHost
	var result: GmgfStartResult
	var publisher: Publisher
	var reentrant: ReentrantSubscriber
	var second: ReentrantSubscriber
	var normal_observer: PassiveObserver
	var outer_observer: PassiveObserver


## 工厂闭包只捕获这个对象容器，避免宿主→工厂→装配结果→宿主的引用环。
class AssemblySlots extends RefCounted:
	var publisher: Publisher
	var reentrant: ReentrantSubscriber
	var second: ReentrantSubscriber
	var normal_observer: PassiveObserver
	var outer_observer: PassiveObserver


## 反向对照 19：接口坏成「恒 0」，计数类断言必须抓得住。
class ZeroCountBus extends GmgfEventBus:
	func rejected_publishes() -> int:
		return 0


## 反向对照 20：广播期间的重入被「静默投递」并返回 OK，而不是 ERR_BUSY。
class SilentBus extends GmgfEventBus:
	func publish_from(publisher_id: int, name: StringName, payload: Dictionary = {}) -> Error:
		if _disposed or not _publishing:
			return super.publish_from(publisher_id, name, payload)
		for token: int in _subscriptions.keys():
			var subscription: Variant = _subscriptions.get(token)
			if subscription == null or subscription.name != name or _disabled_scopes.has(subscription.scope):
				continue
			if subscription.publisher_id != 0 and subscription.publisher_id != publisher_id:
				continue
			_notify(subscription.handler, GmgfEvent.new(name, payload, _sequence))
		return OK


## 反向对照 21：把 ERR_UNAVAILABLE 也算进拒绝。
class UnavailableCountingBus extends GmgfEventBus:
	func publish_from(publisher_id: int, name: StringName, payload: Dictionary = {}) -> Error:
		if _disposed:
			_rejected_total += 1
			_last_rejected = {"event": name, "sequence": _sequence, "rejected_total": _rejected_total}
			return ERR_UNAVAILABLE
		return super.publish_from(publisher_id, name, payload)


## 反向对照 22：last_rejected 直接返回内部字典，不复制。
class RawLastBus extends GmgfEventBus:
	func last_rejected() -> Dictionary:
		return _last_rejected


static func run(record: Callable) -> void:
	_expect_initial_state(record)
	_expect_single_reentry(record)
	_expect_two_levels(record)
	_expect_dispose(record)
	_expect_copy(record)
	_expect_cross_module(record)
	_expect_unsubscribe_self(record)
	_expect_subscribe_during(record)
	_expect_bulk_delivery(record)
	_expect_same_publisher_order(record)
	_expect_script_error_isolation(record)
	_expect_reconnect(record)
	_expect_reverse_controls(record)


static func _expect_initial_state(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var last: Dictionary = bus.last_rejected()
	record.call(bus.rejected_publishes() == 0, "F062-1 新总线 rejected_publishes()==0")
	record.call(last is Dictionary and last.is_empty(), "F062-1 新总线 last_rejected() 为空字典")


static func _expect_single_reentry(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var nested_results: Array[Error] = []
	var inner_events: Array[GmgfEvent] = []
	var count_after_first: Array[int] = []
	var before: int = bus.rejected_publishes()
	bus.subscribe(INNER, func(event: GmgfEvent) -> void: inner_events.append(event))
	var outer_token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void:
		nested_results.append(bus.publish(INNER))
	)
	# 后置观察者：证明一次重入只 +1，内层被拒后没有第二次计数。
	var watcher_token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void:
		count_after_first.append(bus.rejected_publishes())
	)
	var outer_result: Error = bus.publish(OUTER)
	record.call(outer_result == OK, "F062-2 重入拒绝不改变外层发布成功结果")
	record.call(nested_results == [ERR_BUSY], "F062-2 内层 publish 返回 ERR_BUSY")
	record.call(before == 0 and bus.rejected_publishes() == 1, "F062-2 rejected_publishes() 由 0 变 1")
	record.call(inner_events.is_empty(), "F062-2 被拒绝的内层事件没有通知任何订阅者")
	record.call(count_after_first == [1], "F062-3 同一次重入只 +1，同广播内的后续观察者看到 1")
	record.call(bus.last_rejected() == {"event": INNER, "sequence": 1, "rejected_total": 1},
		"F062-2 last_rejected 记录内层事件名、外层序号与当前总数")
	record.call(bus.trace_lines() == [
		"publish sequence=1 event=cross.outer",
		"reentrant_publish sequence=1 event=cross.inner",
	], "F062-2 重入 trace 文案保持原样")
	bus.unsubscribe(outer_token)
	bus.unsubscribe(watcher_token)
	record.call(bus.publish(INNER) == OK and inner_events.size() == 1, "F062-2 广播结束后内层事件可正常发布")
	record.call(bus.rejected_publishes() == 1 and bus.last_rejected()["rejected_total"] == 1,
		"F062-3 正常发布不改变已记录的拒绝总数")
	bus.dispose()


static func _expect_two_levels(record: Callable) -> void:
	# bool 门只允许一层广播；三层尝试中最内层被拒一次，中间层回调仍完整执行。
	var bus: GmgfEventBus = GmgfEventBus.new()
	var middle_results: Array[Error] = []
	var middle_events: Array[GmgfEvent] = []
	var inner_events: Array[GmgfEvent] = []
	var middle_completed: Array[bool] = [false]
	bus.subscribe(INNER, func(event: GmgfEvent) -> void: inner_events.append(event))
	bus.subscribe(MIDDLE, func(event: GmgfEvent) -> void: middle_events.append(event))
	var outer_token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void:
		middle_results.append(bus.publish(MIDDLE))
		middle_completed[0] = true
	)
	var outer_result: Error = bus.publish(OUTER)
	record.call(outer_result == OK and middle_results == [ERR_BUSY], "F062-4 两层嵌套只拒绝最内层尝试，外层成功")
	record.call(bus.rejected_publishes() == 1, "F062-4 两层尝试最终计数==1")
	record.call(middle_completed[0] and middle_events.is_empty() and inner_events.is_empty(),
		"F062-4 中间层回调完成，未投递任何内层事件")
	record.call(bus.last_rejected() == {"event": MIDDLE, "sequence": 1, "rejected_total": 1},
		"F062-4 last_rejected 指向被拒的最内层事件")
	bus.unsubscribe(outer_token)
	record.call(bus.publish(MIDDLE) == OK and middle_events.size() == 1, "F062-4 广播结束后中间层事件正常投递")
	record.call(bus.rejected_publishes() == 1, "F062-4 后续正常发布不改变计数")
	bus.dispose()


static func _expect_dispose(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: bus.publish(INNER))
	bus.publish(OUTER)
	record.call(bus.rejected_publishes() == 1 and not bus.last_rejected().is_empty(), "F062-5 关闭前已有一次拒绝记录")
	bus.unsubscribe(token)
	var last_before: Dictionary = bus.last_rejected()
	record.call(bus.dispose() == OK, "F062-5 总线正常关闭")
	record.call(bus.publish(OUTER) == ERR_UNAVAILABLE, "F062-5 dispose 后的 publish 返回 ERR_UNAVAILABLE")
	record.call(bus.rejected_publishes() == 1, "F062-5 ERR_UNAVAILABLE 不计入拒绝，计数不变")
	record.call(bus.rejected_publishes() == 1 and bus.last_rejected() == last_before,
		"F062-6 dispose 后 rejected_publishes()/last_rejected() 仍可读且值不变")


static func _expect_copy(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: bus.publish(INNER))
	bus.publish(OUTER)
	var expected: Dictionary = {"event": INNER, "sequence": 1, "rejected_total": 1}
	var first: Dictionary = bus.last_rejected()
	record.call(first == expected, "F062-7 last_rejected 返回完整记录")
	first["event"] = &"tampered.event"
	first["sequence"] = 999
	first["rejected_total"] = 999
	record.call(bus.last_rejected() == expected, "F062-7 外部修改 event/sequence/rejected_total 不影响内部状态")
	record.call(bus.rejected_publishes() == 1, "F062-7 修改返回值不改变计数")
	bus.dispose()


static func _expect_cross_module(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var refs: AssemblyRefs = _assemble(bus)
	record.call(refs.result.ok and refs.result.entry != null,
		"F062-8 真实 GmgfModuleHost 装配 A/B 模块并共用同一总线")
	if not refs.result.ok or refs.publisher == null or refs.reentrant == null:
		refs.host.stop()
		return

	var host_outer: Array[GmgfEvent] = []
	var host_inner: Array[GmgfEvent] = []
	var host_third: Array[GmgfEvent] = []
	bus.subscribe(OUTER, func(event: GmgfEvent) -> void: host_outer.append(event))
	bus.subscribe(INNER, func(event: GmgfEvent) -> void: host_inner.append(event))
	bus.subscribe(THIRD, func(event: GmgfEvent) -> void: host_third.append(event))

	# F062-11 负向对照：B 发布、其余模块只订阅不发布。
	var normal_result: Error = refs.publisher.send(NORMAL)
	record.call(normal_result == OK and refs.normal_observer.received.size() == 1
		and bus.rejected_publishes() == 0, "F062-11 普通跨模块发布不产生拒绝，计数保持 0")

	# F062-8/F062-9：B 发布 OUTER，A 在回调里重入，内层 ERR_BUSY。
	var outer_result: Error = refs.publisher.send(OUTER, {"from": &"module_b"})
	record.call(outer_result == OK and bus.rejected_publishes() == 1,
		"F062-8 跨模块重入：外层 OK、总线计数 0→1")
	record.call(refs.reentrant.nested_results == [ERR_BUSY],
		"F062-8 A 模块回调内的 publish 返回 ERR_BUSY")
	record.call(refs.reentrant.received.size() == 1 and refs.outer_observer.received.size() == 1
		and host_outer.size() == 1, "F062-9 外层事件的所有订阅者各收到且只收到一次")
	record.call(host_inner.is_empty(), "F062-9 丢失的只有内层事件，内层订阅者没有收到")

	# F062-10：第二个模块先后重入，计数为 2，last_rejected 指向第二次。
	var other_result: Error = refs.publisher.send(OTHER)
	record.call(other_result == OK and bus.rejected_publishes() == 2,
		"F062-10 两个不同模块先后重入，拒绝计数为 2")
	record.call(bus.last_rejected() == {"event": THIRD, "sequence": 3, "rejected_total": 2},
		"F062-10 last_rejected 指向第二次被拒事件与当时的外层序号")
	record.call(refs.second.nested_results == [ERR_BUSY] and host_third.is_empty(),
		"F062-10 第二次重入同样 ERR_BUSY 且内层未投递")

	# F062-12：模块释放后（总线所有者关闭总线）再发布。
	var count_before_stop: int = bus.rejected_publishes()
	var last_before_stop: Dictionary = bus.last_rejected()
	host_outer.clear()
	var stop_errors: Array[GmgfDiagnostic] = refs.host.stop()
	record.call(stop_errors.is_empty() and bus.is_disposed(), "F062-12 宿主回收模块后总线所有者已关闭总线")
	var closed_result: Error = refs.publisher.send(OUTER)
	record.call(closed_result == ERR_UNAVAILABLE, "F062-12 模块释放后再发布返回 ERR_UNAVAILABLE")
	record.call(bus.rejected_publishes() == count_before_stop and bus.last_rejected() == last_before_stop,
		"F062-12 跨模块场景下 ERR_UNAVAILABLE 同样不计数")


static func _expect_unsubscribe_self(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var calls: Array[int] = []
	var tokens: Array[int] = []
	tokens.append(bus.subscribe(OUTER, func(_event: GmgfEvent) -> void:
		calls.append(1)
		bus.unsubscribe(tokens[0])
	))
	tokens.append(bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: calls.append(2)))
	tokens.append(bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: calls.append(3)))
	record.call(bus.publish(OUTER) == OK and calls == [1, 2, 3],
		"F062-13 派发中 unsubscribe 自己：本次其余订阅者仍全部收到")
	calls.clear()
	record.call(bus.publish(OUTER) == OK and calls == [2, 3],
		"F062-13 下次发布跳过已移除的自己，不跳号不漏")
	bus.dispose()


static func _expect_subscribe_during(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var late_calls: Array[int] = []
	var added: Array[bool] = [false]
	bus.subscribe(OUTER, func(_event: GmgfEvent) -> void:
		if not added[0]:
			added[0] = true
			bus.subscribe(OUTER, func(_later_event: GmgfEvent) -> void: late_calls.append(1))
	)
	record.call(bus.publish(OUTER) == OK and late_calls.is_empty(),
		"F062-14 派发中 subscribe 的新订阅者本次事件收不到")
	record.call(bus.publish(OUTER) == OK and late_calls == [1],
		"F062-14 新订阅者从下一次发布开始收到")
	bus.dispose()


static func _expect_bulk_delivery(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var counts: Array[int] = [0, 0, 0, 0, 0]
	for index: int in range(5):
		bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: counts[index] += 1)
	var accepted: int = 0
	for _iteration: int in range(1000):
		if bus.publish(OUTER) == OK:
			accepted += 1
	record.call(accepted == 1000, "F062-15 5 个订阅者×1000 次发布全部被接受")
	record.call(counts == [1000, 1000, 1000, 1000, 1000],
		"F062-15 每个订阅者恰好收到 1000 次，不丢不重")
	bus.dispose()


static func _expect_same_publisher_order(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var publisher_id: int = 424242
	var sequences: Array[int] = []
	var names: Array[StringName] = []
	bus.subscribe_from(publisher_id, OUTER, func(event: GmgfEvent) -> void:
		sequences.append(event.sequence)
		names.append(event.name)
	)
	var results: Array[Error] = [
		bus.publish_from(publisher_id, OUTER),
		bus.publish_from(publisher_id, OUTER),
		bus.publish_from(publisher_id, OUTER),
	]
	record.call(results == [OK, OK, OK], "F062-16 同一发布者连续 3 次发布成功")
	record.call(sequences == [1, 2, 3] and names == [OUTER, OUTER, OUTER],
		"F062-16 接收顺序与同一发布者发布顺序一致")
	bus.dispose()


static func _expect_script_error_isolation(record: Callable) -> void:
	# 冻结的 runner 将脚本错误视为失败；在子进程内触发真实脚本错误并核对隔离结果。
	var output: Array = []
	var exit_code: int = OS.execute(
		OS.get_executable_path(),
		["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "res://tests/unit/events/events_cross_script_error_check.gd"],
		output, true
	)
	var log: String = "".join(output)
	var marker: String = "F062-CROSS-SCRIPT-CHECK checks=6 failures=0"
	record.call(exit_code == 0 and log.contains(marker)
		and log.count("SCRIPT ERROR:") == 2,
		"F062-17 单个 handler 脚本错误时其余订阅者仍收到，总线不断链")
	record.call(log.contains("F062-CROSS-TRACE subscriber_error sequence=1 event=cross.outer token=")
		and log.contains("reason=script_error"),
		"F062-17 脚本错误留下 subscriber_error 诊断且不计入拒绝")
	if exit_code != 0 or not log.contains(marker):
		print(log)


static func _expect_reconnect(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: bus.publish(INNER))
	bus.publish(OUTER)
	var first_count: int = bus.rejected_publishes()
	var first_last: Dictionary = bus.last_rejected()
	bus.unsubscribe(token)
	var second_token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: bus.publish(INNER))
	bus.publish(OUTER)
	record.call([first_count, bus.rejected_publishes()] == [1, 2],
		"F062-18 断开并重连后拒绝计数单调递增，不因重连清零")
	record.call(bus.last_rejected()["rejected_total"] == 2
		and bus.last_rejected()["event"] == INNER
		and first_last["rejected_total"] == 1, "F062-18 重连前后的历史记录不串")
	bus.unsubscribe(second_token)
	bus.dispose()


static func _expect_reverse_controls(record: Callable) -> void:
	# 19：计数接口改成恒 0。
	record.call(_single_reentry_holds(GmgfEventBus.new()),
		"F062-19 正向对照：真实总线的单层重入计数断言成立")
	record.call(not _single_reentry_holds(ZeroCountBus.new()),
		"F062-19 反向对照：计数恒 0 的坏接口使同一断言失败")
	# 20：重入改成静默投递。
	record.call(_single_reentry_holds(GmgfEventBus.new()),
		"F062-20 正向对照：真实总线的单层重入断言成立")
	record.call(not _single_reentry_holds(SilentBus.new()),
		"F062-20 反向对照：静默投递使单层重入断言失败")
	record.call(_cross_reentry_holds(GmgfEventBus.new()),
		"F062-20 正向对照：真实跨模块装配的重入断言成立")
	record.call(not _cross_reentry_holds(SilentBus.new()),
		"F062-20 反向对照：静默投递使跨模块重入断言失败")
	# 21：ERR_UNAVAILABLE 计入拒绝。
	record.call(_unavailable_holds(GmgfEventBus.new()),
		"F062-21 正向对照：真实总线 dispose 后发布不计数")
	record.call(not _unavailable_holds(UnavailableCountingBus.new()),
		"F062-21 反向对照：把 UNAVAILABLE 计入拒绝使 dispose 断言失败")
	# 22：last_rejected 返回内部字典。
	record.call(_copy_holds(GmgfEventBus.new()),
		"F062-22 正向对照：真实总线 last_rejected 返回副本")
	record.call(not _copy_holds(RawLastBus.new()),
		"F062-22 反向对照：直接返回内部字典使副本断言失败")


static func _single_reentry_holds(bus: GmgfEventBus) -> bool:
	var before: int = bus.rejected_publishes()
	var nested: Array[Error] = []
	var token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void:
		nested.append(bus.publish(INNER))
	)
	var outer_result: Error = bus.publish(OUTER)
	bus.unsubscribe(token)
	return (
		before == 0
		and outer_result == OK
		and nested == [ERR_BUSY]
		and bus.rejected_publishes() == before + 1
	)


static func _cross_reentry_holds(bus: GmgfEventBus) -> bool:
	var refs: AssemblyRefs = _assemble(bus)
	if not refs.result.ok or refs.publisher == null or refs.reentrant == null:
		if refs.host != null:
			refs.host.stop()
		return false
	var before: int = bus.rejected_publishes()
	var outer_result: Error = refs.publisher.send(OUTER)
	var holds: bool = (
		outer_result == OK
		and refs.reentrant.nested_results == [ERR_BUSY]
		and bus.rejected_publishes() == before + 1
	)
	refs.host.stop()
	return holds


static func _unavailable_holds(bus: GmgfEventBus) -> bool:
	var token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: bus.publish(INNER))
	bus.publish(OUTER)
	bus.unsubscribe(token)
	var before: int = bus.rejected_publishes()
	if bus.dispose() != OK:
		return false
	var unavailable: Error = bus.publish(OUTER)
	return unavailable == ERR_UNAVAILABLE and bus.rejected_publishes() == before


static func _copy_holds(bus: GmgfEventBus) -> bool:
	var token: int = bus.subscribe(OUTER, func(_event: GmgfEvent) -> void: bus.publish(INNER))
	bus.publish(OUTER)
	bus.unsubscribe(token)
	var expected: Dictionary = {"event": INNER, "sequence": 1, "rejected_total": 1}
	var returned: Dictionary = bus.last_rejected()
	returned["event"] = &"tampered.event"
	returned["sequence"] = 999
	returned["rejected_total"] = 999
	return bus.last_rejected() == expected


static func _assemble(bus: GmgfEventBus) -> AssemblyRefs:
	var refs: AssemblyRefs = AssemblyRefs.new()
	# 工厂闭包只捕获实例容器，避免宿主→工厂→装配结果→宿主的引用环。
	var slots: AssemblySlots = AssemblySlots.new()
	var bus_module: GmgfModule = _module("test.cross.bus", ["core.event_bus"], [])
	var publisher_module: GmgfModule = _module(
		"test.cross.publisher", [], ["core.event_bus"]
	)
	var reentrant_module: GmgfModule = _module(
		"test.cross.reentrant", [], ["core.event_bus"]
	)
	var second_module: GmgfModule = _module(
		"test.cross.reentrant2", [], ["core.event_bus"]
	)
	var normal_module: GmgfModule = _module(
		"test.cross.normal_observer", [], ["core.event_bus"]
	)
	var outer_module: GmgfModule = _module(
		"test.cross.outer_observer", [], ["core.event_bus"]
	)
	var profile: GmgfProfile = GmgfProfile.new()
	profile.name = "F062 events_cross"
	profile.modules = [
		publisher_module, reentrant_module, second_module, normal_module, outer_module, bus_module,
	]
	var host: GmgfModuleHost = GmgfModuleHost.new()
	host.configure(profile, {
		bus_module.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return BusProvider.new(bus),
		publisher_module.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			var instance: Publisher = Publisher.new(context.services[BUS_SERVICE] as GmgfEventBus)
			slots.publisher = instance
			return instance,
		reentrant_module.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			var instance: ReentrantSubscriber = ReentrantSubscriber.new(
				context.services[BUS_SERVICE] as GmgfEventBus, OUTER, INNER
			)
			slots.reentrant = instance
			return instance,
		second_module.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			var instance: ReentrantSubscriber = ReentrantSubscriber.new(
				context.services[BUS_SERVICE] as GmgfEventBus, OTHER, THIRD
			)
			slots.second = instance
			return instance,
		normal_module.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			var instance: PassiveObserver = PassiveObserver.new(
				context.services[BUS_SERVICE] as GmgfEventBus, NORMAL
			)
			slots.normal_observer = instance
			return instance,
		outer_module.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			var instance: PassiveObserver = PassiveObserver.new(
				context.services[BUS_SERVICE] as GmgfEventBus, OUTER
			)
			slots.outer_observer = instance
			return instance,
	})
	refs.host = host
	refs.result = host.start()
	refs.publisher = slots.publisher
	refs.reentrant = slots.reentrant
	refs.second = slots.second
	refs.normal_observer = slots.normal_observer
	refs.outer_observer = slots.outer_observer
	return refs


static func _module(module_id: String, provides: Array[String], requires: Array[String]) -> GmgfModule:
	var module: GmgfModule = GmgfModule.new()
	module.id = module_id
	module.provides = PackedStringArray(provides)
	module.requires = PackedStringArray(requires)
	return module
