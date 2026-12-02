extends RefCounted

const RecordingState = preload("res://tests/support/fsm_fixtures/recording_state.gd")

var calls: Array = []
var root: GmgfStateMachine = GmgfStateMachine.new()
var child: GmgfStateMachine = GmgfStateMachine.new()
var parent: RecordingState = RecordingState.new(&"p", calls)
var exit_target: RecordingState = RecordingState.new(&"z", calls)
var initial_child: RecordingState = RecordingState.new(&"c", calls)
var next_child: RecordingState = RecordingState.new(&"d", calls)
var codes: Array[StringName] = []


func _init(initial: StringName = &"c") -> void:
	codes.assign([
		parent.set_child_machine(child, initial).code,
		root.add_state(&"p", parent).code,
		root.add_state(&"z", exit_target).code,
		child.add_state(&"c", initial_child).code,
		child.add_state(&"d", next_child).code,
	])


func sequence(operations: Array = [&"enter", &"exit"]) -> Array[String]:
	var sequence: Array[String] = []
	for call: Array in calls:
		if call[2] in operations:
			sequence.append("%s.%s" % [call[1], call[2]])
	return sequence
