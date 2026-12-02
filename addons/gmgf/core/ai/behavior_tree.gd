class_name GmgfBehaviorTree
extends RefCounted
## 装配并驱动一棵独占节点实例的有界行为树。

## 根为第 1 层。
const MAX_DEPTH: int = 32
## 包含根在内的节点数上限。
const MAX_NODES: int = 512

var _root: GmgfBTNode
var _nodes: Array[GmgfBTNode] = []
var _depth: int = 0
var _context: Dictionary
var _has_context: bool = false
var _diagnostic: StringName = &""
var _busy: bool = false


## 装配前预检候选树。拒绝时保留原树。传 null 可清除已安装的树。
func set_root(node: GmgfBTNode) -> GmgfResult:
	if _busy:
		return _reject(&"tree_busy", "推进或重置过程中不能更换根。")
	var nodes: Array[GmgfBTNode] = []
	var candidate_depth: int = 0
	if node != null:
		var pending: Array[GmgfBTNode] = [node]
		var levels: Array[int] = [1]
		var visited: Dictionary[int, bool] = {}
		while not pending.is_empty():
			var candidate: GmgfBTNode = pending.pop_back()
			var level: int = levels.pop_back()
			if level > MAX_DEPTH:
				return _reject(&"tree_too_deep", "树深度超过 %d 层。" % MAX_DEPTH)
			if candidate == null:
				return _reject(&"invalid_child", "第 %d 层存在空子节点。" % level)
			var id: int = candidate.get_instance_id()
			if visited.has(id):
				return _reject(&"node_reused", "节点只能在树中出现一次。")
			if candidate._owner != null:
				var owner: Object = candidate._owner.get_ref()
				if owner != null and owner != self:
					return _reject(&"node_reused", "节点已归属于另一棵树。")
			visited[id] = true
			nodes.append(candidate)
			candidate_depth = maxi(candidate_depth, level)
			if nodes.size() + pending.size() + candidate._children.size() > MAX_NODES:
				return _reject(&"node_limit", "树的节点数超过 %d。" % MAX_NODES)
			for child: GmgfBTNode in candidate._children:
				pending.append(child)
				levels.append(level + 1)
	reset()
	for previous: GmgfBTNode in _nodes:
		previous._owner = null
	var owner_ref: WeakRef = weakref(self)
	for candidate: GmgfBTNode in nodes:
		candidate._owner = owner_ref
	_root = node
	_nodes = nodes
	_depth = candidate_depth
	return GmgfResult.success(null)


## 推进根并传递同一黑板。空树、不同黑板或重入时返回 FAILURE。
func tick(context: Dictionary) -> int:
	if _busy:
		_diagnostic = &"tree_busy"
		return GmgfBTStatus.FAILURE
	if _root == null:
		_diagnostic = &"tree_empty"
		return GmgfBTStatus.FAILURE
	if _has_context and not is_same(_context, context):
		_diagnostic = &"context_mismatch"
		return GmgfBTStatus.FAILURE
	_context = context
	_has_context = true
	_diagnostic = &""
	_busy = true
	var result: int = _root.tick(context)
	_busy = false
	return result


## 重置所有节点并解除黑板绑定，保留已安装的结构。
func reset() -> void:
	if _busy:
		_diagnostic = &"tree_busy"
		return
	_busy = true
	_diagnostic = &""
	if _root != null:
		_root.reset()
	_context = {}
	_has_context = false
	_busy = false


## 返回已安装树的层数，空树为 0。
func depth() -> int:
	return _depth


## 返回已安装树的节点总数，空树为 0。
func node_count() -> int:
	return _nodes.size()


## 返回最近的结构或使用错误码，空字符串表示无诊断。
func diagnostic_code() -> StringName:
	return _diagnostic


func _reject(code: StringName, message: String) -> GmgfResult:
	_diagnostic = code
	return GmgfResult.failure(code, message)
