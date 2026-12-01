extends CenterContainer
## Demo 的装配根，持有本轮宿主和表现订阅。

const _ACTION_DEFINITION: GmgfDemoActionDefinition = preload("res://examples/minimal_demo/complete_action.tres")
const _SHOW_COMPLETION: StringName = &"show_completion"

## 进树时使用的启动配置。
@export var profile: GmgfProfile = preload("res://examples/minimal_demo/default_profile.tres")

## 当前场景装配的启动结果和服务入口。
var start_result: GmgfStartResult
## 本场景的同步通知通道。
var event_bus: GmgfEventBus
## 本轮开关的取值与来源。
var feature: GmgfFeatureConfig

var _host: GmgfModuleHost
var _score_for_injection: GmgfDemoScore
var _completion_token: int = 0

@onready var _score_label: Label = %ScoreLabel
@onready var _action_button: Button = %ActionButton
@onready var _status: RichTextLabel = %Status

func _ready() -> void:
	_host = GmgfModuleHost.new()
	event_bus = GmgfEventBus.new()
	feature = GmgfFeatureConfig.new()
	_host.configure(profile, {
		GmgfDemoScore.SERVICE: _create_score,
		GmgfDemoAction.SERVICE: _create_action,
	})
	start_result = _host.start()
	_score_for_injection = null
	_action_button.pressed.connect(_on_pressed)
	if not start_result.ok:
		_status.text = "演示启动失败"
		return
	var score: GmgfDemoScore = start_result.entry.get_service(GmgfDemoScore.SERVICE) as GmgfDemoScore
	if score != null:
		_score_label.text = str(score.value())
	if _action() != null and feature.get_flag(_SHOW_COMPLETION, true):
		_completion_token = event_bus.subscribe(DemoEvents.ACTION_COMPLETED, _on_action_completed)


func _exit_tree() -> void:
	if _completion_token != 0:
		event_bus.unsubscribe(_completion_token)
		_completion_token = 0
	_host.stop()


## 从宿主已发布的入口执行动作。动作缺席时返回失败。
func perform_action() -> GmgfActionResult:
	var action: GmgfDemoAction = _action()
	if action == null:
		return GmgfActionResult.new(false, 0, "动作不可用")
	return action.perform()


func _action() -> GmgfDemoAction:
	if start_result == null or start_result.entry == null:
		return null
	return start_result.entry.get_service(GmgfDemoAction.SERVICE) as GmgfDemoAction


func _create_score(_context: GmgfModuleContext) -> GmgfModuleInstance:
	_score_for_injection = GmgfDemoScore.new()
	return _score_for_injection


func _create_action(context: GmgfModuleContext) -> GmgfModuleInstance:
	var points: Variant = context.config.get("score_per_action", _ACTION_DEFINITION.score_per_action)
	if not points is int or points < 1 or points > GmgfDemoScore.MAX_SCORE:
		context.diagnostics.append(GmgfDiagnostic.new(
			&"invalid_score_per_action", "动作分值须为 1～100 的整数", String(GmgfDemoAction.SERVICE)
		))
		return null
	feature = GmgfFeatureConfig.new(context.config)
	# 清单中的模块 ID 保证计分先启动，由装配根完成同名服务的类型化注入。
	return GmgfDemoAction.new(_score_for_injection, event_bus, _ACTION_DEFINITION.id, points)


func _on_pressed() -> void:
	var result: GmgfActionResult = perform_action()
	if result.ok:
		_score_label.text = str(result.new_score)
	else:
		_status.text = result.message


func _on_action_completed(_event: GmgfEvent) -> void:
	_status.text = "动作已完成"
