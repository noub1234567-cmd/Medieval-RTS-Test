extends SceneTree

func check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		push_error("FAIL: " + description)
		quit(1)


const UnitScript = preload("res://scripts/unit.gd")

func _initialize() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	var soldier_data = load("res://resources/soldiers/light_infantry.tres")
	check(soldier_data != null, "soldier_data != null")

	var unit = UnitScript.new()
	root.add_child(unit)
	await process_frame
	unit.apply_soldier_data(soldier_data)

	check(unit.modifier_manager != null, "unit.modifier_manager != null")
	check(unit.max_health == 100, "unit.max_health == 100")
	check(unit.health == 100, "unit.health == 100")
	check(unit.attack_damage == 15, "unit.attack_damage == 15")
	check(is_equal_approx(unit.get_unit_base_stats()["attack_damage"], 15.0), "is_equal_approx(unit.get_unit_base_stats()[\"attack_damage\"], 15.0)")

	# Reapplying the same modifier ID replaces it instead of stacking.
	check(unit.add_unit_modifier("general:iron:attack", "general:iron", {
		"attack_damage": {"mode": "additive_percent", "value": 0.50}
	}), "unit.add_unit_modifier(\"general:iron:attack\", \"general:iron\", { \"attack_damage\": {\"mode\": \"additive_percent\", \"value\": 0.50} })")
	check(unit.attack_damage == 23, "unit.attack_damage == 23")
	check(unit.add_unit_modifier("general:iron:attack", "general:iron", {
		"attack_damage": {"mode": "additive_percent", "value": 0.50}
	}), "unit.add_unit_modifier(\"general:iron:attack\", \"general:iron\", { \"attack_damage\": {\"mode\": \"additive_percent\", \"value\": 0.50} })")
	check(unit.attack_damage == 23, "unit.attack_damage == 23")

	# A second source combines independently; removing one source preserves the other.
	check(unit.add_unit_modifier("tactic:charge:attack", "tactic:charge", {
		"attack_damage": {"mode": "additive_percent", "value": 0.15}
	}), "unit.add_unit_modifier(\"tactic:charge:attack\", \"tactic:charge\", { \"attack_damage\": {\"mode\": \"additive_percent\", \"value\": 0.15} })")
	check(unit.attack_damage == 25, "unit.attack_damage == 25")
	check(unit.remove_unit_modifiers_by_source("tactic:charge") == 1, "unit.remove_unit_modifiers_by_source(\"tactic:charge\") == 1")
	check(unit.attack_damage == 23, "unit.attack_damage == 23")
	check(unit.modifier_manager.has_modifier("general:iron:attack"), "unit.modifier_manager.has_modifier(\"general:iron:attack\")")

	# Increasing max health preserves the absolute amount of damage already taken.
	unit.health = 70
	check(unit.add_unit_modifier("general:iron:health", "general:iron", {
		"max_health": {"mode": "additive_percent", "value": 0.50}
	}), "unit.add_unit_modifier(\"general:iron:health\", \"general:iron\", { \"max_health\": {\"mode\": \"additive_percent\", \"value\": 0.50} })")
	check(unit.max_health == 150, "unit.max_health == 150")
	check(unit.health == 120, "unit.health == 120")
	check(unit.remove_unit_modifier("general:iron:health"), "unit.remove_unit_modifier(\"general:iron:health\")")
	check(unit.max_health == 100, "unit.max_health == 100")
	check(unit.health == 70, "unit.health == 70")

	# Damage reduction sources combine multiplicatively and remain separate from armor.
	check(unit.add_unit_modifier("blacksmith:test:defense", "blacksmith:test", {
		"damage_reduction": {"mode": "reduction", "value": 0.50}
	}), "unit.add_unit_modifier(\"blacksmith:test:defense\", \"blacksmith:test\", { \"damage_reduction\": {\"mode\": \"reduction\", \"value\": 0.50} })")
	check(unit.add_unit_modifier("general:iron:defense", "general:iron", {
		"damage_reduction": {"mode": "reduction", "value": 0.20}
	}), "unit.add_unit_modifier(\"general:iron:defense\", \"general:iron\", { \"damage_reduction\": {\"mode\": \"reduction\", \"value\": 0.20} })")
	check(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.60), "is_equal_approx(unit.modifier_manager.get_final_stat(\"damage_reduction\"), 0.60)")
	check(unit.soldier_data.armor == 0, "unit.soldier_data.armor == 0")

	# Base stats are not mutated by applied modifiers.
	check(is_equal_approx(unit.get_unit_base_stats()["attack_damage"], 15.0), "is_equal_approx(unit.get_unit_base_stats()[\"attack_damage\"], 15.0)")
	check(unit.remove_unit_modifiers_by_source("general:iron") == 2, "unit.remove_unit_modifiers_by_source(\"general:iron\") == 2")
	check(unit.attack_damage == 15, "unit.attack_damage == 15")
	check(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.50), "is_equal_approx(unit.modifier_manager.get_final_stat(\"damage_reduction\"), 0.50)")

	# Units without SoldierData (workers and default units) retain their defaults.
	var worker = UnitScript.new()
	root.add_child(worker)
	await process_frame
	check(worker.soldier_data == null, "worker.soldier_data == null")
	check(worker.max_health == 100, "worker.max_health == 100")
	check(worker.health == 100, "worker.health == 100")
	check(worker.attack_damage == 15, "worker.attack_damage == 15")
	check(is_equal_approx(worker.speed, 120.0), "is_equal_approx(worker.speed, 120.0)")
	check(is_equal_approx(worker.get_unit_base_stats()["movement_speed"], 120.0), "is_equal_approx(worker.get_unit_base_stats()[\"movement_speed\"], 120.0)")

	print("Unit Modifier Integration tests: PASS")
	quit(0)
