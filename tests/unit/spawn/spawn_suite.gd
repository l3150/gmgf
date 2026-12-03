extends RefCounted


static func run(record: Callable) -> void:
	_check_active_limit(record)
	_check_intervals_and_completion(record)
	_check_deterministic_advance(record)
	_check_validation(record)
	_check_ownership(record)


static func _check_active_limit(record: Callable) -> void:
	var spawner: GmgfSpawn = GmgfSpawn.new()
	var started: GmgfResult = spawner.start([_wave(&"alpha", 4), _wave(&"beta", 2, 8)], 3)
	_expect(record, "生成计划启动后可查波次总数和初始进度",
		[started.code, spawner.state(), spawner.wave_count(), spawner.completed_waves()],
		[GmgfResult.OK, GmgfSpawn.State.RUNNING, 2, 0])
	var first: Array[Node] = spawner.advance(0).value
	var count_at_limit: int = spawner.active_count()
	_expect(record, "满额时保留当前波次余量",
		[_names(first), spawner.completed_waves(), spawner.spawned_in_wave()],
		[[&"alpha", &"alpha", &"alpha"], 0, 3])
	var foreign: Node = Node.new()
	_expect(record, "外部节点和空引用无法释放名额",
		[spawner.release(foreign), spawner.release(null), spawner.active_count()], [false, false, 3])
	foreign.free()
	var blocked: Array[Node] = spawner.advance(100).value
	_expect(record, "满额经过任意时间也不能越过未发完的波次",
		[blocked.size(), spawner.completed_waves(), spawner.remaining_usec()], [0, 0, 0])
	_expect(record, "宿主退役单位只释放一次且保留节点所有权",
		[spawner.release(first[0]), spawner.release(first[0]), is_instance_valid(first[0]), spawner.active_count()],
		[true, false, true, 2])
	var rest: Array[Node] = spawner.advance(0).value
	_expect(record, "F039-A1 按配置生成 4 个单位且同时在场上限为 3",
		[first.size(), rest.size(), first.size() + rest.size(), count_at_limit, spawner.active_count(), spawner.completed_waves()],
		[3, 1, 4, 3, 3, 1])
	_expect(record, "返回的是独立的未入树场景实例",
		[first[0] != first[1], first[0] is Node2D, first[0].get_parent() == null,
		first[0].is_inside_tree(), first[0].get_child(0).name],
		[true, true, true, false, &"Part"])
	_expect(record, "先前被容量阻塞的时间不抵扣下一波间隔", spawner.remaining_usec(), 8)
	blocked = spawner.advance(8).value
	_expect(record, "下一波到期但满额时仍等待名额",
		[blocked.size(), spawner.remaining_usec(), spawner.completed_waves()], [0, 0, 1])
	first[1].free()
	_expect(record, "销毁单位后可查询到腾出的名额", spawner.active_count(), 2)
	var second: Array[Node] = spawner.advance(0).value
	_expect(record, "使用销毁后腾出的名额续发下一波",
		[_names(second), spawner.active_count(), spawner.spawned_in_wave()], [[&"beta"], 3, 1])
	first[2].free()
	var last: Array[Node] = spawner.advance(0).value
	_expect(record, "第二波凑齐配置数量后两波均发完",
		[_names(last), second.size() + last.size(), spawner.active_count(), spawner.completed_waves()],
		[[&"beta"], 2, 3, 2])
	first[0].free()
	rest[0].free()
	second[0].free()
	last[0].free()


