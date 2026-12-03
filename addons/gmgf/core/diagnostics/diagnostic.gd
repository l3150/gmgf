class_name GmgfDiagnostic
extends RefCounted
## 一条可由调用方按码处理的装配诊断。

## 必需的服务不存在，或已声明的依赖提供者未启用。
const MISSING_DEP: StringName = &"missing_dep"
## 依赖图中有回路。
const CYCLE: StringName = &"cycle"
## 清单重复声明了模块 ID。
const DUP_ID: StringName = &"dup_id"
## 依赖或覆盖引用了未知的模块 ID。
const UNKNOWN_ID: StringName = &"unknown_id"
## 清单项为空或 ID 格式错误。
const INVALID_MANIFEST: StringName = &"invalid_manifest"
## Profile 为空或覆盖项格式错误。
const INVALID_PROFILE: StringName = &"invalid_profile"
## 同一模块重复声明了同一个依赖名称。
const DUP_DEP: StringName = &"dup_dep"
## 依赖的服务有多个已启用的提供者。
const AMBIGUOUS_SERVICE: StringName = &"ambiguous_service"
## 已启用的模块未声明提供必需能力。
const MISSING_REQUIRED_CAPABILITY: StringName = &"missing_required_capability"
## 已启用的模块未声明提供可选能力。
const MISSING_OPTIONAL_CAPABILITY: StringName = &"missing_optional_capability"

## 稳定的机器可读码。
var code: StringName
## 给出原因及相关依赖的中文说明。
var message: String
## 涉及的模块 ID。输入缺少可用 ID 时为空字符串。
var subject: String


## 创建一条带错误码、说明和定位 ID 的诊断。
func _init(error_code: StringName = &"", description: String = "", module_id: String = "") -> void:
	code = error_code
	message = description
	subject = module_id
