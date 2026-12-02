extends RefCounted

const Demo = preload("res://examples/minimal_demo/main.gd")
const SCENE: PackedScene = preload("res://examples/minimal_demo/main.tscn")
const ACTIONS: String = "res://examples/minimal_demo/data/actions.json"
const ACTION_ID: String = "demo.complete_action"
const SLOT: String = "p2demo"
const MAIN: String = "user://saves/p2demo.json"
const BACKUP: String = "user://saves/p2demo.bak.json"
const EDITED_ACTIONS: String = "user://actions_changed.json"
const INVALID_ACTIONS: String = "user://actions_invalid.json"
const CUSTOM_DIR: String = "application/config/custom_user_dir_name"
const USE_CUSTOM_DIR: String = "application/config/use_custom_user_dir"
const PRE_INTEGRATION_FLOOR: int = 425


## 运行真实 Demo 场景和 JSON 文件，并把用户数据定向到本轮独占目录。
static func run(tree: SceneTree, record: Callable, earlier_passes: int) -> void:
	if earlier_passes >= 0:
		record.call(earlier_passes >= PRE_INTEGRATION_FLOOR,
			"all 进入 integration2 前已通过 %d 条，前序门槛 %d" % [earlier_passes, PRE_INTEGRATION_FLOOR])
	var previous_name: Variant = ProjectSettings.get_setting(CUSTOM_DIR)
	var previous_flag: Variant = ProjectSettings.get_setting(USE_CUSTOM_DIR)
	var previous_path: String = ProjectSettings.globalize_path(MAIN)
	var isolated_name: String = "GMGF-P2-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	ProjectSettings.set_setting(CUSTOM_DIR, isolated_name)
	ProjectSettings.set_setting(USE_CUSTOM_DIR, true)
	var current_path: String = ProjectSettings.globalize_path(MAIN)
	var isolated: bool = current_path != previous_path and isolated_name in current_path
	record.call(isolated, "user:// 存档隔离到本轮独占目录")
	if isolated:
		var data_root: String = ProjectSettings.globalize_path("user://")
		var created: Error = DirAccess.make_dir_recursive_absolute(data_root)
		record.call(created == OK, "创建隔离的用户数据根目录")
		if created == OK:
			_check_demo(tree, record)
			_check_invalid_actions(tree, record)
		_cleanup(record)
	ProjectSettings.set_setting(USE_CUSTOM_DIR, previous_flag)
	ProjectSettings.set_setting(CUSTOM_DIR, previous_name)
	record.call(ProjectSettings.globalize_path(MAIN) == previous_path, "恢复运行前的 user:// 路径")

	var hits: PackedStringArray = _scan_addon("res://addons/gmgf")
	record.call(hits.is_empty(), "addon 静态扫描命中 %d 处：%s" % [hits.size(), hits])


static func _check_demo(tree: SceneTree, record: Callable) -> void:
	var loader: GmgfDataLoader = GmgfDataLoader.new()
	var source: GmgfResult = loader.load_json(ACTIONS)
	record.call(source.ok and source.value is Array, "读取仓库实际 actions.json")
	if not source.ok or not source.value is Array:
		return
	var rows: Array = source.value
	var source_definition: Dictionary = _find_action(rows)
	var expected: Variant = source_definition.get("power")
	record.call(expected is float or expected is int, "从原始 JSON 获得数值 power=%s" % expected)

	var first: Demo = _open(tree, ACTIONS, SLOT)
	record.call(first.start_result.ok and first.definitions.count() == 2,
		"动作 JSON 通过 schema，registry.count()=%d" % first.definitions.count())
	var definition: Dictionary = first.definitions.get(ACTION_ID) if first.definitions.has(ACTION_ID) else {}
	var power: Variant = definition.get("power")
	record.call(power is int and expected != null and power == expected,
		"按 definition_id 查询 %s，索引 power=%s，JSON power=%s" % [ACTION_ID, power, expected])
	var bonus: Variant = first.definitions.get("demo.bonus_action")
	record.call(not definition.has("cooldown") and bonus is Dictionary and bonus.get("cooldown") == 2.0,
		"两条定义分别覆盖 cooldown 缺省与提供")
	var score: GmgfDemoScore = _score(first)
	record.call(score != null and score.value() == 0 and _score_label(first).text == "0",
		"无档启动后计分和标签都为 0")
	var button: Button = first.get_node("%ActionButton") as Button
	record.call(not button.disabled and button.text == source_definition.get("label"), "按钮文案取自 JSON 的 label")
	button.emit_signal("pressed")
	record.call(score != null and expected != null and score.value() == expected,
		"真实按钮动作后的分数等于定义 power=%s" % expected)
	record.call(expected != null and _score_label(first).text == str(int(expected)), "按钮动作刷新分数标签")
	first.free()

	record.call(FileAccess.file_exists(MAIN), "退出后存在 user://saves/p2demo.json")
	var snapshot: Dictionary = _read_snapshot(MAIN, "demo.score")
	var stored_score: Variant = snapshot.get("data", {}).get("score")
	record.call(stored_score != null and stored_score == expected,
		"modules[\"demo.score\"].data.score=%s" % stored_score)
	record.call(snapshot.get("schema_version") == 1, "demo.score 存档 schema_version=1")
	if not power is int or stored_score == null:
		return
	_check_changed_power(tree, record, rows, power)
	record.call(loader.parse_count(ACTIONS) == 1, "原始动作文件在同一进程只解析一次")
	_check_restore(tree, record, score, int(stored_score))
	record.call(loader.parse_count(ACTIONS) == 1, "跨宿主重复加载仍只解析一次原始动作文件")


