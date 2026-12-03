class_name GmgfRpgKit
extends RefCounted
## Owns one character's equipment, abilities, progression and quests.

class Skill:
	var definition: GmgfAbilityDefinition
	var minimum_level: int

	func _init(source: GmgfAbilityDefinition, required_level: int) -> void:
		definition = GmgfAbilityDefinition.new()
		definition.id = source.id
		definition.costs = source.costs.duplicate()
		definition.cooldown_seconds = source.cooldown_seconds
		definition.requires_target = source.requires_target
		minimum_level = required_level


class QuestRecord:
	var quest: GmgfQuest = GmgfQuest.new()
	var handed_in: bool = false


var _time: GmgfTimeService
var _attributes: GmgfAttributeSet
var _equipment: GmgfEquipmentSet
var _progression: GmgfProgression
var _abilities: GmgfAbilitySet
var _skills: Dictionary[StringName, Skill] = {}
var _quests: Dictionary[StringName, QuestRecord] = {}
var _valid_targets: Array[StringName] = []


func _init(time: GmgfTimeService) -> void:
	_time = time


## Stage the whole configuration so a rejected start can be retried.
func start(
	attributes: Array[GmgfAttributeDefinition],
	slots: Dictionary[StringName, StringName],
	progression: GmgfProgressionDefinition
) -> Error:
	if _time == null:
		return ERR_UNAVAILABLE
	if _attributes != null:
		return ERR_ALREADY_IN_USE
	var attribute_set: GmgfAttributeSet = GmgfAttributeSet.new()
	for definition: GmgfAttributeDefinition in attributes:
		var status: Error = attribute_set.declare(definition)
		if status != OK:
			return status
	var equipment: GmgfEquipmentSet = GmgfEquipmentSet.new(attribute_set)
	for slot_id: StringName in slots:
		if not equipment.declare_slot(slot_id, slots[slot_id]).ok:
			return ERR_INVALID_PARAMETER
	var growth: GmgfProgression = GmgfProgression.new()
	var status: Error = growth.configure(progression, attribute_set)
	if status != OK:
		return status

	_attributes = attribute_set
	_equipment = equipment
	_progression = growth
	_abilities = GmgfAbilitySet.new(_time, _validate_target)
	return OK


func equip(slot_id: StringName, definition: GmgfEquipmentDefinition) -> GmgfResult:
	if _equipment == null:
		return _equipment_unavailable()
	return _equipment.equip(slot_id, definition)


func unequip(slot_id: StringName) -> GmgfResult:
	if _equipment == null:
		return _equipment_unavailable()
	return _equipment.unequip(slot_id)


func equipped_item(slot_id: StringName) -> StringName:
	return &"" if _equipment == null else _equipment.equipped_item(slot_id)


func attribute_value(attribute_id: StringName) -> float:
	return NAN if _attributes == null else _attributes.get_value(attribute_id)


func grant_experience(amount: int) -> Error:
	return _status() if _progression == null else _progression.grant_experience(amount)


func level() -> int:
	return 0 if _progression == null else _progression.level()


func experience() -> int:
	return 0 if _progression == null else _progression.experience()


## Register a skill with a host-defined minimum level and copied cast configuration.
func register_skill(definition: GmgfAbilityDefinition, minimum_level: int = 1) -> Error:
	if _abilities == null:
		return _status()
	if definition == null or definition.id.is_empty() or minimum_level < 1:
		return ERR_INVALID_PARAMETER
	if minimum_level > _progression.max_level():
		return ERR_PARAMETER_RANGE_ERROR
	if _skills.has(definition.id):
		return ERR_ALREADY_EXISTS
	_skills[definition.id] = Skill.new(definition, minimum_level)
	return OK


func set_balance(resource_id: StringName, amount: int) -> Error:
	return _status() if _abilities == null else _abilities.set_balance(resource_id, amount)


func balance(resource_id: StringName) -> int:
	return 0 if _abilities == null else _abilities.balance(resource_id)


