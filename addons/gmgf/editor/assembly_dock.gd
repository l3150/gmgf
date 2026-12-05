@tool
extends "dock_view.gd"


func _init() -> void:
	super("Project Assembly")


func refresh(model: Dictionary) -> void:
	_show_report(
		"Ordered modules: %d\nServices: %d\nErrors: %d\nWarnings: %d" % [
			model["ordered"].size(), model["services"].size(),
			model["errors"].size(), model["warnings"].size()],
		"Plan: %s" % ("Ready" if model["ok"] else "Blocked"))
