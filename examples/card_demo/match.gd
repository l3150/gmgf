extends RefCounted
## Synchronous demo rules. The host owns the components and services.

const Assembly = preload("assembly.gd")
const Content = preload("content.gd")
const PLAYER: StringName = Content.PLAYER
const ENEMY: StringName = Content.ENEMY
const PLAYER_TURN: StringName = &"player_turn"
const ENEMY_TURN: StringName = &"enemy_turn"
const FINISHED: StringName = &"finished"
const ENERGY: StringName = &"energy"

var diagnostic: String

var _host: GmgfModuleHost
var _seed: int
var _content: Content
var _kit: GmgfCardKit
var _health: Assembly.HealthModule
var _attributes: Assembly.AttributeModule
var _time: GmgfTimeService
var _log: PackedStringArray = []
var _ready: bool = false


func _init(host: GmgfModuleHost) -> void:
	_host = host


func setup(host_start_result: GmgfStartResult, seed: int) -> Error:
	if _ready:
		return ERR_ALREADY_IN_USE
	if host_start_result == null or not host_start_result.ok or host_start_result.entry == null:
		return _setup_failed(ERR_UNCONFIGURED, Assembly.startup_diagnostic(host_start_result))
	var entry: GmgfStartResult.Entry = host_start_result.entry
	_kit = entry.get_service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit
	_health = entry.get_service(Assembly.HEALTH) as Assembly.HealthModule
	_time = entry.get_service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	_attributes = entry.get_service(Assembly.ATTRIBUTES) as Assembly.AttributeModule
	var random: GmgfRandomService = entry.get_service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	if _kit == null or _health == null or _time == null or _attributes == null or random == null:
		return _setup_failed(ERR_UNCONFIGURED, "缺少 CardKit、生命、属性、随机或时间服务")

	_content = Content.new()
	var error: Error = _content.read()
	if error != OK:
		return _setup_failed(error, _content.diagnostic)
	_seed = seed
	random.seed_with(seed)
	error = _kit.start([PLAYER, ENEMY], _build_decks())
	if error != OK:
		return _setup_failed(error, "启动 CardKit")
	for id: StringName in [PLAYER, ENEMY]:
		var unit: Dictionary = _content.units[id]
		error = _attributes.create_unit(id, {Assembly.MAX_HEALTH: unit.max_health,
			Assembly.ENERGY_PER_TURN: unit.energy_per_turn})
		if error == OK:
			error = _health.set_unit_health(id, _attributes.unit(id).get_value(Assembly.MAX_HEALTH))
		if error == OK:
			error = _kit.shuffle_deck(id)
		if error == OK:
			error = _reset_energy(id)
		if error != OK:
			return _setup_failed(error, "初始化 " + String(id))
		_draw_into_hand(id, int(_content.rules.hand_limit))
	_ready = true
	diagnostic = ""
	_append_log("第 %d 回合：%s与%s各抽 %d / %d 张牌" % [
		_kit.round_number(), unit_name(PLAYER), unit_name(ENEMY),
		_kit.hand_cards(PLAYER).size(), _kit.hand_cards(ENEMY).size(),
	])
	return OK


func play_card(card_id: StringName) -> Dictionary:
	if not _ready:
		return _rejected(&"unavailable", "对局尚未启动")
	if outcome() != &"":
		return _rejected(&"finished", "对局已结束")
	if _kit.current_participant() != PLAYER:
		return _rejected(&"not_player_turn", "当前是敌方回合")
	return _play(PLAYER, card_id)


func end_player_turn() -> Dictionary:
	var phase: StringName = _phase()
	if phase != PLAYER_TURN:
		return _rejected(phase, "当前无法结束玩家回合")
	var events: Array[Dictionary] = []
	var openings: Array[Dictionary] = []
	var error: Error = _kit.end_turn()
	if error == OK:
		error = _reset_energy(ENEMY)
	if error != OK:
		return _rejected(&"turn_failed", error_string(error))
	openings.append(_begin_turn(ENEMY))
	for id: StringName in _content.enemy_policy:
		var played: Dictionary = _play(ENEMY, id)
		if played.ok:
			events.append(played)
			if outcome() != &"":
				break
		elif played.reason not in [&"insufficient_energy", &"card_not_in_hand"]:
			return played
	if outcome() == &"":
		error = _kit.end_turn()
		if error == OK:
			error = _reset_energy(PLAYER)
		if error != OK:
			return _rejected(&"turn_failed", error_string(error))
		openings.append(_begin_turn(PLAYER))
	return {
		"ok": true, "events": events, "turn_openings": openings,
		"round": _kit.round_number(), "outcome": outcome(),
	}


