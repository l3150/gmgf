extends RefCounted

const FIRST: StringName = &"first"
const SECOND: StringName = &"second"
const THIRD: StringName = &"third"
const Kind = GmgfTurnManager.TurnKind


static func run(record: Callable) -> void:
	_check_round_order(record)
	_check_skips(record)
	_check_inserted_actions(record)
	_check_extra_turns(record)
	_check_rejections(record)
	_check_lifecycle(record)
	_check_engine_boundary(record)


static func _check_round_order(record: Callable) -> void:
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	var order: Array[StringName] = [FIRST, SECOND, THIRD]
	_expect(record, "启用时从首位开启第 1 轮", [turns.start(order), _state(turns)],
		[OK, [FIRST, Kind.REGULAR, 1]])
	order[1] = &"replacement"
	order.reverse()
	_expect(record, "首位结束后按原配置到第二位", [turns.end_turn(), _state(turns)],
		[OK, [SECOND, Kind.REGULAR, 1]])
	_expect(record, "第二位结束后到末位且保持轮次", [turns.end_turn(), _state(turns)],
		[OK, [THIRD, Kind.REGULAR, 1]])
	var prior_round: int = turns.round_number()
	_expect(record, "F028-A1 一轮结束回到首位且轮次加一", [prior_round, turns.end_turn(), _state(turns)],
		[1, OK, [FIRST, Kind.REGULAR, 2]])
	_expect(record, "下一轮保留配置顺序", [turns.end_turn(), _state(turns)],
		[OK, [SECOND, Kind.REGULAR, 2]])


static func _check_skips(record: Callable) -> void:
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	turns.start([FIRST, SECOND])
	_expect(record, "F028-A2 跳过首位后到第二位且轮次不变",
		[turns.round_number(), turns.skip_turn(), _state(turns)], [1, OK, [SECOND, Kind.REGULAR, 1]])
	_expect(record, "F028-A2 跳过末位后回首位且轮次不变",
		[turns.round_number(), turns.skip_turn(), _state(turns)], [1, OK, [FIRST, Kind.REGULAR, 1]])
	turns.skip_turn()
	_expect(record, "末位正常结束后恢复轮次递增", [turns.end_turn(), _state(turns)],
		[OK, [FIRST, Kind.REGULAR, 2]])
	var solo: GmgfTurnManager = GmgfTurnManager.new()
	solo.start([FIRST])
	_expect(record, "单人跳过保持轮次", [solo.skip_turn(), _state(solo)], [OK, [FIRST, Kind.REGULAR, 1]])
	_expect(record, "单人正常结束也能完成一轮", [solo.end_turn(), _state(solo)], [OK, [FIRST, Kind.REGULAR, 2]])
	_expect(record, "两个回合实例各自独立推进", [turns.end_turn(), _state(turns), _state(solo)],
		[OK, [SECOND, Kind.REGULAR, 2], [FIRST, Kind.REGULAR, 2]])


static func _check_inserted_actions(record: Callable) -> void:
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	turns.start([FIRST, SECOND])
	var trace: Array = []
	var nested: Array = []
	var first_action: Callable = func() -> void:
		trace.append([&"insert_a", _state(turns)])
		nested.append_array([turns.end_turn(), turns.skip_turn(), turns.queue_extra_turn(FIRST),
			turns.queue_action(Callable()), turns.start([THIRD]), turns.dispose()])
	var second_action: Callable = func() -> void:
		trace.append([&"insert_b", _state(turns)])
	_expect(record, "F028-A3 当前回合中入队但尚未执行", [turns.queue_action(first_action),
		turns.queue_action(second_action), turns.queue_extra_turn(FIRST), trace.size(), _state(turns)],
		[OK, OK, OK, 0, [FIRST, Kind.REGULAR, 1]])
	trace.append([&"before_end", _state(turns)])
	var ended: Error = turns.end_turn()
	trace.append([&"after_end", _state(turns)])
	_expect(record, "F028-A3 插入行动在当前回合结束后立即执行",
		[ended, trace], [OK, [[&"before_end", [FIRST, Kind.REGULAR, 1]],
			[&"insert_a", [&"", Kind.NONE, 1]], [&"insert_b", [&"", Kind.NONE, 1]],
			[&"after_end", [FIRST, Kind.EXTRA, 1]]]])
	_expect(record, "行动执行期间拒绝六种重入写入", nested,
		[ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY])
	_expect(record, "推进额外回合时不会重放已执行的行动",
		[turns.end_turn(), _state(turns), trace.size()], [OK, [SECOND, Kind.REGULAR, 1], 4])
	turns.queue_action(second_action)
	_expect(record, "末位跳过后仍执行插入行动且回到首位",
		[turns.skip_turn(), trace.back(), _state(turns)],
		[OK, [&"insert_b", [&"", Kind.NONE, 1]], [FIRST, Kind.REGULAR, 1]])


