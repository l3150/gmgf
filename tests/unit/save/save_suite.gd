extends RefCounted


class CommitFailureManager extends GmgfSaveManager:
	var block_rollback: bool = false
	var moves: Array[String] = []

	func _rename_file(source: String, destination: String) -> Error:
		moves.append(source.get_file() + "→" + destination.get_file())
		if destination.ends_with("/rollback.json") and (source.ends_with(".tmp") or block_rollback):
			return ERR_CANT_CREATE
		return super._rename_file(source, destination)


## 在独立 user:// 目录覆盖存档公开入口，并在完成后逐条删除测试文件。
static func run(record: Callable) -> void:
	var root: String = "user://gmgf_save_suite_%s_%s" % [OS.get_process_id(), Time.get_ticks_usec()]
	_round_trip(record, root)
	_recover(record, root)
	_unknown(record, root)
	_migrations(record, root)
	_invalid_inputs(record, root)
	_write_failures(record, root)
	_cleanup(record, root)


static func _round_trip(record: Callable, root: String) -> void:
	var manager: GmgfSaveManager = _manager(root)
	manager.register_module("fixture.alpha", 1)
	manager.register_module("fixture.beta", 2)
	var parse_count: int = GmgfSaveManager._json._parse_count
	var data: Dictionary = {
		"fixture.alpha": {
			"instance_id": "fixture-item-01", "counter": 7, "fraction": 3.0,
			"limit": 9223372036854775807, "small": 1.2345678901234567e-100,
			"fraction_rounding": PackedByteArray([0x4e, 0x1f, 0xda, 0x22, 0xb4, 0x03, 0x35, 0xf1]).decode_double(0),
			"fixed_rounding": PackedByteArray([0x74, 0x5e, 0xaf, 0x41, 0xed, 0xbe, 0x59, 0x3f]).decode_double(0),
			"subnormal": PackedByteArray([1, 0, 0, 0, 0, 0, 0, 0]).decode_double(0),
			"control": String.chr(1),
			"entries": [true, null, {"label": '原始 "123" 和 \\ 字符', "minimum": -9223372036854775808}],
		},
		"fixture.beta": {"label": "第二模块", "enabled": false},
	}
	record.call(manager.list_slots().is_empty(), "缺失目录返回空槽位列表")
	record.call(manager.save("first-1_", data).ok, "保存两个模块成功")
	var primary: String = root.path_join("first-1_.json")
	var first_bytes: PackedByteArray = FileAccess.get_file_as_bytes(primary)
	var source: String = first_bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(source)
	record.call(parsed is Dictionary, "主档可由原生 JSON 解析")
	for field: String in ["save_version", "game_version", "profile_id", "checksum", "modules"]:
		record.call(parsed is Dictionary and parsed.has(field), "主档信封含 %s" % field)
	record.call(parsed is Dictionary and parsed.get("modules", {}).get("fixture.beta", {}).get("schema_version") == 2,
		"模块信封记录登记版本")
	record.call(GmgfSaveManager._json._parse_count == parse_count + 1, "首次写入仅解析临时文件一次")
	record.call(manager.verify("first-1_").ok, "主档校验通过")
	var loaded: GmgfResult = manager.load("first-1_")
	var modules: Dictionary = _loaded_modules(loaded)
	record.call(loaded.ok, "两个模块回读成功")
	record.call(modules == data, "模块数据深比较相等，保留 64 位整数和小数")
	record.call(_manager(root).verify("first-1_").ok and GmgfSaveManager._json._parse_count == parse_count + 1,
		"主档内容未变时跨管理器复用读回解析")
	var alpha: Dictionary = modules.get("fixture.alpha", {})
	record.call(typeof(alpha.get("instance_id")) == TYPE_STRING, "持久化 instance_id 是字符串")
	record.call(typeof(alpha.get("counter")) == TYPE_INT and typeof(alpha.get("fraction")) == TYPE_FLOAT,
		"整数与整数值浮点数各自保留类型")
	record.call(not _contains_object(modules), "回读的数据树没有 Object")
	record.call("\\u0001" in source and not String.chr(1) in source, "用标准 JSON 规则转义控制字符")
	if not alpha.is_empty():
		alpha["counter"] = -1
	record.call(_loaded_modules(manager.load("first-1_")) == data, "调用方修改返回值不污染回读缓存")

	var changed: Dictionary = data.duplicate(true)
	changed["fixture.alpha"]["counter"] = 8
	record.call(manager.save("first-1_", changed).ok, "第二次覆盖保存成功")
	var backup: String = root.path_join("first-1_.bak.json")
	record.call(manager.list_slots() == PackedStringArray(["first-1_"]), "临时文件和备份不重复计为槽位")
	record.call(FileAccess.file_exists(backup), "覆盖保存生成备份")
	record.call(FileAccess.get_file_as_bytes(backup) == first_bytes, "备份与首次主档逐字节相同")
	record.call(_loaded_modules(manager.load("first-1_")) == changed, "第二次保存的新主档可通过校验和回读")
	record.call(not FileAccess.file_exists(root.path_join("first-1_.tmp")), "正常提交后临时文件已移走")

	var tampered: String = FileAccess.get_file_as_string(primary).replace('"counter":8', '"counter":9')
	record.call(tampered.length() == source.length() and _write(primary, tampered), "手工篡改单字节并保持 JSON 可解析")
	var rejected: GmgfResult = manager.verify("first-1_")
	record.call(not rejected.ok and rejected.code == &"checksum_mismatch" and "校验和不符" in rejected.message,
		"verify 拒绝已篡改字节并报告校验和不符")
	var recovered: GmgfResult = manager.load("first-1_")
	record.call(recovered.ok and _diagnostic(recovered, &"backup_used", "已回退备份"), "校验和失败时自动回退备份")
	record.call(_loaded_modules(recovered) == data, "校验和失败时实际返回上一份已验证的快照")
	record.call(FileAccess.get_file_as_string(primary) == tampered, "回读备份时主档坏字节原样保留")


