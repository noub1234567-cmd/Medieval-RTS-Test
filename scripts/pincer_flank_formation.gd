class_name PincerFlankFormation
extends RefCounted

const DEFAULT_SLOT_SPACING := 42.0
const DEFAULT_WING_OFFSET := 112.0
const ARRIVAL_TOLERANCE := 12.0
const MIN_SLOT_DISTANCE := 24.0


static func build_layout(
	center_infantry: Array,
	left_cavalry: Array,
	right_cavalry: Array,
	anchor: Vector2,
	forward: Vector2,
	spacing: float = DEFAULT_SLOT_SPACING,
	wing_offset: float = DEFAULT_WING_OFFSET
) -> Dictionary:
	var direction := forward.normalized()
	if direction.length() < 0.1 or center_infantry.size() < 2 or left_cavalry.size() < 2 or right_cavalry.size() < 2:
		return {}
	var lateral := Vector2(-direction.y, direction.x)
	var positions: Dictionary = {}
	var wing_by_unit: Dictionary = {}
	var center_ordered := center_infantry.duplicate()
	center_ordered.sort_custom(func(a, b): return a.position.dot(lateral) < b.position.dot(lateral))
	for index in range(center_ordered.size()):
		var side_offset := (float(index) - float(center_ordered.size() - 1) / 2.0) * spacing
		positions[center_ordered[index]] = anchor - direction * 24.0 + lateral * side_offset
	var wing_sets := [
		{"units": left_cavalry, "side": -1, "wing": "left"},
		{"units": right_cavalry, "side": 1, "wing": "right"}
	]
	for wing_data in wing_sets:
		var ordered: Array = wing_data["units"].duplicate()
		ordered.sort_custom(func(a, b): return a.position.dot(direction) < b.position.dot(direction))
		for index in range(ordered.size()):
			var rank := index / 2
			var inner_offset := (float(index % 2) - 0.5) * spacing * 0.70
			positions[ordered[index]] = anchor - direction * (48.0 + float(rank) * spacing) + lateral * (float(wing_data["side"]) * wing_offset + inner_offset)
			wing_by_unit[ordered[index]] = str(wing_data["wing"])
	return {
		"positions": positions,
		"wing_by_unit": wing_by_unit,
		"center_infantry": center_ordered,
		"left_cavalry": left_cavalry.duplicate(),
		"right_cavalry": right_cavalry.duplicate(),
		"forward": direction
	}


static func slots_are_separated(layout: Dictionary, minimum_distance: float = MIN_SLOT_DISTANCE) -> bool:
	var positions: Dictionary = layout.get("positions", {})
	var units: Array = positions.keys()
	if units.size() < 6:
		return false
	for first_index in range(units.size()):
		for second_index in range(first_index + 1, units.size()):
			if positions[units[first_index]].distance_to(positions[units[second_index]]) < minimum_distance:
				return false
	return true


static func all_units_arrived(units: Array, destinations: Dictionary, tolerance: float = ARRIVAL_TOLERANCE) -> bool:
	if units.is_empty():
		return false
	for unit in units:
		if not is_instance_valid(unit) or int(unit.get("health")) <= 0:
			return false
		if bool(unit.get("moving")) or bool(unit.get("path_pending")):
			return false
		if not destinations.has(unit) or unit.position.distance_to(destinations[unit]) > tolerance:
			return false
	return true
