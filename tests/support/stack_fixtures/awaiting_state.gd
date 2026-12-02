extends "res://tests/support/stack_fixtures/recording_state.gd"

signal release

var writes: int = 0
var blocked: int = 0


func enter(context: Variant) -> void:
	super.enter(context)
	var captured: int = token
	await release
	var stack: GmgfStackMachine = machine.get_ref() as GmgfStackMachine
	if stack.is_token_valid(captured):
		writes += 1
	else:
		blocked += 1