static func _recover(record: Callable, root: String) -> void:
	var manager: GmgfSaveManager = _manager(root)
	manager.register_module("fixture.alpha", 1)
	var old: Dictionary = {"fixture.alpha": {"counter": 1}}
	var latest: Dictionary = {"fixture.alpha": {"counter": 2}}
	var primary: String = root.path_join("repair.json")
	var backup: String = root.path_join("repair.bak.json")
	record.call(manager.save("repair", old).ok and manager.save("repair", latest).ok, "准备备份恢复的两代数据")
	var latest_bytes: PackedByteArray = FileAccess.get_file_as_bytes(primary)
	record.call(manager.backup("repair").ok, "显式备份建立最后一次成功保存的快照")
	record.call(FileAccess.get_file_as_bytes(backup) == latest_bytes, "显式备份逐字节复制最新主档")
	record.call(_write(primary, "{broken"), "写入损坏的主档 JSON")
	var loaded: GmgfResult = manager.load("repair")
	record.call(loaded.ok and _diagnostic(loaded, &"backup_used", "已回退备份"), "坏 JSON 自动回退并报告备份")
	record.call(_loaded_modules(loaded) == latest, "坏 JSON 回读最后一次成功保存的数据")
	record.call(not manager.backup("repair").ok and FileAccess.get_file_as_bytes(backup) == latest_bytes,
		"显式备份拒绝坏主档并保留原备份")
	record.call(manager.save("repair", old).ok, "从可用备份重新保存损坏槽位")
	record.call(FileAccess.get_file_as_bytes(backup) == latest_bytes, "重新保存时有效备份未被坏主档覆盖")

	var directory: DirAccess = DirAccess.open(root)
	var bad_path: String = root.path_join("no_backup.json")
	record.call(_write(bad_path, "{bad"), "准备只有坏主档的槽位")
	var before: PackedStringArray = directory.get_files()
	loaded = manager.load("no_backup")
	record.call(not loaded.ok and loaded.code == &"json_parse_failed" and "no_backup.json" in loaded.message
		and "第 1 行" in loaded.message, "坏档且无备份时失败并定位主档语法错误")
	record.call(loaded.errors.size() == 2 and "no_backup.bak.json" in loaded.errors[1].subject,
		"失败收集了主档及备份的错误")
	record.call(directory.get_files() == before and FileAccess.get_file_as_string(bad_path) == "{bad",
		"坏档且无备份时没有创建、删除或改写文件")
	record.call(_write(backup, "{badbackup") and _write(primary, "{badmain"), "准备主备都坏的槽位")
	loaded = manager.load("repair")
	record.call(not loaded.ok and loaded.errors.size() == 2, "两份损坏时返回全部读取错误")
	record.call(FileAccess.get_file_as_string(backup) == "{badbackup" and FileAccess.get_file_as_string(primary) == "{badmain",
		"两份损坏时维持两份原文件")
	record.call(not manager.save("repair", old).ok and FileAccess.get_file_as_string(primary) == "{badmain",
		"没有可信快照时拒绝覆盖，避免丢失未知的数据")

	var body: String = '{"game_version":"0.0.0","modules":{"fixture.alpha":{"data":{"instance_id":42},"schema_version":-1}},"profile_id":77,"save_version":1}'
	var invalid: String = '{"checksum":"%s",%s' % [body.sha256_text(), body.substr(1)]
	record.call(_write(root.path_join("invalid_fields.json"), invalid), "准备完整性通过但多个字段非法的快照")
	var fields: GmgfResult = manager.verify("invalid_fields")
	record.call(not fields.ok and fields.errors.size() == 3, "主档校验一次收集信封和数据字段的全部错误")
	record.call(_diagnostic(fields, &"invalid_envelope", "profile_id")
		and _diagnostic(fields, &"invalid_schema_version", "fixture.alpha")
		and _diagnostic(fields, &"invalid_data", ".data.instance_id"), "校验错误分别定位到三个字段")


