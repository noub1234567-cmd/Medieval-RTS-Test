extends SceneTree

const UnitScript = preload("res://scripts/unit.gd")
const GameScript = preload("res://scripts/game.gd")

func _initialize() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	var game = GameScript.new()
	var unit = UnitScript.new()
	root.add_child(unit)
	await process_frame
	unit.apply_soldier_data(load("res://resources/soldiers/light_infantry.tres"))

	# A newly recruited Barracks unit receives the current tier through one source.
	game.blacksmith_upgrades["barracks_attack"] = 1
	game.apply_blacksmith_bonuses(unit, "barracks")
	assert(unit.attack_damage == 23)
	assert(is_equal_approx(unit.get_unit_base_stats()["attack_damage"], 15.0))
	assert(unit.modifier_manager.has_modifier("blacksmith:barracks:attack"))

	# Tier 2 replaces the tier 1 modifier: it is +100% total, not +150%.
	game.blacksmith_upgrades["barracks_attack"] = 2
	game.apply_blacksmith_bonuses(unit, "barracks")
	assert(unit.attack_damage == 30)
	assert(unit.modifier_manager.get_modifier_ids_for_source("blacksmith:barracks").size() == 1)

	# Defense tier 1 and tier 2 preserve the established 25% / 50% values.
	game.blacksmith_upgrades["barracks_defense"] = 1
	game.apply_blacksmith_bonuses(unit, "barracks")
	assert(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.25))
	unit.take_damage(40)
	assert(unit.health == 70)

	game.blacksmith_upgrades["barracks_defense"] = 2
	game.apply_blacksmith_bonuses(unit, "barracks")
	assert(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.50))
	unit.take_damage(40)
	assert(unit.health == 50)

	# Independent general defense stacks multiplicatively with Blacksmith.
	assert(unit.add_unit_modifier("general:iron:defense", "general:iron", {
		"damage_reduction": {"mode": "reduction", "value": 0.20}
	}))
	assert(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.60))
	unit.take_damage(40)
	assert(unit.health == 34)

	# Removing Blacksmith leaves the general's modifier active.
	assert(unit.remove_unit_modifiers_by_source("blacksmith:barracks") == 2)
	assert(unit.attack_damage == 15)
	assert(is_equal_approx(unit.modifier_manager.get_final_stat("damage_reduction"), 0.20))
	unit.take_damage(40)
	assert(unit.health == 2)

	# Blacksmith must not affect units without SoldierData.
	var worker = UnitScript.new()
	root.add_child(worker)
	await process_frame
	game.blacksmith_upgrades["barracks_attack"] = 2
	game.blacksmith_upgrades["barracks_defense"] = 2
	game.apply_blacksmith_bonuses(worker, "barracks")
	assert(worker.attack_damage == 15)
	assert(worker.modifier_manager.get_modifier_ids_for_source("blacksmith:barracks").is_empty())

	unit.queue_free()
	worker.queue_free()
	game.free()
	await process_frame
	print("Blacksmith Modifier Integration tests: PASS")
	quit(0)