static func _check_changed_power(tree: SceneTree, record: Callable, rows: Array, original: int) -> void:
	var changed_rows: Array = rows.duplicate(true)
	var edited: int = original + 1 if original < GmgfDemoScore.MAX_SCORE else original - 1
	var changed: Dictionary = _find_action(changed_rows)
	changed["power"] = edited
	if not _write_file(EDITED_ACTIONS, JSON.stringify(changed_rows), record):
		return
	var demo: Demo = _open(tree, EDITED_ACTIONS)
	var indexed: Variant = demo.definitions.get(ACTION_ID)
	record.call(demo.start_result.ok and demo.definitions.count() == 2
		and indexed is Dictionary and indexed.get("power") == edited, "临时 JSON 重新校验并索引 power=%d" % edited)
	var result: GmgfActionResult = demo.perform_action()
	var score: GmgfDemoScore = _score(demo)
	record.call(result.ok and score != null and result.new_score == edited and score.value() == edited,
		"动作分数随临时 JSON 从 %d 变为 %d，实际结果 %d" % [original, edited, result.new_score])
	var loader: GmgfDataLoader = GmgfDataLoader.new()
	record.call(loader.parse_count(EDITED_ACTIONS) == 1 and _find_action(rows).get("power") == original,
		"临时副本只解析一次，原始共享定义保持 power=%d" % original)
	demo.free()


static func _check_restore(tree: SceneTree, record: Callable, first_score: GmgfDemoScore, stored: int) -> void:
	var second: Demo = _open(tree, ACTIONS, SLOT)
	var second_score: GmgfDemoScore = _score(second)
	record.call(second.start_result.ok and second_score != null and second_score != first_score, "第二个宿主发布独立计分实例")
	record.call(second_score != null and second_score.value() == stored and _score_label(second).text == str(stored),
		"全新宿主从同一槽还原 %d，绑定 UI 时已可见" % stored)
	second.free()

	var writer: GmgfSaveManager = GmgfSaveManager.new()
	writer.register_module("demo.score", 1)
	writer.register_module("gameplay.ghost", 7)
	var ghost: Dictionary = {"payload": ["保留", 41]}
	var seeded: GmgfResult = writer.save(SLOT, {"demo.score": {"score": stored}, "gameplay.ghost": ghost})
	record.call(seeded.ok, "经 SaveManager 写入附带 gameplay.ghost 的同一槽位")
	var ghost_reader: Demo = _open(tree, ACTIONS, SLOT)
	var ghost_notice: Label = _diagnostic_label(ghost_reader)
	record.call(ghost_reader.start_result.ok and ghost_notice.visible and "gameplay.ghost" in ghost_notice.text,
		"Demo 读回含未知模块的档案并显示诊断")
	ghost_reader.free()
	var restored_ghost: Dictionary = _read_snapshot(MAIN, "gameplay.ghost")
	var checked: GmgfResult = writer.load(SLOT)
	record.call(checked.ok and checked.value["modules"].get("gameplay.ghost") == ghost
		and restored_ghost.get("schema_version") == 7,
		"Demo 退出重存后保留未知模块 gameplay.ghost 的数据与版本")
	record.call(_read_snapshot(BACKUP, "gameplay.ghost") == restored_ghost and not restored_ghost.is_empty(),
		"Demo 重存把原有的含未知模块主档轮换为备份")
	if not _write_file(MAIN, "{\n invalid JSON", record):
		return
	var recovered: Demo = _open(tree, ACTIONS, SLOT)
	var recovery: Label = _diagnostic_label(recovered)
	var recovered_score: GmgfDemoScore = _score(recovered)
	record.call(recovered.start_result.ok and recovered_score != null and recovered_score.value() == stored,
		"主档 JSON 损坏时启动并从备份还原 %d" % stored)
	record.call(recovery.visible and "已回退备份" in recovery.text and "p2demo.json" in recovery.text,
		"备份恢复后 Label 显示错误摘要")
	recovered.free()
	record.call(writer.verify(SLOT).ok, "恢复后退出会修复主档")

	var corrupted: String = "[invalid"
	var main_written: bool = _write_file(MAIN, corrupted, record)
	var backup_written: bool = _write_file(BACKUP, corrupted, record)
	if not main_written or not backup_written:
		return
	var rejected: Demo = _open(tree, ACTIONS, SLOT)
	var error_label: Label = _diagnostic_label(rejected)
	var empty_score: GmgfDemoScore = _score(rejected)
	record.call(rejected.start_result.ok and empty_score != null and empty_score.value() == 0,
		"主档和备份均损坏时场景仍启动，分数为 0")
	record.call(error_label.visible and "存档读取失败" in error_label.text
		and "p2demo.json" in error_label.text and "p2demo.bak.json" in error_label.text,
		"损坏双档时 Label 同时定位主档和备份")
	rejected.free()
	record.call(FileAccess.get_file_as_string(MAIN) == corrupted and FileAccess.get_file_as_string(BACKUP) == corrupted,
		"未能还原时退出保留原档字节")


