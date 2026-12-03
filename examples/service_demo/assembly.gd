extends RefCounted
## 为独立示例提供八个真实服务模块的宿主工厂。

const SERVICE_NAMES: Array[StringName] = [
	GmgfRandomModule.SERVICE_NAME,
	GmgfTimeModule.SERVICE_NAME,
	GmgfSettingsModule.SERVICE_NAME,
	GmgfPoolModule.SERVICE_NAME,
	GmgfInputModule.SERVICE_NAME,
	GmgfLocalizationModule.SERVICE_NAME,
	GmgfAudioModule.SERVICE_NAME,
	GmgfSceneModule.SERVICE_NAME,
]


## 逐个查询 Phase 8 的服务名，返回当前可以解析的数量。
static func count_services(resolve: Callable) -> int:
	var count: int = 0
	for service_name: StringName in SERVICE_NAMES:
		if resolve.call(service_name) != null:
			count += 1
	return count


## 每轮装配显式注入登记表和宿主适配接口。
static func factories(
	registry: GmgfServiceModuleRegistry, audio_sink: GmgfAudioSink, scene_sink: GmgfSceneSink
) -> Dictionary:
	return {
		GmgfRandomModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfRandomModule.new(registry, 42),
		GmgfTimeModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfTimeModule.new(registry),
		GmgfSettingsModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfSettingsModule.new(registry),
		GmgfPoolModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfPoolModule.new(registry),
		GmgfInputModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfInputModule.new(registry),
		GmgfLocalizationModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfLocalizationModule.new(registry),
		GmgfAudioModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfAudioModule.new(registry, audio_sink),
		GmgfSceneModule.MODULE_ID: func(_context: GmgfModuleContext) -> GmgfModuleInstance:
			return GmgfSceneModule.new(registry, scene_sink),
	}
