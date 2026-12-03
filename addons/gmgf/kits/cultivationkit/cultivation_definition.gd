class_name GmgfCultivationDefinition
extends Resource
## Ordered realms and the rules for each transition to the next realm.

@export var realm_ids: Array[StringName] = []
@export var progression: GmgfProgressionDefinition
@export var breakthrough_chances: PackedFloat64Array = []
@export var failure_losses: PackedInt64Array = []
@export var root: GmgfCultivationRootDefinition
@export var technique: GmgfCultivationTechniqueDefinition
