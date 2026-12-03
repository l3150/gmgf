extends RefCounted


static func run(record: Callable) -> void:
	_check_guaranteed_rewards(record)
	_check_weighted_replay(record)
	_check_empty_tables(record)
	_check_configuration(record)
	_check_lifecycle(record)
	_check_engine_boundary(record)


static func _check_guaranteed_rewards(record: Callable) -> void:
	var loot: GmgfLoot = GmgfLoot.new()
	var random: GmgfRandomService = GmgfRandomService.new(19)
	var first: GmgfLootEntry = _entry(&"kept", 3, true, 0.0)
	var optional: GmgfLootEntry = _entry(&"selected", 7)
	var table: GmgfLootTableDefinition = _table([
		optional, first, _entry(&"disabled", 10, false, 0.0), _entry(&"kept", 2, true)])
	_expect(record, "可配置混合掉落表", loot.configure(table, random), OK)
	var expected: Array[Dictionary] = [
		{"item_id": &"kept", "quantity": 3}, {"item_id": &"kept", "quantity": 2},
		{"item_id": &"selected", "quantity": 7}]
	var first_roll: Array[Dictionary] = loot.roll()
	var second_roll: Array[Dictionary] = loot.roll()
	_expect(record, "F033-A1 两次抽取均返回全部必掉条目及其数量",
		[first_roll, second_roll], [expected, expected])
	_expect(record, "零权重可选项跳过，每次有效抽取消耗一个随机字", random.draws(), 2)
	first_roll[0]["quantity"] = 999
	first_roll[2]["item_id"] = &"changed"
	first_roll.clear()
	_expect(record, "修改抽取结果不影响另一份结果及后续抽取", [second_roll, loot.roll()], [expected, expected])
	first.item.id = &"edited"
	first.quantity = 42
	optional.weight = 0.0
	table.entries.clear()
	_expect(record, "运行时使用配置时复制的掉落条目", loot.roll(), expected)


static func _check_weighted_replay(record: Callable) -> void:
	const SEED: int = 314159
	const ROLLS: int = 8
	var table: GmgfLootTableDefinition = _table([
		_entry(&"light", 5), _entry(&"kept", 3, true), _entry(&"heavy", 2, false, 3.0)])
	var first: GmgfLoot = GmgfLoot.new()
	var second: GmgfLoot = GmgfLoot.new()
	var random: GmgfRandomService = GmgfRandomService.new(SEED)
	var second_random: GmgfRandomService = GmgfRandomService.new(SEED)
	_expect(record, "两个抽取器可共享掉落定义并各自注入随机流",
		[first.configure(table, random), second.configure(table, second_random)], [OK, OK])
	var initial_roll: Array[Dictionary] = first.roll()
	second.roll()
	var snapshot: Dictionary = random.snapshot()
	var first_results: Array[Array] = _roll_sequence(first, ROLLS)
	var second_results: Array[Array] = _roll_sequence(second, ROLLS)
	record.call(first_results == second_results,
		"F033-A2 同种子 314159 的两组完整掉落序列一致 实测第一组=%s，第二组=%s"
		% [str(first_results), str(second_results)])
	_expect(record, "两个流分别推进相同的随机字数", [random.draws(), second_random.draws()], [ROLLS + 1, ROLLS + 1])
	_expect(record, "恢复中途快照后完整重放掉落序列",
		[random.restore(snapshot), _roll_sequence(first, ROLLS), random.draws()], [OK, first_results, ROLLS + 1])
	second_random.seed_with(SEED)
	_expect(record, "重新播种后第一次加权抽取与初始种子一致", second.roll(), initial_roll)

	var reference: GmgfRandomService = GmgfRandomService.new(SEED)
	reference.next_float()
	var expected: Array[Array] = []
	for index: int in ROLLS:
		var is_light: bool = reference.next_float() < 0.25
		expected.append([{"item_id": &"kept", "quantity": 3},
			{"item_id": &"light" if is_light else &"heavy", "quantity": 5 if is_light else 2}])
	_expect(record, "权重 1 比 3 按随机值的四分之一边界选中对应奖励", first_results, expected)
	var picked: Array[StringName] = []
	for rewards: Array in first_results:
		if rewards.size() == 2:
			picked.append(rewards[1]["item_id"])
	record.call(picked.has(&"light") and picked.has(&"heavy"), "加权样本命中两种可选条目 实测=%s" % [str(picked)])


