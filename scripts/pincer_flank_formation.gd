class_name PincerFlankFormation
extends RefCounted

const DEFAULT_SLOT_SPACING := 42.0
const DEFAULT_WING_OFFSET := 112.0
const ARRIVAL_TOLERANCE := 12.0
const MIN_SLOT_DISTANCE := 24.0


static func split_cavalry_wings(all_cavalry: Array, anchor: Vector2, forward: Vector2) -> Dictionary:
	var direction := forward.normalized()
	if direction.length() < 0.1 or all_cavalry.size() < 4:
		return {}
	var lateral := Vector2(-direction.y, direction.x)
	var ordered: Array = all_cavalry.duplicate()
	ordered.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		var a_side: float = (a.position - anchor).dot(lateral)
		var b_side: float = (b.position - anchor).dot(lateral)
		if not is_equal_approx(a_side, b_side):
			return a_side < b_side
		var a_depth: float = (a.position - anchor).dot(direction)
		var b_depth: float = (b.position - anchor).dot(direction)
		if not is_equal_approx(a_depth, b_depth):
			return a_depth < b_depth
		return a.get_instance_id() < b.get_instance_id()
	)
	var left_count := int(ceil(float(ordered.size()) / 2.0))
	var right_count := ordered.size() - left_count
	if left_count < 2 or right_count < 2:
		return {}
	return {
		"left": ordered.slice(0, left_count),
		"right": ordered.slice(left_count, ordered.size())
	}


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
	var center_ordered: Array = center_infantry.duplicate()
	center_ordered.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		var a_side: float = a.position.dot(lateral)
		var b_side: float = b.position.dot(lateral)
		if not is_equal_approx(a_side, b_side):
			return a_side < b_side
		var a_depth: float = a.position.dot(direction)
		var b_depth: float = b.position.dot(direction)
		if not is_equal_approx(a_depth, b_depth):
			return a_depth < b_depth
		return a.get_instance_id() < b.get_instance_id()
	)
	for index in range(center_ordered.size()):
		var side_offset := (float(index) - float(center_ordered.size() - 1) / 2.0) * spacing
		positions[center_ordered[index]] = anchor - direction * 24.0 + lateral * side_offset
	var wing_sets := [
		{"units": left_cavalry, "side": -1, "wing": "left"},
		{"units": right_cavalry, "side": 1, "wing": "right"}
	]
	var sorted_wings: Dictionary = {}
	for wing_data in wing_sets:
		var ordered: Array = wing_data["units"].duplicate()
		ordered.sort_custom(func(a: Node2D, b: Node2D) -> bool:
			var a_depth: float = a.position.dot(direction)
			var b_depth: float = b.position.dot(direction)
			if not is_equal_approx(a_depth, b_depth):
				return a_depth < b_depth
			var a_side: float = a.position.dot(lateral)
			var b_side: float = b.position.dot(lateral)
			if not is_equal_approx(a_side, b_side):
				return a_side < b_side
			return a.get_instance_id() < b.get_instance_id()
		)
		sorted_wings[str(wing_data["wing"])] = ordered
		for index in range(ordered.size()):
			var rank := int(index / 2)
			var inner_offset := (float(index % 2) - 0.5) * spacing * 0.70
			positions[ordered[index]] = anchor - direction * (48.0 + float(rank) * spacing) + lateral * (float(wing_data["side"]) * wing_offset + inner_offset)
			wing_by_unit[ordered[index]] = str(wing_data["wing"])
	return {
		"positions": positions,
		"wing_by_unit": wing_by_unit,
		"center_infantry": center_ordered,
		"left_cavalry": sorted_wings["left"],
		"right_cavalry": sorted_wings["right"],
		"forward": direction
	}


static func positions_are_separated(positions: Dictionary, minimum_distance: float = MIN_SLOT_DISTANCE) -> bool:
	var units: Array = positions.keys()
	if units.size() < 6:
		return false
	for first_index in range(units.size()):
		for second_index in range(first_index + 1, units.size()):
			if positions[units[first_index]].distance_to(positions[units[second_index]]) < minimum_distance:
				return false
	return true


static func slots_are_separated(layout: Dictionary, minimum_distance: float = MIN_SLOT_DISTANCE) -> bool:
	return positions_are_separated(layout.get("positions", {}), minimum_distance)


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
