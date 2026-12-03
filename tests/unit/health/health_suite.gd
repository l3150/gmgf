extends RefCounted

const CAP: StringName = &"health_cap"


static func run(record: Callable) -> void:
	_check_life_cycle(record)
	_check_attribute_limit(record)
	_check_invalid_inputs(record)
	_check_disposal(record)
	_check_engine_boundary(record)


static func _check_life_cycle(record: Callable) -> void:
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	var events: Array[GmgfEvent] = []
	_watch(health, events)
	var attributes: GmgfAttributeSet = _attributes(20.0)
	var configured: Error = health.configure(attributes, CAP, 20.0)
	_expect(record, "F024 配置后可查询且静默", [configured, _state(health), events.size()], [OK, [20.0, 20.0, false], 0])
	var observed: Array[Array] = []
	health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(_event: GmgfEvent) -> void:
		observed.append([_state(health), health.apply_damage(1.0, &"nested"), health.revive(1.0, &"nested"),
			health.refresh_maximum(&"nested"), health.dispose()])
	)
	var death_states: Array[Array] = []
	health.subscribe(GmgfHealthComponent.DIED, func(_event: GmgfEvent) -> void:
		death_states.append(_state(health))
	)
	var zero: Error = health.apply_damage(0.0, &"zero")
	_expect(record, "F024 活着时零扣血静默", [zero, _state(health), events.size()], [OK, [20.0, 20.0, false], 0])
	var first: Error = health.apply_damage(3.0, &"first")
	_expect(record, "F024-A1 非致死扣血保持存活", [first, _state(health), _event_count(events, GmgfHealthComponent.DIED)],
		[OK, [17.0, 20.0, false], 0])
	var lethal: Error = health.apply_damage(17.0, &"lethal")
	_expect(record, "F024-A1 扣至零并只发布一次死亡", [lethal, _state(health), _event_count(events, GmgfHealthComponent.DIED)],
		[OK, [0.0, 20.0, true], 1])
	_expect(record, "F024-A1 死亡事件载荷与来源", _event_rows(events), [
		[GmgfHealthComponent.HEALTH_CHANGED, 1, &"first", 17.0, 20.0],
		[GmgfHealthComponent.HEALTH_CHANGED, 2, &"lethal", 0.0, 20.0],
		[GmgfHealthComponent.DIED, 3, &"lethal", 0.0, 20.0],
	])
	_expect(record, "F024-A1 变化订阅读到已提交状态且拒绝重入", observed, [
		[[17.0, 20.0, false], ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY],
		[[0.0, 20.0, true], ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY],
	])
	_expect(record, "F024-A1 死亡订阅读到已提交状态", death_states, [[0.0, 20.0, true]])
	var ignored: Array[Error] = [health.apply_damage(1.0, &"after_death"), health.apply_damage(0.0, &"zero"),
		health.apply_damage(99.0, &"more")]
	_expect(record, "F024-A2 死后继续扣血无新增事件", [ignored, _state(health), events.size(), death_states.size()],
		[[OK, OK, OK], [0.0, 20.0, true], 3, 1])
	var revived: Error = health.revive(6.25, &"revival")
	_expect(record, "F024-A3 复活到指定值且清除死亡标记", [revived, _state(health)], [OK, [6.25, 20.0, false]])
	_expect(record, "F024-A3 复活通知保留复活来源", _event_rows(events).slice(3), [
		[GmgfHealthComponent.HEALTH_CHANGED, 4, &"revival", 6.25, 20.0],
		[GmgfHealthComponent.REVIVED, 5, &"revival", 6.25, 20.0],
	])
	_expect(record, "F024-A3 复活通知期间读到存活状态", observed.back(),
		[[6.25, 20.0, false], ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY])
	_expect(record, "F024-A3 存活时不能再次复活", [health.revive(10.0, &"again"), _state(health), events.size()],
		[ERR_ALREADY_IN_USE, [6.25, 20.0, false], 5])
	var overkill: Error = health.apply_damage(99.0, &"second_lethal")
	_expect(record, "F024-A1 过量扣血归零且新一轮死亡仅通知一次",
		[overkill, _state(health), _event_count(events, GmgfHealthComponent.DIED), _event_rows(events).back()],
		[OK, [0.0, 20.0, true], 2, [GmgfHealthComponent.DIED, 7, &"second_lethal", 0.0, 20.0]])
	health.dispose()


