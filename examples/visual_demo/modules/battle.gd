extends GmgfModuleInstance
## 持有本轮 Demo 的战斗层级状态机。

const SERVICE: StringName = &"vis.battle"

var _machine: GmgfStateMachine = GmgfStateMachine.new()


func initialize() -> Error:
	var rounds: GmgfStateMachine = GmgfStateMachine.new()
	var steps: GmgfStateMachine = GmgfStateMachine.new()
	var battle: GmgfState = GmgfState.new()
	var round_state: GmgfState = GmgfState.new()
	var configured: Array[GmgfResult] = [
		steps.add_state(&"active", GmgfState.new()),
		round_state.set_child_machine(steps, &"active"),
		rounds.add_state(&"round", round_state),
		battle.set_child_machine(rounds, &"round"),
		_machine.add_state(&"battle", battle),
		_machine.add_state(&"standby", GmgfState.new()),
		_machine.add_transition(GmgfTransition.create(&"battle", &"standby", &"toggle")),
		_machine.add_transition(GmgfTransition.create(&"standby", &"battle", &"toggle")),
	]
	for result: GmgfResult in configured:
		if not result.ok:
			return ERR_INVALID_DATA
	return OK


func activate() -> Error:
	return OK if _machine.start(&"battle").ok else FAILED


func deactivate() -> Error:
	return OK if _machine.stop().ok else FAILED


func services() -> Dictionary:
	return {SERVICE: _machine}
