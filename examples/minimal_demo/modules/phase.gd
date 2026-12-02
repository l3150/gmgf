class_name GmgfDemoPhase
extends GmgfModuleInstance
## 持有本轮演示的状态机，并通过计分服务提交仍然有效的异步结果。

## 延迟计分提交后的新分数。
signal score_awarded(new_score: int)
## 延迟回调恢复时发现进入 token 已失效。
signal award_blocked(token: int)

const SERVICE: StringName = &"demo.phase"
const SCHEMA_VERSION: int = 1
const IDLE: StringName = &"idle"
const ACTING: StringName = &"acting"
const FINISHED: StringName = &"finished"
const _STATES: Array[StringName] = [IDLE, ACTING, FINISHED]
const _MIN_FINISH_POWER: int = 3


class PhaseState extends GmgfState:
	var _id: StringName
	var _on_enter: Callable
	var _on_update: Callable

	func _init(id: StringName, on_enter: Callable, on_update: Callable) -> void:
		_id = id
		_on_enter = on_enter
		_on_update = on_update

	func enter(context: Variant) -> void:
		_on_enter.call(_id, context)

	func update(_delta: float) -> void:
		_on_update.call()


var _machine: GmgfStateMachine = GmgfStateMachine.new()
var _entered: PackedStringArray = []
var _ticks: int = 0
var _score: GmgfDemoScore
var _definitions: GmgfDataRegistry
var _definition_id: String
var _tree: SceneTree


## 注入本轮宿主的计分、动作定义索引和帧信号来源。
func _init(score: GmgfDemoScore, definitions: GmgfDataRegistry, definition_id: String, tree: SceneTree) -> void:
	_score = score
	_definitions = definitions
	_definition_id = definition_id
	_tree = tree


## 登记状态和转换。装配根读取数据和快照之后显式启动。
func activate() -> Error:
	for id: StringName in _STATES:
		if not _machine.add_state(id, PhaseState.new(id, _on_enter, _on_update)).ok:
			return ERR_INVALID_DATA
	var transitions: Array[GmgfTransition] = [
		GmgfTransition.create(IDLE, ACTING, &"begin", _has_action),
		GmgfTransition.create(ACTING, FINISHED, &"finish", _can_finish),
	]
	for transition: GmgfTransition in transitions:
		if not _machine.add_transition(transition).ok:
			return ERR_INVALID_DATA
	return OK


## 停止状态机并撤销本次进入派发的计分资格。
func deactivate() -> Error:
	return OK if _machine.stop().ok else FAILED


## 释放本轮注入的依赖。
func dispose() -> Error:
	_score = null
	_definitions = null
	_tree = null
	return OK


## 交给宿主登记的流程实例。
func services() -> Dictionary:
	return {SERVICE: self}


## 装配根在读取数据和存档之后直接进入指定初始状态。
func start(initial: StringName) -> GmgfResult:
	if _tree == null:
		return GmgfResult.failure(GmgfStateMachine.NOT_RUNNING, "流程模块已停止")
	return _machine.start(initial)


## 将本模块持有的普通状态机登记给装配根的并行实例。
func register_domain(parallel: GmgfParallelMachine, domain: StringName) -> GmgfResult:
	return parallel.add_domain(domain, _machine)


## 已实际执行的普通状态更新次数。
func tick_count() -> int:
	return _ticks


## 请求开始选中的动作，入队后显式消化并返回结果。
func begin() -> GmgfResult:
	return _transition(&"begin")


## 请求完成选中的动作，由注册表中的分值决定是否放行。
func finish() -> GmgfResult:
	return _transition(&"finish")


## 查询最后提交的状态 ID。
func current() -> StringName:
	return _machine.current()


## 复制本轮实际调用的进入顺序。
func enter_trace() -> PackedStringArray:
	return _entered.duplicate()


## 只导出状态 ID，挂起的动作和 token 归本轮运行实例。
func snapshot() -> Dictionary:
	return {"state": String(current())}


## 校验快照并返回可用于启动的状态 ID。
func read_state(data: Dictionary, slot: String) -> GmgfResult:
	var stored: Variant = data.get("state")
	if stored is String and StringName(stored) in _STATES:
		return GmgfResult.success(StringName(stored))
	var subject: String = "%s:modules[\"%s\"].data.state" % [slot, SERVICE]
	var diagnostic: GmgfDiagnostic = GmgfDiagnostic.new(
		&"invalid_phase_state", "流程状态须为已登记的状态 ID 字符串", subject
	)
	return GmgfResult.failure(diagnostic.code, diagnostic.message, [diagnostic])


func _transition(trigger: StringName) -> GmgfResult:
	var queued: GmgfResult = _machine.request(trigger, _definition_id)
	return _machine.flush() if queued.ok else queued


func _has_action(context: Variant) -> bool:
	return context is String and _definitions.has(context)


func _can_finish(context: Variant) -> bool:
	if not _has_action(context):
		return false
	var definition: Dictionary = _definitions.get(context)
	return definition["power"] >= _MIN_FINISH_POWER


func _on_update() -> void:
	_ticks += 1


func _on_enter(id: StringName, context: Variant) -> void:
	_entered.append(String(id))
	# 读档通过无上下文的 start 进入，只更新进入记录。
	if id == ACTING and context is String:
		var definition: Dictionary = _definitions.get(context)
		_award_after_frames(definition["power"])


func _award_after_frames(power: int) -> void:
	var token: int = _machine.active_token()
	var frame: Signal = _tree.process_frame
	await frame
	await frame
	if not _machine.is_token_valid(token):
		award_blocked.emit(token)
		return
	var before: int = _score.value()
	var after: int = _score.add(power)
	if after != before:
		score_awarded.emit(after)
