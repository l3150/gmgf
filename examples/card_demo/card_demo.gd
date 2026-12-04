extends Control

const Assembly = preload("assembly.gd")
const Content = preload("content.gd")
const Match = preload("match.gd")
const CAPTURE_PREFIX: String = "--capture="

@onready var _player: Label = %Player
@onready var _enemy: Label = %Enemy
@onready var _energy: Label = %Energy
@onready var _round: Label = %Round
@onready var _enemy_health: ProgressBar = %EnemyHealth
@onready var _hand: HFlowContainer = %Hand
@onready var _end_turn: Button = %EndTurn
@onready var _restart: Button = %Restart
@onready var _result: Label = %Result
@onready var _error: Label = %Error
@onready var _battle_log: Label = %BattleLog

var _match: Match
var _rules: Dictionary
var _capture_requested: bool


func _ready() -> void:
	var capture_dir: String
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(CAPTURE_PREFIX):
			_capture_requested = true
			capture_dir = argument.trim_prefix(CAPTURE_PREFIX)
	var content: Content = Content.new()
	if content.read() != OK:
		_show_error(content.diagnostic)
		return
	_rules = content.rules
	var host: GmgfModuleHost = Assembly.create_host()
	_match = Match.new(host)
	if _match.setup(host.start(), int(_rules.seed)) != OK:
		_show_error(_match.diagnostic)
		return
	_end_turn.pressed.connect(_on_end_turn)
	_restart.pressed.connect(_on_restart)
	_refresh()
	if _capture_requested:
		_capture.call_deferred(capture_dir)


func _exit_tree() -> void:
	if _match != null:
		for diagnostic: GmgfDiagnostic in _match.close():
			push_error(diagnostic.message)


func _refresh() -> void:
	var state: Dictionary = _match.status()
	_player.text = "%s %d/%d" % [_match.unit_name(Match.PLAYER), state.player_hp, state.player_max]
	_energy.text = "能量 %d/%d" % [state.energy, state.energy_max]
	_round.text = "第 %d 回合" % state.round
	_enemy.text = "%s %d/%d" % [_match.unit_name(Match.ENEMY), state.enemy_hp, state.enemy_max]
	_enemy_health.max_value = state.enemy_max
	_enemy_health.value = state.enemy_hp
	for previous: Node in _hand.get_children():
		_hand.remove_child(previous)
		previous.queue_free()
	for card: Dictionary in state.hand:
		var button: Button = Button.new()
		button.text = "%s  %d 能量\n%s" % [card.name, card.cost, _effect_label(card)]
		button.disabled = not card.playable
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_card.bind(card.id))
		_hand.add_child(button)

	_end_turn.visible = state.phase != Match.FINISHED
	_end_turn.disabled = state.phase != Match.PLAYER_TURN
	var outcome: StringName = _match.outcome()
	_restart.visible = outcome != &""
	_result.text = {&"win": "胜利", &"lose": "失败"}.get(outcome, "")
	_battle_log.text = "\n".join(_match.log_lines().slice(-int(_rules.visible_log_lines)))


static func _effect_label(card: Dictionary) -> String:
	match card.effect:
		Content.DAMAGE:
			return "造成 %d 点伤害" % card.amount
		Content.HEAL:
			return "恢复 %d 点生命" % card.amount
		Content.DRAW:
			return "抽 %d 张牌" % card.amount
	return ""


func _on_card(id: StringName) -> void:
	var result: Dictionary = _match.play_card(id)
	_refresh()
	if not result.ok:
		_show_error(result.message)


func _on_end_turn() -> void:
	var result: Dictionary = _match.end_player_turn()
	_refresh()
	if not result.ok:
		_show_error(result.message)


func _on_restart() -> void:
	if _match.restart() != OK:
		_show_error(_match.diagnostic)
		return
	_error.hide()
	_refresh()


func _show_error(message: String) -> void:
	_error.text = message
	_error.show()
	_end_turn.disabled = true
	for button: Button in _hand.get_children():
		button.disabled = true
	if _capture_requested:
		push_error(message)
		get_tree().quit(1)


func _capture(directory: String) -> void:
	if DisplayServer.get_name() == "headless" or not directory.is_absolute_path():
		_show_error("截图需要图形窗口和绝对目录")
		return
	var error: Error = DirAccess.make_dir_recursive_absolute(directory)
	if error != OK:
		_show_error("无法创建截图目录：" + error_string(error))
		return
	await _wait_for_render()
	var opening: Dictionary = _match.status()
	if not _save_frame(directory, "demo_start.png"):
		return

	var mid_saved: bool = false
	var grey_click_checked: bool = false
	var actions: int = 0
	while _match.outcome() == &"" and _match.status().round <= int(_rules.capture_round_limit):
		var state: Dictionary = _match.status()
		if not mid_saved and state.round == int(_rules.capture_mid_round):
			mid_saved = _save_frame(directory, "demo_mid.png")
			if not mid_saved:
				return
		var best: int = -1
		for index: int in range(state.hand.size()):
			var card: Dictionary = state.hand[index]
			var button: Button = _hand.get_child(index) as Button
			if not card.playable and not grey_click_checked:
				_click(button)
				grey_click_checked = button.disabled and _match.status() == state
			if card.playable and card.effect == Content.DAMAGE:
				if best < 0 or card.amount > state.hand[best].amount:
					best = index
		if best < 0:
			_click(_end_turn)
		else:
			_click(_hand.get_child(best) as Button)
			actions += 1
		await _wait_for_render()
		if _error.visible:
			return
		if _match.status() == state:
			_show_error("截图驱动的点击未推进对局")
			return

	if not mid_saved or not grey_click_checked or _match.outcome() == &"" or not _restart.visible:
		_show_error("截图驱动未观察到中局、置灰出牌与结算")
		return
	if not _save_frame(directory, "demo_end.png"):
		return
	var outcome: StringName = _match.outcome()
	_click(_restart)
	await _wait_for_render()
	if _match.status() != opening or _restart.visible:
		_show_error("再来一局未恢复开局")
		return
	print("F050-WINDOW-mouse played=%d disabled_click_unchanged=%s outcome=%s restart_equal=%s"
		% [actions, grey_click_checked, outcome, _match.status() == opening])
	get_tree().quit()


func _click(button: Button) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.position = button.get_global_rect().get_center()
	event.global_position = event.position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	get_viewport().push_input(event, true)
	var released: InputEventMouseButton = event.duplicate() as InputEventMouseButton
	released.pressed = false
	get_viewport().push_input(released, true)


func _wait_for_render() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _save_frame(directory: String, filename: String) -> bool:
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_show_error("窗口没有可保存的画面")
		return false
	var path: String = directory.path_join(filename)
	var error: Error = image.save_png(path)
	if error != OK:
		_show_error("保存截图失败：" + error_string(error))
		return false
	print("F050-WINDOW-capture file=%s size=%s round=%d outcome=%s"
		% [path, image.get_size(), _match.status().round, _match.outcome()])
	return true
