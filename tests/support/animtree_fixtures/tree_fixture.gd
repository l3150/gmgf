extends RefCounted

const STEP: float = 1.0 / 60.0


class ParameterMachine extends AnimationNodeStateMachine:
	# 由 Godot 将自定义参数注册到 AnimationTree 的参数列表。
	func _get_parameter_list() -> Array[Dictionary]:
		return [{"name": &"pose/intensity", "type": TYPE_FLOAT}]

	func _get_parameter_default_value(parameter: StringName) -> Variant:
		return 1.0 if parameter == &"pose/intensity" else null


class InvalidPlaybackMachine extends AnimationNodeStateMachine:
	# 故意用不兼容的默认值占用原生播放参数，验证拒绝路径。
	func _get_parameter_list() -> Array[Dictionary]:
		return [{"name": &"playback", "type": TYPE_INT}]

	func _get_parameter_default_value(_parameter: StringName) -> Variant:
		return -1


## 构造供无头测试手动推进的动画树。调用方负责释放返回的场景根。
static func create(scene: SceneTree) -> Node:
	var owner: Node = Node.new()
	var player: AnimationPlayer = AnimationPlayer.new()
	player.name = &"Player"
	var library: AnimationLibrary = AnimationLibrary.new()
	var machine: AnimationNodeStateMachine = ParameterMachine.new()
	for state: StringName in [&"idle", &"move", &"hit"]:
		library.add_animation(state, Animation.new())
		var node: AnimationNodeAnimation = AnimationNodeAnimation.new()
		node.animation = state
		machine.add_node(state, node)
	for edge: Array in [[&"idle", &"move"], [&"move", &"hit"], [&"hit", &"idle"]]:
		var transition: AnimationNodeStateMachineTransition = AnimationNodeStateMachineTransition.new()
		machine.add_transition(edge[0], edge[1], transition)
	player.add_animation_library(&"", library)
	owner.add_child(player)

	var tree: AnimationTree = AnimationTree.new()
	tree.name = &"Tree"
	tree.anim_player = NodePath("../Player")
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.tree_root = machine
	tree.active = true
	owner.add_child(tree)
	scene.root.add_child(owner)
	return owner
