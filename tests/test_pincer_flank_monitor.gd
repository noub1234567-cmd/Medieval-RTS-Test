extends SceneTree

const Monitor = preload("res://scripts/pincer_flank_monitor.gd")

class MockUnit:
	extends Node2D
	var team: int = 0
	var health: int = 100
	var facing_direction: Vector2 = Vector2.RIGHT
	var has_facing_order: bool = true

var failed := false

func _initialize() -> void:
	call_deferred("_run_tests")

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		failed = true
		push_error("FAIL: " + description)

func _make_unit(team_id: int, position_value: Vector2) -> MockUnit:
	var unit := MockUnit.new()
	unit.team = team_id
	unit.position = position_value
	root.add_child(unit)
	return unit

func _run_tests() -> void:
	var center := [_make_unit(0, Vector2(80, 0)), _make_unit(0, Vector2(90, 8))]
	var left := [_make_unit(0, Vector2(0, -90)), _make_unit(0, Vector2(0, -100))]
	var right := [_make_unit(0, Vector2(0, 90)), _make_unit(0, Vector2(0, 100))]
	var enemy := _make_unit(1, Vector2.ZERO)
	var other_enemy := _make_unit(1, Vector2(20, 20))
	var monitor = Monitor.new()
	_check(monitor.begin_formation(0, center, left, right), "accept minimum center and two-wing formation")
	var first := monitor.record_hit(center[0], enemy)
	_check(first.accepted and not first.completed, "start the four-second window after a front infantry hit")
	var saved_left_position: Vector2 = left[0].position
	left[0].position = Vector2(80, 0)
	_check(monitor.get_attack_damage_multiplier(left[0], enemy) == 1.0, "reject a cavalry strike from the enemy front")
	left[0].position = saved_left_position
	_check(monitor.get_attack_damage_multiplier(left[0], enemy) == 1.35, "prepare the first cavalry strike bonus on the same target's flank")
	_check(monitor.record_hit(left[0], other_enemy).accepted == false, "reject cavalry attacks against a different target")
	var left_first := monitor.record_hit(left[0], enemy)
	enemy.facing_direction = Vector2.UP
	var left_second := monitor.record_hit(left[1], enemy)
	var right_first := monitor.record_hit(right[0], enemy)
	var right_second := monitor.record_hit(right[1], enemy)
	_check(left_first.accepted and left_second.accepted and right_first.accepted, "accept flank or rear strikes from both wings")
	_check(right_second.completed, "complete only after at least two cavalry from each wing hit the same enemy")
	_check(right_second.effect_target == enemy and right_second.participants.size() == 5, "return actual event participants separately from the enemy effect target")

	_check(monitor.begin_formation(0, center, left, right), "restart monitor for timeout test")
	monitor.record_hit(center[0], enemy)
	monitor.process(4.01)
	_check(monitor.get_attack_damage_multiplier(left[0], enemy) == 1.0, "reject cavalry strikes after the four-second window")

	_check(not monitor.begin_formation(0, center.slice(0, 1), left, right), "reject a formation with fewer than two center infantry")
	if failed:
		print("Pincer Flank Monitor tests: FAIL")
		quit(1)
	else:
		print("Pincer Flank Monitor tests: PASS")
		quit(0)
