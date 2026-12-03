extends RefCounted

const ALPHA: StringName = &"alpha"
const BRAVO: StringName = &"bravo"
const MAX_INT: int = 9223372036854775807


static func run(check: Callable) -> void:
	_check_action_points(check)
	_check_terrain(check)
	_check_occupancy(check)
	_check_configuration(check)
	_check_host(check)
	_check_host_composition(check)


static func _check_action_points(check: Callable) -> void:
	var kit: GmgfStrategyKit = GmgfStrategyKit.new()
	var started: Error = kit.start(Rect2i(0, 0, 5, 2), [_unit(ALPHA, 0, 0, 5), _unit(BRAVO, 4, 1, 2)], 2)
	_expect(check, "F048-turn-start [启动, 当前单位, 轮次, 行动点]",
		[started, kit.current_unit(), kit.round_number(), kit.action_points(ALPHA)], [OK, ALPHA, 1, 5])
	var destination: Vector2i = Vector2i(3, 0)
	var preview: Array[Vector2i] = kit.find_path(ALPHA, destination)
	var over_budget: GmgfResult = kit.move(ALPHA, destination)
	_expect(check, "F048-A1-over-budget [路径格数, 费用, 结果, 位置, 行动点, 目的格占用]",
		[preview.size(), (preview.size() - 1) * 2, over_budget.code, kit.unit_cell(ALPHA),
			kit.action_points(ALPHA), kit.unit_at(destination)],
		[4, 6, &"insufficient_action_points", Vector2i(0, 0), 5, &""])
	var moved: GmgfResult = kit.move(ALPHA, Vector2i(2, 0))
	_expect(check, "F048-A1-charge [结果, 移动回执, 位置, 行动点, 起点与目的格占用]",
		[moved.code, moved.value, kit.unit_cell(ALPHA), kit.action_points(ALPHA),
			kit.unit_at(Vector2i(0, 0)), kit.unit_at(Vector2i(2, 0))],
		[&"ok", {"path": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)], "cost": 4,
			"remaining_action_points": 1}, Vector2i(2, 0), 1, &"", ALPHA])
	_expect(check, "F048-A1-remaining-budget [结果, 位置, 行动点]",
		[kit.move(ALPHA, destination).code, kit.unit_cell(ALPHA), kit.action_points(ALPHA)],
		[&"insufficient_action_points", Vector2i(2, 0), 1])
	_expect(check, "F048-out-of-turn [结果, 位置, 行动点]",
		[kit.move(BRAVO, Vector2i(3, 1)).code, kit.unit_cell(BRAVO), kit.action_points(BRAVO)],
		[&"not_unit_turn", Vector2i(4, 1), 2])
	_expect(check, "F048-turn-next [结束, 当前单位, 两者行动点]",
		[kit.end_turn(), kit.current_unit(), kit.action_points(ALPHA), kit.action_points(BRAVO)],
		[OK, BRAVO, 1, 2])
	var exact: GmgfResult = kit.move(BRAVO, Vector2i(3, 1))
	_expect(check, "F048-A1-exact-budget [结果, 移动回执, 位置, 行动点]",
		[exact.code, exact.value, kit.unit_cell(BRAVO), kit.action_points(BRAVO)],
		[&"ok", {"path": [Vector2i(4, 1), Vector2i(3, 1)], "cost": 2,
			"remaining_action_points": 0}, Vector2i(3, 1), 0])
	_expect(check, "F048-stay [结果, 原地路径和费用, 保留占用]",
		[kit.move(BRAVO, Vector2i(3, 1)).value, kit.unit_at(Vector2i(3, 1))],
		[{"path": [Vector2i(3, 1)], "cost": 0, "remaining_action_points": 0}, BRAVO])
	_expect(check, "F048-A1-refresh [结束, 当前单位, 轮次, 两者行动点]",
		[kit.end_turn(), kit.current_unit(), kit.round_number(), kit.action_points(ALPHA), kit.action_points(BRAVO)],
		[OK, ALPHA, 2, 5, 0])
	kit.dispose()


