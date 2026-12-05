@tool
extends EditorPlugin

const PanelFeed = preload("editor/panel_feed.gd")
var _docks: Array[Control] = []

func _enter_tree() -> void:
	_docks = [
		preload("editor/module_catalog_dock.gd").new(),
		preload("editor/module_install_dock.gd").new(),
		preload("editor/assembly_dock.gd").new(),
		preload("editor/profile_config_dock.gd").new(),
		preload("editor/dependency_graph_dock.gd").new(),
		preload("editor/event_feed_dock.gd").new(),
		preload("editor/fsm_feed_dock.gd").new(),
		preload("editor/data_check_dock.gd").new(),
	]
	add_control_to_dock(DOCK_SLOT_LEFT_UL, _docks[0])
	add_control_to_dock(DOCK_SLOT_LEFT_BL, _docks[1])
	add_control_to_dock(DOCK_SLOT_LEFT_BL, _docks[2])
	add_control_to_dock(DOCK_SLOT_LEFT_UL, _docks[3])
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _docks[4])
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, _docks[5])
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, _docks[6])
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _docks[7])
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_refresh_panels)
	_refresh_panels()

func _refresh_panels() -> void:
	var feed: PanelFeed = PanelFeed.new(ProjectSettings.globalize_path("res://"),
		str(ProjectSettings.get_setting("gmgf/editor/profile", "")),
		str(ProjectSettings.get_setting("gmgf/editor/data_dir", "")), "docs/04-modules/editor_defaults.cfg")
	feed.push_to(_docks)

func _exit_tree() -> void:
	EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(_refresh_panels)
	for dock: Control in _docks:
		remove_control_from_docks(dock)
		dock.queue_free()
	_docks.clear()
