class_name GmgfAnimationTreeSink
extends RefCounted
## 将表现请求转交给调用方持有的 AnimationTree，并收集失败诊断。

var _tree: AnimationTree
var _errors: Array[GmgfDiagnostic] = []


## 绑定动画树并记录装配失败。节点的配置、推进和释放由调用方负责。
func _init(tree: AnimationTree) -> void:
	_tree = tree
	if not is_ready():
		_not_ready()


## 请求 Godot 切换到根状态机的指定节点。空名直接成功。
func travel(state_name: StringName) -> GmgfResult:
	if state_name == &"":
		return GmgfResult.success(null)
	var playback: AnimationNodeStateMachinePlayback = _playback()
	if playback == null:
		return _not_ready()
	var machine: AnimationNodeStateMachine = _tree.tree_root as AnimationNodeStateMachine
	if not machine.has_node(state_name):
		return _failure(&"unknown_animation_state", "动画状态不存在", String(state_name))
	playback.travel(state_name)
	return GmgfResult.success(null)


## 写入引擎声明的参数。path 相对于 parameters/。
func set_param(path: StringName, value: Variant) -> GmgfResult:
	if not is_ready():
		return _not_ready()
	var property_path: StringName = StringName("parameters/" + String(path))
	for property: Dictionary in _tree.get_property_list():
		if StringName(property["name"]) == property_path:
			_tree.set(property_path, value)
			return GmgfResult.success(null)
	return _failure(&"param_missing", "动画参数不存在", String(property_path))


## 查询引擎当前播放节点。运行对象不可用时返回空名。
func current_state() -> StringName:
	var playback: AnimationNodeStateMachinePlayback = _playback()
	return playback.get_current_node() if playback != null else &""


## 查询绑定的树是否仍有效，并且根状态机提供原生播放对象。
func is_ready() -> bool:
	return _playback() != null


## 返回按发生顺序排列的诊断数组副本。
func errors() -> Array:
	return _errors.duplicate()


## 清空该实例已收集的诊断。
func clear_errors() -> void:
	_errors.clear()


func _playback() -> AnimationNodeStateMachinePlayback:
	if not is_instance_valid(_tree) or not _tree.tree_root is AnimationNodeStateMachine:
		return null
	var playback: Variant = _tree.get("parameters/playback")
	return playback if playback is AnimationNodeStateMachinePlayback else null


func _not_ready() -> GmgfResult:
	if not is_instance_valid(_tree):
		return _failure(&"tree_missing", "动画树缺失或已释放", "AnimationTree")
	if not _tree.tree_root is AnimationNodeStateMachine:
		return _failure(&"not_animation_state_machine", "动画树的根节点须为状态机", "tree_root")
	return _failure(&"tree_not_ready", "动画状态机的播放对象不可用", "parameters/playback")


func _failure(code: StringName, message: String, subject: String) -> GmgfResult:
	var diagnostic: GmgfDiagnostic = GmgfDiagnostic.new(code, message, subject)
	_errors.append(diagnostic)
	return GmgfResult.failure(code, message, [diagnostic])
