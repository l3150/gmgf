@tool
extends VBoxContainer
## Owns the labels shared by the editor panels.

var _summary: Label = Label.new()
var _details: Label = Label.new()


func _init(title: String) -> void:
	name = title
	var heading: Label = Label.new()
	heading.name = &"Heading"
	heading.text = title
	add_child(heading)
	_summary.name = &"Summary"
	add_child(_summary)
	_details.name = &"Details"
	add_child(_details)
	for label: Label in [heading, _summary, _details]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary.text = "Awaiting model data"
	_details.text = "Refresh with a model to view its details."


func _show_report(summary: String, details: String) -> void:
	_summary.text = summary
	_details.text = details