static func _check_terrain(check: Callable) -> void:
	var kit: GmgfStrategyKit = GmgfStrategyKit.new()
	var start: Vector2i = Vector2i(0, 0)
	var destination: Vector2i = Vector2i(3, 0)
	var wall: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1)]
	var gap: Vector2i = Vector2i(1, 2)
	var status: Error = kit.start(Rect2i(0, 0, 4, 3), [_unit(ALPHA, 0, 0, 8)], 1, wall)
	var path: Array[Vector2i] = kit.find_path(ALPHA, destination)
	var path_is_clear: bool = true
	for index: int in range(1, path.size()):
		var step: Vector2i = (path[index] - path[index - 1]).abs()
		path_is_clear = path_is_clear and step.x + step.y == 1 and not wall.has(path[index])
	_expect(check, "F048-A2-detour [启动, 完整路径起终点, 格数, 唯一缺口, 四向无穿越]",
		[status, path.slice(0, 1), path.slice(-1), path.size(), path.has(gap), path_is_clear],
		[OK, [start], [destination], 8, true, true])
	check.call(path == kit.find_path(ALPHA, destination), "F048-A2-repeat 实测路径=%s" % [path])
	_expect(check, "F048-A2-solid-target [预览, 移动码, 行动点]",
		[kit.find_path(ALPHA, wall[0]), kit.move(ALPHA, wall[0]).code, kit.action_points(ALPHA)],
		[[], &"no_path", 8])
	_expect(check, "F048-A2-sealed [封口, 预览, 移动码, 位置, 行动点]",
		[kit.set_blocked(gap, true), kit.find_path(ALPHA, destination), kit.move(ALPHA, destination).code,
			kit.unit_cell(ALPHA), kit.action_points(ALPHA)],
		[OK, [], &"no_path", start, 8])
	_expect(check, "F048-A2-reopened [开口, 预览, 阻挡前路径]",
		[kit.set_blocked(gap, false), kit.find_path(ALPHA, destination)], [OK, path])
	var result: GmgfResult = kit.move(ALPHA, destination)
	_expect(check, "F048-A2-move-matches-preview [结果, 移动回执, 到达位置]",
		[result.code, result.value, kit.unit_cell(ALPHA)],
		[&"ok", {"path": path, "cost": 7, "remaining_action_points": 1}, destination])
	_expect(check, "F048-negative-destination [预览, 移动, 地形写入]",
		[kit.find_path(ALPHA, Vector2i(-1, 0)), kit.move(ALPHA, Vector2i(-1, 0)).code,
			kit.set_blocked(Vector2i(-1, 0), true)], [[], &"out_of_bounds", ERR_INVALID_PARAMETER])
	kit.dispose()


static func _check_occupancy(check: Callable) -> void:
	var kit: GmgfStrategyKit = GmgfStrategyKit.new()
	var start: Vector2i = Vector2i(0, 0)
	var gate: Vector2i = Vector2i(1, 0)
	var destination: Vector2i = Vector2i(2, 0)
	kit.start(Rect2i(0, 0, 3, 2), [_unit(ALPHA, 0, 0, 2), _unit(BRAVO, 1, 0, 1)],
		1, [Vector2i(0, 1), Vector2i(2, 1)])
	_expect(check, "F048-A2-unit-blocks [占用者, 终点被占路径, 中途被占路径, 移动码]",
		[kit.unit_at(gate), kit.find_path(ALPHA, gate), kit.find_path(ALPHA, destination),
			kit.move(ALPHA, destination).code], [BRAVO, [], [], &"no_path"])
	_expect(check, "F048-occupied-terrain [增删地形阻挡, 保留占用]",
		[kit.set_blocked(gate, true), kit.set_blocked(gate, false), kit.unit_at(gate)],
		[ERR_ALREADY_IN_USE, ERR_ALREADY_IN_USE, BRAVO])
	kit.end_turn()
	var moved: GmgfResult = kit.move(BRAVO, Vector2i(1, 1))
	_expect(check, "F048-A2-unit-vacates [移动码, 旧格, 新格, 让出的路径]",
		[moved.code, kit.unit_at(gate), kit.unit_at(Vector2i(1, 1)), kit.find_path(ALPHA, destination)],
		[&"ok", &"", BRAVO, [start, gate, destination]])
	kit.dispose()


