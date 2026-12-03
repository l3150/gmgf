class_name GmgfSurvivalKit
extends RefCounted
## 一位生存角色的饱食度、背包、当前天气和单格建造记录。

const STARVING: StringName = &"starving"
const WEATHER_BLOCKED: StringName = &"weather_blocked"
const CELL_OCCUPIED: StringName = &"cell_occupied"

var _time: GmgfTimeService
var _inventory: GmgfInventory
var _disposed: bool = false
var _maximum_hunger: float
var _decay_per_second: float
var _hunger_at_feed: float
var _fed_at: float
var _weather_id: StringName
var _buildings: Dictionary[Vector3i, StringName] = {}


func _init(time: GmgfTimeService) -> void:
	_time = time


## 配置独立背包。饱食度从配置成功时开始消耗。
func start(items: Array[GmgfItemDefinition], slot_capacity: int, maximum_hunger: float,
		decay_per_second: float) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(GmgfInventory.DISPOSED, "生存会话已释放")
	if _inventory != null:
		return GmgfResult.failure(GmgfInventory.ALREADY_CONFIGURED, "生存会话已配置")
	if _time == null:
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "生存会话需要游戏时钟")
	if not is_finite(maximum_hunger) or maximum_hunger <= 0.0 \
			or not is_finite(decay_per_second) or decay_per_second <= 0.0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "饱食度上限和每秒消耗必须为有限正数")
	var inventory: GmgfInventory = GmgfInventory.new()
	var configured: GmgfResult = inventory.configure(slot_capacity)
	if not configured.ok:
		return configured
	for item: GmgfItemDefinition in items:
		var declared: GmgfResult = inventory.declare(item)
		if not declared.ok:
			return declared
	_inventory = inventory
	_maximum_hunger = maximum_hunger
	_decay_per_second = decay_per_second
	_hunger_at_feed = maximum_hunger
	_fed_at = _time.game_time()
	return GmgfResult.success(maximum_hunger)


## 按已推进的游戏时间计算剩余饱食度。会话未启动或已释放时为 0。
func hunger() -> float:
	if _inventory == null:
		return 0.0
	return maxf(0.0, _hunger_at_feed - (_time.game_time() - _fed_at) * _decay_per_second)


func is_starving() -> bool:
	return _inventory != null and hunger() == 0.0


## 消耗一件由宿主认可的食物，并提交恢复后的饱食度。
func eat(item_id: StringName, restore_amount: float) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if not is_finite(restore_amount) or restore_amount <= 0.0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "饱食度恢复量必须为有限正数")
	var removed: GmgfResult = _inventory.remove(item_id, 1)
	if not removed.ok:
		return removed
	_hunger_at_feed = minf(_maximum_hunger, hunger() + restore_amount)
	_fed_at = _time.game_time()
	return GmgfResult.success(_hunger_at_feed)


## 空 ID 清除当前天气。宿主决定天气变化的时机。
func set_weather(weather_id: StringName) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	_weather_id = weather_id
	return GmgfResult.success(_weather_id)


func weather() -> StringName:
	return _weather_id


## 将宿主确认的采集产物整体放入背包。空条件允许任意天气。
func gather(item_id: StringName, quantity: int, required_weather: StringName = &"") -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if not required_weather.is_empty() and required_weather != _weather_id:
		return GmgfResult.failure(WEATHER_BLOCKED, "当前天气 %s 不满足采集条件 %s" % [_weather_id, required_weather])
	return _inventory.add(item_id, quantity)


func craft(recipe: GmgfRecipeDefinition) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	return GmgfCrafting.craft(recipe, _inventory)


func quantity(item_id: StringName) -> int:
	return 0 if _inventory == null else _inventory.quantity(item_id)


## 消耗一件由宿主认可的建造物品，把它放到一个空格。
func build(cell: Vector3i, item_id: StringName) -> GmgfResult:
	var unavailable: GmgfResult = _unavailable()
	if unavailable != null:
		return unavailable
	if is_starving():
		return GmgfResult.failure(STARVING, "饱食度为零时无法建造")
	if _buildings.has(cell):
		return GmgfResult.failure(CELL_OCCUPIED, "建造格 %s 已占用" % str(cell))
	var removed: GmgfResult = _inventory.remove(item_id, 1)
	if not removed.ok:
		return removed
	_buildings[cell] = item_id
	return GmgfResult.success(cell)


func building_at(cell: Vector3i) -> StringName:
	return _buildings.get(cell, &"")


func dispose() -> void:
	_disposed = true
	if _inventory != null:
		_inventory.dispose()
		_inventory = null
	_time = null
	_maximum_hunger = 0.0
	_decay_per_second = 0.0
	_hunger_at_feed = 0.0
	_fed_at = 0.0
	_weather_id = &""
	_buildings.clear()


func _unavailable() -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(GmgfInventory.DISPOSED, "生存会话已释放")
	if _inventory == null:
		return GmgfResult.failure(GmgfInventory.NOT_CONFIGURED, "生存会话尚未配置")
	return null
