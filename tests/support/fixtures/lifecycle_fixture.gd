extends RefCounted

const A: String = "test.a"
const B: String = "test.b"
const STORE: StringName = &"demo.store"
const HIDDEN: StringName = &"demo.hidden"
const CONSTRUCTOR_ERROR: String = "P1-03 BrokenModule._init"

enum Fault { NONE, CONSTRUCTOR, INITIALIZE, ACTIVATE, SERVICES, CLEANUP }


class Store extends RefCounted:
	var active: bool = true


class TrackedModule extends GmgfModuleInstance:
	var _fixture: RefCounted
	var _module_id: String
	var _context: GmgfModuleContext
	var _store: Store

	func _init(fixture: RefCounted, module_id: String, context: GmgfModuleContext) -> void:
		_fixture = fixture
		_module_id = module_id
		_context = context
		_fixture.constructed.append(_module_id)
		if _module_id == A:
			_store = Store.new()
		else:
			_fixture.context_b = context

	func initialize() -> Error:
		_fixture.events.append("initialize:" + _module_id)
		if _module_id == B and _fixture.fault == Fault.INITIALIZE:
			_context.diagnostics.append(GmgfDiagnostic.new(&"fixture_initialize", "夹具附加诊断", B))
			return ERR_INVALID_DATA
		return OK

	func activate() -> Error:
		_fixture.events.append("activate:" + _module_id)
		if _module_id == B:
			_fixture.observe_b_activation(_context.services.get(STORE) as Store)
			if _fixture.fault == Fault.ACTIVATE:
				return ERR_BUSY
		return OK

	func deactivate() -> Error:
		_fixture.events.append("deactivate:" + _module_id)
		if _module_id == B:
			_fixture.observe_b_deactivation()
		if _module_id == B and _fixture.fault == Fault.CLEANUP:
			return FAILED
		return OK

	func dispose() -> Error:
		_fixture.events.append("dispose:" + _module_id)
		_fixture.disposed.append(_module_id)
		if _store != null:
			_store.active = false
		if _module_id == B and _fixture.fault == Fault.CLEANUP:
			return ERR_BUSY
		return OK

	func services() -> Dictionary:
		if _module_id != A:
			return {}
		_fixture.provided_store = _store
		if _fixture.fault == Fault.SERVICES:
			return {STORE: _store}
		return {STORE: _store, HIDDEN: RefCounted.new()}


class BrokenModule extends TrackedModule:
	func _init(fixture: RefCounted, context: GmgfModuleContext) -> void:
		super(fixture, A, context)
		assert(false, CONSTRUCTOR_ERROR)


var fault: Fault = Fault.NONE
var constructed: Array[String] = []
var events: Array[String] = []
var disposed: Array[String] = []
var context_b: GmgfModuleContext
var provided_store: Store
var received_store: Store
var registered_during_activation: bool = false
var unpublished_during_activation: bool = false
var revoked_before_deactivate: bool = false
var reentrant_start: GmgfStartResult
var reentrant_stop: Array[GmgfDiagnostic] = []
var published_entry: GmgfStartResult.Entry
var host_ref: WeakRef


func attach(host: GmgfModuleHost) -> void:
	host_ref = weakref(host)
	var configs: Dictionary = {B: {"nested": {"count": 7}}}
	host.configure(profile([STORE], configs), factories())


func profile(requirements: PackedStringArray, configs: Dictionary = {}) -> GmgfProfile:
	var a: GmgfModule = GmgfModule.new()
	a.id = A
	a.provides = [STORE, HIDDEN]
	var b: GmgfModule = GmgfModule.new()
	b.id = B
	b.requires = requirements
	var result: GmgfProfile = GmgfProfile.new()
	result.modules = [b, a]
	result.set_meta(GmgfModuleHost.MODULE_CONFIGS, configs)
	return result


func factories() -> Dictionary:
	return {A: _create_a, &"test.b": _create_b}


func observe_b_activation(store: Store) -> void:
	var host: GmgfModuleHost = host_ref.get_ref()
	received_store = store
	registered_during_activation = host._registry.has(STORE)
	unpublished_during_activation = host._entry == null
	reentrant_start = host.start()
	reentrant_stop = host.stop()


func observe_b_deactivation() -> void:
	if published_entry != null:
		revoked_before_deactivate = published_entry.get_service(STORE) == null


func _create_a(context: GmgfModuleContext) -> GmgfModuleInstance:
	if fault == Fault.CONSTRUCTOR:
		return BrokenModule.new(self, context)
	return TrackedModule.new(self, A, context)


func _create_b(context: GmgfModuleContext) -> GmgfModuleInstance:
	return TrackedModule.new(self, B, context)
