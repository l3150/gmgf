class_name GmgfFaction
extends RefCounted
## One scope's directed faction relations. Faction IDs are registered tags.

var _registry: GmgfTagRegistry
var _minimum: int = 0
var _maximum: int = 0
var _relations: Dictionary[StringName, Dictionary] = {}
var _disposed: bool = false


## Enable an empty relation table. The inclusive range must contain neutral zero.
func configure(registry: GmgfTagRegistry, minimum: int, maximum: int) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _registry != null:
		return ERR_ALREADY_IN_USE
	if registry == null or minimum > 0 or maximum < 0:
		return ERR_INVALID_PARAMETER
	_registry = registry
	_minimum = minimum
	_maximum = maximum
	return OK


## Replace only the source-to-target value. Success returns the stored value.
func set_relation(source_id: StringName, target_id: StringName, value: int) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(GmgfTagRegistry.DISPOSED, "阵营关系表已释放")
	if _registry == null:
		return GmgfResult.failure(&"unconfigured", "阵营关系表尚未配置")
	for id: StringName in [source_id, target_id]:
		var definition: GmgfResult = _registry.exclusive_group(id)
		if not definition.ok:
			return definition
	var stored: int = clampi(value, _minimum, _maximum)
	var outgoing: Dictionary = _relations.get(source_id, {})
	outgoing[target_id] = stored
	_relations[source_id] = outgoing
	return GmgfResult.success(stored)


func get_relation(source_id: StringName, target_id: StringName) -> int:
	var outgoing: Dictionary = _relations.get(source_id, {})
	return outgoing.get(target_id, 0)


## Stateless predicate; the host supplies the exclusive hostility threshold.
static func is_hostile(relation: int, hostile_below: int) -> bool:
	return relation < hostile_below


## Close this table and release the shared registry without modifying it.
func dispose() -> void:
	_disposed = true
	_relations.clear()
	_registry = null
