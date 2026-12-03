extends RefCounted

const MAX_COUNT: int = 9223372036854775807


static func run(record: Callable) -> void:
	_check_thresholds(record)
	_check_restore(record)
	_check_invalid_inputs(record)
	_check_lifecycle(record)
	_check_host_event_wiring(record)
	_check_save_round_trip(record)


static func _check_thresholds(record: Callable) -> void:
	var tracker: GmgfAchievement = GmgfAchievement.new()
	var configured: Error = tracker.configure([
		_rule(&"first", &"actions", 5), _rule(&"second", &"actions", 8),
		_rule(&"third", &"actions", 7), _rule(&"other", &"visits", 1),
	])
	_expect(record, "阈值配置可启用", configured, OK)
	var notices: Array[StringName] = []
	var observed: Array[Array] = []
	var reentry: Array[Error] = []
	tracker.unlocked.connect(func(id: StringName) -> void:
		notices.append(id)
		observed.append([tracker.count(&"actions"), tracker.is_unlocked(id), tracker.is_unlocked(&"third")])
		if id == &"first":
			reentry.append_array([tracker.increment(&"actions"), tracker.restore({"counters": []}), tracker.dispose()])
	)
	var increments: Array[Error] = [tracker.increment(&"actions"), tracker.increment(&"actions", 3)]
	_expect(record, "F040-A2 未达阈值时计数为 4 且没有解锁事件",
		[increments, tracker.count(&"actions"), tracker.is_unlocked(&"first"), notices], [[OK, OK], 4, false, []])
	var at_threshold: Error = tracker.increment(&"actions")
	var unlocked_at_threshold: bool = tracker.is_unlocked(&"first")
	var count_at_threshold: int = tracker.count(&"actions")
	var after_threshold: Error = tracker.increment(&"actions")
	_expect(record, "F040-A1 达阈值时解锁且后续累加仍只发一次事件",
		[at_threshold, count_at_threshold, unlocked_at_threshold, after_threshold, tracker.count(&"actions"), notices],
		[OK, 5, true, OK, 6, [&"first"]])
	_expect(record, "解锁监听器读取已提交计数和达成状态", observed, [[5, true, false]])
	_expect(record, "通知期间拒绝重入写入、恢复和释放", reentry, [ERR_BUSY, ERR_BUSY, ERR_BUSY])
	var crossed: Error = tracker.increment(&"actions", 3)
	_expect(record, "一次跨过多个阈值时按定义顺序通知",
		[crossed, notices, tracker.count(&"actions")], [OK, [&"first", &"second", &"third"], 9])
	_expect(record, "首个回调已能查询同一增量的全部达成状态",
		observed.slice(1), [[9, true, true], [9, true, true]])
	_expect(record, "其他计数器的成就和未登记成就保持锁定",
		[tracker.count(&"visits"), tracker.is_unlocked(&"other"), tracker.is_unlocked(&"missing")], [0, false, false])
	tracker.dispose()


static func _check_restore(record: Callable) -> void:
	var definitions: Array[GmgfAchievementDefinition] = [
		_rule(&"first", &"actions", 5), _rule(&"later", &"visits", 3),
	]
	var source: GmgfAchievement = GmgfAchievement.new()
	var target: GmgfAchievement = GmgfAchievement.new()
	source.configure(definitions)
	target.configure(definitions)
	source.increment(&"visits", 2)
	source.increment(&"actions", 5)
	target.increment(&"extra", 9)
	var checkpoint: Dictionary = source.snapshot()
	var notices: Array[StringName] = []
	target.unlocked.connect(func(id: StringName) -> void: notices.append(id))
	var restored: Error = target.restore(checkpoint)
	_expect(record, "F040-A3 快照恢复两个计数并替换目标旧计数",
		[restored, target.count(&"actions"), target.count(&"visits"), target.count(&"extra"), target.snapshot()],
		[OK, 5, 2, 0, {"counters": [{"id": "actions", "count": 5}, {"id": "visits", "count": 2}]}])
	_expect(record, "恢复达成状态而不重放解锁通知",
		[target.is_unlocked(&"first"), target.is_unlocked(&"later"), notices], [true, false, []])
	checkpoint["counters"][0]["count"] = 90
	checkpoint["counters"].clear()
	_expect(record, "修改快照不会影响导出方或恢复方", [source.count(&"actions"), target.count(&"actions")], [5, 5])
	var resumed: Array[Error] = [target.increment(&"actions", 2), target.increment(&"visits")]
	_expect(record, "恢复后继续计数时只通知新跨过的阈值",
		[resumed, notices, target.count(&"actions"), target.count(&"visits"), source.count(&"visits")],
		[[OK, OK], [&"later"], 7, 3, 2])


