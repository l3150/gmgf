extends RefCounted
## F063：数据所有权（组合场景）。health 是唯一写入者，attribute 是上限权威，
## reader 是只读消费者。每条正向断言都配一条能真正失败的对照：
## 内联 fixture 文本（不写盘）或故意写坏的本地子类。

const CURRENT: StringName = &"health"
const MAXIMUM: StringName = &"max_health"
const COMPONENT_PATH: String = "addons/gmgf/gameplay/health/health_component.gd"
const READER_PATH: String = "addons/gmgf/gameplay/health/health_reader.gd"
const RUNNER_PATH: String = "tests/run.gd"
const SUITE_PATH: String = "tests/unit/health/health_ownership_suite.gd"
const ReaderScript = preload("res://addons/gmgf/gameplay/health/health_reader.gd")

## 夹具：另一个模块自己缓存第二份生命值（应被判违规）。
const FIXTURE_OTHER_MODULE: String = """extends RefCounted
var _health: float = 10.0

func _apply_damage(_amount: float) -> void:
	_health = 1.0
"""

## 夹具：同一个模块的干净版本（不应被判违规）。
const FIXTURE_CLEAN_MODULE: String = """extends RefCounted
var _health: float = 10.0

func _apply_damage(_amount: float) -> void:
	pass
"""

## 夹具：`_health` 只是模块引用，不是数值状态（不应被判违规）。
const FIXTURE_REFERENCE_MODULE: String = """extends RefCounted
var _health: Assembly.HealthModule

func _setup(entry: GmgfStartResult.Entry) -> void:
	_health = entry.get_service(&"health") as Assembly.HealthModule
"""

## 夹具：reader 自己写 `_health`（应被判违规）。
const FIXTURE_READER_WRITE: String = """extends RefCounted

func _on_health_changed(event: GmgfEvent) -> void:
	_health = event.payload["current_health"]
"""

## 夹具：重算改成读权威缓存（对应 D22）。
const FIXTURE_RECOMPUTE_CACHE: String = """static func recompute(attributes: GmgfAttributeSet, health: GmgfHealthComponent) -> float:
	return health.current_health()
"""


## 反向对照：verify() 恒 ok 且不计数的子类。
class AlwaysOkHealth extends "res://addons/gmgf/gameplay/health/health_component.gd":
	func verify(expected: float) -> Dictionary:
		return {"ok": true, "expected": expected, "actual": current_health(), "mismatch_total": 0}


## 反向对照：在回调里绕开 API 回写权威的 reader。
class WritingReader extends "res://addons/gmgf/gameplay/health/health_reader.gd":
	func _on_health_changed(event: GmgfEvent) -> void:
		super._on_health_changed(event)
		var authority: GmgfHealthComponent = _authority
		if authority != null:
			authority.set("_health", event.payload.get("current_health", 0.0) - 1.0)


## 组合夹具：attribute 保存数据（health 原始值 / max_health），health 是运行时权威。
class Rig extends RefCounted:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var bus: GmgfEventBus = GmgfEventBus.new()
	var health: GmgfHealthComponent
	var events: Array[GmgfEvent] = []

	func _init(maximum: float = 20.0, initial: float = 10.0, health_factory: Callable = Callable()) -> void:
		health = health_factory.call() if health_factory.is_valid() else GmgfHealthComponent.new()
		var current: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
		current.id = CURRENT
		current.default_value = initial
		current.minimum = -1000.0
		current.maximum = 1000.0
		attributes.declare(current)
		var ceiling: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
		ceiling.id = MAXIMUM
		ceiling.default_value = maximum
		ceiling.minimum = 0.0
		ceiling.maximum = 1000.0
		attributes.declare(ceiling)
		health.bind_events(bus)
		health.configure(attributes, MAXIMUM, initial)
		var observed: Array[GmgfEvent] = events
		health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(event: GmgfEvent) -> void: observed.append(event))

	## 测试侧同步「数据」后调用真实 API。
	func heal(amount: float) -> Error:
		attributes.set_base(CURRENT, health.current_health() + amount)
		return health.heal(amount, &"test_heal")

	func damage(amount: float) -> Error:
		attributes.set_base(CURRENT, health.current_health() - amount)
		return health.apply_damage(amount, &"test_damage")

	func revive(value: float) -> Error:
		attributes.set_base(CURRENT, value)
		return health.revive(value, &"test_revive")

	func apply_maximum(value: float) -> Error:
		var written: Error = attributes.set_base(MAXIMUM, value)
		return health.refresh_maximum(&"test_maximum") if written == OK else written

	func close() -> void:
		health.dispose()
		bus.dispose()
		attributes.dispose()


