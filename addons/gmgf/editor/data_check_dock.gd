@tool
extends "dock_view.gd"


func _init() -> void:
	super("Data Validation")


func refresh(model: Dictionary) -> void:
	var problem_lines: PackedStringArray = []
	for problem: Dictionary in model["problems"]:
		problem_lines.append("%s [%s]: %s" % [
			String(problem["file"]).get_file(), problem["path"], problem["message"]])
	_show_report("Files: %d\nProblems: %d" % [model["files"].size(), model["problem_count"]],
		"\n".join(problem_lines) if not problem_lines.is_empty() else "Validation passed")