## A nonempty target must appear in the host's current list of valid targets for this cast.
func cast(
	skill_id: StringName, target_id: StringName = &"", valid_targets: Array[StringName] = []
) -> GmgfAbilityResult:
	if _abilities == null:
		return GmgfAbilityResult.new(_status(), &"disposed" if _time == null else &"unconfigured")
	var skill: Skill = _skills.get(skill_id)
	if skill == null:
		return GmgfAbilityResult.new(ERR_DOES_NOT_EXIST, &"skill_not_found")
	if level() < skill.minimum_level:
		return GmgfAbilityResult.new(ERR_UNAVAILABLE, &"level_required")
	_valid_targets = valid_targets
	var result: GmgfAbilityResult = _abilities.try_cast(skill.definition, target_id)
	_valid_targets = []
	return result


func remaining_cooldown(skill_id: StringName) -> float:
	return 0.0 if _abilities == null else _abilities.remaining_cooldown(skill_id)


func offer_quest(definition: GmgfQuestDefinition) -> Error:
	if _attributes == null:
		return _status()
	if definition == null:
		return ERR_INVALID_PARAMETER
	if _quests.has(definition.id):
		return ERR_ALREADY_EXISTS
	var record: QuestRecord = QuestRecord.new()
	var status: Error = record.quest.configure(definition)
	if status == OK:
		_quests[definition.id] = record
	return status


func accept_quest(quest_id: StringName) -> Error:
	if _attributes == null:
		return _status()
	var record: QuestRecord = _quests.get(quest_id)
	if record == null:
		return ERR_DOES_NOT_EXIST
	if record.handed_in:
		var status: Error = record.quest.reset()
		if status != OK:
			return status
		record.handed_in = false
	return record.quest.accept()


## Forward a committed fact with the same ID on repeated deliveries.
func report_quest_event(
	quest_id: StringName, event_id: StringName, event_name: StringName,
	subject_id: StringName = &"", amount: int = 1
) -> Error:
	if _attributes == null:
		return _status()
	var record: QuestRecord = _quests.get(quest_id)
	if record == null:
		return ERR_DOES_NOT_EXIST
	return record.quest.report_event(event_id, event_name, subject_id, amount)


## Objective completion makes a quest eligible for one explicit hand-in per cycle.
func hand_in_quest(quest_id: StringName) -> Error:
	if _attributes == null:
		return _status()
	var record: QuestRecord = _quests.get(quest_id)
	if record == null:
		return ERR_DOES_NOT_EXIST
	if record.handed_in:
		return ERR_ALREADY_EXISTS
	if record.quest.state() != GmgfQuest.State.COMPLETED:
		return ERR_BUSY
	record.handed_in = true
	return OK


func quest_state(quest_id: StringName) -> GmgfQuest.State:
	var record: QuestRecord = _quests.get(quest_id)
	if record != null:
		return record.quest.state()
	return GmgfQuest.State.DISPOSED if _time == null else GmgfQuest.State.UNCONFIGURED


func quest_progress(quest_id: StringName, objective_id: StringName) -> int:
	var record: QuestRecord = _quests.get(quest_id)
	return 0 if record == null else record.quest.progress(objective_id)


func quest_handed_in(quest_id: StringName) -> bool:
	var record: QuestRecord = _quests.get(quest_id)
	return record != null and record.handed_in


## Release owned components and the borrowed clock. Safe to call again.
func dispose() -> void:
	for record: QuestRecord in _quests.values():
		record.quest.dispose()
	_quests.clear()
	_skills.clear()
	_valid_targets = []
	if _abilities != null:
		_abilities.dispose()
		_progression.dispose()
		_equipment.dispose()
		_attributes.dispose()
	_abilities = null
	_progression = null
	_equipment = null
	_attributes = null
	_time = null


func _status() -> Error:
	return ERR_UNAVAILABLE if _time == null else ERR_UNCONFIGURED


func _equipment_unavailable() -> GmgfResult:
	if _time == null:
		return GmgfResult.failure(&"disposed", "RPGKit character is closed")
	return GmgfResult.failure(&"unconfigured", "RPGKit character has not started")


func _validate_target(_skill_id: StringName, target_id: StringName) -> bool:
	return _valid_targets.has(target_id)
