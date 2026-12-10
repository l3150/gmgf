extends RefCounted
## Roguelike 一局的逻辑层：同一宿主里跑 cardkit 战斗与 roguelikekit 路线/奖励/成长，钱包由宿主自持。

const Assembly = preload("res://examples/rogue_demo/assembly.gd")

const PLAYER: StringName = &"player"
const ENEMY: StringName = &"enemy"
const ENERGY: StringName = &"energy"
const DAMAGE: StringName = &"damage"
const HEAL: StringName = &"heal"
const DRAW: StringName = &"draw"
const DATA_DIRECTORY: String = "res://examples/rogue_demo/data/"

enum Phase { ROUTE, BATTLE, REWARD, GROWTH, SETTLE, END }
enum End { NONE, WIN, LOSE }

const WIN: StringName = &"win"
const LOSE: StringName = &"lose"
const MAX_STEPS: int = 400

var diagnostic: String
var phase: Phase = Phase.ROUTE
var ending: End = End.NONE
var seed_value: int = 0

var cards: Dictionary[StringName, Dictionary] = {}
var rooms: Dictionary[StringName, Dictionary] = {}
var enemies: Dictionary[StringName, Dictionary] = {}
var rules: Dictionary = {}

var route: Array[StringName] = []
var offers: Array[Dictionary] = []
var chosen: Array[Dictionary] = []
var inventory: Dictionary[StringName, int] = {}
var growth_history: Array[int] = []
var logs: PackedStringArray = []
var settle_amount: int = 0
var balance_before: int = 0
var balance_after: int = 0
var battle_index: int = 0

var _host: GmgfModuleHost
var _random: GmgfRandomService
var _time: GmgfTimeService
var _rogue: GmgfRoguelikeKit
var _card_service: GmgfCardKit
var _attributes: Assembly.AttributeModule
var _vitals: Assembly.HealthModule
var _wallet: GmgfWallet
var _currency_id: StringName
var _started: bool = false
var _started_ids: PackedStringArray = []

var _kit: GmgfCardKit
var _definitions: Dictionary[StringName, GmgfCardKitDefinition] = {}
var _player_id: StringName
var _enemy_id: StringName
var _enemy_name: String = ""
var _enemy_policy: Array[StringName] = []
var _rounds: int = 0


func read_data() -> Error:
	var loader: GmgfDataLoader = GmgfDataLoader.new()
	var loaded: Dictionary = {}
	for name: String in ["cards", "rooms", "enemies", "rules"]:
		var result: GmgfResult = loader.load_json(DATA_DIRECTORY.path_join(name + ".json"))
		if not result.ok:
			diagnostic = result.message
			return ERR_FILE_CANT_READ
		loaded[name] = result.value
	if not loaded.rules is Dictionary or not loaded.rooms is Dictionary \
			or not loaded.enemies is Dictionary or not loaded.cards is Array:
		return _invalid("数据文件")
	rules = loaded.rules
	if not _valid_rules(rules):
		return _invalid("rules.json")
	for entry: Variant in loaded.cards:
		if not entry is Dictionary or not _valid_card(entry):
			return _invalid("cards.json")
		var id: StringName = StringName(entry.id)
		if cards.has(id):
			return _invalid("cards.json：重复 ID " + String(id))
		cards[id] = entry
	var table: Variant = loaded.rooms.get("rooms")
	if not table is Array or table.size() != 3:
		return _invalid("rooms.json（必须是 3 个房间）")
	for entry: Variant in table:
		if not entry is Dictionary or not _valid_room(entry):
			return _invalid("rooms.json")
		var id: StringName = StringName(entry.id)
		if rooms.has(id):
			return _invalid("rooms.json：重复 ID " + String(id))
		rooms[id] = entry
	for id: StringName in rooms:
		var enemy_id: StringName = StringName(rooms[id].enemy)
		if not loaded.enemies.has(String(enemy_id)):
			return _invalid("enemies.json：缺少 " + String(enemy_id))
		enemies[enemy_id] = loaded.enemies[enemy_id]
	if enemies.size() != rooms.size():
		return _invalid("enemies.json：存在未被房间引用的敌人")
	for item_id: String in rules.growth_per_item:
		if not rules.growth_per_item[item_id] is int and not rules.growth_per_item[item_id] is float:
			return _invalid("rules.json：growth_per_item")
	return OK


