extends RefCounted

const Demo = preload("res://examples/minimal_demo/main.gd")
const Battle = preload("res://examples/minimal_demo/modules/battle.gd")
const Phase = preload("res://examples/minimal_demo/modules/phase.gd")
const SCENE: PackedScene = preload("res://examples/minimal_demo/battle_demo.tscn")
const ACTION_ID: String = "demo.complete_action"
const FAULT_SLOT: String = "p4guard"
const INVALID_SLOT: String = "p4invalid"
const CUSTOM_DIR: String = "application/config/custom_user_dir_name"
const USE_CUSTOM_DIR: String = "application/config/use_custom_user_dir"


## 验证真实战斗场景、故障帧和跨进程存读档。
static func run(tree: SceneTree, record: Callable, earlier_passes: int) -> void:
	if earlier_passes >= 0:
		record.call(earlier_passes >= 950, "all 在 integration4 前通过 %d 条，要求至少 950 条" % earlier_passes)
	await _check_transitions(tree, record)
	var old_name: Variant = ProjectSettings.get_setting(CUSTOM_DIR)
	var old_flag: Variant = ProjectSettings.get_setting(USE_CUSTOM_DIR)
	var old_root: String = ProjectSettings.globalize_path("user://")
	var test_name: String = "GMGF-P4-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	ProjectSettings.set_setting(CUSTOM_DIR, test_name)
	ProjectSettings.set_setting(USE_CUSTOM_DIR, true)
	var test_root: String = ProjectSettings.globalize_path("user://").trim_suffix("/")
	var isolated: bool = test_root != old_root.trim_suffix("/") and test_root.get_file() == test_name
	record.call(isolated, "P4 使用本轮独占 user://")
	if isolated:
		var created: Error = DirAccess.make_dir_recursive_absolute(test_root)
		record.call(created == OK, "创建 P4 临时用户目录")
		if created == OK:
			_check_fault_save_and_restore(tree, record, test_name)
			_check_invalid_save(tree, record)
			_cleanup(test_root, record)
	ProjectSettings.set_setting(USE_CUSTOM_DIR, old_flag)
	ProjectSettings.set_setting(CUSTOM_DIR, old_name)
	record.call(ProjectSettings.globalize_path("user://") == old_root, "恢复原 user:// 路径")
	var state_hits: PackedStringArray = _scan("res://addons/gmgf/core/fsm",
		RegEx.create_from_string(r"\b(battle|round|prepare|active|resolve|idle|acting|finished)\b"))
	record.call(state_hits.is_empty(), "FSM 业务名字面量扫描命中 %d 处 %s" % [state_hits.size(), state_hits])
	var host_hits: PackedStringArray = _scan("res://addons/gmgf", RegEx.create_from_string(r"demo\.|res://examples|res://tests"))
	record.call(host_hits.is_empty(), "addon 宿主引用扫描命中 %d 处 %s" % [host_hits.size(), host_hits])


