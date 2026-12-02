extends RefCounted

const Demo = preload("res://examples/minimal_demo/main.gd")
const Phase = preload("res://examples/minimal_demo/modules/phase.gd")
const SCENE: PackedScene = preload("res://examples/minimal_demo/phase_demo.tscn")
const ACTION_ID: String = "demo.complete_action"
const FINISHED_SLOT: String = "p3finished"
const ACTING_SLOT: String = "p3acting"
const LEGACY_SLOT: String = "p3legacy"
const INVALID_SLOT: String = "p3invalid"
const LOW_POWER_PATH: String = "user://p3low_power.json"
const CUSTOM_DIR: String = "application/config/custom_user_dir_name"
const USE_CUSTOM_DIR: String = "application/config/use_custom_user_dir"
const PRE_INTEGRATION_FLOOR: int = 813


## 跑真实演示场景，跨帧断言及存档使用本轮独占的用户目录。
static func run(tree: SceneTree, record: Callable, earlier_passes: int) -> void:
	if earlier_passes >= 0:
		record.call(earlier_passes >= PRE_INTEGRATION_FLOOR,
			"all 在 integration3 前通过 %d 条，开工基线 %d" % [earlier_passes, PRE_INTEGRATION_FLOOR])
	var previous_name: Variant = ProjectSettings.get_setting(CUSTOM_DIR)
	var previous_flag: Variant = ProjectSettings.get_setting(USE_CUSTOM_DIR)
	var previous_root: String = ProjectSettings.globalize_path("user://")
	var name: String = "GMGF-P3-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	ProjectSettings.set_setting(CUSTOM_DIR, name)
	ProjectSettings.set_setting(USE_CUSTOM_DIR, true)
	var data_root: String = ProjectSettings.globalize_path("user://").trim_suffix("/")
	var isolated: bool = data_root != previous_root.trim_suffix("/") and data_root.get_file() == name
	record.call(isolated, "P3 存档定向到本轮独占的 user://")
	if isolated:
		var created: Error = DirAccess.make_dir_recursive_absolute(data_root)
		record.call(created == OK, "创建 P3 临时用户目录")
		if created == OK:
			await _check_award_and_finished_save(tree, record)
			await _check_early_exit(tree, record)
			await _check_guard(tree, record)
			await _check_acting_restore(tree, record)
			_check_legacy_and_disabled(tree, record)
			_check_invalid_state(tree, record)
			_cleanup(data_root, record)
	ProjectSettings.set_setting(USE_CUSTOM_DIR, previous_flag)
	ProjectSettings.set_setting(CUSTOM_DIR, previous_name)
	record.call(ProjectSettings.globalize_path("user://") == previous_root, "恢复测试前的 user:// 路径")

	var state_hits: PackedStringArray = _scan("res://addons/gmgf/core/fsm", RegEx.create_from_string("idle|acting|finished"))
	record.call(state_hits.is_empty(), "FSM 业务状态名扫描命中 %d 处：%s" % [state_hits.size(), state_hits])
	var host_hits: PackedStringArray = _scan("res://addons/gmgf", RegEx.create_from_string(r"demo\.|res://examples|res://tests"))
	record.call(host_hits.is_empty(), "addon 宿主引用扫描命中 %d 处：%s" % [host_hits.size(), host_hits])


