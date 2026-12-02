extends RefCounted

const RecordingState = preload("res://tests/support/fsm_fixtures/recording_state.gd")
const INITIAL: Dictionary = {"west": "a", &"east": &"a"}

var parallel: GmgfParallelMachine = GmgfParallelMachine.new()
var west: GmgfStateMachine = GmgfStateMachine.new()
var east: GmgfStateMachine = GmgfStateMachine.new()
var calls: Array = []
var west_initial: RecordingState = RecordingState.new(&"west.a", calls)
var east_initial: RecordingState = RecordingState.new(&"east.a", calls)
var setup_codes: Array[StringName] = []


func _init(west_guard: Callable = Callable()) -> void:
	setup_codes.assign([
		west.add_state(&"a", west_initial).code,
		west.add_state(&"b", RecordingState.new(&"west.b", calls)).code,
		east.add_state(&"a", east_initial).code,
		east.add_state(&"c", RecordingState.new(&"east.c", calls)).code,
		west.add_transition(GmgfTransition.create(&"a", &"b", &"go", west_guard, 2)).code,
		west.add_transition(GmgfTransition.create(&"b", &"a", &"go")).code,
		east.add_transition(GmgfTransition.create(&"a", &"c", &"go")).code,
		east.add_transition(GmgfTransition.create(&"c", &"a", &"go")).code,
		parallel.add_domain(&"west", west).code,
		parallel.add_domain(&"east", east).code,
	])


func calls_for(phase: StringName) -> Array[StringName]:
	var ids: Array[StringName] = []
	for call: Array in calls:
		if call[2] == phase:
			ids.append(call[1])
	return ids