static func _check_invalid_actions(tree: SceneTree, record: Callable) -> void:
	var invalid: String = '[{"id":"demo.complete_action","power":0},{"id":"demo.complete_action","power":2,"label":"重复"}]'
	if not _write_file(INVALID_ACTIONS, invalid, record):
		return
	var demo: Demo = _open(tree, INVALID_ACTIONS)
	var label: Label = _diagnostic_label(demo)
	record.call(not demo.start_result.ok and demo.start_result.entry == null and demo.definitions.count() == 0,
		"非法动作定义使启动失败且不发布部分索引")
	record.call(label.visible and "动作数据加载失败" in label.text and "actions[0].power" in label.text
		and "actions[0].label" in label.text and "actions[1].id" in label.text,
		"Label 一次展示非法 JSON 定义的分值、必填字段和重复 ID 诊断")
	var button: Button = demo.get_node("%ActionButton") as Button
	record.call(button.disabled and not demo.perform_action().ok, "数据失败时按钮及动作入口均不可用")
	demo.free()


static func _open(tree: SceneTree, path: String, slot: String = "") -> Demo:
	var demo: Demo = SCENE.instantiate() as Demo
	demo.action_data_path = path
	demo.save_slot = slot
	tree.root.add_child(demo)
	return demo


static func _score(demo: Demo) -> GmgfDemoScore:
	if demo.start_result.entry == null:
		return null
	return demo.start_result.entry.get_service(GmgfDemoScore.SERVICE) as GmgfDemoScore


static func _score_label(demo: Demo) -> Label:
	return demo.get_node("%ScoreLabel") as Label


static func _diagnostic_label(demo: Demo) -> Label:
	return demo.get_node("%Diagnostics") as Label


static func _find_action(rows: Array) -> Dictionary:
	for row: Variant in rows:
		if row is Dictionary and row.get("id") == ACTION_ID:
			return row
	return {}


static func _read_snapshot(path: String, module_id: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parser: JSON = JSON.new()
	if parser.parse(file.get_as_text()) == OK and parser.data is Dictionary:
		return parser.data.get("modules", {}).get(module_id, {})
	return {}


static func _write_file(path: String, source: String, record: Callable) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	var ok: bool = file != null and file.store_string(source)
	if file != null:
		file.close()
	record.call(ok, "写入本轮临时文件 %s" % path)
	return ok


static func _cleanup(record: Callable) -> void:
	var clean: bool = true
	for path: String in [MAIN, BACKUP, "user://saves/p2demo.tmp", EDITED_ACTIONS, INVALID_ACTIONS]:
		if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
			clean = false
	for path: String in ["user://saves", ProjectSettings.globalize_path("user://").trim_suffix("/")]:
		if DirAccess.dir_exists_absolute(path) and DirAccess.remove_absolute(path) != OK:
			clean = false
	record.call(clean, "清理本轮临时动作文件和 p2demo 档案")


static func _scan_addon(path: String) -> PackedStringArray:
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
		# 与 compat 一样覆盖全部文件、忽略大小写并按行定位。
		var lines: PackedStringArray = file.get_buffer(file.get_length()).get_string_from_ascii().to_lower().split("\n")
		for index: int in range(lines.size()):
			var line: String = lines[index]
			if "demo." in line or "examples/" in line or "tests/" in line or "res://examples" in line or "res://tests" in line:
				hits.append("%s:%d" % [full_path, index + 1])
	for name: String in directory.get_directories():
		hits.append_array(_scan_addon(path.path_join(name)))
	return hits
