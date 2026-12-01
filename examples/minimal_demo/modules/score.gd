class_name GmgfDemoScore
extends GmgfModuleInstance
## 持有一轮装配的计分。

const SERVICE: StringName = &"demo.score"
const MAX_SCORE: int = 100

var _score: int = 0
var _active: bool = false


## 随宿主激活计分写入。
func activate() -> Error:
	_active = true
	return OK


## 停止接受写入。
func deactivate() -> Error:
	_active = false
	return OK


## 返回加分后的整数。未激活、分值越界或超过上限时保留原值。
func add(delta: int) -> int:
	if _active and delta > 0 and delta <= MAX_SCORE - _score:
		_score += delta
	return _score


## 查询当前分数。
func value() -> int:
	return _score


## 交给宿主登记的计分实例。
func services() -> Dictionary:
	return {SERVICE: self}
