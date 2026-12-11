extends SceneTree

func check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		push_error("FAIL: " + description)
		quit(1)


const SpearmanData = preload("res://resources/soldiers/spearman.tres")
const CrossbowmanData = preload("res://resources/soldiers/crossbowman.tres")
const CavalryData = preload("res://resources/soldiers/cavalry.tres")
const HeavyInfantryData = preload("res://resources/soldiers/heavy_infantry.tres")
const LightInfantryData = preload("res://resources/soldiers/light_infantry.tres")
const UnitScript = preload("res://scripts/unit.gd")

func _initialize() -> void:
	check(SpearmanData != null, "SpearmanData != null")
	check(CrossbowmanData != null, "CrossbowmanData != null")
	check(SpearmanData.unit_id == "spearman", "SpearmanData.unit_id == \"spearman\"")
	check(CrossbowmanData.unit_id == "crossbowman", "CrossbowmanData.unit_id == \"crossbowman\"")
	check(SpearmanData.attack_type == "melee", "SpearmanData.attack_type == \"melee\"")
	check(CrossbowmanData.attack_type == "ranged", "CrossbowmanData.attack_type == \"ranged\"")
	check(SpearmanData.role_ids.has("spearman"), "SpearmanData.role_ids.has(\"spearman\")")
	check(SpearmanData.role_ids.has("anti_cavalry"), "SpearmanData.role_ids.has(\"anti_cavalry\")")
	check(CrossbowmanData.role_ids.has("crossbowman"), "CrossbowmanData.role_ids.has(\"crossbowman\")")
	check(CrossbowmanData.role_ids.has("armor_piercing"), "CrossbowmanData.role_ids.has(\"armor_piercing\")")
	check(SpearmanData.population_cost > 0, "SpearmanData.population_cost > 0")
	check(CrossbowmanData.population_cost > 0, "CrossbowmanData.population_cost > 0")
	check(SpearmanData.max_health > 0 and SpearmanData.attack_damage > 0, "SpearmanData.max_health > 0 and SpearmanData.attack_damage > 0")
	check(CrossbowmanData.max_health > 0 and CrossbowmanData.attack_damage > 0, "CrossbowmanData.max_health > 0 and CrossbowmanData.attack_damage > 0")
	check(SpearmanData.bonus_damage_vs_unit_classes.get("cavalry", 1.0) == 1.5, "SpearmanData.bonus_damage_vs_unit_classes.get(\"cavalry\", 1.0) == 1.5")
	check(CrossbowmanData.bonus_damage_vs_unit_classes.get("heavy_infantry", 1.0) == 1.25, "CrossbowmanData.bonus_damage_vs_unit_classes.get(\"heavy_infantry\", 1.0) == 1.25")
	check(CrossbowmanData.bonus_damage_vs_unit_classes.get("cavalry", 1.0) == 1.25, "CrossbowmanData.bonus_damage_vs_unit_classes.get(\"cavalry\", 1.0) == 1.25")

	var spearman = UnitScript.new()
	spearman.apply_soldier_data(SpearmanData)
	var crossbowman = UnitScript.new()
	crossbowman.apply_soldier_data(CrossbowmanData)
	var cavalry = UnitScript.new()
	cavalry.apply_soldier_data(CavalryData)
	var heavy_infantry = UnitScript.new()
	heavy_infantry.apply_soldier_data(HeavyInfantryData)
	var light_infantry = UnitScript.new()
	light_infantry.apply_soldier_data(LightInfantryData)

	check(spearman.get_damage_for_target(cavalry) == 24, "spearman.get_damage_for_target(cavalry) == 24")
	check(crossbowman.get_damage_for_target(heavy_infantry) == 25, "crossbowman.get_damage_for_target(heavy_infantry) == 25")
	check(crossbowman.get_damage_for_target(cavalry) == 25, "crossbowman.get_damage_for_target(cavalry) == 25")
	check(crossbowman.get_damage_for_target(light_infantry) == 20, "crossbowman.get_damage_for_target(light_infantry) == 20")

	spearman.free()
	crossbowman.free()
	cavalry.free()
	heavy_infantry.free()
	light_infantry.free()
	print("Soldier Expansion Batch 1 tests: PASS")
	quit(0)
