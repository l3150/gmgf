extends RefCounted

const State = GmgfQuest.State


static func run(record: Callable) -> void:
	_check_completion(record)
	_check_duplicate_delivery(record)
	_check_reset(record)
	_check_validation(record)
	_check_ownership(record)
	_check_engine_boundary(record)


static func _check_completion(record: Callable) -> void:
	var quest: GmgfQuest = GmgfQuest.new()
	_expect(record, "配置后所有目标可查询，任务可接取",
		[quest.configure(_definition()), quest.state(), _counts(quest)], [OK, State.AVAILABLE, [0, 0]])
	_expect(record, "接取前事件被拒绝且进度为零",
		[quest.report_event(&"first", &"gained", &"chosen", 2), _counts(quest)], [ERR_BUSY, [0, 0]])
	_expect(record, "接取后进入进行中，重复接取被拒绝",
		[quest.accept(), quest.state(), quest.accept()], [OK, State.ACTIVE, ERR_BUSY])

	var notifications: Array[Array] = []
	quest.completed.connect(func(id: StringName) -> void:
		notifications.append([id, quest.state(), _counts(quest), quest.reset(), quest.dispose()])
	)
	_expect(record, "无关主题与其他对象事件不推进目标",
		[quest.report_event(&"wrong_topic", &"other", &"chosen", 5),
			quest.report_event(&"wrong_subject", &"gained", &"other", 5), _counts(quest)],
		[OK, OK, [0, 0]])
	_expect(record, "批量数量按剩余目标钳制，单项达标时任务仍进行中",
		[quest.report_event(&"first", &"gained", &"chosen", 10), quest.state(), _counts(quest), notifications],
		[OK, State.ACTIVE, [3, 0], []])
	var before: GmgfQuest.State = quest.state()
	var result: Error = quest.report_event(&"last", &"visited", &"any_subject")
	_expect(record, "F035-A1 最后一个目标达标后自动完成且监听器读到已提交状态",
		[before, result, quest.state(), _counts(quest), notifications],
		[State.ACTIVE, OK, State.COMPLETED, [3, 1],
			[[&"sample", State.COMPLETED, [3, 1], ERR_BUSY, ERR_BUSY]]])
	_expect(record, "完成后晚到事件被拒绝，完成事实重送不再发信号",
		[quest.report_event(&"late", &"visited"), quest.report_event(&"last", &"visited"), notifications.size()],
		[ERR_BUSY, OK, 1])
	quest.dispose()


static func _check_duplicate_delivery(record: Callable) -> void:
	var definition: GmgfQuestDefinition = _definition()
	definition.objectives[1].event_name = &"gained"
	definition.objectives[1].target_count = 4
	var quest: GmgfQuest = GmgfQuest.new()
	quest.configure(definition)
	quest.accept()
	var bus: GmgfEventBus = GmgfEventBus.new()
	var sequences: Array[int] = []
	var outcomes: Array[Error] = []
	var token: int = bus.subscribe(&"gained", func(event: GmgfEvent) -> Error:
		sequences.append(event.sequence)
		var outcome: Error = quest.report_event(event.payload["fact_id"], event.name, event.payload["subject"], 2)
		outcomes.append(outcome)
		return outcome
	)
	var first_delivery: Error = bus.publish(&"gained", {"fact_id": &"stable", "subject": &"chosen"})
	var before: Array[int] = _counts(quest)
	_expect(record, "一条已提交事实可以推进所有匹配的目标", [first_delivery, before], [OK, [2, 2]])
	var second_delivery: Error = bus.publish(&"gained", {"fact_id": &"stable", "subject": &"chosen"})
	_expect(record, "F035-A2 同一事件 ID 重报不重复计数，即使总线序号变化",
		[second_delivery, sequences, outcomes, before, _counts(quest), quest.state()],
		[OK, [1, 2], [OK, OK], [2, 2], [2, 2], State.ACTIVE])
	_expect(record, "另一个事件 ID 对相同载荷独立计数",
		[bus.publish(&"gained", {"fact_id": &"distinct", "subject": &"chosen"}), _counts(quest), quest.state()],
		[OK, [3, 4], State.COMPLETED])
	_expect(record, "宿主解绑进度转发后总线仍可发布",
		[bus.unsubscribe(token), bus.publish(&"gained", {"fact_id": &"later", "subject": &"chosen"}), sequences],
		[true, OK, [1, 2, 3]])
	quest.dispose()
	bus.dispose()