static func _unknown(record: Callable, root: String) -> void:
	var writer: GmgfSaveManager = _manager(root)
	writer.register_module("gameplay.ghost", 4)
	writer.register_module("fixture.alpha", 1)
	var ghost: Dictionary = {"data": ["保留", 4294967297], "instance_id": "fixture-ghost"}
	var known: Dictionary = {"counter": 3}
	record.call(writer.save("unknown", {"gameplay.ghost": ghost, "fixture.alpha": known}).ok,
		"由已登记模块生成带版本的未知模块夹具")
	var reader: GmgfSaveManager = _manager(root)
	reader.register_module("fixture.alpha", 1)
	var loaded: GmgfResult = reader.load("unknown")
	record.call(loaded.ok and loaded.value["unknown"] == {"gameplay.ghost": ghost}, "未知模块原始数据单列返回")
	record.call(_loaded_modules(loaded) == {"fixture.alpha": known}, "已登记模块输出公开数据")
	record.call(_diagnostic(loaded, &"unknown_module", "gameplay.ghost"), "诊断指出保留的未知模块 ID")
	if loaded.ok:
		loaded.value["unknown"]["gameplay.ghost"]["data"].clear()
	record.call(reader.save("unknown", _loaded_modules(loaded)).ok, "只回写已登记模块的数据")
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(root.path_join("unknown.json"))
	record.call(bytes.get_string_from_utf8().find('"gameplay.ghost"') >= 0, "回写文件原始字节仍含未知模块 ID")
	record.call(_loaded_modules(writer.load("unknown")) == {"gameplay.ghost": ghost, "fixture.alpha": known},
		"未知模块的原数据和原版本可以被原模块完整读回")
	record.call(reader.save("unknown", {"gameplay.ghost": {}, "fixture.alpha": known}).ok
		and _loaded_modules(writer.load("unknown")).get("gameplay.ghost") == ghost,
		"提交空字典也不能清空仍未登记的模块快照")
	reader.register_module("gameplay.ghost", 4)
	record.call(_loaded_modules(reader.load("unknown")).get("gameplay.ghost") == ghost,
		"重新登记后同一数据恢复为可导入模块")