static func _check_configuration(check: Callable) -> void:
	var kit: GmgfStrategyKit = GmgfStrategyKit.new()
	var region: Rect2i = Rect2i(-2, -1, 3, 2)
	var alpha: GmgfStrategyUnitDefinition = _unit(ALPHA, -2, -1, MAX_INT)
	var source: WeakRef = weakref(alpha)
	_expect(check, "F048-invalid-grid [零宽, 超出容量, 坐标溢出, 非正费用]",
		[kit.start(Rect2i(0, 0, 0, 1), [alpha], 1), kit.start(Rect2i(0, 0, 257, 256), [alpha], 1),
			kit.start(Rect2i(2147483647, 0, 1, 1), [alpha], 1), kit.start(region, [alpha], 0)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(check, "F048-invalid-units [空阵容, 空引用, 重复 ID, 重复格, 负行动点]",
		[kit.start(region, [], 1), kit.start(region, [null], 1),
			kit.start(region, [alpha, _unit(ALPHA, -1, -1, 0)], 1),
			kit.start(region, [alpha, _unit(BRAVO, -2, -1, 0)], 1),
			kit.start(region, [_unit(BRAVO, -2, -1, -1)], 1)],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER,
			ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER])
	_expect(check, "F048-invalid-placement [越界单位, 越界阻挡, 站在阻挡上, 回合, 行动点, 移动]",
		[kit.start(region, [_unit(BRAVO, 1, 0, 0)], 1),
			kit.start(region, [alpha], 1, [Vector2i(1, 0)]),
			kit.start(region, [alpha], 1, [Vector2i(-2, -1)]),
			kit.round_number(), kit.action_points(ALPHA), kit.move(ALPHA, Vector2i(-1, -1)).code],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, 0, -1, &"kit_unavailable"])
	var started: Error = kit.start(region, [alpha], MAX_INT)
	_expect(check, "F048-config-retry [启动, 重复启动, 负坐标位置, 最大行动点]",
		[started, kit.start(region, [alpha], 1), kit.unit_cell(ALPHA), kit.action_points(ALPHA)],
		[OK, ERR_ALREADY_IN_USE, Vector2i(-2, -1), MAX_INT])
	alpha.start_cell = Vector2i.ZERO
	alpha.action_points_per_turn = 0
	alpha = null
	_expect(check, "F048-definition-release [配置弱引用, 运行位置, 行动点]",
		[source.get_ref(), kit.unit_cell(ALPHA), kit.action_points(ALPHA)], [null, Vector2i(-2, -1), MAX_INT])
	_expect(check, "F048-cost-overflow [超出整数上限的路径结果, 行动点]",
		[kit.move(ALPHA, Vector2i(0, -1)).code, kit.action_points(ALPHA)], [&"insufficient_action_points", MAX_INT])
	var moved: GmgfResult = kit.move(ALPHA, Vector2i(-1, -1))
	_expect(check, "F048-max-cost [移动码, 费用回执, 剩余行动点]",
		[moved.code, moved.value, kit.action_points(ALPHA)],
		[&"ok", {"path": [Vector2i(-2, -1), Vector2i(-1, -1)], "cost": MAX_INT, "remaining_action_points": 0}, 0])
	_expect(check, "F048-unknown-unit [位置, 行动点, 预览, 移动]",
		[kit.unit_cell(BRAVO), kit.action_points(BRAVO), kit.find_path(BRAVO, Vector2i(0, -1)),
			kit.move(BRAVO, Vector2i(0, -1)).code], [GmgfStrategyKit.NO_CELL, -1, [], &"unknown_unit"])
	kit.dispose()


static func _check_host(check: Callable) -> void:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var profile: GmgfProfile = GmgfProfile.new()
	var constructions: Array[int] = [0]
	var factories: Dictionary = {
		GmgfStrategyKitModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			constructions[0] += 1
			return GmgfStrategyKitModule.new(),
	}
	profile.modules.append(GmgfStrategyKitModule.manifest())
	var configured: Error = host.configure(profile, factories)
	var started: GmgfStartResult = host.start()
	var kit: GmgfStrategyKit = _service(started)
	_expect(check, "F048-host-enabled [配置, 启动, 构造数, 已启用清单, 服务类型]",
		[configured, started.ok, constructions[0], started.started, kit != null],
		[OK, true, 1, [GmgfStrategyKitModule.MODULE_ID], true])
	if kit == null:
		host.stop()
		return

	var region: Rect2i = Rect2i(0, 0, 2, 1)
	var status: Error = kit.start(region, [_unit(ALPHA, 0, 0, 1)], 1)
	_expect(check, "F048-host-move [对局启动, 行动结果, 位置]",
		[status, kit.move(ALPHA, Vector2i(1, 0)).code, kit.unit_cell(ALPHA)], [OK, &"ok", Vector2i(1, 0)])
	var stopped: Array[GmgfDiagnostic] = host.stop()
	_expect(check, "F048-host-release [停机诊断, 入口服务, 当前单位, 轮次, 占用, 行动点, 预览]",
		[stopped.size(), _service(started), kit.current_unit(), kit.round_number(), kit.unit_at(Vector2i(1, 0)),
			kit.action_points(ALPHA), kit.find_path(ALPHA, Vector2i(1, 0))], [0, null, &"", 0, &"", -1, []])
	kit.dispose()
	_expect(check, "F048-host-stale-session [启动, 移动, 回合结束, 地形修改]",
		[kit.start(region, [_unit(ALPHA, 0, 0, 1)], 1), kit.move(ALPHA, Vector2i.ZERO).code,
			kit.end_turn(), kit.set_blocked(Vector2i.ZERO, true)],
		[ERR_UNAVAILABLE, &"kit_unavailable", ERR_UNAVAILABLE, ERR_UNAVAILABLE])
	var restarted: GmgfStartResult = host.start()
	var fresh: GmgfStrategyKit = _service(restarted)
	_expect(check, "F048-host-restart [启动, 构造数, 新会话, 新会话轮次]",
		[restarted.ok, constructions[0], fresh != null and fresh != kit, fresh.round_number() if fresh != null else -1],
		[true, 2, true, 0])
	host.stop()
	var reference: WeakRef = weakref(kit)
	kit = null
	_expect(check, "F048-session-reference [旧会话弱引用]", reference.get_ref(), null)

	for include_kit: bool in [true, false]:
		var optional: GmgfProfile = GmgfProfile.new()
		if include_kit:
			optional.modules.append(GmgfStrategyKitModule.manifest())
			optional.overrides = {GmgfStrategyKitModule.MODULE_ID: false}
		var optional_host: GmgfModuleHost = GmgfModuleHost.new()
		var optional_configured: Error = optional_host.configure(optional, factories)
		var optional_result: GmgfStartResult = optional_host.start()
		_expect(check, "F048-host-optional 清单包含=%s [配置, 启动, 累计构造数, 服务, 启用模块数]" % include_kit,
			[optional_configured, optional_result.ok, constructions[0], _service(optional_result),
				optional_result.started.size()], [OK, true, 2, null, 0])
		optional_host.stop()


