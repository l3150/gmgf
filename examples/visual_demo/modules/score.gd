extends GmgfModuleInstance
## 持有本轮 Demo 的计分。

const SERVICE: StringName = &"vis.score"

var _value: int = 0
var _active: bool = false


func activate() -> Error:
	_active = true
	return OK


func deactivate() -> Error:
	_active = false
	return OK


func add_point() -> void:
	if _active:
		_value += 1


func value() -> int:
	return _value


func services() -> Dictionary:
	return {SERVICE: self}