static func _migrations(record: Callable, root: String) -> void:
	var writer: GmgfSaveManager = _manager(root)
	writer.register_module("fixture.migration", 0)
	var initial: Dictionary = {"fixture.migration": {"counter": 12}}
	record.call(writer.save("migrate", initial).ok, "旧版本夹具从真实存档入口生成")
	var reader: GmgfSaveManager = _manager(root)
	var versions: Array[int] = []
	reader.register_module("fixture.migration", 1, func(version: int, data: Dictionary) -> Dictionary:
		versions.append(version)
		data["label"] = "已更新"
		return data
	)
	var path: String = root.path_join("migrate.json")
	var before: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var loaded: GmgfResult = reader.load("migrate")
	record.call(loaded.ok, "迁移成功")
	record.call(versions == [0], "迁移恰调用一次并传入旧版 0")
	record.call(_loaded_modules(loaded) == {"fixture.migration": {"counter": 12, "label": "已更新"}},
		"模块迁移返回值进入公开快照")
	record.call(_diagnostic(loaded, &"module_migrated", "已迁移 0→1"), "迁移诊断带 0→1 版本")
	record.call(FileAccess.get_file_as_bytes(path) == before, "迁移成功也只修改临时数据")
	record.call(reader.save("migrate", _loaded_modules(loaded)).ok, "显式保存写入已迁移快照")
	record.call(_loaded_modules(reader.load("migrate")) == _loaded_modules(loaded) and versions == [0],
		"重新加载已保存的新版本时无需再次迁移")
	var future: GmgfResult = writer.load("migrate")
	record.call(not future.ok and future.code == &"unsupported_schema_version", "发现更高模块版本时拒绝降级")

	record.call(writer.save("migration_error", initial).ok, "准备脚本错误夹具")
	var error_path: String = root.path_join("migration_error.json")
	before = FileAccess.get_file_as_bytes(error_path)
	var output: Array = []
	var exit_code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/support/save_fixtures/migration_error_check.gd", "--", root,
	], output, true)
	var observed: String = String(output[0]) if not output.is_empty() else ""
	record.call("P2-03 migration assertion" in observed, "隔离进程观察到真实 GDScript 断言错误")
	record.call(exit_code == 0 and "MIGRATION_CHECK failed=1 located=1 unchanged=1" in observed,
		"迁移脚本错误变为带模块位置的失败结果")
	record.call(not before.is_empty() and FileAccess.get_file_as_bytes(error_path) == before,
		"迁移失败前后主档字节一致")
	record.call(not FileAccess.file_exists(root.path_join("migration_error.bak.json")),
		"迁移失败没有创建备份")

	writer.register_module("fixture.second", 0)
	record.call(writer.save("migration_multiple", {
		"fixture.migration": {"counter": 1}, "fixture.second": {"counter": 2},
	}).ok, "准备含两个低版本模块的夹具")
	var invalid_reader: GmgfSaveManager = _manager(root)
	invalid_reader.register_module("fixture.migration", 1)
	invalid_reader.register_module("fixture.second", 1)
	var failures: GmgfResult = invalid_reader.load("migration_multiple")
	record.call(not failures.ok and failures.errors.size() == 2
		and "fixture.migration" in failures.errors[0].subject and "fixture.second" in failures.errors[1].subject,
		"迁移一次收集两个模块的错误并分别定位")


