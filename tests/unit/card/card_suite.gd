extends RefCounted

const Policy = GmgfCardPiles.EmptyPolicy


static func run(record: Callable) -> void:
	_check_draw_and_discard(record)
	_check_empty_policies(record)
	_check_shuffle(record)
	_check_configuration(record)
	_check_lifecycle(record)
	_check_engine_boundary(record)


static func _check_draw_and_discard(record: Callable) -> void:
	var piles: GmgfCardPiles = GmgfCardPiles.new()
	var repeated: GmgfCardDefinition = _definition(&"shared")
	var input: Array[GmgfCardDefinition] = [repeated, _definition(&"middle"), repeated]
	_expect(record, "配置接受同定义的多张卡", piles.configure(input, GmgfRandomService.new()), OK)
	var original: Array[GmgfCardInstance] = piles.deck_cards()
	var size_before: int = piles.deck_size()
	var top: GmgfCardInstance = piles.draw()
	_expect(record, "F029-A1 从顶部抽牌且牌库少一张",
		[size_before, piles.deck_size(), _id(top), top == original.back(), _ids(piles.deck_cards())],
		[3, 2, &"shared", true, [&"shared", &"middle"]])
	_expect(record, "抽到的卡原样追加到手牌", [_ids(piles.hand_cards()), piles.hand_cards().has(top)],
		[[&"shared"], true])
	var middle: GmgfCardInstance = piles.draw()
	var bottom: GmgfCardInstance = piles.draw()
	_expect(record, "连续抽牌保持从顶部向下的顺序",
		[_id(middle), _id(bottom), piles.deck_size()], [&"middle", &"shared", 0])
	_expect(record, "同定义卡身份各自独立", [_id(top) == _id(bottom), top == bottom], [true, false])
	_expect(record, "弃置指定实例，保留同定义的另一张卡和手牌顺序",
		[piles.discard(top), _ids(piles.hand_cards()), piles.hand_cards().has(bottom),
			_ids(piles.discarded_cards()), piles.discarded_cards().has(top)],
		[OK, [&"middle", &"shared"], true, [&"shared"], true])
	_expect(record, "拒绝重复弃置、空牌及同 ID 的外部卡",
		[piles.discard(top), piles.discard(null), piles.discard(GmgfCardInstance.new(&"shared")),
			piles.hand_cards().size(), piles.discarded_cards().size()],
		[ERR_DOES_NOT_EXIST, ERR_DOES_NOT_EXIST, ERR_DOES_NOT_EXIST, 2, 1])


static func _check_empty_policies(record: Callable) -> void:
	var failed: GmgfCardPiles = GmgfCardPiles.new()
	var failed_random: GmgfRandomService = GmgfRandomService.new(7)
	failed.configure(_definitions([&"kept"]), failed_random)
	failed.discard(failed.draw())
	_expect(record, "F029-A2 默认失败策略返回空且保留弃牌",
		[failed.draw(), failed.deck_size(), failed.hand_cards().size(), _ids(failed.discarded_cards()),
			failed_random.draws()], [null, 0, 0, [&"kept"], 0])

	var recycled: GmgfCardPiles = GmgfCardPiles.new()
	var recycled_random: GmgfRandomService = GmgfRandomService.new(7)
	recycled.configure(_definitions([&"a", &"b", &"kept"]), recycled_random, Policy.RESHUFFLE_DISCARD)
	var kept: GmgfCardInstance = recycled.draw()
	var b: GmgfCardInstance = recycled.draw()
	var a: GmgfCardInstance = recycled.draw()
	_expect(record, "弃牌按弃置先后进入弃牌堆",
		[recycled.discard(b), recycled.discard(a), _ids(recycled.discarded_cards())], [OK, OK, [&"b", &"a"]])
	var missed: GmgfCardInstance = recycled.draw()
	var replenished: Array[GmgfCardInstance] = recycled.deck_cards()
	_expect(record, "F029-A2 回洗策略本次返回空并将两张弃牌补入牌库",
		[missed, recycled.deck_size(), recycled.discarded_cards().size(), _ids(recycled.hand_cards()),
			recycled_random.replay_log().size()], [null, 2, 0, [&"kept"], 1])
	_expect(record, "回洗保留原卡身份，下一次才抽回洗后的顶部",
		[replenished.has(a), replenished.has(b), recycled.draw() == replenished.back(),
			recycled.deck_size(), recycled.hand_cards().front() == kept], [true, true, true, 1, true])

	var empty: GmgfCardPiles = GmgfCardPiles.new()
	var empty_random: GmgfRandomService = GmgfRandomService.new(7)
	empty.configure([], empty_random, Policy.RESHUFFLE_DISCARD)
	_expect(record, "空牌库且无弃牌时可重复返回空",
		[empty.draw(), empty.draw(), empty.deck_size(), empty_random.draws()], [null, null, 0, 0])


