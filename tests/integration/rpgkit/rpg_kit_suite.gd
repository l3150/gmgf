extends RefCounted

const POWER: StringName = &"power"
const HAND: StringName = &"hand"
const WEAPON: StringName = &"weapon"
const ITEM: StringName = &"sabre"
const SKILL: StringName = &"strike"
const ENERGY: StringName = &"energy"
const QUEST: StringName = &"training"
const EQUIP_EVENT: StringName = &"equipped"
const CAST_EVENT: StringName = &"cast"


class Fixture extends RefCounted:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var construction_count: Array[int] = [0]
	var configured: Error
	var result: GmgfStartResult

	func start(include_kit: bool = true, enable_kit: bool = true, include_time: bool = true) -> void:
		var profile: GmgfProfile = GmgfProfile.new()
		if include_kit:
			profile.modules.append(GmgfRpgKitModule.manifest())
			profile.overrides = {GmgfRpgKitModule.MODULE_ID: enable_kit}
		if include_time:
			profile.modules.append(GmgfTimeModule.manifest())
		var module_registry: GmgfServiceModuleRegistry = registry
		var count: Array[int] = construction_count
		configured = host.configure(profile, {
			GmgfRpgKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
				count[0] += 1
				return GmgfRpgKitModule.new(context),
			GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfTimeModule.new(module_registry),
		})
		result = host.start()


static func run(check: Callable) -> void:
	_check_character_chain(check)
	_check_retry_and_repeat(check)
	_check_optional_loading(check)


