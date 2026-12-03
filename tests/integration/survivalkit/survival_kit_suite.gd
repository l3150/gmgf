extends RefCounted

const FIBER: StringName = &"fiber"
const PANEL: StringName = &"panel"
const BERRY: StringName = &"berry"
const CLEAR: StringName = &"clear"
const RAIN: StringName = &"rain"
const CELL: Vector3i = Vector3i(2, 0, -1)


class Fixture extends RefCounted:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var constructions: Array[int] = [0]
	var configured: Error
	var started: GmgfStartResult

	func start(enabled: bool = true, include_time: bool = true) -> void:
		var profile: GmgfProfile = GmgfProfile.new()
		profile.modules.append(GmgfSurvivalKitModule.manifest())
		profile.overrides = {GmgfSurvivalKitModule.MODULE_ID: enabled}
		if include_time:
			profile.modules.append(GmgfTimeModule.manifest())
		var module_registry: GmgfServiceModuleRegistry = registry
		var count: Array[int] = constructions
		configured = host.configure(profile, {
			GmgfSurvivalKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
				count[0] += 1
				return GmgfSurvivalKitModule.new(context),
			GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
				return GmgfTimeModule.new(module_registry),
		})
		started = host.start()


static func run(check: Callable) -> void:
	_check_hunger(check)
	_check_gathering_chain(check)
	_check_failed_operations(check)
	_check_optional_loading(check)


static func _check_hunger(check: Callable) -> void:
	var time: GmgfTimeService = GmgfTimeService.new()
	var kit: GmgfSurvivalKit = GmgfSurvivalKit.new(time)
	time.advance(16.0)
	var started: GmgfResult = kit.start(_items(), 3, 8.0, 2.0)
	kit.gather(PANEL, 2)
	var initial: float = kit.hunger()
	check.call(started.ok and initial == 8.0 and time.game_time() == 16.0,
		"F046-start-full 配置时开始计时 code=%s hunger=%s time=%s" % [started.code, initial, time.game_time()])

	var advanced: Error = time.advance(1.0)
	var reduced: float = kit.hunger()
	time.pause()
	time.advance(20.0)
	var paused: float = kit.hunger()
	check.call(advanced == OK and reduced == 6.0 and paused == reduced and time.game_time() == 17.0,
		"F046-hunger-pause 暂停保留饱食度 advance=%d reduced=%s paused=%s time=%s"
		% [advanced, reduced, paused, time.game_time()])
	time.resume()
	var scaled: Error = time.set_scale(2.0)
	time.advance(1.25)
	var before_zero: float = kit.hunger()
	check.call(scaled == OK and before_zero == 1.0 and not kit.is_starving(),
		"F046-hunger-scale 倍速推进 scale=%d hunger=%s starving=%s" % [scaled, before_zero, kit.is_starving()])
	var allowed: GmgfResult = kit.build(Vector3i.ZERO, PANEL)
	check.call(allowed.ok and kit.quantity(PANEL) == 1 and kit.building_at(Vector3i.ZERO) == PANEL,
		"F046-before-zero 正饱食度可建造 code=%s remaining=%d placed=%s"
		% [allowed.code, kit.quantity(PANEL), kit.building_at(Vector3i.ZERO)])

	time.advance(0.25)
	var at_zero: float = kit.hunger()
	var starving: bool = kit.is_starving()
	var blocked: GmgfResult = kit.build(CELL, PANEL)
	check.call([initial, reduced, before_zero, at_zero] == [8.0, 6.0, 1.0, 0.0] and starving
		and blocked.code == GmgfSurvivalKit.STARVING and kit.quantity(PANEL) == 1 and kit.building_at(CELL).is_empty(),
		"F046-A1-hunger-consequence 饱食度归零阻止建造 hunger=%s starving=%s code=%s remaining=%d placed='%s'"
		% [[initial, reduced, before_zero, at_zero], starving, blocked.code, kit.quantity(PANEL), kit.building_at(CELL)])
	check.call(time.pending() == 0, "F046-hunger-pending 直接读游戏时钟 pending=%d" % time.pending())
	time.advance(256.0)
	check.call(kit.hunger() == 0.0 and kit.is_starving(),
		"F046-hunger-floor 长时推进后保持归零 hunger=%s starving=%s" % [kit.hunger(), kit.is_starving()])
	var no_food: GmgfResult = kit.eat(BERRY, 3.0)
	check.call(no_food.code == GmgfInventory.ITEM_NOT_FOUND and kit.hunger() == 0.0,
		"F046-eat-missing 缺食物保持饥饿 code=%s hunger=%s" % [no_food.code, kit.hunger()])
	var picked: GmgfResult = kit.gather(BERRY, 2)
	var ate: GmgfResult = kit.eat(BERRY, 3.0)
	var resumed: GmgfResult = kit.build(CELL, PANEL)
	check.call(picked.ok and ate.ok and ate.value == 3.0 and not kit.is_starving() and kit.quantity(BERRY) == 1
		and resumed.ok and kit.building_at(CELL) == PANEL,
		"F046-eat-recovery 采集进食后恢复建造 gather=%s eat=%s hunger=%s berries=%d build=%s placed=%s"
		% [picked.code, ate.code, kit.hunger(), kit.quantity(BERRY), resumed.code, kit.building_at(CELL)])
	time.advance(0.25)
	check.call(kit.hunger() == 2.0, "F046-hunger-after-food 进食后继续随时间消耗 hunger=%s" % kit.hunger())
	var capped: GmgfResult = kit.eat(BERRY, 20.0)
	check.call(capped.ok and kit.hunger() == 8.0 and kit.quantity(BERRY) == 0,
		"F046-eat-cap 进食最多恢复至上限 code=%s hunger=%s berries=%d" % [capped.code, kit.hunger(), kit.quantity(BERRY)])
	kit.dispose()