static func _check_attribute_limit(record: Callable) -> void:
	var attributes: GmgfAttributeSet = _attributes(18.0)
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	var other: GmgfHealthComponent = GmgfHealthComponent.new()
	_expect(record, "F024 配置拒绝超过派生上限的生命值", health.configure(attributes, CAP, 18.5), ERR_PARAMETER_RANGE_ERROR)
	_expect(record, "F024 两个实体显式绑定属性", [health.configure(attributes, CAP, 18.0), other.configure(attributes, CAP, 9.0)], [OK, OK])
	var events: Array[GmgfEvent] = []
	_watch(health, events)
	var modified: Error = attributes.add_modifier(CAP, &"decrease", GmgfAttributeSet.Operation.ADD, -6.0)
	_expect(record, "F024 上限变化由调用方显式同步", [modified, attributes.get_value(CAP), _state(health), events.size()],
		[OK, 12.0, [18.0, 18.0, false], 0])
	var refreshed: Error = health.refresh_maximum(&"decrease")
	_expect(record, "F024 属性上限下降时裁剪且隔离其他组件", [refreshed, _state(health), _state(other)],
		[OK, [12.0, 12.0, false], [9.0, 18.0, false]])
	_expect(record, "F024 变化载荷包含裁剪前后的生命与上限", events[0].payload,
		{"old_health": 18.0, "current_health": 12.0, "old_maximum_health": 18.0, "maximum_health": 12.0, "source_id": &"decrease"})
	var removed: Error = attributes.remove_modifier(CAP, &"decrease")
	var raised: Error = health.refresh_maximum(&"increase")
	_expect(record, "F024 上限恢复保留当前生命", [removed, raised, _state(health), events.size()], [OK, OK, [12.0, 18.0, false], 2])
	_expect(record, "F024 同一上限重复同步保持静默", [health.refresh_maximum(&"same"), events.size()], [OK, 2])
	var lowered: Error = attributes.set_base(CAP, 0.0)
	var reduced: Error = health.refresh_maximum(&"zero_cap")
	_expect(record, "F024 上限归零时只产生一次死亡及其来源", [lowered, reduced, _state(health), _event_rows(events).slice(2)], [
		OK, OK, [0.0, 0.0, true], [
			[GmgfHealthComponent.HEALTH_CHANGED, 3, &"zero_cap", 0.0, 0.0],
			[GmgfHealthComponent.DIED, 4, &"zero_cap", 0.0, 0.0],
		],
	])
	_expect(record, "F024 零上限拒绝复活", [health.revive(1.0, &"invalid"), events.size()], [ERR_PARAMETER_RANGE_ERROR, 4])
	var restored: Error = attributes.set_base(CAP, 18.0)
	var raised_from_zero: Error = health.refresh_maximum(&"restore_cap")
	_expect(record, "F024 上限恢复后死亡状态仍保持", [restored, raised_from_zero, _state(health), events.size()],
		[OK, OK, [0.0, 18.0, true], 5])
	var missing: Error = attributes.dispose()
	_expect(record, "F024 上限属性不可读时保留已提交状态",
		[missing, health.refresh_maximum(&"missing"), _state(health), events.size()],
		[OK, ERR_DOES_NOT_EXIST, [0.0, 18.0, true], 5])
	health.dispose()
	other.dispose()


static func _check_invalid_inputs(record: Callable) -> void:
	var attributes: GmgfAttributeSet = _attributes(8.0)
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	_expect(record, "F024 未配置时拒绝写入", [health.apply_damage(1.0, &"early"), health.revive(1.0, &"early"),
		health.refresh_maximum(&"early")], [ERR_UNCONFIGURED, ERR_UNCONFIGURED, ERR_UNCONFIGURED])
	_expect(record, "F024 无有效属性绑定时拒绝配置", [health.configure(null, CAP, 2.0), health.configure(attributes, &"", 2.0),
		health.configure(attributes, &"unknown", 2.0)], [ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_DOES_NOT_EXIST])
	var events: Array[GmgfEvent] = []
	_watch(health, events)
	_expect(record, "F024 非有限初值被拒绝而后仍可合法配置", [health.configure(attributes, CAP, NAN), health.configure(attributes, CAP, 8.0)],
		[ERR_PARAMETER_RANGE_ERROR, OK])
	_expect(record, "F024 已配置组件拒绝重新绑定", [health.configure(attributes, CAP, 0.0), _state(health), events.size()],
		[ERR_ALREADY_IN_USE, [8.0, 8.0, false], 0])
	for amount: float in [-1.0, INF, NAN]:
		_expect(record, "F024 无效扣血 amount=%s" % amount, [health.apply_damage(amount, &"invalid"), _state(health), events.size()],
			[ERR_INVALID_PARAMETER, [8.0, 8.0, false], 0])
	var negative_cap: Error = attributes.set_base(CAP, -1.0)
	_expect(record, "F024 负上限被拒绝且保持静默", [negative_cap, health.refresh_maximum(&"negative"), _state(health), events.size()],
		[OK, ERR_PARAMETER_RANGE_ERROR, [8.0, 8.0, false], 0])
	health.apply_damage(8.0, &"lethal")
	for value: float in [0.0, -1.0, 8.5, INF, NAN]:
		_expect(record, "F024-A3 无效复活 value=%s" % value, [health.revive(value, &"invalid"), _state(health), events.size()],
			[ERR_PARAMETER_RANGE_ERROR, [0.0, 8.0, true], 2])
	_expect(record, "F024-A3 可精确复活到上限", [health.revive(8.0, &"full"), _state(health)], [OK, [8.0, 8.0, false]])
	health.dispose()


