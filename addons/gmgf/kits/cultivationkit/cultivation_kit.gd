class_name GmgfCultivationKit
extends RefCounted
## Owns one character's cultivation, committed realm and attribute modifiers.

var _time: GmgfTimeService
var _random: GmgfRandomService
var _attributes: GmgfAttributeSet
var _progression: GmgfProgression
var _abilities: GmgfAbilitySet
var _ability: GmgfAbilityDefinition
var _realm_ids: Array[StringName] = []
var _thresholds: PackedInt64Array = []
var _chances: PackedFloat64Array = []
var _failure_losses: PackedInt64Array = []
var _points: int = 0
var _closed: bool = false


func _init(time: GmgfTimeService, random: GmgfRandomService) -> void:
	_time = time
	_random = random


## Validate and stage the full configuration before publishing character state.
func start(attributes: Array[GmgfAttributeDefinition], definition: GmgfCultivationDefinition) -> Error:
	if _closed:
		return ERR_UNAVAILABLE
	if _attributes != null:
		return ERR_ALREADY_IN_USE
	if _time == null or _random == null:
		return ERR_UNCONFIGURED
	if (definition == null or definition.progression == null or definition.root == null
		or definition.root.id.is_empty() or definition.technique == null):
		return ERR_INVALID_PARAMETER
	var ability: GmgfAbilityDefinition = definition.technique.ability
	if (ability == null or ability.id.is_empty() or ability.requires_target
		or not is_finite(ability.cooldown_seconds) or ability.cooldown_seconds < 0.0):
		return ERR_INVALID_PARAMETER
	for resource_id: StringName in ability.costs:
		if resource_id.is_empty() or ability.costs[resource_id] <= 0:
			return ERR_INVALID_PARAMETER

	var attribute_set: GmgfAttributeSet = GmgfAttributeSet.new()
	for attribute: GmgfAttributeDefinition in attributes:
		var declared: Error = attribute_set.declare(attribute)
		if declared != OK:
			return declared
	var progression: GmgfProgression = GmgfProgression.new()
	var status: Error = progression.configure(definition.progression, attribute_set)
	if status != OK:
		return status
	var thresholds: PackedInt64Array = definition.progression.experience_thresholds
	status = _validate_realms(definition, thresholds)
	if status != OK:
		return status
	status = _apply_bonuses(attribute_set, &"root", definition.root.id, definition.root.bonuses)
	if status != OK:
		return status
	status = _apply_bonuses(attribute_set, &"technique", ability.id, definition.technique.bonuses)
	if status != OK:
		return status

	_attributes = attribute_set
	_progression = progression
	_realm_ids.assign(definition.realm_ids)
	_thresholds = thresholds.duplicate()
	_chances = definition.breakthrough_chances.duplicate()
	_failure_losses = definition.failure_losses.duplicate()
	_ability = GmgfAbilityDefinition.new()
	_ability.id = ability.id
	_ability.cooldown_seconds = ability.cooldown_seconds
	_ability.costs = ability.costs.duplicate()
	_abilities = GmgfAbilitySet.new(_time)
	return OK


## A successful use of the technique adds points up to the current threshold.
func cultivate(amount: int) -> GmgfAbilityResult:
	if _closed:
		return GmgfAbilityResult.new(ERR_UNAVAILABLE, &"disposed")
	if _abilities == null:
		return GmgfAbilityResult.new(ERR_UNCONFIGURED, &"unconfigured")
	if amount <= 0:
		return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"invalid_amount")
	var threshold: int = breakthrough_threshold()
	if threshold == 0:
		return GmgfAbilityResult.new(ERR_UNAVAILABLE, &"max_realm")
	if _points == threshold:
		return GmgfAbilityResult.new(ERR_BUSY, &"breakthrough_ready")
	var result: GmgfAbilityResult = _abilities.try_cast(_ability)
	if result.status == OK:
		_points += mini(amount, threshold - _points)
	return result


