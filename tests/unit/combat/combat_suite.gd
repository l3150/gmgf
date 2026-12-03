extends RefCounted

const Stage = GmgfDamageResult.Stage
const CAP: StringName = &"health_cap"
const SOURCE: StringName = &"attacker"
const TARGET: StringName = &"defender"
const BASE_DAMAGE: float = 7.0


static func run(record: Callable) -> void:
	_check_determinism_and_event(record)
	_check_stage_vetoes(record)
	_check_health_boundaries(record)
	_check_invalid_inputs(record)
	_check_health_rejection(record)
	_check_disposal(record)
	_check_engine_boundary(record)


static func _check_determinism_and_event(record: Callable) -> void:
	var pipeline: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var first: GmgfHealthComponent = _health(20.0)
	var second: GmgfHealthComponent = _health(20.0)
	var request: GmgfDamageRequest = _request()
	var unobserved: GmgfDamageResult = pipeline.resolve(first, request, _calculate, _modify)
	var events: Array[GmgfEvent] = []
	var committed: Array[Array] = []
	var token: int = pipeline.subscribe(func(event: GmgfEvent) -> void:
		events.append(event)
		var nested: GmgfDamageResult = pipeline.resolve(second, request)
		committed.append([second.current_health(), nested.status, nested.reason, pipeline.dispose()])
	)
	var observed: GmgfDamageResult = pipeline.resolve(second, request, _calculate, _modify)
	var expected_stages: Dictionary = {
		&"hit": true, &"calculated_damage": 10.0, &"modified_damage": 5.0,
		&"application": {"requested_damage": 5.0, "health_before": 20.0, "health_after": 15.0, "applied_damage": 5.0},
	}
	_expect(record, "F025-A1 同输入完整结算快照完全相同", observed.snapshot(), unobserved.snapshot())
	_expect(record, "F025-A1 两个独立目标提交同一结果",
		[unobserved.status, observed.status, first.current_health(), second.current_health()], [OK, OK, 15.0, 15.0])
	_expect(record, "F025-A1 计算先于修正且包含实际扣血", observed.stage_values, expected_stages)
	_expect(record, "F025-A3 恰好发布一个结算结果事件", [token > 0, events.size()], [true, 1])
	var payload: Dictionary = {}
	var event_name: StringName = &""
	if not events.is_empty():
		payload = events[0].payload
		event_name = events[0].name
	_expect(record, "F025-A3 结果事件包含四阶段全部中间值",
		[event_name, payload.get("stage_values")], [GmgfDamagePipeline.RESOLVED, expected_stages])
	_expect(record, "F025-A3 事件与返回快照一致且携带来源和目标",
		[payload, payload.get("source_id"), payload.get("target_id"), payload.get("base_damage")],
		[observed.snapshot(), SOURCE, TARGET, BASE_DAMAGE])
	_expect(record, "F025-A3 通知读到已提交生命且拒绝重入和释放",
		committed, [[15.0, ERR_BUSY, &"resolving", ERR_BUSY]])
	observed.stage_values[&"application"]["health_after"] = -1.0
	_expect(record, "F025-A3 返回结果与事件隔离", payload.get("stage_values"), expected_stages)
	pipeline.dispose()


static func _check_stage_vetoes(record: Callable) -> void:
	var pipeline: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var health: GmgfHealthComponent = _health(20.0)
	var calls: Array[Array] = []
	var rule_calls: Array[StringName] = []
	var calculate: Callable = func(value: float) -> float:
		rule_calls.append(&"calculate")
		return _calculate(value)
	var modify: Callable = func(value: float) -> float:
		rule_calls.append(&"modify")
		return _modify(value)
	var observed: Array[GmgfEvent] = []
	_watch(pipeline, health, observed)
	var stages: Array[GmgfDamageResult.Stage] = [Stage.HIT, Stage.CALCULATE, Stage.MODIFY, Stage.APPLY]
	var names: Array[String] = ["命中", "计算", "修正", "应用"]
	var reasons: Array[StringName] = [&"hit_denied", &"calculation_denied", &"modification_denied", &"application_denied"]
	var stage_inputs: Array[Array] = [[Stage.HIT, true], [Stage.CALCULATE, 10.0], [Stage.MODIFY, 5.0], [Stage.APPLY, 5.0]]
	var rule_order: Array[StringName] = [&"calculate", &"modify"]
	for index: int in stages.size():
		var stop_at: GmgfDamageResult.Stage = stages[index]
		var reason: StringName = reasons[index]
		var before: float = health.current_health()
		var intercept: Callable = func(stage: GmgfDamageResult.Stage, value: Variant) -> StringName:
			calls.append([stage, value])
			return reason if stage == stop_at else &""
		var result: GmgfDamageResult = pipeline.resolve(health, _request(), calculate, modify, intercept)
		_expect(record, "F025-A2 %s阶段拦截保留生命值并返回原因" % names[index],
			[result.status, result.stopped_stage, result.reason, before, health.current_health(), observed.size()],
			[ERR_SKIP, stop_at, reason, 20.0, 20.0, 0])
		_expect(record, "F025-A2 %s阶段拦截后停止管线" % names[index],
			[calls, rule_calls], [stage_inputs.slice(0, index + 1), rule_order.slice(0, mini(index, rule_order.size()))])
		calls.clear()
		rule_calls.clear()
	var miss: GmgfDamageResult = pipeline.resolve(health, GmgfDamageRequest.new(SOURCE, TARGET, BASE_DAMAGE, false), calculate, modify)
	_expect(record, "F025-A2 未命中只记录命中阶段",
		[miss.status, miss.stopped_stage, miss.reason, miss.stage_values, health.current_health(), observed.size(), rule_calls],
		[ERR_SKIP, Stage.HIT, &"miss", {&"hit": false}, 20.0, 0, []])
	var success: GmgfDamageResult = pipeline.resolve(health, _request())
	_expect(record, "F025-A2 拦截后可重试且缺省规则直通",
		[success.status, success.stage_values.get(&"calculated_damage"), success.stage_values.get(&"modified_damage"),
			health.current_health(), observed.size()], [OK, 7.0, 7.0, 13.0, 2])
	pipeline.dispose()
	health.dispose()


