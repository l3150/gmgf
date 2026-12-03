extends GmgfSceneSink

var calls: Array[Array] = []
var failure_reason: StringName = &""


func fade(alpha: float) -> void:
	calls.append([&"fade", alpha])


func swap_scene(target: StringName) -> void:
	calls.append([&"swap_scene", target])
	if not failure_reason.is_empty():
		on_swap_failed(failure_reason)


func values_for(method: StringName) -> Array:
	var values: Array = []
	for call: Array in calls:
		if call[0] == method:
			values.append(call[1])
	return values
