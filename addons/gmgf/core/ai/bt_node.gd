class_name GmgfBTNode
extends RefCounted
## 行为树运行时节点，保存上次结果并以显式栈推进子节点。

const _NO_CHILD_RESULT: int = -1

var _children: Array[GmgfBTNode]
var _owner: WeakRef
var _status: int = GmgfBTStatus.FAILURE


## 创建节点并复制子节点列表，后续按原顺序遍历。
func _init(children: Array[GmgfBTNode] = []) -> void:
	_children = children.duplicate()
	_children.make_read_only()


## 推进一次并返回结果。已交给行为树的节点由树统一推进。
func tick(context: Dictionary) -> int:
	var pending: Array[GmgfBTNode] = [self]
	var child_status: int = _NO_CHILD_RESULT
	while not pending.is_empty():
		var node: GmgfBTNode = pending.back()
		var step: Variant = node._step(context, child_status)
		if step is GmgfBTNode:
			pending.append(step as GmgfBTNode)
			child_status = _NO_CHILD_RESULT
		else:
			child_status = step if step is int else GmgfBTStatus.FAILURE
			node._status = child_status
			pending.pop_back()
	return child_status


## 按父到子、从左到右的顺序清除本节点及后代的执行状态。
func reset() -> void:
	var pending: Array[GmgfBTNode] = [self]
	while not pending.is_empty():
		var node: GmgfBTNode = pending.pop_back()
		node._status = GmgfBTStatus.FAILURE
		node._on_reset()
		for index: int in range(node._children.size() - 1, -1, -1):
			var child: GmgfBTNode = node._children[index]
			if child != null:
				pending.append(child)


## 返回上次执行的结果。首次执行前和重置后返回 FAILURE。
func status() -> int:
	return _status


## 单步实现返回待推进的子节点或本节点结果。首次进入时尚无子节点结果。
func _step(_context: Dictionary, _child_status: int) -> Variant:
	return GmgfBTStatus.FAILURE


## 清除本节点的额外执行状态，由子树重置过程统一调用。
func _on_reset() -> void:
	pass
