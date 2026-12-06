extends SceneTree

const Formation = preload("res://scripts/shielded_advance_formation.gd")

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
	var shield_units: Array = [{"position": Vector2(178, 184)}, {"position": Vector2(178, 216)}]
	var ranged_units: Array = [{"position": Vector2(138, 184)}, {"position": Vector2(138, 216)}]
	_check(Formation.shield_row_is_forward(shield_units, ranged_units, forward, 20.0), "recognize shields positioned ahead of ranged units")
	_check(not Formation.shield_row_is_forward(ranged_units, shield_units, forward, 20.0), "reject reversed formation order")
	if _failed:
		print("Shielded Advance Formation tests: FAIL")
		quit(1)
	else:
		print("Shielded Advance Formation tests: PASS")
		quit(0)