func start(seed: int) -> Error:
	if _started:
		return ERR_ALREADY_IN_USE
	if cards.is_empty():
		var error: Error = read_data()
		if error != OK:
			return error
	seed_value = seed
	_host = Assembly.create_host()
	var startup: GmgfStartResult = _host.start()
	if startup == null or not startup.ok or startup.entry == null:
		return _failed(ERR_UNCONFIGURED, Assembly.startup_diagnostic(startup))
	_rogue = startup.entry.get_service(GmgfRoguelikeKitModule.SERVICE_NAME) as GmgfRoguelikeKit
	_card_service = startup.entry.get_service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit
	_random = startup.entry.get_service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	_time = startup.entry.get_service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	_attributes = startup.entry.get_service(Assembly.ATTRIBUTES) as Assembly.AttributeModule
	_vitals = startup.entry.get_service(Assembly.HEALTH) as Assembly.HealthModule
	if _rogue == null or _card_service == null or _random == null or _time == null \
			or _attributes == null or _vitals == null:
		return _failed(ERR_UNCONFIGURED, "缺少 roguelikekit / cardkit / 随机 / 时间 / 属性 / 生命服务")
	_started_ids = PackedStringArray()
	for module_id: String in startup.started:
		_started_ids.append(module_id)
	_random.seed_with(seed)
	_currency_id = StringName(rules.currency.id)
	_wallet = GmgfWallet.new()
	var declared: GmgfResult = _wallet.declare(_currency_definition(_currency_id))
	if not declared.ok:
		return _failed(ERR_CANT_CREATE, "钱包声明币种失败：" + declared.message)
	if int(rules.start_balance) > 0:
		var credited: GmgfResult = _wallet.credit(_currency_id, int(rules.start_balance))
		if not credited.ok:
			return _failed(ERR_CANT_CREATE, "起始余额入账失败：" + credited.message)
	var tables: Dictionary[StringName, GmgfLootTableDefinition] = {}
	for room_id: StringName in rooms:
		tables[room_id] = _loot_table(rooms[room_id])
	var growth: Dictionary[StringName, int] = {}
	for item_id: String in rules.growth_per_item:
		growth[StringName(item_id)] = int(rules.growth_per_item[item_id])
	var started: GmgfResult = _rogue.start(tables, growth, int(rules.growth_per_resource), _currency_id)
	if not started.ok:
		return _failed(ERR_CANT_CREATE, "启动 roguelikekit：" + started.message)
	_define_cards()
	route = _rogue.route()
	phase = Phase.ROUTE
	_started = true
	_log("路线 %s（种子 %d），起始余额 %d" % [route_names(), seed, _wallet.balance(_currency_id)])
	return OK


## 进入当前房间的单场战斗。每场使用独立参与者 ID，避免属性/生命组件跨房间复用。
func begin_battle() -> Error:
	if phase != Phase.ROUTE and phase != Phase.GROWTH:
		return _denied(ERR_BUSY, "当前阶段不能开战：" + phase_name())
	var room_id: StringName = _rogue.current_room()
	if not rooms.has(room_id):
		return _denied(ERR_DOES_NOT_EXIST, "当前房间不存在：" + String(room_id))
	var room: Dictionary = rooms[room_id]
	var enemy: Dictionary = enemies[StringName(room.enemy)]
	ending = End.NONE
	battle_index += 1
	_player_id = StringName("player_%d" % battle_index)
	_enemy_id = StringName("enemy_%d" % battle_index)
	_enemy_name = enemy.name
	_enemy_policy.clear()
	for id: String in enemy.intents:
		_enemy_policy.append(StringName(id))
	var error: Error = _attributes.create_unit(_player_id, {
		Assembly.MAX_HEALTH: float(rules.player.max_health),
		Assembly.ENERGY_PER_TURN: float(rules.energy_per_turn),
	})
	if error == OK:
		error = _attributes.create_unit(_enemy_id, {
			Assembly.MAX_HEALTH: float(enemy.max_health),
			Assembly.ENERGY_PER_TURN: float(enemy.energy_per_turn),
		})
	if error == OK:
		error = _vitals.create_unit(_player_id, float(rules.player.max_health))
	if error == OK:
		error = _vitals.create_unit(_enemy_id, float(enemy.max_health))
	if error != OK:
		return _denied(error, "创建战斗单位失败")
	_kit = GmgfCardKit.new(_random, _time)
	error = _kit.start([_player_id, _enemy_id], _battle_decks())
	if error != OK:
		return _denied(error, "启动 cardkit 战斗")
	for id: StringName in [_player_id, _enemy_id]:
		error = _kit.shuffle_deck(id)
		if error == OK:
			error = _kit.set_balance(id, ENERGY, _energy_of(id))
		if error != OK:
			return _denied(error, "初始化 " + String(id))
		_draw_into_hand(id, int(rules.hand_limit))
	_rounds = 1
	phase = Phase.BATTLE
	_log("房间 %s：%s 入场（生命 %d），手牌 %d 张" % [
		room.name, _enemy_name, int(_vitals.unit(_enemy_id).current_health()),
		_kit.hand_cards(_player_id).size(),
	])
	return OK


