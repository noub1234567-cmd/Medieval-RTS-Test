extends SceneTree

func check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		push_error("FAIL: " + description)
		quit(1)


const ModifierManagerScript = preload("res://scripts/modifier_manager.gd")


func _initialize() -> void:
	var manager = ModifierManagerScript.new()
	manager.set_base_stats({
		"attack_damage": 20.0,
		"max_health": 100.0,
		"damage_reduction": 0.0
	})

	check(manager.add_modifier("blacksmith:barracks:attack", "blacksmith:barracks", {
		"attack_damage": {"mode": "additive_percent", "value": 0.50}
	}), "manager.add_modifier(\"blacksmith:barracks:attack\", \"blacksmith:barracks\", { \"attack_damage\": {\"mode\": \"additive_percent\", \"value\": 0.50} })")
	check(manager.add_modifier("general:iron:mastery", "general:iron", {
		"attack_damage": {"mode": "additive_percent", "value": 0.15}
	}), "manager.add_modifier(\"general:iron:mastery\", \"general:iron\", { \"attack_damage\": {\"mode\": \"additive_percent\", \"value\": 0.15} })")
	check(is_equal_approx(manager.get_final_stat("attack_damage"), 33.0), "is_equal_approx(manager.get_final_stat(\"attack_damage\"), 33.0)")

	# Replacing the same ID updates it instead of stacking a duplicate.
	check(manager.add_modifier("blacksmith:barracks:attack", "blacksmith:barracks", {
		"attack_damage": {"mode": "additive_percent", "value": 1.0}
	}), "manager.add_modifier(\"blacksmith:barracks:attack\", \"blacksmith:barracks\", { \"attack_damage\": {\"mode\": \"additive_percent\", \"value\": 1.0} })")
	check(is_equal_approx(manager.get_final_stat("attack_damage"), 43.0), "is_equal_approx(manager.get_final_stat(\"attack_damage\"), 43.0)")

	check(manager.add_modifier("blacksmith:barracks:defense", "blacksmith:barracks", {
		"damage_reduction": {"mode": "reduction", "value": 0.50}
	}), "manager.add_modifier(\"blacksmith:barracks:defense\", \"blacksmith:barracks\", { \"damage_reduction\": {\"mode\": \"reduction\", \"value\": 0.50} })")
	check(manager.add_modifier("general:iron:defense", "general:iron", {
		"damage_reduction": {"mode": "reduction", "value": 0.20}
	}), "manager.add_modifier(\"general:iron:defense\", \"general:iron\", { \"damage_reduction\": {\"mode\": \"reduction\", \"value\": 0.20} })")
	check(is_equal_approx(manager.get_final_stat("damage_reduction"), 0.60), "is_equal_approx(manager.get_final_stat(\"damage_reduction\"), 0.60)")

	# Flat, additive, and independent multiplicative modifiers.
	check(manager.add_modifier("test:health", "test", {
		"max_health": {"mode": "flat", "value": 20.0}
	}), "manager.add_modifier(\"test:health\", \"test\", { \"max_health\": {\"mode\": \"flat\", \"value\": 20.0} })")
	check(manager.add_modifier("test:health_percent", "test", {
		"max_health": {"mode": "additive_percent", "value": 0.10}
	}), "manager.add_modifier(\"test:health_percent\", \"test\", { \"max_health\": {\"mode\": \"additive_percent\", \"value\": 0.10} })")
	check(manager.add_modifier("test:health_factor", "test", {
		"max_health": {"mode": "multiplicative", "value": 1.10}
	}), "manager.add_modifier(\"test:health_factor\", \"test\", { \"max_health\": {\"mode\": \"multiplicative\", \"value\": 1.10} })")
	check(is_equal_approx(manager.get_final_stat("max_health"), 145.2), "is_equal_approx(manager.get_final_stat(\"max_health\"), 145.2)")

	# Removing one source must not remove another source's modifiers.
	check(manager.remove_modifiers_by_source("blacksmith:barracks") == 2, "manager.remove_modifiers_by_source(\"blacksmith:barracks\") == 2")
	check(is_equal_approx(manager.get_final_stat("attack_damage"), 23.0), "is_equal_approx(manager.get_final_stat(\"attack_damage\"), 23.0)")
	check(is_equal_approx(manager.get_final_stat("damage_reduction"), 0.20), "is_equal_approx(manager.get_final_stat(\"damage_reduction\"), 0.20)")

	# The base values remain unchanged by every calculation.
	check(is_equal_approx(manager.get_base_stats()["attack_damage"], 20.0), "is_equal_approx(manager.get_base_stats()[\"attack_damage\"], 20.0)")

	print("ModifierManager tests: PASS")
	quit(0)
