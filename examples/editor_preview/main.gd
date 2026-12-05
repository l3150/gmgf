extends Control

const DockScripts: Array[GDScript] = [
	preload("res://addons/gmgf/editor/module_catalog_dock.gd"),
	preload("res://addons/gmgf/editor/module_install_dock.gd"),
	preload("res://addons/gmgf/editor/assembly_dock.gd"),
	preload("res://addons/gmgf/editor/profile_config_dock.gd"),
	preload("res://addons/gmgf/editor/dependency_graph_dock.gd"),
	preload("res://addons/gmgf/editor/event_feed_dock.gd"),
	preload("res://addons/gmgf/editor/fsm_feed_dock.gd"),
	preload("res://addons/gmgf/editor/data_check_dock.gd"),
]
const VALIDATION_DIR: String = "res://examples/editor_preview/validation"
const PRIMARY: String = "preview.source"

var _docks: Array[Control] = []
var _title: Label = Label.new()
var _catalog: Dictionary
var _profile: GmgfProfile = GmgfProfile.new()
var _editor: GmgfProfileEditorModel = GmgfProfileEditorModel.new()
var _events: GmgfEventFeedModel = GmgfEventFeedModel.new()
var _fsm: GmgfFsmFeedModel = GmgfFsmFeedModel.new()
var _machine: GmgfStateMachine = GmgfStateMachine.new()


func _ready() -> void:
	_build_layout()
	_catalog = GmgfModuleCatalogModel.new().scan(ProjectSettings.globalize_path("res://"))
	_add_module(PRIMARY)
	_add_module("preview.consumer", [PRIMARY])
	_machine.add_state(&"idle", GmgfState.new())
	_machine.add_state(&"ready", GmgfState.new())
	_machine.add_state(&"blocked", GmgfState.new())
	_machine.add_transition(GmgfTransition.create(&"idle", &"ready", &"assemble"))
	_machine.add_transition(GmgfTransition.create(&"ready", &"blocked", &"validate"))
	_machine.start(&"idle")
	_fsm.attach(&"Preview", _machine)
	_events.record(&"profile.opened", &"preview", 100)
	_refresh("Baseline profile", GmgfDataCheckModel.new())

	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			_capture(argument.trim_prefix("--capture-dir="))
			return


func _build_layout() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color("#101b27")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["top", "left", "bottom", "right"]:
		margin.add_theme_constant_override("margin_" + side, 26)

	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 18)
	margin.add_child(page)
	_title.add_theme_font_size_override("font_size", 29)
	page.add_child(_title)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	page.add_child(grid)
	for script: GDScript in DockScripts:
		var dock: Control = script.new()
		var card: PanelContainer = PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.x = 260.0
		card.add_theme_stylebox_override("panel", _card_style())
		grid.add_child(card)
		card.add_child(dock)
		dock.add_theme_constant_override("separation", 12)
		var heading: Label = dock.get_node("Heading")
		heading.add_theme_font_size_override("font_size", 21)
		heading.add_theme_color_override("font_color", Color("#83d9ca"))
		var details: Label = dock.get_node("Details")
		details.add_theme_color_override("font_color", Color("#adbdcf"))
		_docks.append(dock)


func _card_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1c2b3b")
	style.border_color = Color("#3d526a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 16)
	return style


func _add_module(id: String, dependencies: PackedStringArray = []) -> void:
	var module: GmgfModule = GmgfModule.new()
	module.id = id
	module.version = "0.1.0"
	module.provides = [id]
	module.requires = dependencies
	_profile.modules.append(module)
	_editor.install_module(module)


func _refresh(stage: String, data: GmgfDataCheckModel) -> void:
	_title.text = "GMGF Editor Preview  /  " + stage
	_docks[0].refresh(_catalog)
	_docks[1].refresh(_editor)
	_docks[2].refresh(GmgfAssemblyModel.new().assemble(_profile))
	_docks[3].refresh(_editor)
	_docks[4].refresh(GmgfDependencyGraphModel.new().build(_profile))
	_docks[5].refresh(_events)
	_fsm.poll()
	_docks[6].refresh(_fsm)
	_docks[7].refresh(data.check_dir(VALIDATION_DIR))


func _capture(directory: String) -> void:
	var display: String = DisplayServer.get_name()
	var driver: String = RenderingServer.get_current_rendering_driver_name()
	if display.to_lower() == "headless" or driver != "opengl3":
		push_error("Editor capture requires a window with opengl3. Display=%s driver=%s" % [display, driver])
		get_tree().quit(1)
		return
	print("EDITOR_WINDOW display=%s driver=%s" % [display, driver])
	if not await _save_frame(directory, "baseline.png"):
		return

	_add_module("preview.report", ["preview.consumer"])
	_editor.set_override("preview.report", true)
	_profile.overrides = _editor.overrides()
	_machine.request(&"assemble")
	_machine.flush()
	_events.record(&"profile.assembled", &"preview", 200)
	_refresh("Expanded assembly", GmgfDataCheckModel.new())
	if not await _save_frame(directory, "assembly.png"):
		return

	_editor.set_override(PRIMARY, false)
	_profile.overrides = _editor.overrides()
	_machine.request(&"validate")
	_machine.flush()
	_events.record(&"validation.failed", &"preview", 300)
	var fields: GmgfSchema = GmgfSchema.new().field("limit", TYPE_INT, true)
	var schema: GmgfSchema = GmgfSchema.new().field("value", TYPE_DICTIONARY, true, {"element_schema": fields})
	_refresh("Validation alerts", GmgfDataCheckModel.new({"sample.json": schema}))
	if await _save_frame(directory, "validation.png"):
		get_tree().quit()


func _save_frame(directory: String, filename: String) -> bool:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var frame: Image = get_viewport().get_texture().get_image()
	var result: Error = frame.save_png(directory.path_join(filename)) if frame != null else ERR_UNAVAILABLE
	if result != OK:
		push_error("Cannot save %s: %s" % [filename, error_string(result)])
		get_tree().quit(1)
		return false
	print("EDITOR_CAPTURE saved=%s size=%s" % [filename, frame.get_size()])
	return true
