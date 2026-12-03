class_name GmgfCardKitModule
extends GmgfModuleInstance
## Publishes a single CardKit session for each enabled host startup.

const MODULE_ID: String = "kit.cardkit.module"
const SERVICE_NAME: StringName = &"kit.cardkit"

var _random: GmgfRandomService
var _time: GmgfTimeService
var _kit: GmgfCardKit


static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	definition.requires = PackedStringArray([
		String(GmgfRandomModule.SERVICE_NAME), String(GmgfTimeModule.SERVICE_NAME),
	])
	return definition


func _init(context: GmgfModuleContext) -> void:
	_random = context.services.get(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService
	_time = context.services.get(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService


func activate() -> Error:
	if _random == null or _time == null:
		return ERR_UNCONFIGURED
	if _kit != null:
		return ERR_ALREADY_IN_USE
	_kit = GmgfCardKit.new(_random, _time)
	return OK


func services() -> Dictionary:
	return {} if _kit == null else {SERVICE_NAME: _kit}


func deactivate() -> Error:
	if _kit != null:
		_kit.dispose()
		_kit = null
	return OK


func dispose() -> Error:
	deactivate()
	_random = null
	_time = null
	return OK
