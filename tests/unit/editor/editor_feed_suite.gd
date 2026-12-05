extends RefCounted

const EVENT_MODEL: String = "res://addons/gmgf/editor/event_feed_model.gd"
const FSM_MODEL: String = "res://addons/gmgf/editor/fsm_feed_model.gd"
const FIRST: StringName = &"/fixture/first"
const SECOND: StringName = &"/fixture/second"


static func run(record: Callable) -> void:
	var outcomes: Array[bool] = []
	var check: Callable = func(name: String, actual: Variant, expected: Variant) -> void:
		var passed: bool = actual == expected
		outcomes.append(passed)
		record.call(passed, "F056-%s actual=%s expected=%s" % [name, str(actual), str(expected)])
	_check_events(check)
	_check_pause_and_filter(check)
	_check_rate(check)
	_check_machines(check)
	_check_hierarchy(check)
	_check_errors(check)
	_check_replay(check)
	_check_history_window(check)
	_check_source(check)
	var passed: int = outcomes.count(true)
	var failed: int = outcomes.size() - passed
	record.call(passed >= 24 and failed == 0,
		"F056-A17-suite-count preceding_pass=%d preceding_fail=%d min_pass=24" % [passed, failed])


static func _check_events(check: Callable) -> void:
	var feed: GmgfEventFeedModel = GmgfEventFeedModel.new(5)
	check.call("A02-initial-entries", feed.entries().size(), 0)
	feed.record(&"alpha", &"fixture", 10)
	check.call("A02-entry-growth", feed.entries().size(), 1)
	check.call("A02-entry-record", feed.entries(),
		[{"seq": 1, "topic": &"alpha", "source": &"fixture", "tick_us": 10}])
	feed.record(&"beta", &"fixture", 20)
	for index: int in range(2, 7):
		feed.record(&"alpha" if index % 2 == 0 else &"beta", &"fixture", 10 * (index + 1))
	check.call("A02-topic-counts", feed.topic_counts(), {&"alpha": 4, &"beta": 3})
	var state: Dictionary = feed.snapshot()
	check.call("A03-ring-overwrites", [feed.entries().size(), state["overwrites"], state["capacity"]], [5, 2, 5])
	var retained: Array[Dictionary] = feed.entries()
	check.call("A03-ring-order", retained.map(func(row: Dictionary) -> int: return row["seq"]), [3, 4, 5, 6, 7])
	feed.set_filter(&"beta")
	state = feed.snapshot()
	var topics: Array = feed.entries().map(func(row: Dictionary) -> StringName: return row["topic"])
	check.call("A04-filter-view-and-total", [topics, state["filtered"], state["total"]], [[&"beta", &"beta"], 2, 7])
	feed.set_filter(&"")
	check.call("A05-clear-filter", [feed.entries(), feed.snapshot()["filtered"]], [retained, 5])
	retained[0]["topic"] = &"mutated"
	var counts: Dictionary = feed.topic_counts()
	counts[&"alpha"] = 42
	check.call("A05-event-read-copies", [feed.entries()[0]["topic"], feed.topic_counts()[&"alpha"]], [&"alpha", 4])
	var released: WeakRef = weakref(feed)
	feed = null
	check.call("A05-feed-released", released.get_ref() == null, true)


