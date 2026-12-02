extends GmgfModuleInstance
## 持有本轮战斗层级，使用已校验的动作定义决定能否开始回合。

## 战斗层级提交或临时受击栈变化后，发布用于表现的完整路径。
signal state_changed(path: StringName)

const SERVICE: StringName = &"demo.battle"
const SCHEMA_VERSION: int = 1
const INITIAL_PATH: String = "battle.round.prepare"
const _RESTORABLE_PATHS: PackedStringArray = [INITIAL_PATH, "battle.round.active", "battle.round.resolve", "battle.ended"]
const _MIN_POWER: int = 3
const _ACTIVE_PATH: StringName = &"battle.round.active"
const _HIT_PATH: StringName = &"battle.round.hit"


class BattleState extends GmgfState:
	var _id: StringName
	var _trace: Array[String]

	func _init(id: StringName, trace: Array[String]) -> void:
		_id = id
		_trace = trace

	func enter(_context: Variant) -> void:
		_trace.append("%s.enter" % _id)

	func exit() -> void:
		_trace.append("%s.exit" % _id)

	func resume(_context: Variant) -> void:
		_trace.append("%s.resume" % _id)


class ActiveRound extends GmgfState:
	var _reactions: GmgfStackMachine

	func _init(reactions: GmgfStackMachine) -> void:
		_reactions = reactions

	func enter(context: Variant) -> void:
		var started: GmgfResult = _reactions.start(&"active", context)
		if not started.ok:
			push_error(started.message)

	func exit() -> void:
		var stopped: GmgfResult = _reactions.stop()
		if not stopped.ok:
			push_error(stopped.message)


var _definitions: GmgfDataRegistry
var _machine: GmgfStateMachine
var _reactions: GmgfStackMachine = GmgfStackMachine.new()
var _trace: Array[String] = []


## 注入本轮宿主加载的动作定义索引。
func _init(definitions: GmgfDataRegistry) -> void:
	_definitions = definitions


## 交给宿主登记的战斗实例。
func services() -> Dictionary:
	return {SERVICE: self}


## 用指定路径配置各层的初始状态，再将根机登记到并行实例。
func register_domain(parallel: GmgfParallelMachine, domain: StringName, initial_path: String) -> GmgfResult:
	if _definitions == null or _machine != null:
		return GmgfResult.failure(GmgfStateMachine.STATE_ERROR, "战斗模块无法重复装配或在释放后装配")
	if not initial_path in _RESTORABLE_PATHS:
		return GmgfResult.failure(&"invalid_battle_state", "战斗初始路径未登记")
	var ids: PackedStringArray = initial_path.split(".")
	var root: GmgfStateMachine = GmgfStateMachine.new()
	var rounds: GmgfStateMachine = GmgfStateMachine.new()
	var steps: GmgfStateMachine = GmgfStateMachine.new()
	var battle: BattleState = BattleState.new(&"battle", _trace)
	var round_state: BattleState = BattleState.new(&"round", _trace)
	var leaf: StringName = StringName(ids[2]) if ids.size() == 3 else &"prepare"
	var configured: Array[GmgfResult] = [
		_reactions.add_state(&"active", BattleState.new(&"active", _trace)),
		_reactions.add_state(&"hit", BattleState.new(&"hit", _trace)),
		steps.add_state(&"prepare", BattleState.new(&"prepare", _trace)),
		steps.add_state(&"active", ActiveRound.new(_reactions)),
		steps.add_state(&"resolve", BattleState.new(&"resolve", _trace)),
		steps.add_transition(GmgfTransition.create(&"prepare", &"active", &"begin", _can_begin)),
		steps.add_transition(GmgfTransition.create(&"active", &"resolve", &"resolve")),
		round_state.set_child_machine(steps, leaf),
		rounds.add_state(&"round", round_state),
		rounds.add_state(&"ended", BattleState.new(&"ended", _trace)),
		rounds.add_transition(GmgfTransition.create(&"round", &"ended", &"resolve")),
		rounds.add_transition(GmgfTransition.create(&"round", &"ended", &"abort")),
		battle.set_child_machine(rounds, StringName(ids[1])),
		root.add_state(&"battle", battle),
	]
	for result: GmgfResult in configured:
		if not result.ok:
			return result
	var registered: GmgfResult = parallel.add_domain(domain, root)
	if registered.ok:
		_machine = root
		_machine.state_changed.connect(_publish_path)
	return registered


## 在活动回合压入一次受击状态，保留原回合。
func receive_hit(context: Variant = null) -> GmgfResult:
	if _reactions.top() != &"active":
		return GmgfResult.failure(&"battle_not_active", "只有活动回合可以进入受击")
	var pushed: GmgfResult = _reactions.push(&"hit", context)
	if pushed.ok:
		_publish_path(_HIT_PATH)
	return pushed


## 弹出受击层并恢复活动回合。
func recover_hit(context: Variant = null) -> GmgfResult:
	var popped: GmgfResult = _reactions.pop(context)
	if popped.ok:
		_publish_path(_ACTIVE_PATH)
	return popped


## 查询临时栈从底到顶的状态 ID。
func reaction_snapshot() -> Array[StringName]:
	return _reactions.snapshot()


## 仅在活动回合的栈顶未受击时推进决策。
func can_decide() -> bool:
	return _reactions.top() == &"active"


## 复制本轮实际调用的进入和退出顺序。
func lifecycle_trace() -> Array[String]:
	return _trace.duplicate()


## 仅导出当前最深路径。
func snapshot() -> Dictionary:
	return {"state": String(_machine.active_path())}


## 校验持久化状态的类型和完整路径，并定位到具体槽位。
func read_state(data: Dictionary, slot: String) -> GmgfResult:
	var stored: Variant = data.get("state")
	if stored is String and stored in _RESTORABLE_PATHS:
		return GmgfResult.success(stored)
	var subject: String = "%s:modules[\"%s\"].data.state" % [slot, SERVICE]
	var diagnostic: GmgfDiagnostic = GmgfDiagnostic.new(
		&"invalid_battle_state", "战斗状态须为已登记的最深路径字符串", subject
	)
	return GmgfResult.failure(diagnostic.code, diagnostic.message, [diagnostic])


## 停止根机，按从子到父的顺序退出。
func deactivate() -> Error:
	return OK if _machine == null or _machine.stop().ok else FAILED


## 释放战斗根机及注入的定义索引。
func dispose() -> Error:
	if _machine != null:
		_machine.state_changed.disconnect(_publish_path)
	_machine = null
	_definitions = null
	return OK


func _publish_path(path: StringName) -> void:
	state_changed.emit(path)


func _can_begin(context: Variant) -> bool:
	if not context is String or not _definitions.has(context):
		return false
	var definition: Dictionary = _definitions.get(context)
	return definition["power"] >= _MIN_POWER
