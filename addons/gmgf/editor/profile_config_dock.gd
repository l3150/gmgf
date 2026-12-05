@tool
extends "dock_view.gd"


func _init() -> void:
	super("Profile Config")


func refresh(model: GmgfProfileEditorModel) -> void:
	var overrides: Dictionary = model.overrides()
	var keys: PackedStringArray = []
	for id: Variant in overrides:
		keys.append("%s = %s" % [id, overrides[id]])
	keys.sort()
	_show_report("Overrides: %d\nUnknown overrides: %d" % [
		overrides.size(), model.unknown_overrides().size()],
		"\n".join(keys) if not keys.is_empty() else "Using module defaults")
