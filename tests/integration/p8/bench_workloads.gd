extends "res://tests/support/bench_fixtures/workloads.gd"
## 在隔离项目里替换启动负载，沿用原来的采样、其他十项负载和报告格式。

const ServiceAssembly = preload("res://examples/service_demo/assembly.gd")
const SERVICE_PROFILE: String = "res://examples/service_demo/default_profile.tres"


func _host_start(_iters: int) -> int:
	var start: int = Time.get_ticks_usec()
	var profile: GmgfProfile = ResourceLoader.load(SERVICE_PROFILE, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
	if profile == null:
		return -1
	var registry: GmgfServiceModuleRegistry = GmgfServiceModuleRegistry.new()
	var factories: Dictionary = ServiceAssembly.factories(registry, null, null)
	var host: GmgfModuleHost = GmgfModuleHost.new()
	if host.configure(profile, factories) != OK:
		return -1
	var result: GmgfStartResult = host.start()
	var elapsed_us: int = Time.get_ticks_usec() - start
	var registered: int = registry.names().size()
	var stopped: Array[GmgfDiagnostic] = host.stop()
	print("BENCH_HOST_PROFILE modules=%d services=%d" % [result.started.size(), registered])
	if not result.ok or result.started.size() != 8 or registered != 8:
		return -1
	return elapsed_us if stopped.is_empty() and registry.names().is_empty() else -1
