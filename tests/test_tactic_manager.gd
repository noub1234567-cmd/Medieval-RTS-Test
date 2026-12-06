extends SceneTree

const UnitScript = preload("res://scripts/unit.gd")
const TacticManagerScript = preload("res://scripts/tactic_manager.gd")
const LIGHT_INFANTRY_DATA = preload("res://resources/soldiers/light_infantry.tres")
const ARCHER_DATA = preload("res://resources/soldiers/archer.tres")


func _initialize() -> void:
	call_deferred("_run_tests")


func _make_unit(team_id: int, data: Resource) -> Variant:
	var unit = UnitScript.new()
	root.add_child(unit)
	unit.call("set_team", team_id)
	unit.call("apply_soldier_data", data)
	return unit


func _run_tests() -> void:
	var manager = TacticManagerScript.new()
	var first = _make_unit(0, LIGHT_INFANTRY_DATA)
	var second = _make_unit(0, ARCHER_DATA)
	var third = _make_unit(0, LIGHT_INFANTRY_DATA)
	var enemy = _make_unit(1, ARCHER_DATA)
	var worker: Node = UnitScript.new()
	root.add_child(worker)

	await process_frame

	var attack_bonus := {
		"attack_damage": {"mode": "additive_percent", "value": 0.20}
	}
	assert(manager.start_tactic("test_alpha", 0, [first, second], 5.0, {
		first: attack_bonus,
		second: attack_bonus
	}))
	assert(first.attack_damage == 18)
	assert(second.attack_damage == roundi(float(ARCHER_DATA.attack_damage) * 1.20))
	assert(manager.is_unit_reserved(first))
	assert(manager.get_active_tactic_for_unit(first) == "test_alpha")
	assert(manager.get_remaining_time("test_alpha", 0) == 5.0)

	# Overlapping participants are rejected, but a separate group can act concurrently.
	assert(not manager.start_tactic("test_beta", 0, [second, third], 8.0, {
		second: attack_bonus,
		third: attack_bonus
	}))
	assert(manager.start_tactic("test_beta", 0, [third], 8.0, {
		third: attack_bonus
	}))
	assert(manager.get_active_tactic_count() == 2)

	# Team-scoped tactic IDs allow separate teams to use the same tactic independently.
	assert(manager.start_tactic("test_alpha", 1, [enemy], 3.0, {
		enemy: attack_bonus
	}))
	assert(enemy.attack_damage == 18)

	# Workers, dead units, duplicate participants, and mixed teams are invalid.
	assert(not manager.start_tactic("worker_test", 0, [worker], 2.0, {
		worker: attack_bonus
	}))
	assert(not manager.start_tactic("duplicate_test", 0, [third, third], 2.0, {
		third: attack_bonus
	}))
	assert(not manager.start_tactic("mixed_team_test", 0, [first, enemy], 2.0, {
		first: attack_bonus,
		enemy: attack_bonus
	}))

	# Failed multi-unit application rolls back earlier modifiers and reservations.
	var invalid_bonus := {
		"attack_damage": {"mode": "unknown_mode", "value": 0.50}
	}
	assert(not manager.start_tactic("rollback_test", 0, [first, second], 2.0, {
		first: attack_bonus,
		second: invalid_bonus
	}))
	assert(first.attack_damage == 18)
	assert(second.attack_damage == 18)
	assert(manager.get_active_tactic_for_unit(first) == "test_alpha")

	# Expiration removes only the relevant tactic source and frees its units.
	manager.process(4.9)
	assert(manager.is_tactic_active("test_alpha", 0))
	manager.process(0.2)
	assert(not manager.is_tactic_active("test_alpha", 0))
	assert(first.attack_damage == 15)
	assert(second.attack_damage == ARCHER_DATA.attack_damage)
	assert(not manager.is_unit_reserved(first))
	assert(manager.is_tactic_active("test_beta", 0))
	assert(manager.is_tactic_active("test_alpha", 1))

	# Explicit cancellation removes modifiers and releases the full participant set.
	assert(manager.cancel_tactic("test_beta", 0))
	assert(third.attack_damage == 15)
	assert(not manager.is_unit_reserved(third))

	# A participant that dies during a tactic is released on the next manager tick.
	enemy.health = 0
	manager.process(0.1)
	assert(not manager.is_tactic_active("test_alpha", 1))
	assert(not manager.is_unit_reserved(enemy))
	assert(enemy.attack_damage == 15)

	manager.clear()
	assert(manager.get_active_tactic_count() == 0)

	print("Tactic Manager Foundation tests: PASS")
	quit(0)
