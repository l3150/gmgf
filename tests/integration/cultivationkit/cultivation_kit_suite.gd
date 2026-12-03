extends RefCounted

const POWER: StringName = &"power"
const ENERGY: StringName = &"energy"
const EMBER: StringName = &"ember"
const SEED: int = 931
const MAX_INT: int = 9223372036854775807


class Fixture extends RefCounted:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var constructions: Array[int] = [0]
	var configured: Error
	var result: GmgfStartResult

	func start(include_kit: bool = true, enabled: bool = true, missing: String = "") -> void:
		var profile: GmgfProfile = GmgfProfile.new()
		if include_kit:
			profile.modules.append(GmgfCultivationKitModule.manifest())
			profile.overrides = {GmgfCultivationKitModule.MODULE_ID: enabled}
		if missing != GmgfRandomModule.MODULE_ID:
			profile.modules.append(GmgfRandomModule.manifest())
		if missing != GmgfTimeModule.MODULE_ID:
			profile.modules.append(GmgfTimeModule.manifest())
		var module_registry: GmgfServiceModuleRegistry = registry
		var count: Array[int] = constructions
		configured = host.configure(profile, {
			GmgfCultivationKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
				count[0] += 1
				return GmgfCultivationKitModule.new(context),
			GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfTimeModule.new(module_registry),
			GmgfRandomModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfRandomModule.new(module_registry, SEED),
		})
		result = host.start()

	func service(id: StringName) -> Object:
		return null if result.entry == null else result.entry.get_service(id)


static func run(check: Callable) -> void:
	_check_host_session(check)
	_check_configuration(check)
	_check_optional_loading(check)


