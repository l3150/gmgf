class_name GmgfSaveManager
extends RefCounted
## 由宿主持有，在主线程同步协调模块快照、备份与迁移。

const SaveJson = preload("save_json.gd")

const _SAVE_VERSION: int = 1
const _DEFAULT_ROOT: String = "user://saves"
const _SLOT_PATTERN: String = r"\A[A-Za-z0-9_-]{1,32}\z"


class MigrationErrorMonitor extends Logger:
	var failed: bool = false
	var _thread_id: int = OS.get_thread_caller_id()

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT and OS.get_thread_caller_id() == _thread_id:
			failed = true


var _root: String = _DEFAULT_ROOT
var _registrations: Dictionary[String, Dictionary] = {}
var _slot_names: RegEx = RegEx.create_from_string(_SLOT_PATTERN)

# 同进程的管理器共享按路径记录的最近一次读取，重读字节以识别外部变更。
static var _reads: Dictionary[String, Dictionary] = {}
static var _json: SaveJson = SaveJson.new()


## 设置存档目录。首次写入时创建目录，模块登记随管理器保留。
func configure(root: String = _DEFAULT_ROOT) -> void:
	_root = root.simplify_path()


## 登记模块的当前 schema 版本和可选迁移函数。同 ID 后次登记覆盖前次。
func register_module(module_id: String, schema_version: int, migrate: Callable = Callable()) -> void:
	_registrations[module_id] = {"schema_version": schema_version, "migrate": migrate}


## 保存模块导出的数据，并保留当前槽位中已有的未知模块快照。
func save(slot: String, modules: Dictionary) -> GmgfResult:
	if not _valid_slot(slot):
		return _slot_failure(slot)
	var path: String = _root.path_join(slot + ".json")
	var backup_path: String = _root.path_join(slot + ".bak.json")
	var errors: Array[GmgfDiagnostic] = []
	var snapshots: Dictionary = {}
	for key: Variant in modules:
		if not key is String:
			_add_error(errors, &"invalid_module_id", path + ":modules[%s]" % type_string(typeof(key)),
				"模块 ID 必须是非空字符串")
			continue
		var subject: String = _module_path(path, key)
		if key.is_empty():
			_add_error(errors, &"invalid_module_id", subject, "模块 ID 必须是非空字符串")
			continue
		if not modules[key] is Dictionary:
			_add_error(errors, &"invalid_data", subject, "模块导出值必须是字典")
		var registration: Dictionary = _registrations.get(key, {})
		snapshots[key] = {"schema_version": registration.get("schema_version", 0), "data": modules[key]}

	var primary: GmgfResult
	var previous: Dictionary = {}
	var rotate_primary: bool = false
	if FileAccess.file_exists(path):
		primary = _read_document(path)
		if primary.ok:
			previous = primary.value
			rotate_primary = true
		else:
			var recovered: GmgfResult = _read_document(backup_path)
			if recovered.ok and primary.code != &"unsupported_save_version":
				previous = recovered.value
			else:
				errors.append_array(primary.errors)
				if not recovered.ok:
					errors.append_array(recovered.errors)
	elif FileAccess.file_exists(backup_path):
		var recovered: GmgfResult = _read_document(backup_path)
		if recovered.ok:
			previous = recovered.value
		else:
			errors.append_array(recovered.errors)

	var previous_modules: Dictionary = previous.get("modules", {})
	for id: String in previous_modules:
		if _registrations.has(id):
			continue
		if snapshots.has(id):
			errors.append_array(_json.validate_data(snapshots[id]["data"], _module_path(path, id) + ".data"))
		snapshots[id] = previous_modules[id]

	for id: String in snapshots:
		if snapshots[id]["schema_version"] < 0:
			_add_error(errors, &"invalid_schema_version", _module_path(path, id), "schema_version 必须为非负整数")
	var document: Dictionary = {
		"save_version": _SAVE_VERSION,
		"game_version": ProjectSettings.get_setting("application/config/version", "0.0.0"),
		"profile_id": previous.get("profile_id", "default"),
		"modules": snapshots,
	}
	var encoded: GmgfResult = _json.encode(document, path)
	errors.append_array(encoded.errors)
	if not errors.is_empty():
		return _errors_result(errors)

	var error: Error = DirAccess.make_dir_recursive_absolute(_root)
	if error != OK:
		return _failure(&"directory_failed", _root, error_string(error))
	var temporary: String = _root.path_join(slot + ".tmp")
	var written: GmgfResult = _write_verified(temporary, encoded.value)
	if not written.ok:
		return written

	if rotate_primary:
		error = _move(path, backup_path)
		if error != OK:
			return _discard_temp(temporary, _failure(&"backup_failed", backup_path, error_string(error)))
	# 主档损坏时保留已验证的备份，直接替换损坏的主档。
	error = _move(temporary, path)
	if error != OK:
		var failure: GmgfResult = _failure(&"commit_failed", path, error_string(error))
		if rotate_primary:
			var rollback_error: Error = _move(backup_path, path)
			if rollback_error != OK:
				_add_error(failure.errors, &"rollback_failed", backup_path,
					"旧档保留在备份路径，恢复主档失败：" + error_string(rollback_error))
		return _discard_temp(temporary, failure)
	return GmgfResult.success(null)


