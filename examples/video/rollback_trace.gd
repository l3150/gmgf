extends SceneTree
## 教学实验：第 3 个模块激活失败，看宿主按什么顺序把半成品收回去。
## 跑法：Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf -s res://examples/video/rollback_trace.gd

const CORE: String = "video.core"
const SCORE: String = "video.score"
const ACTION: String = "video.action"


class Probe extends GmgfModuleInstance:
	var id: String
	var fail_activate: bool = false

	func _init(p_id: String) -> void:
		id = p_id
		print("  构造      %-14s 受管对象" % id)

	func initialize() -> Error:
		print("  初始化    %-14s OK" % id)
		return OK

	func activate() -> Error:
		if fail_activate:
			print("  激活      %-14s 失败 ERR_BUSY" % id)
			return ERR_BUSY
		print("  激活      %-14s OK" % id)
		return OK

	func deactivate() -> Error:
		print("  停用      %-14s ← 回收" % id)
		return OK

	func dispose() -> Error:
		print("  释放      %-14s ← 销毁" % id)
		return OK

	func services() -> Dictionary:
		return {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var profile: GmgfProfile = GmgfProfile.new()
	var core: GmgfModule = GmgfModule.new()
	core.id = CORE
	var score: GmgfModule = GmgfModule.new()
	score.id = SCORE
	score.requires = [CORE]
	var action: GmgfModule = GmgfModule.new()
	action.id = ACTION
	action.requires = [SCORE]
	profile.modules = [action, score, core]  # 故意乱序，看谁负责排

	print("── 清单里写了 3 个模块（故意乱序） ──")
	var host: GmgfModuleHost = GmgfModuleHost.new()
	host.configure(profile, {
		CORE: _make_core,
		SCORE: _make_score,
		ACTION: _make_action,
	})
	print("")
	print("── 开始启动 ──")
	var result: GmgfStartResult = host.start()
	print("")
	if result.ok:
		print("── 启动成功 ──")
	else:
		print("── 启动失败，已经开始回滚 ──")
		for diagnostic: GmgfDiagnostic in result.errors:
			print("  诊断      [%s] %s" % [diagnostic.code, diagnostic.message])
		print("  启动过    %d 个模块（现已全部回收）" % result.started.size())
		print("  服务表    %d 项" % host._registry.names().size())
	quit(0)


func _make_core(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return Probe.new(CORE)


func _make_score(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return Probe.new(SCORE)


func _make_action(_context: GmgfModuleContext) -> GmgfModuleInstance:
	var probe: Probe = Probe.new(ACTION)
	probe.fail_activate = true
	return probe