static func _check_extra_turns(record: Callable) -> void:
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	turns.start([FIRST, SECOND])
	_expect(record, "额外回合入队不打断当前常规回合",
		[turns.queue_extra_turn(SECOND), turns.queue_extra_turn(FIRST), _state(turns)],
		[OK, OK, [FIRST, Kind.REGULAR, 1]])
	_expect(record, "额外回合按 FIFO 取首项", [turns.end_turn(), _state(turns)],
		[OK, [SECOND, Kind.EXTRA, 1]])
	_expect(record, "跳过额外回合取下一额外回合且轮次不变",
		[turns.skip_turn(), _state(turns)], [OK, [FIRST, Kind.EXTRA, 1]])
	_expect(record, "结束额外回合后恢复原定常规回合", [turns.end_turn(), _state(turns)],
		[OK, [SECOND, Kind.REGULAR, 1]])
	var observed_rounds: Array[int] = []
	turns.queue_action(func() -> void: observed_rounds.append(turns.round_number()))
	turns.queue_extra_turn(SECOND)
	_expect(record, "常规末位结束时先提交轮次再执行行动和额外回合",
		[turns.end_turn(), observed_rounds, _state(turns)], [OK, [2], [SECOND, Kind.EXTRA, 2]])
	_expect(record, "轮次边界的额外回合结束后回到首位且轮次只增加一次",
		[turns.end_turn(), _state(turns)], [OK, [FIRST, Kind.REGULAR, 2]])


static func _check_rejections(record: Callable) -> void:
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	_expect(record, "未启用时查询返回空闲状态，推进与入队均拒绝",
		[_state(turns), turns.end_turn(), turns.skip_turn(), turns.queue_extra_turn(FIRST), turns.queue_action(Callable())],
		[[&"", Kind.NONE, 0], ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE])
	_expect(record, "空顺序、空 ID 和重复 ID 均拒绝且不启动",
		[turns.start([]), turns.start([FIRST, &""]), turns.start([FIRST, FIRST]), _state(turns)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, [&"", Kind.NONE, 0]])
	_expect(record, "配置失败后可重新提交合法顺序", [turns.start([FIRST, SECOND]), _state(turns)],
		[OK, [FIRST, Kind.REGULAR, 1]])
	_expect(record, "启用时拒绝重置顺序与未知参与者的额外回合",
		[turns.start([THIRD]), turns.queue_extra_turn(THIRD), _state(turns)],
		[ERR_BUSY, ERR_INVALID_PARAMETER, [FIRST, Kind.REGULAR, 1]])
	var takes_argument: Callable = func(_value: int) -> void: pass
	_expect(record, "拒绝无效行动和缺少实参的行动",
		[turns.queue_action(Callable()), turns.queue_action(takes_argument)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	var target: Object = Object.new()
	var applied: Array[int] = []
	var valid: Callable = func(value: int) -> void: applied.append(value)
	_expect(record, "行动接受无参方法和已绑定全部实参的方法",
		[turns.queue_action(target.get_instance_id), turns.queue_action(valid.bind(7))], [OK, OK])
	target.free()
	_expect(record, "失效行动报告错误且后续合法行动与回合仍提交",
		[turns.end_turn(), applied, _state(turns)], [ERR_DOES_NOT_EXIST, [7], [SECOND, Kind.REGULAR, 1]])
	_expect(record, "失效行动被移除且不会重复报错", [turns.end_turn(), _state(turns)],
		[OK, [FIRST, Kind.REGULAR, 2]])


static func _check_lifecycle(record: Callable) -> void:
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	turns.start([FIRST])
	var executed: Array[int] = []
	var completed: WeakRef = _queue_captured_action(turns, executed)
	_expect(record, "执行前队列持有行动捕获的对象", completed.get_ref() != null, true)
	_expect(record, "执行完成后队列释放行动捕获的对象",
		[turns.end_turn(), completed.get_ref() == null, executed], [OK, true, [1]])
	var pending: WeakRef = _queue_captured_action(turns, executed)
	_expect(record, "停用前存在待执行行动和额外回合",
		[pending.get_ref() != null, turns.queue_extra_turn(FIRST)], [true, OK])
	_expect(record, "释放时取消未执行行动并解除其捕获引用",
		[turns.dispose(), pending.get_ref() == null, executed, _state(turns)],
		[OK, true, [1], [&"", Kind.NONE, 0]])
	_expect(record, "已释放实例拒绝启动与变更并允许重复释放",
		[turns.start([FIRST]), turns.end_turn(), turns.skip_turn(), turns.queue_extra_turn(FIRST),
			turns.queue_action(Callable()), turns.dispose(), _state(turns)],
		[ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, OK, [&"", Kind.NONE, 0]])


static func _queue_captured_action(turns: GmgfTurnManager, executed: Array[int]) -> WeakRef:
	var marker: RefCounted = RefCounted.new()
	turns.queue_action(func() -> void: executed.append(int(marker != null)))
	return weakref(marker)


static func _check_engine_boundary(record: Callable) -> void:
	var source: String = FileAccess.get_file_as_string("res://addons/gmgf/gameplay/turn/turn_manager.gd")
	var hits: Array[String] = []
	for marker: String in ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://",
		"Time.get_ticks_", "OS.get_ticks_", "randi(", "randf("]:
		if source.contains(marker):
			hits.append(marker)
	record.call(not source.is_empty() and hits.is_empty(),
		"F028 引擎耦合扫描 实测 size=%d hits=%s" % [source.length(), hits])


static func _state(turns: GmgfTurnManager) -> Array:
	return [turns.current_participant(), turns.current_kind(), turns.round_number()]


static func _expect(record: Callable, label: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s，预期=%s" % [label, str(actual), str(expected)])
