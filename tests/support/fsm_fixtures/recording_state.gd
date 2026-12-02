extends GmgfState

var allow_entry: bool = true
var hooks: Dictionary[StringName, Callable] = {}
var _id: StringName
var _calls: Array


func _init(id: StringName, calls: Array) -> void:
	_id = id
	_calls = calls


func can_enter(context: Variant) -> bool:
	_record(&"can_enter", context)
	return allow_entry


func enter(context: Variant) -> void:
	_record(&"enter", context)


func exit() -> void:
	_record(&"exit")


func update(delta: float) -> void:
	_record(&"update", delta)


func physics_update(delta: float) -> void:
	_record(&"physics_update", delta)


func _record(phase: StringName, context: Variant = null) -> void:
	_calls.append([_calls.size() + 1, _id, phase, context])
	if hooks.has(phase):
		hooks[phase].call()
