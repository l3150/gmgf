class_name GmgfProfile
extends Resource
## 一次预检的清单和启用配置。

## 显式提交的模块声明。
@export var modules: Array[GmgfModule] = []
## 用模块 ID 查找的布尔启用覆盖。
@export var overrides: Dictionary = {}
## 供调用方识别配置的名称。
@export var name: String = ""