static func _check_character_chain(check: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	fixture.start()
	var kit: GmgfRpgKit
	var time: GmgfTimeService
	if fixture.result.entry != null:
		kit = fixture.result.entry.get_service(GmgfRpgKitModule.SERVICE_NAME) as GmgfRpgKit
		time = fixture.result.entry.get_service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	check.call(fixture.configured == OK and fixture.result.ok and kit != null and time != null
		and fixture.result.started == [GmgfTimeModule.MODULE_ID, GmgfRpgKitModule.MODULE_ID],
		"F044-A1-load 装载 RPGKit configured=%d ok=%s started=%s kit=%s time=%s"
		% [fixture.configured, fixture.result.ok, fixture.result.started, kit != null, time != null])
	if kit == null or time == null:
		fixture.host.stop()
		return

	var started: Error = kit.start([_attribute()], {HAND: WEAPON}, _curve())
	check.call(started == OK and kit.level() == 1 and kit.attribute_value(POWER) == 10.0,
		"F044-A1-start 角色启动 status=%d level=%d power=%.1f" % [started, kit.level(), kit.attribute_value(POWER)])
	var offered: Error = kit.offer_quest(_quest())
	var accepted: Error = kit.accept_quest(QUEST)
	check.call(offered == OK and accepted == OK and kit.quest_state(QUEST) == GmgfQuest.State.ACTIVE,
		"F044-A1-accept 接取任务 offer=%d accept=%d state=%d" % [offered, accepted, kit.quest_state(QUEST)])
	var early: Error = kit.hand_in_quest(QUEST)
	check.call(early == ERR_BUSY and not kit.quest_handed_in(QUEST),
		"F044-A1-early-hand-in 目标未达成交付 status=%d handed_in=%s" % [early, kit.quest_handed_in(QUEST)])

	var item: GmgfEquipmentDefinition = _equipment()
	item.slot_type = &"armor"
	var rejected: GmgfResult = kit.equip(HAND, item)
	check.call(rejected.code == GmgfEquipmentSet.SLOT_TYPE_MISMATCH and kit.equipped_item(HAND).is_empty()
		and kit.attribute_value(POWER) == 10.0,
		"F044-A1-wrong-slot 类型冲突 code=%s item='%s' power=%.1f"
		% [rejected.code, kit.equipped_item(HAND), kit.attribute_value(POWER)])
	item.slot_type = WEAPON
	var equipped: GmgfResult = kit.equip(HAND, item)
	var reported_equip: Error = FAILED
	if equipped.ok:
		reported_equip = kit.report_quest_event(QUEST, &"fact-equip", EQUIP_EVENT, kit.equipped_item(HAND))
	var equipped_power: float = kit.attribute_value(POWER)
	check.call(equipped.ok and kit.equipped_item(HAND) == ITEM and equipped_power == 14.0
		and reported_equip == OK and kit.quest_progress(QUEST, EQUIP_EVENT) == 1,
		"F044-A1-equip 穿戴并记录目标 code=%s item=%s power=%.1f report=%d objective=%d"
		% [equipped.code, kit.equipped_item(HAND), equipped_power, reported_equip, kit.quest_progress(QUEST, EQUIP_EVENT)])

	var skill: GmgfAbilityDefinition = GmgfAbilityDefinition.new()
	skill.id = SKILL
	skill.cooldown_seconds = 1.5
	skill.costs = {ENERGY: 2}
	skill.requires_target = true
	var registered: Error = kit.register_skill(skill, 2)
	var funded: Error = kit.set_balance(ENERGY, 3)
	var locked: GmgfAbilityResult = kit.cast(SKILL, &"target", [&"target"])
	check.call(registered == OK and funded == OK and locked.reason == &"level_required" and kit.balance(ENERGY) == 3,
		"F044-A1-locked 升级前技能锁定 register=%d fund=%d reason=%s balance=%d"
		% [registered, funded, locked.reason, kit.balance(ENERGY)])
	skill.costs[ENERGY] = 9
	skill.cooldown_seconds = 9.0

	var gained: Error = kit.grant_experience(12)
	var grown_power: float = kit.attribute_value(POWER)
	check.call(gained == OK and kit.level() == 2 and kit.experience() == 12 and grown_power == 17.0,
		"F044-A1-level 装备和升级共用属性 status=%d level=%d xp=%d power=%.1f"
		% [gained, kit.level(), kit.experience(), grown_power])
	var wrong_target: GmgfAbilityResult = kit.cast(SKILL, &"target", [&"other"])
	check.call(wrong_target.reason == &"invalid_target" and kit.balance(ENERGY) == 3,
		"F044-A1-invalid-target 非法目标 reason=%s balance=%d" % [wrong_target.reason, kit.balance(ENERGY)])
	var cast: GmgfAbilityResult = kit.cast(SKILL, &"target", [&"target"])
	var reported_cast: Error = FAILED
	if cast.status == OK:
		reported_cast = kit.report_quest_event(QUEST, &"fact-cast", CAST_EVENT, SKILL)
	check.call(cast.status == OK and reported_cast == OK and kit.balance(ENERGY) == 1
		and kit.remaining_cooldown(SKILL) == 1.5 and kit.quest_progress(QUEST, CAST_EVENT) == 1,
		"F044-A1-cast 升级后施放 status=%d report=%d balance=%d cooldown=%.1f objective=%d"
		% [cast.status, reported_cast, kit.balance(ENERGY), kit.remaining_cooldown(SKILL), kit.quest_progress(QUEST, CAST_EVENT)])
	var on_cooldown: GmgfAbilityResult = kit.cast(SKILL, &"target", [&"target"])
	check.call(on_cooldown.reason == &"cooldown" and on_cooldown.remaining_seconds == 1.5
		and kit.balance(ENERGY) == 1,
		"F044-A1-cooldown 冷却期间拒绝重放 reason=%s remaining=%.1f balance=%d"
		% [on_cooldown.reason, on_cooldown.remaining_seconds, kit.balance(ENERGY)])
	var advanced: Error = time.advance(1.5)
	check.call(advanced == OK and time.game_time() == 1.5 and kit.remaining_cooldown(SKILL) == 0.0,
		"F044-A1-clock 宿主手动推进时钟 advance=%d now=%.1f remaining=%.1f"
		% [advanced, time.game_time(), kit.remaining_cooldown(SKILL)])

	var ready: GmgfQuest.State = kit.quest_state(QUEST)
	var handed_in: Error = kit.hand_in_quest(QUEST)
	var progress: Array[int] = [kit.quest_progress(QUEST, EQUIP_EVENT), kit.quest_progress(QUEST, CAST_EVENT)]
	check.call(equipped.ok and equipped_power == 14.0 and gained == OK and kit.level() == 2 and grown_power == 17.0
		and cast.status == OK and ready == GmgfQuest.State.COMPLETED and progress == [1, 1]
		and handed_in == OK and kit.quest_handed_in(QUEST),
		"F044-A1-chain 穿戴至交付 item=%s power=%s level=%d cast=%d objectives=%s ready=%d hand_in=%d handed_in=%s"
		% [kit.equipped_item(HAND), [equipped_power, grown_power], kit.level(), cast.status, progress, ready, handed_in, kit.quest_handed_in(QUEST)])
	var duplicated: Error = kit.hand_in_quest(QUEST)
	check.call(duplicated == ERR_ALREADY_EXISTS and kit.quest_handed_in(QUEST),
		"F044-A1-duplicate-hand-in 重复交付 status=%d handed_in=%s" % [duplicated, kit.quest_handed_in(QUEST)])

	_check_shutdown(check, fixture, kit, weakref(time))
	var stopped_time: WeakRef = weakref(time)
	time = null
	check.call(stopped_time.get_ref() == null, "F044-A2-clock-ref 停机时钟引用 alive=%s" % (stopped_time.get_ref() != null))
	var old_kit: WeakRef = weakref(kit)
	kit = null
	check.call(old_kit.get_ref() == null, "F044-A2-kit-ref 停机角色引用 alive=%s" % (old_kit.get_ref() != null))


static func _check_shutdown(check: Callable, fixture: Fixture, kit: GmgfRpgKit, clock_ref: WeakRef) -> void:
	var manifest: GmgfModule = GmgfRpgKitModule.manifest()
	var entry: GmgfStartResult.Entry = fixture.result.entry
	var stopped: Array[GmgfDiagnostic] = fixture.host.stop()
	var published: Dictionary[StringName, bool] = {}
	for service_id: String in manifest.provides:
		published[service_id] = entry.get_service(service_id) != null
	var has_time: bool = entry.get_service(GmgfTimeModule.SERVICE_NAME) != null
	check.call(stopped.is_empty() and published == {GmgfRpgKitModule.SERVICE_NAME: false}
		and not has_time and fixture.registry.names().is_empty(),
		"F044-A2-unload 卸载后逐个解析 errors=%d kit_services=%s time=%s dependency_registry=%s"
		% [stopped.size(), published, has_time, fixture.registry.names()])

	var statuses: Array[Error] = [
		kit.start([_attribute()], {HAND: WEAPON}, _curve()), kit.grant_experience(12),
		kit.set_balance(ENERGY, 1), kit.cast(SKILL).status, kit.hand_in_quest(QUEST),
	]
	check.call(statuses == [ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE]
		and kit.equip(HAND, _equipment()).code == &"disposed",
		"F044-A2-old-writes 旧引用拒绝写入 statuses=%s equip=%s" % [statuses, kit.equip(HAND, _equipment()).code])
	check.call(kit.level() == 0 and kit.experience() == 0 and kit.equipped_item(HAND).is_empty()
		and is_nan(kit.attribute_value(POWER)) and kit.balance(ENERGY) == 0
		and kit.quest_state(QUEST) == GmgfQuest.State.DISPOSED and not kit.quest_handed_in(QUEST),
		"F044-A2-old-state 旧引用已清空 level=%d xp=%d item='%s' power=%s balance=%d quest=%d handed_in=%s"
		% [kit.level(), kit.experience(), kit.equipped_item(HAND), kit.attribute_value(POWER), kit.balance(ENERGY),
			kit.quest_state(QUEST), kit.quest_handed_in(QUEST)])

	fixture.start()
	var fresh: GmgfRpgKit
	var fresh_clock: Object
	if fixture.result.entry != null:
		fresh = fixture.result.entry.get_service(GmgfRpgKitModule.SERVICE_NAME) as GmgfRpgKit
		fresh_clock = fixture.result.entry.get_service(GmgfTimeModule.SERVICE_NAME)
	var fresh_level: int = -1 if fresh == null else fresh.level()
	check.call(fresh != null and fresh != kit and fresh_level == 0
		and fresh_clock != null and fresh_clock != clock_ref.get_ref()
		and entry.get_service(GmgfRpgKitModule.SERVICE_NAME) == null,
		"F044-A2-restart 重启 fresh=%s reused=%s level=%d new_clock=%s old_entry=%s"
		% [fresh != null, fresh == kit, fresh_level, fresh_clock != null and fresh_clock != clock_ref.get_ref(),
			entry.get_service(GmgfRpgKitModule.SERVICE_NAME)])
	fixture.host.stop()


static func _check_retry_and_repeat(check: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var kit: GmgfRpgKit = GmgfRpgKit.new(time)
	var curve: GmgfProgressionDefinition = _curve()
	var invalid: Error = kit.start([_attribute()], {HAND: &""}, curve)
	var unconfigured: Error = kit.grant_experience(1)
	check.call(invalid == ERR_INVALID_PARAMETER and unconfigured == ERR_UNCONFIGURED and kit.level() == 0,
		"F044-start-atomic 无效配置未发布角色 start=%d write=%d level=%d" % [invalid, unconfigured, kit.level()])
	var retried: Error = kit.start([_attribute()], {HAND: WEAPON}, curve)
	var restarted: Error = kit.start([_attribute()], {HAND: WEAPON}, curve)
	check.call(retried == OK and restarted == ERR_ALREADY_IN_USE and kit.level() == 1,
		"F044-start-retry 更正配置后重试 retry=%d second_start=%d level=%d" % [retried, restarted, kit.level()])
	var invalid_xp: Error = kit.grant_experience(-1)
	check.call(invalid_xp == ERR_PARAMETER_RANGE_ERROR and kit.experience() == 0,
		"F044-xp-invalid 拒绝负经验 status=%d xp=%d" % [invalid_xp, kit.experience()])
	kit.equip(HAND, _equipment())
	kit.grant_experience(12)
	var removed: GmgfResult = kit.unequip(HAND)
	check.call(removed.ok and kit.equipped_item(HAND).is_empty() and kit.attribute_value(POWER) == 13.0,
		"F044-unequip 脱下后保留成长 code=%s item='%s' power=%.1f"
		% [removed.code, kit.equipped_item(HAND), kit.attribute_value(POWER)])

	var quest: GmgfQuestDefinition = _quest()
	quest.repeatable = true
	kit.offer_quest(quest)
	kit.accept_quest(QUEST)
	kit.report_quest_event(QUEST, &"equip-1", EQUIP_EVENT, ITEM)
	kit.report_quest_event(QUEST, &"cast-1", CAST_EVENT, SKILL)
	var blocked_accept: Error = kit.accept_quest(QUEST)
	var hand_in: Error = kit.hand_in_quest(QUEST)
	var repeat_accept: Error = kit.accept_quest(QUEST)
	check.call(blocked_accept == ERR_BUSY and hand_in == OK and repeat_accept == OK
		and kit.quest_state(QUEST) == GmgfQuest.State.ACTIVE and not kit.quest_handed_in(QUEST),
		"F044-repeat 交付后重复接取 early_accept=%d hand_in=%d accept=%d state=%d handed_in=%s"
		% [blocked_accept, hand_in, repeat_accept, kit.quest_state(QUEST), kit.quest_handed_in(QUEST)])
	var redelivered: Error = kit.report_quest_event(QUEST, &"equip-1", EQUIP_EVENT, ITEM)
	check.call(redelivered == OK and kit.quest_progress(QUEST, EQUIP_EVENT) == 0,
		"F044-repeat-dedup 重复任务忽略旧事实 report=%d progress=%d"
		% [redelivered, kit.quest_progress(QUEST, EQUIP_EVENT)])

	var clock_ref: WeakRef = weakref(time)
	time = null
	kit.dispose()
	kit.dispose()
	check.call(clock_ref.get_ref() == null,
		"F044-dispose-clock 保留已关闭角色时释放借用时钟 alive=%s" % (clock_ref.get_ref() != null))


static func _check_optional_loading(check: Callable) -> void:
	for include_kit: bool in [false, true]:
		var fixture: Fixture = Fixture.new()
		fixture.start(include_kit, false)
		var service: Object
		if fixture.result.entry != null:
			service = fixture.result.entry.get_service(GmgfRpgKitModule.SERVICE_NAME)
		check.call(fixture.result.ok and fixture.result.started == [GmgfTimeModule.MODULE_ID]
			and fixture.construction_count[0] == 0 and service == null,
			"F044-optional 可选装配 included=%s ok=%s started=%s constructions=%d service=%s"
			% [include_kit, fixture.result.ok, fixture.result.started, fixture.construction_count[0], service])
		fixture.host.stop()

	var missing: Fixture = Fixture.new()
	missing.start(true, true, false)
	var errors: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in missing.result.errors:
		errors.append(diagnostic.code)
	check.call(not missing.result.ok and missing.result.entry == null and missing.result.started.is_empty()
		and missing.construction_count[0] == 0 and errors == [GmgfDiagnostic.UNKNOWN_ID],
		"F044-missing-time 缺少时钟时预检拒绝 ok=%s started=%s constructions=%d errors=%s"
		% [missing.result.ok, missing.result.started, missing.construction_count[0], errors])
	missing.host.stop()


static func _attribute() -> GmgfAttributeDefinition:
	var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
	definition.id = POWER
	definition.default_value = 10.0
	definition.maximum = 100.0
	return definition


static func _equipment() -> GmgfEquipmentDefinition:
	var definition: GmgfEquipmentDefinition = GmgfEquipmentDefinition.new()
	definition.id = ITEM
	definition.slot_type = WEAPON
	definition.bonuses = {POWER: 4.0}
	return definition


static func _curve() -> GmgfProgressionDefinition:
	var definition: GmgfProgressionDefinition = GmgfProgressionDefinition.new()
	definition.experience_thresholds = PackedInt64Array([0, 10, 30])
	definition.growth_by_level = {2: {POWER: 3.0}}
	return definition


static func _quest() -> GmgfQuestDefinition:
	var definition: GmgfQuestDefinition = GmgfQuestDefinition.new()
	definition.id = QUEST
	definition.objectives = [_objective(EQUIP_EVENT, ITEM), _objective(CAST_EVENT, SKILL)]
	return definition


static func _objective(event: StringName, subject: StringName) -> GmgfQuestObjectiveDefinition:
	var definition: GmgfQuestObjectiveDefinition = GmgfQuestObjectiveDefinition.new()
	definition.id = event
	definition.event_name = event
	definition.subject_id = subject
	return definition
