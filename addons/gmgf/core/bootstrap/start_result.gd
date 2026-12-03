class_name GmgfStartResult
extends RefCounted
## 一次同步启动的结果。


class Entry extends RefCounted:
	## 成功启动后交给宿主调用方的服务入口。

	var _services: Dictionary[StringName, Object] = {}

	## 返回本轮已发布的服务。缺少服务或装配已停止时返回 null。
	func get_service(service_name: StringName) -> Object:
		return _services.get(service_name)


## 整组模块是否已激活且服务已登记。
var ok: bool = false
## 成功通过 activate 的实际顺序。发生回滚后仍保留本次记录。
var started: Array[String] = []
## 本次失败与回滚诊断。
var errors: Array[GmgfDiagnostic] = []
## 本次预检发现的非阻断诊断。
var warnings: Array[GmgfDiagnostic] = []
## 仅在成功时交付。宿主停止后此入口失效。
var entry: Entry
