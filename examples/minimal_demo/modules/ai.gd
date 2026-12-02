extends GmgfModuleInstance
## 持有一次战斗决策的行为树、黑板与执行计数。

const SERVICE: StringName = &"demo.ai"
const _DEDUCT_MIN_POWER: int = 5

var _score: GmgfDemoScore
var _definitions: GmgfDataRegistry
var _tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
var _context: Dictionary = {}
var _pending: bool = false
var _active: bool = false
var _ticks: int = 0
var _conditions: int = 0
var _deduct_ticks: int = 0


## 注入本轮计分服务和只读动作定义索引。
func _init(score: GmgfDemoScore, definitions: GmgfDataRegistry) -> void:
	_score = score
	_definitions = definitions


## 装配条件、两帧扣分动作和即时加分分支。
func activate() -> Error:
	var deduct: GmgfBTSequence = GmgfBTSequence.new([
		GmgfBTCondition.new(_should_deduct), GmgfBTAction.new(_deduct),
	])
	var root: GmgfBTSelector = GmgfBTSelector.new([deduct, GmgfBTAction.new(_add)])
	_active = _tree.set_root(root).ok
	return OK if _active else ERR_INVALID_DATA


## 接收一次决策。正在执行时保留原黑板及断点。
func decide(id: StringName) -> GmgfResult:
	if not _active or _pending:
		return GmgfResult.failure(&"decision_unavailable", "决策未启用或尚未结束")
	if not _definitions.has(id):
		return GmgfResult.failure(&"missing_definition", "找不到决策的动作定义")
	_context = {"definition_id": id, "power": 0, "winding_up": false}
	_pending = true
	return GmgfResult.success(null)


## 推进已接收的决策一次。空闲时不推进树。
func tick() -> void:
	if not _pending:
		return
	_ticks += 1
	if _tree.tick(_context) != GmgfBTStatus.RUNNING:
		_pending = false
		_tree.reset()
		_context = {}


## 查询已执行的树、条件和扣分动作各自的累计 tick 数。
func counters() -> Dictionary:
	return {"ticks": _ticks, "conditions": _conditions, "deduct_ticks": _deduct_ticks}


## 阻止新决策并释放断点和节点。
func deactivate() -> Error:
	_active = false
	_pending = false
	_context = {}
	_tree.set_root(null)
	return OK


## 释放本轮依赖。
func dispose() -> Error:
	_score = null
	_definitions = null
	return OK


## 交给宿主登记的决策服务。
func services() -> Dictionary:
	return {SERVICE: self}


func _should_deduct(context: Dictionary) -> bool:
	_conditions += 1
	var definition: Dictionary = _definitions.get(context["definition_id"])
	context["power"] = definition["power"]
	return context["power"] >= _DEDUCT_MIN_POWER


func _deduct(context: Dictionary) -> int:
	_deduct_ticks += 1
	if not context["winding_up"]:
		context["winding_up"] = true
		return GmgfBTStatus.RUNNING
	var before: int = _score.value()
	if _score.deduct(context["power"]) == before:
		return GmgfBTStatus.FAILURE
	return GmgfBTStatus.SUCCESS


func _add(context: Dictionary) -> int:
	# 条件为真时，扣分失败应保留原分数。
	if context["winding_up"]:
		return GmgfBTStatus.FAILURE
	var before: int = _score.value()
	return GmgfBTStatus.SUCCESS if _score.add(context["power"]) != before else GmgfBTStatus.FAILURE
