class_name GmgfAiDecision
extends RefCounted
## Drives one actor's behavior tree from host-supplied perceptions and timestamps.

const PERCEPTION: StringName = &"perception"
const DECISION_ID: StringName = &"decision_id"
const _MAX_SNAPSHOT_DEPTH: int = 32

var _tree: GmgfBehaviorTree
var _context: Dictionary = {}
var _interval_usec: int = 0
var _last_update_usec: int = -1
var _started_at_usec: int = -1
var _running: bool = false
var _busy: bool = false
var _disposed: bool = false


## Install a dedicated root and set the minimum interval between decision starts.
func configure(root: GmgfBTNode, interval_usec: int) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(&"disposed", "AI 决策组件已释放")
	if _tree != null:
		return GmgfResult.failure(&"already_configured", "AI 决策组件已配置")
	if root == null or interval_usec < 0:
		return GmgfResult.failure(&"invalid_configuration", "需要行为树根节点和非负节流间隔")
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	var installed: GmgfResult = tree.set_root(root)
	if not installed.ok:
		return installed
	_tree = tree
	_interval_usec = interval_usec
	return installed


## A tick returns a replay record. A throttled update succeeds with a null value.
func advance(now_usec: int, perception: Dictionary) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(&"disposed", "AI 决策组件已释放")
	if _busy:
		return GmgfResult.failure(&"decision_busy", "行为树回调期间不能重入决策")
	if _tree == null:
		return GmgfResult.failure(&"unconfigured", "AI 决策组件尚未配置")
	if now_usec < 0 or now_usec < _last_update_usec:
		return GmgfResult.failure(&"invalid_time", "决策时间须为非负且单调的整数微秒")
	if not _running:
		if _started_at_usec >= 0 and now_usec - _started_at_usec < _interval_usec:
			_last_update_usec = now_usec
			return GmgfResult.success(null)
		var snapshot: Variant = _freeze_data(perception, 1)
		if snapshot == null:
			return GmgfResult.failure(&"invalid_perception", "感知必须是有界、无对象引用的值数据")
		_context[PERCEPTION] = snapshot
		_started_at_usec = now_usec
	_last_update_usec = now_usec
	_busy = true
	var status: int = _tree.tick(_context)
	_busy = false
	_running = status == GmgfBTStatus.RUNNING
	var decision_id: Variant = &""
	if not _running:
		decision_id = _context.get(DECISION_ID, &"")
		_context.clear()
		if not (decision_id is StringName or decision_id is String):
			return GmgfResult.failure(&"invalid_decision_id", "决策标识必须是 StringName 或 String")
	return GmgfResult.success({
		"started_at_usec": _started_at_usec,
		"tick_at_usec": now_usec,
		"status": status,
		"decision_id": StringName(decision_id),
	})


## Release the tree and blackboard. Safe to call repeatedly between updates.
func dispose() -> Error:
	if _busy:
		return ERR_BUSY
	if _disposed:
		return OK
	_disposed = true
	if _tree != null:
		_tree.set_root(null)
		_tree = null
	_context.clear()
	_running = false
	return OK


static func _freeze_data(value: Variant, depth: int) -> Variant:
	if depth > _MAX_SNAPSHOT_DEPTH and (value is Dictionary or value is Array):
		return null
	match typeof(value):
		TYPE_DICTIONARY:
			var copy: Dictionary = {}
			for key: Variant in value:
				if not (key is String or key is StringName):
					return null
				var item: Variant = value[key]
				var frozen: Variant = _freeze_data(item, depth + 1)
				if frozen == null and item != null:
					return null
				copy[key] = frozen
			copy.make_read_only()
			return copy
		TYPE_ARRAY:
			var copy: Array = []
			for item: Variant in value:
				var frozen: Variant = _freeze_data(item, depth + 1)
				if frozen == null and item != null:
					return null
				copy.append(frozen)
			copy.make_read_only()
			return copy
		TYPE_FLOAT:
			return value if is_finite(value) else null
		TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_STRING_NAME:
			return value
		_:
			return null
