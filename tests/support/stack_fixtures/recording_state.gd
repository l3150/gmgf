extends GmgfState

var id: StringName
var trace: Array[String]
var enter_contexts: Array[Variant] = []
var updates: Array[float] = []
var exit_count: int = 0
var allowed: bool = true
var on_enter: Callable
var on_exit: Callable
var machine: WeakRef
var token: int = 0


func _init(state_id: StringName, lifecycle_trace: Array[String]) -> void:
	id = state_id
	trace = lifecycle_trace


func can_enter(_context: Variant) -> bool:
	return allowed


func enter(context: Variant) -> void:
	trace.append("%s.enter" % id)
	enter_contexts.append(context)
	_capture_token()
	if on_enter.is_valid():
		on_enter.call()


func exit() -> void:
	trace.append("%s.exit" % id)
	exit_count += 1
	if on_exit.is_valid():
		on_exit.call()


func update(delta: float) -> void:
	updates.append(delta)


func _capture_token() -> void:
	var stack: GmgfStackMachine = machine.get_ref() as GmgfStackMachine
	token = stack.active_token()
