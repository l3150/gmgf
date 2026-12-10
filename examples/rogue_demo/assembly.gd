extends RefCounted
## Roguelike Demo 的宿主装配：Profile、双 Kit 工厂与战斗用属性/生命组件。

const PROFILE: GmgfProfile = preload("profile.tres")
const ATTRIBUTES: StringName = &"rogue_demo.attribute"
const HEALTH: StringName = &"rogue_demo.health"
const MAX_HEALTH: StringName = &"max_health"
const ENERGY_PER_TURN: StringName = &"energy_per_turn"


class AttributeModule extends GmgfModuleInstance:
	var _sets: Dictionary[StringName, GmgfAttributeSet] = {}
	var _disposed: bool

	func services() -> Dictionary:
		return {ATTRIBUTES: self}

	func create_unit(id: StringName, bases: Dictionary[StringName, float]) -> Error:
		if _disposed:
			return ERR_UNAVAILABLE
		if _sets.has(id):
			return ERR_ALREADY_EXISTS
		var values: GmgfAttributeSet = GmgfAttributeSet.new()
		for attribute: StringName in bases:
			var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
			definition.id = attribute
			definition.default_value = bases[attribute]
			definition.maximum = bases[attribute]
			var error: Error = values.declare(definition)
			if error != OK:
				return error
		_sets[id] = values
		return OK

	func unit(id: StringName) -> GmgfAttributeSet:
		return _sets.get(id)

	func dispose() -> Error:
		_disposed = true
		var status: Error = OK
		for values: GmgfAttributeSet in _sets.values():
			var error: Error = values.dispose()
			if status == OK:
				status = error
		_sets.clear()
		return status


class HealthModule extends GmgfModuleInstance:
	var _attributes: AttributeModule
	var _units: Dictionary[StringName, GmgfHealthComponent] = {}

	func _init(context: GmgfModuleContext) -> void:
		_attributes = context.services.get(ATTRIBUTES) as AttributeModule

	func activate() -> Error:
		return OK if _attributes != null else ERR_UNCONFIGURED

	func services() -> Dictionary:
		return {HEALTH: self}

	func create_unit(id: StringName, health: float) -> Error:
		if _attributes == null:
			return ERR_UNAVAILABLE
		if _units.has(id):
			return ERR_ALREADY_EXISTS
		var component: GmgfHealthComponent = GmgfHealthComponent.new()
		var error: Error = component.configure(_attributes.unit(id), MAX_HEALTH, health)
		if error != OK:
			return error
		_units[id] = component
		return OK

	func unit(id: StringName) -> GmgfHealthComponent:
		return _units.get(id)

	func forget(id: StringName) -> Error:
		var component: GmgfHealthComponent = _units.get(id)
		if component == null:
			return ERR_DOES_NOT_EXIST
		_units.erase(id)
		return component.dispose()

	func dispose() -> Error:
		var status: Error = OK
		for component: GmgfHealthComponent in _units.values():
			var error: Error = component.dispose()
			if status == OK:
				status = error
		_units.clear()
		_attributes = null
		return status


static func create_host(profile: GmgfProfile = PROFILE) -> GmgfModuleHost:
	var host: GmgfModuleHost = GmgfModuleHost.new()
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	host.configure(profile, {
		GmgfRandomModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfRandomModule.new(registry),
		GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfTimeModule.new(registry),
		"gameplay.attribute": func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return AttributeModule.new(),
		"gameplay.health": func(context: GmgfModuleContext) -> GmgfModuleInstance:
			return HealthModule.new(context),
		"gameplay.effect": _kit_component,
		"gameplay.card": _kit_component,
		"gameplay.ability": _kit_component,
		"gameplay.turn": _kit_component,
		GmgfCardKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfCardKitModule.new(context),
		GmgfRoguelikeKitModule.MODULE_ID: func(context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfRoguelikeKitModule.new(context),
	})
	return host


static func startup_diagnostic(result: GmgfStartResult) -> String:
	if result == null:
		return "没有宿主启动结果"
	var lines: PackedStringArray = []
	for diagnostic: GmgfDiagnostic in result.errors:
		lines.append("%s %s：%s" % [diagnostic.subject, diagnostic.code, diagnostic.message])
	return "\n".join(lines)


static func _kit_component(_context: GmgfModuleContext) -> GmgfModuleInstance:
	# CardKit 自行构造并释放这些组件；这里只提供空模块占位，保持装配形状与 card_demo 一致。
	return GmgfModuleInstance.new()