static func _check_host_composition(check: Callable) -> void:
	var scene: PackedScene = PackedScene.new()
	var template: Node2D = Node2D.new()
	var packed: Error = scene.pack(template)
	template.free()
	var wave: GmgfSpawnWave = GmgfSpawnWave.new()
	wave.scene = scene
	var spawn: GmgfSpawn = GmgfSpawn.new()
	var wave_started: GmgfResult = spawn.start([wave], 1)
	var spawned: GmgfResult = spawn.advance(0)
	var nodes: Array[Node] = spawned.value if spawned.ok else []
	_expect(check, "F048-host-spawn [场景打包, 波次启动, 推进, 单位节点数]",
		[packed, wave_started.code, spawned.code, nodes.size()], [OK, &"ok", &"ok", 1])
	if nodes.is_empty():
		spawn.dispose()
		return

	var kit: GmgfStrategyKit = GmgfStrategyKit.new()
	var started: Error = kit.start(Rect2i(0, 0, 2, 1), [_unit(ALPHA, 0, 0, 1)], 1)
	var ai: GmgfAiDecision = GmgfAiDecision.new()
	var action: GmgfBTAction = GmgfBTAction.new(func(context: Dictionary) -> int:
		var perception: Dictionary = context[GmgfAiDecision.PERCEPTION]
		context[GmgfAiDecision.DECISION_ID] = &"advance" if perception.points > 0 else &"wait"
		return GmgfBTStatus.SUCCESS
	)
	var configured: GmgfResult = ai.configure(action, 0)
	var decided: GmgfResult = ai.advance(0, {"points": kit.action_points(ALPHA)})
	var decision_id: StringName = decided.value.decision_id if decided.ok else &""
	var move_code: StringName = &""
	var visual: Node2D = nodes[0] as Node2D
	if decision_id == &"advance":
		move_code = kit.move(ALPHA, Vector2i(1, 0)).code
		visual.position = Vector2(kit.unit_cell(ALPHA))
	var exhausted: GmgfResult = ai.advance(1, {"points": kit.action_points(ALPHA)})
	_expect(check, "F048-host-decision [对局启动, AI 配置, 决策, 移动, 节点位置, 耗尽后决策]",
		[started, configured.code, decision_id, move_code, visual.position,
			exhausted.value.decision_id if exhausted.ok else &""],
		[OK, &"ok", &"advance", &"ok", Vector2(1, 0), &"wait"])
	ai.dispose()
	kit.dispose()
	spawn.dispose()
	for node: Node in nodes:
		node.free()


static func _service(result: GmgfStartResult) -> GmgfStrategyKit:
	return null if result.entry == null else result.entry.get_service(GmgfStrategyKitModule.SERVICE_NAME) as GmgfStrategyKit


static func _unit(id: StringName, x: int, y: int, points: int) -> GmgfStrategyUnitDefinition:
	var definition: GmgfStrategyUnitDefinition = GmgfStrategyUnitDefinition.new()
	definition.id = id
	definition.start_cell = Vector2i(x, y)
	definition.action_points_per_turn = points
	return definition


static func _expect(check: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	check.call(actual == expected, "%s 实测=%s 期望=%s" % [observation, actual, expected])