## 真实载荷来源：每次事件由 authority 现场构造并发布。
class LivePayloadAdapter extends RefCounted:
	var rig: Rig
	var last: Dictionary = {}

	func _init(source: Rig) -> void:
		rig = source

	func change(value: float) -> Dictionary:
		rig.attributes.set_base(CURRENT, value)
		rig.health.heal(value - rig.health.current_health(), &"payload")
		last = rig.events.back().payload
		return last

	func authority_value() -> float:
		return rig.health.current_health()

	func verify_value(expected: float) -> bool:
		return rig.health.verify(expected)["ok"]

	func last_size() -> int:
		return last.size()


## 反向对照：复用同一个字典发布，等于把内部状态直接交给订阅者。
class SharedPayloadAdapter extends RefCounted:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var shared: Dictionary = {"current_health": 10.0, "maximum_health": 20.0}

	func change(value: float) -> Dictionary:
		shared["current_health"] = value
		bus.publish(GmgfHealthComponent.HEALTH_CHANGED, shared)
		return shared

	func authority_value() -> float:
		return shared["current_health"]

	func verify_value(expected: float) -> bool:
		return expected == shared["current_health"]


static func run(record: Callable) -> void:
	_check_single_writer(record)
	_check_internal_write_sites(record)
	_check_scanner_controls(record)
	_check_reader_shape(record)
	_check_maximum_authority(record)
	_check_payload_freshness(record)
	_check_recompute(record)
	_check_operation_drift(record)
	_check_orderings(record)
	_check_bounds(record)
	_check_explain_evidence(record)
	_check_same_frame(record)
	_check_reader_lifecycle(record)
	_check_disposal_orders(record)
	_check_tamper(record)
	_check_rebuild(record)
	_check_reverse_controls(record)
	_check_registration(record)


# === A 唯一写入者 ===

static func _check_single_writer(record: Callable) -> void:
	var files: Dictionary[String, String] = {}
	for root: String in ["res://addons", "res://tests", "res://examples"]:
		_collect(root, files)
	var writers: Array[String] = []
	var references: Dictionary[String, String] = {}
	for path: String in files:
		var hits: Array[String] = _shadow_hits(files[path])
		if hits.is_empty():
			continue
		var declared: String = _declared_type(files[path])
		var label: String = path.trim_prefix("res://")
		if declared.is_empty() or declared == "float":
			for function_name: String in hits:
				writers.append("%s %s" % [label, function_name])
		else:
			for function_name: String in hits:
				references["%s %s" % [label, function_name]] = declared
	writers.sort()
	_expect(record, "F063-A1-single-writer %d files" % files.size(), writers, [
		"addons/gmgf/gameplay/health/health_component.gd _commit",
		"addons/gmgf/gameplay/health/health_component.gd configure",
		"addons/gmgf/gameplay/health/health_component.gd dispose",
	])
	var reference_ok: bool = true
	for row: String in references:
		if references[row] == "float" or references[row].is_empty():
			reference_ok = false
	_expect(record, "F063-A1b-reference-writes-are-not-health-state", [reference_ok, references.size(), references],
		[true, 2, {"examples/card_demo/match.gd close": "Assembly", "examples/card_demo/match.gd setup": "Assembly"}])


static func _check_internal_write_sites(record: Callable) -> void:
	var source: String = FileAccess.get_file_as_string("res://" + COMPONENT_PATH)
	var sites: Array[String] = _shadow_hits(source)
	var declarations: int = _declarations(source, "_health")
	_expect(record, "F063-A2-write-paths-unchanged", [sites, declarations],
		[["_commit", "configure", "dispose"], 1])


static func _check_scanner_controls(record: Callable) -> void:
	_expect(record, "F063-A3-fixture-positive-control",
		[_shadow_hits(FIXTURE_CLEAN_MODULE), _shadow_hits(FIXTURE_OTHER_MODULE), _declared_type(FIXTURE_OTHER_MODULE)],
		[[], ["_apply_damage"], "float"])
	_expect(record, "F063-A3b-fixture-reference-not-flagged",
		[_shadow_violations(FIXTURE_REFERENCE_MODULE), _declared_type(FIXTURE_REFERENCE_MODULE)],
		[[], "Assembly"])