static func _check_shuffle(record: Callable) -> void:
	var first: GmgfCardPiles = GmgfCardPiles.new()
	var second: GmgfCardPiles = GmgfCardPiles.new()
	var first_random: GmgfRandomService = GmgfRandomService.new(314159)
	var second_random: GmgfRandomService = GmgfRandomService.new(314159)
	var definitions: Array[GmgfCardDefinition] = _definitions([&"a", &"b", &"c", &"d", &"e", &"f", &"g", &"h"])
	first.configure(definitions, first_random)
	second.configure(definitions, second_random)
	var initial: Array[StringName] = _ids(first.deck_cards())
	var random_snapshot: Dictionary = first_random.snapshot()
	_expect(record, "两次洗牌调用成功", [first.shuffle(), second.shuffle()], [OK, OK])
	var first_order: Array[StringName] = _ids(first.deck_cards())
	var second_order: Array[StringName] = _ids(second.deck_cards())
	record.call(first_order == second_order,
		"F029-A3 同种子 314159 洗牌后完整牌序一致 实测第一组=%s，第二组=%s"
		% [str(first_order), str(second_order)])
	record.call(first_order != initial, "固定夹具洗牌发生重排 实测=%s，原序=%s" % [str(first_order), str(initial)])
	var sorted: Array[StringName] = first_order.duplicate()
	sorted.sort()
	initial.sort()
	_expect(record, "洗牌保全卡牌集合", sorted, initial)
	_expect(record, "洗牌使用可重放的注入随机流",
		[first_random.replay_log(), first_random.replay_log().size()], [second_random.replay_log(), 7])
	var replay: GmgfCardPiles = GmgfCardPiles.new()
	replay.configure(definitions, first_random)
	_expect(record, "恢复随机快照后可重放完整洗牌",
		[first_random.restore(random_snapshot), replay.shuffle(), _ids(replay.deck_cards())], [OK, OK, first_order])
	var first_draw: GmgfCardInstance = first.draw()
	var second_draw: GmgfCardInstance = second.draw()
	_expect(record, "洗好的牌从排列末尾抽出",
		[_id(first_draw), _id(second_draw)], [first_order.back(), first_order.back()])
	first.discard(first_draw)
	var held: GmgfCardInstance = first.draw()
	_expect(record, "显式洗牌只改变牌库",
		[first.shuffle(), first.deck_size(), first.hand_cards().front() == held,
			first.discarded_cards().front() == first_draw], [OK, 6, true, true])

	var trivial: GmgfCardPiles = GmgfCardPiles.new()
	var trivial_random: GmgfRandomService = GmgfRandomService.new(2)
	trivial.configure(_definitions([&"single"]), trivial_random)
	_expect(record, "单张和空牌库洗牌成功且随机流未推进",
		[trivial.shuffle(), _id(trivial.draw()), trivial.shuffle(), trivial_random.draws(), trivial_random.replay_log()],
		[OK, &"single", OK, 0, []])


static func _check_configuration(record: Callable) -> void:
	var piles: GmgfCardPiles = GmgfCardPiles.new()
	var random: GmgfRandomService = GmgfRandomService.new()
	var original: GmgfCardDefinition = _definition(&"original")
	_expect(record, "未配置时抽牌为空且写操作拒绝",
		[piles.draw(), piles.shuffle(), piles.discard(null), piles.deck_size()],
		[null, ERR_UNAVAILABLE, ERR_UNAVAILABLE, 0])
	_expect(record, "非法配置失败且不留下部分牌库",
		[piles.configure([original], null), piles.configure([original, null], random),
			piles.configure([original, _definition(&"")], random), piles.deck_size(), random.draws()],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, 0, 0])
	var input: Array[GmgfCardDefinition] = [original]
	_expect(record, "失败后可以重新配置", piles.configure(input, random), OK)
	input.clear()
	original.id = &"edited"
	piles.deck_cards().clear()
	_expect(record, "输入数组、定义与牌库查询副本不影响已配置牌库",
		[piles.deck_size(), _ids(piles.deck_cards())], [1, [&"original"]])
	_expect(record, "重复配置不覆盖已配置牌库",
		[piles.configure([], random), _ids(piles.deck_cards())], [ERR_BUSY, [&"original"]])
	var card: GmgfCardInstance = piles.draw()
	piles.hand_cards().clear()
	_expect(record, "手牌查询返回独立数组", _ids(piles.hand_cards()), [&"original"])
	piles.discard(card)
	piles.discarded_cards().clear()
	_expect(record, "弃牌查询返回独立数组", _ids(piles.discarded_cards()), [&"original"])


