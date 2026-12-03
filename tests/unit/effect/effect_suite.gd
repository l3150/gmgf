extends RefCounted

const EFFECT: StringName = &"attribute_bonus"
const SOURCE: StringName = &"source_a"
const OTHER_SOURCE: StringName = &"source_b"


static func run(record: Callable) -> void:
	_check_stacking(record)
	_check_expiration(record)
	_check_expiration_order(record)
	_check_pause(record)
	_check_validation(record)
	_check_disposal(record)
	_check_engine_boundary(record)


static func _check_stacking(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)
	var definition: GmgfEffectDefinition = _definition(EFFECT, 4.0, 2)
	_expect(record, "F026-A1 首次应用建立一项一层",
		[effects.apply(definition, SOURCE), effects.active_count(), effects.stack_count(EFFECT, SOURCE)], [OK, 1, 1])
	time.advance(2.0)
	var equivalent: GmgfEffectDefinition = _definition(EFFECT, 4.0, 2)
	_expect(record, "F026-A1 同源同定义合并为一项两层且仅有一个计时器",
		[effects.apply(equivalent, SOURCE), effects.active_count(), effects.stack_count(EFFECT, SOURCE), time.pending()],
		[OK, 1, 2, 1])
	_expect(record, "F026-A1 合并将整项刷新到完整时长", effects.remaining_time(EFFECT, SOURCE), 4.0)
	time.advance(2.0)
	_expect(record, "F026-A1 过旧截止时间后合并效果仍在",
		[effects.stack_count(EFFECT, SOURCE), effects.remaining_time(EFFECT, SOURCE)], [2, 2.0])
	_expect(record, "F026-A1 达到上限时保留层数并刷新时长",
		[effects.apply(definition, SOURCE), effects.stack_count(EFFECT, SOURCE), effects.remaining_time(EFFECT, SOURCE)],
		[OK, 2, 4.0])
	var single: GmgfEffectDefinition = _definition(&"single_layer", 3.0, 1)
	_expect(record, "F026-A1 不同来源和不同定义独立计时",
		[effects.apply(definition, OTHER_SOURCE), effects.apply(single, SOURCE), effects.active_count(), time.pending(),
			effects.stack_count(EFFECT, SOURCE), effects.stack_count(EFFECT, OTHER_SOURCE)], [OK, OK, 3, 3, 2, 1])
	time.advance(1.0)
	_expect(record, "F026-A1 上限一仅刷新时长",
		[effects.apply(single, SOURCE), effects.active_count(), effects.stack_count(single.id, SOURCE), effects.remaining_time(single.id, SOURCE)],
		[OK, 3, 1, 3.0])
	var other_entity: GmgfEffectSet = GmgfEffectSet.new(time)
	_expect(record, "F026-A1 共享时钟的另一实体有独立层数",
		[other_entity.apply(definition, SOURCE), other_entity.stack_count(EFFECT, SOURCE), effects.stack_count(EFFECT, SOURCE)], [OK, 1, 2])
	other_entity.dispose()
	effects.dispose()


static func _check_expiration(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)
	var definition: GmgfEffectDefinition = _definition(EFFECT, 2.0, 3)
	var events: Array[GmgfEvent] = []
	var observed: Array[Array] = []
	var token: int = effects.subscribe_ended(func(event: GmgfEvent) -> void:
		events.append(event)
		observed.append([effects.active_count(), effects.stack_count(EFFECT, SOURCE), effects.remaining_time(EFFECT, SOURCE),
			effects.apply(definition, SOURCE), effects.dispose()])
	)
	_expect(record, "F026-A2 订阅并应用两层效果",
		[token > 0, effects.apply(definition, SOURCE), effects.apply(definition, SOURCE)], [true, OK, OK])
	time.advance(1.5)
	_expect(record, "F026-A2 截止前仍有效且无结束事件",
		[effects.active_count(), effects.remaining_time(EFFECT, SOURCE), events.size()], [1, 0.5, 0])
	_expect(record, "F026-A2 到期自动移除且只触发一次结束事件",
		[time.advance(0.5), effects.active_count(), time.pending(), events.size()], [OK, 0, 0, 1])
	var event: GmgfEvent = events.front() if not events.is_empty() else null
	_expect(record, "F026-A2 结束事件携带定义来源层数和截止游戏时间",
		[event.name, event.payload, event.sequence] if event != null else [],
		[GmgfEffectSet.ENDED, {"effect_id": EFFECT, "source_id": SOURCE, "stack_count": 2, "expires_at": 2.0}, 1])
	_expect(record, "F026-A2 通知可观察已移除状态并拒绝重入写入",
		observed, [[0, 0, 0.0, ERR_BUSY, ERR_BUSY]])
	time.advance(0.0)
	time.advance(100.0)
	_expect(record, "F026-A2 后续推进不会重复通知", events.size(), 1)
	_expect(record, "F026-A2 到期后重新应用建立全新的单层效果",
		[effects.apply(definition, SOURCE), effects.stack_count(EFFECT, SOURCE), time.pending()], [OK, 1, 1])
	_expect(record, "F026-A2 退订后到期仍会移除且无新增通知",
		[effects.unsubscribe(token), effects.unsubscribe(token), time.advance(2.0), effects.active_count(), events.size()],
		[true, false, OK, 0, 1])
	effects.dispose()


