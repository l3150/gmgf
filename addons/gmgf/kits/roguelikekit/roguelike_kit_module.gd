class_name GmgfRoguelikeKitModule
extends GmgfModuleInstance
## 为一轮宿主装配发布一份局流程会话。

const MODULE_ID: String = "kit.roguelikekit.module"
const SERVICE_NAME: StringName = &"kit.roguelikekit"

var _random: GmgfRandomService
var _kit: GmgfRoguelikeKit


static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.requires = PackedStringArray([String(GmgfRandomModule.SERVICE_NAME)])
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	return definition


func _init(context: GmgfModuleContext) -> void:
	_random = context.services.get(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService


func activate() -> Error:
	if _random == null:
		return ERR_UNCONFIGURED
	if _kit != null:
		return ERR_ALREADY_IN_USE
	_kit = GmgfRoguelikeKit.new(_random)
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
	return OK
