extends SceneTree

const Formation = preload("res://scripts/pincer_flank_formation.gd")

class MockUnit:
	extends Node2D
	var health: int = 100
	var moving: bool = false
	var path_pending: bool = false

var failed := false

func _initialize() -> void:
	call_deferred("_run_tests")

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		failed = true
		push_error("FAIL: " + description)

func _make_units(count: int, start_x: float) -> Array:
	var units: Array = []
	for index in range(count):
		var unit = MockUnit.new()
		root.add_child(unit)
		unit.position = Vector2(start_x + float(index) * 5.0, float(index) * 3.0)
		units.append(unit)
	return units

func _same_units(first: Array, second: Array) -> bool:
	if first.size() != second.size():
		return false
	for index in range(first.size()):
		if first[index] != second[index]:
			return false
	return true

func _reversed(source: Array) -> Array:
	var result: Array = source.duplicate()
	result.reverse()
	return result

func _run_tests() -> void:
	var infantry := _make_units(3, 0.0)
	var cavalry: Array = []
	for index in range(6):
		var unit = MockUnit.new()
		root.add_child(unit)
		unit.position = Vector2(float(index % 2) * 8.0, float(index - 3) * 30.0)
		cavalry.append(unit)
	var anchor := Vector2(500, 400)
	var forward := Vector2.RIGHT
	var wings := Formation.split_cavalry_wings(cavalry, anchor, forward)
	_check(not wings.is_empty(), "split a cavalry pool into two valid wings")
	var reordered: Array = [cavalry[5], cavalry[1], cavalry[4], cavalry[0], cavalry[3], cavalry[2]]
	var reordered_wings := Formation.split_cavalry_wings(reordered, anchor, forward)
	_check(_same_units(wings.left, reordered_wings.left) and _same_units(wings.right, reordered_wings.right), "keep wing membership unchanged when selection order changes")
	_check(wings.left.size() == 3 and wings.right.size() == 3, "balance odd/even cavalry pools across both wings")
	var left: Array = wings.left
	var right: Array = wings.right
	var layout := Formation.build_layout(infantry, left, right, anchor, forward)
	var reordered_layout := Formation.build_layout(_reversed(infantry), _reversed(left), _reversed(right), anchor, forward)
	_check(not layout.is_empty(), "build a Pincer Flank layout with minimum groups")
	var positions: Dictionary = layout.get("positions", {})
	_check(positions.size() == 9, "assign a unique destination to every selected participant")
	_check(Formation.slots_are_separated(layout), "keep center and wing slots from overlapping")
	_check(positions == reordered_layout.get("positions", {}), "preserve exact destination slots when input arrays are reordered")
	var lateral := Vector2(-forward.y, forward.x)
	var wing_map: Dictionary = layout.get("wing_by_unit", {})
	var left_correct := true
	var right_correct := true
	for unit in left:
		left_correct = left_correct and wing_map.get(unit, "") == "left" and (positions[unit] - anchor).dot(lateral) < 0.0
	for unit in right:
		right_correct = right_correct and wing_map.get(unit, "") == "right" and (positions[unit] - anchor).dot(lateral) > 0.0
	_check(left_correct and right_correct, "place cavalry on their assigned left and right flanks")
	_check(Formation.split_cavalry_wings(cavalry.slice(0, 3), anchor, forward).is_empty(), "reject fewer than four cavalry")
	_check(Formation.build_layout(infantry.slice(0, 1), left, right, anchor, forward).is_empty(), "reject fewer than two center infantry")
	_check(Formation.build_layout(infantry, left.slice(0, 1), right, anchor, forward).is_empty(), "reject fewer than two cavalry on the left wing")
	_check(Formation.build_layout(infantry, left, right.slice(0, 1), anchor, forward).is_empty(), "reject fewer than two cavalry on the right wing")
	var destinations: Dictionary = {}
	for unit in positions:
		unit.position = positions[unit]
		destinations[unit] = positions[unit]
	var all_units: Array = infantry + left + right
	_check(Formation.all_units_arrived(all_units, destinations), "recognize a fully assembled formation")
	left[0].moving = true
	_check(not Formation.all_units_arrived(all_units, destinations), "reject a formation while one cavalry unit is moving")
	if failed:
		print("Pincer Flank Formation tests: FAIL")
		quit(1)
	else:
		print("Pincer Flank Formation tests: PASS")
		quit(0)
