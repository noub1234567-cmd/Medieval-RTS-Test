extends SceneTree

const Formation = preload("res://scripts/shielded_advance_formation.gd")
class MockUnit:
	extends Node2D
	var health: int = 100
	var moving: bool = false
	var path_pending: bool = false
	var formation_group_id: int = -1
	func is_same_formation_unit(other: Node) -> bool:
		return is_instance_valid(other) and formation_group_id >= 0 and int(other.get("formation_group_id")) == formation_group_id

var _failed := false

func _initialize() -> void:
	call_deferred("_run_tests")

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		_failed = true
		push_error("FAIL: " + description)

func _run_tests() -> void:
	var forward := Vector2.RIGHT
	var shields := Formation.make_row_positions(Vector2(200, 200), forward, 2, 22.0)
	var archers := Formation.make_row_positions(Vector2(200, 200), forward, 2, 62.0)
	_check(shields.size() == 2 and archers.size() == 2, "create two front shield slots and two rear ranged slots")
	_check(shields[0].x > archers[0].x and shields[1].x > archers[1].x, "place shield row ahead of ranged row")
	_check(is_equal_approx(shields[0].y, -shields[1].y + 400.0), "center both rows around the advance axis")
	var shield_a = MockUnit.new()
	var shield_b = MockUnit.new()
	var ranged_a = MockUnit.new()
	var ranged_b = MockUnit.new()
	root.add_child(shield_a)
	root.add_child(shield_b)
	root.add_child(ranged_a)
	root.add_child(ranged_b)
	shield_a.position = Vector2(178, 184)
	shield_b.position = Vector2(178, 216)
	ranged_a.position = Vector2(138, 184)
	ranged_b.position = Vector2(138, 216)
	var shield_units: Array = [shield_a, shield_b]
	var ranged_units: Array = [ranged_a, ranged_b]
	var destinations: Dictionary = {
		shield_a: shield_a.position,
		shield_b: shield_b.position,
		ranged_a: ranged_a.position,
		ranged_b: ranged_b.position
	}
	_check(Formation.row_has_arrived(shield_units, destinations) and Formation.row_has_arrived(ranged_units, destinations), "recognize both rows after all units arrive")
	shield_a.moving = true
	_check(not Formation.row_has_arrived(shield_units, destinations), "reject a row while a participant is still moving")
	shield_a.moving = false
	_check(Formation.row_is_organized(shield_units,destinations,forward), "validate a straight, evenly spaced shield rank")
	_check(Formation.row_is_organized(ranged_units,destinations,forward), "validate a straight, evenly spaced ranged rank")
	_check(Formation.shield_row_is_forward(shield_units, ranged_units, forward, 20.0), "recognize shields positioned ahead of ranged units")
	_check(not Formation.shield_row_is_forward(ranged_units, shield_units, forward, 20.0), "reject reversed formation order")
	var unordered_units:Array=Formation.sort_units_for_row([shield_b,shield_a],forward)
	_check(unordered_units[0]==shield_a and unordered_units[1]==shield_b, "sort soldiers into stable lateral slot order")
	# M7: spacing tolerance widened 12 -> 20px so normal body-separation drift
	# no longer kills the tactic in crowded fields; genuine scatter (>=24px)
	# is still rejected.
	shield_b.position.y+=24.0
	_check(not Formation.row_is_organized(shield_units,destinations,forward), "reject a scattered shield rank")
	shield_b.position.y-=24.0
	shield_a.formation_group_id=7
	shield_b.formation_group_id=7
	ranged_a.formation_group_id=8
	_check(shield_a.is_same_formation_unit(shield_b), "identify members of the same formation")
	_check(not shield_a.is_same_formation_unit(ranged_a), "keep different formations independent")
	shield_a.queue_free()
	shield_b.queue_free()
	ranged_a.queue_free()
	ranged_b.queue_free()
	if _failed:
		print("Shielded Advance Formation tests: FAIL")
		quit(1)
	else:
		print("Shielded Advance Formation tests: PASS")
		quit(0)
