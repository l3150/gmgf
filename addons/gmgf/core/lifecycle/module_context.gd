class_name GmgfModuleContext
extends RefCounted
## 单个模块工厂的注入参数。

## 按清单声明的服务名索引。宿主交付的字典为只读。
var services: Dictionary[StringName, Object] = {}
## 本轮属于当前模块的配置副本。
var config: Dictionary = {}
## 模块可补充诊断，宿主在该模块启动失败时合并到结果。
var diagnostics: Array[GmgfDiagnostic] = []
