extends GmgfAudioSink

var calls: Array[Array] = []


func play(id: StringName) -> void:
	calls.append([&"play", id])


func stop(id: StringName) -> void:
	calls.append([&"stop", id])


func set_volume(bus: StringName, value: float) -> void:
	calls.append([&"set_volume", bus, value])


func set_muted(bus: StringName, muted: bool) -> void:
	calls.append([&"set_muted", bus, muted])