static func _check_lifecycle(record: Callable) -> void:
	var piles: GmgfCardPiles = GmgfCardPiles.new()
	var handles: Array[WeakRef] = _tracked_references(piles)
	_expect(record, "运行时持有牌库、手牌、弃牌及随机流引用", _alive(handles), [true, true, true, true])
	piles.dispose()
	_expect(record, "释放后四个弱引用失效且三堆清空",
		[_alive(handles), piles.deck_size(), piles.hand_cards().size(), piles.discarded_cards().size()],
		[[false, false, false, false], 0, 0, 0])
	piles.dispose()
	_expect(record, "重复释放安全，关闭后仍拒绝配置、弃牌和洗牌",
		[piles.configure([], GmgfRandomService.new()), piles.draw(), piles.discard(null), piles.shuffle()],
		[ERR_UNAVAILABLE, null, ERR_UNAVAILABLE, ERR_UNAVAILABLE])

	var borrowed: GmgfRandomService = GmgfRandomService.new(84)
	var owner: GmgfCardPiles = GmgfCardPiles.new()
	owner.configure(_definitions([&"a", &"b"]), borrowed)
	owner.dispose()
	var control: GmgfRandomService = GmgfRandomService.new(84)
	_expect(record, "释放牌组后宿主持有的随机流仍可使用",
		[borrowed.next_int(1, 9), borrowed.replay_log().size()], [control.next_int(1, 9), 1])

	var stopped: GmgfCardPiles = GmgfCardPiles.new()
	stopped.configure(_definitions([&"a", &"b"]), borrowed, Policy.RESHUFFLE_DISCARD)
	borrowed.dispose()
	_expect(record, "外部随机流关闭后洗牌失败且牌序保留",
		[stopped.shuffle(), _ids(stopped.deck_cards())], [ERR_UNAVAILABLE, [&"a", &"b"]])
	stopped.discard(stopped.draw())
	stopped.discard(stopped.draw())
	_expect(record, "回洗无法取得随机值时保留原弃牌堆",
		[stopped.draw(), stopped.deck_size(), _ids(stopped.discarded_cards())], [null, 0, [&"b", &"a"]])


static func _tracked_references(piles: GmgfCardPiles) -> Array[WeakRef]:
	var random: GmgfRandomService = GmgfRandomService.new()
	piles.configure(_definitions([&"deck", &"hand", &"discard"]), random)
	var discard: GmgfCardInstance = piles.draw()
	piles.discard(discard)
	var hand: GmgfCardInstance = piles.draw()
	return [weakref(piles.deck_cards().front()), weakref(hand), weakref(discard), weakref(random)]


static func _alive(handles: Array[WeakRef]) -> Array[bool]:
	var alive: Array[bool] = []
	for handle: WeakRef in handles:
		alive.append(handle.get_ref() != null)
	return alive


static func _check_engine_boundary(record: Callable) -> void:
	for file_name: String in ["card_definition.gd", "card_instance.gd", "card_piles.gd"]:
		var source: String = FileAccess.get_file_as_string("res://addons/gmgf/gameplay/card/" + file_name)
		var hits: Array[String] = []
		for marker: String in ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://",
			"Time.get_ticks_", "OS.get_ticks_", "randi(", "randf(", "randomize(", ".shuffle("]:
			if source.contains(marker):
				hits.append(marker)
		record.call(not source.is_empty() and hits.is_empty(),
			"%s 引擎耦合与全局随机扫描 实测 size=%d hits=%s" % [file_name, source.length(), str(hits)])


static func _definition(id: StringName) -> GmgfCardDefinition:
	var definition: GmgfCardDefinition = GmgfCardDefinition.new()
	definition.id = id
	return definition


static func _definitions(ids: Array[StringName]) -> Array[GmgfCardDefinition]:
	var definitions: Array[GmgfCardDefinition] = []
	for id: StringName in ids:
		definitions.append(_definition(id))
	return definitions


static func _id(card: GmgfCardInstance) -> StringName:
	return card.definition_id() if card != null else &""


static func _ids(cards: Array[GmgfCardInstance]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for card: GmgfCardInstance in cards:
		ids.append(_id(card))
	return ids


static func _expect(record: Callable, label: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s，预期=%s" % [label, str(actual), str(expected)])