## A valid attempt consumes points and reports its outcome. Only success commits a new realm.
func attempt_breakthrough() -> GmgfResult:
	if _closed:
		return GmgfResult.failure(&"disposed", "Cultivation session is closed")
	if _progression == null:
		return GmgfResult.failure(&"unconfigured", "Cultivation session has not started")
	var threshold: int = breakthrough_threshold()
	if threshold == 0:
		return GmgfResult.failure(&"max_realm", "No further realm is configured")
	if _points < threshold:
		return GmgfResult.failure(&"insufficient_points", "Cultivation has not reached the threshold")

	var previous_realm: StringName = realm()
	var index: int = _progression.level() - 1
	var advanced: bool = _random.chance(_chances[index])
	if advanced:
		var status: Error = _progression.grant_experience(threshold)
		if status != OK:
			return GmgfResult.failure(&"progression_rejected", "Could not commit realm (%d)" % status)
		_points = 0
	else:
		_points -= _failure_losses[index]
	return GmgfResult.success({
		"advanced": advanced, "previous_realm": previous_realm, "realm": realm(),
		"points_before": threshold, "points_after": _points,
	})


func realm() -> StringName:
	return &"" if _progression == null else _realm_ids[_progression.level() - 1]


func cultivation_points() -> int:
	return _points



## Required pending points to advance one realm, or zero at the final realm or outside a session.
func breakthrough_threshold() -> int:
	if _progression == null or _progression.level() == _progression.max_level():
		return 0
	var level: int = _progression.level()
	return _thresholds[level] - _thresholds[level - 1]


func set_balance(resource_id: StringName, amount: int) -> Error:
	if _closed:
		return ERR_UNAVAILABLE
	return ERR_UNCONFIGURED if _abilities == null else _abilities.set_balance(resource_id, amount)


func balance(resource_id: StringName) -> int:
	return 0 if _abilities == null else _abilities.balance(resource_id)


func attribute_value(attribute_id: StringName) -> float:
	return NAN if _attributes == null else _attributes.get_value(attribute_id)


## Return the F023 trace with a distinct modifier ID for the root and the technique.
func explain_attribute(attribute_id: StringName) -> Dictionary:
	return {} if _attributes == null else _attributes.explain(attribute_id)


func dispose() -> void:
	if _abilities != null:
		_abilities.dispose()
		_progression.dispose()
		_attributes.dispose()
	_abilities = null
	_progression = null
	_attributes = null
	_ability = null
	_time = null
	_random = null
	_realm_ids.clear()
	_thresholds.clear()
	_chances.clear()
	_failure_losses.clear()
	_points = 0
	_closed = true


static func _validate_realms(definition: GmgfCultivationDefinition, thresholds: PackedInt64Array) -> Error:
	var count: int = thresholds.size()
	if (definition.realm_ids.size() != count or definition.breakthrough_chances.size() != count - 1
		or definition.failure_losses.size() != count - 1):
		return ERR_INVALID_PARAMETER
	var seen: Dictionary[StringName, bool] = {}
	for id: StringName in definition.realm_ids:
		if id.is_empty():
			return ERR_INVALID_PARAMETER
		if seen.has(id):
			return ERR_ALREADY_EXISTS
		seen[id] = true
	for index: int in range(count - 1):
		var chance: float = definition.breakthrough_chances[index]
		var loss: int = definition.failure_losses[index]
		if (not is_finite(chance) or chance < 0.0 or chance > 1.0
			or loss <= 0 or loss > thresholds[index + 1] - thresholds[index]):
			return ERR_PARAMETER_RANGE_ERROR
	return OK


static func _apply_bonuses(
	attributes: GmgfAttributeSet, source_type: StringName, source_id: StringName,
	bonuses: Dictionary[StringName, float],
) -> Error:
	var id: StringName = StringName("%s:%s" % [source_type, source_id])
	for attribute_id: StringName in bonuses:
		var status: Error = attributes.add_modifier(attribute_id, id, GmgfAttributeSet.Operation.ADD, bonuses[attribute_id])
		if status != OK:
			return status
	return OK
