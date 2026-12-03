class_name GmgfRoguelikeKit
extends RefCounted
## 组合随机房间路线、奖励选择与局外钱包结算。

enum State { IDLE, IN_ROOM, CHOOSING_REWARD, READY_TO_SETTLE, SETTLED, DISPOSED }

const INVALID_STATE: StringName = &"invalid_state"
const WRONG_ROOM: StringName = &"wrong_room"
const INVALID_REWARDS: StringName = &"invalid_rewards"
const RANDOM_UNAVAILABLE: StringName = &"random_unavailable"
const DISPOSED: StringName = &"disposed"

const _MAX_GROWTH: int = 9223372036854775807

var _random: GmgfRandomService
var _state: State = State.IDLE
var _route: Array[StringName] = []
var _room_loot: Dictionary[StringName, GmgfLoot] = {}
var _room_index: int = 0
var _offers: Array[Dictionary] = []
var _growth: int = 0
var _growth_per_item: Dictionary[StringName, int] = {}
var _growth_per_resource: int
var _currency_id: StringName


func _init(random: GmgfRandomService) -> void:
	_random = random


## 校验整份配置后生成路线，每个房间恰好出现一次。
func start(
	rooms: Dictionary[StringName, GmgfLootTableDefinition], growth_per_item: Dictionary[StringName, int],
	growth_per_resource: int, currency_id: StringName
) -> GmgfResult:
	if _state != State.IDLE and _state != State.SETTLED:
		return _state_error()
	if rooms.is_empty() or currency_id.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "至少需要一个房间及一个局外币种 ID")
	if growth_per_resource <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "每份局外资源所需成长点必须为正")
	for item_id: StringName in growth_per_item:
		if item_id.is_empty() or growth_per_item[item_id] < 0:
			return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "成长规则需要非空物品 ID 和非负点数")
	if _random == null or _random.snapshot().is_empty():
		return GmgfResult.failure(RANDOM_UNAVAILABLE, "需要有效的随机服务")

	var route_ids: Array[StringName] = rooms.keys()
	route_ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var room_loot: Dictionary[StringName, GmgfLoot] = {}
	var maximum_total: int = 0
	for room_id: StringName in route_ids:
		if room_id.is_empty():
			return GmgfResult.failure(GmgfResult.MISSING_FIELD, "房间 ID 不能为空")
		var table: GmgfLootTableDefinition = rooms[room_id]
		var loot: GmgfLoot = GmgfLoot.new()
		if loot.configure(table, _random) != OK:
			return GmgfResult.failure(INVALID_REWARDS, "房间 %s 的掉落表无效" % room_id)
		var largest: int = _largest_reward_growth(table, growth_per_item)
		if largest < 0 or largest > _MAX_GROWTH - maximum_total:
			return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "房间 %s 的最高成长会超出整数范围" % room_id)
		maximum_total += largest
		room_loot[room_id] = loot

	for index: int in range(route_ids.size() - 1, 0, -1):
		var other: int = _random.next_int(0, index)
		var room_id: StringName = route_ids[index]
		route_ids[index] = route_ids[other]
		route_ids[other] = room_id
	_route = route_ids
	_room_loot = room_loot
	_growth_per_item = growth_per_item.duplicate()
	_growth_per_resource = growth_per_resource
	_currency_id = currency_id
	_state = State.IN_ROOM
	return GmgfResult.success(route())


func state() -> State:
	return _state


func route() -> Array[StringName]:
	return _route.duplicate()


func current_room() -> StringName:
	return _route[_room_index] if _state == State.IN_ROOM or _state == State.CHOOSING_REWARD else &""


func growth() -> int:
	return _growth


## 宿主确认当前房间完成后抽取选项。无选项时立即推进。
func complete_room(room_id: StringName) -> GmgfResult:
	if _state != State.IN_ROOM:
		return _state_error()
	if room_id != current_room():
		return GmgfResult.failure(WRONG_ROOM, "当前房间为 %s" % current_room())
	_offers = _room_loot[room_id].roll()
	if _offers.is_empty():
		_advance_room()
	else:
		_state = State.CHOOSING_REWARD
	return GmgfResult.success(_offers.duplicate(true))


## 选取当前房间的一项奖励，累计成长点并推进。返回所选奖励。
func choose_reward(room_id: StringName, option_index: int) -> GmgfResult:
	if _state != State.CHOOSING_REWARD:
		return _state_error()
	if room_id != current_room():
		return GmgfResult.failure(WRONG_ROOM, "当前房间为 %s" % current_room())
	if option_index < 0 or option_index >= _offers.size():
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "奖励序号超出范围：%d" % option_index)
	var reward: Dictionary = _offers[option_index]
	_growth += reward["quantity"] * _growth_per_item.get(reward["item_id"], 0)
	_offers.clear()
	_advance_room()
	return GmgfResult.success(reward)


## 将整份资源入账一次，返回入账数量。钱包拒绝时保留整局供重试。
func settle(wallet: GmgfWallet) -> GmgfResult:
	if _state != State.READY_TO_SETTLE:
		return _state_error()
	if wallet == null:
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "结算需要宿主的钱包")
	@warning_ignore("integer_division")
	var amount: int = _growth / _growth_per_resource
	if amount > 0:
		var credited: GmgfResult = wallet.credit(_currency_id, amount)
		if not credited.ok:
			return credited
	_clear_run()
	_state = State.SETTLED
	return GmgfResult.success(amount)


func dispose() -> void:
	_clear_run()
	_random = null
	_state = State.DISPOSED


func _advance_room() -> void:
	_room_index += 1
	_state = State.READY_TO_SETTLE if _room_index == _route.size() else State.IN_ROOM


func _clear_run() -> void:
	_room_loot.clear()
	_route.clear()
	_offers.clear()
	_growth_per_item.clear()
	_room_index = 0
	_growth = 0
	_growth_per_resource = 0
	_currency_id = &""


func _state_error() -> GmgfResult:
	if _state == State.DISPOSED:
		return GmgfResult.failure(DISPOSED, "会话已释放")
	return GmgfResult.failure(INVALID_STATE, "当前会话状态不允许此操作：%s" % State.keys()[_state])


## 每个房间至多选择一项，按可出现的最大值核对整条路线的整数上界。
static func _largest_reward_growth(
	table: GmgfLootTableDefinition, growth_per_item: Dictionary[StringName, int]
) -> int:
	var largest: int = 0
	for entry: GmgfLootEntry in table.entries:
		if not entry.guaranteed and entry.weight == 0.0:
			continue
		var points: int = growth_per_item.get(entry.item.id, 0)
		@warning_ignore("integer_division")
		if points > _MAX_GROWTH / entry.quantity:
			return -1
		largest = maxi(largest, entry.quantity * points)
	return largest
