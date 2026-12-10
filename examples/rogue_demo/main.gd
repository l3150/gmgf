extends Control
## Roguelike Demo 的交互层与自检入口。
## 交互：路线 → 战斗 → 奖励 → 成长 → 结算 → 结束 六屏。
## 自检：`--verify` 跑 A1～A10；`--capture=<dir>` 逐屏截图。

const Run = preload("res://examples/rogue_demo/run.gd")
const DEFAULT_SHOTS: String = "res://docs/evidence/roguedemo"
const SHOT_ROUTE: String = "01-route.png"
const SHOT_BATTLE: String = "02-battle.png"
const SHOT_REWARD: String = "03-reward.png"
const SHOT_GROWTH: String = "04-growth.png"
const SHOT_SETTLE: String = "05-settle.png"
const SHOT_END: String = "06-end.png"
const SHOTS: Array[String] = [SHOT_ROUTE, SHOT_BATTLE, SHOT_REWARD, SHOT_GROWTH, SHOT_SETTLE, SHOT_END]
const FONT_TITLE: int = 30
const FONT_SUB: int = 15
const FONT_BODY: int = 16
const FONT_SMALL: int = 12


class ErrorLogger extends Logger:
	var count: int = 0
	var joy_button: int = 0
	var _mutex: Mutex = Mutex.new()

	func _log_error(
		_function: String, _file: String, _line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type != Logger.ERROR_TYPE_SCRIPT and error_type != Logger.ERROR_TYPE_ERROR:
			return
		_mutex.lock()
		count += 1
		# 宿主虚拟手柄（ToDesk/spacedesk 之类）会让 Godot 摇杆层报 JoyButton 越界，
		# 与 Demo 代码无关；单列计数，避免这类环境噪声掩盖真正的脚本错误。
		if code.contains("JoyButton") or rationale.contains("JoyButton"):
			joy_button += 1
		_mutex.unlock()

	## 非环境性的脚本/引擎错误条数。
	func script_errors() -> int:
		return count - joy_button


var _run
var _seed: int = 931
var _verify: bool = false
var _shots: String = ""
var _capture: String = ""
var _errors: ErrorLogger
var _title: Label
var _sub: Label
var _body: VBoxContainer
var _footer: Label
var _failures: PackedStringArray = []
var _checks: int = 0


func _ready() -> void:
	_seed = _integer_argument("--seed=", 931)
	_verify = _flag("--verify")
	_shots = _text_argument("--shots=", DEFAULT_SHOTS)
	_capture = _text_argument("--capture=", "")
	var rules: GmgfResult = GmgfDataLoader.new().load_json("res://examples/rogue_demo/data/rules.json")
	if rules.ok and rules.value is Dictionary:
		_seed = _integer_argument("--seed=", int(rules.value.seed))
	_errors = ErrorLogger.new()
	OS.add_logger(_errors)
	if _verify:
		await _verify_run()
		return
	_build_chrome()
	_run = Run.new()
	var error: Error = _run.start(_seed)
	if error != OK:
		_show_failure(_run.diagnostic)
		return
	_show_route()
	if not _capture.is_empty():
		await _capture_flow()


# ---------------------------------------------------------------- 验证入口

func _verify_run() -> void:
	print("[demo] verify start seed=%d shots=%s" % [_seed, "yes" if not _shots.is_empty() else "no"])
	var first: Dictionary = _verify_full_run(_seed)
	_verify_second_run(first)
	_verify_defeat_run()
	_verify_shots()
	# 合同 A10 原文要求「ErrorLogger 计数为 0」，故自检路径按原始计数严格断言；
	# 环境噪声分类（joy_button）只用于窗口/截图路径的可观测性，不参与 A10 判定。
	_expect("A10", _errors.count == 0,
		"headless 自检路径引擎/脚本错误 %d 条（环境性 joy_button %d 条仅作参考）" % [
			_errors.count, _errors.joy_button])
	print("[demo] SUMMARY checks=%d fail=%d" % [_checks, _failures.size()])
	for failure: String in _failures:
		print("[demo] FAIL %s" % failure)
	OS.remove_logger(_errors)
	print("[demo] OK" if _failures.is_empty() else "[demo] FAILED")
	get_tree().quit(0 if _failures.is_empty() else 1)


## 跑完一整局（三次战斗 → 三次奖励 → 结算），返回路线与奖励序列供第二次对比。
func _verify_full_run(seed: int) -> Dictionary:
	var run = Run.new()
	var error: Error = run.start(seed)
	_expect("A1.start", error == OK, "start=%d diagnostic=%s" % [error, run.diagnostic])
	if error != OK:
		return {}
	var order: PackedStringArray = run.started_modules()
	var four: Dictionary[StringName, String] = {
		GmgfRandomModule.SERVICE_NAME: "service.random",
		GmgfTimeModule.SERVICE_NAME: "service.time",
		GmgfCardKitModule.SERVICE_NAME: "kit.cardkit",
		GmgfRoguelikeKitModule.SERVICE_NAME: "kit.roguelikekit",
	}
	var missing: PackedStringArray = []
	for service: StringName in four:
		if not run.has_service(service):
			missing.append(four[service])
	_expect("A1.services", missing.is_empty(), "missing=%s（实际顺序 %s）" % [
		", ".join(missing), ", ".join(order)])
	var random_at: int = order.find(GmgfRandomModule.MODULE_ID)
	var time_at: int = order.find(GmgfTimeModule.MODULE_ID)
	var cardkit_at: int = order.find(GmgfCardKitModule.MODULE_ID)
	var rogue_at: int = order.find(GmgfRoguelikeKitModule.MODULE_ID)
	_expect("A1.order", random_at >= 0 and time_at > random_at and cardkit_at > time_at \
		and rogue_at > time_at, "顺序 random=%d time=%d cardkit=%d roguelike=%d" % [
			random_at, time_at, cardkit_at, rogue_at])
	var route: Array[StringName] = run.route
	var unique: Dictionary = {}
	for room_id: StringName in route:
		unique[room_id] = true
	_expect("A2.route", route.size() == 3 and unique.size() == 3, "路线 %s" % run.route_names())
	var first_room_ok: bool = route.size() == 3 and run.current_room_id() == route[0]
	_expect("A2.current", first_room_ok, "当前房间 %s" % String(run.current_room_id()))
	var first_status: Dictionary = run.status()
	_expect("A2.phase", first_status.phase == Run.Phase.ROUTE, "初始阶段 %s" % first_status.phase_name)

	var rewards: Array[String] = []
	var growth_seen: Array[int] = []
	var rooms_seen: int = 0
	while rooms_seen < 3:
		error = run.begin_battle()
		_expect("A1.battle%d" % (rooms_seen + 1), error == OK, "begin_battle=%d diagnostic=%s" % [error, run.diagnostic])
		if error != OK:
			break
		var battle: Dictionary = run.status()
		_expect("A1.hand%d" % (rooms_seen + 1),
			battle.hand.size() == 3 and battle.energy == battle.energy_max,
			"手牌 %d、能量 %d/%d" % [battle.hand.size(), battle.energy, battle.energy_max])
		var hp_before: int = battle.enemy_hp
		var pick: StringName = run.suggest_card()
		var played: Dictionary = run.play_card(pick)
		_expect("A1.play%d" % (rooms_seen + 1), played.ok,
			"play=%s %s" % [played.get("reason", &"ok"), played.get("message", "")])
		var after: Dictionary = run.status()
		_expect("A1.cost%d" % (rooms_seen + 1), after.energy < battle.energy,
			"能量 %d → %d" % [battle.energy, after.energy])
		var turned: Dictionary = run.end_turn()
		_expect("A1.turn%d" % (rooms_seen + 1), turned.ok and run.status().round >= 2,
			"回合推进到 %d：%s" % [run.status().round, turned.get("message", "")])
		var auto: Dictionary = run.auto_battle()
		var outcome: Dictionary = run.status()
		_expect("A3.battle%d" % (rooms_seen + 1), auto.ok and outcome.outcome == Run.End.WIN,
			"战斗结果 %s（敌方生命 %d → %d）" % [outcome.ending, hp_before, outcome.enemy_hp])
		if outcome.outcome != Run.End.WIN:
			break
		_expect("A3.state%d" % (rooms_seen + 1), run.kit_state() == "IN_ROOM",
			"胜利后 Kitty 状态 %s（complete_room 之前）" % run.kit_state())
		var completed: Dictionary = run.complete_room()
		_expect("A3.choosing%d" % (rooms_seen + 1), run.kit_state() == "CHOOSING_REWARD",
			"complete_room 后状态 %s" % run.kit_state())
		_expect("A4.offers%d" % (rooms_seen + 1), completed.ok and run.offers.size() == 3,
			"奖励候选 %d 项" % run.offers.size())
		_expect("A4.match%d" % (rooms_seen + 1), _offers_match(run, run.current_room_id()),
			"候选全部命中 rooms.json：%s" % str(run.offers))
		var chosen: Dictionary = run.choose_reward(0)
		_expect("A5.growth%d" % (rooms_seen + 1), chosen.ok and int(chosen.get("growth", 0)) > 0,
			"成长 %s" % str(chosen.get("growth", -1)))
		growth_seen.append(int(run.growth()))
		var reward: Dictionary = chosen.get("reward", {})
		rewards.append("%s:%s" % [reward.get("item_id", "?"), reward.get("quantity", 0)])
		rooms_seen += 1
	_expect("A5.done", rooms_seen == 3, "完成房间 %d / 3" % rooms_seen)
	var monotonic: bool = true
	for index: int in range(1, growth_seen.size()):
		if growth_seen[index] < growth_seen[index - 1]:
			monotonic = false
	_expect("A5.monotonic", monotonic, "成长序列 %s" % str(growth_seen))
	var expected_growth: int = 0
	for item_id: StringName in run.inventory:
		expected_growth += int(run.inventory[item_id]) * int(run.rules.growth_per_item.get(String(item_id), 0))
	_expect("A5.sum", expected_growth == int(run.growth()),
		"成长终值 %d == Σ(数量×rules) %d" % [int(run.growth()), expected_growth])
	var before_balance: int = run.wallet_balance()
	var settle_error: Error = run.advance()
	var settled: Dictionary = run.status()
	_expect("A6.settle", settle_error == OK and settled.phase == Run.Phase.SETTLE,
		"结算阶段 %s：%s" % [settled.phase_name, run.diagnostic])
	_expect("A6.balance", settled.balance_after == before_balance + settled.settle_amount \
		and settled.settle_amount > 0, "余额 %d → %d（结算 %d）" % [
			before_balance, settled.balance_after, settled.settle_amount])
	var before_again: int = run.wallet_balance()
	var again: GmgfResult = run.settle()
	_expect("A6.double", not again.ok and run.wallet_balance() == before_again,
		"重复结算被拒（%s），余额保持 %d" % [again.message, before_again])
	run.close_run(true)
	var summary: String = run.end_summary()
	_expect("A9.summary", summary.contains("胜利") and summary.contains("余额"),
		"结束屏文本：%s" % summary)
	var lines: PackedStringArray = run.log_lines()
	_expect("A9.log", lines.size() > 0 and String(lines[lines.size() - 1]).contains("结束"),
		"日志 %d 行，末行：%s" % [lines.size(), lines[lines.size() - 1] if lines.size() > 0 else ""])
	var diagnostics: Array[GmgfDiagnostic] = run.close()
	_expect("A1.stop", diagnostics.is_empty(), "停止诊断 %d 条" % diagnostics.size())
	return {
		"route": route.duplicate(), "rewards": rewards, "growth": growth_seen.duplicate(),
		"balance": settled.balance_after, "summary": summary,
	}


func _verify_second_run(first: Dictionary) -> void:
	if first.is_empty():
		_expect("A7.same_seed", false, "首局未完成，无法对比")
		return
	var run = Run.new()
	var error: Error = run.start(_seed)
	if error != OK:
		_expect("A7.same_seed", false, "rerun start=%d %s" % [error, run.diagnostic])
		return
	var rewards: Array[String] = []
	var rooms: int = 0
	while rooms < 3:
		if run.begin_battle() != OK:
			break
		run.auto_battle()
		if run.complete_room().is_empty():
			break
		var chosen: Dictionary = run.choose_reward(0)
		var reward: Dictionary = chosen.get("reward", {})
		rewards.append("%s:%s" % [reward.get("item_id", "?"), reward.get("quantity", 0)])
		rooms += 1
	run.advance()
	var settled: Dictionary = run.status()
	run.close_run(true)
	_expect("A7.same_seed", run.route == first.route and rewards == first.rewards \
		and settled.balance_after == first.balance,
		"路线 %s / 奖励 %s / 余额 %d（首局 %s / %s / %d）" % [
			str(run.route), str(rewards), settled.balance_after,
			str(first.route), str(first.rewards), int(first.get("balance", -1))])
	run.close()


## 失败支线：玩家只结束回合，必定被击败；钱包必须不变且不能结算。
func _verify_defeat_run() -> void:
	var run = Run.new()
	var error: Error = run.start(_seed + 7)
	_expect("A3.start", error == OK, "失败支线启动：%s" % run.diagnostic)
	if error != OK:
		return
	var before: int = run.wallet_balance()
	run.begin_battle()
	var rounds: int = 0
	while run.status().outcome == Run.End.NONE and rounds < int(run.rules.max_rounds) + 2:
		rounds += 1
		var turned: Dictionary = run.end_turn()
		if not turned.ok and turned.reason != &"step_limit":
			break
	var final_status: Dictionary = run.status()
	_expect("A3.defeat", final_status.outcome == Run.End.LOSE and final_status.player_hp <= 0,
		"结果 %s，玩家生命 %d（%d 回合）" % [final_status.ending, final_status.player_hp, rounds])
	_expect("A3.wallet", run.wallet_balance() == before and run.settle().ok == false,
		"余额 %d → %d，结算被拒" % [before, run.wallet_balance()])
	_expect("A3.no_settle", run.status().settle_amount == 0, "结算额 %d" % run.status().settle_amount)
	run.close()


func _verify_shots() -> void:
	if _shots.is_empty():
		_expect("A8.shots", false, "六张截图缺失或为空（目录 %s）" % _shots)
		return
	var directory: String = _shots if _shots.begins_with("res://") else ProjectSettings.globalize_path(_shots)
	var missing: PackedStringArray = []
	for name: String in SHOTS:
		var path: String = directory.path_join(name)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			missing.append(name)
			continue
		var size: int = file.get_length()
		file.close()
		if size <= 0:
			missing.append(name)
	_expect("A8.shots", missing.is_empty(), "missing=%s（目录 %s）" % [
		", ".join(missing), directory])


func _offers_match(run, room_id: StringName) -> bool:
	var room: Dictionary = run.rooms.get(room_id, {})
	if room.is_empty():
		return false
	var visible: Array[Dictionary] = []
	for offer: Dictionary in run.offers:
		visible.append(offer)
	if visible.size() != 3:
		return false
	# 候选必须逐个出现在 rooms.json 的条目里（抽取结果不带 guaranteed 字段）。
	for offer: Dictionary in visible:
		var known: bool = false
		for entry: Dictionary in room.loot:
			if String(offer.item_id) == String(entry.item_id) and int(offer.quantity) == int(entry.quantity):
				known = true
		if not known:
			return false
	# 必得项必须一个不缺。
	for entry: Dictionary in room.loot:
		if not bool(entry.guaranteed):
			continue
		var found: bool = false
		for offer: Dictionary in visible:
			if String(offer.item_id) == String(entry.item_id) and int(offer.quantity) == int(entry.quantity):
				found = true
		if not found:
			return false
	return true


# ---------------------------------------------------------------- 交互界面

func _build_chrome() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background: ColorRect = ColorRect.new()
	background.color = Color("0d1117")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	_title = _label("灰烬回廊 · Roguelike 卡牌", FONT_TITLE, Color("e6edf3"))
	column.add_child(_title)
	_sub = _label("", FONT_SUB, Color("8b949e"))
	column.add_child(_sub)
	column.add_child(HSeparator.new())
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_body)
	_footer = _label("", FONT_SMALL, Color("6e7681"))
	column.add_child(_footer)


