class_name GmgfDemoAction
extends GmgfModuleInstance
## 完成单次动作并发布已提交的计分事实。

const SERVICE: StringName = &"demo.action"

enum State { INACTIVE, READY, COMPLETED }

var _score: GmgfDemoScore
var _bus: GmgfEventBus
var _definition_id: StringName
var _points: int
var _state: State = State.INACTIVE


## 接收使用本轮服务和定义解析出的分值。
func _init(score: GmgfDemoScore, bus: GmgfEventBus, definition_id: StringName, points: int) -> void:
	_score = score
	_bus = bus
	_definition_id = definition_id
	_points = points


## 接受本轮动作请求。
func activate() -> Error:
	_state = State.READY
	return OK


## 停止接受动作请求。
func deactivate() -> Error:
	_state = State.INACTIVE
	return OK


## 释放对本轮依赖的引用。
func dispose() -> Error:
	_score = null
	_bus = null
	return OK


## 交给宿主登记的动作入口。
func services() -> Dictionary:
	return {SERVICE: self}


## 提交一次动作。计分拒绝时保留待完成状态。
func perform() -> GmgfActionResult:
	if _state == State.INACTIVE:
		return GmgfActionResult.new(false, 0, "动作不可用")
	var current_score: int = _score.value()
	if _state == State.COMPLETED:
		return GmgfActionResult.new(false, current_score, "无法重复计分")
	var new_score: int = _score.add(_points)
	if new_score == current_score:
		return GmgfActionResult.new(false, current_score, "计分已达上限")
	_state = State.COMPLETED
	_bus.publish(DemoEvents.ACTION_COMPLETED, {
		"definition_id": _definition_id,
		"new_score": new_score,
	})
	return GmgfActionResult.new(true, new_score)