static func _invalid_inputs(record: Callable, root: String) -> void:
	var manager: GmgfSaveManager = _manager(root)
	manager.register_module("fixture.alpha", 1)
	var node: Node = Node.new()
	var rejected: GmgfResult = manager.save("node", {"fixture.alpha": {
		"x": node, "entries": [{"instance_id": 42}], "another": node,
	}})
	node.free()
	record.call(not rejected.ok, "拒绝写入 Node 对象引用")
	record.call(_diagnostic(rejected, &"invalid_data", ".x"), "Node 诊断指向 x 键路径")
	record.call(_diagnostic(rejected, &"invalid_data", ".entries[0].instance_id"), "数字运行时实例 ID 被拒绝")
	record.call(rejected.errors.size() == 3 and _diagnostic(rejected, &"invalid_data", ".another"),
		"一次收集多个嵌套数据错误")
	record.call(not FileAccess.file_exists(root.path_join("node.json")), "拒绝非法数据后主档未创建")
	record.call(not FileAccess.file_exists(root.path_join("node.tmp")), "拒绝非法数据后临时文件未创建")
	var rejected_resource: GmgfResult = manager.save("object", {"fixture.alpha": {"x": Resource.new()}})
	record.call(not rejected_resource.ok and _diagnostic(rejected_resource, &"invalid_data", ".x"),
		"对象数据须由模块导出为值或稳定 ID")
	var cycle: Dictionary = {}
	cycle["cycle"] = cycle
	var cyclic: GmgfResult = manager.save("cycle", {"fixture.alpha": cycle})
	cycle.clear()
	record.call(not cyclic.ok and _diagnostic(cyclic, &"invalid_data", ".cycle"), "循环容器报告字段位置")

	var invalid_root: String = root.path_join("invalid")
	manager.configure(invalid_root)
	for invalid: String in ["../evil", "", "a".repeat(33), "a/b", "中文", "tail\n"]:
		var save_result: GmgfResult = manager.save(invalid, {})
		record.call(not save_result.ok and save_result.code == &"invalid_slot", "拒绝非法槽位 %s" % JSON.stringify(invalid))
		record.call(manager.load(invalid).code == &"invalid_slot" and manager.verify(invalid).code == &"invalid_slot"
			and manager.backup(invalid).code == &"invalid_slot", "其他文件入口同样拒绝 %s" % JSON.stringify(invalid))
	record.call(not DirAccess.dir_exists_absolute(invalid_root) and not FileAccess.file_exists(root.path_join("evil.json")),
		"非法槽位未创建目录或任何越界文件")
	manager.configure(root)
	var one: Dictionary = {"fixture.alpha": {"counter": 21}}
	var two: Dictionary = {"fixture.alpha": {"counter": 22}}
	record.call(manager.save("slot_one", one).ok and manager.save("slot_two", two).ok, "写入两个独立槽位")
	record.call(_loaded_modules(manager.load("slot_one")) == one, "槽位一读回自身数据")
	record.call(_loaded_modules(manager.load("slot_two")) == two, "槽位二读回自身数据")
	record.call(manager.save("e".repeat(32), {}).ok, "允许 32 字符槽位和空模块字典")
	var empty: GmgfResult = manager.load("e".repeat(32))
	record.call(empty.ok and empty.value["modules"] == {} and empty.value["unknown"] == {},
		"空模块字典从文件读回后仍为空")


