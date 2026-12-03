extends RefCounted

const HOST_PROFILE: String = "res://tests/support/bench_fixtures/host_profile.tres"
const DEFINITION_COUNT: int = 1000
const EVENT_NAME: StringName = &"bench.published"
const SAVE_MODULE: String = "bench.snapshot"


class EventReceiver extends RefCounted:
	var count: int = 0

	func receive(_event: GmgfEvent) -> void:
		count += 1


## 各负载独立执行三轮，以耗时的中位数生成结果。操作失败时不产出部分结果。
func run() -> Array[Dictionary]:
	var cases: Array[Array] = [
		["host_start", 1, _host_start],
		["service_resolve", 100000, _service_resolve],
		["event_publish", 100000, _event_publish],
		["fsm_tick", 100000, _fsm_tick],
		["hfsm_convert", 10000, _hfsm_convert],
		["parallel_tick", 10000, _parallel_tick],
		["stack_push_pop", 10000, _stack_push_pop],
		["bt_tick", 10000, _bt_tick],
		["data_load", 100, _data_load],
		["save_roundtrip", 100, _save_roundtrip],
		["inspector_record", 100000, _inspector_record],
	]
	var items: Array[Dictionary] = []
	for entry: Array in cases:
		var name: String = entry[0]
		var iters: int = entry[1]
		var workload: Callable = entry[2]
		var samples: Array[int] = []
		for round_index: int in range(3):
			var elapsed_us: int = workload.call(iters)
			if elapsed_us <= 0:
				printerr("基准 %s 第 %d 轮失败，耗时 %d µs。" % [name, round_index + 1, elapsed_us])
				return []
			samples.append(elapsed_us)
		samples.sort()
		var median_us: int = samples[1]
		items.append({
			"name": name,
			"iters": iters,
			"ms": median_us / 1000.0,
			"per_op_us": float(median_us) / iters,
		})
	return items


func _measure(iters: int, operation: Callable) -> int:
	var start: int = Time.get_ticks_usec()
	for index: int in range(iters):
		if operation.call(index) != true:
			printerr("第 %d 次操作未成功。" % (index + 1))
			return -1
	return Time.get_ticks_usec() - start


