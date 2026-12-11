extends SceneTree

func check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		push_error("FAIL: " + description)
		quit(1)


const GeneralManagerScript = preload("res://scripts/general_manager.gd")
const GameScript = preload("res://scripts/game.gd")
const UnitScene = preload("res://scenes/unit.tscn")

const GENERAL_PATHS: Array[String] = [
	"res://resources/generals/ironclad_vanguard.tres",
	"res://resources/generals/storm_marshal.tres",
	"res://resources/generals/shadow_archer.tres",
	"res://resources/generals/siege_architect.tres",
	"res://resources/generals/phalanx_warden.tres",
	"res://resources/generals/fox_of_war.tres",
	"res://resources/generals/grand_strategist.tres",
	"res://resources/generals/citadel_defender.tres"
]


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var game = GameScript.new()
	game.register_general_definitions()
	check(game.general_manager.get_registered_general_ids().size() == 8, "game.general_manager.get_registered_general_ids().size() == 8")
	game.free()

	var manager = GeneralManagerScript.new()
	var definitions: Array[Resource] = []
	for path in GENERAL_PATHS:
		var data: Resource = load(path)
		check(data != null, "data != null")
		check(data.is_valid_definition(), "data.is_valid_definition()")
		check(data.population_cost == 1, "data.population_cost == 1")
		check(manager.register_general(data), "manager.register_general(data)")
		definitions.append(data)

	check(manager.get_registered_general_ids().size() == 8, "manager.get_registered_general_ids().size() == 8")
	check(manager.get_available_general_ids().size() == 8, "manager.get_available_general_ids().size() == 8")
	check(manager.get_recruited_general_ids().is_empty(), "manager.get_recruited_general_ids().is_empty()")
	check(manager.get_general("storm_marshal").command_unit_ids == ["light_cavalry", "heavy_cavalry"], "manager.get_general(\"storm_marshal\").command_unit_ids == [\"light_cavalry\", \"heavy_cavalry\"]")
	check(manager.get_general("shadow_archer").command_unit_ids == ["archer", "crossbowman"], "manager.get_general(\"shadow_archer\").command_unit_ids == [\"archer\", \"crossbowman\"]")
	check(manager.get_general("siege_architect").command_unit_ids == ["battering_ram", "catapult", "siege_tower"], "manager.get_general(\"siege_architect\").command_unit_ids == [\"battering_ram\", \"catapult\", \"siege_tower\"]")
	check(manager.get_general("phalanx_warden").command_unit_ids == ["spearman"], "manager.get_general(\"phalanx_warden\").command_unit_ids == [\"spearman\"]")
	check(manager.get_general("fox_of_war").command_unit_ids == ["light_infantry", "heavy_infantry", "large_shield_bearer", "spearman", "archer", "crossbowman", "light_cavalry"], "manager.get_general(\"fox_of_war\").command_unit_ids == [\"light_infantry\", \"heavy_infantry\", \"large_shield_bearer\", \"spearman\", \"archer\", \"crossbowman\", \"light_cavalry\"]")

	# All eight generals can be recruited in the experimental phase.
	for data in definitions:
		check(manager.recruit_general(data.general_id), "manager.recruit_general(data.general_id)")
		check(manager.is_recruited(data.general_id), "manager.is_recruited(data.general_id)")
		check(not manager.recruit_general(data.general_id), "not manager.recruit_general(data.general_id)")
	check(manager.get_recruited_general_ids().size() == 8, "manager.get_recruited_general_ids().size() == 8")
	check(manager.get_available_general_ids().is_empty(), "manager.get_available_general_ids().is_empty()")

	# A recruited general is a distinct commander unit and consumes one population.
	var unit: Node2D = UnitScene.instantiate()
	root.add_child(unit)
	check(unit.apply_general_data(definitions[0]), "unit.apply_general_data(definitions[0])")
	check(unit.is_general, "unit.is_general")
	check(unit.general_data == definitions[0], "unit.general_data == definitions[0]")
	check(unit.soldier_data != null, "unit.soldier_data != null")
	check(unit.soldier_data.unit_id == "general", "unit.soldier_data.unit_id == \"general\"")
	check(unit.population_cost == 1, "unit.population_cost == 1")
	check(unit.attack_damage == 0, "unit.attack_damage == 0")
	check(unit.building_damage == 0, "unit.building_damage == 0")
	check(unit.speed == 120.0, "unit.speed == 120.0")
	check(unit.health == 100, "unit.health == 100")
	check(unit.team_color() == Color(0.88, 0.68, 0.16), "unit.team_color() == Color(0.88, 0.68, 0.16)")
	unit.queue_free()

	# Death is terminal for this general ID during the current match.
	check(manager.mark_general_dead(definitions[0].general_id), "manager.mark_general_dead(definitions[0].general_id)")
	check(manager.get_general_state(definitions[0].general_id) == GeneralManagerScript.STATE_DEAD, "manager.get_general_state(definitions[0].general_id) == GeneralManagerScript.STATE_DEAD")
	check(not manager.recruit_general(definitions[0].general_id), "not manager.recruit_general(definitions[0].general_id)")
	check(manager.get_dead_general_ids().size() == 1, "manager.get_dead_general_ids().size() == 1")
	check(manager.get_recruited_general_ids().size() == 7, "manager.get_recruited_general_ids().size() == 7")

	print("General Recruitment tests: PASS")
	quit(0)