static func _check_pause_and_filter(check: Callable) -> void:
	var feed: GmgfEventFeedModel = GmgfEventFeedModel.new(5)
	feed.record(&"alpha", &"fixture", 10)
	feed.pause()
	feed.record(&"alpha", &"fixture", 20)
	feed.record(&"beta", &"fixture", 30)
	check.call("A06-paused-counts", [feed.is_paused(), feed.entries().size(), feed.topic_counts()],
		[true, 1, {&"alpha": 2, &"beta": 1}])
	feed.resume()
	feed.record(&"beta", &"fixture", 40)
	check.call("A06-resumed-timeline", [feed.is_paused(), feed.entries().size(), feed.snapshot()["dropped"]],
		[false, 2, 2])

	feed.set_filter(&"alpha")
	feed.pause()
	feed.record(&"beta", &"fixture", 50)
	feed.record(&"alpha", &"fixture", 60)
	var state: Dictionary = feed.snapshot()
	check.call("A08-filter-before-pause", [state["total"], state["filtered"], state["filtered_out"], state["dropped"],
		state["events_total"], feed.topic_counts()], [6, 1, 1, 3, 2, {&"alpha": 3, &"beta": 3}])
	feed.resume()
	feed.record(&"beta", &"fixture", 70)
	feed.record(&"alpha", &"fixture", 80)
	state = feed.snapshot()
	check.call("A08-filter-stays-active-after-resume", [state["total"], state["filtered"], state["filtered_out"],
		state["dropped"], state["events_total"], feed.topic_counts()], [8, 2, 2, 3, 3, {&"alpha": 4, &"beta": 4}])
	feed.set_filter(&"")
	feed.record(&"beta", &"fixture", 90)
	check.call("A08-cleared-filter-admits-new-events", [feed.entries().size(), feed.snapshot()["filtered_out"]], [4, 2])


static func _check_rate(check: Callable) -> void:
	var first: Array = _rate_trace()
	var second: Array = _rate_trace()
	check.call("A07-injected-tick-eps", first, [[1, 2, 2, 3, 0], [0, 500_000, 1_000_000, 1_000_000]])
	check.call("A07-deterministic-rate", second, first)


static func _rate_trace() -> Array:
	var feed: GmgfEventFeedModel = GmgfEventFeedModel.new()
	var rates: Array[int] = []
	for tick: int in [0, 500_000, 1_000_000, -1]:
		feed.record(&"alpha", &"fixture", tick)
		rates.append(feed.snapshot()["eps"])
	feed.pause()
	feed.record(&"alpha", &"fixture", 2_000_000)
	rates.append(feed.snapshot()["eps"])
	return [rates, feed.entries().map(func(row: Dictionary) -> int: return row["tick_us"])]


static func _check_machines(check: Callable) -> void:
	var first: GmgfStateMachine = _machine()
	var second: GmgfStateMachine = _machine(&"right")
	var feed: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
	check.call("A09-attach-real-machines", [feed.attach(FIRST, first), feed.attach(SECOND, second), feed.machines()],
		[OK, OK, [FIRST, SECOND]])
	check.call("A09-duplicate-path", feed.attach(FIRST, second), ERR_ALREADY_EXISTS)
	feed.poll()
	check.call("A12-initial-active-paths", feed.current_states(), {FIRST: first.active_path(), SECOND: second.active_path()})
	check.call("A10-queued-trigger", first.request(&"advance").code, GmgfResult.OK)
	feed.poll()
	check.call("A10-poll-does-not-flush", [first.active_path(), feed.transitions().size()], [&"left", 0])
	var result: GmgfResult = first.flush()
	check.call("A10-real-flush", [result.code, result.value.size()], [GmgfResult.OK, 1])
	feed.poll()
	var original: Dictionary = first.history().back()
	var expected: Array[Dictionary] = [{"machine": FIRST, "seq": 1, "from": original["from"],
		"to": original["to"], "trigger": original["trigger"]}]
	check.call("A10-transition-from-native-history", feed.transitions(), expected)
	var counts: Array[int] = []
	for index: int in range(2):
		feed.poll()
		counts.append(feed.transitions().size())
	check.call("A11-idempotent-poll", [counts, feed.transitions()], [[1, 1], expected])
	check.call("A12-active-path-changed", [feed.current_states(), first.active_path()],
		[{FIRST: &"right", SECOND: &"right"}, &"right"])
	var edited: Array[Dictionary] = feed.transitions()
	edited[0]["from"] = &"mutated"
	check.call("A11-transition-read-copy", feed.transitions(), expected)

	var released: WeakRef = weakref(first)
	first = null
	feed.poll()
	check.call("A09-released-machine-pruned", [released.get_ref() == null, feed.machines(), feed.current_states()],
		[true, [SECOND], {SECOND: &"right"}])
	feed.detach(SECOND)
	check.call("A09-detach-clears-current-state", [feed.machines(), feed.current_states(), feed.transitions().size()], [[], {}, 1])


