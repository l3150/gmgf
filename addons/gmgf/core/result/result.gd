class_name GmgfResult
extends RefCounted
## 一次可能失败的调用的结果，包含机器可读码和定位诊断。

## 调用成功。
const OK: StringName = &"ok"
## 缺少必填字段。
const MISSING_FIELD: StringName = &"missing_field"
## 值与声明类型不符。
const TYPE_MISMATCH: StringName = &"type_mismatch"
## 数值超出声明边界。
const OUT_OF_RANGE: StringName = &"out_of_range"
## 值不在声明枚举中。
const NOT_IN_ENUM: StringName = &"not_in_enum"
## 字典包含未声明的字段。
const UNKNOWN_FIELD: StringName = &"unknown_field"
## 需要字典的位置收到其他值。
const NOT_A_DICTIONARY: StringName = &"not_a_dictionary"

## 调用是否成功。
var ok: bool = false
## 稳定的机器可读码。
var code: StringName
## 面向调用方的说明。
var message: String
## 成功时交付的值。
var value: Variant
## 失败时收集的定位诊断。
var errors: Array[GmgfDiagnostic] = []


## 创建带返回值的成功结果。
static func success(result_value: Variant) -> GmgfResult:
	var result: GmgfResult = GmgfResult.new()
	result.ok = true
	result.code = OK
	result.value = result_value
	return result


## 用调用方提供的码、说明及可选诊断创建失败结果。
static func failure(
	error_code: StringName, description: String, diagnostics: Array[GmgfDiagnostic] = []
) -> GmgfResult:
	var result: GmgfResult = GmgfResult.new()
	result.code = error_code
	result.message = description
	result.errors.assign(diagnostics)
	return result
