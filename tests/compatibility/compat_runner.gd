extends SceneTree

const ADDON: String = "res://addons/gmgf"
const PROCESS_TIMEOUT_MS: int = 30000

var _pass: int = 0
var _fail: int = 0


class ScriptErrorLogger extends Logger:
	var count: int = 0

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			count += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_cmdline_user_args().has("--compat-runtime"):
		_run_runtime()
		quit(1 if _fail > 0 else 0)
		return
	_check_files()
	if await _check_import():
		await _check_runtime()
	print("SUMMARY suite=compat pass=%d fail=%d skip=0" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _check_files() -> void:
	# 导入前比较副本，编辑器生成的 UID 不属于复制结果。
	var source: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://addon-files.json"))
	var addon_files: Array[String] = []
	var listed: bool = _collect_files(ADDON, "", [], addon_files)
	if source is Array and not source.is_empty() and listed:
		var expected: PackedStringArray = PackedStringArray(source)
		addon_files.sort()
		var missing: PackedStringArray = []
		var extra: PackedStringArray = []
		for path: String in expected:
			if not addon_files.has(path):
				missing.append(path)
		for path: String in addon_files:
			if not expected.has(path):
				extra.append(path)
		_record(
			missing.is_empty() and extra.is_empty(),
			"addon 文件集合（仓库 %d 个，副本 %d 个，缺失 %s，多余 %s）" %
			[expected.size(), addon_files.size(), missing, extra]
		)
	else:
		_record(false, "无法读取源文件清单或 addon 副本目录")

	var host_files: Array[String] = []
	var host_listed: bool = _collect_files("res://", "", [".godot", "addons/gmgf"], host_files)
	# 路径前缀分开写，扫描包含本脚本在内的宿主文件。
	var host_hits: PackedStringArray = _scan(
		"res://", host_files, ["res://" + "examples/", "res://" + "tests/"]
	)
	_record(host_listed and host_hits.is_empty(), "宿主源码无仓库路径%s" % _details(host_hits))
	var addon_hits: PackedStringArray = _scan(ADDON, addon_files, ["examples/", "tests/", "demo."])
	_record(listed and addon_hits.is_empty(), "addon 源码无宿主路径%s" % _details(addon_hits))


func _collect_files(
	base: String, relative: String, excluded: Array[String], files: Array[String]
) -> bool:
	var directory: DirAccess = DirAccess.open(base.path_join(relative))
	if directory == null:
		print("COMPAT 无法读取目录 ", base.path_join(relative))
		return false
	directory.include_hidden = true
	var ok: bool = true
	for file: String in directory.get_files():
		files.append(relative.path_join(file))
	for folder: String in directory.get_directories():
		var subpath: String = relative.path_join(folder)
		if not excluded.has(subpath) and not _collect_files(base, subpath, excluded, files):
			ok = false
	return ok


func _scan(base: String, files: Array[String], tokens: PackedStringArray) -> PackedStringArray:
	var findings: PackedStringArray = []
	files.sort()
	for relative: String in files:
		var path: String = base.path_join(relative)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			findings.append("无法读取 %s" % path)
			continue
		# 禁止片段均为 ASCII，按字节读取也覆盖非 UTF-8 文件。
		var lines: PackedStringArray = file.get_buffer(file.get_length()).get_string_from_ascii().split("\n")
		for index: int in range(lines.size()):
			var line: String = lines[index].to_lower()
			for token: String in tokens:
				if line.contains(token):
					findings.append("%s:%d: %s" % [path, index + 1, lines[index].strip_edges()])
					break
	return findings


func _details(findings: PackedStringArray) -> String:
	return "" if findings.is_empty() else "\n  " + "\n  ".join(findings)


func _check_import() -> bool:
	var result: Dictionary = await _run_engine(["--import"])
	var findings: PackedStringArray = []
	var lines: PackedStringArray = String(result.output).split("\n")
	for index: int in range(lines.size()):
		var line: String = lines[index].strip_edges()
		var lower: String = line.to_lower()
		if lower.contains("script error") or lower.contains("parse error"):
			findings.append(line)
			if index + 1 < lines.size() and lines[index + 1].strip_edges().begins_with("at:"):
				findings.append(lines[index + 1].strip_edges())
	var ok: bool = result.exit_code == 0 and findings.is_empty()
	if not ok and findings.is_empty():
		findings.append(String(result.output).strip_edges().right(2000))
	_record(ok, "独立宿主导入 exit=%d，检查 stdout 与 stderr%s" % [result.exit_code, _details(findings)])
	return ok


func _check_runtime() -> void:
	# 新进程在启动时才会读取导入生成的全局类缓存。
	var script: Script = get_script()
	var result: Dictionary = await _run_engine(["-s", script.resource_path, "--", "--compat-runtime"])
	var passed_before: int = _pass
	var failed_before: int = _fail
	for raw_line: String in String(result.output).split("\n", false):
		var line: String = raw_line.strip_edges()
		if line.begins_with("PASS ") or line.begins_with("FAIL "):
			_record(line.begins_with("PASS "), line.substr(5))
		elif not line.is_empty() and not line.begins_with("Godot Engine"):
			print("COMPAT ", line)
	var runtime_failed: bool = _fail > failed_before
	if result.exit_code != int(runtime_failed) or (_pass == passed_before and not runtime_failed):
		_record(false, "独立宿主运行进程退出异常或未报告断言（exit=%d）" % result.exit_code)


func _run_engine(arguments: Array[String]) -> Dictionary:
	# 不能 preload 测试侧的脚本：独立宿主里没有 res://tests，因此这里自己判断平台。
	var engine: String = OS.get_executable_path()
	if OS.get_name() == "Windows":
		var console: String = engine.get_basename() + "_console.exe"
		if FileAccess.file_exists(console):
			engine = console
	var path: String = ProjectSettings.globalize_path("res://").trim_suffix("/")
	var process: Dictionary = OS.execute_with_pipe(
		engine, ["--headless", "--path", path] + arguments, false
	)
	if process.is_empty():
		return {"exit_code": -1, "output": "无法启动独立宿主进程"}

	var pid: int = process["pid"]
	var stdout: FileAccess = process["stdio"]
	var stderr: FileAccess = process["stderr"]
	var out_bytes: PackedByteArray = []
	var err_bytes: PackedByteArray = []
	var deadline: int = Time.get_ticks_msec() + PROCESS_TIMEOUT_MS
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		_drain(stdout, out_bytes)
		_drain(stderr, err_bytes)
		await create_timer(0.02).timeout
	var timed_out: bool = OS.is_process_running(pid)
	if timed_out:
		OS.kill(pid)
	_drain(stdout, out_bytes)
	_drain(stderr, err_bytes)
	var output: String = out_bytes.get_string_from_utf8() + "\n" + err_bytes.get_string_from_utf8()
	if timed_out:
		return {"exit_code": -1, "output": "独立宿主进程超时\n" + output}
	return {"exit_code": OS.get_process_exit_code(pid), "output": output}


func _drain(pipe: FileAccess, output: PackedByteArray) -> void:
	var chunk: PackedByteArray = pipe.get_buffer(4096)
	while not chunk.is_empty():
		output.append_array(chunk)
		chunk = pipe.get_buffer(4096)


func _run_runtime() -> void:
	var script_errors: ScriptErrorLogger = ScriptErrorLogger.new()
	OS.add_logger(script_errors)
	_check_scene()
	OS.remove_logger(script_errors)
	if script_errors.count > 0:
		_record(false, "宿主执行时报告脚本错误 %d 条" % script_errors.count)


func _check_scene() -> void:
	var packed: PackedScene = load("res://main.tscn") as PackedScene
	var scene: Node = packed.instantiate() if packed != null else null
	_record(scene != null, "实例化独立主场景")
	if scene == null:
		return
	if not scene.has_method(&"perform_action"):
		_record(false, "独立主场景脚本未加载")
		scene.free()
		return
	root.add_child(scene)
	var host: Object = scene.get("host") as Object
	var configured: bool = scene.get("configure_error") == OK
	_record(host != null and configured, "构建并配置 GmgfModuleHost")

	var start: Object = scene.get("start_result") as Object
	var started: Array = start.get("started") if start != null else []
	var entry: Object = start.get("entry") as Object if start != null else null
	_record(
		start != null and start.get("ok") and entry != null
			and started == ["compat.score_module", "compat.action_module"],
		"按依赖顺序装配两个模块（实际 %s）" % [started]
	)
	var before: int = scene.call("score_value")
	var result: int = scene.call("perform_action")
	var after: int = scene.call("score_value")
	_record(
		before == 0 and result == 1 and after == 1,
		"通过注入调用计分（%d → %d，返回 %d）" % [before, after, result]
	)

	var stop_errors: Array = scene.call("stop")
	var released: Array = scene.get("release_order")
	_record(
		stop_errors.is_empty() and released == ["停用动作", "释放动作", "停用计分", "释放计分"],
		"stop() 逆序清理，每个模块停用、释放各一次（实际 %s，诊断 %d 条）" %
		[released, stop_errors.size()]
	)
	_record(
		entry != null and entry.call("get_service", &"compat.score") == null
			and entry.call("get_service", &"compat.action") == null,
		"stop() 后已发布的两个服务均被撤销"
	)
	scene.free()


func _record(condition: bool, observation: String) -> void:
	if condition:
		_pass += 1
		print("PASS ", observation)
	else:
		_fail += 1
		print("FAIL ", observation)
