class_name GmgfAudioSink
extends RefCounted
## 宿主实现的音频命令接口。


## 播放指定 ID 的一次性声音。
func play(_id: StringName) -> void:
	pass


## 停止指定 ID 的一个声音。
func stop(_id: StringName) -> void:
	pass


## 设置总线的线性音量。
func set_volume(_bus: StringName, _value: float) -> void:
	pass


## 设置总线静音状态。
func set_muted(_bus: StringName, _muted: bool) -> void:
	pass