static func _check_intervals_and_completion(record: Callable) -> void:
	var spawner: GmgfSpawn = GmgfSpawn.new()
	spawner.start([_wave(&"alpha", 2), _wave(&"beta", 1, 1000000), _wave(&"gamma", 1, 500000)], 8)
	var first: Array[Node] = spawner.advance(0).value
	var early: Array[Node] = spawner.advance(999999).value
	var paused: Array[Node] = spawner.advance(0).value
	_expect(record, "F039-A2 波次间隔未到时不再生成",
		[first.size(), early.size(), paused.size(), spawner.remaining_usec(), spawner.completed_waves()], [2, 0, 0, 1, 1])
	var second: Array[Node] = spawner.advance(1).value
	_expect(record, "恰好达到间隔时生成下一波", [_names(second), spawner.remaining_usec()], [[&"beta"], 500000])
	early = spawner.advance(499999).value
	_expect(record, "第三波间隔仍独立生效",
		[early.size(), spawner.remaining_usec(), spawner.completed_waves()], [0, 1, 2])
	var last: Array[Node] = spawner.advance(1).value
	_expect(record, "F039-A3 全部波次结束后状态为完成",
		[_names(last), spawner.state(), spawner.completed_waves(), spawner.wave_count(), spawner.active_count()],
		[[&"gamma"], GmgfSpawn.State.COMPLETED, 3, 3, 4])
	var after: Array[Node] = spawner.advance(9223372036854775807).value
	_expect(record, "已完成后继续推进不会再生成或改变进度",
		[after.size(), spawner.state(), spawner.remaining_usec(), spawner.spawned_in_wave()],
		[0, GmgfSpawn.State.COMPLETED, 0, 0])
	_expect(record, "完成后仍可退役宿主持有的单位",
		[spawner.release(last[0]), spawner.active_count(), spawner.state()], [true, 3, GmgfSpawn.State.COMPLETED])
	_free_units(first)
	_free_units(second)
	_free_units(last)


static func _check_deterministic_advance(record: Callable) -> void:
	var waves: Array[GmgfSpawnWave] = [_wave(&"alpha", 2, 5), _wave(&"beta", 1, 3), _wave(&"gamma", 1, 2)]
	var coarse: GmgfSpawn = GmgfSpawn.new()
	var split: GmgfSpawn = GmgfSpawn.new()
	coarse.start(waves, 4)
	split.start(waves, 4)
	var coarse_units: Array[Node] = coarse.advance(9).value
	var split_units: Array[Node] = split.advance(4).value
	_expect(record, "首波也支持初始等待", [split_units.size(), split.remaining_usec()], [0, 1])
	split_units.append_array(split.advance(4).value)
	split_units.append_array(split.advance(1).value)
	_expect(record, "同一时间分批推进和一次推进的生成顺序及进度一致",
		[_names(coarse_units), _names(split_units), coarse.completed_waves(), split.completed_waves(),
		coarse.remaining_usec(), split.remaining_usec()],
		[[&"alpha", &"alpha", &"beta"], [&"alpha", &"alpha", &"beta"], 2, 2, 1, 1])
	var shared: GmgfSpawn = GmgfSpawn.new()
	shared.start([_wave(&"alpha", 1), _wave(&"beta", 1)], 2)
	var simultaneous: Array[Node] = shared.advance(0).value
	_expect(record, "两个零等待波次按声明顺序在同一次推进发完",
		[_names(simultaneous), shared.state()], [[&"alpha", &"beta"], GmgfSpawn.State.COMPLETED])
	_free_units(coarse_units)
	_free_units(split_units)
	_free_units(simultaneous)


static func _check_validation(record: Callable) -> void:
	var spawner: GmgfSpawn = GmgfSpawn.new()
	var wave: GmgfSpawnWave = _wave(&"alpha", 1, 5)
	_expect(record, "拒绝非正在场上限",
		[spawner.start([wave], 0).code, spawner.start([wave], -1).code],
		[GmgfResult.OUT_OF_RANGE, GmgfResult.OUT_OF_RANGE])
	_expect(record, "拒绝空波次定义和缺失场景",
		[spawner.start([null], 1).code, spawner.start([GmgfSpawnWave.new()], 1).code],
		[GmgfResult.MISSING_FIELD, GmgfResult.MISSING_FIELD])
	var invalid: GmgfSpawnWave = GmgfSpawnWave.new()
	invalid.scene = PackedScene.new()
	var rejected: GmgfResult = spawner.start([wave, invalid], 1)
	_expect(record, "后续波次的空场景使整份配置拒绝且报出位置",
		[rejected.code, rejected.message, spawner.wave_count(), spawner.state()],
		[GmgfSpawn.INVALID_SCENE, "第 2 波场景无法实例化", 0, GmgfSpawn.State.IDLE])
	invalid.scene = wave.scene
	invalid.count = 0
	_expect(record, "拒绝零生成数量", spawner.start([invalid], 1).code, GmgfResult.OUT_OF_RANGE)
	invalid.count = 1
	invalid.delay_usec = -1
	_expect(record, "拒绝负波次间隔", spawner.start([invalid], 1).code, GmgfResult.OUT_OF_RANGE)
	_expect(record, "修正配置后可启动且运行期间拒绝覆盖计划",
		[spawner.start([wave], 1).code, spawner.start([], 9).code, spawner.remaining_usec()],
		[GmgfResult.OK, GmgfSpawn.INVALID_STATE, 5])
	_expect(record, "拒绝负时间且保留倒计时",
		[spawner.advance(-1).code, spawner.remaining_usec()], [GmgfResult.OUT_OF_RANGE, 5])
	spawner.dispose()
	var empty: GmgfResult = spawner.start([], 1)
	_expect(record, "空计划立即完成且生成数为零",
		[empty.code, spawner.state(), spawner.wave_count(), spawner.advance(10).value],
		[GmgfResult.OK, GmgfSpawn.State.COMPLETED, 0, []])