static func _write_failures(record: Callable, root: String) -> void:
	var writer: GmgfSaveManager = _manager(root)
	writer.register_module("fixture.alpha", 1)
	var old: Dictionary = {"fixture.alpha": {"counter": 30}}
	var changed: Dictionary = {"fixture.alpha": {"counter": 31}}
	record.call(writer.save("blocked", old).ok, "准备旧档用于真实文件系统故障")
	var path: String = root.path_join("blocked.json")
	var before: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var temporary: String = root.path_join("blocked.tmp")
	var backup: String = root.path_join("blocked.bak.json")
	record.call(DirAccess.make_dir_absolute(temporary) == OK, "用目录阻挡临时写入")
	var result: GmgfResult = writer.save("blocked", changed)
	record.call(not result.ok and ".tmp" in result.message, "临时文件打开失败可定位")
	record.call(FileAccess.get_file_as_bytes(path) == before and not FileAccess.file_exists(backup),
		"临时写入失败保留旧档且未进入备份轮换")
	record.call(DirAccess.remove_absolute(temporary) == OK and DirAccess.make_dir_absolute(backup) == OK,
		"用目录阻挡主档轮换")
	result = writer.save("blocked", changed)
	record.call(not result.ok and result.code == &"backup_failed", "原生备份重命名失败带路径诊断")
	record.call(FileAccess.get_file_as_bytes(path) == before and not FileAccess.file_exists(temporary),
		"备份轮换失败保留主档并清理新临时文件")
	record.call(DirAccess.remove_absolute(backup) == OK, "移除备份故障目录")

	record.call(writer.save("rollback", old).ok, "准备最后一次改名失败的旧档")
	var failing: CommitFailureManager = CommitFailureManager.new()
	failing.configure(root)
	failing.register_module("fixture.alpha", 1)
	path = root.path_join("rollback.json")
	before = FileAccess.get_file_as_bytes(path)
	result = failing.save("rollback", changed)
	record.call(not result.ok and result.code == &"commit_failed", "模拟最终改名失败可定位")
	record.call(failing.moves == ["rollback.json→rollback.bak.json", "rollback.tmp→rollback.json", "rollback.bak.json→rollback.json"],
		"先轮换旧档，再提交临时档，失败后恢复旧档")
	record.call(FileAccess.get_file_as_bytes(path) == before and not FileAccess.file_exists(root.path_join("rollback.tmp")),
		"提交失败时旧主档原字节恢复且临时文件已清理")
	failing.block_rollback = true
	result = failing.save("rollback", changed)
	record.call(not result.ok and _diagnostic(result, &"rollback_failed", "rollback.bak.json"),
		"回滚改名也失败时给出旧档所在路径")
	record.call(FileAccess.get_file_as_bytes(root.path_join("rollback.bak.json")) == before,
		"回滚改名失败后旧档原字节仍在备份")
	var recovered: GmgfResult = failing.load("rollback")
	record.call(_loaded_modules(recovered) == old and _diagnostic(recovered, &"backup_used", "已回退备份"),
		"主档缺失时可从备份读回")
	record.call(failing.list_slots().has("rollback"), "只剩备份的槽位仍可列出")


static func _manager(root: String) -> GmgfSaveManager:
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	manager.configure(root)
	return manager


static func _loaded_modules(result: GmgfResult) -> Dictionary:
	return result.value["modules"] if result.ok else {}


static func _diagnostic(result: GmgfResult, code: StringName, text: String) -> bool:
	var diagnostics: Array[GmgfDiagnostic] = result.value["diagnostics"] if result.ok else result.errors
	for diagnostic: GmgfDiagnostic in diagnostics:
		if diagnostic.code == code and text in diagnostic.message:
			return true
	return false


static func _contains_object(value: Variant) -> bool:
	if value is Dictionary or value is Array:
		var children: Array = value.values() if value is Dictionary else value
		return children.any(_contains_object)
	return typeof(value) == TYPE_OBJECT


static func _write(path: String, source: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var stored: bool = file.store_string(source)
	file.close()
	return stored


static func _cleanup(record: Callable, root: String) -> void:
	var directory: DirAccess = DirAccess.open(root)
	var clean: bool = directory != null
	if directory != null:
		for file: String in directory.get_files():
			clean = directory.remove(file) == OK and clean
		for child: String in directory.get_directories():
			clean = directory.remove(child) == OK and clean
		directory = null
	record.call(DirAccess.remove_absolute(root) == OK and clean, "清理独立的 user:// 存档测试目录")
