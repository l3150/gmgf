extends RefCounted

const CAP: StringName = &"max_health"
const SOURCE: StringName = &"attacker"
const ATTRIBUTE_CHANGED: StringName = GmgfAttributeSet.VALUE_CHANGED
const HEALTH_CHANGED: StringName = GmgfHealthComponent.HEALTH_CHANGED
const DIED: StringName = GmgfHealthComponent.DIED
const RESOLVED: StringName = GmgfDamagePipeline.RESOLVED
const EFFECT_ENDED: StringName = GmgfEffectSet.ENDED
const TOPICS: Array[StringName] = [ATTRIBUTE_CHANGED, HEALTH_CHANGED, DIED, RESOLVED, EFFECT_ENDED]


class Fixture extends RefCounted:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	var combat: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var time: GmgfTimeService = GmgfTimeService.new()
	var effects: GmgfEffectSet = GmgfEffectSet.new(time)

	func bind_all(bus: GmgfEventBus) -> Array[Error]:
		return [attributes.bind_events(bus), health.bind_events(bus), combat.bind_events(bus), effects.bind_events(bus)]

	func dispose_all() -> Array[Error]:
		return [effects.dispose(), combat.dispose(), health.dispose(), attributes.dispose()]


static func run(record: Callable) -> void:
	_check_default(record)
	_check_shared(record)
	_check_dispose(record)
	_check_invalid(record)


