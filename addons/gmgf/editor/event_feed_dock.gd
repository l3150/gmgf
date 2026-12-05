@tool
extends "dock_view.gd"


func _init() -> void:
	super("Event Monitor")


func refresh(model: GmgfEventFeedModel) -> void:
	var report: Dictionary = model.snapshot()
	var entries: Array[Dictionary] = model.entries()
	var details: String = "No visible events"
	if not entries.is_empty():
		var latest: Dictionary = entries.back()
		details = "Latest: %s\nSource: %s" % [latest["topic"], latest["source"]]
	_show_report("Events: %d\nVisible: %d\nDropped: %d\nEvents per second: %s" % [
		report["total"], report["filtered"], report["dropped"], report["eps"]], details)