func play_card(card_id: StringName) -> Dictionary:
	if phase != Phase.BATTLE:
		return _rejected(&"not_in_battle", "当前不在战斗中")
	if ending != End.NONE:
		return _rejected(&"finished", "本场已结束")
	if _kit.current_participant() != _player_id:
		return _rejected(&"not_player_turn", "当前是敌方回合")
	return _play(_player_id, card_id)


## 玩家结束回合：敌方按意图序列出牌，然后把回合交回玩家。
func end_turn() -> Dictionary:
	if phase != Phase.BATTLE or ending != End.NONE:
		return _rejected(&"not_in_battle", "当前不在可结束的战斗回合")
	if _kit.current_participant() != _player_id:
		return _rejected(&"not_player_turn", "当前不是玩家回合")
	var events: Array[Dictionary] = []
	var error: Error = _kit.end_turn()
	if error == OK:
		error = _kit.set_balance(_enemy_id, ENERGY, _energy_of(_enemy_id))
	if error != OK:
		return _rejected(&"turn_failed", error_string(error))
	_draw_into_hand(_enemy_id, int(rules.hand_limit))
	for id: StringName in _enemy_policy:
		var played: Dictionary = _play(_enemy_id, id)
		if played.ok:
			events.append(played)
		elif played.reason not in [&"insufficient_energy", &"card_not_in_hand"]:
			return played
		if ending != End.NONE:
			break
	if ending == End.NONE:
		if _rounds >= int(rules.max_rounds):
			_rounds_hit()
		else:
			error = _kit.end_turn()
			if error == OK:
				error = _kit.set_balance(_player_id, ENERGY, _energy_of(_player_id))
			if error != OK:
				return _rejected(&"turn_failed", error_string(error))
			_rounds += 1
			_draw_into_hand(_player_id, int(rules.hand_limit))
	return {"ok": true, "events": events, "round": _rounds, "ending": ending_name(), "outcome": ending}


## 自动战斗：优先出可打的牌，否则结束回合；用于 --verify 与测试。
func auto_battle() -> Dictionary:
	var steps: int = 0
	while phase == Phase.BATTLE and ending == End.NONE:
		steps += 1
		if steps > MAX_STEPS:
			return _rejected(&"step_limit", "自动战斗步数超限")
		var played: Dictionary = play_card(_best_card())
		if not played.ok:
			var ended: Dictionary = end_turn()
			if not ended.ok:
				return ended
	return {"ok": true, "steps": steps, "ending": ending_name()}


## 胜利结算房间；返回该房间的奖励候选。
func complete_room() -> Dictionary:
	if phase != Phase.BATTLE or ending != End.WIN:
		return _rejected(&"not_won", "尚未战胜当前房间")
	var room_id: StringName = _rogue.current_room()
	var result: GmgfResult = _rogue.complete_room(room_id)
	if not result.ok:
		return _rejected(&"complete_failed", "房间完成被拒：" + result.message)
	offers = []
	for entry: Variant in result.value:
		offers.append(entry)
	phase = Phase.REWARD
	if offers.is_empty():
		phase = Phase.GROWTH
	_log("房间 %s 完成，奖励候选 %d 项" % [String(rooms[room_id].name), offers.size()])
	return {"ok": true, "offers": offers.duplicate(true)}