static func _check_health_boundaries(record: Callable) -> void:
	var pipeline: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var health: GmgfHealthComponent = _health(4.0)
	var deaths: Array[GmgfEvent] = []
	health.subscribe(GmgfHealthComponent.DIED, func(event: GmgfEvent) -> void: deaths.append(event))
	var zero: GmgfDamageResult = pipeline.resolve(health, GmgfDamageRequest.new(SOURCE, TARGET, 0.0, true))
	_expect(record, "F025 零伤害的结算值为零",
		[zero.status, zero.stage_values.get(&"application"), deaths.size()],
		[OK, {"requested_damage": 0.0, "health_before": 4.0, "health_after": 4.0, "applied_damage": 0.0}, 0])
	var overkill: GmgfDamageResult = pipeline.resolve(health, _request())
	_expect(record, "F025 过量伤害记录实际扣血并只产生一次死亡",
		[overkill.status, overkill.stage_values.get(&"application"), health.is_dead(), deaths.size()],
		[OK, {"requested_damage": 7.0, "health_before": 4.0, "health_after": 0.0, "applied_damage": 4.0}, true, 1])
	var dead: GmgfDamageResult = pipeline.resolve(health, _request())
	_expect(record, "F025 死亡目标沿用生命组件的静默扣血语义",
		[dead.status, dead.stage_values.get(&"application"), health.current_health(), deaths.size()],
		[OK, {"requested_damage": 7.0, "health_before": 0.0, "health_after": 0.0, "applied_damage": 0.0}, 0.0, 1])


static func _check_invalid_inputs(record: Callable) -> void:
	var pipeline: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var health: GmgfHealthComponent = _health(20.0)
	var observed: Array[GmgfEvent] = []
	_watch(pipeline, health, observed)
	_expect(record, "F025 拒绝缺失的请求和目标",
		[pipeline.resolve(health, null).reason, pipeline.resolve(null, _request()).reason],
		[&"invalid_request", &"invalid_request"])
	var unconfigured: GmgfDamageResult = pipeline.resolve(GmgfHealthComponent.new(), _request())
	_expect(record, "F025 拒绝未配置目标", [unconfigured.status, unconfigured.reason], [ERR_UNCONFIGURED, &"target_unavailable"])
	for invalid: float in [-1.0, INF, NAN]:
		var bad: GmgfDamageResult = pipeline.resolve(health, GmgfDamageRequest.new(SOURCE, TARGET, invalid, true))
		_expect(record, "F025 拒绝无效基础伤害 amount=%s" % invalid,
			[bad.status, bad.reason, bad.stage_values], [ERR_INVALID_PARAMETER, &"invalid_request", {}])
	var wrong_signature: GmgfDamageResult = pipeline.resolve(health, _request(), func() -> float: return 1.0)
	_expect(record, "F025 拒绝参数数量错误的回调",
		[wrong_signature.status, wrong_signature.reason, wrong_signature.stopped_stage],
		[ERR_INVALID_PARAMETER, &"invalid_callback", Stage.NONE])
	var bad_calculation: GmgfDamageResult = pipeline.resolve(health, _request(), func(_value: float) -> float: return INF)
	_expect(record, "F025 非有限的公式输出停止在计算阶段",
		[bad_calculation.status, bad_calculation.reason, bad_calculation.stopped_stage, bad_calculation.stage_values],
		[ERR_INVALID_DATA, &"invalid_damage", Stage.CALCULATE, {&"hit": true}])
	var bad_modification: GmgfDamageResult = pipeline.resolve(health, _request(), _calculate, func(_value: float) -> float: return -2.0)
	_expect(record, "F025 负修正值停止在修正阶段",
		[bad_modification.status, bad_modification.reason, bad_modification.stopped_stage, bad_modification.stage_values],
		[ERR_INVALID_DATA, &"invalid_damage", Stage.MODIFY, {&"hit": true, &"calculated_damage": 10.0}])
	var invalid_intercept: Callable = func(_stage: GmgfDamageResult.Stage, _value: Variant) -> bool: return true
	var bad_interception: GmgfDamageResult = pipeline.resolve(health, _request(), Callable(), Callable(), invalid_intercept)
	_expect(record, "F025 拒绝类型不符的拦截判断",
		[bad_interception.status, bad_interception.reason, bad_interception.stopped_stage],
		[ERR_INVALID_DATA, &"invalid_interception", Stage.HIT])
	_expect(record, "F025 无效请求和规则保留生命且不发布事件", [health.current_health(), observed.size()], [20.0, 0])


