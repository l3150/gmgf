extends RefCounted

const FIRST: StringName = &"first"
const SECOND: StringName = &"second"
const ENERGY: StringName = &"energy"
const EFFECT: StringName = &"mark"
const SEED: int = 931


class Fixture extends RefCounted:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var constructions: int:
		get: return _construction_count[0]
	var configured: Error
	var result: GmgfStartResult
	var _construction_count: Array[int] = [0]

	func start(include_kit: bool, enable_kit: bool = true, include_time: bool = true) -> void:
		var profile: GmgfProfile = GmgfProfile.new()
		if include_kit:
			profile.modules.append(GmgfCardKitModule.manifest())
			profile.overrides = {GmgfCardKitModule.MODULE_ID: enable_kit}
		profile.modules.append(GmgfRandomModule.manifest())
		if include_time:
			profile.modules.append(GmgfTimeModule.manifest())
		var module_registry: GmgfServiceModuleRegistry = registry
		var count: Array[int] = _construction_count
		configured = host.configure(profile, {
			GmgfCardKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
				count[0] += 1
				return GmgfCardKitModule.new(context),
			GmgfRandomModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfRandomModule.new(module_registry, SEED),
			GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfTimeModule.new(module_registry),
		})
		result = host.start()

	func service(id: StringName) -> Object:
		return null if result.entry == null else result.entry.get_service(id)


static func run(check: Callable) -> void:
	_check_round(check)
	_check_retry_and_cleanup(check)
	_check_optional_loading(check)
	_check_missing_dependency(check)
	_check_seeded_shuffle(check)