static func _check_transitions(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = open_demo(tree)
	var battle: Battle = battle_service(demo)
	var phase: Phase = phase_service(demo)
	var assembled: bool = demo.start_result.ok and demo.start_result.started.size() == 4 \
		and battle != null and phase != null and demo.parallel != null
	record.call(assembled, "战斗场景发布计分、动作、原流程和战斗模块")
	if not assembled:
		demo.free()
		return
	var parallel: GmgfParallelMachine = demo.parallel
	_equal(record, parallel.domains(), PackedStringArray(["battle", "phase"]), "两域按战斗、流程顺序登记")
	_equal(record, parallel.active_paths(), {&"battle": &"battle.round.prepare", &"phase": phase.current()},
		"装配后的两域路径")
	_equal(record, phase.current(), &"idle", "无档时流程从 idle 启动")
	_equal(record, battle.lifecycle_trace(), ["battle.enter", "round.enter", "prepare.enter"], "无档启动进入顺序")
	_equal(record, demo.definitions.get(ACTION_ID).get("power"), 3, "真实动作定义的 power")
	var queued: GmgfResult = parallel.request(&"battle", &"begin", ACTION_ID)
	_equal(record, queued.code, &"ok", "power=3 的动作入队")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.round.prepare", "入队当下未切换")
	var frame: GmgfResult = parallel.tick(0.1)
	_equal(record, frame.code, &"ok", "power=3 推进诊断码")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.round.active", "power=3 进入 active")
	var root: GmgfStateMachine = parallel.domain(&"battle")
	var trace_size: int = battle.lifecycle_trace().size()
	parallel.request(&"battle", &"resolve")
	_equal(record, parallel.tick(0.1).code, &"ok", "同名 resolve 转换提交")
	var history: Array = root.history()
	var selected: Dictionary = history.back() if not history.is_empty() else {}
	_equal(record, selected, {"path": &"battle.round.resolve", "from": &"active", "to": &"resolve",
		"trigger": &"resolve", "guard": Callable(), "priority": 0, "context": null}, "内层优先选中的转换记录")
	_equal(record, battle.lifecycle_trace().slice(trace_size), ["active.exit", "resolve.enter"], "父层未参与内层转换")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.round.resolve", "内层 resolve 可达")
	var unchanged: Array[String] = battle.lifecycle_trace()
	parallel.request(&"battle", &"missing")
	var rejected: GmgfResult = root.flush()
	_equal(record, rejected.code, &"no_matching_transition", "各层都无法处理的触发器明确拒绝")
	_equal(record, battle.lifecycle_trace(), unchanged, "明确拒绝不改变活动分支")
	demo.free()
	_equal(record, battle.lifecycle_trace().slice(unchanged.size()), ["resolve.exit", "round.exit", "battle.exit"],
		"场景退树由最深状态向父层依次退出")

	demo = open_demo(tree)
	parallel = demo.parallel
	battle = battle_service(demo)
	if parallel == null or battle == null:
		record.call(false, "冒泡验证须启动新战斗宿主")
		demo.free()
		return
	phase = phase_service(demo)
	await tree.process_frame
	var ticks: int = phase.tick_count()
	parallel.request(&"battle", &"begin", ACTION_ID)
	await tree.process_frame
	_equal(record, [parallel.active_paths()[&"battle"], phase.tick_count() - ticks],
		[&"battle.round.active", 1], "场景普通帧驱动战斗入队请求和一次流程更新")
	trace_size = battle.lifecycle_trace().size()
	parallel.request(&"battle", &"abort")
	_equal(record, parallel.tick(0.1).code, &"ok", "abort 冒泡到 round 并提交")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.ended", "冒泡后的活动路径")
	_equal(record, battle.lifecycle_trace().slice(trace_size), ["active.exit", "round.exit", "ended.enter"], "冒泡生命周期顺序")
	demo.free()

	demo = open_demo(tree, "", "res://tests/integration/p4/low_power.json")
	parallel = demo.parallel
	if parallel == null:
		record.call(false, "低分值验证须启动战斗宿主")
		demo.free()
		return
	_equal(record, demo.definitions.get(ACTION_ID).get("power"), 1, "低分值 JSON 经 P2 数据层载入")
	parallel.request(&"battle", &"begin", ACTION_ID)
	frame = parallel.tick(0.1)
	var native_errors: Array[GmgfDiagnostic] = parallel.domain(&"battle").last_errors()
	var code: StringName = native_errors[0].code if native_errors.size() == 1 else &""
	_equal(record, [frame.code, code], [&"domain_failed", &"guard_rejected"], "power=1 的并行与原生诊断码")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.round.prepare", "power=1 留在 prepare")
	parallel.request(&"battle", &"resolve")
	_equal(record, parallel.tick(0.1).code, &"ok", "没有内层 resolve 时父层同名转换可执行")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.ended", "父层 resolve 命中另一目标路径")
	demo.free()


static func _check_fault_save_and_restore(tree: SceneTree, record: Callable, test_name: String) -> void:
	var legacy: GmgfResult = _seed(FAULT_SLOT, {"demo.score": {"score": 7}, "demo.phase": {"state": "acting"}})
	_equal(record, legacy.code, &"ok", "经真实 SaveManager 写入 Phase 3 旧档")
	if not legacy.ok:
		return
	# 保留冻结入口对脚本错误的检查，在子进程执行恰好一次故意错误。
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "-s",
		"res://tests/integration/p4/guard_fault_check.gd", "--", test_name,
	], output, true)
	var log: String = "".join(output)
	_equal(record, code, 0, "真实守卫故障子进程退出码")
	_equal(record, [log.count("SCRIPT ERROR: Assertion failed: P4-03 guard"), log.count("ERROR:")],
		[1, 1], "子进程恰好产生一条预期脚本错误")
	var checked: int = 0
	for line: String in log.split("\n"):
		if line.begins_with("BATTLE_GUARD_CHECK "):
			var fields: PackedStringArray = line.strip_edges().split(" ", false, 2)
			var observation: String = Marshalls.base64_to_utf8(fields[2]) if fields.size() == 3 else line
			record.call(fields.size() == 3 and fields[1] == "PASS", observation)
			checked += 1
	_equal(record, checked, 9, "故障子进程执行的断言数")
	if code != 0:
		print(log)

	var modules: Dictionary = _read_modules(FAULT_SLOT)
	# Godot 的原始 JSON 解码以浮点表示数字，SaveManager 回读后还原整数。
	_equal(record, modules.get("demo.battle"), {"schema_version": 1.0, "data": {"state": "battle.round.active"}},
		"故障帧后存档 demo.battle 信封和最深路径")
	var data: Dictionary = modules.get("demo.battle", {}).get("data", {})
	record.call(data.size() == 1 and data.get("state") is String, "战斗快照仅有字符串状态字段")
	_equal(record, modules.get("demo.phase"), {"schema_version": 1.0, "data": {"state": "finished"}}, "故障同帧提交的流程状态成功存档")
	_equal(record, modules.get("demo.score"), {"schema_version": 1.0, "data": {"score": 7.0}}, "旧档分数成功续存")
	var restored: Demo = open_demo(tree, FAULT_SLOT)
	var battle: Battle = battle_service(restored)
	var parallel: GmgfParallelMachine = restored.parallel
	record.call(restored.start_result.ok and battle != null and parallel != null, "新宿主加载故障帧后的存档")
	if battle == null or parallel == null:
		restored.free()
		return
	_equal(record, parallel.active_paths(), {&"battle": &"battle.round.active", &"phase": &"finished"}, "新宿主读档后的两域路径")
	var trace: Array[String] = battle.lifecycle_trace()
	_equal(record, trace, ["battle.enter", "round.enter", "active.enter"], "读档实际 enter 顺序")
	_equal(record, [trace.count("battle.enter"), trace.count("round.enter"), trace.count("active.enter")], [1, 1, 1],
		"读档 battle、round、active enter 次数")
	_equal(record, [trace.count("prepare.enter"), trace.count("resolve.enter")], [0, 0], "读档 prepare、resolve enter 次数")
	_equal(record, parallel.domain(&"battle").history(), [], "读档转换历史为空")
	parallel.request(&"battle", &"resolve")
	_equal(record, parallel.tick(0.1).code, &"ok", "新宿主还原后可继续转换")
	_equal(record, parallel.active_paths()[&"battle"], &"battle.round.resolve", "还原后的 resolve 可达")
	restored.free()

	var disabled: Demo = open_demo(tree, FAULT_SLOT, "", true)
	var phase: Phase = phase_service(disabled)
	record.call(disabled.start_result.ok and battle_service(disabled) == null and disabled.parallel == null
		and phase != null and phase.current() == &"finished", "关闭战斗模块时原流程独立还原")
	disabled.free()
	_equal(record, _read_modules(FAULT_SLOT).get("demo.battle"),
		{"schema_version": 1.0, "data": {"state": "battle.round.resolve"}}, "关闭战斗模块时续存保留原战斗快照")