func choose_reward(index: int) -> Dictionary:
	if phase != Phase.REWARD:
		return _rejected(&"not_choosing", "当前不在奖励阶段")
	var room_id: StringName = _rogue.current_room()
	var result: GmgfResult = _rogue.choose_reward(room_id, index)
	if not result.ok:
		return _rejected(&"choose_failed", "选择奖励被拒：" + result.message)
	var reward: Dictionary = result.value
	var item_id: StringName = StringName(reward.item_id)
	inventory[item_id] = int(inventory.get(item_id, 0)) + int(reward.quantity)
	chosen.append(reward)
	growth_history.append(_rogue.growth())
	offers = []
	phase = Phase.GROWTH
	_log("选择奖励 %s ×%d，成长 %d" % [String(item_id), int(reward.quantity), _rogue.growth()])
	return {"ok": true, "reward": reward, "growth": _rogue.growth()}


## 成长屏“继续”：还有房间就开下一场，走完则结算入账。
func advance() -> Error:
	if phase != Phase.GROWTH:
		return ERR_BUSY
	if _rogue.state() == GmgfRoguelikeKit.State.READY_TO_SETTLE:
		var settled: GmgfResult = settle()
		return OK if settled.ok else ERR_CANT_CREATE
	return begin_battle()


## 把本局成长折算成局外资源入账；重复调用由 Kit 状态机拒绝。
func settle() -> GmgfResult:
	if _rogue == null:
		return GmgfResult.failure(&"invalid_state", "整局已关闭，不能结算")
	if _rogue.state() != GmgfRoguelikeKit.State.READY_TO_SETTLE and _rogue.state() != GmgfRoguelikeKit.State.SETTLED:
		return GmgfResult.failure(&"invalid_state", "当前阶段不能结算：" + phase_name())
	balance_before = _wallet.balance(_currency_id)
	var result: GmgfResult = _rogue.settle(_wallet)
	if not result.ok:
		return result
	settle_amount = int(result.value)
	balance_after = _wallet.balance(_currency_id)
	phase = Phase.SETTLE
	_log("结算：成长 %d 折算 %d %s（余额 %d → %d）" % [
		_growth_total(), settle_amount, currency_name(), balance_before, balance_after,
	])
	return result


func close_run(win: bool) -> void:
	ending = End.WIN if win else End.LOSE
	phase = Phase.END
	_log("本局结束：%s，余额 %d" % ["胜利" if win else "失败", _wallet.balance(_currency_id)])


func status() -> Dictionary:
	var hand: Array[Dictionary] = []
	if phase == Phase.BATTLE and _kit != null:
		var energy: int = _kit.balance(_player_id, ENERGY)
		for card: GmgfCardInstance in _kit.hand_cards(_player_id):
			var definition: Dictionary = cards[card.definition_id()]
			hand.append({
				"id": card.definition_id(), "name": definition.name, "cost": int(definition.cost),
				"effect": StringName(definition.effect), "amount": int(definition.amount),
				"playable": energy >= int(definition.cost) and ending == End.NONE,
			})
	return {
		"phase": phase, "phase_name": phase_name(), "seed": seed_value,
		"route": route_names(), "room_index": _room_index(), "room_total": route.size(),
		"room_id": current_room_id(), "room_name": current_room_name(),
		"enemy_name": _enemy_name, "round": _rounds,
		"player_hp": _hp(_player_id), "player_max": int(rules.player.max_health) if not rules.is_empty() else 0,
		"enemy_hp": _hp(_enemy_id), "enemy_max": _hp_max(_enemy_id),
		"energy": _kit.balance(_player_id, ENERGY) if phase == Phase.BATTLE and _kit != null else 0,
		"energy_max": _energy_of(_player_id) if not rules.is_empty() else 0,
		"hand": hand, "offers": offers.duplicate(true), "growth": growth(),
		"balance": wallet_balance(), "settle_amount": settle_amount,
		"balance_before": balance_before, "balance_after": balance_after,
		"ending": ending_name(), "outcome": ending, "inventory": inventory.duplicate(),
		"kit_state": kit_state(),
	}


## 本次启动实际激活的模块 ID，按激活顺序。
func started_modules() -> PackedStringArray:
	return _started_ids.duplicate()


## A1 用：四个关键服务是否都拿到了实例。
func has_service(service_name: StringName) -> bool:
	match service_name:
		GmgfRandomModule.SERVICE_NAME:
			return _random != null
		GmgfTimeModule.SERVICE_NAME:
			return _time != null
		GmgfCardKitModule.SERVICE_NAME:
			return _card_service != null
		GmgfRoguelikeKitModule.SERVICE_NAME:
			return _rogue != null
	return false


