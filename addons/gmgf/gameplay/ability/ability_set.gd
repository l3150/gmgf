class_name GmgfAbilitySet
extends RefCounted
## 单个施放者的余额和冷却。所有操作在同一线程同步完成。

var _time: GmgfTimeService
var _validate_target: Callable
var _balances: Dictionary[StringName, int] = {}
var _deadlines: Dictionary[StringName, float] = {}
var _validating: bool = false
var _disposed: bool = false


## 校验器同步接收技能 ID 和目标 ID，返回 bool。由宿主管理时钟生命周期。
func _init(time: GmgfTimeService, validate_target: Callable = Callable()) -> void:
	_time = time
	_validate_target = validate_target


func set_balance(resource_id: StringName, amount: int) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _validating:
		return ERR_BUSY
	if resource_id.is_empty() or amount < 0:
		return ERR_INVALID_PARAMETER
	_balances[resource_id] = amount
	return OK


func balance(resource_id: StringName) -> int:
	return _balances.get(resource_id, 0)


func remaining_cooldown(ability_id: StringName) -> float:
	if not _deadlines.has(ability_id):
		return 0.0
	var remaining: float = _deadlines[ability_id] - _time.game_time()
	if remaining <= 0.0:
		_deadlines.erase(ability_id)
		return 0.0
	return remaining


## 先检查配置、冷却、目标与余额，再一并提交消耗和冷却。
func try_cast(definition: GmgfAbilityDefinition, target_id: StringName = &"") -> GmgfAbilityResult:
	if _disposed:
		return GmgfAbilityResult.new(ERR_UNAVAILABLE, &"disposed")
	if _validating:
		return GmgfAbilityResult.new(ERR_BUSY, &"busy")
	if _time == null:
		return GmgfAbilityResult.new(ERR_UNCONFIGURED, &"missing_time")
	if definition == null or definition.id.is_empty():
		return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"invalid_definition")
	var ability_id: StringName = definition.id
	var seconds: float = definition.cooldown_seconds
	if not is_finite(seconds) or seconds < 0.0:
		return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"invalid_cooldown")
	var costs: Dictionary[StringName, int] = definition.costs.duplicate()
	var resources: Array[StringName] = costs.keys()
	resources.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for resource_id: StringName in resources:
		if resource_id.is_empty() or costs[resource_id] <= 0:
			return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"invalid_cost", 0.0, resource_id)

	var remaining: float = remaining_cooldown(ability_id)
	if remaining > 0.0:
		return GmgfAbilityResult.new(ERR_BUSY, &"cooldown", remaining)
	if definition.requires_target and target_id.is_empty():
		return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"target_required")
	if not target_id.is_empty():
		if not _validate_target.is_valid() or _validate_target.get_argument_count() != 2:
			return GmgfAbilityResult.new(ERR_UNCONFIGURED, &"invalid_target_validator")
		_validating = true
		var valid: Variant = _validate_target.call(ability_id, target_id)
		_validating = false
		if not valid is bool:
			return GmgfAbilityResult.new(ERR_INVALID_DATA, &"invalid_target_response")
		if not valid:
			return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"invalid_target")
	for resource_id: StringName in resources:
		if balance(resource_id) < costs[resource_id]:
			return GmgfAbilityResult.new(ERR_UNAVAILABLE, &"insufficient_balance", 0.0, resource_id)

	var now: float = _time.game_time()
	var deadline: float = now + seconds
	if seconds > 0.0 and (not is_finite(deadline) or deadline <= now):
		return GmgfAbilityResult.new(ERR_PARAMETER_RANGE_ERROR, &"cooldown_out_of_range")
	for resource_id: StringName in resources:
		_balances[resource_id] -= costs[resource_id]
	if seconds > 0.0:
		_deadlines[ability_id] = deadline
	return GmgfAbilityResult.new(OK, &"", deadline - now)


## 关闭组件，清空状态与注入引用。可重复调用。
func dispose() -> Error:
	if _validating:
		return ERR_BUSY
	_disposed = true
	_deadlines.clear()
	_balances.clear()
	_validate_target = Callable()
	_time = null
	return OK