static func _check_hierarchy(check: Callable) -> void:
	var root: GmgfStateMachine = GmgfStateMachine.new()
	var child: GmgfStateMachine = GmgfStateMachine.new()
	var branch: GmgfState = GmgfState.new()
	child.add_state(&"left", GmgfState.new())
	child.add_state(&"right", GmgfState.new())
	child.add_transition(GmgfTransition.create(&"left", &"right", &"advance"))
	branch.set_child_machine(child, &"left")
	root.add_state(&"branch", branch)
	root.start(&"branch")
	var feed: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
	feed.attach(FIRST, root)
	feed.poll()
	var initial_path: StringName = feed.current_states().get(FIRST, &"")
	child.request(&"advance")
	var result: GmgfResult = root.flush()
	feed.poll()
	check.call("A12-hierarchical-active-path", [result.code, initial_path, feed.current_states().get(FIRST),
		root.active_path(), root.current()], [GmgfResult.OK, &"branch.left", &"branch.right", &"branch.right", &"branch"])


static func _check_errors(check: Callable) -> void:
	var feed: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
	var machine: GmgfStateMachine = _machine()
	check.call("A14-attach-null", [feed.attach(FIRST, null), feed.machines()], [ERR_DOES_NOT_EXIST, []])
	var freed: Object = Object.new()
	freed.free()
	check.call("A14-attach-freed", [feed.attach(FIRST, freed), feed.machines()], [ERR_DOES_NOT_EXIST, []])
	check.call("A14-attach-wrong-type", feed.attach(FIRST, RefCounted.new()), ERR_INVALID_PARAMETER)
	check.call("A14-attach-scalar", feed.attach(FIRST, 42), ERR_INVALID_PARAMETER)
	check.call("A14-attach-empty-path", feed.attach(&"", machine), ERR_INVALID_PARAMETER)
	check.call("A13-attach-guard-fixture", feed.attach(FIRST, machine), OK)
	check.call("A13-queue-guarded-trigger", machine.request(&"blocked").code, GmgfResult.OK)
	machine.tick(0.0)
	feed.poll()
	var guard: GmgfDiagnostic = machine.last_errors().front()
	var guard_line: String = "%s: %s [%s] %s" % [FIRST, guard.code, guard.subject, guard.message]
	check.call("A13-guard-rejection", [guard.code, feed.errors(), feed.transitions(), machine.active_path()],
		[GmgfStateMachine.GUARD_REJECTED, [guard_line], [], &"left"])
	var result: GmgfResult = machine.add_transition(GmgfTransition.create(&"left", &"absent", &"invalid"))
	var unknown: GmgfDiagnostic = result.errors.front()
	var unknown_line: String = "%s: %s [%s] %s" % [FIRST, unknown.code, unknown.subject, unknown.message]
	check.call("A13-unknown-state-result", [result.code, feed.observe_result(FIRST, result)],
		[GmgfStateMachine.UNKNOWN_TRANSITION_STATE, OK])
	feed.poll()
	check.call("A13-combined-native-errors", feed.errors(), [guard_line, unknown_line])
	machine.tick(0.0)
	feed.poll()
	check.call("A13-latest-frame-errors", feed.errors(), [unknown_line])
	check.call("A13-clear-result-errors", [feed.observe_result(FIRST, machine.flush()), feed.errors()], [OK, []])


static func _check_replay(check: Callable) -> void:
	var first: Array = _machine_trace()
	var second: Array = _machine_trace()
	var expected: Array[Dictionary] = [
		{"machine": FIRST, "from": &"left", "to": &"right", "trigger": &"advance", "seq": 1},
		{"machine": SECOND, "from": &"right", "to": &"left", "trigger": &"return", "seq": 2},
		{"machine": FIRST, "from": &"right", "to": &"left", "trigger": &"return", "seq": 3},
	]
	check.call("A15-replay-transitions", first, [expected, {FIRST: &"left", SECOND: &"left"}, []])
	check.call("A15-deterministic-poll", second, first)


