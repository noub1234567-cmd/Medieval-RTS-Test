extends SceneTree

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
	assert(game.general_manager.get_registered_general_ids().size() == 8)
	game.free()

	var manager = GeneralManagerScript.new()
	var definitions: Array[Resource] = []
	for path in GENERAL_PATHS:
		var data: Resource = load(path)
		assert(data != null)
		assert(data.is_valid_definition())
		assert(data.population_cost == 1)
		assert(manager.register_general(data))
		definitions.append(data)

	assert(manager.get_registered_general_ids().size() == 8)
	assert(manager.get_available_general_ids().size() == 8)
	assert(manager.get_recruited_general_ids().is_empty())
	assert(manager.get_general("storm_marshal").command_unit_ids == ["light_cavalry", "heavy_cavalry"])
	assert(manager.get_general("shadow_archer").command_unit_ids == ["archer", "crossbowman"])
	assert(manager.get_general("siege_architect").command_unit_ids == ["battering_ram", "catapult", "siege_tower"])
	assert(manager.get_general("phalanx_warden").command_unit_ids == ["spearman"])
	assert(manager.get_general("fox_of_war").command_unit_ids == ["light_infantry", "heavy_infantry", "large_shield_bearer", "spearman", "archer", "crossbowman", "light_cavalry"])

	# All eight generals can be recruited in the experimental phase.
	for data in definitions:
		assert(manager.recruit_general(data.general_id))
		assert(manager.is_recruited(data.general_id))
		assert(not manager.recruit_general(data.general_id))
	assert(manager.get_recruited_general_ids().size() == 8)
	assert(manager.get_available_general_ids().is_empty())

	# A recruited general is a distinct commander unit and consumes one population.
	var unit: Node2D = UnitScene.instantiate()
	root.add_child(unit)
	assert(unit.apply_general_data(definitions[0]))
	assert(unit.is_general)
	assert(unit.general_data == definitions[0])
	assert(unit.soldier_data != null)
	assert(unit.soldier_data.unit_id == "general")
	assert(unit.population_cost == 1)
	assert(unit.attack_damage == 0)
	assert(unit.building_damage == 0)
	assert(unit.speed == 120.0)
	assert(unit.health == 100)
	assert(unit.team_color() == Color(0.88, 0.68, 0.16))
	unit.queue_free()

	# Death is terminal for this general ID during the current match.
	assert(manager.mark_general_dead(definitions[0].general_id))
	assert(manager.get_general_state(definitions[0].general_id) == GeneralManagerScript.STATE_DEAD)
	assert(not manager.recruit_general(definitions[0].general_id))
	assert(manager.get_dead_general_ids().size() == 1)
	assert(manager.get_recruited_general_ids().size() == 7)

	print("General Recruitment tests: PASS")
	quit(0)
