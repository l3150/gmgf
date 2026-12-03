class_name GmgfTurnManager
extends RefCounted
## Synchronous turn order for one session. The owner supplies participant IDs and actions.

enum TurnKind { NONE, REGULAR, EXTRA }

var _order: Array[StringName] = []
var _extra_turns: Array[StringName] = []
var _actions: Array[Callable] = []
var _regular_index: int = 0
var _round: int = 0
var _participant: StringName = &""
var _kind: TurnKind = TurnKind.NONE
var _dispatching: bool = false
var _disposed: bool = false


func start(order: Array[StringName]) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _round > 0:
		return ERR_BUSY
	if order.is_empty():
		return ERR_INVALID_PARAMETER
	var seen: Dictionary[StringName, bool] = {}
	for participant: StringName in order:
		if participant == &"" or seen.has(participant):
			return ERR_INVALID_PARAMETER
		seen[participant] = true
	_order.assign(order)
	_round = 1
	_select_next_turn()
	return OK


func current_participant() -> StringName:
	return _participant


func current_kind() -> TurnKind:
	return _kind


func round_number() -> int:
	return _round


func queue_extra_turn(participant: StringName) -> Error:
	var status: Error = _request_status()
	if status != OK:
		return status
	if not _order.has(participant):
		return ERR_INVALID_PARAMETER
	_extra_turns.append(participant)
	return OK


func queue_action(action: Callable) -> Error:
	var status: Error = _request_status()
	if status != OK:
		return status
	if not action.is_valid() or action.get_argument_count() != 0:
		return ERR_INVALID_PARAMETER
	_actions.append(action)
	return OK


func end_turn() -> Error:
	return _finish_turn(true)


func skip_turn() -> Error:
	return _finish_turn(false)


func dispose() -> Error:
	if _dispatching:
		return ERR_BUSY
	_disposed = true
	_order.clear()
	_extra_turns.clear()
	_actions.clear()
	_regular_index = 0
	_round = 0
	_participant = &""
	_kind = TurnKind.NONE
	return OK


func _finish_turn(count_round: bool) -> Error:
	var status: Error = _request_status()
	if status != OK:
		return status
	if _kind == TurnKind.REGULAR:
		_regular_index = (_regular_index + 1) % _order.size()
		if _regular_index == 0 and count_round:
			_round += 1
	_participant = &""
	_kind = TurnKind.NONE
	_dispatching = true
	for action: Callable in _actions:
		if action.is_valid():
			action.call()
		else:
			status = ERR_DOES_NOT_EXIST
	_actions.clear()
	_dispatching = false
	_select_next_turn()
	return status


func _select_next_turn() -> void:
	if not _extra_turns.is_empty():
		_participant = _extra_turns.pop_front()
		_kind = TurnKind.EXTRA
	else:
		_participant = _order[_regular_index]
		_kind = TurnKind.REGULAR


func _request_status() -> Error:
	if _dispatching:
		return ERR_BUSY
	if _round == 0:
		return ERR_UNAVAILABLE
	return OK