func route_names() -> String:
	var names: PackedStringArray = []
	for room_id: StringName in route:
		names.append(String(rooms[room_id].name) if rooms.has(room_id) else String(room_id))
	return " → ".join(names)


func current_room_id() -> StringName:
	if _rogue == null or _started == false:
		return &""
	return _rogue.current_room()


func current_room_name() -> String:
	var id: StringName = current_room_id()
	return String(rooms[id].name) if rooms.has(id) else ""


## roguelikekit 的状态名；A3 用它确认“胜利后进入 CHOOSING_REWARD”。
func kit_state() -> String:
	if _rogue == null:
		return "CLOSED"
	match _rogue.state():
		GmgfRoguelikeKit.State.IDLE:
			return "IDLE"
		GmgfRoguelikeKit.State.IN_ROOM:
			return "IN_ROOM"
		GmgfRoguelikeKit.State.CHOOSING_REWARD:
			return "CHOOSING_REWARD"
		GmgfRoguelikeKit.State.READY_TO_SETTLE:
			return "READY_TO_SETTLE"
		GmgfRoguelikeKit.State.SETTLED:
			return "SETTLED"
	return "DISPOSED"


func growth() -> int:
	# 结算会清空整局成长点，因此展示时用累计值兜底。
	var kit_growth: int = 0 if _rogue == null else _rogue.growth()
	return maxi(kit_growth, _growth_total())


func wallet_balance() -> int:
	return 0 if _wallet == null else _wallet.balance(_currency_id)


func currency_name() -> String:
	return String(rules.currency.name) if not rules.is_empty() else ""


func ending_name() -> String:
	match ending:
		End.WIN:
			return "胜利"
		End.LOSE:
			return "失败"
	return "进行中"


## 结束屏文本：A9 断言“胜/负 + 最终余额”都出现在这里。
func end_summary() -> String:
	return "%s · 路线 %s · 成长 %d · 结算 %d · 最终余额 %d %s" % [
		ending_name(), route_names(), growth(), settle_amount, wallet_balance(), currency_name(),
	]


func log_lines() -> PackedStringArray:
	return logs.duplicate()


func close() -> Array[GmgfDiagnostic]:
	_started = false
	if _kit != null:
		_kit.dispose()
		_kit = null
	_rogue = null
	_card_service = null
	_random = null
	_time = null
	_attributes = null
	_vitals = null
	_wallet = null
	logs.clear()
	return _host.stop() if _host != null else []


func _play(actor: StringName, card_id: StringName) -> Dictionary:
	var selected: GmgfCardInstance
	for card: GmgfCardInstance in _kit.hand_cards(actor):
		if card.definition_id() == card_id:
			selected = card
			break
	if selected == null:
		return _rejected(&"card_not_in_hand", "手牌中没有这张牌：" + String(card_id))
	var card: Dictionary = cards[card_id]
	var cost: int = int(card.cost)
	var energy: int = _kit.balance(actor, ENERGY)
	if energy < cost:
		return _rejected(&"insufficient_energy", "能量不足（%d / %d）" % [energy, cost])
	var target: StringName = actor
	if StringName(card.effect) == DAMAGE:
		target = _enemy_id if actor == _player_id else _player_id
	var played: GmgfAbilityResult = _kit.play(selected, target)
	if played.status != OK:
		return _rejected(played.reason, "出牌失败：" + error_string(played.status))
	var health: GmgfHealthComponent = _vitals.unit(target)
	var before: float = health.current_health()
	var amount: int = int(card.amount)
	var drawn: int = 0
	var detail: String
	var error: Error = OK
	match StringName(card.effect):
		DAMAGE:
			error = health.apply_damage(amount, actor)
			detail = "%s生命 %d → %d" % [_unit_name(target), int(before), int(health.current_health())]
		HEAL:
			error = health.heal(amount, actor)
			detail = "%s生命 %d → %d" % [_unit_name(target), int(before), int(health.current_health())]
	if error != OK:
		return _rejected(&"effect_failed", "应用效果失败：" + error_string(error))
	error = _kit.resolve_play()
	if error != OK:
		return _rejected(&"resolve_failed", "结算失败：" + error_string(error))
	if StringName(card.effect) == DRAW:
		var hand_size: int = _kit.hand_cards(actor).size()
		var room: int = maxi(int(rules.hand_limit) - hand_size, 0)
		drawn = _draw_into_hand(actor, hand_size + mini(room, amount))
		detail = "抽 %d / %d 张牌" % [drawn, amount]
	error = _time.advance(float(rules.effect_seconds))
	if error != OK:
		return _rejected(&"effect_failed", "推进效果时间失败：" + error_string(error))
	_log("%s使用%s，能量 %d → %d，%s" % [
		_unit_name(actor), card.name, energy, _kit.balance(actor, ENERGY), detail,
	])
	if _vitals.unit(_enemy_id).is_dead():
		ending = End.WIN
	elif _vitals.unit(_player_id).is_dead():
		ending = End.LOSE
		close_run(false)
	return {
		"ok": true, "actor": actor, "card_id": card_id,
		"damage": int(maxf(before - health.current_health(), 0.0)),
		"heal": int(maxf(health.current_health() - before, 0.0)),
		"drawn": drawn, "message": detail,
	}


