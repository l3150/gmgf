extends RefCounted

const ABILITY: StringName = &"action_a"
const CHARGE: StringName = &"charge"
const TOKEN: StringName = &"token"
const VALID_TARGET: StringName = &"target_a"


static func run(record: Callable) -> void:
	_check_cooldown(record)
	_check_target(record)
	_check_payment(record)
	_check_cost_order(record)
	_check_invalid_configuration(record)
	_check_callback_boundary(record)
	_check_lifecycle(record)
	_check_engine_boundary(record)


static func _check_cooldown(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var validations: Array[StringName] = []
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(time, func(_id: StringName, target: StringName) -> bool:
		validations.append(target)
		return true
	)
	var definition: GmgfAbilityDefinition = _definition(4.0, true, {CHARGE: 3})
	abilities.set_balance(CHARGE, 10)
	var first: GmgfAbilityResult = abilities.try_cast(definition, VALID_TARGET)
	_expect(record, "F027-A1 首次释放建立冷却", [first.status, first.remaining_seconds], [OK, 4.0])
	time.advance(1.5)
	var blocked: GmgfAbilityResult = abilities.try_cast(definition, VALID_TARGET)
	_expect(record, "F027-A1 冷却拒绝并返回剩余游戏秒数",
		[blocked.status, blocked.reason, blocked.remaining_seconds, abilities.remaining_cooldown(ABILITY)],
		[ERR_BUSY, &"cooldown", 2.5, 2.5])
	_expect(record, "F027-A1 冷却拒绝保留余额并跳过目标校验",
		[abilities.balance(CHARGE), validations.size()], [7, 1])
	time.pause()
	time.advance(100.0)
	_expect(record, "F027-A1 暂停冻结剩余时间", abilities.remaining_cooldown(ABILITY), 2.5)
	time.resume()
	time.set_scale(2.0)
	time.advance(1.0)
	_expect(record, "F027-A1 倍速按游戏时间推进冷却", abilities.remaining_cooldown(ABILITY), 0.5)
	time.advance(0.25)
	_expect(record, "F027-A1 截止边界冷却归零", abilities.remaining_cooldown(ABILITY), 0.0)
	var retried: GmgfAbilityResult = abilities.try_cast(definition, VALID_TARGET)
	_expect(record, "F027-A1 到期可再次释放", [retried.status, retried.remaining_seconds, abilities.balance(CHARGE)],
		[OK, 4.0, 4])
	_expect(record, "冷却沿用注入游戏时间而无需注册计时器", time.pending(), 0)
	abilities.dispose()


static func _check_target(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var inputs: Array[Array] = []
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(time, func(id: StringName, target: StringName) -> bool:
		inputs.append([id, target])
		return id == ABILITY and target == VALID_TARGET
	)
	var definition: GmgfAbilityDefinition = _definition(3.0, true, {CHARGE: 2, TOKEN: 1})
	abilities.set_balance(CHARGE, 8)
	abilities.set_balance(TOKEN, 5)
	var invalid: GmgfAbilityResult = abilities.try_cast(definition, &"target_b")
	_expect(record, "F027-A2 非法目标被拒绝且保留全部余额",
		[invalid.status, invalid.reason, abilities.balance(CHARGE), abilities.balance(TOKEN), abilities.remaining_cooldown(ABILITY)],
		[ERR_INVALID_PARAMETER, &"invalid_target", 8, 5, 0.0])
	_expect(record, "F027-A2 校验器收到技能和目标 ID", inputs, [[ABILITY, &"target_b"]])
	var missing: GmgfAbilityResult = abilities.try_cast(definition)
	_expect(record, "F027-A2 缺少必需目标返回具体原因并保留余额",
		[missing.status, missing.reason, abilities.balance(CHARGE), inputs.size()], [ERR_INVALID_PARAMETER, &"target_required", 8, 1])
	var accepted: GmgfAbilityResult = abilities.try_cast(definition, VALID_TARGET)
	_expect(record, "F027-A2 换成合法目标后立即可释放", [accepted.status, abilities.balance(CHARGE)], [OK, 6])
	abilities.dispose()


static func _check_payment(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(time)
	var other: GmgfAbilitySet = GmgfAbilitySet.new(time)
	var definition: GmgfAbilityDefinition = _definition(6.0, false, {CHARGE: 3, TOKEN: 2})
	var seeded: Array[int] = [abilities.set_balance(CHARGE, 11), abilities.set_balance(TOKEN, 2)]
	_expect(record, "F027-A3 配置施放者余额", seeded, [OK, OK])
	var cast: GmgfAbilityResult = abilities.try_cast(definition)
	_expect(record, "F027-A3 成功释放后按配置扣除消耗并进入冷却",
		[cast.status, cast.reason, abilities.balance(CHARGE), abilities.balance(TOKEN), cast.remaining_seconds, abilities.remaining_cooldown(ABILITY)],
		[OK, &"", 8, 0, 6.0, 6.0])
	other.set_balance(CHARGE, 9)
	var shortfall: GmgfAbilityResult = other.try_cast(definition)
	_expect(record, "余额不足返回缺少的资源且没有扣除先检查的资源",
		[shortfall.status, shortfall.reason, shortfall.resource_id, other.balance(CHARGE), other.balance(TOKEN), other.remaining_cooldown(ABILITY)],
		[ERR_UNAVAILABLE, &"insufficient_balance", TOKEN, 9, 0, 0.0])
	other.set_balance(TOKEN, 2)
	var other_cast: GmgfAbilityResult = other.try_cast(definition)
	_expect(record, "共享定义和时钟的施放者有各自的余额与冷却",
		[other_cast.status, other.balance(CHARGE), abilities.balance(CHARGE), abilities.remaining_cooldown(ABILITY)],
		[OK, 6, 8, 6.0])
	var free: GmgfAbilityDefinition = GmgfAbilityDefinition.new()
	free.id = &"action_b"
	_expect(record, "另一技能的空消耗和零冷却允许连续释放",
		[abilities.try_cast(free).status, abilities.try_cast(free).status, abilities.remaining_cooldown(free.id), abilities.balance(CHARGE)],
		[OK, OK, 0.0, 8])
	definition.cooldown_seconds = 0.0
	_expect(record, "更改共享定义后已提交的冷却继续生效",
		[abilities.try_cast(definition).reason, abilities.remaining_cooldown(ABILITY)], [&"cooldown", 6.0])
	abilities.dispose()
	other.dispose()


static func _check_cost_order(record: Callable) -> void:
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(GmgfTimeService.new())
	var definition: GmgfAbilityDefinition = _definition(1.0, false, {TOKEN: 2, CHARGE: 3})
	var shortfall: GmgfAbilityResult = abilities.try_cast(definition)
	_expect(record, "F034-D5 技能多项余额不足时按 ID 文本报告首个资源",
		[shortfall.status, shortfall.reason, shortfall.resource_id, abilities.remaining_cooldown(ABILITY)],
		[ERR_UNAVAILABLE, &"insufficient_balance", CHARGE, 0.0])
	definition.costs[TOKEN] = 0
	definition.costs[CHARGE] = -1
	var invalid: GmgfAbilityResult = abilities.try_cast(definition)
	_expect(record, "F034-D6 技能多项消耗无效时按 ID 文本报告首个资源",
		[invalid.status, invalid.reason, invalid.resource_id, abilities.remaining_cooldown(ABILITY)],
		[ERR_INVALID_PARAMETER, &"invalid_cost", CHARGE, 0.0])
	abilities.dispose()


static func _check_invalid_configuration(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(time)
	var definition: GmgfAbilityDefinition = _definition(1.0, false, {CHARGE: 1})
	abilities.set_balance(CHARGE, 5)
	_expect(record, "拒绝负余额与空资源 ID",
		[abilities.set_balance(CHARGE, -1), abilities.set_balance(&"", 1), abilities.balance(CHARGE), abilities.balance(&"")],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, 5, 0])
	_expect(record, "拒绝空定义和空技能 ID",
		[abilities.try_cast(null).reason, abilities.try_cast(GmgfAbilityDefinition.new()).reason],
		[&"invalid_definition", &"invalid_definition"])
	for invalid_seconds: float in [-1.0, INF, NAN]:
		definition.cooldown_seconds = invalid_seconds
		var invalid: GmgfAbilityResult = abilities.try_cast(definition)
		_expect(record, "拒绝冷却配置 %s" % invalid_seconds,
			[invalid.reason, abilities.balance(CHARGE), abilities.remaining_cooldown(ABILITY)], [&"invalid_cooldown", 5, 0.0])
	definition.cooldown_seconds = 1.0
	definition.costs[TOKEN] = 0
	var invalid_cost: GmgfAbilityResult = abilities.try_cast(definition)
	_expect(record, "拒绝零消耗条目并定位资源", [invalid_cost.reason, invalid_cost.resource_id, abilities.balance(CHARGE)],
		[&"invalid_cost", TOKEN, 5])
	definition.costs.erase(TOKEN)
	time.advance(1e300)
	var outside: GmgfAbilityResult = abilities.try_cast(definition)
	_expect(record, "无法表示的冷却期限拒绝释放且保留余额",
		[outside.status, outside.reason, abilities.balance(CHARGE), abilities.remaining_cooldown(ABILITY)],
		[ERR_PARAMETER_RANGE_ERROR, &"cooldown_out_of_range", 5, 0.0])
	var unconfigured: GmgfAbilitySet = GmgfAbilitySet.new(null)
	_expect(record, "缺少注入时钟时拒绝释放", unconfigured.try_cast(definition).reason, &"missing_time")
	unconfigured.dispose()
	abilities.dispose()


static func _check_callback_boundary(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var definition: GmgfAbilityDefinition = _definition(4.0, true, {CHARGE: 2})
	var missing: GmgfAbilitySet = GmgfAbilitySet.new(time)
	missing.set_balance(CHARGE, 7)
	_expect(record, "提供目标但缺少校验器时拒绝释放",
		[missing.try_cast(definition, VALID_TARGET).reason, missing.balance(CHARGE)], [&"invalid_target_validator", 7])
	missing.dispose()
	var wrong_return: GmgfAbilitySet = GmgfAbilitySet.new(time, func(_id: StringName, _target: StringName) -> int: return 1)
	wrong_return.set_balance(CHARGE, 7)
	_expect(record, "校验器返回非布尔值时保留余额和冷却",
		[wrong_return.try_cast(definition, VALID_TARGET).reason, wrong_return.balance(CHARGE), wrong_return.remaining_cooldown(ABILITY)],
		[&"invalid_target_response", 7, 0.0])
	wrong_return.dispose()

	var nested: Array = []
	var binding: Array[GmgfAbilitySet] = []
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(time, func(_id: StringName, target: StringName) -> bool:
		var current: GmgfAbilitySet = binding[0]
		nested.append_array([current.try_cast(definition, target).reason, current.set_balance(CHARGE, 20), current.dispose()])
		definition.costs[CHARGE] = 9
		definition.cooldown_seconds = 9.0
		return true
	)
	binding.append(abilities)
	abilities.set_balance(CHARGE, 7)
	var cast: GmgfAbilityResult = abilities.try_cast(definition, VALID_TARGET)
	_expect(record, "目标校验期间拒绝重入施放写入及释放", nested, [&"busy", ERR_BUSY, ERR_BUSY])
	_expect(record, "同步校验期间配置变化只影响后续请求",
		[cast.status, abilities.balance(CHARGE), abilities.remaining_cooldown(ABILITY)], [OK, 5, 4.0])
	abilities.dispose()


static func _check_lifecycle(record: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var clock_ref: WeakRef = weakref(time)
	var observed: Array = _observed_ability(time)
	var abilities: GmgfAbilitySet = observed[0]
	var marker_ref: WeakRef = observed[1]
	var definition: GmgfAbilityDefinition = _definition(3.0, true, {CHARGE: 1})
	abilities.set_balance(CHARGE, 5)
	abilities.try_cast(definition, VALID_TARGET)
	_expect(record, "启用时组件持有校验器且已有冷却",
		[_is_alive(marker_ref), abilities.remaining_cooldown(ABILITY)], [true, 3.0])
	var disposed: Error = abilities.dispose()
	_expect(record, "释放清空余额和冷却并立即释放校验器",
		[disposed, not _is_alive(marker_ref), abilities.balance(CHARGE), abilities.remaining_cooldown(ABILITY)],
		[OK, true, 0, 0.0])
	_expect(record, "关闭后时钟仍可供宿主推进",
		[time.advance(2.0), time.game_time()], [OK, 2.0])
	time = null
	_expect(record, "组件释放时钟引用并拒绝关闭后的操作",
		[clock_ref.get_ref() == null, abilities.try_cast(definition, VALID_TARGET).reason, abilities.set_balance(CHARGE, 1), abilities.dispose()],
		[true, &"disposed", ERR_UNAVAILABLE, OK])


static func _observed_ability(time: GmgfTimeService) -> Array:
	var marker: RefCounted = RefCounted.new()
	var abilities: GmgfAbilitySet = GmgfAbilitySet.new(time,
		func(_id: StringName, _target: StringName) -> bool: return marker != null)
	return [abilities, weakref(marker)]


static func _is_alive(reference: WeakRef) -> bool:
	return reference.get_ref() != null


static func _check_engine_boundary(record: Callable) -> void:
	var denied: Array[String] = ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://",
		"Time.get_ticks_", "OS.get_ticks_", "randi(", "randf("]
	for file: String in ["ability_definition.gd", "ability_result.gd", "ability_set.gd"]:
		var source: String = FileAccess.get_file_as_string("res://addons/gmgf/gameplay/ability/" + file)
		var hits: Array[String] = []
		for marker: String in denied:
			if source.contains(marker):
				hits.append(marker)
		record.call(not source.is_empty() and hits.is_empty(), "F027 引擎耦合扫描 file=%s 实测 size=%d hits=%s" % [file, source.length(), hits])


static func _definition(seconds: float, target: bool, costs: Dictionary[StringName, int]) -> GmgfAbilityDefinition:
	var definition: GmgfAbilityDefinition = GmgfAbilityDefinition.new()
	definition.id = ABILITY
	definition.cooldown_seconds = seconds
	definition.requires_target = target
	definition.costs = costs
	return definition


static func _expect(record: Callable, label: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s，预期=%s" % [label, str(actual), str(expected)])
