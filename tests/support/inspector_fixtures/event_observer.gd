extends RefCounted


## 订阅已提交的领域事实，只向诊断实例写入观察记录，返回供调用方清理的 token。
static func subscribe(
	bus: GmgfEventBus, topic: StringName, source: StringName, model: GmgfInspectorModel
) -> int:
	return bus.subscribe(topic, func(event: GmgfEvent) -> void:
		model.record_event(event.name, source)
	)