static func _check_disposal(record: Callable) -> void:
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	var attributes: GmgfAttributeSet = _attributes(10.0)
	var attribute_ref: WeakRef = weakref(attributes)
	var events: Array[GmgfEvent] = []
	var token: int = health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(event: GmgfEvent) -> void: events.append(event))
	var configured: Error = health.configure(attributes, CAP, 0.0)
	_expect(record, "F024 初始生命为零时配置静默", [configured, _state(health), events.size()], [OK, [0.0, 10.0, true], 0])
	_expect(record, "F024 退订成功后保持静默", [token > 0, health.unsubscribe(token), health.unsubscribe(token),
		health.revive(3.0, &"revival"), events.size()], [true, true, false, OK, 0])
	attributes = null
	var captured_ref: WeakRef = _subscribe_retaining_callback(health)
	var before: Array[bool] = [_is_alive(attribute_ref), _is_alive(captured_ref)]
	_expect(record, "F024 可重复释放", [health.dispose(), health.dispose()], [OK, OK])
	_expect(record, "F024 释放属性及订阅捕获引用", [before, [_is_alive(attribute_ref), _is_alive(captured_ref)]], [[true, true], [false, false]])
	var closed: Array = _state(health)
	record.call(is_nan(closed[0]) and is_nan(closed[1]) and not closed[2], "F024 释放后清除生命状态 actual=%s" % [closed])
	_expect(record, "F024 释放后拒绝写入配置与订阅", [health.apply_damage(1.0, &"closed"), health.revive(1.0, &"closed"),
		health.refresh_maximum(&"closed"), health.configure(null, CAP, 0.0),
		health.subscribe(GmgfHealthComponent.DIED, func(_event: GmgfEvent) -> void: pass), health.unsubscribe(token)],
		[ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, 0, false])


static func _check_engine_boundary(record: Callable) -> void:
	var source: String = FileAccess.get_file_as_string("res://addons/gmgf/gameplay/health/health_component.gd")
	var hits: Array[String] = []
	for denied: String in ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://", "randi(", "randf(", "OS.get_ticks_usec("]:
		if source.contains(denied):
			hits.append(denied)
	record.call(not source.is_empty() and hits.is_empty(), "F024 引擎耦合扫描 path=health_component.gd size=%d hits=%s" % [source.length(), hits])


static func _attributes(maximum: float) -> GmgfAttributeSet:
	var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
	definition.id = CAP
	definition.default_value = maximum
	definition.minimum = -10.0
	definition.maximum = 100.0
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	attributes.declare(definition)
	return attributes


static func _watch(health: GmgfHealthComponent, events: Array[GmgfEvent]) -> void:
	for event_name: StringName in [GmgfHealthComponent.HEALTH_CHANGED, GmgfHealthComponent.DIED, GmgfHealthComponent.REVIVED]:
		health.subscribe(event_name, func(event: GmgfEvent) -> void: events.append(event))


static func _event_count(events: Array[GmgfEvent], event_name: StringName) -> int:
	return events.filter(func(event: GmgfEvent) -> bool: return event.name == event_name).size()


static func _event_rows(events: Array[GmgfEvent]) -> Array[Array]:
	var rows: Array[Array] = []
	for event: GmgfEvent in events:
		rows.append([event.name, event.sequence, event.payload["source_id"], event.payload["current_health"], event.payload["maximum_health"]])
	return rows


static func _state(health: GmgfHealthComponent) -> Array:
	return [health.current_health(), health.maximum_health(), health.is_dead()]


static func _subscribe_retaining_callback(health: GmgfHealthComponent) -> WeakRef:
	var retained: RefCounted = RefCounted.new()
	health.subscribe(GmgfHealthComponent.DIED, func(_event: GmgfEvent) -> void: retained.get_instance_id())
	return weakref(retained)


static func _is_alive(probe: WeakRef) -> bool:
	return probe.get_ref() != null


static func _expect(record: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [observation, actual, expected])