func _rounds_hit() -> void:
	ending = End.LOSE
	close_run(false)


## 自动出牌策略：优先伤害最高的牌；没有伤害牌时改出最便宜的可用牌，避免手牌卡满无法过牌。
func suggest_card() -> StringName:
	var energy: int = _kit.balance(_player_id, ENERGY)
	var best: StringName = &""
	var best_score: int = -1000
	for card: GmgfCardInstance in _kit.hand_cards(_player_id):
		var definition: Dictionary = cards[card.definition_id()]
		var cost: int = int(definition.cost)
		if cost > energy:
			continue
		var score: int = int(definition.amount)
		if StringName(definition.effect) != DAMAGE:
			score = -100 + (4 - cost)
		if score > best_score:
			best_score = score
			best = card.definition_id()
	return best


func _best_card() -> StringName:
	return suggest_card()


func _battle_decks() -> Dictionary[StringName, Array]:
	var player_deck: Array[GmgfCardKitDefinition] = []
	# 宿主不提供洗回弃牌堆的接口，用 deck_repeat 把一局的牌量撑到不会在结算前耗尽。
	for _copy: int in range(int(rules.deck_repeat)):
		for id: String in rules.deck:
			player_deck.append(_definitions[StringName(id)])
	var enemy_deck: Array[GmgfCardKitDefinition] = []
	for _copy: int in range(int(rules.enemy_deck_repeat)):
		for id: StringName in _enemy_policy:
			enemy_deck.append(_definitions[id])
	var decks: Dictionary[StringName, Array] = {}
	decks[_player_id] = player_deck
	decks[_enemy_id] = enemy_deck
	return decks


func _define_cards() -> void:
	if not _definitions.is_empty():
		return
	for id: StringName in cards:
		var card: GmgfCardKitDefinition = GmgfCardKitDefinition.new()
		card.id = id
		card.ability = GmgfAbilityDefinition.new()
		card.ability.id = id
		card.ability.requires_target = true
		var cost: int = int(cards[id].cost)
		if cost > 0:
			card.ability.costs[ENERGY] = cost
		card.effect = GmgfEffectDefinition.new()
		card.effect.id = id
		card.effect.duration_seconds = float(rules.effect_seconds)
		card.effect.max_stacks = int(rules.effect_max_stacks)
		_definitions[id] = card


func _draw_into_hand(id: StringName, target_size: int) -> int:
	var initial_size: int = _kit.hand_cards(id).size()
	var drawn: int = 0
	for _index: int in range(target_size - initial_size):
		if _kit.draw_for(id) == null:
			break
		drawn += 1
	return drawn


func _energy_of(id: StringName) -> int:
	var unit: GmgfAttributeSet = _attributes.unit(id)
	return 0 if unit == null else int(unit.get_value(Assembly.ENERGY_PER_TURN))


func _hp(id: StringName) -> int:
	if _vitals == null:
		return 0
	var unit: GmgfHealthComponent = _vitals.unit(id)
	return 0 if unit == null else int(unit.current_health())


func _hp_max(id: StringName) -> int:
	if _vitals == null:
		return 0
	var unit: GmgfHealthComponent = _vitals.unit(id)
	return 0 if unit == null else int(unit.maximum_health())


func _unit_name(id: StringName) -> String:
	if id == _enemy_id:
		return _enemy_name
	return String(rules.player.name) if not rules.is_empty() else "玩家"


