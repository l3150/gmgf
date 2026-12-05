@tool
class_name GmgfPanelFeed
extends RefCounted
## Builds editor reports from caller-supplied paths and feeds the registered docks in order.

const MODULE_FIELDS: Array[StringName] = [&"id", &"version", &"provides", &"requires", &"enabled",
	&"provided_capabilities", &"required_capabilities", &"optional_capabilities"]
const PROFILE_PREFIX: String = "GMGF_PROFILE "
const PROFILE_READER: String = """extends MainLoop

func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var feed: GDScript = load(args[0])
	print("GMGF_PROFILE " + Marshalls.variant_to_base64(feed._read_declarations(args[1])))

func _process(_delta: float) -> bool:
	return true
"""

var _project_root: String
var _profile_path: String
var _data_dir: String
var _defaults_path: String
var _profile_editor: GmgfProfileEditorModel
var _events: GmgfEventFeedModel = GmgfEventFeedModel.new()
var _fsm: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
var _section: Dictionary = {}
var _profile_problems: Array[String] = []
var _profile_status: String = ""
var _planning_status: String = ""
var _profile_fingerprint: Array = []
var _profile_declarations: Dictionary = {}
var _profile_reads: int = 0

## Optional declaration reader: (profile_path: String) -> Dictionary. Empty means failure.
var runtime_reader: Callable = Callable():
	set(reader):
		runtime_reader = reader
		_profile_fingerprint.clear()
		_profile_declarations = {}


func _init(project_root: String, profile_path: String = "", data_dir: String = "", defaults_path: String = "") -> void:
	_project_root = project_root
	set_paths(profile_path, data_dir)
	_defaults_path = defaults_path


## Updates the input paths for the next refresh while retaining the last declaration read.
func set_paths(profile_path: String, data_dir: String) -> void:
	_profile_path = profile_path
	_data_dir = data_dir


## Counts declaration reads attempted by this feed, including failures and excluding cache hits.
func read_count() -> int:
	return _profile_reads


## Reloads the current inputs and returns a value snapshot, including Profile load problems.
func refresh() -> Dictionary:
	var defaults: ConfigFile = ConfigFile.new()
	if not _defaults_path.is_empty():
		defaults.load(_resolve(_defaults_path))
	var path: String = _open_profile(str(defaults.get_value("paths", "profile", "")))
	var declarations: GmgfProfile = _planning_profile(path)
	var assembly: Dictionary = GmgfAssemblyModel.new().assemble(declarations)
	var graph: Dictionary = GmgfDependencyGraphModel.new().build(declarations)
	assembly["errors"] = _diagnostics(assembly["errors"])
	assembly["warnings"] = _diagnostics(assembly["warnings"])
	assembly["capability_gaps"] = _diagnostics(assembly["capability_gaps"])
	graph["errors"] = _diagnostics(graph["errors"])
	_section = {
		"catalog": GmgfModuleCatalogModel.new().scan(_project_root),
		"install": {"path": path, "modules": _profile_editor.module_ids()},
		"assembly": assembly,
		"config": {"overrides": _profile_editor.overrides(), "unknown_overrides": _profile_editor.unknown_overrides()},
		"graph": graph,
		"events": _events.snapshot(),
		"fsm": {"machines": _fsm.machines(), "states": _fsm.current_states(),
			"transitions": _fsm.transitions(), "errors": _fsm.errors()},
		"data": _check_data(str(defaults.get_value("paths", "data_dir", ""))),
	}
	return {"sections": section(), "problems": _profile_problems.duplicate()}


## Returns a copy of the last snapshot's eight sections.
func section() -> Dictionary:
	return _section.duplicate(true)


## Refreshes the supplied prefix of the eight docks. First use loads the inputs if needed.
func push_to(docks: Array[Control]) -> int:
	var count: int = mini(docks.size(), 8)
	if count == 0:
		return 0
	if _section.is_empty():
		refresh()
	var models: Array = [
		_section["catalog"], _profile_editor, _section["assembly"], _profile_editor,
		_section["graph"], _events, _fsm, _section["data"],
	]
	for index: int in count:
		var dock: Control = docks[index]
		dock.refresh(models[index])
		var status: String = _profile_status if index >= 1 and index <= 4 else ""
		if index == 2 or index == 4:
			status += _planning_status
		if not status.is_empty():
			var details: Label = dock.get_node("Details")
			details.text = status + "\n" + details.text
	return count


func _open_profile(fallback_path: String) -> String:
	_profile_editor = GmgfProfileEditorModel.new()
	_profile_problems.clear()
	_profile_status = ""
	_planning_status = ""
	var paths: PackedStringArray = [_resolve(_profile_path), _resolve(fallback_path)]
	for path: String in paths:
		if path.is_empty():
			continue
		var error: Error = _profile_editor.open(path)
		if error == OK:
			return path
		_profile_problems.append("%s (%s)" % [path, error_string(error)])
	if _profile_problems.is_empty():
		_profile_problems.append("No Profile path configured")
	_profile_status = "Profile: not loaded\n" + "\n".join(_profile_problems)
	return ""