func status() -> Dictionary:
	if not _ready:
		return {}
	var player: GmgfHealthComponent = _health.unit(PLAYER)
	var enemy: GmgfHealthComponent = _health.unit(ENEMY)
	var hand: Array[Dictionary] = []
	var balance: int = _kit.balance(PLAYER, ENERGY)
	var phase: StringName = _phase()
	for card: GmgfCardInstance in _kit.hand_cards(PLAYER):
		var definition: Dictionary = _content.cards[card.definition_id()]
		hand.append({
			"id": card.definition_id(), "name": definition.name, "cost": int(definition.cost),
			"effect": StringName(definition.effect), "amount": int(definition.amount),
			"playable": phase == PLAYER_TURN and balance >= int(definition.cost),
		})
	return {
		"player_hp": player.current_health(), "player_max": player.maximum_health(),
		"enemy_hp": enemy.current_health(), "enemy_max": enemy.maximum_health(),
		"energy": balance, "energy_max": _reset_amount(PLAYER),
		"round": _kit.round_number(), "hand": hand, "phase": phase,
	}


func outcome() -> StringName:
	if _ready:
		if _health.unit(PLAYER).is_dead():
			return &"lose"
		if _health.unit(ENEMY).is_dead():
			return &"win"
	return &""


func restart() -> Error:
	if not _ready:
		return ERR_UNCONFIGURED
	var errors: Array[GmgfDiagnostic] = close()
	if not errors.is_empty():
		return _setup_failed(FAILED, errors.front().message)
	return setup(_host.start(), _seed)


func log_lines() -> PackedStringArray:
	return _log.duplicate()


func unit_name(id: StringName) -> String:
	return _content.units[id].name


func close() -> Array[GmgfDiagnostic]:
	_ready = false
	_health = null
	_attributes = null
	_kit = null
	_time = null
	_content = null
	_log.clear()
	return _host.stop()


func _setup_failed(error: Error, detail: String) -> Error:
	diagnostic = "%s（%s）" % [detail, error_string(error)]
	close()
	return error


func _build_decks() -> Dictionary[StringName, Array]:
	var definitions: Dictionary[StringName, GmgfCardKitDefinition] = {}
	for id: StringName in _content.cards:
		var card: GmgfCardKitDefinition = GmgfCardKitDefinition.new()
		card.id = id
		card.ability = GmgfAbilityDefinition.new()
		card.ability.id = id
		card.ability.requires_target = true
		var cost: int = int(_content.cards[id].cost)
		if cost > 0:
			card.ability.costs[ENERGY] = cost
		card.effect = GmgfEffectDefinition.new()
		card.effect.id = id
		card.effect.duration_seconds = float(_content.rules.effect_seconds)
		card.effect.max_stacks = int(_content.rules.effect_max_stacks)
		definitions[id] = card
	var decks: Dictionary[StringName, Array] = {}
	for owner: StringName in _content.decks:
		var deck: Array[GmgfCardKitDefinition] = []
		for id: String in _content.decks[owner]:
			deck.append(definitions[StringName(id)])
		decks[owner] = deck
	return decks


func _phase() -> StringName:
	if not _ready or outcome() != &"":
		return FINISHED
	return PLAYER_TURN if _kit.current_participant() == PLAYER else ENEMY_TURN


func _begin_turn(id: StringName) -> Dictionary:
	var drawn: int = _draw_into_hand(id, int(_content.rules.hand_limit))
	var energy: int = _kit.balance(id, ENERGY)
	var round: int = _kit.round_number()
	_append_log("第 %d 回合：%s抽 %d 张牌，能量 %d" % [
		round, unit_name(id), drawn, energy,
	])
	return {"actor": id, "round": round, "drawn": drawn, "energy": energy}