static func _check_ownership(record: Callable) -> void:
	var spawner: GmgfSpawn = GmgfSpawn.new()
	var wave: GmgfSpawnWave = _wave(&"alpha", 2, 3)
	var waves: Array[GmgfSpawnWave] = [wave]
	spawner.start(waves, 1)
	var scene_ref: WeakRef = weakref(wave.scene)
	var definition_ref: WeakRef = weakref(wave)
	wave.count = 7
	wave.delay_usec = 9
	wave.scene = null
	waves.clear()
	wave = null
	_expect(record, "运行中持有场景但不持有宿主波次定义",
		[scene_ref.get_ref() != null, definition_ref.get_ref(), spawner.remaining_usec()], [true, null, 3])
	var units: Array[Node] = spawner.advance(3).value
	_expect(record, "宿主修改共享定义和数组不会改变已启动的配置",
		[_names(units), spawner.wave_count(), spawner.spawned_in_wave()], [[&"alpha"], 1, 1])
	spawner.release(units[0])
	units.append_array(spawner.advance(0).value)
	_expect(record, "快照保留原生成数量，第二个单位发出后完成",
		[_names(units), spawner.completed_waves(), spawner.state()],
		[[&"alpha", &"alpha"], 1, GmgfSpawn.State.COMPLETED])
	_expect(record, "释放后场景引用、波次进度及节点追踪均清空",
		[spawner.dispose(), scene_ref.get_ref(), spawner.state(), spawner.wave_count(),
		spawner.completed_waves(), spawner.spawned_in_wave(), spawner.remaining_usec(), spawner.active_count()],
		[true, null, GmgfSpawn.State.IDLE, 0, 0, 0, 0, 0])
	_expect(record, "释放后旧节点归宿主且停用状态的推进无产出",
		[is_instance_valid(units[1]), spawner.release(units[1]), spawner.advance(100).value, spawner.dispose()],
		[true, false, [], true])
	var restarted: GmgfResult = spawner.start([_wave(&"new_unit", 1)], 1)
	var next: Array[Node] = spawner.advance(0).value
	_expect(record, "释放后重新启动只执行新计划",
		[restarted.code, _names(next), spawner.active_count()], [GmgfResult.OK, [&"new_unit"], 1])
	_free_units(units)
	_free_units(next)


static func _wave(unit_name: StringName, count: int, delay_usec: int = 0) -> GmgfSpawnWave:
	var root: Node2D = Node2D.new()
	root.name = unit_name
	var part: Node = Node.new()
	part.name = &"Part"
	root.add_child(part)
	part.owner = root
	var wave: GmgfSpawnWave = GmgfSpawnWave.new()
	wave.scene = PackedScene.new()
	wave.scene.pack(root)
	root.free()
	wave.count = count
	wave.delay_usec = delay_usec
	return wave


static func _names(units: Array[Node]) -> Array[StringName]:
	var names: Array[StringName] = []
	for unit: Node in units:
		names.append(unit.name)
	return names


static func _free_units(units: Array[Node]) -> void:
	for unit: Node in units:
		unit.free()


static func _expect(record: Callable, label: String, observed: Variant, expected: Variant) -> void:
	record.call(observed == expected, "%s，实测 %s，预期 %s" % [label, str(observed), str(expected)])
