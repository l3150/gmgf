extends SceneTree

const Workloads = preload("res://tests/support/bench_fixtures/workloads.gd")
const OUTPUT_DIR: String = "res://docs/evidence/bench"
const SNAPSHOTS_TO_KEEP: int = 10


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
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
	var directory_error: Error = DirAccess.make_dir_recursive_absolute(OUTPUT_DIR)
	if directory_error != OK:
		printerr("无法创建基准报告目录 %s，错误 %s。" % [OUTPUT_DIR, error_string(directory_error)])
		quit(1)
		return
	var archive_path: String = OUTPUT_DIR.path_join(stamp + ".json")
	if FileAccess.file_exists(archive_path):
		printerr("已有同一 UTC 秒的基准报告 %s。" % archive_path)
		quit(1)
		return
	var written: bool = _write_report(archive_path, source) and _write_report(OUTPUT_DIR.path_join("latest.json"), source)
	quit(0 if written and _prune_snapshots() else 1)


func _prune_snapshots() -> bool:
	var directory: DirAccess = DirAccess.open(OUTPUT_DIR)
	if directory == null:
		printerr("无法读取基准报告目录 %s，错误 %s。" % [OUTPUT_DIR, error_string(DirAccess.get_open_error())])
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