func _reset_energy(id: StringName) -> Error:
	return _kit.set_balance(id, ENERGY, _reset_amount(id))


func _reset_amount(id: StringName) -> int:
	return int(_attributes.unit(id).get_value(Assembly.ENERGY_PER_TURN))


func _draw_into_hand(id: StringName, target_size: int) -> int:
	var initial_size: int = _kit.hand_cards(id).size()
	var drawn: int = 0
	for _index: int in range(target_size - initial_size):
		if _kit.draw_for(id) == null:
			break
		drawn += 1
	return drawn


func _play(actor: StringName, id: StringName) -> Dictionary:
	var selected: GmgfCardInstance
	for card: GmgfCardInstance in _kit.hand_cards(actor):
		if card.definition_id() == id:
			selected = card
			break
	if selected == null:
		return _rejected(&"card_not_in_hand", "手牌中没有这张牌")
	var card: Dictionary = _content.cards[id]
	var cost: int = int(card.cost)
	var energy: int = _kit.balance(actor, ENERGY)
	if energy < cost:
		return _rejected(&"insufficient_energy", "能量不足（%d / %d）" % [energy, cost])

	var target: StringName = actor
	if card.effect == String(Content.DAMAGE):
		target = ENEMY if actor == PLAYER else PLAYER
	var played: GmgfAbilityResult = _kit.play(selected, target)
	if played.status != OK:
		return _rejected(played.reason, "出牌失败：" + error_string(played.status))
	var health: GmgfHealthComponent = _health.unit(target)
	var before: float = health.current_health()
	var amount: int = int(card.amount)
	var drawn: int = 0
	var detail: String
	var error: Error = OK
	match StringName(card.effect):
		Content.DAMAGE:
			error = health.apply_damage(amount, actor)
			detail = "%s生命 %d → %d" % [unit_name(target), before, health.current_health()]
		Content.HEAL:
			var next: float = minf(health.maximum_health(), before + amount)
			# The public health API has no live heal. This demo owns and replaces its component.
			if next != before:
				error = _health.set_unit_health(target, next)
			detail = "%s生命 %d → %d" % [unit_name(target), before, _health.unit(target).current_health()]
	if error != OK:
		return _rejected(&"effect_failed", "应用效果失败：" + error_string(error))
	error = _kit.resolve_play()
	if error != OK:
		return _rejected(&"resolve_failed", "结算失败：" + error_string(error))
	if StringName(card.effect) == Content.DRAW:
		var hand_size: int = _kit.hand_cards(actor).size()
		var room: int = maxi(int(_content.rules.hand_limit) - hand_size, 0)
		drawn = _draw_into_hand(actor, hand_size + mini(room, amount))
		detail = "抽 %d / %d 张牌" % [drawn, amount]
	error = _time.advance(float(_content.rules.effect_seconds))
	if error != OK:
		return _rejected(&"effect_failed", "推进效果时间失败：" + error_string(error))

	var after: float = _health.unit(target).current_health()
	var message: String = "%s使用%s，能量 %d → %d，%s" % [
		unit_name(actor), card.name, energy, _kit.balance(actor, ENERGY), detail,
	]
	_append_log(message)
	if outcome() != &"":
		_append_log("第 %d 回合：%s（生命 %d / %d）" % [
			_kit.round_number(), "胜利" if outcome() == &"win" else "失败",
			_health.unit(PLAYER).current_health(), _health.unit(ENEMY).current_health(),
		])
	return {
		"ok": true, "message": message, "damage": int(maxf(before - after, 0)),
		"heal": int(maxf(after - before, 0)), "drawn": drawn, "actor": actor, "card_id": id,
	}


static func _rejected(reason: StringName, message: String) -> Dictionary:
	return {"ok": false, "reason": reason, "message": message, "damage": 0, "heal": 0, "drawn": 0}


func _append_log(line: String) -> void:
	_log.append(line)
	if _log.size() > int(_content.rules.log_limit):
		_log.remove_at(0)
