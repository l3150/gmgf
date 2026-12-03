class_name GmgfQuest
extends RefCounted
## One owner's runtime instance of a quest. The host forwards committed facts synchronously.

signal completed(quest_id: StringName)

enum State { UNCONFIGURED, AVAILABLE, ACTIVE, COMPLETED, DISPOSED }


class Objective:
	var event_name: StringName
	var subject_id: StringName
	var target_count: int
	var progress: int = 0

	func _init(definition: GmgfQuestObjectiveDefinition) -> void:
		event_name = definition.event_name
		subject_id = definition.subject_id
		target_count = definition.target_count


var _state: State = State.UNCONFIGURED
var _id: StringName = &""
var _repeatable: bool = false
var _objectives: Dictionary[StringName, Objective] = {}
var _counted_events: Dictionary[StringName, bool] = {}
var _notifying: bool = false


## Copy the definition after validating the entire objective list.
func configure(definition: GmgfQuestDefinition) -> Error:
	if _state == State.DISPOSED:
		return ERR_UNAVAILABLE
	if _state != State.UNCONFIGURED:
		return ERR_ALREADY_IN_USE
	if definition == null or definition.id.is_empty() or definition.objectives.is_empty():
		return ERR_INVALID_PARAMETER
	var objectives: Dictionary[StringName, Objective] = {}
	for objective: GmgfQuestObjectiveDefinition in definition.objectives:
		if objective == null or objective.id.is_empty() or objective.event_name.is_empty():
			return ERR_INVALID_PARAMETER
		if objective.target_count <= 0 or objectives.has(objective.id):
			return ERR_INVALID_PARAMETER
		objectives[objective.id] = Objective.new(objective)
	_id = definition.id
	_repeatable = definition.repeatable
	_objectives = objectives
	_state = State.AVAILABLE
	return OK


func state() -> State:
	return _state


## Unknown objectives and released instances return zero.
func progress(objective_id: StringName) -> int:
	var objective: Objective = _objectives.get(objective_id)
	if objective == null:
		return 0
	return objective.progress


func accept() -> Error:
	match _state:
		State.UNCONFIGURED:
			return ERR_UNCONFIGURED
		State.DISPOSED:
			return ERR_UNAVAILABLE
		State.AVAILABLE:
			_state = State.ACTIVE
			return OK
		_:
			return ERR_BUSY


## Count a matching fact once. The host supplies an ID stable across deliveries of that fact.
func report_event(event_id: StringName, event_name: StringName, subject_id: StringName = &"", amount: int = 1) -> Error:
	if _state == State.DISPOSED:
		return ERR_UNAVAILABLE
	if _state == State.UNCONFIGURED:
		return ERR_UNCONFIGURED
	if event_id.is_empty() or event_name.is_empty() or amount <= 0:
		return ERR_INVALID_PARAMETER
	if _counted_events.has(event_id):
		return OK
	if _state != State.ACTIVE:
		return ERR_BUSY

	var changed: bool = false
	var all_complete: bool = true
	for objective: Objective in _objectives.values():
		var remaining: int = objective.target_count - objective.progress
		if remaining > 0 and objective.event_name == event_name and (
			objective.subject_id.is_empty() or objective.subject_id == subject_id
		):
			objective.progress += mini(remaining, amount)
			changed = true
		all_complete = all_complete and objective.progress == objective.target_count

	if changed:
		_counted_events[event_id] = true
		if all_complete:
			_state = State.COMPLETED
			_notifying = true
			completed.emit(_id)
			_notifying = false
	return OK


## A completed repeatable quest becomes available. Previously counted facts stay consumed.
func reset() -> Error:
	if _state == State.UNCONFIGURED:
		return ERR_UNCONFIGURED
	if _state == State.DISPOSED or not _repeatable:
		return ERR_UNAVAILABLE
	if _state != State.COMPLETED or _notifying:
		return ERR_BUSY
	for objective: Objective in _objectives.values():
		objective.progress = 0
	_state = State.AVAILABLE
	return OK


## Permanently close the instance and release objective data, event IDs and listeners.
func dispose() -> Error:
	if _notifying:
		return ERR_BUSY
	_objectives.clear()
	_counted_events.clear()
	for connection: Dictionary in completed.get_connections():
		completed.disconnect(connection["callable"])
	_id = &""
	_repeatable = false
	_state = State.DISPOSED
	return OK
