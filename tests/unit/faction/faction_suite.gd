extends RefCounted

const A: StringName = &"faction.alpha"
const B: StringName = &"faction.beta"
const CHILD: StringName = &"faction.alpha.child"


static func run(record: Callable) -> void:
	var registry: GmgfTagRegistry = GmgfTagRegistry.new()
	for id: StringName in [A, B, CHILD]:
		_expect(record, "登记阵营 %s" % id, registry.register_tag(id).ok, true)
	var factions: GmgfFaction = GmgfFaction.new()
	_expect(record, "有效范围启用关系表", factions.configure(registry, -40, 70), OK)
	_check_directions(record, factions)
	_check_clamping(record, factions, registry)
	_check_hostility(record, factions)
	_check_lifecycle(record, registry)


static func _check_directions(record: Callable, factions: GmgfFaction) -> void:
	_expect(record, "未设置的两个方向默认中立", _pair(factions), [0, 0])
	var forward: GmgfResult = factions.set_relation(A, B, -23)
	_expect(record, "首个写入只影响指定方向", [forward.ok, forward.value, _pair(factions)], [true, -23, [-23, 0]])
	var reverse: GmgfResult = factions.set_relation(B, A, 37)
	_expect(record, "F041-A1 A→B 与 B→A 独立设置", [reverse.ok, reverse.value, _pair(factions)], [true, 37, [-23, 37]])
	_expect(record, "覆盖 A→B 后保留 B→A", [factions.set_relation(A, B, 19).ok, _pair(factions)], [true, [19, 37]])
	_expect(record, "阵营子标签关系独立于父标签",
		[factions.get_relation(CHILD, B), factions.set_relation(CHILD, B, -8).ok, factions.get_relation(CHILD, B), _pair(factions)],
		[0, true, -8, [19, 37]])
	_expect(record, "同阵营关系独立于跨阵营关系",
		[factions.set_relation(A, A, 12).ok, factions.get_relation(A, A), _pair(factions)], [true, 12, [19, 37]])
	_expect(record, "源或目标标签未登记时保留已写入关系",
		[factions.set_relation(&"faction.unknown", B, 11).code, factions.set_relation(A, &"", 11).code, _pair(factions)],
		[GmgfTagRegistry.UNKNOWN_TAG, GmgfTagRegistry.UNKNOWN_TAG, [19, 37]])


static func _check_clamping(record: Callable, factions: GmgfFaction, registry: GmgfTagRegistry) -> void:
	var below: GmgfResult = factions.set_relation(A, B, -500)
	var above: GmgfResult = factions.set_relation(B, A, 500)
	_expect(record, "F041-A2 -500 与 500 分别钳制到上下限",
		[below.ok, below.value, above.ok, above.value, _pair(factions)], [true, -40, true, 70, [-40, 70]])
	_expect(record, "区间端点原样存储",
		[factions.set_relation(A, B, 70).value, factions.set_relation(B, A, -40).value, _pair(factions)],
		[70, -40, [70, -40]])
	_expect(record, "64 位整数极值无需算术即可钳制",
		[factions.set_relation(A, B, -9223372036854775807 - 1).value, factions.set_relation(B, A, 9223372036854775807).value],
		[-40, 70])
	var neutral_only: GmgfFaction = GmgfFaction.new()
	_expect(record, "上下限同为 0 时所有写入归于中立",
		[neutral_only.configure(registry, 0, 0), neutral_only.set_relation(A, B, 25).value, _pair(neutral_only)], [OK, 0, [0, 0]])


static func _check_hostility(record: Callable, factions: GmgfFaction) -> void:
	var relations: Array[int] = []
	var hostile: Array[bool] = []
	for value: int in [-11, -10, -9, -11]:
		factions.set_relation(A, B, value)
		var observed: int = factions.get_relation(A, B)
		relations.append(observed)
		hostile.append(GmgfFaction.is_hostile(observed, -10))
	_expect(record, "F041-A3 关系越过阈值时敌对判定随之变化",
		[relations, hostile], [[-11, -10, -9, -11], [true, false, false, true]])
	_expect(record, "敌对判定按方向读取各自的关系",
		[GmgfFaction.is_hostile(factions.get_relation(A, B), -10), GmgfFaction.is_hostile(factions.get_relation(B, A), -10)],
		[true, false])
	_expect(record, "同一关系值可用不同的宿主阈值判定",
		[GmgfFaction.is_hostile(-11, -12), GmgfFaction.is_hostile(-11, -10), GmgfFaction.is_hostile(-11, -12), _pair(factions)],
		[false, true, false, [-11, 70]])


static func _check_lifecycle(record: Callable, registry: GmgfTagRegistry) -> void:
	var factions: GmgfFaction = GmgfFaction.new()
	_expect(record, "配置前为中立且拒绝写入", [_pair(factions), factions.set_relation(A, B, 1).code], [[0, 0], &"unconfigured"])
	_expect(record, "空注册表和不包含零的范围均拒绝配置",
		[factions.configure(null, -40, 70), factions.configure(registry, 1, 7), factions.configure(registry, -8, -1),
		factions.set_relation(A, B, 1).code], [ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, &"unconfigured"])
	_expect(record, "配置失败后可重试，启用后拒绝覆盖配置",
		[factions.configure(registry, -5, 6), factions.configure(registry, 0, 0), factions.set_relation(A, B, 22).value],
		[OK, ERR_ALREADY_IN_USE, 6])
	var other: GmgfFaction = GmgfFaction.new()
	_expect(record, "共享定义的世界各自持有关系",
		[other.configure(registry, -5, 6), other.set_relation(A, B, -5).value, _pair(factions), _pair(other)],
		[OK, -5, [6, 0], [-5, 0]])
	factions.set_relation(B, A, -4)
	factions.dispose()
	factions.dispose()
	_expect(record, "重复释放清空双方关系且关闭实例",
		[_pair(factions), factions.set_relation(A, B, 1).code, factions.configure(registry, -5, 6)],
		[[0, 0], GmgfTagRegistry.DISPOSED, ERR_UNAVAILABLE])
	_expect(record, "释放一个世界后另一个仍可写入共享标签关系",
		[other.set_relation(B, A, 4).ok, _pair(other)], [true, [-5, 4]])
	var ephemeral: GmgfTagRegistry = GmgfTagRegistry.new()
	ephemeral.register_tag(A)
	ephemeral.register_tag(B)
	var registry_ref: WeakRef = weakref(ephemeral)
	var local: GmgfFaction = GmgfFaction.new()
	local.configure(ephemeral, -5, 6)
	local.set_relation(A, B, 3)
	ephemeral.dispose()
	ephemeral = null
	_expect(record, "注册表结束后拒绝新写入并保留已写入关系",
		[local.set_relation(A, B, 5).code, _pair(local)], [GmgfTagRegistry.DISPOSED, [3, 0]])
	_expect(record, "关系表释放前持有注入的注册表", _is_alive(registry_ref), true)
	local.dispose()
	_expect(record, "关系表释放后注册表引用消失", _is_alive(registry_ref), false)


static func _is_alive(reference: WeakRef) -> bool:
	# Drop the temporary strong reference before returning to the disposal test.
	return reference.get_ref() != null


static func _pair(factions: GmgfFaction) -> Array[int]:
	return [factions.get_relation(A, B), factions.get_relation(B, A)]


static func _expect(record: Callable, label: String, observed: Variant, expected: Variant) -> void:
	record.call(observed == expected, "%s，实测 %s，预期 %s" % [label, str(observed), str(expected)])
