extends SceneTree

const SpearmanData = preload("res://resources/soldiers/spearman.tres")
const CrossbowmanData = preload("res://resources/soldiers/crossbowman.tres")

func _initialize() -> void:
	assert(SpearmanData != null)
	assert(CrossbowmanData != null)
	assert(SpearmanData.unit_id == "spearman")
	assert(CrossbowmanData.unit_id == "crossbowman")
	assert(SpearmanData.attack_type == "melee")
	assert(CrossbowmanData.attack_type == "ranged")
	assert(SpearmanData.role_ids.has("spearman"))
	assert(SpearmanData.role_ids.has("anti_cavalry"))
	assert(CrossbowmanData.role_ids.has("crossbowman"))
	assert(CrossbowmanData.role_ids.has("armor_piercing"))
	assert(SpearmanData.population_cost > 0)
	assert(CrossbowmanData.population_cost > 0)
	assert(SpearmanData.max_health > 0 and SpearmanData.attack_damage > 0)
	assert(CrossbowmanData.max_health > 0 and CrossbowmanData.attack_damage > 0)
	print("Soldier Expansion Batch 1 tests: PASS")
	quit(0)
