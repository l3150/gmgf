extends RefCounted

const PROBE_DIR: String = "user://bench_probe"
const REPORT_DIR: String = PROBE_DIR
const LATEST: String = REPORT_DIR + "/latest.json"
const EXPECTED_NAMES: Array[String] = [
	"host_start", "service_resolve", "event_publish", "fsm_tick", "hfsm_convert",
	"parallel_tick", "stack_push_pop", "bt_tick", "data_load", "save_roundtrip",
	"inspector_record",
]
const CEILING_US := {
	"host_start": -1.0,
	"save_roundtrip": 20000.0,
	"data_load": 5000.0,
}
const DEFAULT_CEILING_US := 500.0


## 用两个独立无头进程验证命令入口、报告写入、固定指标和重复运行。
static func run(record: Callable) -> void:
	var save_ceiling: float = CEILING_US.get("save_roundtrip", DEFAULT_CEILING_US)
	var data_ceiling: float = CEILING_US.get("data_load", DEFAULT_CEILING_US)
	record.call(DEFAULT_CEILING_US == 500.0 and save_ceiling >= DEFAULT_CEILING_US
		and data_ceiling >= DEFAULT_CEILING_US,
		"IO 项上限不低于纯逻辑上限（save_roundtrip=%s µs，data_load=%s µs，默认=%s µs，应为 500 µs）"
		% [save_ceiling, data_ceiling, DEFAULT_CEILING_US])
	var first: Dictionary = _run_cli(record, 1)
	var second: Dictionary = _run_cli(record, 2)
	var first_names: Array[String] = _check_items(record, first.get("items"), 1)
	var second_names: Array[String] = _check_items(record, second.get("items"), 2)
	var diff: Array[String] = []
	for name: String in first_names:
		if not second_names.has(name):
			diff.append("-" + name)
	for name: String in second_names:
		if not first_names.has(name):
			diff.append("+" + name)
	record.call(diff.is_empty() and first_names.size() == EXPECTED_NAMES.size(),
		"两次基准名称集合 diff = %d %s" % [diff.size(), str(diff)])
	record.call(not first.is_empty() and not second.is_empty() and first.get("utc") != second.get("utc"),
		"两次基准保留独立 UTC 归档")


static func _run_cli(record: Callable, round_index: int) -> Dictionary:
	var output: Array[String] = []
	var exit_code: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tools/bench.gd",
		"--", "--out=" + PROBE_DIR,
	], output, true)
	record.call(exit_code == 0, "基准进程 %d 退出码 %d" % [round_index, exit_code])
	if exit_code != 0:
		print("\n".join(output))
		return {}
	var bench_lines: int = 0
	for line: String in "\n".join(output).split("\n"):
		if line.begins_with("BENCH "):
			bench_lines += 1
	record.call(bench_lines == EXPECTED_NAMES.size(), "基准进程 %d 打印 %d 条 BENCH" % [round_index, bench_lines])

	var source: String = FileAccess.get_file_as_string(LATEST)
	var parsed: Variant = JSON.parse_string(source) if not source.is_empty() else null
	record.call(parsed is Dictionary, "基准进程 %d 的 latest.json 可解析为对象" % round_index)
	if not parsed is Dictionary:
		return {}
	var utc: String = str(parsed.get("utc", ""))
	var parts: PackedStringArray = utc.trim_suffix("Z").split("T")
	var archive_matches: bool = false
	if utc.ends_with("Z") and parts.size() == 2:
		var stamp: String = parts[0].replace("-", "") + "-" + parts[1].replace(":", "")
		var archive: String = REPORT_DIR.path_join(stamp + ".json")
		archive_matches = FileAccess.file_exists(archive) and FileAccess.get_file_as_string(archive) == source
	record.call(archive_matches, "基准进程 %d 的 UTC 归档与 latest.json 一致（%s）" % [round_index, utc])
	return parsed


static func _check_items(record: Callable, items: Variant, round_index: int) -> Array[String]:
	var names: Array[String] = []
	var by_name: Dictionary[String, Dictionary] = {}
	record.call(items is Array and items.size() == EXPECTED_NAMES.size(),
		"基准进程 %d 的 items 有 11 项" % round_index)
	if items is Array:
		for item: Variant in items:
			if item is Dictionary and item.get("name") is String:
				var name: String = item["name"]
				if not by_name.has(name):
					names.append(name)
				by_name[name] = item

	var slowest: String = ""
	var maximum_us: float = 0.0
	for name: String in EXPECTED_NAMES:
		var item: Dictionary = by_name.get(name, {})
		record.call(not item.is_empty(), "基准进程 %d 含 %s" % [round_index, name])
		var iters: Variant = item.get("iters")
		var ms: Variant = item.get("ms")
		var per_op_us: Variant = item.get("per_op_us")
		var min_iters: int = 1 if name == "host_start" else 100
		record.call(iters is float and is_finite(iters) and iters >= min_iters and iters == floorf(iters),
			"%s iters=%s" % [name, str(iters)])
		record.call(ms is float and is_finite(ms) and ms >= 0.0, "%s ms=%s" % [name, str(ms)])
		record.call(per_op_us is float and is_finite(per_op_us) and per_op_us > 0.0,
			"%s per_op_us=%s" % [name, str(per_op_us)])
		var ceiling: float = CEILING_US.get(name, DEFAULT_CEILING_US)
		if ceiling >= 0.0:
			record.call(per_op_us is float and per_op_us < ceiling,
				"%s per_op_us=%s < %s" % [name, per_op_us, ceiling])
			if per_op_us is float and is_finite(per_op_us) and per_op_us > maximum_us:
				slowest = name
				maximum_us = per_op_us
	print("BENCH_GATE run=%d slowest=%s per_op_us=%.2f host_start_ms=%s" % [
		round_index, slowest, maximum_us, str(by_name.get("host_start", {}).get("ms")),
	])
	record.call(not slowest.is_empty() and maximum_us > 0.0,
		"基准进程 %d 的最慢门禁项 slowest=%s per_op_us=%.2f" % [round_index, slowest, maximum_us])
	return names
