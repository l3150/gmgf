extends SceneTree

const ProbeSuite = preload("res://tests/unit/probe_suite.gd")
const AssemblySuite = preload("res://tests/unit/assembly/assembly_suite.gd")
const LifecycleSuite = preload("res://tests/unit/lifecycle/lifecycle_suite.gd")
const EventsSuite = preload("res://tests/unit/events/events_suite.gd")
const EventsCrossSuite = preload("res://tests/unit/events/events_cross_suite.gd")
const DemoSuite = preload("res://tests/integration/demo/demo_suite.gd")
const CompatSuite = preload("res://tests/compatibility/compat_suite.gd")
const HealthOwnershipSuite = preload("res://tests/unit/health/health_ownership_suite.gd")
# data 会清空全局加载缓存，须在任何 Demo 宿主读取定义前运行。
const SUITES: Array[String] = ["probe", "assembly", "lifecycle", "events", "events_cross", "schema", "data", "demo", "compat", "save", "integration2", "fsm", "fsm_async", "integration3", "hfsm", "parallel", "integration4", "stack", "bt", "integration5", "animtree", "visual", "bench", "inspector", "integration7", "svc_core", "svc_state", "svc_io", "svc_host", "integration8", "command", "tags", "scheduler", "attribute", "capability", "health", "inventory", "combat", "effect", "equipment", "event_bus_injection", "ability", "turn", "card", "progression", "loot", "currency", "currency_source", "quest", "shop", "dialogue", "crafting", "spawn", "achievement", "faction", "ai", "cardkit", "rpgkit", "survivalkit", "roguelikekit", "cultivationkit", "strategykit", "cardkit_draw_for", "carddemo", "roguedemo", "health_heal", "editor_catalog", "editor_profile", "editor_graph", "editor_feed", "editor_data", "editor_dock", "editor_wiring", "editor_cache", "dependency", "action_lifecycle", "reentry_parallel", "health_ownership"]


class ScriptErrorLogger extends Logger:
	var count: int = 0
	var _mutex: Mutex = Mutex.new()

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			_mutex.lock()
			count += 1
			_mutex.unlock()


var _pass: int = 0
var _fail: int = 0
# 22nd R3：记录身份。每条原始记录都带上「当前套件 + 套件内序号」，
# 门禁据此判断记录归属，而不是只数行数（跨套件搬移、复制覆盖都会露出来）。
var _cur_suite: String = ""
var _seq: int = 0


# === PROTOCOL:run BEGIN ===
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var suite: String = _suite_argument()
	# Godot 的脚本运行错误可中断当前函数，同时让调用方继续执行。
	var script_errors: ScriptErrorLogger = ScriptErrorLogger.new()
	OS.add_logger(script_errors)
	match suite:
		"all":
			for registered_suite: String in SUITES:
				await _run_suite(registered_suite)
		"failcheck":
			_cur_suite = suite
			_seq = 0
			var failcheck: GDScript = load("res://tests/unit/probe_intentional_fail.gd") as GDScript
			if failcheck == null:
				# 六轮复审 P1-1：探针加载失败是 runner 侧故障，不是「断言按预期失败」。
				# 单打标记，判据见之即红（否则加载失败就能冒充自检证据）。
				print("\n[canary] LOADFAIL 无法加载故意失败探针")
				_record(false, "无法加载故意失败探针")
			else:
				failcheck.call("run", _record)
		_:
			await _run_suite(suite)
	OS.remove_logger(script_errors)

	if script_errors.count > 0:
		if suite == "failcheck":
			print("\n[canary] SCRIPTERR Godot 报告脚本错误 %d 条" % script_errors.count)
		_record(false, "Godot 报告脚本错误 %d 条" % script_errors.count)
	if _pass + _fail == 0:
		# 五轮复审 P1-2：入口零断言是 runner 侧的兜底错误，和「断言真的失败」共用
		# 记录通道。单独打一条标记，门禁据此拒绝把它当判据有效的证据。
		if suite == "failcheck":
			print("\n[canary] NOOP 入口未执行任何断言")
		_record(false, "入口未执行任何断言")
	print("\nSUMMARY suite=%s pass=%d fail=%d skip=0" % [suite, _pass, _fail])
	quit(1 if _fail > 0 else 0)


func _suite_argument() -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--suite="):
			return argument.trim_prefix("--suite=")
	return "all"


# === PROTOCOL:run END ===