static func _check_reset(record: Callable) -> void:
	var quest: GmgfQuest = GmgfQuest.new()
	var completed_ids: Array[StringName] = []
	quest.completed.connect(func(id: StringName) -> void: completed_ids.append(id))
	quest.configure(_definition())
	_expect(record, "未接取的重复任务无法重置", [quest.reset(), quest.state()], [ERR_BUSY, State.AVAILABLE])
	quest.accept()
	quest.report_event(&"gained_1", &"gained", &"chosen", 3)
	_expect(record, "任务进行中不能重置，已有进度保留",
		[quest.reset(), _counts(quest), quest.state()], [ERR_BUSY, [3, 0], State.ACTIVE])
	quest.report_event(&"visit_1", &"visited")
	var before: Array = [quest.state(), _counts(quest)]
	var result: Error = quest.reset()
	_expect(record, "F035-A3 重置后所有目标归零且状态可接取",
		[before, result, quest.state(), _counts(quest)], [[State.COMPLETED, [3, 1]], OK, State.AVAILABLE, [0, 0]])
	_expect(record, "可接取时重送已计数事实保持零进度与一条完成通知",
		[quest.report_event(&"visit_1", &"visited"), quest.state(), _counts(quest), completed_ids],
		[OK, State.AVAILABLE, [0, 0], [&"sample"]])
	_expect(record, "重置后可重新接取",
		[quest.accept(), quest.state()], [OK, State.ACTIVE])
	_expect(record, "重新接取后重送上一轮事实不增加进度",
		[quest.report_event(&"gained_1", &"gained", &"chosen", 3), quest.report_event(&"visit_1", &"visited"), _counts(quest)],
		[OK, OK, [0, 0]])
	_expect(record, "第二轮的新事实可再次完成任务",
		[quest.report_event(&"gained_2", &"gained", &"chosen", 3), quest.report_event(&"visit_2", &"visited"),
			quest.state(), _counts(quest)], [OK, OK, State.COMPLETED, [3, 1]])
	_expect(record, "第二轮完成事实重报后每轮仍只发一次完成通知",
		[quest.report_event(&"visit_2", &"visited"), completed_ids], [OK, [&"sample", &"sample"]])
	quest.dispose()

	var once: GmgfQuest = GmgfQuest.new()
	var definition: GmgfQuestDefinition = _definition()
	definition.repeatable = false
	once.configure(definition)
	once.accept()
	once.report_event(&"gained_1", &"gained", &"chosen", 3)
	once.report_event(&"visit_1", &"visited")
	_expect(record, "一次性任务完成后保留状态与进度",
		[once.reset(), once.accept(), once.state(), _counts(once)], [ERR_UNAVAILABLE, ERR_BUSY, State.COMPLETED, [3, 1]])


