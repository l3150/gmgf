extends RefCounted

const CountedManifest = preload("res://tests/support/fixtures/counted_manifest.gd")


static func run(record: Callable) -> void:
	var a: GmgfModule = _module("test.a", [], ["score", "test.score"])
	var b: GmgfModule = _module("test.b", ["test.a"])
	var c: GmgfModule = _module("test.c", ["test.b"])

	_expect_order(record, "正序注册", _profile([a, b]), ["test.a", "test.b"])
	_expect_order(record, "逆序注册", _profile([b, a]), ["test.a", "test.b"])
	_expect_order(record, "再次正序注册", _profile([a, b]), ["test.a", "test.b"])
	_expect_order(
		record, "三个独立模块",
		_profile([_module("test.c"), _module("test.b"), a]), ["test.a", "test.b", "test.c"]
	)
	var service_consumer: GmgfModule = _module("test.action", ["score"])
	_expect_order(
		record, "通过服务名建立依赖",
		_profile([service_consumer, a]), ["test.a", "test.action"]
	)
	_expect_order(record, "只安装提供者", _profile([a]), ["test.a"])
	_expect_order(record, "覆盖关闭消费者", _profile([b, a], {&"test.b": false}), ["test.a"])
	_expect_order(record, "三层依赖链", _profile([c, a, b]), ["test.a", "test.b", "test.c"])
	_expect_order(
		record, "同层模块按 ID 排序",
		_profile([_module("test.aa", ["test.a"]), _module("test.z"), a]),
		["test.a", "test.z", "test.aa"]
	)
	_expect_order(
		record, "模块 ID 与服务名解析到同一提供者",
		_profile([_module("test.action", ["test.score", "test.a"]), a]), ["test.a", "test.action"]
	)
	_expect_order(
		record, "模块 ID 优先于同名服务",
		_profile([_module("test.action", ["test.score"]), _module("test.score", ["test.b"]), b, a]),
		["test.a", "test.b", "test.score", "test.action"]
	)

	var previous_count: int = CountedManifest.construction_count
	var copy: Resource = a.duplicate()
	record.call(
		copy != null and CountedManifest.construction_count == previous_count + 1,
		"构造计数器能观察输入清单的复制"
	)
	_expect_failure(
		record, "缺依赖服务", _profile([_module("test.action", ["score"])]),
		&"missing_dep", "test.action", "score"
	)
	_expect_failure(
		record, "自循环", _profile([_module("test.a", ["test.a"])]),
		&"cycle", "test.a", "test.a -> test.a"
	)
	_expect_failure(
		record, "双节点循环", _profile([_module("test.a", ["test.b"]), b]),
		&"cycle", "test.a", "test.a -> test.b -> test.a"
	)
	_expect_failure(
		record, "重复模块 ID", _profile([a, _module("test.a")]),
		&"dup_id", "test.a", "test.a"
	)
	_expect_failure(
		record, "依赖指向未知模块 ID", _profile([_module("test.a", ["test.unknown"])]),
		&"unknown_id", "test.a", "test.unknown"
	)
	_expect_failure(
		record, "覆盖引用未知模块 ID", _profile([a], {"test.unknown": false}),
		&"unknown_id", "test.unknown", "test.unknown"
	)
	var disabled_consumer: GmgfModule = _module("test.b", ["test.a"], [], false)
	_expect_failure(
		record, "覆盖启用消费者并关闭提供者",
		_profile([a, disabled_consumer], {"test.a": false, "test.b": true}),
		&"missing_dep", "test.b", "test.a"
	)
	_expect_order(
		record, "覆盖启用消费者且保留共享声明的默认状态",
		_profile([a, disabled_consumer], {"test.b": true}), ["test.a", "test.b"]
	)
	_expect_order(
		record, "下一次预检仍使用默认启用状态", _profile([a, disabled_consumer]), ["test.a"]
	)

	_expect_failure(
		record, "环诊断定位实际回路而非被阻塞的消费者",
		_profile([_module("test.aa", ["test.b"]), _module("test.b", ["test.c"]), c, a]),
		&"cycle", "test.b", "test.b -> test.c -> test.b"
	)
	_expect_failure(
		record, "依赖服务的所有提供者均已关闭",
		_profile([service_consumer, a], {"test.a": false}),
		&"missing_dep", "test.action", "未启用"
	)
	var second_provider: GmgfModule = _module("test.z", [], ["score"])
	_expect_failure(
		record, "多个已启用模块提供同一个必需服务",
		_profile([service_consumer, second_provider, a]),
		&"ambiguous_service", "test.action", "test.a, test.z"
	)
	_expect_order(
		record, "同名服务只解析启用的提供者",
		_profile([service_consumer, a, second_provider], {"test.a": false}), ["test.z", "test.action"]
	)
	_expect_failure(
		record, "重复声明同一个依赖", _profile([a, _module("test.b", ["test.a", "test.a"])]),
		&"dup_dep", "test.b", "test.a"
	)
	_expect_failure(
		record, "清单 ID 格式错误", _profile([_module("Test.a")]),
		&"invalid_manifest", "Test.a", "点分小写"
	)
	_expect_failure(
		record, "覆盖值须为布尔值", _profile([a], {"test.a": 1}),
		&"invalid_profile", "test.a", "布尔值"
	)


static func _module(
	id: String, requirements: PackedStringArray = [], services: PackedStringArray = [],
	enabled: bool = true
) -> GmgfModule:
	var manifest: GmgfModule = CountedManifest.new()
	manifest.id = id
	manifest.requires = requirements
	manifest.provides = services
	manifest.enabled = enabled
	return manifest


static func _profile(modules: Array[GmgfModule], overrides: Dictionary = {}) -> GmgfProfile:
	var profile: GmgfProfile = GmgfProfile.new()
	profile.modules = modules
	profile.overrides = overrides
	return profile


static func _expect_order(
	record: Callable, label: String, profile: GmgfProfile, expected: Array[String]
) -> void:
	var result: GmgfPlan = GmgfDependency.plan(profile)
	record.call(result.ok and result.errors.is_empty(), "%s：预检成功且无诊断" % label)
	record.call(result.ordered == expected, "%s：顺序 %s，期望 %s" % [label, result.ordered, expected])


static func _expect_failure(
	record: Callable, label: String, profile: GmgfProfile, code: StringName, subject: String, detail: String
) -> void:
	CountedManifest.construction_count = 0
	var result: GmgfPlan = GmgfDependency.plan(profile)
	record.call(not result.ok, "%s：预检失败" % label)
	record.call(result.ordered.is_empty(), "%s：没有可执行的顺序" % label)
	var has_code: bool = false
	var has_subject: bool = false
	var has_detail: bool = false
	for diagnostic: GmgfDiagnostic in result.errors:
		if diagnostic.code == code:
			has_code = true
			if diagnostic.subject == subject:
				has_subject = true
				has_detail = has_detail or diagnostic.message.contains(detail)
	record.call(has_code, "%s：诊断码 %s" % [label, code])
	record.call(has_subject, "%s：诊断关联 %s" % [label, subject])
	record.call(has_detail, "%s：诊断详情包含 %s" % [label, detail])
	record.call(
		CountedManifest.construction_count == 0,
		"%s：预检期间构造次数 %d，期望 0" % [label, CountedManifest.construction_count]
	)
