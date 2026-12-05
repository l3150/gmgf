extends RefCounted

const Assembly = preload("res://examples/card_demo/assembly.gd")
const CardMatch = preload("res://examples/card_demo/match.gd")
const CAP: StringName = &"health_cap"


class Fixture extends RefCounted:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var health: GmgfHealthComponent = GmgfHealthComponent.new()
	var events: Array[GmgfEvent] = []

	func _init(maximum: float, initial: float) -> void:
		var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
		definition.id = CAP
		definition.default_value = maximum
		definition.maximum = 100.0
		attributes.declare(definition)
		health.configure(attributes, CAP, initial)
		var observed: Array[GmgfEvent] = events
		for topic: StringName in [GmgfHealthComponent.HEALTH_CHANGED, GmgfHealthComponent.DIED, GmgfHealthComponent.REVIVED]:
			health.subscribe(topic, func(event: GmgfEvent) -> void: observed.append(event))

	func event_at(index: int) -> Dictionary:
		if index >= events.size():
			return {}
		var event: GmgfEvent = events[index]
		return {"name": event.name, "sequence": event.sequence, "payload": event.payload}


static func run(record: Callable) -> void:
	_check_live_healing(record)
	_check_invalid_amounts(record)
	_check_lifecycle(record)
	_check_maximum_changes(record)
	_check_alternating_damage_and_heal(record)
	_check_card_demo(record)
	_check_scope(record)


static func _check_live_healing(record: Callable) -> void:
	var fixture: Fixture = Fixture.new(20.0, 10.0)
	var health: GmgfHealthComponent = fixture.health
	var callback_states: Array[Array] = []
	var nested_results: Array[Error] = []
	health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(_event: GmgfEvent) -> void:
		callback_states.append(_state(health))
		nested_results.append(health.heal(1.0, &"nested"))
	)
	var healed: Error = health.heal(2.5, &"potion")
	_expect(record, "F052-A1-heal-value", [healed, _state(health), fixture.events.size()],
		[OK, [12.5, 20.0, false], 1])
	_expect(record, "F052-A1-heal-payload", fixture.event_at(0), _change(1, 10.0, 12.5, 20.0, &"potion"))
	_expect(record, "F052-A7-heal-reentry", nested_results, [ERR_BUSY])
	_expect(record, "F052-A9-committed-callback-state", callback_states, [[12.5, 20.0, false]])
	_expect(record, "F052-A3-zero-heal-silent",
		[health.heal(0.0, &"zero"), _state(health), fixture.events.size(), callback_states.size()],
		[OK, [12.5, 20.0, false], 1, 1])
	_expect(record, "F052-A2-clamp-once",
		[health.heal(100.0, &"large"), _state(health), fixture.events.size(), callback_states.size()],
		[OK, [20.0, 20.0, false], 2, 2])
	_expect(record, "F052-A2-clamped-payload", fixture.event_at(1), _change(2, 12.5, 20.0, 20.0, &"large"))
	_expect(record, "F052-A2-full-health-silent", [health.heal(1.0, &"full"), _state(health), fixture.events.size()],
		[OK, [20.0, 20.0, false], 2])
	health.dispose()


static func _check_invalid_amounts(record: Callable) -> void:
	var fixture: Fixture = Fixture.new(20.0, 10.0)
	var health: GmgfHealthComponent = fixture.health
	health.heal(1.0, &"before_invalid")
	for amount: float in [-1.0, NAN, INF, -INF]:
		_expect(record, "F052-A4-invalid-amount amount=%s" % amount,
			[health.heal(amount, &"invalid"), _state(health), fixture.events.size()],
			[ERR_INVALID_PARAMETER, [11.0, 20.0, false], 1])
	_expect(record, "F052-A4-valid-after-rejection",
		[health.heal(1.0, &"after_invalid"), fixture.events.size(), fixture.event_at(1)],
		[OK, 2, _change(2, 11.0, 12.0, 20.0, &"after_invalid")])
	health.dispose()


static func _check_lifecycle(record: Callable) -> void:
	var fresh: GmgfHealthComponent = GmgfHealthComponent.new()
	_expect(record, "F052-A6-unconfigured", fresh.heal(1.0, &"early"), ERR_UNCONFIGURED)
	fresh.dispose()
	var fixture: Fixture = Fixture.new(20.0, 10.0)
	var health: GmgfHealthComponent = fixture.health
	_expect(record, "F052-A5-death-setup", [health.apply_damage(10.0, &"lethal"), _state(health), fixture.events.size()],
		[OK, [0.0, 20.0, true], 2])
	var result: Error = health.heal(5.0, &"dead")
	var revived: int = fixture.events.filter(func(event: GmgfEvent) -> bool:
		return event.name == GmgfHealthComponent.REVIVED
	).size()
	_expect(record, "F052-A5-dead-heal-silent", [result, _state(health), fixture.events.size(), revived],
		[OK, [0.0, 20.0, true], 2, 0])
	_expect(record, "F052-A5-dead-invalid-still-rejected", [health.heal(NAN, &"invalid"), _state(health), fixture.events.size()],
		[ERR_INVALID_PARAMETER, [0.0, 20.0, true], 2])
	var disposed: Error = health.dispose()
	_expect(record, "F052-A6-disposed", [disposed, health.heal(1.0, &"late"), fixture.events.size()],
		[OK, ERR_UNAVAILABLE, 2])


