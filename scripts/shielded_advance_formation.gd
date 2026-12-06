class_name ShieldedAdvanceFormation
extends RefCounted

static func make_row_positions(target: Vector2, forward: Vector2, count: int, offset: float, spacing: float = 32.0) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	if count <= 0:
		return positions
	var direction := forward.normalized()
	if direction.length() < 0.1:
		direction = Vector2.RIGHT
	var lateral := Vector2(-direction.y, direction.x)
	var row_center := target - direction * offset
	for index in range(count):
		var side_offset := (float(index) - float(count - 1) / 2.0) * spacing
		positions.append(row_center + lateral * side_offset)
	return positions


static func row_has_arrived(units: Array, destinations: Dictionary, tolerance: float = 24.0) -> bool:
	if units.is_empty():
		return false
	for unit in units:
		if not is_instance_valid(unit) or unit.health <= 0:
			return false
		if unit.moving or unit.path_pending:
			return false
		if not destinations.has(unit) or unit.position.distance_to(destinations[unit]) > tolerance:
			return false
	return true


static func shield_row_is_forward(shield_units: Array, ranged_units: Array, forward: Vector2, minimum_gap: float = 20.0) -> bool:
	if shield_units.is_empty() or ranged_units.is_empty():
		return false
	var shield_center := Vector2.ZERO
	var ranged_center := Vector2.ZERO
	for unit in shield_units:
		if not is_instance_valid(unit):
			return false
		shield_center += unit.position
	for unit in ranged_units:
		if not is_instance_valid(unit):
			return false
		ranged_center += unit.position
	shield_center /= float(shield_units.size())
	ranged_center /= float(ranged_units.size())
	return (shield_center - ranged_center).dot(forward.normalized()) >= minimum_gap
