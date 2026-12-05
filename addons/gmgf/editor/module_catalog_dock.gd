@tool
extends "dock_view.gd"


func _init() -> void:
	super("Module Browser")


func refresh(model: Dictionary) -> void:
	_show_report(
		"Modules: %d\nIndex only: %d\nDisk only: %d" % [
			model["modules"].size(), model["doc_only"].size(), model["dir_only"].size()],
		"Scan: %s\nDiagnostics: %d" % [
			"Complete" if model["ok"] else "Failed", model["problems"].size()])