static func _check_maximum_changes(record: Callable) -> void:
	var fixture: Fixture = Fixture.new(20.0, 10.0)
	var health: GmgfHealthComponent = fixture.health
	_expect(record, "F052-A8-raise-maximum",
		[fixture.attributes.set_base(CAP, 24.0), health.refresh_maximum(&"raise"), _state(health), fixture.events.size()],
		[OK, OK, [10.0, 24.0, false], 1])
	_expect(record, "F052-A8-heal-to-raised-maximum",
		[health.heal(100.0, &"high"), _state(health), fixture.events.size(), fixture.event_at(1)],
		[OK, [24.0, 24.0, false], 2, _change(2, 10.0, 24.0, 24.0, &"high")])
	_expect(record, "F052-A8-lower-maximum",
		[fixture.attributes.set_base(CAP, 12.0), health.refresh_maximum(&"lower"), _state(health), fixture.events.size()],
		[OK, OK, [12.0, 12.0, false], 3])
	_expect(record, "F052-A8-heal-to-lowered-maximum",
		[health.apply_damage(2.0, &"hit"), health.heal(100.0, &"low"), _state(health), fixture.events.size(), fixture.event_at(4)],
		[OK, OK, [12.0, 12.0, false], 5, _change(5, 10.0, 12.0, 12.0, &"low")])
	health.dispose()


static func _check_alternating_damage_and_heal(record: Callable) -> void:
	var fixture: Fixture = Fixture.new(20.0, 15.0)
	var health: GmgfHealthComponent = fixture.health
	_expect(record, "F052-A10-step-1-damage", [health.apply_damage(5.0, &"first_hit"), _state(health), fixture.events.size(), fixture.event_at(0)],
		[OK, [10.0, 20.0, false], 1, _change(1, 15.0, 10.0, 20.0, &"first_hit")])
	_expect(record, "F052-A10-step-2-heal", [health.heal(2.5, &"first_heal"), _state(health), fixture.events.size(), fixture.event_at(1)],
		[OK, [12.5, 20.0, false], 2, _change(2, 10.0, 12.5, 20.0, &"first_heal")])
	_expect(record, "F052-A10-step-3-damage", [health.apply_damage(4.0, &"second_hit"), _state(health), fixture.events.size(), fixture.event_at(2)],
		[OK, [8.5, 20.0, false], 3, _change(3, 12.5, 8.5, 20.0, &"second_hit")])
	_expect(record, "F052-A10-step-4-heal", [health.heal(20.0, &"second_heal"), _state(health), fixture.events.size(), fixture.event_at(3)],
		[OK, [20.0, 20.0, false], 4, _change(4, 8.5, 20.0, 20.0, &"second_heal")])
	health.dispose()


static func _check_card_demo(record: Callable) -> void:
	var host: GmgfModuleHost = Assembly.create_host()
	var game: CardMatch = CardMatch.new(host)
	var startup: GmgfStartResult = host.start()
	var setup: Error = game.setup(startup, 931)
	_expect(record, "F052-A11-demo-start", setup, OK)
	if setup != OK:
		game.close()
		return
	var module: Assembly.HealthModule = startup.entry.get_service(Assembly.HEALTH) as Assembly.HealthModule
	var health: GmgfHealthComponent = module.unit(CardMatch.PLAYER)
	for _index: int in range(3):
		game.play_card(&"strike")
	var turn: Dictionary = game.end_player_turn()
	var before: float = health.current_health()
	var payloads: Array[Dictionary] = []
	var token: int = health.subscribe(GmgfHealthComponent.HEALTH_CHANGED, func(event: GmgfEvent) -> void:
		payloads.append(event.payload)
	)
	var result: Dictionary = game.play_card(&"mend")
	_expect(record, "F052-A11-demo-heal-keeps-component",
		[turn.ok, result.ok, result.heal, module.unit(CardMatch.PLAYER) == health, before, health.current_health(), game.status().player_hp],
		[true, true, 4, true, 20.0, 24.0, 24.0])
	_expect(record, "F052-A11-demo-existing-subscriber", [token > 0, payloads],
		[true, [_change(1, 20.0, 24.0, 30.0, CardMatch.PLAYER).payload]])
	game.close()


static func _check_scope(record: Callable) -> void:
	# 断言的必须是「F052 那次提交改了哪些 addons 文件」这种永久成立的历史事实。
	# 原来比对工作区是否干净：任何后续 Feature 合法新增模块（如 editor/）都会让它永久假红。
	var root: String = ProjectSettings.globalize_path("res://")
	var hash_out: Array = []
	var resolve: int = OS.execute("git", ["-C", root, "log", "-1", "--format=%H", "--grep=feat(F052)"], hash_out, true)
	var commit: String = "".join(hash_out).strip_edges()
	var files: Array = []
	var show: int = OS.execute("git", ["-C", root, "show", "--name-only", "--format=", commit, "--", "addons/"], files, true)
	var paths: PackedStringArray = []
	for line: String in "".join(files).split("\n", false):
		var path: String = line.strip_edges()
		if not path.is_empty():
			paths.append(path)
	var outside: PackedStringArray = []
	for path: String in paths:
		if not path.begins_with("addons/gmgf/gameplay/health/"):
			outside.append(path)
	_expect(record, "F052-A12-addon-scope-commit", [resolve, commit.is_empty()], [0, false])
	_expect(record, "F052-A12-addon-scope-paths", [show, paths.size() > 0, outside],
		[0, true, PackedStringArray()])


static func _state(health: GmgfHealthComponent) -> Array:
	return [health.current_health(), health.maximum_health(), health.is_dead()]


static func _change(sequence: int, old: float, current: float, maximum: float, source: StringName) -> Dictionary:
	return {"name": GmgfHealthComponent.HEALTH_CHANGED, "sequence": sequence, "payload": {
		"old_health": old, "current_health": current, "old_maximum_health": maximum,
		"maximum_health": maximum, "source_id": source,
	}}


static func _expect(record: Callable, name: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [name, actual, expected])
