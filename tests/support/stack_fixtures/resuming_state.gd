extends "res://tests/support/stack_fixtures/recording_state.gd"

var resume_contexts: Array[Variant] = []
var on_resume: Callable


func resume(context: Variant) -> void:
	trace.append("%s.resume" % id)
	resume_contexts.append(context)
	_capture_token()
	if on_resume.is_valid():
		on_resume.call()