static func _check_invalid_inputs(record: Callable) -> void:
	var tracker: GmgfAchievement = GmgfAchievement.new()
	var rule: GmgfAchievementDefinition = _rule(&"first", &"actions", 5)
	_expect(record, "整份配置拒绝重复、空项、空 ID 和非正阈值",
		[tracker.configure([rule, rule]), tracker.configure([null]), tracker.configure([_rule(&"", &"actions", 1)]),
		tracker.configure([_rule(&"first", &"", 1)]), tracker.configure([_rule(&"first", &"actions", 0)])],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(record, "配置失败后可重试且成功后禁止覆盖定义",
		[tracker.increment(&"actions"), tracker.configure([rule]), tracker.configure([])],
		[ERR_UNCONFIGURED, OK, ERR_ALREADY_IN_USE])
	_expect(record, "拒绝空统计 ID 或非正增量且计数不变",
		[tracker.increment(&""), tracker.increment(&"actions", 0), tracker.increment(&"actions", -1), tracker.count(&"actions")],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, 0])
	_expect(record, "整数上限可达且拒绝溢出后保留原值",
		[tracker.increment(&"limit", MAX_COUNT - 1), tracker.increment(&"limit"), tracker.increment(&"limit"), tracker.count(&"limit")],
		[OK, OK, ERR_PARAMETER_RANGE_ERROR, MAX_COUNT])
	var retained: Dictionary = tracker.snapshot()
	for malformed: Dictionary in [
		{}, {"counters": {}}, {"counters": [5]}, {"counters": [{"id": "", "count": 1}]},
		{"counters": [{"id": "bad", "count": 2.0}]}, {"counters": [{"id": "bad", "count": -2}]},
		{"counters": [{"id": "dupe", "count": 2}, {"id": "dupe", "count": 3}]},
	]:
		var rejected: Error = tracker.restore(malformed)
		_expect(record, "拒绝无效快照 %s 且原计数完整保留" % str(malformed),
			[rejected, tracker.snapshot()], [ERR_INVALID_DATA, retained])


static func _check_lifecycle(record: Callable) -> void:
	var tracker: GmgfAchievement = GmgfAchievement.new()
	_expect(record, "未启用时无进度且拒绝写入和恢复",
		[tracker.snapshot(), tracker.increment(&"actions"), tracker.restore({"counters": []})],
		[{"counters": []}, ERR_UNCONFIGURED, ERR_UNCONFIGURED])
	var rule: GmgfAchievementDefinition = _rule(&"first", &"actions", 5)
	var definition_ref: WeakRef = weakref(rule)
	tracker.configure([rule])
	rule.threshold = 8
	rule = null
	tracker.increment(&"actions", 5)
	_expect(record, "配置复制阈值且不持有宿主定义资源", [definition_ref.get_ref(), tracker.is_unlocked(&"first")], [null, true])
	var listener_ref: WeakRef = _observe_unlock(tracker)
	_expect(record, "释放前信号连接持有监听器", _listener_state(tracker, listener_ref), [true, 1])
	var disposed: Error = tracker.dispose()
	_expect(record, "释放清空查询状态和监听器引用",
		[disposed, tracker.count(&"actions"), tracker.is_unlocked(&"first"), tracker.snapshot(), _listener_state(tracker, listener_ref)],
		[OK, 0, false, {"counters": []}, [false, 0]])
	_expect(record, "已释放实例关闭所有写入口且可再次释放",
		[tracker.increment(&"actions"), tracker.configure([]), tracker.restore({"counters": []}), tracker.dispose()],
		[ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, OK])