func _growth_total() -> int:
	var total: int = 0
	for item_id: StringName in inventory:
		total += int(inventory[item_id]) * int(rules.growth_per_item.get(String(item_id), 0))
	return total


func _room_index() -> int:
	if _rogue == null or not _started:
		return 0
	var current: StringName = _rogue.current_room()
	if current.is_empty():
		return route.size()
	return maxi(route.find(current), 0)


func phase_name() -> String:
	match phase:
		Phase.ROUTE:
			return "路线"
		Phase.BATTLE:
			return "战斗"
		Phase.REWARD:
			return "奖励"
		Phase.GROWTH:
			return "成长"
		Phase.SETTLE:
			return "结算"
		Phase.END:
			return "结束"
	return "未知"


func _loot_table(room: Dictionary) -> GmgfLootTableDefinition:
	var table: GmgfLootTableDefinition = GmgfLootTableDefinition.new()
	for entry: Variant in room.loot:
		var item: GmgfItemDefinition = GmgfItemDefinition.new()
		item.id = StringName(entry.item_id)
		item.stack_limit = 99
		var loot: GmgfLootEntry = GmgfLootEntry.new()
		loot.item = item
		loot.quantity = int(entry.quantity)
		loot.guaranteed = bool(entry.guaranteed)
		loot.weight = float(entry.weight)
		table.entries.append(loot)
	return table


func _currency_definition(id: StringName) -> GmgfCurrencyDefinition:
	var definition: GmgfCurrencyDefinition = GmgfCurrencyDefinition.new()
	definition.id = id
	return definition


static func _valid_rules(values: Dictionary) -> bool:
	for key: String in ["seed", "hand_limit", "energy_per_turn", "effect_seconds", "effect_max_stacks",
			"log_limit", "max_rounds", "enemy_deck_repeat", "deck_repeat", "start_balance", "growth_per_resource"]:
		if not values.has(key):
			return false
	for key: String in ["hand_limit", "energy_per_turn", "effect_max_stacks", "log_limit", "max_rounds",
			"enemy_deck_repeat", "deck_repeat", "start_balance", "growth_per_resource"]:
		if not _whole(values[key]) or int(values[key]) <= 0:
			return false
	if not values.deck is Array or values.deck.is_empty() or not values.player is Dictionary \
			or not values.currency is Dictionary:
		return false
	if not _whole(values.player.get("max_health")) or int(values.player.max_health) <= 0:
		return false
	if not values.growth_per_item is Dictionary or values.growth_per_item.is_empty():
		return false
	return true


static func _valid_card(card: Dictionary) -> bool:
	return (_has_text(card.get("id")) and _has_text(card.get("name"))
		and card.get("effect") in [String(DAMAGE), String(HEAL), String(DRAW)]
		and _whole(card.get("cost")) and _whole(card.get("amount")))


static func _valid_room(room: Dictionary) -> bool:
	if not _has_text(room.get("id")) or not _has_text(room.get("name")) or not _has_text(room.get("enemy")):
		return false
	if not room.get("loot") is Array or room.loot.size() != 3:
		return false
	for entry: Variant in room.loot:
		if not entry is Dictionary or not _has_text(entry.get("item_id")):
			return false
		if not _whole(entry.get("quantity")) or int(entry.quantity) <= 0:
			return false
		if not entry.get("guaranteed") is bool:
			return false
		if not (entry.get("weight") is float or entry.get("weight") is int) or not is_finite(float(entry.weight)):
			return false
	return true


static func _has_text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func _whole(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0 and value == int(value)


func _denied(error: Error, detail: String) -> Error:
	diagnostic = "%s（%s）" % [detail, error_string(error)]
	return error


func _invalid(file: String) -> Error:
	diagnostic = "Roguelike 配置无效：%s%s" % [DATA_DIRECTORY, file]
	return ERR_INVALID_DATA


func _failed(error: Error, detail: String) -> Error:
	diagnostic = "%s（%s）" % [detail, error_string(error)]
	if _host != null:
		close()
	return error


func _rejected(reason: StringName, message: String) -> Dictionary:
	return {"ok": false, "reason": reason, "message": message, "damage": 0, "heal": 0, "drawn": 0}


func _log(line: String) -> void:
	logs.append(line)
	if not rules.is_empty() and logs.size() > int(rules.log_limit):
		logs.remove_at(0)