static func _check_host_session(check: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	fixture.start()
	var kit: GmgfCultivationKit = fixture.service(GmgfCultivationKitModule.SERVICE_NAME) as GmgfCultivationKit
	var time: GmgfTimeService = fixture.service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	var random: GmgfRandomService = fixture.service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	_expect(check, "F047-load 宿主装载 [配置, 成功, 构造数, 会话, 时钟, 随机]",
		[fixture.configured, fixture.result.ok, fixture.constructions[0], kit != null, time != null, random != null],
		[OK, true, 1, true, true, true])
	if kit == null or time == null or random == null:
		fixture.host.stop()
		return
	_expect(check, "F047-before-start 初始化前拒绝 [修炼, 突破, 设余额]",
		[kit.cultivate(1).reason, kit.attempt_breakthrough().code, kit.set_balance(ENERGY, 1)],
		[&"unconfigured", &"unconfigured", ERR_UNCONFIGURED])
	var definition: GmgfCultivationDefinition = _definition()
	var started: Error = kit.start([_attribute()], definition)
	_expect(check, "F047-start 初始会话 [状态, 境界, 修为, 门槛]",
		[started, kit.realm(), kit.cultivation_points(), kit.breakthrough_threshold()], [OK, &"initial", 0, 10])
	_check_attribute_sources(check, kit, definition)
	_check_breakthroughs(check, kit, time, random)
	var time_ref: WeakRef = weakref(time)
	var random_ref: WeakRef = weakref(random)
	time = null
	random = null
	_check_shutdown(check, fixture, kit, time_ref, random_ref)
	var kit_ref: WeakRef = weakref(kit)
	kit = null
	_expect(check, "F047-release-kit 停机后的旧会话引用 [存活]", kit_ref.get_ref() != null, false)


static func _check_attribute_sources(check: Callable, kit: GmgfCultivationKit, definition: GmgfCultivationDefinition) -> void:
	var trace: Dictionary = kit.explain_attribute(POWER)
	var steps: Array = trace.get("steps", [])
	_expect(check, "F047-A2-modifier-sources 功法与灵根 [基础值, 修改步骤, 派生值]",
		[trace.get("base"), steps, kit.attribute_value(POWER)],
		[10.0, [
			{"id": &"root:ember", "operation": GmgfAttributeSet.Operation.ADD, "amount": 3.0, "result": 13.0},
			{"id": &"technique:ember", "operation": GmgfAttributeSet.Operation.ADD, "amount": 4.0, "result": 17.0},
		], 17.0])
	steps.clear()
	definition.root.bonuses[POWER] = 30.0
	definition.technique.bonuses[POWER] = 40.0
	definition.technique.ability.costs[ENERGY] = 50
	definition.technique.ability.cooldown_seconds = 50.0
	definition.progression.growth_by_level[2][POWER] = 50.0
	definition.progression.experience_thresholds = PackedInt64Array([0, 100, 300])
	definition.realm_ids[1] = &"other"
	definition.breakthrough_chances[0] = 0.0
	definition.failure_losses[1] = 19
	_expect(check, "F047-A2-copy 修改查询结果及宿主定义后的属性 [步骤数, 属性值, 门槛]",
		[kit.explain_attribute(POWER).get("steps", []).size(), kit.attribute_value(POWER), kit.breakthrough_threshold()],
		[2, 17.0, 10])
	_expect(check, "F047-A2-unknown 未声明属性 [解释, 值]",
		[kit.explain_attribute(&"missing"), str(kit.attribute_value(&"missing"))], [{}, str(NAN)])


static func _check_breakthroughs(check: Callable, kit: GmgfCultivationKit, time: GmgfTimeService, random: GmgfRandomService) -> void:
	var unfunded: GmgfAbilityResult = kit.cultivate(4)
	_expect(check, "F047-cultivate-unfunded 余额不足 [原因, 资源, 修为, 余额]",
		[unfunded.reason, unfunded.resource_id, kit.cultivation_points(), kit.balance(ENERGY)],
		[&"insufficient_balance", ENERGY, 0, 0])
	var funded: Error = kit.set_balance(ENERGY, 12)
	var zero: GmgfAbilityResult = kit.cultivate(0)
	_expect(check, "F047-cultivate-invalid 数量无效 [设余额, 原因, 修为, 余额]",
		[funded, zero.reason, kit.cultivation_points(), kit.balance(ENERGY)], [OK, &"invalid_amount", 0, 12])
	var first: GmgfAbilityResult = kit.cultivate(4)
	var early: GmgfResult = kit.attempt_breakthrough()
	_expect(check, "F047-A1-below-threshold 未到门槛 [修炼状态, 突破码, 境界, 修为, 门槛, 余额, 随机消耗]",
		[first.status, early.code, kit.realm(), kit.cultivation_points(), kit.breakthrough_threshold(), kit.balance(ENERGY), random.draws()],
		[OK, &"insufficient_points", &"initial", 4, 10, 10, 0])
	var cooling: GmgfAbilityResult = kit.cultivate(1)
	_expect(check, "F047-cultivate-cooldown 冷却 [原因, 剩余秒, 修为, 余额]",
		[cooling.reason, cooling.remaining_seconds, kit.cultivation_points(), kit.balance(ENERGY)],
		[&"cooldown", 1.5, 4, 10])
	var tick: Error = time.advance(1.5)
	var second: GmgfAbilityResult = kit.cultivate(MAX_INT)
	var full: GmgfAbilityResult = kit.cultivate(1)
	_expect(check, "F047-A1-at-threshold 到门槛后等待显式突破 [推进, 修炼, 额外修炼, 境界, 修为, 余额]",
		[tick, second.status, full.reason, kit.realm(), kit.cultivation_points(), kit.balance(ENERGY)],
		[OK, OK, &"breakthrough_ready", &"initial", 10, 8])
	var reached: GmgfResult = kit.attempt_breakthrough()
	_expect(check, "F047-A1-breakthrough-success 突破成功 [结果码, 结算, 下一门槛, 属性值, 随机消耗]",
		[reached.code, reached.value, kit.breakthrough_threshold(), kit.attribute_value(POWER), random.draws()],
		[&"ok", {"advanced": true, "previous_realm": &"initial", "realm": &"middle", "points_before": 10, "points_after": 0},
			20, 19.0, 0])
	var trace: Dictionary = kit.explain_attribute(POWER)
	var steps: Array = trace.get("steps", [])
	var source_ids: Array = []
	for step: Dictionary in steps:
		source_ids.append(step["id"])
	_expect(check, "F047-A2-with-growth 境界成长叠加 [来源, 属性值]", [source_ids, trace.get("value")],
		[[&"progression:00000000000000000002", &"root:ember", &"technique:ember"], 19.0])

	time.advance(1.5)
	var third: GmgfAbilityResult = kit.cultivate(20)
	var rejected: GmgfResult = kit.attempt_breakthrough()
	_expect(check, "F047-A1-breakthrough-failure 突破失败扣除修为 [修炼, 结果码, 结算, 属性值, 随机消耗]",
		[third.status, rejected.code, rejected.value, kit.attribute_value(POWER), random.draws()],
		[OK, &"ok", {"advanced": false, "previous_realm": &"middle", "realm": &"middle", "points_before": 20, "points_after": 13},
			19.0, 1])
	var retry_early: GmgfResult = kit.attempt_breakthrough()
	_expect(check, "F047-A1-retry-blocked 失败后补足前不可重试 [结果码, 修为, 随机消耗]",
		[retry_early.code, kit.cultivation_points(), random.draws()], [&"insufficient_points", 13, 1])
	time.advance(1.5)
	var replenished: GmgfAbilityResult = kit.cultivate(7)
	var retried: GmgfResult = kit.attempt_breakthrough()
	_expect(check, "F047-A1-retry-success 补足后突破 [修炼, 结果码, 结算, 门槛, 属性值, 随机消耗]",
		[replenished.status, retried.code, retried.value, kit.breakthrough_threshold(), kit.attribute_value(POWER), random.draws()],
		[OK, &"ok", {"advanced": true, "previous_realm": &"middle", "realm": &"final", "points_before": 20, "points_after": 0},
			0, 24.0, 2])
	var reference: GmgfRandomService = GmgfRandomService.new(SEED)
	var samples: Array[float] = [reference.next_float(), reference.next_float()]
	_expect(check, "F047-A1-seeded 概率判定 [两次样本是否低于 0.5, 随机状态一致, 样本]",
		[samples[0] < 0.5, samples[1] < 0.5, random.snapshot() == reference.snapshot(), samples],
		[false, true, true, samples])
	_expect(check, "F047-final 最终境界 [修炼, 突破, 修为, 余额, 随机消耗]",
		[kit.cultivate(1).reason, kit.attempt_breakthrough().code, kit.cultivation_points(), kit.balance(ENERGY), random.draws()],
		[&"max_realm", &"max_realm", 0, 4, 2])


static func _check_shutdown(
	check: Callable, fixture: Fixture, kit: GmgfCultivationKit, time_ref: WeakRef, random_ref: WeakRef,
) -> void:
	var entry: GmgfStartResult.Entry = fixture.result.entry
	var stopped: Array[GmgfDiagnostic] = fixture.host.stop()
	_expect(check, "F047-stop 停机 [错误, 会话, 时钟, 随机, 登记项]",
		[stopped.size(), entry.get_service(GmgfCultivationKitModule.SERVICE_NAME),
			entry.get_service(GmgfTimeModule.SERVICE_NAME), entry.get_service(GmgfRandomModule.SERVICE_NAME), fixture.registry.names().size()],
		[0, null, null, null, 0])
	_expect(check, "F047-release-dependencies 保留旧会话后注入引用 [时钟存活, 随机存活]",
		[time_ref.get_ref() != null, random_ref.get_ref() != null], [false, false])
	kit.dispose()
	_expect(check, "F047-disposed 旧会话 [启动, 修炼, 突破, 设余额, 境界, 修为, 门槛, 余额, 解释]",
		[kit.start([_attribute()], _definition()), kit.cultivate(1).reason, kit.attempt_breakthrough().code,
			kit.set_balance(ENERGY, 1), kit.realm(), kit.cultivation_points(), kit.breakthrough_threshold(), kit.balance(ENERGY), kit.explain_attribute(POWER)],
		[ERR_UNAVAILABLE, &"disposed", &"disposed", ERR_UNAVAILABLE, &"", 0, 0, 0, {}])
	fixture.start()
	var restarted: GmgfCultivationKit = fixture.service(GmgfCultivationKitModule.SERVICE_NAME) as GmgfCultivationKit
	_expect(check, "F047-restart 宿主重启 [成功, 新会话, 新会话境界, 旧入口]",
		[fixture.result.ok, restarted != null and restarted != kit, restarted.realm() if restarted != null else null,
			entry.get_service(GmgfCultivationKitModule.SERVICE_NAME)], [true, true, &"", null])
	fixture.host.stop()


static func _check_configuration(check: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var kit: GmgfCultivationKit = GmgfCultivationKit.new(time, random)
	var definition: GmgfCultivationDefinition = _definition()
	definition.technique.bonuses[&"unknown"] = 1.0
	var bad_bonus: Error = kit.start([_attribute()], definition)
	_expect(check, "F047-config-atomic 未知属性拒绝整份配置 [状态, 境界, 属性解释, 修炼]",
		[bad_bonus, kit.realm(), kit.explain_attribute(POWER), kit.cultivate(1).reason],
		[ERR_DOES_NOT_EXIST, &"", {}, &"unconfigured"])
	definition = _definition()
	definition.realm_ids[1] = definition.realm_ids[0]
	_expect(check, "F047-config-duplicate 重复境界 [状态]", kit.start([_attribute()], definition), ERR_ALREADY_EXISTS)
	definition = _definition()
	definition.breakthrough_chances[0] = NAN
	_expect(check, "F047-config-chance 非有限概率 [状态]", kit.start([_attribute()], definition), ERR_PARAMETER_RANGE_ERROR)
	definition = _definition()
	definition.failure_losses[0] = 0
	_expect(check, "F047-config-loss 无后果的失败规则 [状态]", kit.start([_attribute()], definition), ERR_PARAMETER_RANGE_ERROR)
	definition = _definition()
	definition.technique.ability.requires_target = true
	_expect(check, "F047-config-target 需要目标的功法 [状态]", kit.start([_attribute()], definition), ERR_INVALID_PARAMETER)
	definition = _definition()
	definition.realm_ids = [&"initial", &"final"]
	definition.progression.experience_thresholds = PackedInt64Array([0, MAX_INT])
	definition.progression.growth_by_level = {}
	definition.failure_losses = PackedInt64Array([MAX_INT])
	definition.breakthrough_chances = PackedFloat64Array([0.0])
	definition.technique.ability.costs = {}
	definition.technique.ability.cooldown_seconds = 0.0
	var retried: Error = kit.start([_attribute()], definition)
	_expect(check, "F047-config-retry 更正后重试 [启动, 重复启动, 门槛]",
		[retried, kit.start([_attribute()], definition), kit.breakthrough_threshold()], [OK, ERR_ALREADY_IN_USE, MAX_INT])
	var partial: GmgfAbilityResult = kit.cultivate(2)
	var overflow: GmgfAbilityResult = kit.cultivate(MAX_INT)
	var failed: GmgfResult = kit.attempt_breakthrough()
	_expect(check, "F047-integer-limit 上限与全额损失 [修炼, 结算, 随机消耗]",
		[partial.status, overflow.status, failed.value, random.draws()],
		[OK, OK, {"advanced": false, "previous_realm": &"initial", "realm": &"initial", "points_before": MAX_INT, "points_after": 0}, 0])
	kit.dispose()
	var sample: float = random.next_float()
	_expect(check, "F047-borrowed-dependencies 直接释放后宿主依赖仍可用 [时钟推进, 时间, 随机样本, 抽样次数]",
		[time.advance(0.25), time.game_time(), sample, random.draws()], [OK, 0.25, GmgfRandomService.new(SEED).next_float(), 1])


static func _check_optional_loading(check: Callable) -> void:
	for include_kit: bool in [false, true]:
		var optional: Fixture = Fixture.new()
		optional.start(include_kit, false)
		_expect(check, "F047-optional 配置中包含模块=%s [启动, 构造数, 服务, 启动模块数]" % include_kit,
			[optional.result.ok, optional.constructions[0], optional.service(GmgfCultivationKitModule.SERVICE_NAME), optional.result.started.size()],
			[true, 0, null, 2])
		optional.host.stop()
	for dependency_id: String in [GmgfRandomModule.MODULE_ID, GmgfTimeModule.MODULE_ID]:
		var missing: Fixture = Fixture.new()
		missing.start(true, true, dependency_id)
		var codes: Array[StringName] = []
		for diagnostic: GmgfDiagnostic in missing.result.errors:
			codes.append(diagnostic.code)
		_expect(check, "F047-missing 缺少 %s [启动, 构造数, 服务, 诊断, 登记项]" % dependency_id,
			[missing.result.ok, missing.constructions[0], missing.service(GmgfCultivationKitModule.SERVICE_NAME), codes, missing.registry.names().size()],
			[false, 0, null, [GmgfDiagnostic.UNKNOWN_ID], 0])
		missing.host.stop()


static func _attribute() -> GmgfAttributeDefinition:
	var attribute: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
	attribute.id = POWER
	attribute.default_value = 10.0
	attribute.maximum = 100.0
	return attribute


static func _definition() -> GmgfCultivationDefinition:
	var definition: GmgfCultivationDefinition = GmgfCultivationDefinition.new()
	definition.realm_ids = [&"initial", &"middle", &"final"]
	definition.progression = GmgfProgressionDefinition.new()
	definition.progression.experience_thresholds = PackedInt64Array([0, 10, 30])
	definition.progression.growth_by_level = {2: {POWER: 2.0}, 3: {POWER: 5.0}}
	definition.breakthrough_chances = PackedFloat64Array([1.0, 0.5])
	definition.failure_losses = PackedInt64Array([3, 7])
	definition.root = GmgfCultivationRootDefinition.new()
	definition.root.id = EMBER
	definition.root.bonuses = {POWER: 3.0}
	definition.technique = GmgfCultivationTechniqueDefinition.new()
	definition.technique.bonuses = {POWER: 4.0}
	definition.technique.ability = GmgfAbilityDefinition.new()
	definition.technique.ability.id = EMBER
	definition.technique.ability.costs = {ENERGY: 2}
	definition.technique.ability.cooldown_seconds = 1.5
	return definition


static func _expect(check: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	check.call(actual == expected, "%s 实测=%s 期望=%s" % [observation, actual, expected])