static func _check_round(check: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	fixture.start(true)
	var kit: GmgfCardKit = fixture.service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit
	check.call(fixture.configured == OK and fixture.result.ok and kit != null and fixture.constructions == 1
		and fixture.result.started == [GmgfRandomModule.MODULE_ID, GmgfTimeModule.MODULE_ID, GmgfCardKitModule.MODULE_ID],
		"F043-A1 装载 CardKit configured=%d ok=%s started=%s constructions=%d published=%s"
		% [fixture.configured, fixture.result.ok, fixture.result.started, fixture.constructions, kit != null])
	if kit == null:
		fixture.host.stop()
		return
	var time: GmgfTimeService = fixture.service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	var strike: GmgfCardKitDefinition = _card(&"strike", 2.0)
	strike.ability.cooldown_seconds = 1.0
	strike.ability.costs = {ENERGY: 2}
	strike.ability.requires_target = true
	var reserve: GmgfCardKitDefinition = _card(&"reserve")
	var reply: GmgfCardKitDefinition = _card(&"reply")
	var decks: Dictionary[StringName, Array] = {FIRST: [reserve, strike], SECOND: [reply]}
	var status: Error = kit.start([FIRST, SECOND], {FIRST: [strike], SECOND: [null]})
	check.call(status == ERR_INVALID_PARAMETER and kit.round_number() == 0,
		"CardKit 拒绝无效牌组 status=%d round=%d" % [status, kit.round_number()])
	status = kit.start([FIRST, SECOND], decks)
	check.call(status == OK and kit.round_number() == 1 and kit.current_participant() == FIRST,
		"CardKit 对局启动 status=%d round=%d participant=%s" % [status, kit.round_number(), kit.current_participant()])
	var funding: Error = kit.set_balance(FIRST, ENERGY, 1)
	check.call(funding == OK and kit.balance(FIRST, ENERGY) == 1 and kit.balance(SECOND, ENERGY) == 0,
		"CardKit 各方余额独立 status=%d balances=%s" % [funding, [kit.balance(FIRST, ENERGY), kit.balance(SECOND, ENERGY)]])
	var card: GmgfCardInstance = kit.draw()
	var drawn_id: StringName = &"" if card == null else card.definition_id()
	check.call(drawn_id == &"strike" and kit.hand_cards(FIRST) == [card] and kit.hand_cards(SECOND).is_empty(),
		"F043-A1 抽牌 card=%s hands=%s" % [drawn_id, [kit.hand_cards(FIRST).size(), kit.hand_cards(SECOND).size()]])
	var impostor: GmgfAbilityResult = kit.play(GmgfCardInstance.new(drawn_id), SECOND)
	check.call(impostor.reason == &"card_not_in_hand", "CardKit 拒绝同 ID 的外部实例 reason=%s" % impostor.reason)
	var invalid: GmgfAbilityResult = kit.play(card, &"missing")
	check.call(invalid.reason == &"invalid_target" and kit.hand_cards(FIRST) == [card] and kit.balance(FIRST, ENERGY) == 1,
		"CardKit 拒绝非法目标 reason=%s hand=%d balance=%d" % [invalid.reason, kit.hand_cards(FIRST).size(), kit.balance(FIRST, ENERGY)])
	var poor: GmgfAbilityResult = kit.play(card, SECOND)
	check.call(poor.reason == &"insufficient_balance" and kit.discarded_cards(FIRST).is_empty(),
		"CardKit 拒绝余额不足 reason=%s discard=%d" % [poor.reason, kit.discarded_cards(FIRST).size()])
	kit.set_balance(FIRST, ENERGY, 3)
	strike.effect.duration_seconds = 0.0
	var bad_effect: GmgfAbilityResult = kit.play(card, SECOND)
	check.call(bad_effect.reason == &"invalid_card_effect" and kit.balance(FIRST, ENERGY) == 3
		and kit.hand_cards(FIRST) == [card],
		"CardKit 拒绝无效效果 reason=%s balance=%d hand=%d"
		% [bad_effect.reason, kit.balance(FIRST, ENERGY), kit.hand_cards(FIRST).size()])
	strike.effect.duration_seconds = 2.0
	var cast: GmgfAbilityResult = kit.play(card, SECOND)
	var balance: int = kit.balance(FIRST, ENERGY)
	var cooldown: float = kit.cooldown(FIRST, strike.ability.id)
	check.call(cast.status == OK and balance == 1 and is_equal_approx(cooldown, 1.0)
		and kit.hand_cards(FIRST).is_empty() and kit.discarded_cards(FIRST) == [card],
		"F043-A1 出牌 cast=%d balance=%d cooldown=%.1fs hand=%d discard=%d"
		% [cast.status, balance, cooldown, kit.hand_cards(FIRST).size(), kit.discarded_cards(FIRST).size()])
	var premature: Error = kit.end_turn()
	var blocked_draw: GmgfCardInstance = kit.draw()
	var before: int = kit.effect_stacks(SECOND, EFFECT, FIRST)
	check.call(premature == ERR_BUSY and blocked_draw == null and before == 0,
		"CardKit 结算前保留当前回合 end_turn=%d draw=%s stacks=%d" % [premature, blocked_draw, before])
	var resolved: Error = kit.resolve_play()
	var stacks: Array[int] = [kit.effect_stacks(FIRST, EFFECT, FIRST), kit.effect_stacks(SECOND, EFFECT, FIRST)]
	check.call(resolved == OK and stacks == [0, 1] and time.pending() == 1,
		"F043-A1 结算 resolve=%d source/target stacks=%s timers=%d" % [resolved, stacks, time.pending()])
	var duplicate: Error = kit.resolve_play()
	check.call(duplicate == ERR_DOES_NOT_EXIST and kit.effect_stacks(SECOND, EFFECT, FIRST) == 1,
		"CardKit 结算只提交一次 retry=%d stacks=%d" % [duplicate, kit.effect_stacks(SECOND, EFFECT, FIRST)])

	var first_end: Error = kit.end_turn()
	check.call(first_end == OK and kit.current_participant() == SECOND and kit.round_number() == 1,
		"CardKit 回合推进 status=%d participant=%s round=%d" % [first_end, kit.current_participant(), kit.round_number()])
	var second_card: GmgfCardInstance = kit.draw()
	var second_id: StringName = &"" if second_card == null else second_card.definition_id()
	var second_play: Error = kit.play(second_card).status
	check.call(second_id == &"reply" and second_play == OK and kit.discarded_cards(SECOND) == [second_card],
		"CardKit 下一方抽出自己的牌 card=%s play=%d discard=%d" % [second_id, second_play, kit.discarded_cards(SECOND).size()])
	var second_end: Error = kit.end_turn()
	check.call(second_end == OK and kit.round_number() == 2 and kit.current_participant() == FIRST,
		"F043-A1 完成第 1 轮 end_turn=%d round=%d participant=%s" % [second_end, kit.round_number(), kit.current_participant()])
	var advanced: Error = time.advance(2.0)
	check.call(advanced == OK and time.pending() == 0 and kit.effect_stacks(SECOND, EFFECT, FIRST) == 0,
		"CardKit 效果随游戏时间到期 advance=%d time=%.1fs timers=%d stacks=%d"
		% [advanced, time.game_time(), time.pending(), kit.effect_stacks(SECOND, EFFECT, FIRST)])

	var stopped: Array[GmgfDiagnostic] = fixture.host.stop()
	var after_stop: Object = fixture.service(GmgfCardKitModule.SERVICE_NAME)
	var closed_draw: GmgfCardInstance = kit.draw()
	check.call(stopped.is_empty() and after_stop == null and closed_draw == null and kit.round_number() == 0,
		"CardKit 停机撤销发布 errors=%d service=%s draw=%s round=%d"
		% [stopped.size(), after_stop, closed_draw, kit.round_number()])
	fixture.start(true)
	var next_session: Object = fixture.service(GmgfCardKitModule.SERVICE_NAME)
	check.call(next_session != null and next_session != kit and fixture.constructions == 2,
		"CardKit 重启使用新会话 published=%s reused=%s constructions=%d"
		% [next_session != null, next_session == kit, fixture.constructions])
	fixture.host.stop()


static func _check_retry_and_cleanup(check: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var time: GmgfTimeService = GmgfTimeService.new()
	var kit: GmgfCardKit = GmgfCardKit.new(random, time)
	var shorter: GmgfCardKitDefinition = _card(&"shorter", 1.0)
	var longer: GmgfCardKitDefinition = _card(&"longer", 2.0)
	longer.ability.costs = {ENERGY: 2}
	kit.start([FIRST], {FIRST: [longer, shorter]})
	kit.set_balance(FIRST, ENERGY, 5)
	var first_cast: Error = kit.play(kit.draw()).status
	var first_resolution: Error = kit.resolve_play()
	check.call(first_cast == OK and first_resolution == OK and kit.effect_stacks(FIRST, EFFECT, FIRST) == 1,
		"CardKit 无目标效果结算给出牌者 cast=%d resolve=%d stacks=%d"
		% [first_cast, first_resolution, kit.effect_stacks(FIRST, EFFECT, FIRST)])
	var second_cast: Error = kit.play(kit.draw()).status
	var failed: Error = kit.resolve_play()
	check.call(second_cast == OK and failed == ERR_ALREADY_IN_USE and kit.balance(FIRST, ENERGY) == 3 and time.pending() == 1,
		"CardKit 效果配置冲突可重试 cast=%d resolve=%d balance=%d timers=%d"
		% [second_cast, failed, kit.balance(FIRST, ENERGY), time.pending()])
	longer.effect.duration_seconds = 8.0
	time.advance(1.0)
	var retried: Error = kit.resolve_play()
	check.call(retried == OK and kit.balance(FIRST, ENERGY) == 3 and kit.discarded_cards(FIRST).size() == 2,
		"CardKit 重试不重复扣费 resolve=%d balance=%d discard=%d"
		% [retried, kit.balance(FIRST, ENERGY), kit.discarded_cards(FIRST).size()])
	time.advance(2.0)
	check.call(time.pending() == 0 and kit.effect_stacks(FIRST, EFFECT, FIRST) == 0,
		"CardKit 待结算配置按出牌时复制 time=%.1fs timers=%d stacks=%d"
		% [time.game_time(), time.pending(), kit.effect_stacks(FIRST, EFFECT, FIRST)])
	var card_ref: WeakRef = weakref(kit.discarded_cards(FIRST)[0])
	var own_timer: int = time.after(10.0, func() -> void: pass)
	check.call(own_timer > 0 and time.pending() == 1, "宿主独立计时器 handle=%d pending=%d" % [own_timer, time.pending()])
	var active_kit: GmgfCardKit = GmgfCardKit.new(random, time)
	active_kit.start([FIRST], {FIRST: [shorter, shorter]})
	active_kit.play(active_kit.draw())
	active_kit.resolve_play()
	active_kit.play(active_kit.draw())
	var before_cleanup: int = time.pending()
	active_kit.dispose()
	kit.dispose()
	var after_cleanup: Error = active_kit.resolve_play()
	check.call(before_cleanup == 2 and time.pending() == 1 and after_cleanup == ERR_UNAVAILABLE
		and card_ref.get_ref() == null and kit.discarded_cards(FIRST).is_empty(),
		"CardKit 清除引用及自有计时器 timers=%s resolve=%d card_alive=%s discard=%d"
		% [[before_cleanup, time.pending()], after_cleanup, card_ref.get_ref() != null, kit.discarded_cards(FIRST).size()])
	time.dispose()
	random.dispose()


static func _check_optional_loading(check: Callable) -> void:
	var samples: Array[Array] = []
	for mode: int in range(3):
		var fixture: Fixture = Fixture.new()
		fixture.start(mode != 0, mode == 2)
		var kit: Object = fixture.service(GmgfCardKitModule.SERVICE_NAME)
		var random: GmgfRandomService = fixture.service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
		var time: GmgfTimeService = fixture.service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
		var expected: Array[String] = [GmgfRandomModule.MODULE_ID, GmgfTimeModule.MODULE_ID]
		if mode == 2:
			expected.append(GmgfCardKitModule.MODULE_ID)
		check.call(fixture.result.ok and fixture.result.started == expected and random != null and time != null
			and (kit != null) == (mode == 2) and fixture.constructions == int(mode == 2),
			"F043-A2 装载对照 mode=%d ok=%s started=%s constructions=%d CardKit=%s"
			% [mode, fixture.result.ok, fixture.result.started, fixture.constructions, kit != null])
		if random != null and time != null:
			var advance: Error = time.advance(0.75)
			samples.append([random.next_int(1, 100), random.snapshot()["draws"], advance, time.game_time(), time.pending()])
		var stopped: Array[GmgfDiagnostic] = fixture.host.stop()
		check.call(stopped.is_empty() and fixture.registry.names().is_empty(),
			"CardKit 装载对照停机 mode=%d errors=%d registry=%s" % [mode, stopped.size(), fixture.registry.names()])
	check.call(samples.size() == 3 and samples[0] == samples[1] and samples[0] == samples[2]
		and samples[0][2] == OK and is_equal_approx(samples[0][3], 0.75),
		"F043-A2 核心及依赖行为一致 [roll,draws,advance,time,timers]=%s" % [samples])


static func _check_missing_dependency(check: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	fixture.start(true, true, false)
	var codes: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in fixture.result.errors:
		codes.append(diagnostic.code)
	check.call(not fixture.result.ok and codes == [GmgfDiagnostic.UNKNOWN_ID]
		and fixture.result.started.is_empty() and fixture.constructions == 0,
		"CardKit 缺少时钟时在预检拒绝 ok=%s errors=%s started=%s constructions=%d"
		% [fixture.result.ok, codes, fixture.result.started, fixture.constructions])
	fixture.host.stop()


static func _check_seeded_shuffle(check: Callable) -> void:
	var decks: Dictionary[StringName, Array] = {FIRST: [_card(&"a"), _card(&"b"), _card(&"c")]}
	var orders: Array[Array] = []
	for attempt: int in range(2):
		var fixture: Fixture = Fixture.new()
		fixture.start(true)
		var kit: GmgfCardKit = fixture.service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit
		if kit != null and kit.start([FIRST], decks) == OK and kit.shuffle_deck(FIRST) == OK:
			var drawn: Array[StringName] = []
			for index: int in range(decks[FIRST].size()):
				var card: GmgfCardInstance = kit.draw()
				if card != null:
					drawn.append(card.definition_id())
			orders.append(drawn)
		fixture.host.stop()
	check.call(orders.size() == 2 and orders[0] == orders[1] and orders[0].size() == 3,
		"CardKit 固定种子重放 seed=%d draws=%s" % [SEED, orders])


static func _card(id: StringName, effect_seconds: float = 0.0) -> GmgfCardKitDefinition:
	var definition: GmgfCardKitDefinition = GmgfCardKitDefinition.new()
	definition.id = id
	definition.ability = GmgfAbilityDefinition.new()
	definition.ability.id = id
	if effect_seconds > 0.0:
		definition.effect = GmgfEffectDefinition.new()
		definition.effect.id = EFFECT
		definition.effect.duration_seconds = effect_seconds
	return definition