static func _check_award_and_finished_save(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = _open(tree, FINISHED_SLOT)
	var phase: Phase = _phase(demo)
	var score: GmgfDemoScore = _score(demo)
	var assembled: bool = demo.start_result.ok and phase != null and score != null \
		and demo.start_result.started.size() == 3 \
		and demo.start_result.entry.get_service(GmgfDemoAction.SERVICE) is GmgfDemoAction
	record.call(assembled, "同一宿主装配并发布计分、动作和流程三个模块")
	if not assembled:
		demo.free()
		return
	record.call(phase.current() == &"idle", "流程从 idle 启动")
	var initial_trace: PackedStringArray = phase.enter_trace()
	record.call(initial_trace == PackedStringArray(["idle"]), "无档启动实际调用 enter 顺序 %s" % [initial_trace])
	var begin: Button = demo.get_node("%ActionButton") as Button
	var finish: Button = demo.get_node("%FinishButton") as Button
	record.call(not begin.disabled and finish.visible and finish.disabled, "idle 只开放动作按钮")
	var definition: Dictionary = demo.definitions.get(ACTION_ID)
	var power: int = definition["power"]
	var before: int = score.value()
	var awards: Array[int] = []
	phase.score_awarded.connect(func(value: int) -> void: awards.append(value))
	begin.emit_signal("pressed")
	record.call(phase.current() == &"acting" and not finish.disabled, "真实动作按钮使流程进入 acting")
	record.call(score.value() == before and awards.is_empty(), "进入当帧未计分，分数 %d" % before)
	await tree.process_frame
	record.call(score.value() == before and awards.is_empty(), "等待一帧仍未计分，分数 %d" % score.value())
	await tree.process_frame
	record.call(score.value() == before + power, "等待两帧后分数 %d → %d，registry power=%d" % [before, score.value(), power])
	record.call(awards == [before + power] and _label(demo).text == str(score.value()), "有效计分只提交一次，标签显示新分数")
	finish.emit_signal("pressed")
	record.call(phase.current() == &"finished", "真实结束按钮在定义分值达标时进入 finished")
	record.call(phase.enter_trace() == PackedStringArray(["idle", "acting", "finished"]), "正常转换逐一进入三个状态")
	var saved_id: String = String(phase.current())
	var saved_score: int = score.value()
	var snapshot: Dictionary = phase.snapshot()
	record.call(snapshot == {"state": saved_id} and snapshot["state"] is String, "写出前流程快照只有一个字符串状态 ID")
	demo.free()
	_check_archive(FINISHED_SLOT, saved_id, saved_score, record)

	var restored: Demo = _open(tree, FINISHED_SLOT)
	var restored_phase: Phase = _phase(restored)
	var restored_score: GmgfDemoScore = _score(restored)
	record.call(restored.start_result.ok and restored_phase != null and restored_phase != phase,
		"新宿主发布独立的流程模块")
	if restored_phase != null:
		record.call(String(restored_phase.current()) == saved_id, "新宿主直接还原状态 %s" % saved_id)
		var restored_trace: PackedStringArray = restored_phase.enter_trace()
		record.call(restored_trace == PackedStringArray([saved_id]), "finished 读档只调用一次 enter，记录 %s" % [restored_trace])
	record.call(restored_score != null and restored_score.value() == saved_score
		and _label(restored).text == str(saved_score), "同时还原已有计分，标签与计分服务一致")
	restored.free()


static func _check_early_exit(tree: SceneTree, record: Callable) -> void:
	var demo: Demo = _open(tree)
	var phase: Phase = _phase(demo)
	var score: GmgfDemoScore = _score(demo)
	record.call(phase != null and score != null, "提前结束路径装配完成")
	if phase == null or score == null:
		demo.free()
		return
	var blocked: Array[int] = []
	var awards: Array[int] = []
	phase.award_blocked.connect(func(token: int) -> void: blocked.append(token))
	phase.score_awarded.connect(func(value: int) -> void: awards.append(value))
	var before: int = score.value()
	record.call(phase.begin().ok and phase.current() == &"acting", "提前结束路径先开始真实异步动作")
	await tree.process_frame
	var finished: GmgfResult = phase.finish()
	record.call(finished.ok and phase.current() == &"finished", "第二帧到达前从 acting 切换到 finished")
	record.call(blocked.is_empty() and score.value() == before, "离开时旧回调仍在等待，分数 %d" % score.value())
	await tree.process_frame
	record.call(blocked.size() == 1 and blocked[0] > 0,
		"旧异步计分恢复后被 token 拦截，旧 token=%s，分数=%d" % [blocked, score.value()])
	record.call(score.value() == before and awards.is_empty(), "旧回调没有加分或发布计分结果")
	demo.free()


static func _check_guard(tree: SceneTree, record: Callable) -> void:
	var fixture: FileAccess = FileAccess.open(LOW_POWER_PATH, FileAccess.WRITE)
	record.call(fixture != null, "创建分值为 2 的临时动作 JSON")
	if fixture == null:
		return
	fixture.store_string(JSON.stringify([{"id": ACTION_ID, "power": 2, "label": "低分动作"}]))
	fixture.close()
	var demo: Demo = _open(tree, "", LOW_POWER_PATH)
	var phase: Phase = _phase(demo)
	var score: GmgfDemoScore = _score(demo)
	var definition: Variant = demo.definitions.get(ACTION_ID)
	record.call(phase != null and definition is Dictionary and definition.get("power") == 2,
		"相同动作 ID 从临时 JSON 经校验并以 power=2 进入 registry")
	if phase == null or score == null:
		demo.free()
		return
	record.call(phase.begin().ok and phase.current() == &"acting", "低分动作可进入 acting")
	var denied: GmgfResult = phase.finish()
	record.call(not denied.ok and denied.code == &"guard_rejected" and denied.errors.size() == 1
		and denied.errors[0].subject == "finished", "完成守卫拒绝 power=2，诊断码=%s，目标=finished" % denied.code)
	record.call(phase.current() == &"acting" and phase.enter_trace() == PackedStringArray(["idle", "acting"]),
		"守卫拒绝后仍处于 acting")
	await tree.process_frame
	await tree.process_frame
	record.call(score.value() == 2, "守卫拒绝保留本次有效进入，随后提交 registry 中的 2 分")
	demo.free()


static func _check_acting_restore(tree: SceneTree, record: Callable) -> void:
	var original: Demo = _open(tree, ACTING_SLOT)
	var phase: Phase = _phase(original)
	var score: GmgfDemoScore = _score(original)
	record.call(phase != null and score != null, "待续档路径装配完成")
	if phase == null or score == null:
		original.free()
		return
	var blocked: Array[int] = []
	phase.award_blocked.connect(func(token: int) -> void: blocked.append(token))
	record.call(phase.begin().ok and phase.current() == &"acting", "在异步计分仍待执行时进入 acting")
	var saved_score: int = score.value()
	original.free()
	record.call(phase.current().is_empty() and phase.begin().code == &"not_running", "原宿主退树后撤销流程和动作入口")
	_check_archive(ACTING_SLOT, "acting", saved_score, record)

	var restored: Demo = _open(tree, ACTING_SLOT)
	var restored_phase: Phase = _phase(restored)
	var restored_score: GmgfDemoScore = _score(restored)
	record.call(restored_phase != null and restored_score != null, "全新宿主载入 acting 槽位")
	if restored_phase == null or restored_score == null:
		restored.free()
		await tree.process_frame
		await tree.process_frame
		return
	var trace: PackedStringArray = restored_phase.enter_trace()
	record.call(restored_phase.current() == &"acting" and trace == PackedStringArray(["acting"]),
		"acting 读档直接进入一次，记录 %s" % [trace])
	var activity: Array[int] = []
	restored_phase.score_awarded.connect(func(value: int) -> void: activity.append(value))
	restored_phase.award_blocked.connect(func(token: int) -> void: activity.append(token))
	await tree.process_frame
	await tree.process_frame
	record.call(blocked.size() == 1 and score.value() == saved_score, "退树使原宿主的挂起计分失效")
	record.call(restored_score.value() == saved_score and activity.is_empty()
		and restored_phase.current() == &"acting", "读档后两帧无异步计分或拦截，acting 不重放 await")
	record.call(restored_phase.finish().ok and restored_phase.current() == &"finished"
		and restored_score.value() == saved_score, "还原的 acting 可按定义完成，分数保持")
	restored.free()


static func _check_legacy_and_disabled(tree: SceneTree, record: Callable) -> void:
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	manager.register_module("demo.score", 1)
	var seeded: GmgfResult = manager.save(LEGACY_SLOT, {"demo.score": {"score": 7}})
	record.call(seeded.ok, "写入 Phase 2 只有计分的版本 1 快照")
	var enabled: Demo = _open(tree, LEGACY_SLOT)
	var phase: Phase = _phase(enabled)
	var score: GmgfDemoScore = _score(enabled)
	record.call(phase != null and phase.enter_trace() == PackedStringArray(["idle"]) and score != null and score.value() == 7,
		"旧计分档还原分数并从 idle 启动流程")
	enabled.free()

	var disabled: Demo = SCENE.instantiate() as Demo
	var profile: GmgfProfile = disabled.profile.duplicate() as GmgfProfile
	profile.overrides = {Phase.SERVICE: false}
	disabled.profile = profile
	disabled.save_slot = LEGACY_SLOT
	tree.root.add_child(disabled)
	var finish: Button = disabled.get_node("%FinishButton") as Button
	record.call(disabled.start_result.ok and _phase(disabled) == null and not finish.visible,
		"Profile 关闭时流程服务缺席，结束按钮隐藏")
	var result: GmgfActionResult = disabled.perform_action()
	record.call(result.ok and result.new_score == 10, "关闭流程后原动作仍能同步提交计分")
	disabled.free()
	_check_archive(LEGACY_SLOT, "idle", 10, record)


static func _check_invalid_state(tree: SceneTree, record: Callable) -> void:
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	manager.register_module("demo.score", 1)
	manager.register_module("demo.phase", 1)
	var seeded: GmgfResult = manager.save(INVALID_SLOT, {"demo.score": {"score": 11}, "demo.phase": {"state": 42}})
	record.call(seeded.ok, "经 SaveManager 生成 JSON 合法但业务状态无效的存档")
	if not seeded.ok:
		return
	var path: String = "user://saves/%s.json" % INVALID_SLOT
	var before: String = FileAccess.get_file_as_string(path)
	var demo: Demo = _open(tree, INVALID_SLOT)
	var phase: Phase = _phase(demo)
	var score: GmgfDemoScore = _score(demo)
	var notice: Label = demo.get_node("%Diagnostics") as Label
	record.call(phase != null and phase.current() == &"idle" and score != null and score.value() == 0,
		"无效状态档从 idle 启动且不应用同档计分")
	record.call(notice.visible and 'modules["demo.phase"].data.state' in notice.text, "读档诊断定位到流程状态字段")
	demo.free()
	record.call(not before.is_empty() and FileAccess.get_file_as_string(path) == before, "退树保留无效状态档原文")


static func _check_archive(slot: String, state: String, score: int, record: Callable) -> void:
	var path: String = "user://saves/%s.json" % slot
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var modules: Dictionary = raw.get("modules", {}) if raw is Dictionary else {}
	var phase: Dictionary = modules.get("demo.phase", {})
	var data: Dictionary = phase.get("data", {})
	record.call(phase.get("schema_version") == 1 and data.get("state") is String and data == {"state": state},
		"%s 档内 demo.phase.state=%s，schema_version=%s，只含字符串状态 ID"
		% [slot, data.get("state"), phase.get("schema_version")])
	var score_data: Dictionary = modules.get("demo.score", {}).get("data", {})
	var stored_score: Variant = score_data.get("score")
	# 原始 JSON 解码保留数值语义，SaveManager 回读时会还原整数。
	record.call(modules.size() == 2 and score_data.size() == 1
		and (stored_score is float or stored_score is int) and stored_score == score,
		"%s 档仅含两份模块标量快照，计分=%d" % [slot, score])


static func _open(tree: SceneTree, slot: String = "", action_path: String = "") -> Demo:
	var demo: Demo = SCENE.instantiate() as Demo
	demo.save_slot = slot
	if not action_path.is_empty():
		demo.action_data_path = action_path
	tree.root.add_child(demo)
	return demo


static func _phase(demo: Demo) -> Phase:
	var entry: GmgfStartResult.Entry = demo.start_result.entry
	return entry.get_service(Phase.SERVICE) as Phase if entry != null else null


static func _score(demo: Demo) -> GmgfDemoScore:
	var entry: GmgfStartResult.Entry = demo.start_result.entry
	return entry.get_service(GmgfDemoScore.SERVICE) as GmgfDemoScore if entry != null else null


static func _label(demo: Demo) -> Label:
	return demo.get_node("%ScoreLabel") as Label


static func _cleanup(data_root: String, record: Callable) -> void:
	var paths: PackedStringArray = [LOW_POWER_PATH, "user://saves", data_root]
	for slot: String in [FINISHED_SLOT, ACTING_SLOT, LEGACY_SLOT, INVALID_SLOT]:
		for suffix: String in [".json", ".bak.json", ".tmp"]:
			paths.insert(0, "user://saves/" + slot + suffix)
	var failures: PackedStringArray = []
	for path: String in paths:
		if (FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)) and DirAccess.remove_absolute(path) != OK:
			failures.append(path)
	record.call(failures.is_empty(), "清理本轮临时档案和数据文件，未清理路径 %s" % [failures])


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
		var lines: PackedStringArray = file.get_buffer(file.get_length()).get_string_from_ascii().to_lower().split("\n")
		for index: int in range(lines.size()):
			if pattern.search(lines[index]) != null:
				hits.append("%s:%d" % [full_path, index + 1])
	for name: String in directory.get_directories():
		hits.append_array(_scan(path.path_join(name), pattern))
	return hits
