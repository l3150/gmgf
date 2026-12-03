extends RefCounted

const EventObserver = preload("res://tests/support/inspector_fixtures/event_observer.gd")
const DEBUG_PATH: String = "res://addons/gmgf/debug"
const TOPIC: StringName = &"inspector.sample"
const SOURCE: StringName = &"test_source"
const EMPTY_SNAPSHOT := {
	"modules": 0, "services": 0, "events_total": 0, "eps": 0, "errors": 0,
	"timeline_size": 0, "overwrites": 0, "capacity": 200,
}


class TestClock extends RefCounted:
	var now_us: int = 5_000_000
	var reads: int = 0

	func read() -> int:
		reads += 1
		return now_us


## 通过无头对象验证模型、面板绑定和真实领域通知。
static func run(record: Callable) -> void:
	_check_counters(record)
	_check_ring(record)
	_check_clock(record)
	_check_panel(record)
	_check_resources(record)
	_check_event_bus(record)


static func _check_counters(record: Callable) -> void:
	var model: GmgfInspectorModel = GmgfInspectorModel.new()
	var standalone: Object = model
	_equal(record, standalone is RefCounted, true, "model 直接构造为 RefCounted")
	_equal(record, standalone is Node, false, "model 没有场景节点身份")
	_equal(record, model.snapshot(), EMPTY_SNAPSHOT, "初始完整快照")
	_equal(record, model.timeline(), [], "初始时间线")

	model.record_event(TOPIC, SOURCE, 17)
	var first: Array[Dictionary] = model.timeline()
	_equal(record, model.snapshot()["timeline_size"], 1, "单次记录后的时间线长度")
	_equal(record, model.events_total(), 1, "单次记录后的事件总量")
	_equal(record, first[0], {"seq": 1, "topic": TOPIC, "source": SOURCE, "tick_us": 17},
		"首条记录的序号、主题、来源和时间")
	model.record_event(TOPIC, SOURCE, 10)
	model.record_event(TOPIC, SOURCE, 30)
	var sequence: Array[int] = []
	for entry: Dictionary in model.timeline():
		sequence.append(entry["seq"])
	_equal(record, sequence, [1, 2, 3], "时间戳乱序时序号仍按写入顺序递增")

	for code: StringName in [&"timeout", &"timeout", &"invalid"]:
		model.record_error(code)
	_equal(record, model.error_count(), 3, "三次异常计数含重复错误码")
	_equal(record, model.events_total(), 3, "记录异常后事件总量")
	model.set_module_count(7)
	_equal(record, model.module_count(), 7, "当前运行模块数")
	_equal(record, model.snapshot()["modules"], 7, "快照的运行模块数")
	_equal(record, model.snapshot()["errors"], 3, "快照的异常数")
	model.set_module_count(-1)
	_equal(record, model.module_count(), 0, "负数模块计数按零处理")
	model.set_module_count(7)
	model.set_service_count(8)
	model.clear()
	_equal(record, model.service_count(), 0, "清空后的服务数")
	_equal(record, model.snapshot(), EMPTY_SNAPSHOT, "清空后的完整快照")
	_equal(record, model.timeline(), [], "清空后的时间线")
	model.record_event(TOPIC, SOURCE, 17)
	_equal(record, model.timeline()[0]["seq"], 1, "清空后序号重新从 1 开始")


static func _check_ring(record: Callable) -> void:
	var model: GmgfInspectorModel = GmgfInspectorModel.new()
	for index: int in range(250):
		model.record_event(StringName("topic_%d" % (index + 1)), SOURCE, index)
	var timeline: Array[Dictionary] = model.timeline()
	_equal(record, timeline.size(), 200, "写入 250 条后的时间线长度")
	_equal(record, model.snapshot()["timeline_size"], 200, "环形缓冲快照长度")
	_equal(record, model.events_total(), 250, "写入 250 条后的累计总量")
	_equal(record, model.snapshot()["events_total"], 250, "环形缓冲快照累计总量")
	_equal(record, model.overwrites(), 50, "环形缓冲覆盖条数")
	_equal(record, model.snapshot()["overwrites"], 50, "快照覆盖条数")
	_equal(record, timeline[0]["seq"], 51, "环形缓冲最旧序号")
	_equal(record, timeline[199], {"seq": 250, "topic": &"topic_250", "source": SOURCE, "tick_us": 249},
		"环形缓冲最新记录")
	var order_is_contiguous: bool = true
	for index: int in range(timeline.size()):
		if timeline[index]["seq"] != 51 + index:
			order_is_contiguous = false
			break
	_equal(record, order_is_contiguous, true, "全部 200 条记录按顺序读出")
	timeline[0]["topic"] = &"changed"
	timeline[0]["seq"] = -1
	timeline.pop_back()
	var original: Array[Dictionary] = model.timeline()
	_equal(record, original[0], {"seq": 51, "topic": &"topic_51", "source": SOURCE, "tick_us": 50},
		"外部修改字典后内部首条记录")
	_equal(record, original.size(), 200, "外部删除数组元素后内部长度")
	model.clear()
	_equal(record, model.snapshot(), EMPTY_SNAPSHOT, "覆盖过的 model 清空后全部计数")

	var single: GmgfInspectorModel = GmgfInspectorModel.new(1)
	for index: int in range(3):
		single.record_event(TOPIC, SOURCE, index)
	_equal(record, single.timeline(), [{"seq": 3, "topic": TOPIC, "source": SOURCE, "tick_us": 2}],
		"容量 1 只保留最近一条")
	_equal(record, single.overwrites(), 2, "容量 1 写入三条后的覆盖数")
	_equal(record, single.events_total(), 3, "容量 1 写入三条后的累计量")
	single.clear()
	_equal(record, single.snapshot()["capacity"], 1, "清空后仍保留自定义容量")
	_equal(record, GmgfInspectorModel.new(0).snapshot()["capacity"], 1, "容量下限")