## 读取主档，主档读取或校验失败时尝试备份。迁移结果仅交付给调用方。
func load(slot: String) -> GmgfResult:
	if not _valid_slot(slot):
		return _slot_failure(slot)
	var path: String = _root.path_join(slot + ".json")
	var read: GmgfResult = _read_document(path)
	var diagnostics: Array[GmgfDiagnostic] = []
	if not read.ok:
		var main_errors: Array[GmgfDiagnostic] = read.errors
		path = _root.path_join(slot + ".bak.json")
		read = _read_document(path)
		if not read.ok:
			var errors: Array[GmgfDiagnostic] = []
			errors.append_array(main_errors)
			errors.append_array(read.errors)
			return _errors_result(errors)
		_add_error(diagnostics, &"backup_used", path, "已回退备份（%s）" % main_errors[0].message)

	var modules: Dictionary = {}
	var unknown: Dictionary = {}
	var errors: Array[GmgfDiagnostic] = []
	var snapshots: Dictionary = read.value["modules"]
	var registrations: Dictionary = _registrations.duplicate()
	for id: String in snapshots:
		var entry: Dictionary = snapshots[id]
		var data: Dictionary = entry["data"].duplicate(true)
		var subject: String = _module_path(path, id)
		if not registrations.has(id):
			unknown[id] = data
			_add_error(diagnostics, &"unknown_module", subject, "未知模块，保留存档数据")
			continue
		var stored: int = entry["schema_version"]
		var current: int = registrations[id]["schema_version"]
		if stored > current:
			_add_error(errors, &"unsupported_schema_version", subject,
				"存档 schema_version 为 %d，当前版本为 %d" % [stored, current])
			continue
		if stored < current:
			var migrated: GmgfResult = _migrate(registrations[id]["migrate"], stored, data, subject)
			if not migrated.ok:
				errors.append_array(migrated.errors)
				continue
			data = migrated.value
			var validation_errors: Array[GmgfDiagnostic] = _json.validate_data(data, subject + ".data")
			if not validation_errors.is_empty():
				errors.append_array(validation_errors)
				continue
			_add_error(diagnostics, &"module_migrated", subject, "已迁移 %d→%d" % [stored, current])
		modules[id] = data
	if not errors.is_empty():
		return _errors_result(errors)
	return GmgfResult.success({"modules": modules, "unknown": unknown, "diagnostics": diagnostics})


## 只校验指定槽位的主档，返回文件、格式和校验和诊断。
func verify(slot: String) -> GmgfResult:
	if not _valid_slot(slot):
		return _slot_failure(slot)
	var read: GmgfResult = _read_document(_root.path_join(slot + ".json"), true)
	return GmgfResult.success(null) if read.ok else read