static func _check_gathering_chain(check: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	fixture.start()
	var entry: GmgfStartResult.Entry = fixture.started.entry
	var kit: GmgfSurvivalKit
	var time: GmgfTimeService
	if entry != null:
		kit = entry.get_service(GmgfSurvivalKitModule.SERVICE_NAME) as GmgfSurvivalKit
		time = entry.get_service(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	check.call(fixture.configured == OK and fixture.started.ok and kit != null and time != null
		and fixture.started.started == [GmgfTimeModule.MODULE_ID, GmgfSurvivalKitModule.MODULE_ID],
		"F046-host-load 装配并解析 configured=%d ok=%s started=%s kit=%s time=%s"
		% [fixture.configured, fixture.started.ok, fixture.started.started, kit != null, time != null])
	if kit == null or time == null:
		fixture.host.stop()
		return
	var configured: GmgfResult = kit.start(_items(), 2, 8.0, 2.0)
	var recipe: GmgfRecipeDefinition = _recipe()
	var dry_run: GmgfResult = kit.craft(recipe)
	check.call(configured.ok and dry_run.code == GmgfCrafting.INSUFFICIENT_MATERIALS
		and dry_run.value == {FIBER: 2} and kit.quantity(PANEL) == 0,
		"F046-craft-missing 采集前缺料 config=%s craft=%s missing=%s panels=%d"
		% [configured.code, dry_run.code, dry_run.value, kit.quantity(PANEL)])
	kit.set_weather(RAIN)
	var blocked: GmgfResult = kit.gather(FIBER, 3, CLEAR)
	check.call(kit.weather() == RAIN and blocked.code == GmgfSurvivalKit.WEATHER_BLOCKED and kit.quantity(FIBER) == 0,
		"F046-weather-gate 天气不符时不入库 weather=%s code=%s fiber=%d" % [kit.weather(), blocked.code, kit.quantity(FIBER)])

	var spawner: GmgfSpawn = GmgfSpawn.new()
	var wave: GmgfSpawnWave = GmgfSpawnWave.new()
	var template: Node = Node.new()
	template.set_meta(&"item_id", FIBER)
	template.set_meta(&"yield", 3)
	wave.scene = PackedScene.new()
	var packed: Error = wave.scene.pack(template)
	template.free()
	var planned: GmgfResult = spawner.start([wave], 1)
	var spawned: GmgfResult = spawner.advance(0)
	var units: Array[Node] = []
	if spawned.ok:
		units = spawned.value
	check.call(packed == OK and planned.ok and spawned.ok and units.size() == 1 and spawner.active_count() == 1,
		"F046-gather-source F039 生成资源点 packed=%d planned=%s spawned=%s count=%d active=%d"
		% [packed, planned.code, spawned.code, units.size(), spawner.active_count()])
	kit.set_weather(CLEAR)
	var collected: GmgfResult = GmgfResult.failure(&"source_missing", "夹具没有生成资源点")
	var retired: bool = false
	for source: Node in units:
		collected = kit.gather(source.get_meta(&"item_id"), source.get_meta(&"yield"), CLEAR)
		if collected.ok:
			retired = spawner.release(source)
		source.free()
	check.call(retired and spawner.active_count() == 0 and kit.weather() == CLEAR,
		"F046-gather-retire 成功采集后宿主退役资源点 retired=%s active=%d weather=%s"
		% [retired, spawner.active_count(), kit.weather()])
	spawner.dispose()
	var before_craft: Array[int] = [kit.quantity(FIBER), kit.quantity(PANEL)]
	var produced: GmgfResult = kit.craft(recipe)
	var after_craft: Array[int] = [kit.quantity(FIBER), kit.quantity(PANEL)]
	check.call(collected.ok and collected.value == 3 and before_craft == [3, 0]
		and produced.ok and produced.value == {PANEL: 2} and after_craft == [1, 2],
		"F046-A2-gather-craft 采集进入同一背包并用于制作 gather=%s yield=%s before=%s craft=%s products=%s after=%s"
		% [collected.code, collected.value, before_craft, produced.code, produced.value, after_craft])
	var built: GmgfResult = kit.build(CELL, PANEL)
	check.call(built.ok and built.value == CELL and kit.quantity(PANEL) == 1 and kit.building_at(CELL) == PANEL,
		"F046-build-product 消耗制作产物建造 code=%s cell=%s remaining=%d placed=%s"
		% [built.code, built.value, kit.quantity(PANEL), kit.building_at(CELL)])
	var duplicate: GmgfResult = kit.build(CELL, PANEL)
	check.call(duplicate.code == GmgfSurvivalKit.CELL_OCCUPIED and kit.quantity(PANEL) == 1,
		"F046-build-occupied 占用格拒绝重复扣料 code=%s remaining=%d" % [duplicate.code, kit.quantity(PANEL)])
	var no_item: GmgfResult = kit.build(Vector3i.ZERO, BERRY)
	check.call(no_item.code == GmgfInventory.ITEM_NOT_FOUND and kit.building_at(Vector3i.ZERO).is_empty(),
		"F046-build-missing 缺建造物品不落格 code=%s placed='%s'" % [no_item.code, kit.building_at(Vector3i.ZERO)])

	var stopped: Array[GmgfDiagnostic] = fixture.host.stop()
	var kit_published: bool = entry.get_service(GmgfSurvivalKitModule.SERVICE_NAME) != null
	var time_published: bool = entry.get_service(GmgfTimeModule.SERVICE_NAME) != null
	check.call(stopped.is_empty() and not kit_published and not time_published and fixture.registry.names().is_empty(),
		"F046-host-stop 停机撤销已发布服务 errors=%d kit=%s time=%s registry=%s"
		% [stopped.size(), kit_published, time_published, fixture.registry.names()])
	var late: GmgfResult = kit.gather(FIBER, 1)
	check.call(late.code == GmgfInventory.DISPOSED and kit.quantity(FIBER) == 0 and kit.hunger() == 0.0
		and not kit.is_starving() and kit.building_at(CELL).is_empty() and kit.weather().is_empty(),
		"F046-stop-state 停机清空旧会话 code=%s fiber=%d hunger=%s starving=%s cell='%s' weather='%s'"
		% [late.code, kit.quantity(FIBER), kit.hunger(), kit.is_starving(), kit.building_at(CELL), kit.weather()])
	var clock_ref: WeakRef = weakref(time)
	time = null
	check.call(clock_ref.get_ref() == null, "F046-stop-clock 保留旧会话时宿主时钟已释放 alive=%s" % (clock_ref.get_ref() != null))
	var kit_ref: WeakRef = weakref(kit)
	kit = null
	check.call(kit_ref.get_ref() == null, "F046-stop-kit 会话已释放 alive=%s" % (kit_ref.get_ref() != null))


static func _check_failed_operations(check: Callable) -> void:
	var clock: GmgfTimeService = GmgfTimeService.new()
	var kit: GmgfSurvivalKit = GmgfSurvivalKit.new(clock)
	var invalid: GmgfResult = kit.start(_items(), 1, 8.0, NAN)
	var duplicate: GmgfResult = kit.start([_item(FIBER), _item(FIBER)], 1, 8.0, 2.0)
	var unavailable: GmgfResult = kit.gather(FIBER, 1)
	check.call(invalid.code == GmgfResult.OUT_OF_RANGE and duplicate.code == GmgfInventory.ITEM_ALREADY_DECLARED
		and unavailable.code == GmgfInventory.NOT_CONFIGURED and kit.quantity(FIBER) == 0,
		"F046-start-atomic 配置错误不发布背包 invalid=%s duplicate=%s gather=%s fiber=%d"
		% [invalid.code, duplicate.code, unavailable.code, kit.quantity(FIBER)])
	var retried: GmgfResult = kit.start(_items(), 1, 8.0, 2.0)
	var repeated: GmgfResult = kit.start([], 0, 1.0, 1.0)
	check.call(retried.ok and repeated.code == GmgfInventory.ALREADY_CONFIGURED and kit.hunger() == 8.0,
		"F046-start-retry 配置可修正后重试 retry=%s repeated=%s hunger=%s" % [retried.code, repeated.code, kit.hunger()])
	var gathered: GmgfResult = kit.gather(FIBER, 3)
	var overflow: GmgfResult = kit.gather(BERRY, 1)
	var rejected: GmgfResult = kit.craft(_recipe())
	check.call(gathered.ok and overflow.code == GmgfInventory.CAPACITY_EXCEEDED
		and rejected.code == GmgfInventory.CAPACITY_EXCEEDED and kit.quantity(FIBER) == 3
		and kit.quantity(PANEL) == 0 and kit.quantity(BERRY) == 0,
		"F046-capacity 满包拒绝采集并回滚制作 gather=%s overflow=%s craft=%s quantities=%s"
		% [gathered.code, overflow.code, rejected.code, [kit.quantity(FIBER), kit.quantity(PANEL), kit.quantity(BERRY)]])
	var not_food: GmgfResult = kit.eat(FIBER, INF)
	check.call(not_food.code == GmgfResult.OUT_OF_RANGE and kit.quantity(FIBER) == 3,
		"F046-eat-invalid 无效恢复值不扣物品 code=%s fiber=%d" % [not_food.code, kit.quantity(FIBER)])
	kit.dispose()
	kit.dispose()
	var late: GmgfResult = kit.start(_items(), 1, 8.0, 2.0)
	var external_clock: Error = clock.advance(1.0)
	check.call(late.code == GmgfInventory.DISPOSED and external_clock == OK and clock.game_time() == 1.0,
		"F046-dispose-idempotent 释放会话后外部时钟仍可用 code=%s advance=%d time=%s"
		% [late.code, external_clock, clock.game_time()])


static func _check_optional_loading(check: Callable) -> void:
	var disabled: Fixture = Fixture.new()
	disabled.start(false)
	var published: Object
	if disabled.started.entry != null:
		published = disabled.started.entry.get_service(GmgfSurvivalKitModule.SERVICE_NAME)
	check.call(disabled.started.ok and disabled.started.started == [GmgfTimeModule.MODULE_ID]
		and disabled.constructions[0] == 0 and published == null,
		"F046-disabled 禁用时跳过构造 ok=%s started=%s constructions=%d kit=%s"
		% [disabled.started.ok, disabled.started.started, disabled.constructions[0], published])
	disabled.host.stop()
	var missing: Fixture = Fixture.new()
	missing.start(true, false)
	var codes: Array[StringName] = []
	for diagnostic: GmgfDiagnostic in missing.started.errors:
		codes.append(diagnostic.code)
	check.call(not missing.started.ok and missing.started.entry == null and missing.started.started.is_empty()
		and missing.constructions[0] == 0 and codes == [GmgfDiagnostic.UNKNOWN_ID],
		"F046-missing-time 缺少时间服务时预检失败 ok=%s started=%s constructions=%d errors=%s"
		% [missing.started.ok, missing.started.started, missing.constructions[0], codes])
	missing.host.stop()


static func _items() -> Array[GmgfItemDefinition]:
	return [_item(FIBER), _item(PANEL), _item(BERRY)]


static func _item(id: StringName) -> GmgfItemDefinition:
	var definition: GmgfItemDefinition = GmgfItemDefinition.new()
	definition.id = id
	definition.stack_limit = 4
	return definition


static func _recipe() -> GmgfRecipeDefinition:
	var recipe: GmgfRecipeDefinition = GmgfRecipeDefinition.new()
	recipe.ingredients = {FIBER: 2}
	recipe.product_id = PANEL
	recipe.product_quantity = 2
	return recipe
