extends GmgfState

var entered_token: int = 0
var valid_in_enter: bool = false
var frames_waited: int = 0
var resumed: int = 0
var blocked: int = 0
var points: int = 0
var exit_count: int = 0
var valid_in_exit: bool = false
var exit_token: int = -1

var _machine: WeakRef
var _tree: SceneTree


func _init(tree: SceneTree, machine: GmgfStateMachine) -> void:
	_tree = tree
	_machine = weakref(machine)


func enter(_context: Variant) -> void:
	var machine: GmgfStateMachine = _machine.get_ref() as GmgfStateMachine
	var token: int = machine.active_token()
	entered_token = token
	valid_in_enter = machine.is_token_valid(token)
	await _tree.process_frame
	frames_waited += 1
	await _tree.process_frame
	frames_waited += 1
	resumed += 1
	if not machine.is_token_valid(token):
		blocked += 1
		print("FSM 异步写入已拦截，旧 token=%d，当前 token=%d，分数=%d" % [token, machine.active_token(), points])
		return
	points += 3


func exit() -> void:
	var machine: GmgfStateMachine = _machine.get_ref() as GmgfStateMachine
	exit_count += 1
	valid_in_exit = machine.is_token_valid(entered_token)
	exit_token = machine.active_token()