func _check_data(fallback_path: String) -> Dictionary:
	var directory: String = _resolve(_data_dir)
	var fallback: String = _resolve(fallback_path)
	if directory.is_empty() or (not fallback.is_empty() and not DirAccess.dir_exists_absolute(directory)
			and DirAccess.dir_exists_absolute(fallback)):
		directory = fallback
	if directory.is_empty():
		return {"files": [], "ok": false, "problem_count": 1,
			"problems": [{"file": "", "line": 0, "path": "$", "message": "No data directory configured"}]}
	var report: Dictionary = GmgfDataCheckModel.new().check_dir(directory)
	for problem: Dictionary in report["problems"]:
		if problem["line"] > 0:
			problem["message"] = "Line %d: %s" % [problem["line"], problem["message"]]
	return report


func _resolve(path: String) -> String:
	return path if path.is_empty() or path.is_absolute_path() else _project_root.path_join(path)


static func _diagnostics(items: Array) -> Array[Dictionary]:
	var values: Array[Dictionary] = []
	for item: GmgfDiagnostic in items:
		values.append({"code": item.code, "message": item.message, "subject": item.subject})
	return values


func _planning_profile(path: String) -> GmgfProfile:
	if path.is_empty():
		_profile_fingerprint.clear()
		_profile_declarations = {}
		return null
	var size: int = FileAccess.get_size(path)
	var fingerprint: Array = [path, FileAccess.get_modified_time(path), size]
	if fingerprint != _profile_fingerprint:
		_profile_fingerprint.clear()
		_profile_declarations = _read_planning_declarations(path).duplicate(true)
		if _profile_declarations.is_empty():
			if _planning_status.is_empty():
				_report_planning_error("Cannot read Profile declarations: %s" % path)
			return null
		if size >= 0:
			_profile_fingerprint = fingerprint
	return _profile_from_declarations(_profile_declarations)


func _read_planning_declarations(path: String) -> Dictionary:
	_profile_reads += 1
	if runtime_reader.is_valid():
		return runtime_reader.call(path)
	# Editor placeholders for non-tool manifests lose packed string fields in 4.5.
	if Engine.is_editor_hint():
		return _read_in_runtime(path)
	return _read_declarations(path)


static func _profile_from_declarations(values: Dictionary) -> GmgfProfile:
	var profile: GmgfProfile = GmgfProfile.new()
	profile.overrides = values["overrides"]
	for declaration: Variant in values["modules"]:
		var module: GmgfModule = null
		if declaration != null:
			module = GmgfModule.new()
			for property: StringName in MODULE_FIELDS:
				module.set(property, declaration[property])
		profile.modules.append(module)
	return profile


func _read_in_runtime(path: String) -> Dictionary:
	var temporary: DirAccess = DirAccess.create_temp("gmgf-profile")
	if temporary == null:
		_report_planning_error("Cannot create temporary directory for Profile reader")
		return {}
	var values: Dictionary = _run_profile_reader(path, temporary.get_current_dir().path_join("read_profile.gd"))
	# The directory owns the script and removes it when this reference is released.
	temporary = null
	return values


func _run_profile_reader(path: String, script_path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(script_path, FileAccess.WRITE)
	if file == null:
		_report_planning_error("Cannot create Profile reader (%s)" % error_string(FileAccess.get_open_error()))
		return {}
	file.store_string(PROFILE_READER)
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		_report_planning_error("Cannot prepare Profile reader (%s)" % error_string(write_error))
		return {}
	var engine: String = OS.get_executable_path()
	var console: String = engine.get_basename() + "_console.exe"
	if OS.get_name() == "Windows" and FileAccess.file_exists(console):
		engine = console
	var output: Array = []
	var exit_code: int = OS.execute(engine, ["--headless", "--path", _project_root, "--script", script_path,
		"--", get_script().resource_path, path], output, true)
	if exit_code == 0 and not output.is_empty():
		for line: String in String(output[0]).split("\n", false):
			if line.begins_with(PROFILE_PREFIX):
				var values: Variant = Marshalls.base64_to_variant(line.trim_prefix(PROFILE_PREFIX).strip_edges())
				if values is Dictionary and not values.is_empty():
					return values
	_report_planning_error("Cannot read Profile declarations: %s (reader exit %d)" % [path, exit_code])
	return {}


func _report_planning_error(message: String) -> void:
	_planning_status = message
	_profile_problems.append(message)


static func _load_profile(path: String) -> GmgfProfile:
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as GmgfProfile


## Value transfer for the runtime reader. No resource instances cross the process boundary.
static func _read_declarations(path: String) -> Dictionary:
	var profile: GmgfProfile = _load_profile(path)
	if profile == null:
		return {}
	var modules: Array = []
	for module: GmgfModule in profile.modules:
		if module == null:
			modules.append(null)
			continue
		var values: Dictionary = {}
		for property: StringName in MODULE_FIELDS:
			values[property] = module.get(property)
		modules.append(values)
	return {"modules": modules, "overrides": profile.overrides}
