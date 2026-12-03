extends Control
## 装配可见演示的状态、原生动画和可选截图序列。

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

@onready var _facing: Node2D = $Stage/Facing
@onready var _hud: Label = $HUD
@onready var _tree: AnimationTree = $AnimationTree

var _battle: GmgfStateMachine = GmgfStateMachine.new()
var _reactions: GmgfStackMachine = GmgfStackMachine.new()
var _bridge: GmgfAnimationBridge
var _sink: GmgfAnimationTreeSink
var _published_state: StringName = &""
var _hit_remaining: float = 0.0
var _score: int = 0
var _input_action: StringName = &""
var _direction: int = 1
var _sequence: PackedStringArray
var _sequence_index: int = 0
var _step_frames: int = 0
var _stable_frames: int = 0
var _capture: bool = false


func _ready() -> void:
	_sink = GmgfAnimationTreeSink.new(_tree)
	_bridge = GmgfAnimationBridge.new(ANIMATION_MAPPING, _sink)
	if not _sink.is_ready() or _bridge.bind(self) != OK:
		_fail("无法绑定动画桥")
		return
	if _configure_states():
		advance_frame(0.0)
		if is_processing():
			_start_sequence(OS.get_cmdline_user_args())


func _exit_tree() -> void:
	if _bridge != null:
		_bridge.unbind()
	_reactions.stop()
	_battle.stop()


func _configure_states() -> bool:
	var rounds: GmgfStateMachine = GmgfStateMachine.new()
	var steps: GmgfStateMachine = GmgfStateMachine.new()
	var battle: GmgfState = GmgfState.new()
	var round_state: GmgfState = GmgfState.new()
	var configured: Array[GmgfResult] = [
		steps.add_state(&"active", GmgfState.new()),
		round_state.set_child_machine(steps, &"active"),
		rounds.add_state(&"round", round_state),
		battle.set_child_machine(rounds, &"round"),
		_battle.add_state(&"battle", battle),
		_battle.add_state(&"standby", GmgfState.new()),
		_battle.add_transition(GmgfTransition.create(&"battle", &"standby", &"toggle")),
		_battle.add_transition(GmgfTransition.create(&"standby", &"battle", &"toggle")),
		_reactions.add_state(&"active", GmgfState.new()),
		_reactions.add_state(&"move", GmgfState.new()),
		_reactions.add_state(&"hit", GmgfState.new()),
		_reactions.add_transition(GmgfTransition.create(&"active", &"move", &"move")),
		_reactions.add_transition(GmgfTransition.create(&"move", &"active", &"idle")),
	]
	for result: GmgfResult in configured:
		if not _check(result):
			return false
	return _check(_battle.start(&"battle")) and _check(_reactions.start(&"active"))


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
	if state_id != _published_state:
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
	_hud.text = "HFSM 路径  %s\n反应栈  %s\n分数  %d\n动画节点  %s" % [
		_battle.active_path(), stack_text, _score, _sink.current_state(),
	]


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
				_score += 1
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
		if _capture:
			set_process(false)
			RenderingServer.frame_post_draw.connect(_save_capture, CONNECT_ONE_SHOT)
		else:
			_finish_step()
	elif _step_frames >= MAX_STEP_FRAMES:
		_fail("达到帧上限，目标动画 %s，当前动画 %s" % [target, _sink.current_state()])


func _save_capture() -> void:
	var path: String = "%s/%s.png" % [CAPTURE_DIRECTORY, _sequence[_sequence_index]]
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_fail("窗口未返回可保存的像素：%s" % path)
		return
	var error: Error = image.save_png(ProjectSettings.globalize_path(path))
	if error != OK:
		_fail("save_png 失败，路径 %s，错误码 %d" % [path, error])
		return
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
	set_process(false)
	printerr("可见 Demo：", message)
	get_tree().quit(1)