static func _check_host_event_wiring(record: Callable) -> void:
	var tracker: GmgfAchievement = GmgfAchievement.new()
	tracker.configure([_rule(&"first", &"actions", 2)])
	var bus: GmgfEventBus = GmgfEventBus.new()
	var notices: Array[Array] = []
	var token: int = bus.subscribe(&"fixture.unlocked", func(event: GmgfEvent) -> void:
		notices.append([event.payload.get("id"), tracker.count(&"actions")])
	)
	tracker.unlocked.connect(func(id: StringName) -> void: bus.publish(&"fixture.unlocked", {"id": id}))
	var results: Array[Error] = [tracker.increment(&"actions"), tracker.increment(&"actions"), tracker.increment(&"actions")]
	_expect(record, "宿主通过 F005 转发一次已提交的达成事件", [results, notices], [[OK, OK, OK], [[&"first", 2]]])
	tracker.dispose()
	bus.unsubscribe(token)
	bus.dispose()


static func _check_save_round_trip(record: Callable) -> void:
	var tracker: GmgfAchievement = GmgfAchievement.new()
	var configured: Error = tracker.configure([])
	_expect(record, "空定义启用纯统计且支持任意非空统计 ID",
		[configured, tracker.increment(&"instance_id", MAX_COUNT), tracker.count(&"instance_id")], [OK, OK, MAX_COUNT])
	var root: String = "user://gmgf_achievement_suite_%s_%s" % [OS.get_process_id(), Time.get_ticks_usec()]
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	manager.configure(root)
	manager.register_module("fixture.achievement", 1)
	var saved: GmgfResult = manager.save("stats", {"fixture.achievement": tracker.snapshot()})
	var loaded: GmgfResult = manager.load("stats")
	var target: GmgfAchievement = GmgfAchievement.new()
	target.configure([])
	var restored: Error = ERR_INVALID_DATA
	if loaded.ok:
		restored = target.restore(loaded.value["modules"]["fixture.achievement"])
	_expect(record, "存档往返保持 64 位统计计数",
		[saved.code, loaded.code, restored, target.count(&"instance_id")], [GmgfResult.OK, GmgfResult.OK, OK, MAX_COUNT])
	var file_path: String = root.path_join("stats.json")
	var removed: Error = DirAccess.remove_absolute(file_path)
	_expect(record, "清理独立存档测试文件和目录", [removed, DirAccess.remove_absolute(root)], [OK, OK])


static func _rule(id: StringName, statistic_id: StringName, threshold: int) -> GmgfAchievementDefinition:
	var rule: GmgfAchievementDefinition = GmgfAchievementDefinition.new()
	rule.id = id
	rule.statistic_id = statistic_id
	rule.threshold = threshold
	return rule


static func _observe_unlock(tracker: GmgfAchievement) -> WeakRef:
	var listener: RefCounted = RefCounted.new()
	tracker.unlocked.connect(func(_id: StringName) -> void: listener.get_instance_id())
	return weakref(listener)


static func _listener_state(tracker: GmgfAchievement, listener_ref: WeakRef) -> Array:
	# Drop temporary strong references before testing disposal, as in the quest suite.
	return [listener_ref.get_ref() != null, tracker.unlocked.get_connections().size()]


static func _expect(record: Callable, label: String, observed: Variant, expected: Variant) -> void:
	record.call(observed == expected, "%s，实测 %s，预期 %s" % [label, str(observed), str(expected)])
