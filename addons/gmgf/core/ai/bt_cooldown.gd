class_name GmgfBTCooldown
extends GmgfBTNode
## 子节点结束后进入冷却。冷却期间返回 FAILURE，运行中的子节点继续推进。

var _seconds: float
var _clock: Callable
var _ready_at: float = -INF


## 注入返回单调秒数的无参时钟。非正时长表示关闭冷却。
func _init(child: GmgfBTNode, seconds: float, clock: Callable) -> void:
	super([child])
	_seconds = seconds
	_clock = clock


func _step(_context: Dictionary, child_status: int) -> Variant:
	if child_status == _NO_CHILD_RESULT:
		if _seconds > 0.0:
			if not _clock.is_valid():
				return GmgfBTStatus.FAILURE
			if status() != GmgfBTStatus.RUNNING and _ready_at != -INF:
				var now: float = _clock.call()
				if now < _ready_at:
					return GmgfBTStatus.FAILURE
		return _children[0]
	if child_status != GmgfBTStatus.RUNNING and _seconds > 0.0 and _clock.is_valid():
		var now: float = _clock.call()
		_ready_at = now + _seconds
	return child_status


func _on_reset() -> void:
	_ready_at = -INF
