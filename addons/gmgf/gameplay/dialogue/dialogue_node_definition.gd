class_name GmgfDialogueNodeDefinition
extends Resource
## A line with ordered choices, or a terminal marker that closes the dialogue.

@export var id: StringName = &""
@export var text_key: StringName = &""
@export var terminal: bool = false
@export var choices: Array[GmgfDialogueChoiceDefinition] = []
