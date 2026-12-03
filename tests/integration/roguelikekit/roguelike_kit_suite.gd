extends RefCounted

const ARCHIVE: StringName = &"archive"
const GALLERY: StringName = &"gallery"
const VAULT: StringName = &"vault"
const EMBER: StringName = &"ember"
const ASH: StringName = &"ash"
const RELIC: StringName = &"relic"
const TOKEN: StringName = &"token"
const SEED: int = 931
const MAX_INT: int = 9223372036854775807


class Fixture extends RefCounted:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var constructions: Array[int] = [0]
	var configured: Error
	var result: GmgfStartResult

	func start(enabled: bool = true, include_random: bool = true) -> void:
		var profile: GmgfProfile = GmgfProfile.new()
		profile.modules.append(GmgfRoguelikeKitModule.manifest())
		profile.overrides = {GmgfRoguelikeKitModule.MODULE_ID: enabled}
		if include_random:
			profile.modules.append(GmgfRandomModule.manifest())
		var module_registry: GmgfServiceModuleRegistry = registry
		var count: Array[int] = constructions
		configured = host.configure(profile, {
			GmgfRoguelikeKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
				count[0] += 1
				return GmgfRoguelikeKitModule.new(context),
			GmgfRandomModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfRandomModule.new(module_registry, SEED),
		})
		result = host.start()

	func service(id: StringName) -> Object:
		return null if result.entry == null else result.entry.get_service(id)


static func run(check: Callable) -> void:
	_check_full_run(check)
	_check_replay(check)
	_check_failures_and_retry(check)
	_check_optional_loading(check)


