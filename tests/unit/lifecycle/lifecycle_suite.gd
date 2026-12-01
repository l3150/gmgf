extends RefCounted

const Fixture = preload("res://tests/support/fixtures/lifecycle_fixture.gd")


static func run(record: Callable) -> void:
	_expect_success_and_stop(record)
	_expect_constructor_in_subprocess(record)
	_expect_failure_and_restart(
		record, Fixture.Fault.INITIALIZE, &"initialize_failed", Fixture.B, [Fixture.A],
		["initialize:test.a", "activate:test.a", "initialize:test.b"], [Fixture.B, Fixture.A]
	)
	_expect_failure_and_restart(
		record, Fixture.Fault.ACTIVATE, &"activate_failed", Fixture.B, [Fixture.A],
		["initialize:test.a", "activate:test.a", "initialize:test.b", "activate:test.b"],
		[Fixture.B, Fixture.A]
	)
	_expect_failure_and_restart(
		record, Fixture.Fault.SERVICES, &"service_registration_failed", Fixture.A, [Fixture.A],
		["initialize:test.a", "activate:test.a"], [Fixture.A]
	)
	_expect_preflight_guards(record)
	_expect_cleanup_continues(record)


static func check_constructor_error(record: Callable) -> void:
	_expect_failure_and_restart(
		record, Fixture.Fault.CONSTRUCTOR, &"factory_failed", Fixture.A, [], [], [Fixture.A]
	)


