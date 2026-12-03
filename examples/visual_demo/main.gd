extends Control
## 装配可见演示的状态、原生动画、Inspector 和可选截图序列。

## 发布已提交的状态 ID，供动画桥消费。
signal state_changed(state_id: StringName)

const ANIMATION_MAPPING: Dictionary = {
	&"standby": {"travel": &"idle"},
	&"active": {"travel": &"idle"},
	&"move": {"travel": &"move"},
	&"hit": {"travel": &"hit"},
}
const CAPTURE_DIRECTORY: String = "res://docs/evidence/visual"
const SEQUENCE_PREFIX: String = "--sequence="
const SEQUENCE_STEP: float = 1.0 / 60.0
const STABLE_FRAMES: int = 12
const MAX_STEP_FRAMES: int = 120
const HIT_SECONDS: float = 0.6
const BattleModule = preload("res://examples/visual_demo/modules/battle.gd")
const ReactionModule = preload("res://examples/visual_demo/modules/reaction.gd")
const ScoreModule = preload("res://examples/visual_demo/modules/score.gd")
const ServiceAssembly = preload("res://examples/service_demo/assembly.gd")
const DEFAULT_PROFILE: GmgfProfile = preload("res://examples/visual_demo/modules/default_profile.tres")
const STATE_TOPIC: StringName = &"vis.state_changed"
const SCORE_TOPIC: StringName = &"vis.score_changed"
const INSPECTOR_MARGIN: float = 16.0
const STAGE_CLEARANCE: float = 8.0

## 启动时读取。战斗和反应栈为必需服务，计分可以禁用。
@export var module_profile: GmgfProfile = DEFAULT_PROFILE

@onready var _facing: Node2D = $Stage/Facing
@onready var _square: Polygon2D = $Stage/Facing/Character/Square
@onready var _hud: Label = $HUD
@onready var _tree: AnimationTree = $AnimationTree

var _host: GmgfModuleHost = GmgfModuleHost.new()
var _start_result: GmgfStartResult
var _battle: GmgfStateMachine
var _reactions: GmgfStackMachine
var _score: ScoreModule
var _bridge: GmgfAnimationBridge
var _sink: GmgfAnimationTreeSink
var _published_state: StringName = &""
var _hit_remaining: float = 0.0
var _input_action: StringName = &""
var _direction: int = 1
var _sequence: PackedStringArray
var _sequence_index: int = 0
var _step_frames: int = 0
var _stable_frames: int = 0
var _capture: bool = false
var _capture_inspector: bool = false
var _bus: GmgfEventBus = GmgfEventBus.new()
var _inspector_model: GmgfInspectorModel = GmgfInspectorModel.new()
var _inspector_panel: GmgfInspectorPanel
var _inspector_surface: Panel
var _inspector_tokens: Array[int] = []


func _ready() -> void:
	_sink = GmgfAnimationTreeSink.new(_tree)
	_bridge = GmgfAnimationBridge.new(ANIMATION_MAPPING, _sink)
	if not _sink.is_ready() or _bridge.bind(self) != OK:
		_fail("无法绑定动画桥")
		return
	if _start_modules():
		_start_inspector()
		advance_frame(0.0)
		if is_processing():
			_start_sequence(OS.get_cmdline_user_args())
			if _inspector_panel.visible:
				_print_inspector_layout()


func _exit_tree() -> void:
	for token: int in _inspector_tokens:
		_bus.unsubscribe(token)
	_inspector_tokens.clear()
	if _bridge != null:
		_bridge.unbind()
	for diagnostic: GmgfDiagnostic in _host.stop():
		printerr("可见 Demo 模块停止 [%s] %s：%s" % [
			diagnostic.code, diagnostic.subject, diagnostic.message,
		])
	_battle = null
	_reactions = null
	_score = null


