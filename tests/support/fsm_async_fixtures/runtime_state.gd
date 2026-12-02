extends GmgfState

var on_enter: Callable
var updates: Array[float] = []
var physics_updates: Array[float] = []
var exit_count: int = 0


func enter(_context: Variant) -> void:
	if on_enter.is_valid():
		on_enter.call()


func exit() -> void:
	exit_count += 1


func update(delta: float) -> void:
	updates.append(delta)


func physics_update(delta: float) -> void:
	physics_updates.append(delta)