## 用验证通过的主档原文更新备份。主档保持原位。
func backup(slot: String) -> GmgfResult:
	if not _valid_slot(slot):
		return _slot_failure(slot)
	var path: String = _root.path_join(slot + ".json")
	var read: GmgfResult = _read_document(path)
	if not read.ok:
		return read
	var temporary: String = _root.path_join(slot + ".tmp")
	var written: GmgfResult = _write_verified(temporary, _reads[path]["source"])
	if not written.ok:
		return written
	var backup_path: String = _root.path_join(slot + ".bak.json")
	var error: Error = _move(temporary, backup_path)
	if error != OK:
		return _discard_temp(temporary, _failure(&"backup_failed", backup_path, error_string(error)))
	return GmgfResult.success(null)


## 按名称升序列出主档或备份存在的槽位，忽略临时文件。
func list_slots() -> PackedStringArray:
	var directory: DirAccess = DirAccess.open(_root)
	var slots: PackedStringArray = []
	if directory == null:
		return slots
	for filename: String in directory.get_files():
		if not filename.ends_with(".json"):
			continue
		var slot: String = filename.trim_suffix(".bak.json") if filename.ends_with(".bak.json") else filename.trim_suffix(".json")
		if _valid_slot(slot) and not slots.has(slot):
			slots.append(slot)
	slots.sort()
	return slots


func _read_document(path: String, recheck_checksum: bool = false) -> GmgfResult:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_reads.erase(path)
		return _failure(&"file_open_failed", path, error_string(FileAccess.get_open_error()))
	var length: int = file.get_length()
	var bytes: PackedByteArray = file.get_buffer(length)
	file.close()
	if bytes.size() != length:
		_reads.erase(path)
		return _failure(&"file_read_failed", path, "未能读完文件")
	var source: String = bytes.get_string_from_utf8()
	if source.to_utf8_buffer() != bytes:
		_reads.erase(path)
		return _failure(&"json_parse_failed", path, "文件必须使用有效的 UTF-8")
	var cached: Dictionary = _reads.get(path, {})
	if not cached.is_empty() and cached["source"] == source:
		var result: GmgfResult = cached["result"]
		if result.ok and recheck_checksum and not _json.verify_checksum(source):
			return _failure(&"checksum_mismatch", path, "checksum 校验和不符")
		return result if result.ok else _errors_result(_copy_errors(result.errors))

	var decoded: GmgfResult = _json.decode(source)
	var result: GmgfResult
	if decoded.ok:
		result = _check_document(decoded.value["document"], path, decoded.value["errors"])
	else:
		result = _failure(decoded.code, path, decoded.message)
	_reads[path] = {"source": source, "result": result}
	return result if result.ok else _errors_result(_copy_errors(result.errors))


func _check_document(
	document: Dictionary, path: String, data_errors: Array[GmgfDiagnostic]
) -> GmgfResult:
	var errors: Array[GmgfDiagnostic] = []
	var version: Variant = document.get("save_version")
	if not version is int or version != _SAVE_VERSION:
		_add_error(errors, &"unsupported_save_version", path + ":save_version", "需要存档格式版本 %d" % _SAVE_VERSION)
	for key: String in ["game_version", "profile_id"]:
		if not document.get(key) is String:
			_add_error(errors, &"invalid_envelope", path + ":" + key, "必须为字符串")
	var modules: Variant = document.get("modules")
	if not modules is Dictionary:
		_add_error(errors, &"invalid_envelope", path + ":modules", "必须为字典")
	else:
		for id: String in modules:
			var subject: String = _module_path(path, id)
			if id.is_empty():
				_add_error(errors, &"invalid_module_id", subject, "模块 ID 必须为非空字符串")
			var entry: Variant = modules[id]
			if not entry is Dictionary:
				_add_error(errors, &"invalid_envelope", subject, "模块信封必须为字典")
				continue
			var schema: Variant = entry.get("schema_version")
			if not schema is int or schema < 0:
				_add_error(errors, &"invalid_schema_version", subject + ".schema_version", "必须为非负整数")
			if not entry.get("data") is Dictionary:
				_add_error(errors, &"invalid_envelope", subject + ".data", "必须为字典")
	for diagnostic: GmgfDiagnostic in data_errors:
		_add_error(errors, diagnostic.code, path + ":" + diagnostic.subject, diagnostic.message)
	return GmgfResult.success(document) if errors.is_empty() else _errors_result(errors)