func _start_modules() -> bool:
	var factories: Dictionary = {
		BattleModule.SERVICE: func(_context: GmgfModuleContext) -> GmgfModuleInstance: return BattleModule.new(),
		ReactionModule.SERVICE: func(_context: GmgfModuleContext) -> GmgfModuleInstance: return ReactionModule.new(),
		ScoreModule.SERVICE: func(_context: GmgfModuleContext) -> GmgfModuleInstance: return ScoreModule.new(),
	}
	var configured: Error = _host.configure(module_profile, factories)
	if configured != OK:
		_fail("无法配置模块宿主：%s" % error_string(configured))
		return false
	_start_result = _host.start()
	if not _start_result.ok:
		for diagnostic: GmgfDiagnostic in _start_result.errors:
			printerr("[%s] %s：%s" % [diagnostic.code, diagnostic.subject, diagnostic.message])
		_fail("模块宿主启动失败")
		return false
	_battle = _start_result.entry.get_service(BattleModule.SERVICE) as GmgfStateMachine
	_reactions = _start_result.entry.get_service(ReactionModule.SERVICE) as GmgfStackMachine
	_score = _start_result.entry.get_service(ScoreModule.SERVICE) as ScoreModule
	if _battle == null or _reactions == null:
		_fail("Profile 缺少战斗状态机或反应栈服务")
		return false
	return true


func _start_inspector() -> void:
	_inspector_model.set_module_count(_start_result.started.size())
	_inspector_tokens = [
		_bus.subscribe(STATE_TOPIC, _observe_event),
		_bus.subscribe(SCORE_TOPIC, _observe_event),
	]
	print("VISUAL_INSPECTOR topics=", [STATE_TOPIC, SCORE_TOPIC])
	_inspector_panel = GmgfInspectorPanel.new(_inspector_model)
	_inspector_panel.name = &"InspectorPanel"
	add_child(_inspector_panel)
	_inspector_surface = _inspector_panel.get_node("Inspector") as Panel
	resized.connect(_layout_inspector)
	_layout_inspector()


func _observe_event(event: GmgfEvent) -> void:
	_inspector_model.record_event(event.name, &"VisualDemo")


func _layout_inspector() -> void:
	# 角色的呼吸缩放可越过视口中线，面板底边在中线上再留出间距。
	var available_width: float = maxf(0.0, size.x - 2.0 * INSPECTOR_MARGIN)
	var available_height: float = maxf(0.0, size.y * 0.5 - INSPECTOR_MARGIN - STAGE_CLEARANCE)
	var panel_size: Vector2 = _inspector_surface.size
	var fit: float = minf(1.0, minf(available_width / panel_size.x, available_height / panel_size.y))
	_inspector_surface.scale = Vector2.ONE * fit
	_inspector_surface.position = Vector2(size.x - panel_size.x * fit - INSPECTOR_MARGIN, INSPECTOR_MARGIN)


## 返回角色多边形在视口坐标中的包围盒，包含朝向和动画位移、缩放。
func character_rect() -> Rect2:
	var vertices: PackedVector2Array = _square.polygon
	var transform_to_viewport: Transform2D = _square.get_global_transform_with_canvas()
	var bounds: Rect2 = Rect2(transform_to_viewport * vertices[0], Vector2.ZERO)
	for vertex: Vector2 in vertices:
		bounds = bounds.expand(transform_to_viewport * vertex)
	return bounds


func _print_inspector_layout() -> bool:
	var panel_rect: Rect2 = _inspector_surface.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, _inspector_surface.size)
	var actor_rect: Rect2 = character_rect()
	var overlaps: bool = panel_rect.intersects(actor_rect)
	print("VISUAL_INSPECTOR panel_rect=%s character_rect=%s overlap=%s" % [panel_rect, actor_rect, overlaps])
	return not overlaps


func _unhandled_key_input(event: InputEvent) -> void:
	if not _sequence.is_empty() or not event.is_pressed() or event.is_echo():
		return
	var key: InputEventKey = event as InputEventKey
	match key.keycode:
		KEY_LEFT, KEY_RIGHT:
			_direction = -1 if key.keycode == KEY_LEFT else 1
			_input_action = &"move"
		KEY_SPACE:
			_input_action = &"hit"
		KEY_ENTER, KEY_KP_ENTER:
			_input_action = &"toggle"
		_:
			return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _sequence.is_empty():
		advance_frame(delta, _input_action, _direction)
		_input_action = &""
	else:
		_advance_sequence()


