class_name GmgfBTRepeat
extends GmgfBTNode
## 每帧最多完成一轮。成功一轮后重置子树，子节点失败时结束。

var _times: int
var _completed: int = 0


## 重复指定次数，-1 表示无限，0 表示直接成功，小于 -1 返回 FAILURE。
func _init(child: GmgfBTNode, times: int) -> void:
	super([child])
	_times = times


func _step(_context: Dictionary, child_status: int) -> Variant:
	if _times == 0:
		return GmgfBTStatus.SUCCESS
	if _times < -1:
		return GmgfBTStatus.FAILURE
	match child_status:
		_NO_CHILD_RESULT:
			return _children[0]
		GmgfBTStatus.SUCCESS:
			_children[0].reset()
			if _times == -1:
				return GmgfBTStatus.RUNNING
			_completed += 1
			if _completed == _times:
				_completed = 0
				return GmgfBTStatus.SUCCESS
			return GmgfBTStatus.RUNNING
		GmgfBTStatus.FAILURE:
			_completed = 0
			return GmgfBTStatus.FAILURE
		_:
			return GmgfBTStatus.RUNNING


func _on_reset() -> void:
	_completed = 0
