extends CenterContainer
## Demo 的装配根，持有本轮宿主和表现订阅。

const Actions = preload("res://examples/minimal_demo/data/actions.gd")
const DemoAI = preload("res://examples/minimal_demo/modules/ai.gd")
const DemoPhase = preload("res://examples/minimal_demo/modules/phase.gd")
const DemoBattle = preload("res://examples/minimal_demo/modules/battle.gd")
const _DEFINITION_ID: StringName = &"demo.complete_action"
const _DEFAULT_SLOT: String = "demo"
const _SHOW_COMPLETION: StringName = &"show_completion"
const _BATTLE_ANIMATIONS: Dictionary = {
	&"battle.round.prepare": {"travel": &"ready_pose"},
	&"battle.round.active": {"travel": &"action_pose", "params": {&"pose/intensity": 1.0}},
	&"battle.round.hit": {"travel": &"hit_pose", "params": {&"pose/intensity": 0.5}},
	&"battle.round.resolve": {"travel": &"ready_pose"},
	&"battle.ended": {"travel": &"ready_pose"},
}

## 进树时使用的启动配置。
@export var profile: GmgfProfile = preload("res://examples/minimal_demo/default_profile.tres")
## 动作定义的 JSON 路径。
@export_file("*.json") var action_data_path: String = "res://examples/minimal_demo/data/actions.json"
## 嵌入宿主可显式选择槽位。空值只在作为主场景时使用默认槽。
@export var save_slot: String = ""

## 当前场景装配的启动结果和服务入口。
var start_result: GmgfStartResult
## 本场景的同步通知通道。
var event_bus: GmgfEventBus
## 本轮开关的取值与来源。
var feature: GmgfFeatureConfig
## 本轮通过校验的动作定义索引，单条定义为只读。
var definitions: GmgfDataRegistry
## 战斗配置启用时发布的命名状态域。
var parallel: GmgfParallelMachine
## 可在进树前注入战斗动画 sink，空值关闭桥接。
var animation_sink: Object

var _host: GmgfModuleHost
var _animation_bridge: GmgfAnimationBridge
var _score_for_injection: GmgfDemoScore
var _power_override: int = 0
var _save_manager: GmgfSaveManager
var _resolved_slot: String
var _save_on_exit: bool = false
var _completion_token: int = 0

@onready var _score_label: Label = %ScoreLabel
@onready var _action_button: Button = %ActionButton
@onready var _finish_button: Button = %FinishButton
@onready var _status: RichTextLabel = %Status
@onready var _diagnostics: Label = %Diagnostics

func _ready() -> void:
	set_process(false)
	_action_button.disabled = true
	_host = GmgfModuleHost.new()
	event_bus = GmgfEventBus.new()
	feature = GmgfFeatureConfig.new()
	definitions = GmgfDataRegistry.new()
	_host.configure(profile, {
		GmgfDemoScore.SERVICE: _create_score,
		GmgfDemoAction.SERVICE: _create_action,
		DemoPhase.SERVICE: _create_phase,
		DemoBattle.SERVICE: _create_battle,
		DemoAI.SERVICE: _create_ai,
	})
	start_result = _host.start()
	_score_for_injection = null
	if not start_result.ok:
		_show_diagnostics("演示启动失败", start_result.errors)
		return

	var phase: DemoPhase = _phase()
	var battle: DemoBattle = _battle()
	var selected_id: String = String(_DEFINITION_ID) if _action() != null or phase != null else ""
	var loaded: GmgfResult = Actions.load_into(action_data_path, definitions, selected_id, _power_override)
	if not loaded.ok:
		_fail_start("动作数据加载失败", loaded.errors)
		return

	var score: GmgfDemoScore = _score()
	_resolved_slot = save_slot
	if _resolved_slot.is_empty() and get_tree().current_scene == self:
		_resolved_slot = _DEFAULT_SLOT
	var saved_states: Dictionary = {}
	if score != null and not _resolved_slot.is_empty():
		saved_states = _restore_save(score, phase, battle)
	var phase_initial: StringName = saved_states.get(DemoPhase.SERVICE, DemoPhase.IDLE)
	if battle != null:
		var battle_initial: String = saved_states.get(DemoBattle.SERVICE, DemoBattle.INITIAL_PATH)
		var assembled: GmgfResult = _start_domains(battle, battle_initial, phase, phase_initial)
		if not assembled.ok:
			_fail_start("并行状态域启动失败", assembled.errors)
			return
		set_process(true)
	elif phase != null:
		var started: GmgfResult = phase.start(phase_initial)
		if not started.ok:
			_fail_start("流程启动失败", started.errors)
			return
	if phase != null:
		phase.score_awarded.connect(_on_phase_score_awarded)
		_finish_button.pressed.connect(_on_finish_pressed)
		_finish_button.show()

	if score != null:
		_score_label.text = str(score.value())
	if not selected_id.is_empty():
		var definition: Dictionary = definitions.get(selected_id)
		_action_button.text = definition["label"]
		_action_button.disabled = false
		_action_button.pressed.connect(_on_pressed)
		if feature.get_flag(_SHOW_COMPLETION, true):
			_completion_token = event_bus.subscribe(DemoEvents.ACTION_COMPLETED, _on_action_completed)
	if phase != null:
		_sync_phase_controls(phase)