## 推进一帧。键盘、脚本序列与无头测试使用同一组状态命令。
func advance_frame(delta: float, action: StringName = &"", direction: int = 1) -> void:
	var score_before: int = _score.value() if _score != null else 0
	var was_hit: bool = _hit_remaining > 0.0
	if not _apply_action(action, direction):
		return
	if was_hit and _hit_remaining > 0.0:
		_hit_remaining = maxf(_hit_remaining - delta, 0.0)
		if is_zero_approx(_hit_remaining):
			_hit_remaining = 0.0
			if not _check(_reactions.pop()):
				return
	var state_id: StringName = _reactions.top()
	if state_id.is_empty():
		state_id = _battle.active_path()
	var changed: bool = state_id != _published_state
	if changed:
		_published_state = state_id
		state_changed.emit(state_id)
		for diagnostic: GmgfDiagnostic in _bridge.flush():
			_fail("%s：%s" % [diagnostic.subject, diagnostic.message])
			return
		for diagnostic: GmgfDiagnostic in _sink.errors():
			_fail("%s：%s" % [diagnostic.subject, diagnostic.message])
			return
	_tree.advance(delta)
	var stack: Array[StringName] = _reactions.snapshot()
	var stack_text: String = "-" if stack.is_empty() else " → ".join(PackedStringArray(stack))
	var score: int = _score.value() if _score != null else 0
	_hud.text = "HFSM 路径  %s\n反应栈  %s\n分数  %d\n动画节点  %s" % [
		_battle.active_path(), stack_text, score, _sink.current_state(),
	]
	if changed and _bus.publish(STATE_TOPIC, {"state": state_id}) != OK:
		_fail("无法发布已提交的状态")
		return
	if score != score_before and _bus.publish(SCORE_TOPIC, {"score": score}) != OK:
		_fail("无法发布已提交的分数")
		return
	_inspector_model.set_service_count(ServiceAssembly.count_services(_start_result.entry.get_service))
	_inspector_panel.refresh()


func _apply_action(action: StringName, direction: int) -> bool:
	if action == &"toggle":
		if not _check(_battle.request(action)) or not _check(_battle.flush()):
			return false
		_hit_remaining = 0.0
		if _battle.current() == &"battle":
			return _check(_reactions.start(&"active"))
		return _check(_reactions.stop())

	var top: StringName = _reactions.top()
	if top == &"" or top == &"hit":
		return true
	match action:
		&"hit":
			if not _check(_reactions.push(&"hit")):
				return false
			_hit_remaining = HIT_SECONDS
		&"move":
			_facing.scale.x = -1.0 if direction < 0 else 1.0
			if top == &"active":
				if not _change_reaction(action):
					return false
				if _score != null:
					_score.add_point()
		&"idle":
			if top == &"move":
				return _change_reaction(action)
	return true


func _change_reaction(trigger: StringName) -> bool:
	return _check(_reactions.request(trigger)) and _check(_reactions.flush())


## 查询仍在运行的回合层级路径。
func battle_path() -> StringName:
	return _battle.active_path()


## 查询临时栈从底至顶的状态 ID。
func reaction_snapshot() -> Array[StringName]:
	return _reactions.snapshot()


## 读取本场景传入动画桥的配置副本。
func animation_mapping() -> Dictionary:
	return ANIMATION_MAPPING.duplicate(true)


## 解析用户参数。缺省序列为空，未知动作或空项会返回诊断。
static func parse_sequence(arguments: PackedStringArray) -> GmgfResult:
	for argument: String in arguments:
		if not argument.begins_with(SEQUENCE_PREFIX):
			continue
		var steps: PackedStringArray = argument.trim_prefix(SEQUENCE_PREFIX).split(",")
		for step: String in steps:
			if step not in ["idle", "move", "hit"]:
				return GmgfResult.failure(&"invalid_sequence", "无效的 --sequence 项：%s" % step)
		return GmgfResult.success(steps)
	return GmgfResult.success(PackedStringArray())