func _host_start(_iters: int) -> int:
	var start: int = Time.get_ticks_usec()
	var profile: GmgfProfile = ResourceLoader.load(HOST_PROFILE, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
	if profile == null:
		return -1
	var factories: Dictionary = {}
	for module: GmgfModule in profile.modules:
		factories[module.id] = _make_module
	var host: GmgfModuleHost = GmgfModuleHost.new()
	if host.configure(profile, factories) != OK:
		return -1
	var result: GmgfStartResult = host.start()
	var elapsed_us: int = Time.get_ticks_usec() - start
	var stopped: Array[GmgfDiagnostic] = host.stop()
	return elapsed_us if result.ok and result.started.size() == 5 and stopped.is_empty() else -1


func _make_module(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfModuleInstance.new()


func _service_resolve(iters: int) -> int:
	var registry: GmgfServiceRegistry = GmgfServiceRegistry.new()
	var service: RefCounted = RefCounted.new()
	var key: StringName = &"bench.service"
	if registry.register(key, service) != OK:
		return -1
	return _measure(iters, func(_index: int) -> bool: return registry.get(key) == service)


func _event_publish(iters: int) -> int:
	var bus: GmgfEventBus = GmgfEventBus.new()
	var receiver: EventReceiver = EventReceiver.new()
	var token: int = bus.subscribe(EVENT_NAME, receiver.receive)
	var elapsed_us: int = _measure(iters, func(_index: int) -> bool: return bus.publish(EVENT_NAME) == OK)
	return elapsed_us if bus.unsubscribe(token) and receiver.count == iters else -1


func _toggle_machine() -> GmgfStateMachine:
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	if not machine.add_state(&"a", GmgfState.new()).ok or not machine.add_state(&"b", GmgfState.new()).ok:
		return null
	if not machine.add_transition(GmgfTransition.create(&"a", &"b", &"next")).ok:
		return null
	if not machine.add_transition(GmgfTransition.create(&"b", &"a", &"next")).ok:
		return null
	return machine


func _fsm_tick(iters: int) -> int:
	var machine: GmgfStateMachine = _toggle_machine()
	if machine == null or not machine.start(&"a").ok:
		return -1
	var elapsed_us: int = _measure(iters, func(_index: int) -> bool:
		return machine.request(&"next").ok and machine.flush().ok
	)
	return elapsed_us if machine.stop().ok else -1


func _hfsm_convert(iters: int) -> int:
	var child: GmgfStateMachine = _toggle_machine()
	var parent: GmgfState = GmgfState.new()
	var machine: GmgfStateMachine = GmgfStateMachine.new()
	if child == null or not parent.set_child_machine(child, &"a").ok:
		return -1
	if not machine.add_state(&"parent", parent).ok or not machine.add_state(&"fallback", GmgfState.new()).ok:
		return -1
	if not machine.add_transition(GmgfTransition.create(&"parent", &"fallback", &"next")).ok:
		return -1
	if not machine.start(&"parent").ok:
		return -1
	var elapsed_us: int = _measure(iters, func(_index: int) -> bool:
		return machine.request(&"next").ok and machine.flush().ok
	)
	var expected: StringName = &"parent.a" if iters % 2 == 0 else &"parent.b"
	var inner_first: bool = machine.active_path() == expected
	return elapsed_us if machine.stop().ok and inner_first else -1


func _parallel_tick(iters: int) -> int:
	var parallel: GmgfParallelMachine = GmgfParallelMachine.new()
	for domain: StringName in [&"left", &"right"]:
		var machine: GmgfStateMachine = GmgfStateMachine.new()
		if not machine.add_state(&"a", GmgfState.new()).ok or not parallel.add_domain(domain, machine).ok:
			return -1
	if not parallel.start({&"left": &"a", &"right": &"a"}).ok:
		return -1
	var elapsed_us: int = _measure(iters, func(_index: int) -> bool: return parallel.tick(1.0 / 60.0).ok)
	return elapsed_us if parallel.stop().ok else -1


func _stack_push_pop(iters: int) -> int:
	var stack: GmgfStackMachine = GmgfStackMachine.new()
	if not stack.add_state(&"base", GmgfState.new()).ok or not stack.add_state(&"overlay", GmgfState.new()).ok:
		return -1
	if not stack.start(&"base").ok:
		return -1
	var elapsed_us: int = _measure(iters, func(_index: int) -> bool:
		return stack.push(&"overlay").ok and stack.pop().ok
	)
	return elapsed_us if stack.stop().ok else -1


func _bt_tick(iters: int) -> int:
	var node: GmgfBTNode = GmgfBTAction.new(func(_context: Dictionary) -> int: return GmgfBTStatus.SUCCESS)
	for _level: int in range(7):
		node = GmgfBTSequence.new([node])
	var tree: GmgfBehaviorTree = GmgfBehaviorTree.new()
	if not tree.set_root(node).ok or tree.depth() != 8:
		return -1
	var context: Dictionary = {}
	return _measure(iters, func(_index: int) -> bool: return tree.tick(context) == GmgfBTStatus.SUCCESS)


func _data_load(iters: int) -> int:
	var path: String = "user://gmgf_bench_%d_definitions.json" % OS.get_process_id()
	var definitions: Array[int] = []
	for index: int in range(DEFINITION_COUNT):
		definitions.append(index % 10)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("无法创建定义夹具 %s，错误 %s。" % [path, error_string(FileAccess.get_open_error())])
		return -1
	var stored: bool = file.store_string(JSON.stringify({"definitions": definitions}))
	file.close()
	var loader: GmgfDataLoader = GmgfDataLoader.new()
	var schema: GmgfSchema = GmgfSchema.new().field("definitions", TYPE_ARRAY, true)
	var elapsed_us: int = -1
	if stored:
		elapsed_us = _measure(iters, _load_definitions.bind(loader, schema, path))
	loader.clear_cache(path)
	var removed: Error = DirAccess.remove_absolute(path)
	return elapsed_us if removed == OK else -1


func _load_definitions(_index: int, loader: GmgfDataLoader, schema: GmgfSchema, path: String) -> bool:
	loader.clear_cache(path)
	var loaded: GmgfResult = loader.load_json(path)
	if not loaded.ok:
		printerr(loaded.message)
		return false
	var checked: GmgfResult = schema.validate(loaded.value, path)
	if not checked.ok:
		printerr(checked.message)
		return false
	var definitions: Array = checked.value["definitions"]
	if definitions.size() != DEFINITION_COUNT:
		printerr("%s: definitions 应含 %d 条定义。" % [path, DEFINITION_COUNT])
		return false
	# 定义以数组下标为 ID，每条定义保存一个 0 至 9 的整数参数。
	var valid: bool = true
	for index: int in range(definitions.size()):
		var value: Variant = definitions[index]
		if not value is float or value < 0.0 or value > 9.0 or value != floorf(value):
			printerr("%s: definitions[%d] 必须是 0 至 9 的整数。" % [path, index])
			valid = false
	return valid


func _save_roundtrip(iters: int) -> int:
	var root: String = "user://gmgf_bench_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var created: Error = DirAccess.make_dir_absolute(root)
	if created != OK:
		printerr("无法创建存档夹具目录 %s，错误 %s。" % [root, error_string(created)])
		return -1
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	manager.configure(root)
	manager.register_module(SAVE_MODULE, 1)
	var modules: Dictionary = {SAVE_MODULE: {"value": 7}}
	var slots: PackedStringArray = []
	for index: int in range(iters):
		slots.append("slot_%d" % index)
	var elapsed_us: int = _measure(iters, _roundtrip.bind(manager, slots, modules))
	var cleaned: bool = true
	for file: String in DirAccess.get_files_at(root):
		var removed: Error = DirAccess.remove_absolute(root.path_join(file))
		cleaned = removed == OK and cleaned
	return elapsed_us if DirAccess.remove_absolute(root) == OK and cleaned else -1


func _roundtrip(index: int, manager: GmgfSaveManager, slots: PackedStringArray, modules: Dictionary) -> bool:
	var slot: String = slots[index]
	var saved: GmgfResult = manager.save(slot, modules)
	if not saved.ok:
		printerr(saved.message)
		return false
	var loaded: GmgfResult = manager.load(slot)
	if not loaded.ok:
		printerr(loaded.message)
		return false
	return loaded.value["modules"] == modules


func _inspector_record(iters: int) -> int:
	var context: GmgfModuleContext = GmgfModuleContext.new()
	return _measure(iters, func(_index: int) -> bool:
		context.diagnostics.append(GmgfDiagnostic.new(&"bench_record", "基准记录", "bench.event"))
		if context.diagnostics.size() > 32:
			context.diagnostics.pop_front()
		return true
	)