static func _check_invalid_save(tree: SceneTree, record: Callable) -> void:
	var seeded: GmgfResult = _seed(INVALID_SLOT, {"demo.score": {"score": 9},
		"demo.phase": {"state": "finished"}, "demo.battle": {"state": "battle.round"}})
	_equal(record, seeded.code, &"ok", "经 SaveManager 写入业务路径无效的档案")
	if not seeded.ok:
		return
	var path: String = "user://saves/%s.json" % INVALID_SLOT
	var prior: String = FileAccess.get_file_as_string(path)
	var demo: Demo = open_demo(tree, INVALID_SLOT)
	var notice: Label = demo.get_node("%Diagnostics") as Label
	record.call(notice.visible and '%s:modules["demo.battle"].data.state' % INVALID_SLOT in notice.text,
		"无效路径诊断定位到槽位和 demo.battle 的 state")
	if demo.parallel == null:
		record.call(false, "无效路径须回退并装配两个初始域")
	else:
		_equal(record, demo.parallel.active_paths(), {&"battle": &"battle.round.prepare", &"phase": &"idle"}, "无效档回退到两个初始域")
	var score: GmgfDemoScore = demo.start_result.entry.get_service(GmgfDemoScore.SERVICE) as GmgfDemoScore if demo.start_result.ok else null
	record.call(score != null and score.value() == 0, "无效路径不部分应用同档分数")
	demo.free()
	record.call(not prior.is_empty() and FileAccess.get_file_as_string(path) == prior, "保留无效档案原文")