static func _check_validation(record: Callable) -> void:
	var quest: GmgfQuest = GmgfQuest.new()
	_expect(record, "未配置时写入返回未配置错误",
		[quest.accept(), quest.report_event(&"id", &"gained"), quest.reset()], [ERR_UNCONFIGURED, ERR_UNCONFIGURED, ERR_UNCONFIGURED])
	var definition: GmgfQuestDefinition = GmgfQuestDefinition.new()
	_expect(record, "缺失定义与空定义均拒绝",
		[quest.configure(null), quest.configure(definition)], [ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	definition.id = &"sample"
	_expect(record, "目标列表不能为空", quest.configure(definition), ERR_INVALID_PARAMETER)
	definition = _definition()
	var objective: GmgfQuestObjectiveDefinition = definition.objectives[1]
	definition.objectives[1] = null
	_expect(record, "目标列表中不能含空资源", quest.configure(definition), ERR_INVALID_PARAMETER)
	definition.objectives[1] = objective
	objective.id = &""
	_expect(record, "目标 ID 不能为空", quest.configure(definition), ERR_INVALID_PARAMETER)
	objective.id = &"collected"
	_expect(record, "拒绝重复的目标 ID", quest.configure(definition), ERR_INVALID_PARAMETER)
	objective.id = &"location"
	objective.event_name = &""
	_expect(record, "空事件名的目标无效", quest.configure(definition), ERR_INVALID_PARAMETER)
	objective.event_name = &"visited"
	objective.target_count = 0
	_expect(record, "非法目标数量拒绝整份配置",
		[quest.configure(definition), quest.state(), _counts(quest)], [ERR_INVALID_PARAMETER, State.UNCONFIGURED, [0, 0]])
	objective.target_count = 1
	_expect(record, "配置失败后可重试，通过后拒绝覆盖",
		[quest.configure(definition), quest.configure(definition), quest.accept()], [OK, ERR_ALREADY_IN_USE, OK])
	_expect(record, "空事件 ID、空主题及非正数量均拒绝且不改变进度",
		[quest.report_event(&"", &"gained", &"chosen"), quest.report_event(&"fact", &"", &"chosen"),
			quest.report_event(&"fact", &"gained", &"chosen", -1), quest.report_event(&"fact", &"gained", &"chosen", 0),
			_counts(quest)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, [0, 0]])
	_expect(record, "非法事件未占用 ID，修正后可以计数",
		[quest.report_event(&"fact", &"gained", &"chosen"), _counts(quest)], [OK, [1, 0]])
	var upper: GmgfQuest = GmgfQuest.new()
	const MAX_COUNT: int = 9223372036854775807
	definition.objectives[0].target_count = MAX_COUNT
	upper.configure(definition)
	upper.accept()
	upper.report_event(&"one", &"gained", &"chosen", 1)
	_expect(record, "目标与批量数在整数上限钳制，无中间溢出",
		[upper.report_event(&"max", &"gained", &"chosen", MAX_COUNT), _counts(upper)], [OK, [MAX_COUNT, 0]])


static func _check_ownership(record: Callable) -> void:
	var definition: GmgfQuestDefinition = _definition()
	var definition_ref: WeakRef = weakref(definition)
	var objective_ref: WeakRef = weakref(definition.objectives[0])
	var quest: GmgfQuest = GmgfQuest.new()
	var other: GmgfQuest = GmgfQuest.new()
	quest.configure(definition)
	other.configure(definition)
	definition.objectives[0].target_count = 1
	definition = null
	_expect(record, "实例复制标量配置，任务和目标资源可释放",
		[definition_ref.get_ref(), objective_ref.get_ref()], [null, null])
	quest.accept()
	other.accept()
	quest.report_event(&"shared_id", &"gained", &"chosen", 2)
	_expect(record, "同定义实例各自推进，定义编辑不改变已配置目标",
		[_counts(quest), _counts(other), quest.state()], [[2, 0], [0, 0], State.ACTIVE])
	_expect(record, "另一个实例可使用相同事件 ID",
		[other.report_event(&"shared_id", &"gained", &"chosen"), _counts(other)], [OK, [1, 0]])

	var marker_ref: WeakRef = _observe_completion(quest)
	_expect(record, "释放前信号仍持有观察者引用",
		_observer_state(quest, marker_ref), [true, 1])
	_expect(record, "重复释放会清空数据和观察者引用",
		[quest.dispose(), quest.dispose(), quest.state(), _counts(quest), _observer_state(quest, marker_ref)],
		[OK, OK, State.DISPOSED, [0, 0], [false, 0]])
	_expect(record, "释放后接口关闭，其他实例继续工作",
		[quest.accept(), quest.reset(), quest.configure(_definition()), quest.report_event(&"shared_id", &"gained"),
			other.report_event(&"new", &"gained", &"chosen"), _counts(other)],
		[ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, ERR_UNAVAILABLE, OK, [2, 0]])


static func _check_engine_boundary(record: Callable) -> void:
	var directory: String = "res://addons/gmgf/gameplay/quest/"
	var hits: PackedStringArray = []
	for filename: String in ["quest.gd", "quest_definition.gd", "quest_objective_definition.gd"]:
		var source: String = FileAccess.get_file_as_string(directory + filename)
		if source.is_empty():
			hits.append(filename + " 读取失败")
		for token: String in ["res://", "get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "randi(", "randf(", "OS."]:
			if token in source:
				hits.append(filename + " " + token)
	_expect(record, "任务代码不访问场景树、全局随机或引擎服务", hits, PackedStringArray())


static func _definition() -> GmgfQuestDefinition:
	var collected: GmgfQuestObjectiveDefinition = GmgfQuestObjectiveDefinition.new()
	collected.id = &"collected"
	collected.event_name = &"gained"
	collected.subject_id = &"chosen"
	collected.target_count = 3
	var location: GmgfQuestObjectiveDefinition = GmgfQuestObjectiveDefinition.new()
	location.id = &"location"
	location.event_name = &"visited"
	var definition: GmgfQuestDefinition = GmgfQuestDefinition.new()
	definition.id = &"sample"
	definition.repeatable = true
	definition.objectives = [collected, location]
	return definition


static func _counts(quest: GmgfQuest) -> Array[int]:
	return [quest.progress(&"collected"), quest.progress(&"location")]


static func _observe_completion(quest: GmgfQuest) -> WeakRef:
	var marker: RefCounted = RefCounted.new()
	quest.completed.connect(func(_id: StringName) -> void: marker.get_instance_id())
	return weakref(marker)


static func _observer_state(quest: GmgfQuest, observed: WeakRef) -> Array:
	# Discard the temporary strong references before the test calls dispose().
	return [observed.get_ref() != null, quest.completed.get_connections().size()]


static func _expect(record: Callable, name: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s，期望=%s" % [name, str(actual), str(expected)])