static func _check_full_run(check: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	fixture.start()
	var kit: GmgfRoguelikeKit = fixture.service(GmgfRoguelikeKitModule.SERVICE_NAME) as GmgfRoguelikeKit
	var random: GmgfRandomService = fixture.service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	check.call(fixture.configured == OK and fixture.result.ok and kit != null and random != null
		and fixture.constructions == [1]
		and fixture.result.started == [GmgfRandomModule.MODULE_ID, GmgfRoguelikeKitModule.MODULE_ID],
		"F045-host-start config=%d ok=%s starts=%s constructions=%s kit=%s random=%s"
		% [fixture.configured, fixture.result.ok, fixture.result.started, fixture.constructions, kit != null, random != null])
	if kit == null or random == null:
		fixture.host.stop()
		return

	var wallet: GmgfWallet = _wallet(7)
	var rules: Dictionary[StringName, int] = {EMBER: 2, ASH: 1}
	var rooms: Dictionary[StringName, GmgfLootTableDefinition] = _rooms()
	var started: GmgfResult = kit.start(rooms, rules, 4, TOKEN)
	var route: Array[StringName] = kit.route()
	var first: StringName = kit.current_room()
	var entry_state: GmgfRoguelikeKit.State = kit.state()
	check.call(started.ok and started.value == route and route.size() == 3
		and first in route and entry_state == GmgfRoguelikeKit.State.IN_ROOM and kit.growth() == 0,
		"F045-enter start=%s route=%s entry=%s state=%d growth=%d"
		% [started.code, route, first, entry_state, kit.growth()])
	if not started.ok:
		fixture.host.stop()
		return
	started.value.clear()
	rules[EMBER] = 200
	for table: GmgfLootTableDefinition in rooms.values():
		table.entries[1].quantity = 200
	check.call(kit.route() == route and kit.current_room() == first,
		"F045-route-copy route=%s first=%s returned_route=%s" % [kit.route(), kit.current_room(), started.value])

	var early: GmgfResult = kit.settle(wallet)
	var bad_room: GmgfResult = kit.complete_room(&"missing")
	var repeat_start: GmgfResult = kit.start(rooms, rules, 4, TOKEN)
	check.call(early.code == GmgfRoguelikeKit.INVALID_STATE and bad_room.code == GmgfRoguelikeKit.WRONG_ROOM
		and repeat_start.code == GmgfRoguelikeKit.INVALID_STATE and kit.current_room() == first and wallet.balance(TOKEN) == 7,
		"F045-early-actions settle=%s room=%s start=%s current=%s balance=%d"
		% [early.code, bad_room.code, repeat_start.code, kit.current_room(), wallet.balance(TOKEN)])

	var visited: Array[StringName] = []
	var rewards: Array[Dictionary] = []
	var growth_steps: Array[int] = []
	var draw_counts: Array[int] = []
	var quantity_by_room: Dictionary[StringName, int] = {ARCHIVE: 2, GALLERY: 3, VAULT: 4}
	for room_id: StringName in route:
		visited.append(kit.current_room())
		var offered: GmgfResult = kit.complete_room(room_id)
		var draws: int = random.draws()
		var repeated: GmgfResult = kit.complete_room(room_id)
		var bad_index: GmgfResult = kit.choose_reward(room_id, 3)
		var other_room: GmgfResult = kit.choose_reward(&"missing", 1)
		var after_rejections: int = random.draws()
		var offered_quantity: int = 0
		var offer_count: int = 0
		if offered.ok:
			offer_count = offered.value.size()
			if offer_count > 1:
				offered_quantity = offered.value[1]["quantity"]
				offered.value[1]["quantity"] = 999
		check.call(offered.ok and offer_count == 3 and offered_quantity == quantity_by_room[room_id]
			and repeated.code == GmgfRoguelikeKit.INVALID_STATE and bad_index.code == GmgfResult.OUT_OF_RANGE
			and other_room.code == GmgfRoguelikeKit.WRONG_ROOM and draws == after_rejections
			and kit.state() == GmgfRoguelikeKit.State.CHOOSING_REWARD and kit.current_room() == room_id,
			"F045-offer room=%s offers=%d original_quantity=%d repeat=%s bad_index=%s wrong_room=%s draws=%s state=%d current=%s"
			% [room_id, offer_count, offered_quantity, repeated.code, bad_index.code, other_room.code,
				[draws, after_rejections], kit.state(), kit.current_room()])
		var chosen: GmgfResult = kit.choose_reward(room_id, 1)
		var expected: Dictionary = {"item_id": EMBER, "quantity": quantity_by_room[room_id]}
		check.call(chosen.ok and chosen.value == expected,
			"F045-choice room=%s code=%s chosen=%s" % [room_id, chosen.code, chosen.value])
		if chosen.ok:
			rewards.append(chosen.value)
		growth_steps.append(kit.growth())
		draw_counts.append(draws)

	var balance_before: int = wallet.balance(TOKEN)
	var growth_before: int = kit.growth()
	var ready: GmgfRoguelikeKit.State = kit.state()
	var final_room: StringName = kit.current_room()
	var settled: GmgfResult = kit.settle(wallet)
	var balance_after: int = wallet.balance(TOKEN)
	var unique_rooms: Array[StringName] = visited.duplicate()
	unique_rooms.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	check.call(entry_state == GmgfRoguelikeKit.State.IN_ROOM and visited == route
		and unique_rooms == [ARCHIVE, GALLERY, VAULT] and rewards.size() == 3
		and ready == GmgfRoguelikeKit.State.READY_TO_SETTLE and final_room == &""
		and settled.ok and kit.state() == GmgfRoguelikeKit.State.SETTLED,
		"F045-A1-full-run first=%s route=%s visited=%s rewards=%s ready=%d settle=%s final_state=%d draws=%s"
		% [first, route, visited, rewards, ready, settled.code, kit.state(), draw_counts])
	check.call(growth_before == 18 and balance_before == 7 and settled.value == 4 and balance_after == 11
		and kit.growth() == 0 and kit.route().is_empty(),
		"F045-A2-growth-conversion growth_steps=%s growth_before=%d rate=4 credited=%s wallet=%s growth_after=%d route_after=%s"
		% [growth_steps, growth_before, settled.value, [balance_before, balance_after], kit.growth(), kit.route()])
	var repeated_settlement: GmgfResult = kit.settle(wallet)
	check.call(repeated_settlement.code == GmgfRoguelikeKit.INVALID_STATE and wallet.balance(TOKEN) == balance_after,
		"F045-settle-once code=%s balance=%d" % [repeated_settlement.code, wallet.balance(TOKEN)])

	var restarted: GmgfResult = kit.start({ARCHIVE: _rooms()[ARCHIVE]}, {EMBER: 2}, 4, TOKEN)
	var pending: GmgfResult = kit.complete_room(ARCHIVE)
	check.call(restarted.ok and pending.ok and kit.growth() == 0 and kit.state() == GmgfRoguelikeKit.State.CHOOSING_REWARD,
		"F045-next-run start=%s room=%s growth=%d state=%d" % [restarted.code, pending.code, kit.growth(), kit.state()])
	var errors: Array[GmgfDiagnostic] = fixture.host.stop()
	var random_ref: WeakRef = weakref(random)
	random = null
	var late: GmgfResult = kit.choose_reward(ARCHIVE, 1)
	check.call(errors.is_empty() and fixture.registry.names().is_empty()
		and fixture.service(GmgfRoguelikeKitModule.SERVICE_NAME) == null and random_ref.get_ref() == null
		and late.code == GmgfRoguelikeKit.DISPOSED and kit.state() == GmgfRoguelikeKit.State.DISPOSED
		and kit.route().is_empty() and kit.current_room().is_empty() and kit.growth() == 0 and wallet.balance(TOKEN) == 11,
		"F045-stop errors=%d registry=%s published=%s random_alive=%s code=%s state=%d route=%s room='%s' growth=%d wallet=%d"
		% [errors.size(), fixture.registry.names(), fixture.service(GmgfRoguelikeKitModule.SERVICE_NAME) != null,
			random_ref.get_ref() != null, late.code, kit.state(), kit.route(), kit.current_room(), kit.growth(), wallet.balance(TOKEN)])
	var kit_ref: WeakRef = weakref(kit)
	kit = null
	check.call(kit_ref.get_ref() == null, "F045-kit-release alive=%s" % (kit_ref.get_ref() != null))


static func _check_replay(check: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var initial: Dictionary = random.snapshot()
	var first: Dictionary = _trace(random, _rooms())
	var restored: Error = random.restore(initial)
	var rooms: Dictionary[StringName, GmgfLootTableDefinition] = _rooms()
	var reversed: Dictionary[StringName, GmgfLootTableDefinition] = {
		VAULT: rooms[VAULT], GALLERY: rooms[GALLERY], ARCHIVE: rooms[ARCHIVE],
	}
	var replay: Dictionary = _trace(random, reversed)
	check.call(restored == OK and not first.is_empty() and first == replay,
		"F045-replay restore=%d first=%s replay=%s" % [restored, first, replay])
	var routes: Array[Array] = []
	var successful_runs: int = 0
	for seed_value: int in range(8):
		var trace: Dictionary = _trace(GmgfRandomService.new(seed_value), rooms)
		if not trace.is_empty():
			successful_runs += 1
			var route: Array = trace["route"]
			if route not in routes:
				routes.append(route)
	check.call(successful_runs == 8 and routes.size() > 1,
		"F045-seed-changes-map successful_runs=%d route_variants=%s" % [successful_runs, routes])


static func _check_failures_and_retry(check: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var kit: GmgfRoguelikeKit = GmgfRoguelikeKit.new(random)
	var empty_start: GmgfResult = kit.start({}, {}, 1, TOKEN)
	var bad_rate: GmgfResult = kit.start(_rooms(), {}, 0, TOKEN)
	var bad_table: GmgfResult = kit.start({ARCHIVE: null}, {}, 1, TOKEN)
	var overflowing_item: GmgfResult = kit.start(_rooms(), {EMBER: MAX_INT}, 1, TOKEN)
	var overflowing_run: GmgfResult = kit.start(_rooms(), {EMBER: 1500000000000000000}, 1, TOKEN)
	check.call(empty_start.code == GmgfResult.MISSING_FIELD and bad_rate.code == GmgfResult.OUT_OF_RANGE
		and bad_table.code == GmgfRoguelikeKit.INVALID_REWARDS and overflowing_item.code == GmgfResult.OUT_OF_RANGE
		and overflowing_run.code == GmgfResult.OUT_OF_RANGE and random.draws() == 0 and kit.state() == GmgfRoguelikeKit.State.IDLE,
		"F045-config-atomic errors=%s draws=%d state=%d"
		% [[empty_start.code, bad_rate.code, bad_table.code, overflowing_item.code, overflowing_run.code], random.draws(), kit.state()])

	var wallet: GmgfWallet = _wallet(MAX_INT)
	var started: GmgfResult = kit.start({ARCHIVE: _table(2)}, {EMBER: 3}, 2, TOKEN)
	var offered: GmgfResult = kit.complete_room(ARCHIVE)
	var chosen: GmgfResult = kit.choose_reward(ARCHIVE, 1)
	var missing_wallet: GmgfResult = kit.settle(null)
	var full_wallet: GmgfResult = kit.settle(wallet)
	check.call(started.ok and offered.ok and chosen.ok and missing_wallet.code == GmgfResult.MISSING_FIELD
		and full_wallet.code == GmgfResult.OUT_OF_RANGE and wallet.balance(TOKEN) == MAX_INT
		and kit.growth() == 6 and kit.state() == GmgfRoguelikeKit.State.READY_TO_SETTLE,
		"F045-wallet-atomic start=%s offer=%s choose=%s no_wallet=%s full=%s balance=%d growth=%d state=%d"
		% [started.code, offered.code, chosen.code, missing_wallet.code, full_wallet.code,
			wallet.balance(TOKEN), kit.growth(), kit.state()])
	var paid: GmgfResult = wallet.pay({TOKEN: 5})
	var retried: GmgfResult = kit.settle(wallet)
	check.call(paid.ok and retried.ok and retried.value == 3 and wallet.balance(TOKEN) == MAX_INT - 2
		and kit.state() == GmgfRoguelikeKit.State.SETTLED,
		"F045-wallet-retry paid=%s settle=%s credited=%s balance=%d state=%d"
		% [paid.code, retried.code, retried.value, wallet.balance(TOKEN), kit.state()])

	var empty_room: GmgfLootTableDefinition = GmgfLootTableDefinition.new()
	var empty_run: GmgfResult = kit.start({VAULT: empty_room}, {}, 2, TOKEN)
	var draws_before: int = random.draws()
	var empty_offer: GmgfResult = kit.complete_room(VAULT)
	var direct_state: GmgfRoguelikeKit.State = kit.state()
	var zero: GmgfResult = kit.settle(wallet)
	check.call(empty_run.ok and empty_offer.ok and empty_offer.value == [] and random.draws() == draws_before
		and direct_state == GmgfRoguelikeKit.State.READY_TO_SETTLE and zero.ok and zero.value == 0
		and wallet.balance(TOKEN) == MAX_INT - 2,
		"F045-empty-reward start=%s offers=%s draws=%s state=%d settlement=%s credited=%s balance=%d"
		% [empty_run.code, empty_offer.value, [draws_before, random.draws()], direct_state, zero.code,
			zero.value, wallet.balance(TOKEN)])
	kit.dispose()
	kit.dispose()
	var late: GmgfResult = kit.start(_rooms(), {}, 2, TOKEN)
	check.call(late.code == GmgfRoguelikeKit.DISPOSED and not random.snapshot().is_empty(),
		"F045-dispose-idempotent code=%s random_alive=%s" % [late.code, not random.snapshot().is_empty()])


static func _check_optional_loading(check: Callable) -> void:
	var disabled: Fixture = Fixture.new()
	disabled.start(false)
	var random: GmgfRandomService = disabled.service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	var random_draw: int = -1 if random == null else random.next_int(1, 100)
	var expected: int = GmgfRandomService.new(SEED).next_int(1, 100)
	var published: Object = disabled.service(GmgfRoguelikeKitModule.SERVICE_NAME)
	check.call(disabled.result.ok and disabled.result.started == [GmgfRandomModule.MODULE_ID]
		and published == null and disabled.constructions == [0] and random_draw == expected,
		"F045-disabled ok=%s started=%s published=%s constructions=%s draws=%s"
		% [disabled.result.ok, disabled.result.started, published, disabled.constructions, [random_draw, expected]])
	disabled.host.stop()
	var missing: Fixture = Fixture.new()
	missing.start(true, false)
	var codes: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in missing.result.errors:
		codes.append(diagnostic.code)
	check.call(not missing.result.ok and missing.result.entry == null and missing.result.started.is_empty()
		and missing.constructions == [0] and codes == [GmgfDiagnostic.UNKNOWN_ID],
		"F045-missing-random ok=%s entry=%s started=%s constructions=%s errors=%s"
		% [missing.result.ok, missing.result.entry, missing.result.started, missing.constructions, codes])
	missing.host.stop()


static func _trace(
	random: GmgfRandomService, rooms: Dictionary[StringName, GmgfLootTableDefinition]
) -> Dictionary:
	var kit: GmgfRoguelikeKit = GmgfRoguelikeKit.new(random)
	if not kit.start(rooms, {}, 1, TOKEN).ok:
		return {}
	var route: Array[StringName] = kit.route()
	var choices: Array[Array] = []
	for room_id: StringName in route:
		var offered: GmgfResult = kit.complete_room(room_id)
		if not offered.ok or not kit.choose_reward(room_id, 0).ok:
			return {}
		choices.append(offered.value)
	kit.dispose()
	return {"route": route, "offers": choices, "draws": random.draws()}


static func _rooms() -> Dictionary[StringName, GmgfLootTableDefinition]:
	return {ARCHIVE: _table(2), GALLERY: _table(3), VAULT: _table(4)}


static func _table(ember_quantity: int) -> GmgfLootTableDefinition:
	var table: GmgfLootTableDefinition = GmgfLootTableDefinition.new()
	table.entries = [_reward(ASH, 1, true), _reward(EMBER, ember_quantity, true),
		_reward(RELIC, 1, false), _reward(RELIC, 2, false)]
	return table


static func _reward(id: StringName, quantity: int, guaranteed: bool) -> GmgfLootEntry:
	var item: GmgfItemDefinition = GmgfItemDefinition.new()
	item.id = id
	var entry: GmgfLootEntry = GmgfLootEntry.new()
	entry.item = item
	entry.quantity = quantity
	entry.guaranteed = guaranteed
	return entry


static func _wallet(balance: int) -> GmgfWallet:
	var definition: GmgfCurrencyDefinition = GmgfCurrencyDefinition.new()
	definition.id = TOKEN
	var wallet: GmgfWallet = GmgfWallet.new()
	wallet.declare(definition)
	wallet.credit(TOKEN, balance)
	return wallet