## 实例化实际战斗场景，选择独立槽位及数据源。
static func open_demo(tree: SceneTree, slot: String = "", action_path: String = "", disable_battle: bool = false) -> Demo:
	var demo: Demo = SCENE.instantiate() as Demo
	demo.save_slot = slot
	if not action_path.is_empty():
		demo.action_data_path = action_path
	if disable_battle:
		demo.profile = demo.profile.duplicate() as GmgfProfile
		demo.profile.overrides = {Battle.SERVICE: false}
	tree.root.add_child(demo)
	return demo


## 从真实宿主的服务入口查找战斗模块。
static func battle_service(demo: Demo) -> Battle:
	var entry: GmgfStartResult.Entry = demo.start_result.entry
	return entry.get_service(Battle.SERVICE) as Battle if entry != null else null


## 从真实宿主的服务入口查找 Phase 3 流程模块。
static func phase_service(demo: Demo) -> Phase:
	var entry: GmgfStartResult.Entry = demo.start_result.entry
	return entry.get_service(Phase.SERVICE) as Phase if entry != null else null


static func _seed(slot: String, snapshots: Dictionary) -> GmgfResult:
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	for module_id: String in snapshots:
		manager.register_module(module_id, 1)
	return manager.save(slot, snapshots)


static func _read_modules(slot: String) -> Dictionary:
	var file: String = "user://saves/%s.json" % slot
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
	return document.get("modules", {}) if document is Dictionary else {}


static func _cleanup(test_root: String, record: Callable) -> void:
	var paths: PackedStringArray = ["user://saves", test_root]
	for slot: String in [FAULT_SLOT, INVALID_SLOT]:
		for suffix: String in [".json", ".bak.json", ".tmp"]:
			paths.insert(0, "user://saves/" + slot + suffix)
	var failures: PackedStringArray = []
	for path: String in paths:
		if (FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)) and DirAccess.remove_absolute(path) != OK:
			failures.append(path)
	_equal(record, failures, PackedStringArray(), "未清理的临时路径")


static func _scan(path: String, pattern: RegEx) -> PackedStringArray:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return ["无法扫描 " + path]
	directory.include_hidden = true
	var hits: PackedStringArray = []
	for name: String in directory.get_files():
		var full_path: String = path.path_join(name)
		var file: FileAccess = FileAccess.open(full_path, FileAccess.READ)
		if file == null:
			hits.append("无法读取 " + full_path)
			continue
		var lines: PackedStringArray = file.get_buffer(file.get_length()).get_string_from_ascii().split("\n")
		for index: int in range(lines.size()):
			if pattern.search(lines[index]) != null:
				hits.append("%s:%d" % [full_path, index + 1])
	for name: String in directory.get_directories():
		hits.append_array(_scan(path.path_join(name), pattern))
	return hits


static func _equal(record: Callable, actual: Variant, expected: Variant, label: String) -> void:
	record.call(actual == expected, "%s，实际 %s" % [label, str(actual)])