## 返回截图请求的诊断，供无头驱动确认跳过原因。
static func capture_diagnostic(requested: bool) -> String:
	if requested and DisplayServer.get_name() == "headless":
		return "VISUAL_CAPTURE skipped display=headless reason=window_required"
	return ""


func _start_sequence(arguments: PackedStringArray) -> void:
	var parsed: GmgfResult = parse_sequence(arguments)
	if not _check(parsed):
		return
	_sequence = parsed.value
	var requested: bool = "--capture" in arguments
	if not requested:
		return
	if _sequence.is_empty():
		_sequence = ["idle", "move", "hit"]
	var diagnostic: String = capture_diagnostic(requested)
	if not diagnostic.is_empty():
		print(diagnostic)
		return
	if _sequence.size() != 3 or not ("idle" in _sequence and "move" in _sequence and "hit" in _sequence):
		_fail("--capture 的序列须包含 idle、move、hit 各一次")
		return
	var error: Error = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURE_DIRECTORY))
	if error != OK:
		_fail("无法创建截图目录 %s，错误码 %d" % [CAPTURE_DIRECTORY, error])
		return
	_capture = true
	_capture_inspector = "--inspector" in arguments
	_inspector_panel.visible = _capture_inspector


func _advance_sequence() -> void:
	var target: StringName = StringName(_sequence[_sequence_index])
	# 连续两次受击或受击后的下一动作，需要先等上一层自动恢复。
	var ready: bool = _reactions.top() != &"hit"
	var action: StringName = target if _step_frames == 0 and ready else &""
	advance_frame(SEQUENCE_STEP, action)
	if not is_processing():
		return
	if _step_frames == 0 and not ready:
		return
	_step_frames += 1
	if _sink.current_state() == target:
		_stable_frames += 1
	else:
		_stable_frames = 0
	if _stable_frames == STABLE_FRAMES:
		if _capture and (not _capture_inspector or _sequence_index == _sequence.size() - 1):
			set_process(false)
			RenderingServer.frame_post_draw.connect(_save_capture, CONNECT_ONE_SHOT)
		else:
			_finish_step()
	elif _step_frames >= MAX_STEP_FRAMES:
		_fail("达到帧上限，目标动画 %s，当前动画 %s" % [target, _sink.current_state()])


func _save_capture() -> void:
	if _capture_inspector and (not _inspector_panel.visible or not _print_inspector_layout()):
		_fail("截图要求 Inspector 可见且不遮挡角色")
		return
	var filename: String = "inspector" if _capture_inspector else _sequence[_sequence_index]
	var path: String = "%s/%s.png" % [CAPTURE_DIRECTORY, filename]
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_fail("窗口未返回可保存的像素：%s" % path)
		return
	var error: Error = image.save_png(ProjectSettings.globalize_path(path))
	if error != OK:
		_fail("save_png 失败，路径 %s，错误码 %d" % [path, error])
		return
	print("VISUAL_CAPTURE saved=%s.png" % filename)
	_finish_step()


func _finish_step() -> void:
	print("VISUAL_SEQUENCE step=%s path=%s animation=%s frames=%d" %
		[_sequence[_sequence_index], _battle.active_path(), _sink.current_state(), _stable_frames])
	_sequence_index += 1
	_step_frames = 0
	_stable_frames = 0
	if _sequence_index == _sequence.size():
		set_process(false)
		get_tree().quit(0)
	else:
		set_process(true)


func _check(result: GmgfResult) -> bool:
	if not result.ok:
		_fail("%s：%s" % [result.code, result.message])
	return result.ok


func _fail(message: String) -> void:
	_inspector_model.record_error(&"visual_demo_failed")
	set_process(false)
	printerr("可见 Demo：", message)
	get_tree().quit(1)