static func _check_clock(record: Callable) -> void:
	var clock: TestClock = TestClock.new()
	var model: GmgfInspectorModel = GmgfInspectorModel.new(200, clock.read)
	var old: GmgfInspectorModel = GmgfInspectorModel.new(200, clock.read)
	for index: int in range(10):
		model.record_event(TOPIC, SOURCE, clock.now_us - index)
		old.record_event(TOPIC, SOURCE, clock.now_us - 2_000_000 - index)
	_equal(record, clock.reads, 0, "显式传入 20 个时间戳时的时钟调用次数")
	_equal(record, model.timeline()[9]["tick_us"], 4_999_991, "保存调用方提供的微秒值")
	_equal(record, model.events_per_second(), 10, "同一秒内的 10 条事件速率")
	_equal(record, old.events_per_second(), 0, "两秒前的 10 条事件速率")
	_equal(record, model.snapshot()["eps"], 10, "快照的一秒速率")
	_equal(record, model.events_per_second(), 10, "时钟未推进时重复查询仍得到相同速率")
	_equal(record, model.events_per_second(5), 5, "五微秒窗口的条数")
	_equal(record, model.events_per_second(0), 0, "零窗口的条数")
	_equal(record, model.events_per_second(-1), 0, "负窗口的条数")
	model.record_event(TOPIC, SOURCE, clock.now_us + 1)
	_equal(record, model.events_per_second(), 10, "未来事件尚未进入窗口")
	clock.now_us += 1_000_001
	_equal(record, model.events_per_second(), 0, "模拟时钟推进后窗口滑动")
	var reads_before: int = clock.reads
	model.record_event(TOPIC, SOURCE)
	_equal(record, clock.reads - reads_before, 1, "时间戳缺省时读取一次时钟")
	_equal(record, model.timeline().back()["tick_us"], clock.now_us, "缺省记录读取注入时钟")
	_equal(record, model.events_per_second(), 1, "缺省记录计入当前窗口")

	var live: GmgfInspectorModel = GmgfInspectorModel.new()
	var before: int = Time.get_ticks_usec()
	live.record_event(TOPIC, SOURCE)
	var after: int = Time.get_ticks_usec()
	var stamp: int = live.timeline()[0]["tick_us"]
	record.call(before <= stamp and stamp <= after,
		"默认记录使用引擎单调时钟，区间 [%d, %d]，记录 %d" % [before, after, stamp])


static func _check_panel(record: Callable) -> void:
	var clock: TestClock = TestClock.new()
	var model: GmgfInspectorModel = GmgfInspectorModel.new(200, clock.read)
	var panel: GmgfInspectorPanel = GmgfInspectorPanel.new(model)
	var content: VBoxContainer = panel.get_node(^"Inspector/Content") as VBoxContainer
	var rows: VBoxContainer = content.get_node(^"TimelineRows") as VBoxContainer
	_equal(record, panel.is_inside_tree(), false, "面板可在进树前完成构造和绑定")
	_equal(record, rows.get_child_count(), 5, "时间线容器有五行")
	_equal(record, _label_text(content, ^"Modules"), "运行模块  0", "模块标题和初始读数")
	_equal(record, _label_text(content, ^"EventsPerSecond"), "事件每秒  0", "速率标题和初始读数")
	_equal(record, _label_text(content, ^"Errors"), "异常  0", "异常标题和初始读数")
	_equal(record, _label_text(content, ^"Services"), "服务  0", "服务标题和初始读数")
	_equal(record, _label_text(content, ^"TimelineTitle"), "事件追踪", "时间线标题")

	model.set_module_count(7)
	model.set_service_count(8)
	model.record_error(&"sample_error")
	for index: int in range(5):
		model.record_event(StringName("topic_%d" % (index + 1)), SOURCE, clock.now_us)
	var before: Dictionary = model.snapshot()
	var earlier_timeline: Array[Dictionary] = model.timeline()
	_equal(record, _label_text(content, ^"EventsPerSecond"), "事件每秒  0", "外部刷新前文字未变")
	panel.refresh()
	_equal(record, _label_text(content, ^"Modules"), "运行模块  7", "刷新后的模块读数")
	_equal(record, _label_text(content, ^"EventsPerSecond"), "事件每秒  5", "刷新后的五条每秒读数")
	_equal(record, _label_text(content, ^"Errors"), "异常  1", "刷新后的异常读数")
	_equal(record, _label_text(content, ^"Services"), "服务  8", "刷新后的服务读数")
	_equal(record, _label_text(rows, ^"Event1"), "1  topic_1  test_source", "时间线第一行的序号、主题和来源")
	_equal(record, _label_text(rows, ^"Event5"), "5  topic_5  test_source", "时间线第五行的序号、主题和来源")
	_equal(record, model.snapshot(), before, "刷新前后的完整快照")
	_equal(record, model.timeline(), earlier_timeline, "刷新前后的时间线")

	model.record_event(&"topic_6", SOURCE, clock.now_us)
	panel.refresh()
	_equal(record, _label_text(rows, ^"Event1"), "2  topic_2  test_source", "超过五行后最旧可见记录")
	_equal(record, _label_text(rows, ^"Event5"), "6  topic_6  test_source", "超过五行后最新可见记录")

	var detached: GmgfInspectorPanel = GmgfInspectorPanel.new(null)
	detached.refresh()
	var detached_content: VBoxContainer = detached.get_node(^"Inspector/Content") as VBoxContainer
	_check_placeholders(record, detached_content)
	detached.free()

	panel.bind(null)
	_check_placeholders(record, content)
	_equal(record, _label_text(rows, ^"Event1"), "", "解绑后清掉先前的时间线")
	panel.bind(model)
	_equal(record, _label_text(content, ^"EventsPerSecond"), "事件每秒  6", "重新绑定立即读到现值")
	model = null
	panel.refresh()
	_equal(record, _label_text(content, ^"EventsPerSecond"), "事件每秒  -", "调用方释放 model 后的占位")
	panel.free()


