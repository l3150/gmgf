@tool
extends "dock_view.gd"


func _init() -> void:
	super("Dependency Graph")


func refresh(model: Dictionary) -> void:
	var edges: PackedStringArray = []
	for edge: Array in model["edges"]:
		var provider: String = edge.front()
		var consumer: String = edge.back()
		edges.append("%s → %s" % [provider, consumer])
	_show_report("Nodes: %d\nEdges: %d\nLayers: %d\nCycles: %d" % [
		model["nodes"].size(), model["edges"].size(), model["layers"].size(), model["cycles"].size()],
		"\n".join(edges) if not edges.is_empty() else "No resolved dependencies")
