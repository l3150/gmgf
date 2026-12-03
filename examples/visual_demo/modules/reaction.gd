extends GmgfModuleInstance
## 持有本轮 Demo 的移动与受击反应栈。

const SERVICE: StringName = &"vis.reaction"

var _machine: GmgfStackMachine = GmgfStackMachine.new()


func initialize() -> Error:
	var configured: Array[GmgfResult] = [
		_machine.add_state(&"active", GmgfState.new()),
		_machine.add_state(&"move", GmgfState.new()),
		_machine.add_state(&"hit", GmgfState.new()),
		_machine.add_transition(GmgfTransition.create(&"active", &"move", &"move")),
		_machine.add_transition(GmgfTransition.create(&"move", &"active", &"idle")),
	]
	for result: GmgfResult in configured:
		if not result.ok:
			return ERR_INVALID_DATA
	return OK


func activate() -> Error:
	return OK if _machine.start(&"active").ok else FAILED


func deactivate() -> Error:
	return OK if _machine.stop().ok else FAILED


func services() -> Dictionary:
	return {SERVICE: _machine}