static func _check_placeholders(record: Callable, content: VBoxContainer) -> void:
	_equal(record, _label_text(content, ^"Modules"), "运行模块  -", "无 model 的模块占位")
	_equal(record, _label_text(content, ^"EventsPerSecond"), "事件每秒  -", "无 model 的速率占位")
	_equal(record, _label_text(content, ^"Errors"), "异常  -", "无 model 的异常占位")
	_equal(record, _label_text(content, ^"Services"), "服务  -", "无 model 的服务占位")
	_equal(record, _label_text(content, ^"TimelineTitle"), "事件追踪  -", "无 model 的时间线占位")


static func _check_resources(record: Callable) -> void:
	var files: PackedStringArray = _list_files(DEBUG_PATH)
	var scenes: PackedStringArray = []
	var external_refs: PackedStringArray = []
	for path: String in files:
		if path.get_extension() == "tscn":
			scenes.append(path)
		if path.get_extension() == "gd":
			var source: String = FileAccess.get_file_as_string(path)
			if source.contains("res://"):
				external_refs.append(path)
	print("INFO Inspector 目录文件：", files)
	_equal(record, files.has(DEBUG_PATH.path_join("inspector_panel.gd")), true, "目录列出面板脚本")
	_equal(record, scenes, PackedStringArray(), "面板目录内的场景文件")
	_equal(record, external_refs, PackedStringArray(), "面板脚本引用的外部资源路径")


static func _list_files(directory: String) -> PackedStringArray:
	var paths: PackedStringArray = []
	for name: String in DirAccess.get_files_at(directory):
		paths.append(directory.path_join(name))
	for name: String in DirAccess.get_directories_at(directory):
		paths.append_array(_list_files(directory.path_join(name)))
	return paths


static func _check_event_bus(record: Callable) -> void:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var model: GmgfInspectorModel = GmgfInspectorModel.new()
	var token: int = EventObserver.subscribe(bus, TOPIC, SOURCE, model)
	_equal(record, model.events_total(), 0, "订阅后发布前的事件总量")
	_equal(record, bus.publish(TOPIC, {"value": 7}), OK, "真实 EventBus 发布已提交的事实")
	_equal(record, model.events_total(), 1, "真实发布经订阅后写入的事件总量")
	var entry: Dictionary = model.timeline()[0]
	_equal(record, [entry["seq"], entry["topic"], entry["source"]], [1, TOPIC, SOURCE],
		"真实事件写入的序号、主题与来源")
	_equal(record, bus.trace_lines().size(), 1, "订阅处理完成后总线仅有原发布记录")
	_equal(record, bus.publish(&"inspector.other"), OK, "发布另一主题")
	_equal(record, model.events_total(), 1, "其他主题没有写入观察记录")
	_equal(record, bus.unsubscribe(token), true, "释放适配器的总线订阅")
	_equal(record, bus.publish(TOPIC), OK, "清理订阅后再次发布")
	_equal(record, model.events_total(), 1, "释放订阅后的累计事件总量")


static func _label_text(parent: Node, path: NodePath) -> String:
	var label: Label = parent.get_node(path) as Label
	return label.text


static func _equal(record: Callable, actual: Variant, expected: Variant, observation: String) -> void:
	record.call(actual == expected, "%s（实际 %s，期望 %s）" % [observation, str(actual), str(expected)])
