class_name GmgfModule
extends Resource
## 单个模块的装配声明，可由多个 Profile 共享。

## 模块的点分小写 ID。
@export var id: String = ""
## 模块版本原文。
@export var version: String = ""
## 此模块声明提供的服务名。
@export var provides: PackedStringArray = []
## 必须启用的模块 ID 或服务名。
@export var requires: PackedStringArray = []
## Profile 无该模块覆盖项时使用的默认启用状态。
@export var enabled: bool = true