static func _check_reader_shape(record: Callable) -> void:
	var source: String = FileAccess.get_file_as_string("res://" + READER_PATH)
	var current_writes: Array[String] = _assignment_sites(source, "_current_health")
	var setters: Array[String] = _setter_definitions(source)
	_expect(record, "F063-A4-reader-no-writable-health",
		[_shadow_hits(source), current_writes, setters], [[], [], []])
	_expect(record, "F063-A4b-reader-only-caches-last",
		[_field_names(source), _assignment_sites(source, "_last").size() > 0],
		[["_authority", "_bus", "_disposed", "_last", "_last_maximum", "_received", "_token"], true])


static func _check_maximum_authority(record: Callable) -> void:
	var source: String = FileAccess.get_file_as_string("res://" + COMPONENT_PATH)
	var forbidden: Array[String] = []
	for token: String in ["modifier", "Operation", ".base", "base +"]:
		if _stripped(source).contains(token):
			forbidden.append(token)
	_expect(record, "F063-A5-maximum-authority-in-attribute",
		[forbidden, _occurrences(source, "get_value(")], [[], 2])


static func _check_payload_freshness(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var adapter: LivePayloadAdapter = LivePayloadAdapter.new(rig)
	var before: int = rig.health.mismatch_total()
	var fresh: bool = _payload_independence(adapter)
	var stable: bool = rig.health.mismatch_total() == before and rig.health.verify(rig.health.current_health())["ok"]
	_expect(record, "F063-A6-payload-built-per-event",
		[fresh, stable, adapter.authority_value(), adapter.last_size()], [true, true, 17.5, 5])
	rig.close()


# === B 可重算 ===

static func _check_recompute(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var expected: float = clampf(rig.attributes.get_value(CURRENT), 0.0, rig.attributes.get_value(MAXIMUM))
	_expect(record, "F063-B7-recompute-matches-runtime", [expected, _recompute(rig.attributes, rig.health), rig.health.current_health()],
		[10.0, 10.0, 10.0])


static func _check_operation_drift(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var steps: Array = []
	for operation: Callable in [
		func() -> Error: return rig.heal(2.5),
		func() -> Error: return rig.damage(4.0),
		func() -> Error: return rig.heal(1.25),
	]:
		steps.append([operation.call(), _recompute(rig.attributes, rig.health), rig.health.current_health()])
	_expect(record, "F063-B8-three-ops-no-drift", steps, [[OK, 12.5, 12.5], [OK, 8.5, 8.5], [OK, 9.75, 9.75]])


static func _check_orderings(record: Callable) -> void:
	var refresh_first: Rig = Rig.new(20.0, 10.0)
	var earliest: Error = refresh_first.apply_maximum(24.0)
	var then_healed: Error = refresh_first.heal(5.0)
	_expect(record, "F063-B9-refresh-then-event",
		[earliest, then_healed, _recompute(refresh_first.attributes, refresh_first.health),
			refresh_first.health.current_health(), refresh_first.health.maximum_health()],
		[OK, OK, 15.0, 15.0, 24.0])
	var event_first: Rig = Rig.new(20.0, 10.0)
	var pending: Error = event_first.attributes.set_base(MAXIMUM, 24.0)
	var healed: Error = event_first.heal(5.0)
	var refreshed: Error = event_first.health.refresh_maximum(&"late")
	_expect(record, "F063-B9-event-then-refresh",
		[pending, healed, refreshed, _recompute(event_first.attributes, event_first.health),
			event_first.health.current_health(), event_first.health.maximum_health()],
		[OK, OK, OK, 15.0, 15.0, 24.0])
	var clipping: Rig = Rig.new(20.0, 18.0)
	var lowered: Error = clipping.apply_maximum(12.0)
	_expect(record, "F063-B9b-lowered-maximum-clips",
		[lowered, _recompute(clipping.attributes, clipping.health), clipping.health.current_health()],
		[OK, 12.0, 12.0])


static func _check_bounds(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var lethal: Error = rig.damage(100.0)
	var dead_row: Array = [_recompute(rig.attributes, rig.health), rig.health.current_health(), rig.health.is_dead()]
	var revived: Error = rig.revive(6.25)
	var alive_row: Array = [_recompute(rig.attributes, rig.health), rig.health.current_health(), rig.health.is_dead()]
	var finished: Error = rig.damage(6.25)
	var final_row: Array = [_recompute(rig.attributes, rig.health), rig.health.current_health()]
	_expect(record, "F063-B10-death-and-revive-bounds",
		[lethal, dead_row, revived, alive_row, finished, final_row],
		[OK, [0.0, 0.0, true], OK, [6.25, 6.25, false], OK, [0.0, 0.0]])


static func _check_explain_evidence(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var current: Dictionary = rig.attributes.explain(CURRENT)
	var ceiling: Dictionary = rig.attributes.explain(MAXIMUM)
	_expect(record, "F063-B11-explain-public-readonly",
		[current.get("base"), current.get("steps"), current.get("value"), ceiling.get("base"), ceiling.get("value")],
		[10.0, [], 10.0, 20.0, 20.0])
	var block: String = _block("res://" + SUITE_PATH, "# RECOMPUTE:BEGIN", "# RECOMPUTE:END")
	var leaks: Array[String] = []
	for token: String in ["current_health", ".read(", "_health"]:
		if block.contains(token):
			leaks.append(token)
	_expect(record, "F063-B11b-recompute-reads-no-cache",
		[block.length() > 0, leaks, _recompute_purity(_recompute)], [true, [], true])


# === C 组合一致 ===

static func _check_same_frame(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var reader: Variant = ReaderScript.new()
	var second: Variant = ReaderScript.new()
	reader.bind(rig.health, rig.bus)
	second.bind(rig.health, rig.bus)
	rig.heal(2.5)
	var payload: Dictionary = rig.events.back().payload
	_expect(record, "F063-C12-same-frame-three-values",
		[rig.health.current_health(), reader.read(), payload["current_health"]], [12.5, 12.5, 12.5])
	_expect(record, "F063-C15-two-readers",
		[reader.received_count(), second.received_count(), reader.read(), second.read(), rig.health.verify(12.5)["ok"]],
		[1, 1, 12.5, 12.5, true])
	var closed: Error = reader.dispose()
	_expect(record, "F063-C13-consumer-dispose-keeps-authority",
		[closed, rig.health.current_health(), rig.health.verify(12.5)["ok"], is_nan(reader.read()), reader.received_count(), second.received_count()],
		[OK, 12.5, true, true, 1, 1])
	_expect(record, "F063-C13b-shared-readonly-check",
		_read_only_check(func() -> RefCounted: return ReaderScript.new()), true)
	var nested: Array[Error] = []
	rig.health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(_event: GmgfEvent) -> void:
		nested.append(rig.health.heal(1.0, &"nested"))
	)
	rig.heal(1.0)
	_expect(record, "F063-C16-reentrant-heal-rejected",
		[nested, rig.health.current_health(), rig.health.verify(13.5)["ok"], second.read()],
		[[ERR_BUSY], 13.5, true, 13.5])
	rig.close()


static func _check_reader_lifecycle(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var reader: Variant = ReaderScript.new()
	var cold: Dictionary = reader.snapshot()
	_expect(record, "F063-C-reader-cold-state",
		[is_nan(reader.read()), reader.received_count(), is_nan(cold["health"]), is_nan(cold["max"]), cold["received"]],
		[true, 0, true, true, 0])
	var bound: Error = reader.bind(rig.health, rig.bus)
	var rebound: Error = reader.bind(rig.health, rig.bus)
	_expect(record, "F063-C-reader-bind-once", [bound, rebound], [OK, ERR_ALREADY_IN_USE])
	_expect(record, "F063-C-reader-bind-invalid", ReaderScript.new().bind(null, rig.bus), ERR_INVALID_PARAMETER)
	rig.heal(2.5)
	var disposed: Error = reader.dispose()
	var again: Error = reader.dispose()
	rig.heal(1.0)
	_expect(record, "F063-C-reader-dispose-keeps-count",
		[disposed, again, is_nan(reader.read()), reader.received_count()], [OK, OK, true, 1])
	rig.close()


static func _check_disposal_orders(record: Callable) -> void:
	var consumer_first: Rig = Rig.new(20.0, 10.0)
	var first_reader: Variant = ReaderScript.new()
	first_reader.bind(consumer_first.health, consumer_first.bus)
	consumer_first.heal(2.5)
	var verified: bool = consumer_first.health.verify(12.5)["ok"]
	var consumer_closed: Error = first_reader.dispose()
	var authority_closed: Error = consumer_first.health.dispose()
	_expect(record, "F063-C14-consumer-then-authority",
		[consumer_closed, authority_closed, verified, is_nan(first_reader.read()), first_reader.received_count()],
		[OK, OK, true, true, 1])
	consumer_first.bus.dispose()
	consumer_first.attributes.dispose()
	var authority_first: Rig = Rig.new(20.0, 10.0)
	var second_reader: Variant = ReaderScript.new()
	second_reader.bind(authority_first.health, authority_first.bus)
	authority_first.heal(2.5)
	var authority_closed_first: Error = authority_first.health.dispose()
	var cached: float = second_reader.read()
	var consumer_closed_second: Error = second_reader.dispose()
	_expect(record, "F063-C14-authority-then-consumer",
		[authority_closed_first, cached, consumer_closed_second, is_nan(second_reader.read()), second_reader.received_count()],
		[OK, 12.5, OK, true, 1])
	authority_first.bus.dispose()
	authority_first.attributes.dispose()


static func _check_tamper(record: Callable) -> void:
	var rig: Rig = Rig.new(20.0, 10.0)
	var reader: Variant = ReaderScript.new()
	reader.bind(rig.health, rig.bus)
	rig.heal(2.5)
	var honest: Dictionary = rig.health.verify(12.5)
	reader._last = 999.0
	var tampered: Dictionary = rig.health.verify(reader.read())
	_expect(record, "F063-C17-tamper-detected",
		[honest["ok"], honest["mismatch_total"], tampered["ok"], tampered["expected"], tampered["actual"], tampered["mismatch_total"]],
		[true, 0, false, 999.0, 12.5, 1])
	rig.heal(1.0)
	_expect(record, "F063-C17b-detection-monotonic",
		[rig.health.verify(reader.read())["ok"], rig.health.mismatch_total()], [true, 1])
	rig.close()
	_expect(record, "F063-C17c-shared-detection-check",
		_tamper_check(func() -> RefCounted: return GmgfHealthComponent.new()), true)


static func _check_rebuild(record: Callable) -> void:
	var rig: Rig = Rig.new(24.0, 24.0)
	rig.damage(6.0)
	var closed: Error = rig.health.dispose()
	var rebuilt: GmgfHealthComponent = GmgfHealthComponent.new()
	rebuilt.bind_events(rig.bus)
	var initial: float = _recompute(rig.attributes, rebuilt)
	var configured: Error = rebuilt.configure(rig.attributes, MAXIMUM, initial)
	_expect(record, "F063-C18-rebuild-from-data",
		[closed, is_nan(rig.health.current_health()), initial, configured, rebuilt.current_health(),
			_recompute(rig.attributes, rebuilt), rebuilt.verify(18.0)["ok"]],
		[OK, true, 18.0, OK, 18.0, 18.0, true])
	rebuilt.dispose()
	rig.bus.dispose()
	rig.attributes.dispose()


# === D 反向对照 ===

static func _check_reverse_controls(record: Callable) -> void:
	_expect(record, "F063-D19-shadow-write-fixture-rejected",
		[_shadow_violations(FIXTURE_OTHER_MODULE), _shadow_violations(FIXTURE_CLEAN_MODULE)],
		[["_apply_damage"], []])
	_expect(record, "F063-D20-reader-write-fixture-rejected",
		[_shadow_violations(FileAccess.get_file_as_string("res://" + READER_PATH)), _shadow_violations(FIXTURE_READER_WRITE)],
		[[], ["_on_health_changed"]])
	_expect(record, "F063-D21-always-ok-verify-breaks-detection",
		[_tamper_check(func() -> RefCounted: return GmgfHealthComponent.new()), _tamper_check(func() -> RefCounted: return AlwaysOkHealth.new())],
		[true, false])
	_expect(record, "F063-D22-cache-recompute-breaks-purity",
		[_recompute_purity(_recompute), _recompute_purity(_recompute_via_cache)], [true, false])
	var fixture_leaks: Array[String] = []
	for token: String in ["current_health", ".read(", "_health"]:
		if FIXTURE_RECOMPUTE_CACHE.contains(token):
			fixture_leaks.append(token)
	_expect(record, "F063-D22b-cache-fixture-block-flagged", fixture_leaks, ["current_health", "_health"])
	_expect(record, "F063-D23-writing-reader-breaks-readonly",
		[_read_only_check(func() -> RefCounted: return ReaderScript.new()), _read_only_check(func() -> RefCounted: return WritingReader.new())],
		[true, false])
	_expect(record, "F063-D24-shared-payload-breaks-freshness",
		[_payload_independence(LivePayloadAdapter.new(Rig.new(20.0, 10.0))), _payload_independence(SharedPayloadAdapter.new())],
		[true, false])


static func _check_registration(record: Callable) -> void:
	var runner: String = FileAccess.get_file_as_string("res://" + RUNNER_PATH)
	var preloaded: bool = runner.contains("const HealthOwnershipSuite = preload(\"res://tests/unit/health/health_ownership_suite.gd\")")
	var registered: bool = runner.contains("\"health_ownership\"]")
	var branch: bool = runner.contains("\"health_ownership\":")
	_expect(record, "F063-C25-suite-registered", [preloaded, registered, branch], [true, true, true])


# === 可复用的判定函数（正反两侧共用同一份逻辑） ===

# RECOMPUTE:BEGIN
static func _recompute(attributes: GmgfAttributeSet, _authority: GmgfHealthComponent) -> float:
	return clampf(attributes.get_value(CURRENT), 0.0, attributes.get_value(MAXIMUM))
# RECOMPUTE:END


## 反向对照：读权威缓存的「重算」。权威释放后失效。
static func _recompute_via_cache(_attributes: GmgfAttributeSet, authority: GmgfHealthComponent) -> float:
	return authority.current_health()


static func _recompute_purity(recompute: Callable) -> bool:
	var rig: Rig = Rig.new(20.0, 10.0)
	var live: bool = recompute.call(rig.attributes, rig.health) == rig.health.current_health() and rig.health.current_health() == 10.0
	rig.health.dispose()
	var after: Variant = recompute.call(rig.attributes, rig.health)
	var pure: bool = after is float and is_finite(after) and after == 10.0
	rig.bus.dispose()
	rig.attributes.dispose()
	return live and pure


static func _tamper_check(health_factory: Callable) -> bool:
	var rig: Rig = Rig.new(20.0, 10.0, health_factory)
	var reader: Variant = ReaderScript.new()
	reader.bind(rig.health, rig.bus)
	rig.heal(2.5)
	var honest: bool = rig.health.verify(12.5)["ok"] and rig.health.mismatch_total() == 0
	reader._last = 999.0
	var result: Dictionary = rig.health.verify(reader.read())
	var detected: bool = result["ok"] == false and result["expected"] == 999.0 and result["actual"] == 12.5
	var counted: bool = result["mismatch_total"] == 1 and rig.health.mismatch_total() == 1
	var monotonic: bool = rig.health.verify(999.0)["ok"] == false and rig.health.mismatch_total() == 2
	rig.close()
	return honest and detected and counted and monotonic


static func _read_only_check(reader_factory: Callable) -> bool:
	var rig: Rig = Rig.new(20.0, 10.0)
	var reader: Variant = reader_factory.call()
	var bound: Error = reader.bind(rig.health, rig.bus)
	var healed: Error = rig.heal(2.5)
	var authority_ok: bool = rig.health.current_health() == 12.5 and rig.health.verify(12.5)["ok"]
	var read_ok: bool = reader.read() == 12.5 and reader.received_count() == 1
	var second: Variant = reader_factory.call()
	second.bind(rig.health, rig.bus)
	rig.heal(1.0)
	var shared_ok: bool = rig.health.verify(13.5)["ok"] and reader.read() == 13.5 and second.read() == 13.5
	var counts_ok: bool = reader.received_count() == 2 and second.received_count() == 1
	var disposed: Error = reader.dispose()
	var dispose_ok: bool = disposed == OK and rig.health.verify(13.5)["ok"] and rig.health.current_health() == 13.5
	rig.close()
	return bound == OK and healed == OK and authority_ok and read_ok and shared_ok and counts_ok and dispose_ok


static func _payload_independence(adapter: Variant) -> bool:
	var first: Dictionary = adapter.change(15.0)
	var seeded: bool = first.get("current_health") == 15.0
	first["current_health"] = -99.0
	first["injected"] = true
	var authority_ok: bool = adapter.authority_value() == 15.0 and adapter.verify_value(15.0)
	var second: Dictionary = adapter.change(17.5)
	var fresh: bool = second.get("current_health") == 17.5 and not second.has("injected") and second != first
	return seeded and authority_ok and fresh


# === 静态扫描工具 ===

static func _collect(path: String, files: Dictionary[String, String]) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return
	directory.include_hidden = true
	for file: String in directory.get_files():
		if file.ends_with(".gd"):
			var full: String = path.path_join(file)
			files[full] = FileAccess.get_file_as_string(full)
	for child: String in directory.get_directories():
		_collect(path.path_join(child), files)


## 去掉注释与字符串字面量，只留可执行代码（保留换行，行号不漂移）。
static func _stripped(source: String) -> String:
	var output: String = ""
	var index: int = 0
	var size: int = source.length()
	while index < size:
		var character: String = source[index]
		if character == "#":
			while index < size and source[index] != "\n":
				output += " "
				index += 1
			continue
		if character == "\"" or character == "'":
			var quote: String = character
			var triple: bool = source.substr(index, 3) == quote.repeat(3)
			var width: int = 3 if triple else 1
			var closing: String = quote.repeat(width)
			output += " ".repeat(width)
			index += width
			while index < size:
				if not triple and source[index] == "\\":
					output += "  "
					index += 2
					continue
				if source.substr(index, width) == closing:
					output += " ".repeat(width)
					index += width
					break
				output += source[index] if source[index] == "\n" else " "
				index += 1
			continue
		output += character
		index += 1
	return output


## 对 `_health` 这类字段的赋值点，返回所在函数名（无则 <script>），升序。
static func _shadow_hits(source: String) -> Array[String]:
	return _assignment_sites(source, "_health")


static func _assignment_sites(source: String, name: String) -> Array[String]:
	var pattern: RegEx = RegEx.create_from_string("(^|[^A-Za-z0-9_])%s\\s*=\\s*[^=]" % name)
	var lines: PackedStringArray = _stripped(source).split("\n")
	var sites: Array[String] = []
	for index: int in range(lines.size()):
		if pattern.search(lines[index]) != null:
			sites.append(_enclosing_function(lines, index))
	sites.sort()
	return sites


## 违规赋值：字段声明为 float 或根本没有声明。模块引用（非数值）不算。
static func _shadow_violations(source: String) -> Array[String]:
	var declared: String = _declared_type(source)
	var violations: Array[String] = []
	if not (declared.is_empty() or declared == "float"):
		return violations
	return _shadow_hits(source)


static func _declared_type(source: String) -> String:
	var pattern: RegEx = RegEx.create_from_string("(?m)^\\s*var\\s+_health\\s*:\\s*([A-Za-z_][A-Za-z0-9_]*)")
	var found: RegExMatch = pattern.search(_stripped(source))
	return "" if found == null else found.get_string(1)


static func _declarations(source: String, name: String) -> int:
	var pattern: RegEx = RegEx.create_from_string("(?m)^\\s*var\\s+%s\\b" % name)
	return pattern.search_all(_stripped(source)).size()


static func _field_names(source: String) -> Array[String]:
	var pattern: RegEx = RegEx.create_from_string("(?m)^var\\s+([A-Za-z_][A-Za-z0-9_]*)")
	var names: Array[String] = []
	for found: RegExMatch in pattern.search_all(_stripped(source)):
		names.append(found.get_string(1))
	names.sort()
	return names


static func _setter_definitions(source: String) -> Array[String]:
	var pattern: RegEx = RegEx.create_from_string("\\bfunc\\s+(set_[A-Za-z0-9_]*)")
	var names: Array[String] = []
	for found: RegExMatch in pattern.search_all(_stripped(source)):
		names.append(found.get_string(1))
	names.sort()
	return names


static func _enclosing_function(lines: PackedStringArray, index: int) -> String:
	var pattern: RegEx = RegEx.create_from_string("^\\s*(?:static\\s+)?func\\s+([A-Za-z_][A-Za-z0-9_]*)")
	for cursor: int in range(index, -1, -1):
		var found: RegExMatch = pattern.search(lines[cursor])
		if found != null:
			return found.get_string(1)
	return "<script>"


static func _occurrences(source: String, needle: String) -> int:
	return _stripped(source).count(needle)


static func _block(path: String, begin_marker: String, end_marker: String) -> String:
	var source: String = FileAccess.get_file_as_string(path)
	var start: int = source.find(begin_marker)
	var stop: int = source.find(end_marker)
	if start < 0 or stop <= start:
		return ""
	return source.substr(start, stop - start + end_marker.length())


static func _expect(record: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [observation, actual, expected])
