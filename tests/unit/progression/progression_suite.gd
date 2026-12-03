extends RefCounted

const POWER: StringName = &"power"
const GUARD: StringName = &"guard"
const MAX_EXPERIENCE: int = 9223372036854775807


static func run(check: Callable) -> void:
	_check_multi_level(check)
	_check_cap(check)
	_check_growth(check)
	_check_invalid_inputs(check)
	_check_lifecycle(check)


static func _check_multi_level(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _attributes()
	var progression: GmgfProgression = GmgfProgression.new()
	var config: Error = progression.configure(_curve([0, 10, 25, 50, 100], {2: {POWER: 3.0}, 4: {POWER: 5.0}}), attributes)
	check.call(config == OK and progression.level() == 1 and progression.experience() == 0 and progression.max_level() == 5,
		"F032 配置初始等级与经验 config=%d level=%d xp=%d max=%d" % [config, progression.level(), progression.experience(), progression.max_level()])
	var events: Array[int] = []
	var observations: Array[Array] = []
	var nested_errors: Array[int] = []
	var listener: Callable = func(reached: int) -> void:
		events.append(reached)
		observations.append([progression.level(), progression.experience(), attributes.get_value(POWER)])
		nested_errors.append(progression.grant_experience(1))
		nested_errors.append(progression.dispose())
	var subscription: Error = progression.subscribe_level_up(listener)
	var duplicate: Error = progression.subscribe_level_up(listener)
	check.call(subscription == OK and duplicate == ERR_ALREADY_EXISTS,
		"F032 同一回调仅订阅一次 subscription=%d duplicate=%d" % [subscription, duplicate])
	var status: Error = progression.grant_experience(70)
	check.call(status == OK and progression.level() == 4 and progression.experience() == 70 and events == [2, 3, 4],
		"F032-A1 大额经验连升且每级事件各一次 grant=%d level=%d xp=%d events=%s" % [status, progression.level(), progression.experience(), events])
	check.call(observations == [[4, 70, 18.0], [4, 70, 18.0], [4, 70, 18.0]],
		"F032-A1 逐级事件观察到整笔已提交的等级经验和属性 values=%s" % [observations])
	check.call(nested_errors.size() == 6 and nested_errors.count(ERR_BUSY) == 6,
		"F032 升级通知中拒绝重入发经验和释放 errors=%s" % [nested_errors])
	var unsubscribed: bool = progression.unsubscribe_level_up(listener)
	var repeated: bool = progression.unsubscribe_level_up(listener)
	status = progression.grant_experience(30)
	check.call(unsubscribed and not repeated and status == OK and progression.level() == 5 and events.size() == 3,
		"F032 取消订阅后仍可升级 unsubscribe=%s again=%s grant=%d level=%d events=%s" % [unsubscribed, repeated, status, progression.level(), events])
	progression.dispose()


static func _check_cap(check: Callable) -> void:
	var progression: GmgfProgression = GmgfProgression.new()
	var config: Error = progression.configure(_curve([0, 5, 11]))
	var events: Array[int] = []
	progression.subscribe_level_up(func(reached: int) -> void: events.append(reached))
	var status: Error = progression.grant_experience(4)
	check.call(config == OK and status == OK and progression.experience() == 4 and progression.level() == 1 and events.is_empty(),
		"F032 阈值前仅累积经验 config=%d grant=%d xp=%d level=%d events=%s" % [config, status, progression.experience(), progression.level(), events])
	status = progression.grant_experience(1)
	check.call(status == OK and progression.level() == 2 and progression.experience() == 5 and events == [2],
		"F032 累计经验恰达阈值时升级 grant=%d level=%d xp=%d events=%s" % [status, progression.level(), progression.experience(), events])
	status = progression.grant_experience(MAX_EXPERIENCE)
	check.call(status == OK and progression.level() == 3 and progression.experience() == 11 and events == [2, 3],
		"F032-A2 达到满级时丢弃溢出经验 grant=%d level=%d xp=%d events=%s" % [status, progression.level(), progression.experience(), events])
	var before: int = progression.experience()
	status = progression.grant_experience(100)
	check.call(status == OK and before == 11 and progression.experience() == before and progression.level() == 3 and events == [2, 3],
		"F032-A2 满级后经验与事件不再增加 grant=%d before=%d after=%d level=%d events=%s" % [status, before, progression.experience(), progression.level(), events])
	status = progression.grant_experience(-1)
	check.call(status == ERR_PARAMETER_RANGE_ERROR and progression.experience() == 11,
		"F032 拒绝负经验 grant=%d xp=%d" % [status, progression.experience()])
	progression.dispose()
	var single: GmgfProgression = GmgfProgression.new()
	config = single.configure(GmgfProgressionDefinition.new())
	status = single.grant_experience(8)
	check.call(config == OK and status == OK and single.level() == 1 and single.max_level() == 1 and single.experience() == 0,
		"F032 默认单级曲线初始满级 config=%d grant=%d level=%d max=%d xp=%d" % [config, status, single.level(), single.max_level(), single.experience()])
	single.dispose()
	var integer_limit: GmgfProgression = GmgfProgression.new()
	integer_limit.configure(_curve([0, MAX_EXPERIENCE]))
	integer_limit.grant_experience(MAX_EXPERIENCE - 1)
	status = integer_limit.grant_experience(MAX_EXPERIENCE)
	check.call(status == OK and integer_limit.experience() == MAX_EXPERIENCE and integer_limit.level() == 2,
		"F032 经验上限支持有符号整数最大值 grant=%d xp=%d level=%d" % [status, integer_limit.experience(), integer_limit.level()])
	integer_limit.dispose()


static func _check_growth(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _attributes()
	attributes.add_modifier(POWER, &"scale", GmgfAttributeSet.Operation.MULTIPLY, 2.0)
	var definition: GmgfProgressionDefinition = _curve([0, 10, 20, 40, 80], {
		2: {POWER: 3.0, GUARD: -2}, 4: {POWER: 100.0}, 5: {POWER: 1.0},
	})
	var progression: GmgfProgression = GmgfProgression.new()
	var config: Error = progression.configure(definition, attributes)
	var unseen: Array[Dictionary] = progression.attribute_changes_at(2)
	check.call(config == OK and unseen.is_empty() and attributes.get_value(POWER) == 20.0,
		"F032 配置与未达到等级无属性改动 config=%d changes=%s attributes=%s" % [config, unseen, attributes.snapshot()])
	definition.experience_thresholds[1] = 999
	definition.growth_by_level[2][POWER] = 999.0
	var status: Error = progression.grant_experience(50)
	var second: Array[Dictionary] = progression.attribute_changes_at(2)
	var fourth: Array[Dictionary] = progression.attribute_changes_at(4)
	check.call(status == OK and progression.level() == 4 and second == [_change(GUARD, 5.0, 3.0), _change(POWER, 20.0, 26.0)],
		"F032-A3 查询已达到等级的实际属性前后值 grant=%d level=%d changes=%s" % [status, progression.level(), second])
	check.call(fourth == [_change(POWER, 26.0, 100.0)] and attributes.get_value(POWER) == 100.0 and attributes.get_value(GUARD) == 3.0,
		"F032-A3 查询后续等级的钳制结果 changes=%s attributes=%s" % [fourth, attributes.snapshot()])
	var no_growth: Array[Dictionary] = progression.attribute_changes_at(3)
	var not_reached: Array[Dictionary] = progression.attribute_changes_at(5)
	check.call(no_growth.is_empty() and not_reached.is_empty(),
		"F032 无配置和未到达等级的成长查询为空 level3=%s level5=%s" % [no_growth, not_reached])
	if not second.is_empty():
		second[0]["new_value"] = 0.0
		second.clear()
	var copy: Array[Dictionary] = progression.attribute_changes_at(2)
	check.call(copy == [_change(GUARD, 5.0, 3.0), _change(POWER, 20.0, 26.0)],
		"F032 属性明细为深复制 copy=%s" % [copy])
	status = progression.grant_experience(30)
	var fifth: Array[Dictionary] = progression.attribute_changes_at(5)
	check.call(status == OK and fifth == [_change(POWER, 100.0, 100.0)],
		"F032 成长被属性上限抵消时仍可查实际值 grant=%d changes=%s" % [status, fifth])

	var replay_attributes: GmgfAttributeSet = _attributes()
	replay_attributes.add_modifier(POWER, &"scale", GmgfAttributeSet.Operation.MULTIPLY, 2.0)
	var replay: GmgfProgression = GmgfProgression.new()
	replay.configure(_curve([0, 10, 20, 40, 80], {5: {POWER: 1.0}, 4: {POWER: 100.0}, 2: {GUARD: -2, POWER: 3.0}}), replay_attributes)
	replay.grant_experience(10)
	replay.grant_experience(70)
	check.call(replay.attribute_changes_at(2) == copy and replay.attribute_changes_at(4) == fourth
		and replay.attribute_changes_at(5) == fifth and replay_attributes.snapshot() == attributes.snapshot(),
		"F032 拆分经验和改变配置插入顺序后的成长一致 changes=%s attributes=%s" % [[replay.attribute_changes_at(2), replay.attribute_changes_at(4), replay.attribute_changes_at(5)], replay_attributes.snapshot()])
	status = progression.dispose()
	check.call(status == OK and attributes.get_value(POWER) == 20.0 and attributes.get_value(GUARD) == 5.0,
		"F032 关闭移除自身成长并保留外部属性修改器 dispose=%d attributes=%s" % [status, attributes.snapshot()])
	replay.dispose()


static func _check_invalid_inputs(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _attributes()
	var progression: GmgfProgression = GmgfProgression.new()
	var initial_grant: Error = progression.grant_experience(1)
	var invalid_curves: Array[int] = [progression.configure(null), progression.configure(_curve([])),
		progression.configure(_curve([2, 3])), progression.configure(_curve([0, 0])), progression.configure(_curve([0, 9, 5]))]
	check.call(initial_grant == ERR_UNAVAILABLE and invalid_curves.count(ERR_INVALID_PARAMETER) == invalid_curves.size() and progression.level() == 0,
		"F032 拒绝未配置写入及非法曲线 grant=%d config=%s level=%d" % [initial_grant, invalid_curves, progression.level()])
	var invalid_growth: Array[int] = [progression.configure(_curve([0, 1], {1: {POWER: 1.0}}), attributes),
		progression.configure(_curve([0, 1], {2: {POWER: INF}}), attributes),
		progression.configure(_curve([0, 1], {2: {POWER: "1"}}), attributes),
		progression.configure(_curve([0, 1], {2: {&"missing": 1.0}}), attributes),
		progression.configure(_curve([0, 1], {2: {POWER: 1.0}}))]
	check.call(invalid_growth == [ERR_PARAMETER_RANGE_ERROR, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_DOES_NOT_EXIST, ERR_DOES_NOT_EXIST]
		and progression.level() == 0 and attributes.get_value(POWER) == 10.0,
		"F032 拒绝非法等级加成或缺失属性 config=%s level=%d attributes=%s" % [invalid_growth, progression.level(), attributes.snapshot()])
	var definition: GmgfProgressionDefinition = _curve([0, 1, 3], {2: {POWER: 1.0}, 3: {GUARD: 2.0}})
	var config: Error = progression.configure(definition, attributes)
	var reconfigure: Error = progression.configure(definition, attributes)
	check.call(config == OK and reconfigure == ERR_ALREADY_IN_USE,
		"F032 配置失败后可重试且成功后不可重配 config=%d reconfigure=%d" % [config, reconfigure])
	var occupied_id: StringName = &"progression:00000000000000000003"
	attributes.add_modifier(GUARD, occupied_id, GmgfAttributeSet.Operation.ADD, 3.0)
	var events: Array[int] = []
	progression.subscribe_level_up(func(reached: int) -> void: events.append(reached))
	var status: Error = progression.grant_experience(3)
	check.call(status == ERR_ALREADY_EXISTS and progression.level() == 1 and progression.experience() == 0
		and attributes.get_value(POWER) == 10.0 and attributes.get_value(GUARD) == 8.0 and events.is_empty(),
		"F032 后续等级的修改器冲突拒绝整笔增长 grant=%d level=%d xp=%d attributes=%s events=%s" % [status, progression.level(), progression.experience(), attributes.snapshot(), events])
	attributes.remove_modifier(GUARD, occupied_id)
	status = progression.grant_experience(3)
	check.call(status == OK and events == [2, 3] and attributes.get_value(POWER) == 11.0 and attributes.get_value(GUARD) == 7.0,
		"F032 清除冲突后可重试 grant=%d events=%s attributes=%s" % [status, events, attributes.snapshot()])
	progression.dispose()


static func _check_lifecycle(check: Callable) -> void:
	var attributes: GmgfAttributeSet = _attributes()
	var progression: GmgfProgression = GmgfProgression.new()
	var definition: GmgfProgressionDefinition = _curve([0, 2, 4], {2: {POWER: 2.0}, 3: {GUARD: 1.0}})
	progression.configure(definition, attributes)
	var captured: RefCounted = RefCounted.new()
	var captured_ref: WeakRef = weakref(captured)
	var definition_ref: WeakRef = weakref(definition)
	var attribute_ref: WeakRef = weakref(attributes)
	progression.subscribe_level_up(func(_reached: int) -> void: captured.get_instance_id())
	definition = null
	captured = null
	var nested_grants: Array[int] = []
	var token: int = attributes.subscribe_changed(func(_event: GmgfEvent) -> void:
		nested_grants.append(progression.grant_experience(2))
	)
	attributes.set_base(POWER, 11.0)
	check.call(nested_grants == [ERR_BUSY] and progression.level() == 1 and progression.experience() == 0
		and progression.attribute_changes_at(2).is_empty(),
		"F032 属性通知中发经验失败后未提交 progression_errors=%s level=%d xp=%d changes=%s" % [nested_grants, progression.level(), progression.experience(), progression.attribute_changes_at(2)])
	attributes.unsubscribe_changed(token)
	var status: Error = progression.grant_experience(4)
	check.call(status == OK and progression.level() == 3 and attributes.get_value(POWER) == 13.0 and captured_ref.get_ref() != null
		and definition_ref.get_ref() == null,
		"F032 属性通知结束后可重试且仅持有运行时依赖 grant=%d level=%d attributes=%s listener_retained=%s definition_retained=%s" % [status, progression.level(), attributes.snapshot(), captured_ref.get_ref() != null, definition_ref.get_ref() != null])
	var nested_disposals: Array[int] = []
	token = attributes.subscribe_changed(func(_event: GmgfEvent) -> void: nested_disposals.append(progression.dispose()))
	attributes.set_base(POWER, 12.0)
	check.call(nested_disposals == [ERR_BUSY] and progression.level() == 3 and attributes.get_value(POWER) == 14.0,
		"F032 属性通知期间拒绝移除成长 disposition=%s level=%d attributes=%s" % [nested_disposals, progression.level(), attributes.snapshot()])
	attributes.unsubscribe_changed(token)
	status = progression.dispose()
	attributes = null
	check.call(status == OK and attribute_ref.get_ref() == null and captured_ref.get_ref() == null,
		"F032 释放清除注入引用与订阅捕获 dispose=%d attribute_retained=%s listener_retained=%s" % [status, attribute_ref.get_ref() != null, captured_ref.get_ref() != null])
	var disposed: Error = progression.dispose()
	var closed_grant: Error = progression.grant_experience(1)
	var closed_subscription: Error = progression.subscribe_level_up(func(_reached: int) -> void: pass)
	check.call(disposed == OK and closed_grant == ERR_UNAVAILABLE and closed_subscription == ERR_UNAVAILABLE
		and progression.level() == 0 and progression.experience() == 0 and progression.max_level() == 0
		and progression.attribute_changes_at(2).is_empty(),
		"F032 重复释放安全且关闭后为空 dispose=%d grant=%d subscription=%d level=%d xp=%d max=%d changes=%s" % [disposed, closed_grant, closed_subscription, progression.level(), progression.experience(), progression.max_level(), progression.attribute_changes_at(2)])

	var closed_attributes: GmgfAttributeSet = _attributes()
	var remaining: GmgfProgression = GmgfProgression.new()
	remaining.configure(_curve([0, 2, 4], {2: {POWER: 1.0}, 3: {GUARD: 1.0}}), closed_attributes)
	remaining.grant_experience(2)
	closed_attributes.dispose()
	var missing: Error = remaining.grant_experience(2)
	check.call(missing == ERR_DOES_NOT_EXIST and remaining.level() == 2 and remaining.experience() == 2,
		"F032 属性集先释放后拒绝需要成长的经验 grant=%d level=%d xp=%d" % [missing, remaining.level(), remaining.experience()])
	status = remaining.dispose()
	check.call(status == OK and remaining.level() == 0,
		"F032 属性集先释放时成长仍可清理 dispose=%d level=%d" % [status, remaining.level()])


static func _curve(thresholds: PackedInt64Array, growth: Dictionary[int, Dictionary] = {}) -> GmgfProgressionDefinition:
	var definition: GmgfProgressionDefinition = GmgfProgressionDefinition.new()
	definition.experience_thresholds = thresholds
	definition.growth_by_level = growth
	return definition


static func _attributes() -> GmgfAttributeSet:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var values: Dictionary[StringName, float] = {POWER: 10.0, GUARD: 5.0}
	for attribute_name: StringName in values:
		var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
		definition.id = attribute_name
		definition.default_value = values[attribute_name]
		definition.maximum = 100.0
		attributes.declare(definition)
	return attributes


static func _change(attribute_name: StringName, old_value: float, new_value: float) -> Dictionary:
	return {"attribute_name": attribute_name, "old_value": old_value, "new_value": new_value}