static func _expect_success_and_stop(record: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	var host: GmgfModuleHost = GmgfModuleHost.new()
	fixture.attach(host)
	var plan: GmgfPlan = host.preflight()
	record.call(plan.ok and plan.ordered == [Fixture.A, Fixture.B], "宿主采用预检顺序")
	record.call(fixture.constructed.is_empty(), "预检后的构造计数为零")
	record.call(host._entry == null and host._registry.names().is_empty(), "预检时入口与登记表为空")

	var result: GmgfStartResult = host.start()
	record.call(result.ok and result.errors.is_empty(), "两模块正常启动")
	record.call(result.started == [Fixture.A, Fixture.B], "实际激活顺序为 A、B")
	record.call(
		fixture.received_store != null and is_same(fixture.received_store, fixture.provided_store),
		"B 激活时得到 A 提供的同一服务实例"
	)
	record.call(fixture.registered_during_activation, "B 激活期间 registry 已登记 demo.store")
	record.call(fixture.unpublished_during_activation, "最后一个模块激活期间入口仍为空")
	record.call(
		result.entry != null and is_same(result.entry.get_service(Fixture.STORE), fixture.provided_store),
		"整组成功后发布的入口可取得已登记服务"
	)
	record.call(_injection_is_scoped(fixture.context_b), "B 的注入面只有声明服务、配置和诊断")
	record.call(_has_config(fixture.context_b, 7), "B 取得自己的嵌套配置")
	if fixture.context_b != null and fixture.context_b.config.has("nested"):
		fixture.context_b.config["nested"]["count"] = 99
	record.call(
		fixture.reentrant_start != null and not fixture.reentrant_start.ok
		and fixture.reentrant_start.entry == null
		and _has_diagnostic(fixture.reentrant_start.errors, &"host_busy", ""),
		"激活回调内重入启动被拒绝"
	)
	record.call(_has_diagnostic(fixture.reentrant_stop, &"host_busy", ""), "激活回调内重入停止被拒绝")

	var duplicate: GmgfStartResult = host.start()
	record.call(not duplicate.ok and duplicate.entry == null, "运行中再次启动返回失败")
	record.call(_has_diagnostic(duplicate.errors, &"host_busy", ""), "重复启动给出宿主状态诊断")
	record.call(host.configure(fixture.profile([]), {}) == ERR_BUSY, "运行时拒绝更换模块组合")
	record.call(
		fixture.constructed == [Fixture.A, Fixture.B] and fixture.disposed.is_empty()
		and host._registry.has(Fixture.STORE) and is_same(host._entry, result.entry),
		"拒绝操作保留运行中的入口、登记与实例"
	)

	var store: Fixture.Store = fixture.provided_store
	fixture.published_entry = result.entry
	record.call(host.stop().is_empty(), "首次停止无关停错误")
	record.call(fixture.disposed == [Fixture.B, Fixture.A], "正常停止逆序释放 B、A")
	record.call(
		fixture.events.slice(-4) == _cleanup_events([Fixture.B, Fixture.A], true),
		"正常停止逆序停用并释放"
	)
	record.call(fixture.revoked_before_deactivate and not store.active, "停用前撤销入口，释放后旧服务失效")
	record.call(host._entry == null and host._registry.names().is_empty(), "停止清空入口和登记")
	record.call(host.stop().is_empty(), "第二次停止安全")
	record.call(fixture.disposed == [Fixture.B, Fixture.A], "重复停止未重复释放")

	var restarted: GmgfStartResult = host.start()
	record.call(restarted.ok and restarted.started == [Fixture.A, Fixture.B], "同一宿主与 Profile 可重新启动")
	record.call(
		restarted.entry != null and restarted.entry.get_service(Fixture.STORE) != null
		and not is_same(restarted.entry.get_service(Fixture.STORE), store),
		"重新启动创建新的服务实例"
	)
	record.call(_has_config(fixture.context_b, 7), "重新启动从 Profile 取得未被实例改写的配置")
	record.call(result.entry != null and result.entry.get_service(Fixture.STORE) == null, "上一轮入口持续失效")
	host.stop()


static func _expect_failure_and_restart(
	record: Callable, fault: Fixture.Fault, code: StringName, subject: String,
	started: Array[String], startup_events: Array[String], disposed: Array[String]
) -> void:
	var fixture: Fixture = Fixture.new()
	var host: GmgfModuleHost = GmgfModuleHost.new()
	fixture.attach(host)
	fixture.fault = fault
	var result: GmgfStartResult = host.start()
	var label: String = String(code) + " "
	record.call(not result.ok, label + "启动失败")
	record.call(result.entry == null and host._entry == null, label + "入口未发布")
	record.call(_has_diagnostic(result.errors, code, subject), label + "记录阶段与模块 ID")
	if fault == Fixture.Fault.INITIALIZE:
		record.call(_has_diagnostic(result.errors, &"fixture_initialize", subject), label + "保留模块补充诊断")
	record.call(result.started == started, label + "保留实际激活顺序")
	record.call(fixture.disposed.count(Fixture.A) == fixture.constructed.count(Fixture.A), label + "A 释放次数与构造次数一致")
	record.call(fixture.disposed.count(Fixture.B) == fixture.constructed.count(Fixture.B), label + "B 释放次数与构造次数一致")
	record.call(fixture.disposed == disposed, label + "按构造逆序释放，包括失败实例")
	var expected_events: Array[String] = startup_events + _cleanup_events(disposed, fault != Fixture.Fault.CONSTRUCTOR)
	record.call(fixture.events == expected_events, label + "停用与释放覆盖实际进入的阶段")
	record.call(host._registry.names().is_empty(), label + "登记表已清空")
	fixture.fault = Fixture.Fault.NONE
	var retried: GmgfStartResult = host.start()
	record.call(retried.ok and retried.entry != null, label + "同一宿主重试成功")
	record.call(retried.started == [Fixture.A, Fixture.B], label + "重试完成整组激活")
	host.stop()


static func _expect_constructor_in_subprocess(record: Callable) -> void:
	# 冻结的 runner 会把任何脚本错误判为失败。子进程保留真实构造错误和回滚断言。
	var output: Array = []
	var exit_code: int = OS.execute(
		OS.get_executable_path(),
		["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "res://tests/unit/lifecycle/constructor_check.gd"],
		output, true
	)
	var log: String = "".join(output)
	record.call(exit_code == 0, "构造错误子进程完成全部回滚检查")
	var observed_error: bool = (
		log.count("SCRIPT ERROR:") == 1
		and log.contains("SCRIPT ERROR: Assertion failed: " + Fixture.CONSTRUCTOR_ERROR)
		and log.contains("at: BrokenModule._init")
	)
	record.call(observed_error, "固定引擎确实从模块 _init 报出预期脚本错误")
	var checks: int = 0
	for line: String in log.split("\n", false):
		if line.begins_with("P1-03-PASS ") or line.begins_with("P1-03-FAIL "):
			checks += 1
			var observation: String = line.get_slice(" ", 1).strip_edges().hex_decode().get_string_from_utf8()
			record.call(line.begins_with("P1-03-PASS ") and not observation.is_empty(), observation)
		elif line.begins_with("SCRIPT ERROR:"):
			print(line.strip_edges())
	record.call(checks == 11, "子进程执行并返回全部 11 条构造回滚断言")
	if exit_code != 0 or checks != 11 or not observed_error:
		print(log)


static func _expect_preflight_guards(record: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	var host: GmgfModuleHost = GmgfModuleHost.new()
	fixture.host_ref = weakref(host)
	var profile: GmgfProfile = fixture.profile([Fixture.STORE])
	var factories: Dictionary = fixture.factories()
	factories.erase(Fixture.B)
	host.configure(profile, factories)
	var missing_factory: GmgfPlan = host.preflight()
	record.call(
		not missing_factory.ok and missing_factory.ordered.is_empty()
		and _has_diagnostic(missing_factory.errors, &"invalid_factory", Fixture.B),
		"工厂缺失在预检中被定位"
	)
	var rejected: GmgfStartResult = host.start()
	record.call(not rejected.ok and rejected.entry == null and fixture.constructed.is_empty(), "预检失败时整组零构造")
	profile.overrides[Fixture.B] = false
	var only_a: GmgfStartResult = host.start()
	record.call(only_a.ok and only_a.started == [Fixture.A], "Profile 关闭模块后不要求其工厂")
	record.call(fixture.constructed == [Fixture.A], "禁用模块没有构造")
	host.stop()

	host.configure(fixture.profile([Fixture.A]), fixture.factories())
	var ordering_only: GmgfStartResult = host.start()
	record.call(ordering_only.ok and ordering_only.started == [Fixture.A, Fixture.B], "模块 ID 依赖保留激活顺序")
	record.call(
		fixture.context_b != null and fixture.context_b.services.is_empty(),
		"模块 ID 依赖不会授予未声明的服务"
	)
	host.stop()


static func _expect_cleanup_continues(record: Callable) -> void:
	var fixture: Fixture = Fixture.new()
	var host: GmgfModuleHost = GmgfModuleHost.new()
	fixture.attach(host)
	fixture.fault = Fixture.Fault.CLEANUP
	var result: GmgfStartResult = host.start()
	record.call(result.ok, "关停失败夹具成功启动")
	var errors: Array[GmgfDiagnostic] = host.stop()
	record.call(_has_diagnostic(errors, &"deactivate_failed", Fixture.B), "关停记录 B 的停用错误")
	record.call(_has_diagnostic(errors, &"dispose_failed", Fixture.B), "关停记录 B 的释放错误")
	record.call(fixture.disposed == [Fixture.B, Fixture.A] and host._registry.names().is_empty(), "关停错误不阻断逆序回收")


static func _injection_is_scoped(context: GmgfModuleContext) -> bool:
	if context == null or context.has_meta(&"registry") or context.has_meta(&"host"):
		return false
	for property: Dictionary in context.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var name: StringName = property["name"]
			var value: Variant = context.get(name)
			if name not in [&"services", &"config", &"diagnostics"] or value is GmgfServiceRegistry or value is GmgfModuleHost:
				return false
	return context.services.keys() == [Fixture.STORE] and context.services.is_read_only()


static func _has_config(context: GmgfModuleContext, count: int) -> bool:
	return context != null and context.config.get("nested") == {"count": count}


static func _has_diagnostic(errors: Array[GmgfDiagnostic], code: StringName, subject: String) -> bool:
	for diagnostic: GmgfDiagnostic in errors:
		if diagnostic.code == code and diagnostic.subject == subject and not diagnostic.message.is_empty():
			return true
	return false


static func _cleanup_events(disposed: Array[String], deactivate: bool) -> Array[String]:
	var expected: Array[String] = []
	for module_id: String in disposed:
		if deactivate:
			expected.append("deactivate:" + module_id)
		expected.append("dispose:" + module_id)
	return expected