func _label(text: String, size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _button(text: String, callback: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", FONT_BODY)
	button.add_theme_color_override("font_color", Color("e6edf3"))
	button.add_theme_color_override("font_hover_color", Color("ffffff"))
	button.add_theme_color_override("font_disabled_color", Color("565f6b"))
	button.add_theme_stylebox_override("normal", _panel(Color("161b22"), Color("30363d")))
	button.add_theme_stylebox_override("hover", _panel(Color("1f2937"), Color("58a6ff")))
	button.add_theme_stylebox_override("pressed", _panel(Color("22303f"), Color("58a6ff")))
	button.add_theme_stylebox_override("disabled", _panel(Color("11161d"), Color("21262d")))
	button.custom_minimum_size = Vector2(0, 44)
	button.pressed.connect(callback)
	return button


## 一条带标签的血条/进度条：左侧名字，右侧 当前/上限。
func _bar(title: String, value: int, maximum: int, color: Color) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label: Label = _label(title, FONT_SMALL, Color("c9d1d9"))
	name_label.custom_minimum_size = Vector2(120, 0)
	row.add_child(name_label)
	var bar: ProgressBar = ProgressBar.new()
	bar.max_value = maxi(maximum, 1)
	bar.value = clampi(value, 0, bar.max_value)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	var back: StyleBoxFlat = StyleBoxFlat.new()
	back.bg_color = Color("21262d")
	back.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", back)
	row.add_child(bar)
	var value_label: Label = _label("%d / %d" % [value, maximum], FONT_SMALL, Color("c9d1d9"))
	value_label.custom_minimum_size = Vector2(80, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row


func _panel(fill: Color, border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 18
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style


func _clear() -> void:
	for child: Node in _body.get_children():
		_body.remove_child(child)
		child.queue_free()


func _show_failure(message: String) -> void:
	_clear()
	_sub.text = "装配失败"
	_body.add_child(_label(message, FONT_BODY, Color("f85149")))


func _show_route() -> void:
	_clear()
	var status: Dictionary = _run.status()
	_title.text = "灰烬回廊 · 路线选择"
	_sub.text = "种子 %d · 起点余额 %d %s · 顺序已由 roguelikekit 洗定" % [
		status.seed, status.balance, _run.currency_name()]
	for index: int in range(_run.route.size()):
		var room_id: StringName = _run.route[index]
		var room: Dictionary = _run.rooms[room_id]
		var enemy: Dictionary = _run.enemies[StringName(room.enemy)]
		var text: String = "%d. %s　守卫：%s（生命 %d）" % [
			index + 1, room.name, enemy.name, int(enemy.max_health)]
		_body.add_child(_button(text, _on_route_pressed))
	_footer.text = "共 %d 间房；进房即开战，胜负由宿主判定，Kit 只认房间完成。" % _run.route.size()


func _on_route_pressed() -> void:
	var error: Error = _run.begin_battle()
	if error != OK:
		_show_failure(_run.diagnostic)
		return
	_show_battle()


func _show_battle() -> void:
	_clear()
	var status: Dictionary = _run.status()
	var room_name: String = status.room_name
	_title.text = "第 %d / %d 间 · %s" % [int(status.room_index) + 1, int(status.room_total), room_name]
	_sub.text = "%s　生命 %d / %d　　敌人 %s　生命 %d / %d　　回合 %d　　能量 %d / %d" % [
		_run.rules.player.name, status.player_hp, status.player_max,
		status.enemy_name, status.enemy_hp, status.enemy_max,
		status.round, status.energy, status.energy_max]
	_body.add_child(_bar("旅人", int(status.player_hp), int(status.player_max), Color("3fb950")))
	_body.add_child(_bar(str(status.enemy_name), int(status.enemy_hp), int(status.enemy_max), Color("f85149")))
	for card: Dictionary in status.hand:
		var text: String = "%s　[%d 能量]　%s %d" % [
			card.name, int(card.cost), _effect_name(card.effect), int(card.amount)]
		var button: Button = _button(text, _on_card_pressed.bind(card.id))
		button.disabled = not bool(card.playable)
		_body.add_child(button)
	if status.outcome != Run.End.NONE:
		_body.add_child(_button("进入结算", _after_battle))
	else:
		_body.add_child(_button("结束回合（敌方行动）", _on_end_turn))
	_footer.text = "手牌上限 3；牌组 = deck × deck_repeat（宿主不提供洗回弃牌堆接口）。日志：\n%s" % "\n".join(_tail_logs())


func _on_card_pressed(card_id: StringName) -> void:
	var played: Dictionary = _run.play_card(card_id)
	if not played.ok:
		_footer.text = played.get("message", "出牌失败")
		return
	_show_battle()


func _on_end_turn() -> void:
	var turned: Dictionary = _run.end_turn()
	if not turned.ok:
		_footer.text = turned.get("message", "结束回合失败")
		return
	_show_battle()


func _after_battle() -> void:
	if _run.status().outcome == Run.End.LOSE:
		_show_end()
		return
	var completed: Dictionary = _run.complete_room()
	if not completed.ok:
		_show_failure(completed.get("message", "房间结算失败"))
		return
	_show_reward()


func _show_reward() -> void:
	_clear()
	var status: Dictionary = _run.status()
	_title.text = "房间奖励 · %s" % status.room_name
	_sub.text = "成长 %d 点；三选一，选定即推进" % status.growth
	var index: int = 0
	for offer: Dictionary in status.offers:
		var text: String = "%d. %s ×%d%s" % [
			index + 1, _item_name(String(offer.item_id)), int(offer.quantity),
			"（必得）" if _is_guaranteed(status.room_id, offer) else "（随机）"]
		_body.add_child(_button(text, _on_reward_pressed.bind(index)))
		index += 1
	_footer.text = "奖励内容来自 rooms.json，抽取由 roguelikekit 用共享随机服务完成。"


func _on_reward_pressed(index: int) -> void:
	var chosen: Dictionary = _run.choose_reward(index)
	if not chosen.ok:
		_footer.text = chosen.get("message", "选择奖励失败")
		return
	_show_growth()


func _show_growth() -> void:
	_clear()
	var status: Dictionary = _run.status()
	_title.text = "局内成长"
	_sub.text = "成长 %d 点 · 已完成 %d / %d 间" % [
		status.growth, int(status.room_index), int(status.room_total)]
	_body.add_child(_bar("进度", int(status.room_index), int(status.room_total), Color("58a6ff")))
	for item_id: StringName in status.inventory:
		_body.add_child(_label("· %s ×%d" % [_item_name(String(item_id)), int(status.inventory[item_id])],
			FONT_BODY, Color("c9d1d9")))
	_body.add_child(HSeparator.new())
	_body.add_child(_label("下一站：%s" % (
		"结算钱包" if int(status.room_index) >= int(status.room_total) else "继续深入"),
		FONT_BODY, Color("58a6ff")))
	_body.add_child(_button("继续", _on_growth_pressed))
	_footer.text = "成长点只在本局累计，结算时按 growth_per_resource 折算成金币。"


func _on_growth_pressed() -> void:
	var error: Error = _run.advance()
	if error != OK:
		_show_failure(_run.diagnostic)
		return
	if _run.status().phase == Run.Phase.SETTLE:
		_show_settle()
	else:
		_show_battle()


func _show_settle() -> void:
	_clear()
	var status: Dictionary = _run.status()
	_title.text = "钱包结算"
	_sub.text = "结算前 %d %s → 结算后 %d %s（+%d）" % [
		status.balance_before, _run.currency_name(), status.balance_after, _run.currency_name(),
		int(status.settle_amount)]
	_body.add_child(_label("本局成长 %d 点，折算 %d %s" % [
		status.growth, int(status.settle_amount), _run.currency_name()], FONT_BODY, Color("3fb950")))
	_body.add_child(_label("钱包由宿主持有，roguelikekit 只发起一次入账。", FONT_SMALL, Color("8b949e")))
	_body.add_child(_button("结束本局", _on_settle_pressed))
	_footer.text = "重复结算会被 Kit 状态机拒绝，余额不会被改动两次。"


func _on_settle_pressed() -> void:
	_run.close_run(true)
	_show_end()


func _show_end() -> void:
	_clear()
	var status: Dictionary = _run.status()
	_title.text = "本局结束 · %s" % status.ending
	_sub.text = _run.end_summary()
	_body.add_child(_label("路线：%s" % status.route, FONT_BODY, Color("c9d1d9")))
	_body.add_child(_label("最终余额：%d %s" % [int(status.balance), _run.currency_name()],
		FONT_BODY, Color("58a6ff")))
	for line: String in _tail_logs(6):
		_body.add_child(_label(line, FONT_SMALL, Color("8b949e")))
	_body.add_child(_button("再来一局", _on_restart))
	_footer.text = "本局结果已写进日志；失败支线不结算钱包。"


func _on_restart() -> void:
	_run.close()
	_run = Run.new()
	if _run.start(_seed) != OK:
		_show_failure(_run.diagnostic)
		return
	_show_route()


func _tail_logs(count: int = 4) -> Array[String]:
	var lines: PackedStringArray = _run.log_lines()
	var tail: Array[String] = []
	for index: int in range(maxi(lines.size() - count, 0), lines.size()):
		tail.append(lines[index])
	return tail


## 抽取结果不带 guaranteed 字段，按 rooms.json 的原始条目反查展示标签。
func _is_guaranteed(room_id: StringName, offer: Dictionary) -> bool:
	var room: Dictionary = _run.rooms.get(room_id, {})
	for entry: Dictionary in room.get("loot", []):
		if String(entry.item_id) == String(offer.item_id) and int(entry.quantity) == int(offer.quantity):
			return bool(entry.guaranteed)
	return false


func _effect_name(effect: StringName) -> String:
	match effect:
		Run.DAMAGE:
			return "伤害"
		Run.HEAL:
			return "治疗"
		Run.DRAW:
			return "抽牌"
	return String(effect)


func _item_name(item_id: String) -> String:
	match item_id:
		"shard":
			return "碎片"
		"relic":
			return "遗物"
	return item_id


# ---------------------------------------------------------------- 截图流程

func _capture_flow() -> void:
	var directory: String = _capture
	if not directory.begins_with("res://") and not directory.is_absolute_path():
		directory = "res://" + directory
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	await _shot(directory, SHOT_ROUTE)
	var error: Error = _run.begin_battle()
	if error != OK:
		_show_failure(_run.diagnostic)
		return
	_show_battle()
	await _shot(directory, SHOT_BATTLE)
	_run.auto_battle()
	var completed: Dictionary = _run.complete_room()
	if not completed.ok:
		_show_failure(completed.get("message", "房间结算失败"))
		return
	_show_reward()
	await _shot(directory, SHOT_REWARD)
	_run.choose_reward(0)
	_show_growth()
	await _shot(directory, SHOT_GROWTH)
	var guard: int = 0
	while guard < 12:
		guard += 1
		if _run.status().phase == Run.Phase.SETTLE:
			break
		if _run.advance() != OK:
			_show_failure(_run.diagnostic)
			return
		var status: Dictionary = _run.status()
		if status.phase == Run.Phase.SETTLE:
			break
		if status.phase == Run.Phase.BATTLE:
			_run.auto_battle()
			if _run.complete_room().is_empty():
				_show_failure("房间结算失败")
				return
			_run.choose_reward(0)
	_show_settle()
	await _shot(directory, SHOT_SETTLE)
	_run.close_run(true)
	_show_end()
	await _shot(directory, SHOT_END)
	print("[demo] capture done -> %s" % ProjectSettings.globalize_path(directory))
	print("[demo] capture engine_errors total=%d script=%d env_joy_button=%d" % [
		_errors.count, _errors.script_errors(), _errors.joy_button])
	get_tree().quit(0)


func _shot(directory: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(directory.path_join(name))
	var error: Error = image.save_png(path)
	print("[demo] shot %s %s" % [name, "ok" if error == OK else error_string(error)])


# ---------------------------------------------------------------- 参数

func _flag(name: String) -> bool:
	return OS.get_cmdline_user_args().has(name) or OS.get_cmdline_args().has(name)


func _text_argument(prefix: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length())
	return fallback


func _integer_argument(prefix: String, fallback: int) -> int:
	var text: String = _text_argument(prefix, "")
	return int(text) if text.is_valid_int() else fallback


func _expect(id: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures.append("%s → %s" % [id, detail])
	print("[demo] %s %s %s" % [id, "PASS" if ok else "FAIL", detail])
