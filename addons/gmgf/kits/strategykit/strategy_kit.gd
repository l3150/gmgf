class_name GmgfStrategyKit
extends RefCounted
## Owns a tactical grid, unit occupancy and action points for one match.

const MAX_GRID_CELLS: int = 65536
const NO_CELL: Vector2i = Vector2i(2147483647, 2147483647)


class Unit extends RefCounted:
	var cell: Vector2i
	var action_points_per_turn: int
	var action_points: int

	func _init(definition: GmgfStrategyUnitDefinition) -> void:
		cell = definition.start_cell
		action_points_per_turn = definition.action_points_per_turn
		action_points = action_points_per_turn


var _grid: AStarGrid2D
var _turns: GmgfTurnManager
var _units: Dictionary[StringName, Unit] = {}
var _occupants: Dictionary[Vector2i, StringName] = {}
var _cost_per_step: int = 0
var _disposed: bool = false


func start(
	region: Rect2i, definitions: Array[GmgfStrategyUnitDefinition], cost_per_step: int,
	blocked_cells: Array[Vector2i] = []
) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _grid != null:
		return ERR_ALREADY_IN_USE
	if not _valid_region(region) or definitions.is_empty() or cost_per_step <= 0:
		return ERR_INVALID_PARAMETER

	var blocked: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in blocked_cells:
		if not region.has_point(cell):
			return ERR_INVALID_PARAMETER
		blocked[cell] = true

	var order: Array[StringName] = []
	var units: Dictionary[StringName, Unit] = {}
	var occupants: Dictionary[Vector2i, StringName] = {}
	for definition: GmgfStrategyUnitDefinition in definitions:
		if definition == null or definition.id.is_empty() or units.has(definition.id):
			return ERR_INVALID_PARAMETER
		var cell: Vector2i = definition.start_cell
		if (
			definition.action_points_per_turn < 0 or not region.has_point(cell)
			or blocked.has(cell) or occupants.has(cell)
		):
			return ERR_INVALID_PARAMETER
		units[definition.id] = Unit.new(definition)
		occupants[cell] = definition.id
		order.append(definition.id)

	var turns: GmgfTurnManager = GmgfTurnManager.new()
	var status: Error = turns.start(order)
	if status != OK:
		return status

	var grid: AStarGrid2D = AStarGrid2D.new()
	grid.region = region
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.update()
	for cell: Vector2i in blocked:
		grid.set_point_solid(cell)
	for cell: Vector2i in occupants:
		grid.set_point_solid(cell)

	_grid = grid
	_turns = turns
	_units = units
	_occupants = occupants
	_cost_per_step = cost_per_step
	return OK


func current_unit() -> StringName:
	return &"" if _turns == null else _turns.current_participant()


func round_number() -> int:
	return 0 if _turns == null else _turns.round_number()


func unit_cell(unit_id: StringName) -> Vector2i:
	var unit: Unit = _units.get(unit_id)
	return NO_CELL if unit == null else unit.cell


func unit_at(cell: Vector2i) -> StringName:
	return _occupants.get(cell, &"")


func action_points(unit_id: StringName) -> int:
	var unit: Unit = _units.get(unit_id)
	return -1 if unit == null else unit.action_points


func end_turn() -> Error:
	if _turns == null:
		return ERR_UNAVAILABLE
	var status: Error = _turns.end_turn()
	if status == OK:
		var next: Unit = _units[current_unit()]
		next.action_points = next.action_points_per_turn
	return status


func set_blocked(cell: Vector2i, blocked: bool) -> Error:
	if _grid == null:
		return ERR_UNAVAILABLE
	if not _grid.region.has_point(cell):
		return ERR_INVALID_PARAMETER
	if _occupants.has(cell):
		return ERR_ALREADY_IN_USE
	_grid.set_point_solid(cell, blocked)
	return OK


## Returns a complete path, including the unit's current cell, independent of turn and budget.
func find_path(unit_id: StringName, destination: Vector2i) -> Array[Vector2i]:
	var unit: Unit = _units.get(unit_id)
	if unit == null or not _grid.region.has_point(destination):
		return []
	if destination == unit.cell:
		return [unit.cell]
	if _grid.is_point_solid(destination):
		return []
	# AStarGrid2D permits a solid start cell. All other occupied cells stay solid.
	return _grid.get_id_path(unit.cell, destination)


func move(unit_id: StringName, destination: Vector2i) -> GmgfResult:
	if _grid == null:
		return GmgfResult.failure(&"kit_unavailable", "The match is not active.")
	var unit: Unit = _units.get(unit_id)
	if unit == null:
		return GmgfResult.failure(&"unknown_unit", "The unit does not belong to this match.")
	if unit_id != current_unit():
		return GmgfResult.failure(&"not_unit_turn", "The unit does not own the current turn.")
	if not _grid.region.has_point(destination):
		return GmgfResult.failure(&"out_of_bounds", "The destination is outside the match grid.")
	var path: Array[Vector2i] = find_path(unit_id, destination)
	if path.is_empty():
		return GmgfResult.failure(&"no_path", "No complete path reaches the destination.")

	var steps: int = path.size() - 1
	# Floor the affordable step count before multiplying, so the charged cost fits in an int.
	@warning_ignore("integer_division")
	var affordable_steps: int = unit.action_points / _cost_per_step
	if steps > affordable_steps:
		return GmgfResult.failure(&"insufficient_action_points", "The path exceeds the unit's action points.")

	var cost: int = steps * _cost_per_step
	if steps > 0:
		_grid.set_point_solid(unit.cell, false)
		_occupants.erase(unit.cell)
		_grid.set_point_solid(destination, true)
		_occupants[destination] = unit_id
		unit.cell = destination
		unit.action_points -= cost
	return GmgfResult.success({"path": path, "cost": cost, "remaining_action_points": unit.action_points})


func dispose() -> void:
	if _turns != null:
		_turns.dispose()
		_turns = null
	_grid = null
	_units.clear()
	_occupants.clear()
	_cost_per_step = 0
	_disposed = true


static func _valid_region(region: Rect2i) -> bool:
	var width: int = region.size.x
	var height: int = region.size.y
	# Validate the exclusive upper bounds with 64-bit arithmetic before using Rect2i.
	return (
		width > 0 and height > 0 and width * height <= MAX_GRID_CELLS
		and int(region.position.x) + width <= NO_CELL.x
		and int(region.position.y) + height <= NO_CELL.y
	)