func _start_domains(battle: DemoBattle, battle_initial: String, phase: DemoPhase, phase_initial: StringName) -> GmgfResult:
	parallel = GmgfParallelMachine.new()
	var registered: GmgfResult = battle.register_domain(parallel, &"battle", battle_initial)
	if not registered.ok:
		return registered
	registered = phase.register_domain(parallel, &"phase")
	if not registered.ok:
		return registered
	if animation_sink != null:
		_animation_bridge = GmgfAnimationBridge.new(_BATTLE_ANIMATIONS, animation_sink)
		if _animation_bridge.bind(battle) != OK:
			return GmgfResult.failure(&"invalid_animation_sink", "战斗动画 sink 需要提供两项调用")
	return parallel.start({&"battle": &"battle", &"phase": phase_initial})


func _process(delta: float) -> void:
	advance_battle_frame(delta)


## 推进场景的一帧战斗、决策及动画调用。
func advance_battle_frame(delta: float) -> GmgfResult:
	if parallel == null:
		return GmgfResult.failure(&"battle_unavailable", "战斗域尚未启动")
	var frame: GmgfResult = parallel.tick(delta)
	if not frame.ok:
		_show_diagnostics("并行状态域推进失败", frame.errors)
	var ai: DemoAI = start_result.entry.get_service(DemoAI.SERVICE) as DemoAI
	if ai != null and _battle().can_decide():
		ai.tick()
		_score_label.text = str(_score().value())
	if _animation_bridge != null:
		var diagnostics: Array[GmgfDiagnostic] = _animation_bridge.flush()
		if not diagnostics.is_empty():
			_show_diagnostics("战斗动画映射缺失", diagnostics)
	_sync_phase_controls(_phase())
	return frame


func _exit_tree() -> void:
	if _save_on_exit:
		var snapshots: Dictionary = {String(GmgfDemoScore.SERVICE): _score().snapshot()}
		var phase: DemoPhase = _phase()
		if phase != null:
			snapshots[String(DemoPhase.SERVICE)] = phase.snapshot()
		var battle: DemoBattle = _battle()
		if battle != null:
			snapshots[String(DemoBattle.SERVICE)] = battle.snapshot()
		var saved: GmgfResult = _save_manager.save(_resolved_slot, snapshots)
		if not saved.ok:
			_show_diagnostics("存档保存失败", saved.errors)
			push_warning(_diagnostics.text)
	if _completion_token != 0:
		event_bus.unsubscribe(_completion_token)
		_completion_token = 0
	_stop_host()


func _stop_host() -> Array[GmgfDiagnostic]:
	var errors: Array[GmgfDiagnostic] = []
	if _animation_bridge != null:
		_animation_bridge.unbind()
		_animation_bridge = null
	if parallel != null:
		errors.append_array(parallel.stop().errors)
		parallel = null
	errors.append_array(_host.stop())
	return errors


func _restore_save(score: GmgfDemoScore, phase: DemoPhase, battle: DemoBattle) -> Dictionary:
	_save_manager = GmgfSaveManager.new()
	_save_manager.register_module(String(GmgfDemoScore.SERVICE), GmgfDemoScore.SCHEMA_VERSION)
	if phase != null:
		_save_manager.register_module(String(DemoPhase.SERVICE), DemoPhase.SCHEMA_VERSION)
	if battle != null:
		_save_manager.register_module(String(DemoBattle.SERVICE), DemoBattle.SCHEMA_VERSION)
	var loaded: GmgfResult = _save_manager.load(_resolved_slot)
	if not loaded.ok:
		if loaded.code == &"file_open_failed" and not _save_manager.list_slots().has(_resolved_slot):
			_save_on_exit = true
		else:
			_show_diagnostics("存档读取失败", loaded.errors)
		return {}

	var diagnostics: Array[GmgfDiagnostic] = loaded.value["diagnostics"]
	var modules: Dictionary = loaded.value["modules"]
	var states: Dictionary = {}
	var state_errors: Array[GmgfDiagnostic] = []
	if phase != null and modules.has(String(DemoPhase.SERVICE)):
		var checked: GmgfResult = phase.read_state(modules[String(DemoPhase.SERVICE)], _resolved_slot)
		state_errors.append_array(checked.errors)
		states[DemoPhase.SERVICE] = checked.value
	if battle != null and modules.has(String(DemoBattle.SERVICE)):
		var checked: GmgfResult = battle.read_state(modules[String(DemoBattle.SERVICE)], _resolved_slot)
		state_errors.append_array(checked.errors)
		states[DemoBattle.SERVICE] = checked.value
	if not state_errors.is_empty():
		state_errors.append_array(diagnostics)
		_show_diagnostics("存档读取失败", state_errors)
		return {}
	if modules.has(String(GmgfDemoScore.SERVICE)):
		var restored: GmgfResult = score.restore(modules[String(GmgfDemoScore.SERVICE)], _resolved_slot)
		if not restored.ok:
			restored.errors.append_array(diagnostics)
			_show_diagnostics("存档读取失败", restored.errors)
			return {}
	_save_on_exit = true
	if not diagnostics.is_empty():
		_show_diagnostics("存档读取提示", diagnostics)
	return states


