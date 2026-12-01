extends RefCounted

const DemoEvents = preload("res://examples/minimal_demo/modules/demo_events.gd")
const BUS_SERVICE: StringName = &"core.event_bus"
const COUNTER_SERVICE: StringName = &"test.committed_counter"


class BusProvider extends GmgfModuleInstance:
	var _bus: GmgfEventBus

	func _init(bus: GmgfEventBus) -> void:
		_bus = bus

	func services() -> Dictionary:
		return {BUS_SERVICE: _bus}


class Counter extends GmgfModuleInstance:
	var value: int = 0
	var _bus: GmgfEventBus

	func _init(bus: GmgfEventBus) -> void:
		_bus = bus

	func commit(next_value: int) -> Error:
		value = next_value
		return _bus.publish(DemoEvents.ACTION_COMPLETED, {"value": value})

	func services() -> Dictionary:
		return {COUNTER_SERVICE: self}


static func make_host() -> GmgfModuleHost:
	var provider: GmgfModule = GmgfModule.new()
	provider.id = "test.event_provider"
	provider.provides = [BUS_SERVICE]
	var counter: GmgfModule = GmgfModule.new()
	counter.id = "test.counter"
	counter.provides = [COUNTER_SERVICE]
	counter.requires = [BUS_SERVICE]
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = [counter, provider]
	var host: GmgfModuleHost = GmgfModuleHost.new()
	host.configure(profile, {
		provider.id: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return BusProvider.new(GmgfEventBus.new()),
		counter.id: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			return Counter.new(context.services[BUS_SERVICE] as GmgfEventBus),
	})
	return host
