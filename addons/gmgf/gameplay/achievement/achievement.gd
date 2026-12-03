class_name GmgfAchievement
extends RefCounted
## One owner's counters and threshold achievements. The host supplies committed increments.

signal unlocked(achievement_id: StringName)

enum State { UNCONFIGURED, ACTIVE, DISPOSED }

const _MAX_COUNT: int = 9223372036854775807


class Threshold:
	var statistic_id: StringName
	var count: int

	func _init(definition: GmgfAchievementDefinition) -> void:
		statistic_id = definition.statistic_id
		count = definition.threshold


var _state: State = State.UNCONFIGURED
var _thresholds: Dictionary[StringName, Threshold] = {}
var _counters: Dictionary[StringName, int] = {}
var _notifying: bool = false


## Copy and validate the definitions once. An empty list enables statistics alone.
func configure(definitions: Array[GmgfAchievementDefinition]) -> Error:
	if _state == State.DISPOSED:
		return ERR_UNAVAILABLE
	if _state == State.ACTIVE:
		return ERR_ALREADY_IN_USE
	var thresholds: Dictionary[StringName, Threshold] = {}
	for definition: GmgfAchievementDefinition in definitions:
		if definition == null or definition.id.is_empty() or definition.statistic_id.is_empty():
			return ERR_INVALID_PARAMETER
		if definition.threshold <= 0 or thresholds.has(definition.id):
			return ERR_INVALID_PARAMETER
		thresholds[definition.id] = Threshold.new(definition)
	_thresholds = thresholds
	_state = State.ACTIVE
	return OK


func count(statistic_id: StringName) -> int:
	return _counters.get(statistic_id, 0)


func is_unlocked(achievement_id: StringName) -> bool:
	var rule: Threshold = _thresholds.get(achievement_id)
	return rule != null and count(rule.statistic_id) >= rule.count


## Commit the count before notifying each newly crossed threshold in definition order.
func increment(statistic_id: StringName, amount: int = 1) -> Error:
	var writable: Error = _write_status()
	if writable != OK:
		return writable
	if statistic_id.is_empty() or amount <= 0:
		return ERR_INVALID_PARAMETER
	var before: int = count(statistic_id)
	if amount > _MAX_COUNT - before:
		return ERR_PARAMETER_RANGE_ERROR
	var after: int = before + amount
	_counters[statistic_id] = after
	_notifying = true
	for achievement_id: StringName in _thresholds:
		var rule: Threshold = _thresholds[achievement_id]
		if rule.statistic_id == statistic_id and before < rule.count and after >= rule.count:
			unlocked.emit(achievement_id)
	_notifying = false
	return OK


## Export detached, save-compatible data in lexicographic statistic ID order.
func snapshot() -> Dictionary:
	var ids: Array[String] = []
	for statistic_id: StringName in _counters:
		ids.append(String(statistic_id))
	ids.sort()
	var counters: Array[Dictionary] = []
	for id: String in ids:
		counters.append({"id": id, "count": count(StringName(id))})
	return {"counters": counters}


## Replace the whole checkpoint after validation. Loading never emits unlocks.
func restore(checkpoint: Dictionary) -> Error:
	var writable: Error = _write_status()
	if writable != OK:
		return writable
	var rows: Variant = checkpoint.get("counters")
	if not rows is Array:
		return ERR_INVALID_DATA
	var restored: Dictionary[StringName, int] = {}
	for row: Variant in rows:
		if not row is Dictionary:
			return ERR_INVALID_DATA
		var id: Variant = row.get("id")
		var amount: Variant = row.get("count")
		if not id is String or id.is_empty() or not amount is int or amount <= 0:
			return ERR_INVALID_DATA
		var statistic_id: StringName = StringName(id)
		if restored.has(statistic_id):
			return ERR_INVALID_DATA
		restored[statistic_id] = amount
	_counters = restored
	return OK


## Permanently close the instance and release all configuration, counters and listeners.
func dispose() -> Error:
	if _notifying:
		return ERR_BUSY
	_state = State.DISPOSED
	_thresholds.clear()
	_counters.clear()
	for connection: Dictionary in unlocked.get_connections():
		unlocked.disconnect(connection["callable"])
	return OK


func _write_status() -> Error:
	if _state == State.UNCONFIGURED:
		return ERR_UNCONFIGURED
	if _state == State.DISPOSED:
		return ERR_UNAVAILABLE
	return ERR_BUSY if _notifying else OK