func _run_suite(suite: String) -> void:
	var previous_count: int = _pass + _fail
	var previous_pass: int = _pass
	_cur_suite = suite
	_seq = 0
	match suite:
		"probe":
			await ProbeSuite.run(self, _record)
		"assembly":
			AssemblySuite.run(_record)
		"lifecycle":
			LifecycleSuite.run(_record)
		"events":
			EventsSuite.run(_record)
		"events_cross":
			EventsCrossSuite.run(_record)
		"demo":
			DemoSuite.run(self, _record)
		"compat":
			CompatSuite.run(_record)
		"schema":
			preload("res://tests/unit/schema/schema_suite.gd").run(_record)
		"data":
			preload("res://tests/unit/data/data_suite.gd").run(_record)
		"save":
			preload("res://tests/unit/save/save_suite.gd").run(_record)
		"integration2":
			var earlier_passes: int = _pass if _suite_argument() == "all" else -1
			preload("res://tests/integration/p2/integration_suite.gd").run(self, _record, earlier_passes)
		"fsm":
			preload("res://tests/unit/fsm/fsm_suite.gd").run(_record)
		"fsm_async":
			await preload("res://tests/unit/fsm_async/fsm_async_suite.gd").run(self, _record)
		"integration3":
			var earlier_passes: int = _pass if _suite_argument() == "all" else -1
			await preload("res://tests/integration/p3/integration_suite.gd").run(self, _record, earlier_passes)
		"hfsm":
			preload("res://tests/unit/hfsm/hfsm_suite.gd").run(_record)
		"parallel":
			preload("res://tests/unit/parallel/parallel_suite.gd").run(_record)
		"integration4":
			var earlier_passes: int = _pass if _suite_argument() == "all" else -1
			await preload("res://tests/integration/p4/integration_suite.gd").run(self, _record, earlier_passes)
		"stack":
			preload("res://tests/unit/stack/stack_suite.gd").run(_record)
		"bt":
			await preload("res://tests/unit/bt/bt_suite.gd").run(self, _record)
		"integration5":
			var earlier_passes: int = _pass if _suite_argument() == "all" else -1
			await preload("res://tests/integration/p5/integration_suite.gd").run(self, _record, earlier_passes)
		"animtree":
			preload("res://tests/unit/animtree/animtree_suite.gd").run(self, _record)
		"visual":
			preload("res://tests/unit/visual/visual_suite.gd").run(self, _record)
		"bench":
			preload("res://tests/unit/bench/bench_suite.gd").run(_record)
		"inspector":
			preload("res://tests/unit/inspector/inspector_suite.gd").run(_record)
		"integration7":
			preload("res://tests/integration/p7/integration_suite.gd").run(self, _record)
		"svc_core":
			preload("res://tests/unit/svc_core/svc_core_suite.gd").run(_record)
		"svc_state":
			preload("res://tests/unit/svc_state/svc_state_suite.gd").run(_record)
		"svc_io":
			preload("res://tests/unit/svc_io/svc_io_suite.gd").run(_record)
		"svc_host":
			preload("res://tests/unit/svc_host/svc_host_suite.gd").run(_record)
		"integration8":
			preload("res://tests/integration/p8/integration_suite.gd").run(self, _record)
		"command":
			preload("res://tests/unit/command/command_suite.gd").run(_record)
		"tags":
			preload("res://tests/unit/tags/tags_suite.gd").run(_record)
		"scheduler":
			preload("res://tests/unit/scheduler/scheduler_suite.gd").run(_record)
		"attribute":
			preload("res://tests/unit/attribute/attribute_suite.gd").run(_record)
		"capability":
			preload("res://tests/integration/capability/capability_suite.gd").run(_record)
		"health":
			preload("res://tests/unit/health/health_suite.gd").run(_record)
		"inventory":
			preload("res://tests/unit/inventory/inventory_suite.gd").run(_record)
		"combat":
			preload("res://tests/unit/combat/combat_suite.gd").run(_record)
		"effect":
			preload("res://tests/unit/effect/effect_suite.gd").run(_record)
		"equipment":
			preload("res://tests/unit/equipment/equipment_suite.gd").run(_record)
		"event_bus_injection":
			preload("res://tests/integration/event_bus_injection/event_bus_injection_suite.gd").run(_record)
		"ability":
			preload("res://tests/unit/ability/ability_suite.gd").run(_record)
		"turn":
			preload("res://tests/unit/turn/turn_suite.gd").run(_record)
		"card":
			preload("res://tests/unit/card/card_suite.gd").run(_record)
		"progression":
			preload("res://tests/unit/progression/progression_suite.gd").run(_record)
		"loot":
			preload("res://tests/unit/loot/loot_suite.gd").run(_record)
		"currency":
			preload("res://tests/unit/currency/currency_suite.gd").run(_record)
		"currency_source":
			preload("res://tests/unit/currency/currency_source_suite.gd").run(_record)
		"quest":
			preload("res://tests/unit/quest/quest_suite.gd").run(_record)
		"shop":
			preload("res://tests/unit/shop/shop_suite.gd").run(_record)
		"dialogue":
			preload("res://tests/unit/dialogue/dialogue_suite.gd").run(_record)
		"crafting":
			preload("res://tests/unit/crafting/crafting_suite.gd").run(_record)
		"spawn":
			preload("res://tests/unit/spawn/spawn_suite.gd").run(_record)
		"achievement":
			preload("res://tests/unit/achievement/achievement_suite.gd").run(_record)
		"faction":
			preload("res://tests/unit/faction/faction_suite.gd").run(_record)
		"ai":
			preload("res://tests/unit/ai/ai_suite.gd").run(_record)
		"cardkit":
			preload("res://tests/integration/cardkit/card_kit_suite.gd").run(_record)
		"rpgkit":
			preload("res://tests/integration/rpgkit/rpg_kit_suite.gd").run(_record)
		"survivalkit":
			preload("res://tests/integration/survivalkit/survival_kit_suite.gd").run(_record)
		"roguelikekit":
			preload("res://tests/integration/roguelikekit/roguelike_kit_suite.gd").run(_record)
		"cultivationkit":
			preload("res://tests/integration/cultivationkit/cultivation_kit_suite.gd").run(_record)
		"strategykit":
			preload("res://tests/integration/strategykit/strategy_kit_suite.gd").run(_record)
		"cardkit_draw_for":
			preload("res://tests/unit/cardkit/card_kit_draw_for_suite.gd").run(_record)
		"carddemo": preload("res://tests/unit/carddemo/carddemo_suite.gd").run(_record)
		"roguedemo":
			preload("res://tests/integration/rogue_demo/rogue_demo_suite.gd").run(_record)
		"health_heal":
			preload("res://tests/unit/health/health_heal_suite.gd").run(_record)
		"editor_catalog":
			preload("res://tests/unit/editor/editor_catalog_suite.gd").run(_record)
		"editor_profile":
			preload("res://tests/unit/editor/editor_profile_suite.gd").run(_record)
		"editor_graph":
			preload("res://tests/unit/editor/editor_graph_suite.gd").run(_record)
		"editor_feed":
			preload("res://tests/unit/editor/editor_feed_suite.gd").run(_record)
		"editor_data":
			preload("res://tests/unit/editor/editor_data_suite.gd").run(_record)
		"editor_cache": preload("res://tests/unit/editor/editor_cache_suite.gd").run(_record)
		"editor_wiring":
			preload("res://tests/unit/editor/editor_wiring_suite.gd").run(_record)
		"editor_dock":
			preload("res://tests/unit/editor/editor_dock_suite.gd").run(_record)
		"dependency": preload("res://tests/unit/governance/dependency_suite.gd").run(_record)
		"health_ownership":
			HealthOwnershipSuite.run(_record)
		"action_lifecycle":
			preload("res://tests/unit/action/action_lifecycle_suite.gd").run(_record)
		"reentry_parallel":
			preload("res://tests/unit/action/reentry_parallel_suite.gd").run(_record)
		_:
			_record(false, "未知 suite：%s" % suite)
	if _pass + _fail == previous_count:
		_record(false, "suite %s 未执行任何断言" % suite)
	# 18th R18-01：每个套件一条独立明细行。门禁据此核验「实跑套件集合 == 登记集合」、
	# 每个套件各自的通过数下限，并核对各套件之和与 SUMMARY 是否一致——这些都不依赖
	# runner 自报的汇总数字。
	print("\n[suite] %s pass=%d fail=%d" % [suite, _pass - previous_pass, _fail - (previous_count - previous_pass)])


# === PROTOCOL:record BEGIN ===
func _record(condition: bool, observation: String) -> void:
	_seq += 1
	var tag: String = "%s#%d" % [_cur_suite, _seq]
	# 七轮复审 P1-1：测试代码可以用 printraw 留下半行（`note`），把下一条协议记录粘成
	# `notePASS x#1 ...`——门禁只认行首，于是这条记录对判据不存在，兜底 FAIL 反而独占一行
	# 变成「按预期失败」的证据。协议行由 runner 保证行边界：打印前先补一个换行。
	if condition:
		_pass += 1
		print("\nPASS %s %s" % [tag, observation])
	else:
		_fail += 1
		print("\nFAIL %s %s" % [tag, observation])
# === PROTOCOL:record END ===