static func _check_empty_tables(record: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(42)
	var snapshot: Dictionary = random.snapshot()
	var empty: GmgfLoot = GmgfLoot.new()
	_expect(record, "F033-A3 空掉落表配置成功并重复返回空列表",
		[empty.configure(GmgfLootTableDefinition.new(), random), empty.roll(), empty.roll()], [OK, [], []])
	_expect(record, "空掉落表保留完整随机快照", random.snapshot(), snapshot)
	var disabled: GmgfLoot = GmgfLoot.new()
	_expect(record, "全零权重的可选表返回空列表", [
		disabled.configure(_table([_entry(&"zero", 2, false, 0.0)]), random), disabled.roll()], [OK, []])
	var guaranteed: GmgfLoot = GmgfLoot.new()
	_expect(record, "仅有必掉条目的表忽略权重并返回奖励", [
		guaranteed.configure(_table([_entry(&"only", 4, true, 0.0)]), random), guaranteed.roll()],
		[OK, [{"item_id": &"only", "quantity": 4}]])
	_expect(record, "零权重表和纯必掉表都不推进随机流", random.snapshot(), snapshot)


static func _check_configuration(record: Callable) -> void:
	var loot: GmgfLoot = GmgfLoot.new()
	var random: GmgfRandomService = GmgfRandomService.new()
	var valid: GmgfLootEntry = _entry(&"valid", 2, true)
	var table: GmgfLootTableDefinition = _table([valid])
	_expect(record, "拒绝缺失的定义或注入随机流",
		[loot.configure(null, random), loot.configure(table, null)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(record, "拒绝空条目或没有物品定义的条目",
		[loot.configure(_table([valid, null]), random),
			loot.configure(_table([GmgfLootEntry.new()]), random)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(record, "拒绝空物品 ID 和非正数量",
		[loot.configure(_table([_entry(&"")]), random), loot.configure(_table([_entry(&"zero", 0)]), random),
			loot.configure(_table([_entry(&"negative", -1)]), random)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(record, "拒绝负数、无穷大和 NaN 可选权重",
		[loot.configure(_table([_entry(&"negative", 1, false, -1.0)]), random),
			loot.configure(_table([_entry(&"infinite", 1, false, INF)]), random),
			loot.configure(_table([_entry(&"invalid", 1, false, NAN)]), random)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(record, "配置中途失败后无部分奖励也未消耗随机字", [loot.roll(), random.draws()], [[], 0])
	_expect(record, "修复配置后可重试，活动实例拒绝覆盖",
		[loot.configure(table, random), loot.configure(GmgfLootTableDefinition.new(), random), loot.roll()],
		[OK, ERR_ALREADY_IN_USE, [{"item_id": &"valid", "quantity": 2}]])


static func _check_lifecycle(record: Callable) -> void:
	var random: GmgfRandomService = GmgfRandomService.new(13)
	var entry: GmgfLootEntry = _entry(&"item", 2)
	var table: GmgfLootTableDefinition = _table([entry])
	var random_ref: WeakRef = weakref(random)
	var entry_ref: WeakRef = weakref(entry)
	var item_ref: WeakRef = weakref(entry.item)
	var table_ref: WeakRef = weakref(table)
	var loot: GmgfLoot = GmgfLoot.new()
	_expect(record, "未配置时抽取返回空列表", loot.roll(), [])
	loot.configure(table, random)
	table = null
	entry = null
	_expect(record, "配置完成即不再持有定义资源",
		[table_ref.get_ref(), entry_ref.get_ref(), item_ref.get_ref()], [null, null, null])
	var reward: Array[Dictionary] = loot.roll()
	random = null
	_expect(record, "活动实例保有注入的随机流", random_ref.get_ref() != null, true)
	loot.dispose()
	loot.dispose()
	_expect(record, "重复释放后随机流引用消失", random_ref.get_ref(), null)
	_expect(record, "释放清空表并保留已返回的奖励", [loot.roll(), reward], [[], [{"item_id": &"item", "quantity": 2}]])
	_expect(record, "释放后禁止重新配置",
		loot.configure(GmgfLootTableDefinition.new(), GmgfRandomService.new()), ERR_UNAVAILABLE)

	var borrowed: GmgfRandomService = GmgfRandomService.new(7)
	var borrower: GmgfLoot = GmgfLoot.new()
	borrower.configure(_table([_entry(&"kept", 3, true), _entry(&"optional")]), borrowed)
	borrowed.dispose()
	_expect(record, "随机流先释放时仍返回必掉项", borrower.roll(), [{"item_id": &"kept", "quantity": 3}])
	var live: GmgfRandomService = GmgfRandomService.new(7)
	var other: GmgfLoot = GmgfLoot.new()
	other.configure(_table([_entry(&"optional")]), live)
	other.dispose()
	_expect(record, "释放抽取器后宿主仍可使用借出的随机流", live.next_float(), GmgfRandomService.new(7).next_float())


static func _check_engine_boundary(record: Callable) -> void:
	var directory: String = "res://addons/gmgf/gameplay/loot/"
	var hits: PackedStringArray = []
	for filename: String in ["loot.gd", "loot_entry.gd", "loot_table_definition.gd"]:
		var source: String = FileAccess.get_file_as_string(directory + filename)
		if source.is_empty():
			hits.append(filename + " 读取失败")
		for token: String in ["res://", "get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "randi(", "randf("]:
			if token in source:
				hits.append(filename + " " + token)
	_expect(record, "掉落代码无引擎访问、资源路径及全局随机调用", hits, PackedStringArray())


static func _entry(id: StringName, quantity: int = 1, guaranteed: bool = false, weight: float = 1.0) -> GmgfLootEntry:
	var item: GmgfItemDefinition = GmgfItemDefinition.new()
	item.id = id
	var entry: GmgfLootEntry = GmgfLootEntry.new()
	entry.item = item
	entry.quantity = quantity
	entry.guaranteed = guaranteed
	entry.weight = weight
	return entry


static func _table(entries: Array[GmgfLootEntry]) -> GmgfLootTableDefinition:
	var table: GmgfLootTableDefinition = GmgfLootTableDefinition.new()
	table.entries = entries
	return table


static func _roll_sequence(loot: GmgfLoot, count: int) -> Array[Array]:
	var results: Array[Array] = []
	for index: int in count:
		results.append(loot.roll())
	return results

static func _expect(record: Callable, name: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s，期望=%s" % [name, str(actual), str(expected)])
