extends SceneTree

const ProbeSuite = preload("res://tests/unit/probe_suite.gd")
const SUITES: Array[String] = ["probe"]


class ScriptErrorLogger extends Logger:
	var count: int = 0
	var _mutex: Mutex = Mutex.new()

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			_mutex.lock()
			count += 1
			_mutex.unlock()


var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var suite: String = _suite_argument()
	# Godot 的脚本运行错误可中断当前函数，同时让调用方继续执行。
	var script_errors: ScriptErrorLogger = ScriptErrorLogger.new()
	OS.add_logger(script_errors)
	match suite:
		"all":
			for registered_suite: String in SUITES:
				await _run_suite(registered_suite)
		"failcheck":
			var failcheck: GDScript = load("res://tests/unit/probe_intentional_fail.gd") as GDScript
			if failcheck == null:
				_record(false, "无法加载故意失败探针")
			else:
				failcheck.call("run", _record)
		_:
			await _run_suite(suite)
	OS.remove_logger(script_errors)

	if script_errors.count > 0:
		_record(false, "Godot 报告脚本错误 %d 条" % script_errors.count)
	if _pass + _fail == 0:
		_record(false, "入口未执行任何断言")
	print("SUMMARY suite=%s pass=%d fail=%d skip=0" % [suite, _pass, _fail])
	quit(1 if _fail > 0 else 0)


func _suite_argument() -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--suite="):
			return argument.trim_prefix("--suite=")
	return "all"


func _run_suite(suite: String) -> void:
	var previous_count: int = _pass + _fail
	match suite:
		"probe":
			await ProbeSuite.run(self, _record)
		_:
			_record(false, "未知 suite：%s" % suite)
	if _pass + _fail == previous_count:
		_record(false, "suite %s 未执行任何断言" % suite)


func _record(condition: bool, observation: String) -> void:
	if condition:
		_pass += 1
		print("PASS ", observation)
	else:
		_fail += 1
		print("FAIL ", observation)