func _write_verified(path: String, source: String) -> GmgfResult:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _failure(&"file_open_failed", path, error_string(FileAccess.get_open_error()))
	var stored: bool = file.store_string(source)
	file.flush()
	var error: Error = file.get_error()
	file.close()
	if not stored or error != OK:
		return _discard_temp(path, _failure(&"file_write_failed", path, "写入失败，文件状态：" + error_string(error)))
	var checked: GmgfResult = _read_document(path)
	if not checked.ok:
		return _discard_temp(path, checked)
	if _reads[path]["source"] != source:
		return _discard_temp(path, _failure(&"file_write_failed", path, "读回内容与待写入的快照不一致"))
	return GmgfResult.success(null)


func _discard_temp(path: String, failure: GmgfResult) -> GmgfResult:
	_reads.erase(path)
	var error: Error = DirAccess.remove_absolute(path)
	if error != OK:
		_add_error(failure.errors, &"cleanup_failed", path, error_string(error))
	return failure


func _move(source: String, destination: String) -> Error:
	var error: Error = _rename_file(source, destination)
	if error == OK:
		_reads[destination] = _reads[source]
		_reads.erase(source)
		# 读回后产生的诊断会使用文件当前路径，只有验证通过的正文会被移动。
	return error


func _rename_file(source: String, destination: String) -> Error:
	return DirAccess.rename_absolute(source, destination)


func _migrate(callback: Callable, version: int, data: Dictionary, subject: String) -> GmgfResult:
	if not callback.is_valid() or callback.get_argument_count() != 2:
		return _failure(&"migration_failed", subject, "缺少有效的迁移回调")
	var monitor: MigrationErrorMonitor = MigrationErrorMonitor.new()
	OS.add_logger(monitor)
	var migrated: Variant = callback.call(version, data)
	OS.remove_logger(monitor)
	if monitor.failed or not migrated is Dictionary:
		return _failure(&"migration_failed", subject, "迁移回调发生脚本错误或未返回字典")
	return GmgfResult.success(migrated)


func _module_path(path: String, id: String) -> String:
	return path + ":modules[" + JSON.stringify(id) + "]"


func _valid_slot(slot: String) -> bool:
	return _slot_names.search(slot) != null


func _slot_failure(slot: String) -> GmgfResult:
	return _failure(&"invalid_slot", "slot=" + JSON.stringify(slot), "槽位名需要 1–32 个 ASCII 字母、数字、下划线或连字符")


func _copy_errors(errors: Array[GmgfDiagnostic]) -> Array[GmgfDiagnostic]:
	var copies: Array[GmgfDiagnostic] = []
	for diagnostic: GmgfDiagnostic in errors:
		copies.append(GmgfDiagnostic.new(diagnostic.code, diagnostic.message, diagnostic.subject))
	return copies


func _failure(code: StringName, path: String, reason: String) -> GmgfResult:
	var errors: Array[GmgfDiagnostic] = []
	_add_error(errors, code, path, reason)
	return _errors_result(errors)


func _errors_result(errors: Array[GmgfDiagnostic]) -> GmgfResult:
	return GmgfResult.failure(errors[0].code, errors[0].message, errors)


func _add_error(errors: Array[GmgfDiagnostic], code: StringName, path: String, reason: String) -> void:
	errors.append(GmgfDiagnostic.new(code, "%s：%s" % [path, reason], path))
