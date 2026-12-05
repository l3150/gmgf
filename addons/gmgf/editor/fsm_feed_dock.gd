@tool
extends "dock_view.gd"


func _init() -> void:
	super("State Machine Monitor")


func refresh(model: GmgfFsmFeedModel) -> void:
	var states: Dictionary = model.current_states()
	var lines: PackedStringArray = []
	for path: Variant in states:
		lines.append("%s: %s" % [path, states[path]])
	_show_report("Machines: %d\nTransitions: %d\nErrors: %d" % [
		model.machines().size(), model.transitions().size(), model.errors().size()],
		"\n".join(lines) if not lines.is_empty() else "No active states")
