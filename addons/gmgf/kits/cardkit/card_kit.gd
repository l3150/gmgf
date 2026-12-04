class_name GmgfCardKit
extends RefCounted
## Owns one match. The host supplies decks, card rules and game time.

class Participant extends RefCounted:
	var piles: GmgfCardPiles = GmgfCardPiles.new()
	var abilities: GmgfAbilitySet
	var effects: GmgfEffectSet
	var definitions: Dictionary[StringName, GmgfCardKitDefinition] = {}


var _random: GmgfRandomService
var _time: GmgfTimeService
var _turns: GmgfTurnManager = GmgfTurnManager.new()
var _participants: Dictionary[StringName, Participant] = {}
var _pending_effect: GmgfEffectDefinition
var _pending_target: StringName


func _init(random: GmgfRandomService, time: GmgfTimeService) -> void:
	_random = random
	_time = time


## Order determines turns. Each deck array is ordered from bottom to top.
func start(order: Array[StringName], decks: Dictionary[StringName, Array]) -> Error:
	if _random == null or _time == null:
		return ERR_UNAVAILABLE
	if not _participants.is_empty():
		return ERR_BUSY
	var turns: GmgfTurnManager = GmgfTurnManager.new()
	var status: Error = turns.start(order)
	if status != OK:
		return status
	if decks.size() != order.size():
		return ERR_INVALID_PARAMETER
	var participants: Dictionary[StringName, Participant] = {}
	for id: StringName in order:
		if not decks.has(id):
			return ERR_INVALID_PARAMETER
		var participant: Participant = Participant.new()
		var pile_definitions: Array[GmgfCardDefinition] = []
		for entry: Variant in decks[id]:
			if not entry is GmgfCardKitDefinition:
				return ERR_INVALID_PARAMETER
			var definition: GmgfCardKitDefinition = entry
			if definition.id.is_empty() or definition.ability == null:
				return ERR_INVALID_PARAMETER
			if participant.definitions.get(definition.id, definition) != definition:
				return ERR_ALREADY_IN_USE
			participant.definitions[definition.id] = definition
			pile_definitions.append(definition)
		status = participant.piles.configure(pile_definitions, _random)
		if status != OK:
			return status
		participant.abilities = GmgfAbilitySet.new(_time, _validate_target)
		participant.effects = GmgfEffectSet.new(_time)
		participants[id] = participant
	_participants = participants
	_turns = turns
	return OK


func current_participant() -> StringName:
	return _turns.current_participant()


func round_number() -> int:
	return _turns.round_number()


func shuffle_deck(id: StringName) -> Error:
	var participant: Participant = _participants.get(id)
	return ERR_DOES_NOT_EXIST if participant == null else participant.piles.shuffle()


func draw() -> GmgfCardInstance:
	return draw_for(current_participant())


## Moves the named participant's top card into their hand without advancing the turn.
func draw_for(id: StringName) -> GmgfCardInstance:
	var participant: Participant = _participants.get(id)
	if participant == null or _pending_effect != null:
		return null
	return participant.piles.draw()


## Pays the card's ability cost and moves the card to discard after a successful cast.
func play(card: GmgfCardInstance, target_id: StringName = &"") -> GmgfAbilityResult:
	var source: StringName = current_participant()
	var participant: Participant = _participants.get(source)
	if participant == null:
		return GmgfAbilityResult.new(ERR_UNAVAILABLE, &"kit_unavailable")
	if _pending_effect != null:
		return GmgfAbilityResult.new(ERR_BUSY, &"pending_resolution")
	if not participant.piles.hand_cards().has(card):
		return GmgfAbilityResult.new(ERR_DOES_NOT_EXIST, &"card_not_in_hand")
	var definition: GmgfCardKitDefinition = participant.definitions[card.definition_id()]
	var effect: GmgfEffectDefinition = definition.effect
	if effect != null and (
		effect.id.is_empty() or not is_finite(effect.duration_seconds)
		or effect.duration_seconds <= 0.0 or effect.max_stacks < 1
	):
		return GmgfAbilityResult.new(ERR_INVALID_PARAMETER, &"invalid_card_effect")
	var result: GmgfAbilityResult = participant.abilities.try_cast(definition.ability, target_id)
	if result.status != OK:
		return result
	# The kit owns the hand and the cast only calls its read-only target validator.
	participant.piles.discard(card)
	if effect != null:
		_pending_effect = GmgfEffectDefinition.new()
		_pending_effect.id = effect.id
		_pending_effect.duration_seconds = effect.duration_seconds
		_pending_effect.max_stacks = effect.max_stacks
		_pending_target = source if target_id.is_empty() else target_id
	return result


## Applies the staged effect once. A failure preserves it for retry.
func resolve_play() -> Error:
	if _participants.is_empty():
		return ERR_UNAVAILABLE
	if _pending_effect == null:
		return ERR_DOES_NOT_EXIST
	var target: Participant = _participants[_pending_target]
	var status: Error = target.effects.apply(_pending_effect, current_participant())
	if status == OK:
		_pending_effect = null
		_pending_target = &""
	return status


func end_turn() -> Error:
	if _pending_effect != null:
		return ERR_BUSY
	return _turns.end_turn()


func set_balance(id: StringName, resource_id: StringName, amount: int) -> Error:
	var participant: Participant = _participants.get(id)
	return ERR_DOES_NOT_EXIST if participant == null else participant.abilities.set_balance(resource_id, amount)


func balance(id: StringName, resource_id: StringName) -> int:
	var participant: Participant = _participants.get(id)
	return 0 if participant == null else participant.abilities.balance(resource_id)


func cooldown(id: StringName, ability_id: StringName) -> float:
	var participant: Participant = _participants.get(id)
	return 0.0 if participant == null else participant.abilities.remaining_cooldown(ability_id)


func hand_cards(id: StringName) -> Array[GmgfCardInstance]:
	var participant: Participant = _participants.get(id)
	if participant == null:
		return []
	return participant.piles.hand_cards()


func discarded_cards(id: StringName) -> Array[GmgfCardInstance]:
	var participant: Participant = _participants.get(id)
	if participant == null:
		return []
	return participant.piles.discarded_cards()


func effect_stacks(target_id: StringName, effect_id: StringName, source_id: StringName) -> int:
	var target: Participant = _participants.get(target_id)
	return 0 if target == null else target.effects.stack_count(effect_id, source_id)


## Cancels pending work and owned timers, then releases all session references.
func dispose() -> void:
	_pending_effect = null
	_pending_target = &""
	for participant: Participant in _participants.values():
		participant.effects.dispose()
		participant.abilities.dispose()
		participant.piles.dispose()
	_participants.clear()
	_turns.dispose()
	_random = null
	_time = null


func _validate_target(_ability_id: StringName, target_id: StringName) -> bool:
	return _participants.has(target_id)