static func _check_health_rejection(record: Callable) -> void:
	var pipeline: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var health: GmgfHealthComponent = _health(20.0)
	var results: Array[GmgfDamageResult] = []
	var events: Array[GmgfEvent] = []
	pipeline.subscribe(func(event: GmgfEvent) -> void: events.append(event))
	health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(_event: GmgfEvent) -> void:
		results.append(pipeline.resolve(health, _request()))
	)
	var applied: Error = health.apply_damage(1.0, SOURCE)
	var rejected: Array = []
	for result: GmgfDamageResult in results:
		rejected.append([result.status, result.reason, result.stopped_stage, result.stage_values.get(&"application")])
	_expect(record, "F025 保留目标写入拒绝及其阶段且不发布结果",
		[applied, health.current_health(), events.size(), rejected],
		[OK, 19.0, 0, [[ERR_BUSY, &"health_rejected", Stage.APPLY, {"requested_damage": 7.0, "health_before": 19.0}]]])
	health.dispose()


static func _check_disposal(record: Callable) -> void:
	var pipeline: GmgfDamagePipeline = GmgfDamagePipeline.new()
	var health: GmgfHealthComponent = _health(20.0)
	var target_ref: WeakRef = weakref(health)
	var events: Array[GmgfEvent] = []
	var token: int = pipeline.subscribe(func(event: GmgfEvent) -> void: events.append(event))
	_expect(record, "F025 拒绝无效订阅", pipeline.subscribe(Callable()), 0)
	_expect(record, "F025 退订后结算继续且保持订阅静默",
		[token > 0, pipeline.unsubscribe(token), pipeline.unsubscribe(token), pipeline.resolve(health, _request()).status, events.size()],
		[true, true, false, OK, 0])
	health = null
	_expect(record, "F025 结算结束后不保留目标引用", target_ref.get_ref() != null, false)
	var subscriber_ref: WeakRef = _retain_subscriber(pipeline)
	var before: bool = subscriber_ref.get_ref() != null
	_expect(record, "F025 释放订阅捕获引用且可重复调用",
		[before, pipeline.dispose(), subscriber_ref.get_ref() != null, pipeline.dispose()], [true, OK, false, OK])
	var closed: GmgfDamageResult = pipeline.resolve(_health(20.0), _request())
	_expect(record, "F025 关闭后拒绝结算和订阅",
		[closed.status, closed.reason, pipeline.subscribe(func(_event: GmgfEvent) -> void: pass), pipeline.unsubscribe(token)],
		[ERR_UNAVAILABLE, &"disposed", 0, false])


static func _check_engine_boundary(record: Callable) -> void:
	var denied: Array[String] = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://",
		"randi(", "randf(", "OS.get_ticks_usec("]
	for file: String in ["damage_request.gd", "damage_result.gd", "damage_pipeline.gd"]:
		var source: String = FileAccess.get_file_as_string("res://addons/gmgf/gameplay/combat/" + file)
		var hits: Array[String] = []
		for forbidden: String in denied:
			if source.contains(forbidden):
				hits.append(forbidden)
		record.call(not source.is_empty() and hits.is_empty(), "F025 引擎耦合扫描 file=%s size=%d hits=%s" % [file, source.length(), hits])


static func _request() -> GmgfDamageRequest:
	return GmgfDamageRequest.new(SOURCE, TARGET, BASE_DAMAGE, true)


static func _calculate(base: float) -> float:
	return base + 3.0


static func _modify(damage: float) -> float:
	return damage * 0.5


static func _health(initial: float) -> GmgfHealthComponent:
	var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
	definition.id = CAP
	definition.default_value = 20.0
	definition.minimum = 0.0
	definition.maximum = 20.0
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	attributes.declare(definition)
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	health.configure(attributes, CAP, initial)
	return health


static func _watch(pipeline: GmgfDamagePipeline, health: GmgfHealthComponent, observed: Array[GmgfEvent]) -> void:
	pipeline.subscribe(func(event: GmgfEvent) -> void: observed.append(event))
	health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(event: GmgfEvent) -> void: observed.append(event))


static func _retain_subscriber(pipeline: GmgfDamagePipeline) -> WeakRef:
	var captured: RefCounted = RefCounted.new()
	pipeline.subscribe(func(_event: GmgfEvent) -> void: captured.get_instance_id())
	return weakref(captured)


static func _expect(record: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [observation, actual, expected])
