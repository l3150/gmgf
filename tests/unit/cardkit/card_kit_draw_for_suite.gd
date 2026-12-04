extends RefCounted

const FIRST: StringName = &"first"
const SECOND: StringName = &"second"
const UNKNOWN: StringName = &"unknown"
const SEED: int = 931
const OPENING_SIZE: int = 5


static func run(check: Callable) -> void:
	_check_order_and_isolation(check)
	_check_unavailable_draws(check)
	_check_empty_policy(check)
	_check_current_draw(check)
	var first_deal: Array = _deal_opening(check, 1)
	var second_deal: Array = _deal_opening(check, 2)
	check.call(first_deal.size() == 2 and first_deal == second_deal,
		"F051-A7-seeded-replay seed=%d deal1=%s deal2=%s" % [SEED, first_deal, second_deal])


static func _check_order_and_isolation(check: Callable) -> void:
	var kit: GmgfCardKit = GmgfCardKit.new(GmgfRandomService.new(SEED), GmgfTimeService.new())
	var status: Error = kit.start([FIRST, SECOND], {
		FIRST: [_card(&"first_bottom"), _card(&"first_middle"), _card(&"first_top")],
		SECOND: [_card(&"second_bottom"), _card(&"second_top")],
	})
	var first_top: GmgfCardInstance = kit.draw_for(FIRST)
	var first_hand: Array[GmgfCardInstance] = kit.hand_cards(FIRST)
	var second_top: GmgfCardInstance = kit.draw_for(SECOND)
	check.call(status == OK and _id(first_top) == &"first_top" and first_hand == [first_top],
		"F051-A1-top-to-hand start=%d card=%s hand=%s" % [status, _id(first_top), _ids(first_hand)])
	check.call(_id(second_top) == &"second_top" and kit.hand_cards(SECOND) == [second_top],
		"F051-A1-other-deck-top card=%s second_hand=%s" % [_id(second_top), _ids(kit.hand_cards(SECOND))])
	check.call(kit.hand_cards(FIRST) == first_hand,
		"F051-A1-other-hand-unchanged before=%s after=%s" % [_ids(first_hand), _ids(kit.hand_cards(FIRST))])

	var second_hand: Array[GmgfCardInstance] = kit.hand_cards(SECOND)
	var missing: GmgfCardInstance = kit.draw_for(UNKNOWN)
	check.call(missing == null, "F051-A2-unknown-returns-null id=%s result=%s" % [UNKNOWN, missing])
	check.call(kit.hand_cards(FIRST) == first_hand and kit.hand_cards(SECOND) == second_hand,
		"F051-A2-unknown-hands-unchanged before=%s after=%s"
		% [[_ids(first_hand), _ids(second_hand)], [_ids(kit.hand_cards(FIRST)), _ids(kit.hand_cards(SECOND))]])
	var second_bottom: GmgfCardInstance = kit.draw_for(SECOND)
	check.call(_id(second_bottom) == &"second_bottom",
		"F051-A2-unknown-deck-unchanged second_next=%s" % _id(second_bottom))

	var middle: GmgfCardInstance = kit.draw_for(FIRST)
	var bottom: GmgfCardInstance = kit.draw_for(FIRST)
	var drawn: Array[StringName] = [_id(first_top), _id(middle), _id(bottom)]
	check.call(drawn == [&"first_top", &"first_middle", &"first_bottom"],
		"F051-A5-top-first-order draws=%s" % [drawn])
	check.call(kit.hand_cards(FIRST) == [first_top, middle, bottom],
		"F051-A5-hand-order hand=%s" % [_ids(kit.hand_cards(FIRST))])
	kit.dispose()


