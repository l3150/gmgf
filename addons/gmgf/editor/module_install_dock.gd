@tool
extends "dock_view.gd"


func _init() -> void:
	super("Module Install")


func refresh(model: GmgfProfileEditorModel) -> void:
	var ids: Array[String] = model.module_ids()
	_show_report("Installed: %d" % ids.size(),
		"\n".join(ids) if not ids.is_empty() else "No modules declared")