static func _check_expiration_order(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)
	var definition: GmgfEffectDefinition = _definition(EFFECT, 1.0, 2)
	var order: Array[StringName] = []
	effects.subscribe_ended(func(event: GmgfEvent) -> void: order.append(event.payload["source_id"]))
	effects.apply(_definition(&"later", 2.0, 1), &"source_c")
	effects.apply(definition, OTHER_SOURCE)
	effects.apply(definition, SOURCE)
	_expect(record, "F026-A2 跨越多个截止时间按截止时间和计时器登记顺序通知",
		[time.advance(3.0), order, effects.active_count(), time.pending()], [OK, [OTHER_SOURCE, SOURCE, &"source_c"], 0, 0])
	effects.dispose()


static func _check_pause(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)
	var events: Array[GmgfEvent] = []
	effects.subscribe_ended(func(event: GmgfEvent) -> void: events.append(event))
	effects.apply(_definition(EFFECT, 5.0, 2), SOURCE)
	time.advance(1.0)
	var before: float = effects.remaining_time(EFFECT, SOURCE)
	time.pause()
	_expect(record, "F026-A3 暂停时效果剩余时间不减少",
		[before, time.advance(100.0), effects.remaining_time(EFFECT, SOURCE), time.game_time(), events.size()], [4.0, OK, 4.0, 1.0, 0])
	time.resume()
	_expect(record, "F026-A3 恢复后剩余时间按游戏倍速继续减少",
		[time.set_scale(2.0), time.advance(1.0), effects.remaining_time(EFFECT, SOURCE), time.clock_calls()], [OK, OK, 2.0, 0])
	_expect(record, "F026-A3 恢复后累计游戏时间到期才通知",
		[time.advance(1.0), time.game_time(), effects.active_count(), events.size()], [OK, 5.0, 0, 1])
	effects.dispose()