func _fail_start(heading: String, errors: Array[GmgfDiagnostic]) -> void:
	_save_on_exit = false
	start_result.ok = false
	start_result.entry = null
	start_result.errors.append_array(errors)
	start_result.errors.append_array(_stop_host())
	_show_diagnostics(heading, start_result.errors)


func _show_diagnostics(heading: String, diagnostics: Array[GmgfDiagnostic]) -> void:
	var lines: PackedStringArray = [heading]
	for diagnostic: GmgfDiagnostic in diagnostics:
		var detail: String = diagnostic.message
		if not diagnostic.subject.is_empty() and not detail.begins_with(diagnostic.subject):
			detail = "%s：%s" % [diagnostic.subject, detail]
		lines.append(detail)
	_diagnostics.text = "\n".join(lines)
	_diagnostics.show()


## 从宿主已发布的入口执行动作。动作缺席时返回失败。
func perform_action() -> GmgfActionResult:
	var action: GmgfDemoAction = _action()
	if action == null:
		return GmgfActionResult.new(false, 0, "动作不可用")
	return action.perform()


func _score() -> GmgfDemoScore:
	return start_result.entry.get_service(GmgfDemoScore.SERVICE) as GmgfDemoScore


func _action() -> GmgfDemoAction:
	if start_result == null or start_result.entry == null:
		return null
	return start_result.entry.get_service(GmgfDemoAction.SERVICE) as GmgfDemoAction


func _phase() -> DemoPhase:
	if start_result == null or start_result.entry == null:
		return null
	return start_result.entry.get_service(DemoPhase.SERVICE) as DemoPhase


func _battle() -> DemoBattle:
	if start_result == null or start_result.entry == null:
		return null
	return start_result.entry.get_service(DemoBattle.SERVICE) as DemoBattle


func _create_score(_context: GmgfModuleContext) -> GmgfModuleInstance:
	_score_for_injection = GmgfDemoScore.new()
	return _score_for_injection


func _create_action(context: GmgfModuleContext) -> GmgfModuleInstance:
	if context.config.has("score_per_action"):
		var points: Variant = context.config["score_per_action"]
		if not points is int or points < 1 or points > GmgfDemoScore.MAX_SCORE:
			context.diagnostics.append(GmgfDiagnostic.new(
				&"invalid_score_per_action", "动作分值须为 1～100 的整数", String(GmgfDemoAction.SERVICE)
			))
			return null
		_power_override = points
	feature = GmgfFeatureConfig.new(context.config)
	# 清单中的模块 ID 保证计分先启动，由装配根完成同名服务的类型化注入。
	return GmgfDemoAction.new(_score_for_injection, event_bus, definitions, _DEFINITION_ID)


func _create_phase(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return DemoPhase.new(_score_for_injection, definitions, String(_DEFINITION_ID), get_tree())


func _create_battle(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return DemoBattle.new(definitions)


func _create_ai(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return DemoAI.new(_score_for_injection, definitions)


func _on_pressed() -> void:
	var phase: DemoPhase = _phase()
	if phase != null:
		_show_phase_outcome(phase, phase.begin())
		return
	var result: GmgfActionResult = perform_action()
	if result.ok:
		_score_label.text = str(result.new_score)
	else:
		_status.text = result.message


func _on_action_completed(_event: GmgfEvent) -> void:
	_status.text = "动作已完成"


func _on_finish_pressed() -> void:
	var phase: DemoPhase = _phase()
	if phase != null:
		_show_phase_outcome(phase, phase.finish())


func _show_phase_outcome(phase: DemoPhase, result: GmgfResult) -> void:
	_status.text = "" if result.ok else result.message
	_sync_phase_controls(phase)


func _sync_phase_controls(phase: DemoPhase) -> void:
	_action_button.disabled = phase.current() != DemoPhase.IDLE
	_finish_button.disabled = phase.current() != DemoPhase.ACTING


func _on_phase_score_awarded(new_score: int) -> void:
	_score_label.text = str(new_score)
	if feature.get_flag(_SHOW_COMPLETION, true):
		_status.text = "计分已提交"
