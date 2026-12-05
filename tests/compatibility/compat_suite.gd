extends RefCounted


## 启动独立宿主进程，核对退出协议并把各项断言交给仓库入口计数。
## 引擎可执行文件：Windows 上优先用带控制台的版本（能拿到子进程输出），其他平台就是自己。
static func engine_binary() -> String:
	if OS.get_name() == "Windows":
		var console: String = OS.get_executable_path().get_basename() + "_console.exe"
		if FileAccess.file_exists(console):
			return console
	return OS.get_executable_path()


## 解释器名字各平台不同：Linux/macOS 通常只有 python3。
static func python_binary() -> String:
	if OS.get_name() == "Windows":
		return "python"
	for candidate: String in ["python3", "python"]:
		var probe: Array = []
		if OS.execute(candidate, ["-c", "import sys; sys.exit(0)"], probe, true) == 0:
			return candidate
	return "python3"


static func run(record: Callable) -> void:
	var engine: String = engine_binary()
	var generator: String = ProjectSettings.globalize_path("res://tools/compat_host/make_host.py")
	var output: Array = []
	var exit_code: int = OS.execute(python_binary(), [generator, "--run", engine], output, true)
	var captured: String = String(output[0]).strip_edges() if not output.is_empty() else ""
	if captured.begins_with("COMPAT64 "):
		captured = Marshalls.base64_to_utf8(captured.trim_prefix("COMPAT64 "))
	var lines: PackedStringArray = captured.split("\n", false)
	var assertions: PackedStringArray = []
	var summaries: PackedStringArray = []
	var passed: int = 0
	var failed: int = 0
	for raw_line: String in lines:
		var line: String = raw_line.strip_edges()
		if line.begins_with("PASS ") or line.begins_with("FAIL "):
			assertions.append(line)
			if line.begins_with("PASS "):
				passed += 1
			else:
				failed += 1
		elif line.begins_with("SUMMARY "):
			summaries.append(line)
		elif not line.is_empty() and not line.begins_with("Godot Engine"):
			print("COMPAT ", line)
	var expected: String = "SUMMARY suite=compat pass=%d fail=%d skip=0" % [passed, failed]
	if assertions.is_empty() or summaries != PackedStringArray([expected]) or exit_code != int(failed > 0):
		print("COMPAT 宿主原始输出\n", "\n".join(lines))
		record.call(false, "独立宿主退出协议不符（exit=%d，汇总 %s）" % [exit_code, summaries])
		return
	for assertion: String in assertions:
		record.call(assertion.begins_with("PASS "), assertion.substr(5))
