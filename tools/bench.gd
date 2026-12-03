extends SceneTree

const Workloads = preload("res://tests/support/bench_fixtures/workloads.gd")
const DEFAULT_OUTPUT_DIR: String = "res://docs/evidence/bench"
const SNAPSHOTS_TO_KEEP: int = 10


var _output_dir: String = DEFAULT_OUTPUT_DIR


func _initialize() -> void:
	_run.call_deferred()


## 允许用 `-- --out=user://...` 把报告写到仓库外：基准套件在 `all` 里会跑三次，
## 每次都往 res://docs/evidence/bench 写快照会让每次门禁都改动工作区。
func _resolve_output_dir() -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			return argument.trim_prefix("--out=")
	return DEFAULT_OUTPUT_DIR


func _run() -> void:
	_output_dir = _resolve_output_dir()
	var items: Array[Dictionary] = Workloads.new().run()
	if items.is_empty():
		quit(1)
		return
	for item: Dictionary in items:
		print("BENCH %s iters=%d ms=%.2f per_op_us=%.2f" % [
			item["name"], item["iters"], item["ms"], item["per_op_us"],
		])

	var now: Dictionary = Time.get_datetime_dict_from_system(true)
	var utc: String = Time.get_datetime_string_from_datetime_dict(now, false) + "Z"
	var stamp: String = "%04d%02d%02d-%02d%02d%02d" % [
		now["year"], now["month"], now["day"], now["hour"], now["minute"], now["second"],
	]
	var version: Dictionary = Engine.get_version_info()
	var report: Dictionary = {
		"engine": "%d.%d.%s" % [version["major"], version["minor"], version["status"]],
		"os": OS.get_name(),
		"utc": utc,
		"items": items,
	}
	var source: String = JSON.stringify(report, "\t", false, true) + "\n"
	var directory_error: Error = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_output_dir))
	if directory_error != OK:
		printerr("无法创建基准报告目录 %s，错误 %s。" % [_output_dir, error_string(directory_error)])
		quit(1)
		return
	var archive_path: String = _output_dir.path_join(stamp + ".json")
	if FileAccess.file_exists(archive_path):
		printerr("已有同一 UTC 秒的基准报告 %s。" % archive_path)
		quit(1)
		return
	var written: bool = _write_report(archive_path, source) and _write_report(_output_dir.path_join("latest.json"), source)
	quit(0 if written and _prune_snapshots() else 1)


func _prune_snapshots() -> bool:
	var directory: DirAccess = DirAccess.open(_output_dir)
	if directory == null:
		printerr("无法读取基准报告目录 %s，错误 %s。" % [_output_dir, error_string(DirAccess.get_open_error())])
		return false
	var timestamped: RegEx = RegEx.create_from_string("^[0-9]{8}-[0-9]{6}\\.json$")
	var snapshots: PackedStringArray = []
	for filename: String in directory.get_files():
		if timestamped.search(filename) != null:
			snapshots.append(filename)
	snapshots.sort()
	for index: int in range(snapshots.size() - SNAPSHOTS_TO_KEEP):
		var filename: String = snapshots[index]
		var removed: Error = directory.remove(filename)
		if removed != OK and directory.file_exists(filename):
			printerr("无法删除旧基准快照 %s，错误 %s。" % [filename, error_string(removed)])
			return false
	return true


func _write_report(path: String, source: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("无法打开基准报告 %s，错误 %s。" % [path, error_string(FileAccess.get_open_error())])
		return false
	var stored: bool = file.store_string(source)
	file.close()
	if not stored:
		printerr("无法写入基准报告 %s。" % path)
	return stored