static func _check_unavailable_draws(check: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var time: GmgfTimeService = GmgfTimeService.new()
	var kit: GmgfCardKit = GmgfCardKit.new(random, time)
	var random_before: Dictionary = random.snapshot()
	var before_start: Dictionary = _match_state(kit, time)
	var unstarted: GmgfCardInstance = kit.draw_for(FIRST)
	var after_unstarted: Dictionary = _match_state(kit, time)
	check.call(unstarted == null and before_start == after_unstarted and random.snapshot() == random_before,
		"F051-A3-unstarted result=%s before=%s after=%s random_draws=%d"
		% [unstarted, before_start, after_unstarted, random.draws()])

	var effect_card: GmgfCardKitDefinition = _card(&"effect")
	effect_card.effect = GmgfEffectDefinition.new()
	effect_card.effect.id = &"mark"
	effect_card.effect.duration_seconds = 2.0
	var status: Error = kit.start([FIRST, SECOND], {
		FIRST: [_card(&"first_reserve"), effect_card], SECOND: [_card(&"second_reserve")],
	})
	var cast: GmgfAbilityResult = kit.play(kit.draw(), SECOND)
	check.call(status == OK and cast.status == OK,
		"F051-A3-stage-effect start=%d play=%d discard=%s" % [status, cast.status, _ids(kit.discarded_cards(FIRST))])
	var before_pending: Dictionary = _match_state(kit, time)
	var blocked_first: GmgfCardInstance = kit.draw_for(FIRST)
	var blocked_second: GmgfCardInstance = kit.draw_for(SECOND)
	var after_pending: Dictionary = _match_state(kit, time)
	check.call(blocked_first == null and blocked_second == null,
		"F051-A3-pending-returns-null first=%s second=%s" % [blocked_first, blocked_second])
	check.call(before_pending == after_pending and random.snapshot() == random_before,
		"F051-A3-pending-state-unchanged before=%s after=%s random_draws=%d"
		% [before_pending, after_pending, random.draws()])
	var resolved: Error = kit.resolve_play()
	var stacks: int = kit.effect_stacks(SECOND, &"mark", FIRST)
	check.call(resolved == OK and stacks == 1 and time.pending() == 1,
		"F051-A3-effect-still-resolves resolve=%d stacks=%d timers=%d" % [resolved, stacks, time.pending()])
	var resumed: Array[StringName] = [_id(kit.draw_for(FIRST)), _id(kit.draw_for(SECOND))]
	check.call(resumed == [&"first_reserve", &"second_reserve"],
		"F051-A3-decks-intact-after-resolution draws=%s" % [resumed])

	kit.dispose()
	var before_disposed: Dictionary = _match_state(kit, time)
	var disposed: GmgfCardInstance = kit.draw_for(FIRST)
	var after_disposed: Dictionary = _match_state(kit, time)
	check.call(disposed == null and before_disposed == after_disposed and random.snapshot() == random_before,
		"F051-A3-disposed result=%s before=%s after=%s random_draws=%d"
		% [disposed, before_disposed, after_disposed, random.draws()])


static func _check_empty_policy(check: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var kit: GmgfCardKit = GmgfCardKit.new(random, GmgfTimeService.new())
	var status: Error = kit.start([FIRST, SECOND], {FIRST: [_card(&"only")], SECOND: []})
	var initial_empty: GmgfCardInstance = kit.draw_for(SECOND)
	check.call(status == OK and initial_empty == null and kit.hand_cards(SECOND).is_empty(),
		"F051-A4-initially-empty start=%d result=%s hand=%s" % [status, initial_empty, _ids(kit.hand_cards(SECOND))])

	var card: GmgfCardInstance = kit.draw()
	var played: GmgfAbilityResult = kit.play(card)
	var before_empty: Dictionary = random.snapshot()
	var targeted: GmgfCardInstance = kit.draw_for(FIRST)
	var current: GmgfCardInstance = kit.draw()
	check.call(played.status == OK and _id(card) == &"only" and targeted == null and current == null,
		"F051-A4-depleted-matches-draw play=%d discarded_card=%s draw_for=%s draw=%s"
		% [played.status, _id(card), targeted, current])
	var discard: Array[GmgfCardInstance] = kit.discarded_cards(FIRST)
	check.call(kit.hand_cards(FIRST).is_empty() and discard == [card] and random.snapshot() == before_empty,
		"F051-A4-no-discard-reshuffle hand=%s discard=%s random_draws=%d"
		% [_ids(kit.hand_cards(FIRST)), _ids(discard), random.draws()])
	kit.dispose()


static func _check_current_draw(check: Callable) -> void:
	var decks: Dictionary[StringName, Array] = {FIRST: [_card(&"first")], SECOND: [_card(&"second")]}
	var legacy: GmgfCardKit = GmgfCardKit.new(GmgfRandomService.new(SEED), GmgfTimeService.new())
	var explicit: GmgfCardKit = GmgfCardKit.new(GmgfRandomService.new(SEED), GmgfTimeService.new())
	var starts: Array[int] = [legacy.start([FIRST, SECOND], decks), explicit.start([FIRST, SECOND], decks)]
	var first_cards: Array[StringName] = [_id(legacy.draw()), _id(explicit.draw_for(explicit.current_participant()))]
	var legacy_hands: Array = _hand_ids(legacy)
	var explicit_hands: Array = _hand_ids(explicit)
	check.call(starts == [OK, OK] and first_cards == [&"first", &"first"]
		and legacy_hands == [[&"first"], []] and legacy_hands == explicit_hands,
		"F051-A6-current-first start=%s cards=%s draw_hands=%s draw_for_hands=%s"
		% [starts, first_cards, legacy_hands, explicit_hands])

	var advances: Array[int] = [legacy.end_turn(), explicit.end_turn()]
	var active: Array[StringName] = [legacy.current_participant(), explicit.current_participant()]
	var second_cards: Array[StringName] = [_id(legacy.draw()), _id(explicit.draw_for(explicit.current_participant()))]
	legacy_hands = _hand_ids(legacy)
	explicit_hands = _hand_ids(explicit)
	check.call(advances == [OK, OK] and active == [SECOND, SECOND] and second_cards == [&"second", &"second"]
		and legacy_hands == [[&"first"], [&"second"]] and legacy_hands == explicit_hands,
		"F051-A6-current-second end_turn=%s current=%s cards=%s draw_hands=%s draw_for_hands=%s"
		% [advances, active, second_cards, legacy_hands, explicit_hands])
	legacy.dispose()
	explicit.dispose()


static func _deal_opening(check: Callable, attempt: int) -> Array:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var profile: GmgfProfile = GmgfProfile.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	profile.modules.append(GmgfCardKitModule.manifest())
	profile.modules.append(GmgfRandomModule.manifest())
	profile.modules.append(GmgfTimeModule.manifest())
	var configured: Error = host.configure(profile, {
		GmgfCardKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfCardKitModule.new(context),
		GmgfRandomModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfRandomModule.new(registry, SEED),
		GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfTimeModule.new(registry),
	})
	var result: GmgfStartResult = host.start()
	var kit: GmgfCardKit = null
	if result.entry != null:
		kit = result.entry.get_service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit
	check.call(configured == OK and result.ok and kit != null,
		"F051-A7-host-start attempt=%d configure=%d ok=%s published=%s" % [attempt, configured, result.ok, kit != null])
	if kit == null:
		host.stop()
		return []

	var decks: Dictionary[StringName, Array] = {FIRST: [], SECOND: []}
	for id: StringName in [FIRST, SECOND]:
		for index: int in range(8):
			decks[id].append(_card(StringName("%s_%d" % [id, index])))
	var status: Error = kit.start([FIRST, SECOND], decks)
	var shuffles: Array[int] = [kit.shuffle_deck(FIRST), kit.shuffle_deck(SECOND)]
	check.call(status == OK and shuffles == [OK, OK],
		"F051-A7-shuffle-decks attempt=%d start=%d shuffles=%s" % [attempt, status, shuffles])

	var before: Array = [kit.round_number(), kit.current_participant()]
	var cards: Array[Array] = [[], []]
	for index: int in range(OPENING_SIZE):
		cards[0].append(kit.draw_for(FIRST))
		cards[1].append(kit.draw_for(SECOND))
	var hands: Array = _hand_ids(kit)
	var counts: Array[int] = [hands[0].size(), hands[1].size()]
	var after: Array = [kit.round_number(), kit.current_participant()]
	check.call(cards[0] == kit.hand_cards(FIRST) and cards[1] == kit.hand_cards(SECOND)
		and counts == [OPENING_SIZE, OPENING_SIZE],
		"F051-A7-five-per-participant attempt=%d counts=%s hands=%s" % [attempt, counts, hands])
	check.call(before == [1, FIRST] and after == before and counts == [OPENING_SIZE, OPENING_SIZE],
		"F051-A8-deal-without-turn-advance attempt=%d round/current before=%s after=%s hand_counts=%s"
		% [attempt, before, after, counts])
	host.stop()
	return hands


static func _match_state(kit: GmgfCardKit, time: GmgfTimeService) -> Dictionary:
	return {
		"round": kit.round_number(), "current": kit.current_participant(),
		"hands": _hand_ids(kit),
		"discards": [_ids(kit.discarded_cards(FIRST)), _ids(kit.discarded_cards(SECOND))],
		"stacks": kit.effect_stacks(SECOND, &"mark", FIRST), "timers": time.pending(),
	}


static func _hand_ids(kit: GmgfCardKit) -> Array:
	return [_ids(kit.hand_cards(FIRST)), _ids(kit.hand_cards(SECOND))]


static func _ids(cards: Array[GmgfCardInstance]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for card: GmgfCardInstance in cards:
		ids.append(_id(card))
	return ids


static func _id(card: GmgfCardInstance) -> StringName:
	return &"" if card == null else card.definition_id()


static func _card(id: StringName) -> GmgfCardKitDefinition:
	var definition: GmgfCardKitDefinition = GmgfCardKitDefinition.new()
	definition.id = id
	definition.ability = GmgfAbilityDefinition.new()
	definition.ability.id = id
	return definition