static func _check_validation(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)
	var definition: GmgfEffectDefinition = _definition(EFFECT, 3.0, 2)
	_expect(record, "F026 未注入游戏时钟时拒绝应用", GmgfEffectSet.new(null).apply(definition, SOURCE), ERR_UNCONFIGURED)
	_expect(record, "F026 拒绝缺失定义或空身份",
		[effects.apply(null, SOURCE), effects.apply(_definition(&"", 3.0, 2), SOURCE), effects.apply(definition, &"")],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	for duration: float in [0.0, -1.0, INF, NAN]:
		_expect(record, "F026 拒绝无效时长 duration=%s" % duration,
			effects.apply(_definition(EFFECT, duration, 2), SOURCE), ERR_INVALID_PARAMETER)
	_expect(record, "F026 无效叠层上限不创建效果或计时器",
		[effects.apply(_definition(EFFECT, 3.0, 0), SOURCE), effects.active_count(), time.pending()], [ERR_INVALID_PARAMETER, 0, 0])
	effects.apply(definition, SOURCE)
	time.advance(1.0)
	definition.duration_seconds = 10.0
	_expect(record, "F026 同一项配置冲突保留原层数和截止时间",
		[effects.apply(definition, SOURCE), effects.apply(_definition(EFFECT, 3.0, 3), SOURCE),
			effects.stack_count(EFFECT, SOURCE), effects.remaining_time(EFFECT, SOURCE), time.pending()],
		[ERR_ALREADY_IN_USE, ERR_ALREADY_IN_USE, 1, 2.0, 1])
	var definition_ref: WeakRef = weakref(definition)
	definition = null
	_expect(record, "F026 活跃效果只保留配置值", definition_ref.get_ref() != null, false)
	effects.dispose()
	time.advance(1.0e20)
	var later: GmgfEffectSet = GmgfEffectSet.new(time)
	_expect(record, "F026 无法表示的截止时间不留下状态",
		[later.apply(_definition(EFFECT, 1.0, 1), SOURCE), later.active_count(), time.pending()], [ERR_PARAMETER_RANGE_ERROR, 0, 0])
	time.dispose()
	_expect(record, "F026 时钟拒绝调度时不留下状态",
		[later.apply(_definition(EFFECT, 1.0e20, 1), SOURCE), later.active_count(), time.pending()], [ERR_UNAVAILABLE, 0, 0])
	later.dispose()


static func _check_disposal(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)
	var definition: GmgfEffectDefinition = _definition(EFFECT, 2.0, 2)
	var events: Array[GmgfEvent] = []
	var unrelated: Array[bool] = []
	time.after(2.0, func() -> void: unrelated.append(true))
	var token: int = effects.subscribe_ended(func(event: GmgfEvent) -> void: events.append(event))
	var observer_ref: WeakRef = _retain_observer(effects)
	var clock_ref: WeakRef = weakref(time)
	effects.apply(definition, SOURCE)
	effects.apply(definition, OTHER_SOURCE)
	_expect(record, "F026 拒绝无效订阅和无参订阅",
		[effects.subscribe_ended(Callable()), effects.subscribe_ended(func() -> void: pass)], [0, 0])
	var timers_before: int = time.pending()
	var retained_before: bool = observer_ref.get_ref() != null
	var disposed: Error = effects.dispose()
	_expect(record, "F026 释放取消全部自有计时器和回调捕获引用",
		[timers_before, retained_before, disposed, time.pending(), observer_ref.get_ref() != null],
		[3, true, OK, 1, false])
	_expect(record, "F026 释放保持静默且同一时钟上的外部计时器正常执行",
		[time.advance(2.0), events.size(), unrelated, effects.active_count(), effects.remaining_time(EFFECT, SOURCE)],
		[OK, 0, [true], 0, 0.0])
	time = null
	_expect(record, "F026 释放断开时钟引用且关闭后拒绝应用和订阅",
		[clock_ref.get_ref() != null, effects.apply(definition, SOURCE), effects.unsubscribe(token),
			effects.subscribe_ended(func(_event: GmgfEvent) -> void: pass), effects.dispose()], [false, ERR_UNAVAILABLE, false, 0, OK])


static func _check_engine_boundary(record: Callable) -> void:
	var denied: Array[String] = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://",
		"Time.get_ticks_", "OS.get_ticks_", "randi(", "randf("]
	for file: String in ["effect_definition.gd", "effect_set.gd"]:
		var source: String = FileAccess.get_file_as_string("res://addons/gmgf/gameplay/effect/" + file)
		var hits: Array[String] = []
		for marker: String in denied:
			if source.contains(marker):
				hits.append(marker)
		record.call(not source.is_empty() and hits.is_empty(), "F026 引擎耦合扫描 file=%s size=%d hits=%s" % [file, source.length(), hits])


static func _definition(id: StringName, duration: float, max_stacks: int) -> GmgfEffectDefinition:
	var definition: GmgfEffectDefinition = GmgfEffectDefinition.new()
	definition.id = id
	definition.duration_seconds = duration
	definition.max_stacks = max_stacks
	return definition


static func _retain_observer(effects: GmgfEffectSet) -> WeakRef:
	var observer: RefCounted = RefCounted.new()
	effects.subscribe_ended(func(_event: GmgfEvent) -> void: observer.get_instance_id())
	return weakref(observer)


static func _expect(record: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [observation, actual, expected])
