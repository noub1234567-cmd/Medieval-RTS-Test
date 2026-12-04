extends SceneTree

const UnitScript = preload("res://scripts/unit.gd")

func _initialize() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	var soldier_data = load("res://resources/soldiers/light_infantry.tres")
	assert(soldier_data != null)

	var unit = UnitScript.new()
	root.add_child(unit)
	await process_frame
	unit.apply_soldier_data(soldier_data)

	assert(unit.modifier_manager != null)
	assert(unit.max_health == 100)
	assert(unit.health == 100)
	assert(unit.attack_damage == 15)
	assert(is_equal_approx(unit.get_unit_base_stats()["attack_damage"], 15.0))

	# Reapplying the same modifier ID replaces it instead of stacking.
	assert(unit.add_unit_modifier("general:iron:attack", "general:iron", {
		"attack_damage": {"mode": "additive_percent", "value": 0.50}
	}))
	assert(unit.attack_damage == 23)
	assert(unit.add_unit_modifier("general:iron:attack", "general:iron", {
		"attack_damage": {"mode": "additive_percent", "value": 0.50}
	}))
	assert(unit.attack_damage == 23)

	# A second source combines independently; removing one source preserves the other.
	assert(unit.add_unit_modifier("tactic:charge:attack", "tactic:charge", {
		"attack_damage": {"mode": "additive_percent", "value": 0.15}
	}))
	assert(unit.attack_damage == 25)
	assert(unit.remove_unit_modifiers_by_source("tactic:charge") == 1)
	assert(unit.attack_damage == 23)
	assert(unit.modifier_manager.has_modifier("general:iron:attack"))

	# Increasing max health preserves the absolute amount of damage already taken.
	unit.health = 70
	assert(unit.add_unit_modifier("general:iron:health", "general:iron", {
		"max_health": {"mode": "additive_percent", "value": 0.50}
	}))
	assert(unit.max_health == 150)
	assert(unit.health == 120)
	assert(unit.remove_unit_modifier("general:iron:health"))
	assert(unit.max_health == 100)
	assert(unit.health == 70)

	# Damage reduction sources combine multiplicatively and remain separate from armor.
	assert(unit.add_unit_modifier("blacksmith:test:defense", "blacksmith:test", {
		"damage_reduction": {"mode": "reduction", "value": 0.50}
	}))
	assert(unit.add_unit_modifier("general:iron:defense", "general:iron", {
		"damage_reduction": {"mode": "reduction", "value": 0.20}
	}))
	assert(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.60))
	assert(unit.soldier_data.armor == 0)

	# Base stats are not mutated by applied modifiers.
	assert(is_equal_approx(unit.get_unit_base_stats()["attack_damage"], 15.0))
	assert(unit.remove_unit_modifiers_by_source("general:iron") == 2)
	assert(unit.attack_damage == 15)
	assert(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.50))

	# Units without SoldierData (workers and default units) retain their defaults.
	var worker = UnitScript.new()
	root.add_child(worker)
	await process_frame
	assert(worker.soldier_data == null)
	assert(worker.max_health == 100)
	assert(worker.health == 100)
	assert(worker.attack_damage == 15)
	assert(is_equal_approx(worker.speed, 120.0))
	assert(is_equal_approx(worker.get_unit_base_stats()["movement_speed"], 120.0))

	print("Unit Modifier Integration tests: PASS")
	quit(0)