static func _machine_trace() -> Array:
	var first: GmgfStateMachine = _machine()
	var second: GmgfStateMachine = _machine(&"right")
	var feed: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
	feed.attach(FIRST, first)
	feed.attach(SECOND, second)
	second.request(&"return")
	second.flush()
	first.request(&"advance")
	first.flush()
	feed.poll()
	first.request(&"return")
	first.flush()
	feed.poll()
	return [feed.transitions(), feed.current_states(), feed.errors()]


static func _check_history_window(check: Callable) -> void:
	var machine: GmgfStateMachine = _machine()
	var feed: GmgfFsmFeedModel = GmgfFsmFeedModel.new(3)
	feed.attach(FIRST, machine)
	var codes: Array[StringName] = []
	for index: int in range(33):
		var trigger: StringName = StringName("loop_%d" % index)
		codes.append(machine.add_transition(GmgfTransition.create(&"left", &"left", trigger), true).code)
		codes.append(machine.request(trigger).code)
		codes.append(machine.flush().code)
		if index == 31:
			feed.poll()
	check.call("A10-native-window-fixture", [codes.count(GmgfResult.OK), codes.size(), machine.history().size()], [99, 99, 32])
	feed.poll()
	var rows: Array[Dictionary] = feed.transitions()
	check.call("A10-native-window-overlap", [rows.map(func(row: Dictionary) -> StringName: return row["trigger"]),
		rows.map(func(row: Dictionary) -> int: return row["seq"])], [[&"loop_30", &"loop_31", &"loop_32"], [31, 32, 33]])
	feed.poll()
	check.call("A11-wrapped-window-idempotent", feed.transitions(), rows)


static func _machine(initial: StringName = &"left") -> GmgfStateMachine:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	machine.add_state(&"left", GmgfState.new())
	machine.add_state(&"right", GmgfState.new())
	machine.add_transition(GmgfTransition.create(&"left", &"right", &"advance"))
	machine.add_transition(GmgfTransition.create(&"right", &"left", &"return"))
	var reject: Callable = func(_context: Variant) -> bool: return false
	machine.add_transition(GmgfTransition.create(&"left", &"right", &"blocked", reject))
	machine.start(initial)
	return machine


static func _check_source(check: Callable) -> void:
	var event_source: String = FileAccess.get_file_as_string(EVENT_MODEL)
	var inspector_types: Array[String] = _source_matches(RegEx.create_from_string("\\bGmgfInspectorModel\\b"), event_source)
	check.call("A01-inspector-reuse", [inspector_types, event_source.contains("_inspector.record_event("),
		event_source.contains("_inspector.timeline("), event_source.contains("_inspector.snapshot(")],
		[["GmgfInspectorModel", "GmgfInspectorModel"], true, true, true])
	var forbidden: RegEx = RegEx.create_from_string(
		"res://|\\b(?:EditorPlugin|EditorInterface|get_tree|SceneTree|AudioServer|Input|ResourceLoader|Time|OS)\\b")
	var sample: String = 'extends EditorPlugin\nvar path = "res://fixture"\nget_tree()\nEditorInterface'
	check.call("A16-source-scan-positive-control", _source_matches(forbidden, sample),
		["EditorPlugin", "res://", "get_tree", "EditorInterface"])
	for path: String in [EVENT_MODEL, FSM_MODEL]:
		var source: String = FileAccess.get_file_as_string(path)
		check.call("A16-model-source-boundaries", [path, not source.is_empty(), _source_matches(forbidden, source)],
			[path, true, []])


static func _source_matches(pattern: RegEx, source: String) -> Array[String]:
	var matches: Array[String] = []
	for match_result: RegExMatch in pattern.search_all(source):
		matches.append(match_result.get_string())
	return matches
