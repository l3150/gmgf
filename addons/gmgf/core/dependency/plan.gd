class_name GmgfPlan
extends RefCounted
## 一次依赖预检的结果。

## 通过预检时的完整模块顺序。失败时为空。
var ordered: Array[String] = []
## 是否通过预检。
var ok: bool = false
## 失败时的定位诊断。
var errors: Array[GmgfDiagnostic] = []
## 预检发现的非阻断诊断。
var warnings: Array[GmgfDiagnostic] = []
