class_name GmgfDialogue
extends RefCounted
## One active dialogue at a time, advanced explicitly by the host.

var _nodes: Dictionary[StringName, GmgfDialogueNodeDefinition] = {}
var _current_node: GmgfDialogueNodeDefinition
var _localization: GmgfLocalizationService
var _disposed: bool = false


## Validate and copy the graph before opening a session.
func start(definition: GmgfDialogueDefinition, localization: GmgfLocalizationService) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if is_open():
		return ERR_BUSY
	if definition == null or localization == null:
		return ERR_INVALID_PARAMETER

	var graph: GmgfDialogueDefinition = definition.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as GmgfDialogueDefinition
	var nodes: Dictionary[StringName, GmgfDialogueNodeDefinition] = {}
	for node: GmgfDialogueNodeDefinition in graph.nodes:
		if node == null or node.id.is_empty() or nodes.has(node.id):
			return ERR_INVALID_DATA
		nodes[node.id] = node
	if not nodes.has(graph.entry_node_id):
		return ERR_INVALID_DATA
	for node: GmgfDialogueNodeDefinition in nodes.values():
		if not _valid_node(node, nodes):
			return ERR_INVALID_DATA

	_nodes = nodes
	_localization = localization
	_enter(graph.entry_node_id)
	return OK


func is_open() -> bool:
	return _current_node != null


func current_node_id() -> StringName:
	return _current_node.id if is_open() else &""


## Resolve the current line with the host's current language and fallback chain.
func current_text() -> String:
	if not is_open() or _current_node.text_key.is_empty():
		return ""
	return _localization.t(_current_node.text_key)


## Return a fresh map from visible choice ID to localized label, in definition order.
func available_choices(conditions: Dictionary[StringName, bool] = {}) -> Dictionary[StringName, String]:
	var choices: Dictionary[StringName, String] = {}
	if is_open():
		for choice: GmgfDialogueChoiceDefinition in _current_node.choices:
			if _condition_met(choice, conditions):
				choices[choice.id] = _localization.t(choice.text_key)
	return choices


## Recheck the choice against the current node and the supplied condition snapshot.
func choose(choice_id: StringName, conditions: Dictionary[StringName, bool] = {}) -> Error:
	if not is_open():
		return ERR_UNAVAILABLE
	for choice: GmgfDialogueChoiceDefinition in _current_node.choices:
		if choice.id != choice_id:
			continue
		if not _condition_met(choice, conditions):
			return ERR_UNAUTHORIZED
		_enter(choice.target_node_id)
		return OK
	return ERR_DOES_NOT_EXIST


## Permanently close the instance and release session references.
func dispose() -> void:
	_close()
	_disposed = true



func _enter(node_id: StringName) -> void:
	var node: GmgfDialogueNodeDefinition = _nodes[node_id]
	if node.terminal:
		_close()
	else:
		_current_node = node


func _close() -> void:
	_current_node = null
	_nodes.clear()
	_localization = null


static func _condition_met(choice: GmgfDialogueChoiceDefinition, conditions: Dictionary[StringName, bool]) -> bool:
	return choice.condition_id.is_empty() or conditions.get(choice.condition_id, false)


static func _valid_node(node: GmgfDialogueNodeDefinition, nodes: Dictionary[StringName, GmgfDialogueNodeDefinition]) -> bool:
	if node.terminal:
		return node.choices.is_empty() and node.text_key.is_empty()
	if node.choices.is_empty():
		return false
	var choice_ids: Dictionary[StringName, bool] = {}
	for choice: GmgfDialogueChoiceDefinition in node.choices:
		if choice == null or choice.id.is_empty() or choice.text_key.is_empty():
			return false
		if choice_ids.has(choice.id) or not nodes.has(choice.target_node_id):
			return false
		choice_ids[choice.id] = true
	return true