static func _check_default(record: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	var attribute_events: Array = []
	var health_events: Array = []
	var damage_events: Array = []
	var effect_events: Array = []
	fixture.attributes.subscribe_changed(_collect.bind(attribute_events))
	fixture.health.subscribe(HEALTH_CHANGED, _collect.bind(health_events))
	fixture.health.subscribe(DIED, _collect.bind(health_events))
	fixture.combat.subscribe(_collect.bind(damage_events))
	fixture.effects.subscribe_ended(_collect.bind(effect_events))
	_exercise(record, "F049-A1", fixture)
	_expect(record, "F049-A1 默认属性总线独立编号", _headers(attribute_events), [[ATTRIBUTE_CHANGED, 1]])
	_expect(record, "F049-A1 默认生命总线独立编号", _headers(health_events), [[HEALTH_CHANGED, 1], [DIED, 2]])
	_expect(record, "F049-A1 默认伤害总线独立编号", _headers(damage_events), [[RESOLVED, 1]])
	_expect(record, "F049-A1 默认效果总线独立编号", _headers(effect_events), [[EFFECT_ENDED, 1]])
	fixture.dispose_all()


static func _check_shared(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var fixture: Fixture = Fixture.new()
	_expect(record, "F049-A1 四个组件的 bind_events 结果", fixture.bind_all(bus), [OK, OK, OK, OK])
	var events: Array = []
	for topic: StringName in TOPICS:
		bus.subscribe(topic, _collect.bind(events))
	var result: GmgfDamageResult = _exercise(record, "F049-A2", fixture)
	_expect(record, "F049-A2 共享总线按提交顺序统一编号", _headers(events), [
		[ATTRIBUTE_CHANGED, 1], [HEALTH_CHANGED, 2], [DIED, 3], [RESOLVED, 4], [EFFECT_ENDED, 5],
	])
	var payloads: Dictionary[StringName, Dictionary] = {}
	for event: GmgfEvent in events:
		payloads[event.name] = event.payload
	_expect(record, "F049-A2 共享属性变化载荷", payloads.get(ATTRIBUTE_CHANGED), {
		"attribute_name": CAP, "old_value": 20.0, "new_value": 25.0,
	})
	_expect(record, "F049-A2 共享生命变化载荷", payloads.get(HEALTH_CHANGED), {
		"old_health": 20.0, "current_health": 0.0, "old_maximum_health": 20.0, "maximum_health": 20.0, "source_id": SOURCE,
	})
	_expect(record, "F049-A2 共享死亡载荷", payloads.get(DIED), {
		"current_health": 0.0, "maximum_health": 20.0, "source_id": SOURCE,
	})
	_expect(record, "F049-A2 共享伤害结算载荷", payloads.get(RESOLVED), result.snapshot())
	_expect(record, "F049-A2 共享效果结束载荷", payloads.get(EFFECT_ENDED), {
		"effect_id": &"timed_effect", "source_id": SOURCE, "stack_count": 1, "expires_at": 2.0,
	})
	fixture.dispose_all()
	bus.dispose()


static func _check_dispose(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var fixture: Fixture = Fixture.new()
	fixture.bind_all(bus)
	var other: GmgfAttributeSet = GmgfAttributeSet.new()
	other.bind_events(bus)
	fixture.attributes.declare(_attribute())
	other.declare(_attribute())
	var external_events: Array = []
	var host_token: int = bus.subscribe(ATTRIBUTE_CHANGED, _collect.bind(external_events))
	var sibling_events: Array = []
	var sibling_token: int = other.subscribe_changed(_collect.bind(sibling_events))
	var own_events: Array = []
	var own_token: int = fixture.attributes.subscribe_changed(_collect.bind(own_events))
	_expect(record, "F049-A3 组件拒绝退订宿主或另一组件的令牌", [
		fixture.attributes.unsubscribe_changed(host_token), fixture.attributes.unsubscribe_changed(sibling_token),
	], [false, false])
	fixture.attributes.set_base(CAP, 21.0)
	other.set_base(CAP, 22.0)
	_expect(record, "F049-A3 同主题组件订阅按发布者隔离", [
		_headers(external_events), _headers(own_events), _headers(sibling_events),
	], [[[ATTRIBUTE_CHANGED, 1], [ATTRIBUTE_CHANGED, 2]], [[ATTRIBUTE_CHANGED, 1]], [[ATTRIBUTE_CHANGED, 2]]])
	var retained: Array[WeakRef] = _subscribe_retaining_callbacks(fixture)
	_expect(record, "F049-A3 释放前四组件的订阅捕获均有效", _alive(retained), [true, true, true, true])
	_expect(record, "F049-A3 四组件释放及重复释放", [fixture.dispose_all(), fixture.dispose_all()], [
		[OK, OK, OK, OK], [OK, OK, OK, OK],
	])
	_expect(record, "F049-A3 组件释放清除自有订阅和捕获", [bus.unsubscribe(own_token), _alive(retained)], [
		false, [false, false, false, false],
	])
	_expect(record, "F049-A3 共享总线保留并继续发布", [bus.is_disposed(), other.set_base(CAP, 23.0)], [false, OK])
	_expect(record, "F049-A3 释放后宿主和另一组件仍接收事件", [
		_headers(external_events), _headers(sibling_events), _headers(own_events),
	], [
		[[ATTRIBUTE_CHANGED, 1], [ATTRIBUTE_CHANGED, 2], [ATTRIBUTE_CHANGED, 3]],
		[[ATTRIBUTE_CHANGED, 2], [ATTRIBUTE_CHANGED, 3]], [[ATTRIBUTE_CHANGED, 1]],
	])
	_expect(record, "F049-A3 宿主仍可移除自己的订阅", bus.unsubscribe(host_token), true)
	other.dispose()
	var reference: WeakRef = weakref(bus)
	bus = null
	_expect(record, "F049-A3 已释放组件不持有共享总线引用", reference.get_ref() != null, false)


static func _check_invalid(record: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	var closed: GmgfEventBus = GmgfEventBus.new()
	_expect(record, "F049-A4 四组件拒绝 null", fixture.bind_all(null), [
		ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER,
	])
	var close_attempts: Array[Error] = []
	var close_token: int = closed.subscribe(RESOLVED, func(_event: GmgfEvent) -> void:
		close_attempts.append(closed.dispose())
	)
	_expect(record, "F049-A4 广播期间总线拒绝关闭", [closed.publish(RESOLVED), close_attempts, closed.is_disposed()], [
		OK, [ERR_BUSY], false,
	])
	_expect(record, "F049-A4 总线已退役且拒绝发布", [closed.dispose(), closed.is_disposed(), closed.publish(RESOLVED)], [
		OK, true, ERR_UNAVAILABLE,
	])
	_expect(record, "F049-A4 关闭总线清除订阅并拒绝新增订阅", [
		closed.unsubscribe(close_token), closed.subscribe(RESOLVED, func(_event: GmgfEvent) -> void: pass), closed.dispose(),
	], [false, 0, OK])
	_expect(record, "F049-A4 四组件拒绝已释放总线", fixture.bind_all(closed), [
		ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE,
	])
	var fallback: Array = []
	fixture.attributes.subscribe_changed(_collect.bind(fallback))
	fixture.attributes.declare(_attribute())
	fixture.attributes.set_base(CAP, 25.0)
	_expect(record, "F049-A4 注入失败后默认总线继续工作", _headers(fallback), [[ATTRIBUTE_CHANGED, 1]])
	var live: GmgfEventBus = GmgfEventBus.new()
	_expect(record, "F049-A4 失败后可重试且已有订阅阻止换绑", fixture.bind_all(live), [ERR_ALREADY_IN_USE, OK, OK, OK])
	_expect(record, "F049-A4 拒绝重复绑定", fixture.health.bind_events(live), ERR_ALREADY_IN_USE)
	fixture.dispose_all()
	_expect(record, "F049-A4 释放后禁止绑定", fixture.bind_all(live), [
		ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE,
	])
	live.dispose()


static func _exercise(record: Callable, criterion: String, fixture: Fixture) -> GmgfDamageResult:
	_expect(record, criterion + " 属性与生命初始化", [
		fixture.attributes.declare(_attribute()), fixture.health.configure(fixture.attributes, CAP, 20.0),
	], [OK, OK])
	_expect(record, criterion + " 属性提交", [fixture.attributes.set_base(CAP, 25.0), fixture.attributes.get_value(CAP)], [OK, 25.0])
	var result: GmgfDamageResult = fixture.combat.resolve(fixture.health, GmgfDamageRequest.new(SOURCE, &"target", 30.0, true))
	_expect(record, criterion + " 伤害提交与死亡", [
		result.status, fixture.health.current_health(), fixture.health.is_dead(), result.stage_values.get(&"application"),
	], [OK, 0.0, true, {"requested_damage": 30.0, "health_before": 20.0, "health_after": 0.0, "applied_damage": 20.0}])
	var definition: GmgfEffectDefinition = GmgfEffectDefinition.new()
	definition.id = &"timed_effect"
	definition.duration_seconds = 2.0
	_expect(record, criterion + " 效果应用与到期", [
		fixture.effects.apply(definition, SOURCE), fixture.time.advance(2.0), fixture.effects.active_count(),
	], [OK, OK, 0])
	return result


static func _attribute() -> GmgfAttributeDefinition:
	var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
	definition.id = CAP
	definition.default_value = 20.0
	definition.maximum = 100.0
	return definition


static func _collect(event: GmgfEvent, events: Array) -> void:
	events.append(event)


static func _headers(events: Array) -> Array:
	var headers: Array = []
	for event: GmgfEvent in events:
		headers.append([event.name, event.sequence])
	return headers


static func _subscribe_retaining_callbacks(fixture: Fixture) -> Array[WeakRef]:
	var attribute_capture: RefCounted = RefCounted.new()
	var health_capture: RefCounted = RefCounted.new()
	var combat_capture: RefCounted = RefCounted.new()
	var effect_capture: RefCounted = RefCounted.new()
	fixture.attributes.subscribe_changed(_capture.bind(attribute_capture))
	fixture.health.subscribe(DIED, _capture.bind(health_capture))
	fixture.combat.subscribe(_capture.bind(combat_capture))
	fixture.effects.subscribe_ended(_capture.bind(effect_capture))
	return [weakref(attribute_capture), weakref(health_capture), weakref(combat_capture), weakref(effect_capture)]


static func _capture(_event: GmgfEvent, _retained: RefCounted) -> void:
	pass


static func _alive(references: Array[WeakRef]) -> Array[bool]:
	var alive: Array[bool] = []
	for reference: WeakRef in references:
		alive.append(reference.get_ref() != null)
	return alive


static func _expect(record: Callable, name: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [name, str(actual), str(expected)])
