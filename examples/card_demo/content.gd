extends RefCounted
## Reads the demo's JSON into validated match configuration.

const PLAYER: StringName = &"player"
const ENEMY: StringName = &"enemy"
const DAMAGE: StringName = &"damage"
const HEAL: StringName = &"heal"
const DRAW: StringName = &"draw"
const DATA_DIRECTORY: String = "res://examples/card_demo/data/"

var units: Dictionary
var cards: Dictionary[StringName, Dictionary] = {}
var decks: Dictionary[StringName, Array] = {}
var enemy_policy: Array[StringName] = []
var rules: Dictionary
var diagnostic: String


func read() -> Error:
	var loader: GmgfDataLoader = GmgfDataLoader.new()
	var data: Dictionary = {}
	for name: String in ["units", "cards", "deck", "enemy_policy", "rules"]:
		var result: GmgfResult = loader.load_json(DATA_DIRECTORY.path_join(name + ".json"))
		if not result.ok:
			diagnostic = result.message
			return ERR_FILE_CANT_READ
		data[name] = result.value

	if not data.rules is Dictionary or not _valid_rules(data.rules):
		return _invalid("rules")
	if not data.units is Dictionary or not data.deck is Dictionary:
		return _invalid("units / deck")
	if not data.cards is Array or data.cards.is_empty():
		return _invalid("cards")
	for entry: Variant in data.cards:
		if not entry is Dictionary or not _valid_card(entry):
			return _invalid("cards")
		var id: StringName = StringName(entry.id)
		if cards.has(id):
			return _invalid("cards：重复 ID " + String(id))
		cards[id] = entry

	rules = data.rules
	units = data.units
	for id: StringName in [PLAYER, ENEMY]:
		var unit: Variant = units.get(id)
		var deck: Variant = data.deck.get(id)
		if not unit is Dictionary or not _valid_unit(id, unit):
			return _invalid("units：" + String(id))
		if not deck is Array or deck.size() < int(rules.hand_limit) or not _known_cards(deck):
			return _invalid("deck：" + String(id))
		decks[id] = deck

	if not data.enemy_policy is Array or data.enemy_policy.is_empty() or not _known_cards(data.enemy_policy):
		return _invalid("enemy_policy")
	for id: String in data.enemy_policy:
		enemy_policy.append(StringName(id))
	return OK


func _known_cards(ids: Array) -> bool:
	for id: Variant in ids:
		if not id is String or not cards.has(StringName(id)):
			return false
	return true


static func _valid_rules(values: Dictionary) -> bool:
	for key: String in [
		"seed", "hand_limit", "log_limit", "visible_log_lines", "effect_max_stacks",
		"capture_mid_round", "capture_round_limit",
	]:
		if not _whole(values.get(key)) or values[key] <= 0:
			return false
	var duration: Variant = values.get("effect_seconds")
	return ((duration is float or duration is int) and is_finite(duration) and duration > 0
		and values.visible_log_lines <= values.log_limit and values.capture_mid_round <= values.capture_round_limit)


static func _valid_unit(id: StringName, unit: Dictionary) -> bool:
	return (unit.get("id") == String(id) and _has_text(unit.get("name"))
		and _whole(unit.get("max_health")) and unit.max_health > 0
		and _whole(unit.get("energy_per_turn")))


static func _valid_card(card: Dictionary) -> bool:
	return (_has_text(card.get("id")) and _has_text(card.get("name"))
		and card.get("effect") in [String(DAMAGE), String(HEAL), String(DRAW)]
		and _whole(card.get("cost")) and _whole(card.get("amount")))


static func _has_text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func _whole(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0 and value == int(value)


func _invalid(file: String) -> Error:
	diagnostic = "卡牌配置无效：%s%s" % [DATA_DIRECTORY, file]
	return ERR_INVALID_DATA
