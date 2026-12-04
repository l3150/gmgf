extends RefCounted

const Assembly = preload("res://examples/card_demo/assembly.gd")
const Content = preload("res://examples/card_demo/content.gd")
const Match = preload("res://examples/card_demo/match.gd")
const PLAYER: StringName = Match.PLAYER
const ENEMY: StringName = Match.ENEMY
const ENERGY: StringName = Match.ENERGY
const SEED: int = 931
const DEMO: String = "res://examples/card_demo"
const EVIDENCE: String = "res://docs/evidence/carddemo"


class Fixture extends RefCounted:
	var host: GmgfModuleHost = Assembly.create_host()
	var game: Match = Match.new(host)
	var startup: GmgfStartResult
	var kit: GmgfCardKit
	var health: Assembly.HealthModule
	var attributes: Assembly.AttributeModule
	var time: GmgfTimeService
	var random: GmgfRandomService

	func start() -> Error:
		startup = host.start()
		var error: Error = game.setup(startup, SEED)
		if error == OK:
			kit = startup.entry.get_service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit
			health = startup.entry.get_service(Assembly.HEALTH) as Assembly.HealthModule
			attributes = startup.entry.get_service(Assembly.ATTRIBUTES) as Assembly.AttributeModule
			time = startup.entry.get_service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
			random = startup.entry.get_service(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
		return error

	func snapshot() -> Dictionary:
		return {
			"status": game.status(), "enemy_hand": kit.hand_cards(ENEMY),
			"discard": [kit.discarded_cards(PLAYER), kit.discarded_cards(ENEMY)],
			"enemy_energy": kit.balance(ENEMY, ENERGY), "actor": kit.current_participant(),
			"time": time.game_time(), "timers": time.pending(), "rng": random.snapshot(),
			"log": game.log_lines(), "outcome": game.outcome(),
		}


static func run(check: Callable) -> void:
	var fixture: Fixture = _start(check, "opening")
	if fixture == null:
		return
	_check_opening(check, fixture)
	_check_status(check, fixture, "opening")
	_check_play_and_rejections(check, fixture)
	fixture.game.close()
	_check_heal_and_draw(check)
	_check_exhaustion(check)
	_check_enemy_and_restart(check)
	_check_outcomes_and_replay(check)
	_check_log_cap(check)
	_check_startup_failure(check)
	_check_source(check)
	_check_screenshots(check)
	_check_scope(check)


static func _start(check: Callable, name: String) -> Fixture:
	var fixture: Fixture = Fixture.new()
	var result: Error = fixture.start()
	check.call(result == OK, "F050-fixture-%s setup=%d diagnostic=%s" % [name, result, fixture.game.diagnostic])
	return fixture if result == OK else null


static func _check_opening(check: Callable, fixture: Fixture) -> void:
	var expected: Array[String] = [
		"service.random.module", "service.time.module", "gameplay.attribute", "gameplay.health",
		"gameplay.effect", "gameplay.card", "gameplay.ability", "gameplay.turn", "kit.cardkit.module",
	]
	var actual: Array[String] = fixture.startup.started.duplicate()
	actual.sort()
	expected.sort()
	check.call(actual == expected and fixture.startup.started.back() == "kit.cardkit.module"
		and fixture.startup.started.find("gameplay.attribute") < fixture.startup.started.find("gameplay.health"),
		"F050-A8-profile-started actual=%s" % [fixture.startup.started])
	var state: Dictionary = fixture.game.status()
	var enemy_hand: Array[StringName] = _ids(fixture.kit.hand_cards(ENEMY))
	check.call(state.hand.size() == 5 and enemy_hand.size() == 5 and state.round == 1
		and fixture.kit.current_participant() == PLAYER and state.phase == Match.PLAYER_TURN,
		"F050-A7-opening-deal player=%s enemy=%s round=%d actor=%s phase=%s"
		% [_hand_ids(state.hand), enemy_hand, state.round, fixture.kit.current_participant(), state.phase])
	var balances: Array[int] = [fixture.kit.balance(PLAYER, ENERGY), fixture.kit.balance(ENEMY, ENERGY)]
	check.call(balances == [3, 2], "F050-A7-opening-balances actual=%s" % [balances])


static func _check_status(check: Callable, fixture: Fixture, step: String) -> void:
	var state: Dictionary = fixture.game.status()
	var player: GmgfHealthComponent = fixture.health.unit(PLAYER)
	var enemy: GmgfHealthComponent = fixture.health.unit(ENEMY)
	var expected: Dictionary = {
		"player_hp": player.current_health(), "player_max": player.maximum_health(),
		"enemy_hp": enemy.current_health(), "enemy_max": enemy.maximum_health(),
		"energy": fixture.kit.balance(PLAYER, ENERGY),
		"energy_max": int(fixture.attributes.unit(PLAYER).get_value(Assembly.ENERGY_PER_TURN)),
		"round": fixture.kit.round_number(),
		"phase": Match.ENEMY_TURN if fixture.kit.current_participant() == ENEMY else Match.PLAYER_TURN,
	}
	var content: Content = Content.new()
	var read_error: Error = content.read()
	var hand: Array[Dictionary] = []
	for card: GmgfCardInstance in fixture.kit.hand_cards(PLAYER):
		var id: StringName = card.definition_id()
		var definition: Dictionary = content.cards[id]
		hand.append({
			"id": id, "name": definition.name, "cost": int(definition.cost),
			"effect": StringName(definition.effect), "amount": int(definition.amount),
			"playable": expected.phase == Match.PLAYER_TURN and expected.energy >= int(definition.cost),
		})
	expected.hand = hand
	for field: String in expected:
		check.call(read_error == OK and state.get(field) == expected[field],
			"F050-A8-status-%s-%s actual=%s module=%s"
			% [step, field, state.get(field), expected[field]])


static func _check_play_and_rejections(check: Callable, fixture: Fixture) -> void:
	var before: Dictionary = fixture.game.status()
	var first_card: GmgfCardInstance = fixture.kit.hand_cards(PLAYER).front()
	var discard_before: int = fixture.kit.discarded_cards(PLAYER).size()
	var result: Dictionary = fixture.game.play_card(&"strike")
	var after: Dictionary = fixture.game.status()
	var discarded: Array[GmgfCardInstance] = fixture.kit.discarded_cards(PLAYER)
	check.call(result.ok and after.energy == before.energy - 1,
		"F050-A2-energy ok=%s %d → %d cost=1" % [result.ok, before.energy, after.energy])
	check.call(after.hand.size() == before.hand.size() - 1,
		"F050-A2-hand-count %d → %d" % [before.hand.size(), after.hand.size()])
	check.call(discarded.size() == discard_before + 1 and discarded.back() == first_card,
		"F050-A2-discard-instance %d → %d ids=%s same_instance=%s"
		% [discard_before, discarded.size(), _ids(discarded), discarded.back() == first_card])
	check.call(result.ok and result.damage == 6 and before.enemy_hp - after.enemy_hp == 6,
		"F050-A3-strike-hp %d → %d damage=%d" % [before.enemy_hp, after.enemy_hp, result.damage])
	check.call(is_equal_approx(fixture.time.game_time(), 1.0) and fixture.time.pending() == 0,
		"F050-A2-effect-settled game_time=%s pending=%d" % [fixture.time.game_time(), fixture.time.pending()])
	fixture.game.play_card(&"strike")
	fixture.game.play_card(&"strike")
	var denied_before: Dictionary = fixture.snapshot()
	var denied: Dictionary = fixture.game.play_card(&"guard")
	var denied_after: Dictionary = fixture.snapshot()
	check.call(not denied.ok and denied.reason == &"insufficient_energy" and denied_before == denied_after,
		"F050-A4-insufficient-energy reason=%s energy=%d/%d hand=%s/%s state_equal=%s"
		% [denied.get("reason"), denied_before.status.energy, denied_after.status.energy,
		_hand_ids(denied_before.status.hand), _hand_ids(denied_after.status.hand), denied_before == denied_after])

	var end: Error = fixture.kit.end_turn()
	fixture.kit.set_balance(PLAYER, ENERGY, 3)
	denied_before = fixture.snapshot()
	denied = fixture.game.play_card(&"guard")
	denied_after = fixture.snapshot()
	check.call(end == OK and not denied.ok and denied.reason == &"not_player_turn" and denied_before == denied_after,
		"F050-A4-not-player-turn actor=%s phase=%s energy=%d reason=%s state_equal=%s"
		% [denied_after.actor, denied_after.status.phase, denied_after.status.energy,
		denied.get("reason"), denied_before == denied_after])
	_check_status(check, fixture, "enemy_turn")


static func _check_heal_and_draw(check: Callable) -> void:
	var fixture: Fixture = _start(check, "focus")
	if fixture == null:
		return
	var before: Dictionary = fixture.game.status()
	var zero: Dictionary = fixture.game.play_card(&"guard")
	check.call(zero.ok and zero.heal == 0 and fixture.game.status().player_hp == before.player_hp,
		"F050-A3-zero-guard ok=%s heal=%d hp=%d → %d"
		% [zero.ok, zero.heal, before.player_hp, fixture.game.status().player_hp])
	var hit: Dictionary = fixture.game.play_card(&"strike")
	var drawn_before: int = fixture.game.status().hand.size()
	var focus: Dictionary = fixture.game.play_card(&"focus")
	var drawn_after: int = fixture.game.status().hand.size()
	check.call(hit.ok and focus.ok and focus.drawn == 2 and drawn_after == drawn_before - 1 + focus.drawn,
		"F050-A2-focus-draw ok=%s hand=%d → %d drawn=%d"
		% [focus.ok, drawn_before, drawn_after, focus.drawn])
	fixture.game.close()

	fixture = _start(check, "heal")
	if fixture == null:
		return
	# Make the actual mend instance available through the normal round flow.
	for _index: int in range(3):
		fixture.game.play_card(&"strike")
	var enemy_turn: Dictionary = fixture.game.end_player_turn()
	var old_health: GmgfHealthComponent = fixture.health.unit(PLAYER)
	var damaged: float = old_health.current_health()
	var heal: Dictionary = fixture.game.play_card(&"mend")
	var healed: float = fixture.health.unit(PLAYER).current_health()
	check.call(enemy_turn.ok and heal.ok and healed == damaged + 4 and heal.heal == 4,
		"F050-A3-mend-hp ok=%s hp=%d → %d heal=%d" % [heal.ok, damaged, healed, heal.heal])
	# F052 之后治疗原地生效，组件实例必须保持不变：旧引用仍可读，订阅不丢。
	check.call(old_health == fixture.health.unit(PLAYER) and is_equal_approx(old_health.current_health(), healed),
		"F050-A3-mend-same-component reused=%s old_hp=%s new_hp=%s"
		% [old_health == fixture.health.unit(PLAYER), old_health.current_health(), healed])

	# Isolate a near-cap heal with another real card drawn from the shuffled deck.
	for _index: int in range(12):
		if &"mend" in _ids(fixture.kit.hand_cards(PLAYER)) or fixture.kit.draw_for(PLAYER) == null:
			break
	var maximum: float = fixture.health.unit(PLAYER).maximum_health()
	# 只用公开接口把血量推到 near-cap：多了扣掉，少了补回。
	var player_health: GmgfHealthComponent = fixture.health.unit(PLAYER)
	var deficit: float = player_health.current_health() - (maximum - 2.0)
	var preparation: Error = OK
	if deficit > 0.0:
		preparation = player_health.apply_damage(deficit, &"test_setup")
	elif deficit < 0.0:
		preparation = player_health.heal(-deficit, &"test_setup")
	var near_cap: float = fixture.health.unit(PLAYER).current_health()
	var capped: Dictionary = fixture.game.play_card(&"mend")
	var capped_hp: float = fixture.game.status().player_hp
	check.call(preparation == OK and capped.ok and capped.heal == 2 and capped_hp == maximum,
		"F050-A3-heal-capped setup=%d ok=%s hp=%d → %d max=%d heal=%d"
		% [preparation, capped.ok, near_cap, capped_hp, maximum, capped.heal])
	fixture.game.close()


static func _check_exhaustion(check: Callable) -> void:
	var fixture: Fixture = _start(check, "exhaustion")
	if fixture == null:
		return
	var drawn: int = 0
	while fixture.kit.draw_for(PLAYER) != null:
		drawn += 1
	# Leave room in hand for focus to request a draw even though discard is populated.
	var trimmed: int = 0
	for card: GmgfCardInstance in fixture.kit.hand_cards(PLAYER):
		if fixture.kit.hand_cards(PLAYER).size() < 5:
			break
		if card.definition_id() == &"focus":
			continue
		fixture.kit.set_balance(PLAYER, ENERGY, 3)
		if fixture.kit.play(card, ENEMY).status == OK and fixture.kit.resolve_play() == OK:
			trimmed += 1
	fixture.kit.set_balance(PLAYER, ENERGY, 3)
	var hand_before: int = fixture.kit.hand_cards(PLAYER).size()
	var discard_before: int = fixture.kit.discarded_cards(PLAYER).size()
	var rng_before: Dictionary = fixture.random.snapshot()
	var result: Dictionary = fixture.game.play_card(&"focus")
	var direct_draw: GmgfCardInstance = fixture.kit.draw_for(PLAYER)
	var after: Dictionary = fixture.game.status()
	var discard_after: int = fixture.kit.discarded_cards(PLAYER).size()
	var rng_equal: bool = fixture.random.snapshot() == rng_before
	check.call(drawn == 7 and trimmed == 8 and result.ok and result.drawn == 0 and direct_draw == null
		and after.hand.size() == hand_before - 1 and discard_after == discard_before + 1 and rng_equal,
		"F050-A5-empty-deck-policy extra_drawn=%d trimmed=%d focus_drawn=%d direct_draw=%s hand=%d → %d discard=%d → %d rng_equal=%s"
		% [drawn, trimmed, result.drawn, direct_draw, hand_before, after.hand.size(), discard_before, discard_after, rng_equal])
	fixture.game.close()


static func _check_enemy_and_restart(check: Callable) -> void:
	var fixture: Fixture = _start(check, "enemy-policy")
	if fixture == null:
		return
	var opening: Dictionary = fixture.game.status()
	var opening_log: PackedStringArray = fixture.game.log_lines()
	var starting_enemy_hand: Array[StringName] = _ids(fixture.kit.hand_cards(ENEMY))
	for _index: int in range(3):
		fixture.game.play_card(&"strike")
	_check_status(check, fixture, "changed")
	var turn: Dictionary = fixture.game.end_player_turn()
	var played: Array[StringName] = _event_ids(turn)
	var state: Dictionary = fixture.game.status()
	check.call(turn.ok and played == [&"heavy"] and &"strike" in starting_enemy_hand
		and fixture.kit.balance(ENEMY, ENERGY) == 0 and state.player_hp == 20,
		"F050-A5-enemy-priority hand=%s played=%s energy=%d player_hp=%d"
		% [starting_enemy_hand, played, fixture.kit.balance(ENEMY, ENERGY), state.player_hp])
	check.call(state.round == 2 and state.phase == Match.PLAYER_TURN and state.energy == 3 and state.hand.size() == 5,
		"F050-A5-player-refill round=%d phase=%s energy=%d hand=%s"
		% [state.round, state.phase, state.energy, _hand_ids(state.hand)])
	var openings: Array = turn.get("turn_openings", [])
	check.call(openings == [
		{"actor": ENEMY, "round": 1, "drawn": 0, "energy": 2},
		{"actor": PLAYER, "round": 2, "drawn": 3, "energy": 3},
	], "F050-A5-turn-summary openings=%s played=%s" % [openings, played])
	var energy_change: Error = fixture.attributes.unit(ENEMY).set_base(Assembly.ENERGY_PER_TURN, 1)
	turn = fixture.game.end_player_turn()
	var enemy_remaining: Array[StringName] = _ids(fixture.kit.hand_cards(ENEMY))
	check.call(energy_change == OK and turn.ok and _event_ids(turn) == [&"strike"]
		and &"heavy" in enemy_remaining and fixture.kit.balance(ENEMY, ENERGY) == 0,
		"F050-A5-enemy-skips-unaffordable result=%d played=%s remaining=%s energy=%d"
		% [energy_change, _event_ids(turn), enemy_remaining, fixture.kit.balance(ENEMY, ENERGY)])
	var after_restart: Error = fixture.game.restart()
	var restarted: Dictionary = fixture.game.status()
	check.call(after_restart == OK and restarted == opening and fixture.game.log_lines() == opening_log,
		"F050-A7-restart result=%d hp=%d/%d round=%d energy=%d hand=%s replay_equal=%s"
		% [after_restart, restarted.get("player_hp", -1), restarted.get("enemy_hp", -1),
		restarted.get("round", -1), restarted.get("energy", -1), _hand_ids(restarted.get("hand", [])),
		restarted == opening])
	var old_kit_closed: bool = fixture.kit.current_participant() == &"" and fixture.startup.entry.get_service(Assembly.HEALTH) == null
	check.call(old_kit_closed and fixture.time.pending() == 0 and fixture.health.unit(PLAYER) == null,
		"F050-A7-restart-releases-old-host kit_closed=%s timers=%d health=%s"
		% [old_kit_closed, fixture.time.pending(), fixture.health.unit(PLAYER)])
	var repeated: Error = fixture.game.restart()
	check.call(repeated == OK and fixture.game.status() == opening,
		"F050-A7-repeat-restart result=%d opening_equal=%s" % [repeated, fixture.game.status() == opening])
	fixture.game.close()


static func _check_outcomes_and_replay(check: Callable) -> void:
	var first: Dictionary = _replay(check, "replay-1")
	var second: Dictionary = _replay(check, "replay-2")
	check.call(not first.is_empty() and first.timeline.size() > 1 and first == second,
		"F050-A1-deterministic-log seed=%d lines=%d snapshots=%d equal=%s log=%s"
		% [SEED, first.get("log", []).size(), first.get("timeline", []).size(), first == second, first.get("log", [])])

	var fixture: Fixture = _start(check, "lose")
	if fixture == null:
		return
	var events: Array = []
	for _index: int in range(10):
		var turn: Dictionary = fixture.game.end_player_turn()
		events.append(_event_ids(turn))
		if not turn.ok or fixture.game.outcome() != &"":
			break
	_check_finished(check, fixture, PLAYER, &"lose", events)
	fixture.game.close()


static func _check_log_cap(check: Callable) -> void:
	var fixture: Fixture = _start(check, "log-cap")
	if fixture == null:
		return
	var initial: String = fixture.game.log_lines()[0]
	var error: Error = fixture.attributes.unit(ENEMY).set_base(Assembly.ENERGY_PER_TURN, 0)
	var turns_ok: bool = true
	for _index: int in range(12):
		var turn: Dictionary = fixture.game.end_player_turn()
		turns_ok = turns_ok and turn.ok
	var lines: PackedStringArray = fixture.game.log_lines()
	check.call(error == OK and turns_ok and lines.size() == 20 and not lines.has(initial),
		"F050-A1-log-cap turns_ok=%s count=%d removed_opening=%s latest=%s"
		% [turns_ok, lines.size(), not lines.has(initial), lines[-1]])
	fixture.game.close()


static func _replay(check: Callable, name: String) -> Dictionary:
	var fixture: Fixture = _start(check, name)
	if fixture == null:
		return {}
	var timeline: Array[PackedStringArray] = [fixture.game.log_lines()]
	for _index: int in range(20):
		var state: Dictionary = fixture.game.status()
		if fixture.game.outcome() != &"":
			break
		var best: Dictionary = {}
		for card: Dictionary in state.hand:
			if card.playable and card.effect == Content.DAMAGE and (best.is_empty() or card.amount > best.amount):
				best = card
		var action: Dictionary = fixture.game.end_player_turn() if best.is_empty() else fixture.game.play_card(best.id)
		if not action.ok:
			break
		timeline.append(fixture.game.log_lines())
	if name == "replay-1":
		_check_finished(check, fixture, ENEMY, &"win", [])
	var replay: Dictionary = {
		"timeline": timeline, "log": fixture.game.log_lines(), "outcome": fixture.game.outcome(),
	}
	fixture.game.close()
	return replay


static func _check_finished(check: Callable, fixture: Fixture, dead: StringName, outcome: StringName, events: Array) -> void:
	var before: Dictionary = fixture.snapshot()
	var component: GmgfHealthComponent = fixture.health.unit(dead)
	check.call(component.is_dead() and component.current_health() == 0 and before.outcome == outcome
		and before.status.phase == Match.FINISHED,
		"F050-A6-%s-at-zero unit=%s hp=%s phase=%s outcome=%s enemy_actions=%s"
		% [outcome, dead, component.current_health(), before.status.phase, before.outcome, events])
	var play: Dictionary = fixture.game.play_card(&"guard")
	var turn: Dictionary = fixture.game.end_player_turn()
	var unchanged: bool = before == fixture.snapshot()
	check.call(not play.ok and play.reason == &"finished" and not turn.ok and unchanged,
		"F050-A6-%s-terminal-lock play=%s end_turn=%s state_equal=%s" % [outcome, play, turn, unchanged])


static func _check_startup_failure(check: Callable) -> void:
	var profile: GmgfProfile = Assembly.PROFILE.duplicate() as GmgfProfile
	profile.overrides = {GmgfTimeModule.MODULE_ID: false}
	var host: GmgfModuleHost = Assembly.create_host(profile)
	var game: Match = Match.new(host)
	var startup: GmgfStartResult = host.start()
	var error: Error = game.setup(startup, SEED)
	check.call(error != OK and startup.started.is_empty() and game.status().is_empty()
		and String(GmgfTimeModule.SERVICE_NAME) in game.diagnostic,
		"F050-A8-startup-diagnostic setup=%d status=%s diagnostic=%s" % [error, game.status(), game.diagnostic])


static func _check_source(check: Callable) -> void:
	var scripts: PackedStringArray = []
	var asset_paths: PackedStringArray = []
	_walk(DEMO, scripts, asset_paths)
	var violations: PackedStringArray = []
	for path: String in scripts:
		for hit: String in _rule_literals(FileAccess.get_file_as_string(path)):
			violations.append("%s:%s" % [path, hit])
	check.call(scripts.has(DEMO.path_join("match.gd")) and violations.is_empty(),
		"F050-A9-source-rule-literals files=%s violations=%s" % [scripts, violations])
	var positive: PackedStringArray = _rule_literals("const DAMAGE: int = 6\nvar card = {\"cost\": 1, \"amount\": 0}")
	var negative: PackedStringArray = _rule_literals("# 30\nvar name = \"24/30\"\nvar index = -1\nif index < 0:\n\tindex += 1")
	check.call(positive.size() == 2 and negative.is_empty(),
		"F050-A9-scanner-controls violations=%s structural=%s" % [positive, negative])
	var ui_source: String = FileAccess.get_file_as_string(DEMO.path_join("card_demo.gd"))
	var ratio: RegEx = RegEx.create_from_string(r"\d+\s*/\s*\d+")
	var baked: PackedStringArray = []
	for quoted: RegExMatch in _strings_or_comments().search_all(ui_source):
		if not quoted.get_string().begins_with("#") and ratio.search(quoted.get_string()) != null:
			baked.append(quoted.get_string())
	check.call(not ui_source.is_empty() and baked.is_empty() and ratio.search("敌方 24/30") != null,
		"F050-A10-ui-static-ratios bytes=%d matches=%s positive=%s"
		% [ui_source.length(), baked, ratio.search("敌方 24/30").get_string()])
	check.call(asset_paths.is_empty(), "F050-A12-no-demo-assets found=%s" % [asset_paths])


static func _strings_or_comments() -> RegEx:
	return RegEx.create_from_string("(?m)#.*$|\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'")


static func _rule_literals(source: String) -> PackedStringArray:
	var gameplay_key_value: RegEx = RegEx.create_from_string(
		r"""(?i)["']?(?:damage|heal|amount|cost|energy_per_turn|hand_limit|max_health|seed)["']?\s*(?:(?::\s*(?:int|float)\s*)?=|:)\s*-?\d""")
	var numeric: RegEx = RegEx.create_from_string(
		r"(?<![\p{L}\p{N}_])(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|(?:[0-9][0-9_]*(?:\.[0-9_]*)?|\.[0-9][0-9_]*)(?:[eE][+-]?[0-9_]+)?)(?![\p{L}\p{N}_])")
	var quoted: RegEx = _strings_or_comments()
	var violations: PackedStringArray = []
	for line: String in source.split("\n"):
		var code: String = quoted.sub(line, " ", true)
		var has_gameplay_key: bool = gameplay_key_value.search(code) != null
		# Retain quoted field names for dictionary constants, except the structural
		# zero values in the uniform rejected-result shape.
		var uncommented: String = line.get_slice("#", 0)
		if uncommented.strip_edges().begins_with("var ") or uncommented.strip_edges().begins_with("const "):
			has_gameplay_key = has_gameplay_key or gameplay_key_value.search(uncommented) != null
		for token: RegExMatch in numeric.search_all(code):
			if has_gameplay_key or token.get_string() not in ["0", "1", "0.0", "1.0"]:
				violations.append(line.strip_edges())
				break
	return violations


static func _walk(directory: String, scripts: PackedStringArray, assets: PackedStringArray) -> void:
	for filename: String in DirAccess.get_files_at(directory):
		var path: String = directory.path_join(filename)
		var extension: String = filename.get_extension().to_lower()
		if extension == "gd":
			scripts.append(path)
		elif extension not in ["gd", "uid", "json", "tscn", "tres", "md"]:
			assets.append(path)
	for subdirectory: String in DirAccess.get_directories_at(directory):
		_walk(directory.path_join(subdirectory), scripts, assets)


static func _check_screenshots(check: Callable) -> void:
	var hashes: Dictionary[String, String] = {}
	for filename: String in ["demo_start.png", "demo_mid.png", "demo_end.png"]:
		var path: String = EVIDENCE.path_join(filename)
		var image: Image = Image.new()
		var error: Error = image.load(path)
		var size: Vector2i = image.get_size()
		var contrast: bool = error == OK and _has_pixel_difference(image)
		var hash: String = FileAccess.get_sha256(path) if error == OK else ""
		check.call(error == OK and size.x > 100 and size.y > 100 and contrast,
			"F050-A11-screenshot-%s load=%d size=%s varied_pixels=%s sha256=%s" % [filename, error, size, contrast, hash])
		if not hash.is_empty():
			hashes[hash] = filename
	check.call(hashes.size() == 3, "F050-A11-screenshot-distinct count=%d hashes=%s" % [hashes.size(), hashes])


static func _has_pixel_difference(image: Image) -> bool:
	var first: Color = image.get_pixel(0, 0)
	for y: int in range(image.get_height()):
		for x: int in range(image.get_width()):
			if image.get_pixel(x, y) != first:
				return true
	return false


static func _check_scope(check: Callable) -> void:
	var root: String = ProjectSettings.globalize_path("res://")
	# 断言「F050 自己那次提交没改框架」——这是永久成立的历史事实；
	# 原来比对工作区是否干净，只要有后续 Feature 合法修改 addons 就会永久假红。
	var stat: Array = []
	var status: int = OS.execute("git", ["-C", root, "show", "--stat", "--format=", "7bfb442", "--", "addons/"], stat, true)
	check.call(status == 0 and "".join(stat).is_empty(),
		"F050-A12-addons-clean commit=7bfb442 exit=%d stat=%s" % [status, stat])


static func _ids(cards: Array[GmgfCardInstance]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for card: GmgfCardInstance in cards:
		ids.append(card.definition_id())
	return ids


static func _hand_ids(cards: Array) -> Array[StringName]:
	var ids: Array[StringName] = []
	for card: Dictionary in cards:
		ids.append(card.id)
	return ids


static func _event_ids(turn: Dictionary) -> Array[StringName]:
	var ids: Array[StringName] = []
	for event: Dictionary in turn.get("events", []):
		ids.append(event.card_id)
	return ids
