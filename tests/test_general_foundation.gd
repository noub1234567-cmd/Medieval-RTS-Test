extends SceneTree

const GeneralDataScript = preload("res://scripts/general_data.gd")
const GeneralManagerScript = preload("res://scripts/general_manager.gd")


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var manager = GeneralManagerScript.new()

	# The first real definition must preserve the source-approved specialization.
	var ironclad = load("res://resources/generals/ironclad_vanguard.tres")
	assert(ironclad != null)
	assert(ironclad.is_valid_definition())
	assert(ironclad.general_id == "ironclad_vanguard")
	assert(ironclad.command_unit_ids == ["large_shield_bearer", "heavy_infantry"])
	assert(ironclad.mastery_unit_ids == ["large_shield_bearer"])
	assert(ironclad.tactic_ids == ["shielded_advance", "creeping_outpost"])
	assert(manager.register_general(ironclad))
	assert(manager.get_general_state("ironclad_vanguard") == GeneralManagerScript.STATE_AVAILABLE)
	assert(manager.get_recruited_general_ids().is_empty())

	# All eight source-defined generals must load as data-only definitions.
	var general_paths: Array[String] = [
		"res://resources/generals/ironclad_vanguard.tres",
		"res://resources/generals/storm_marshal.tres",
		"res://resources/generals/shadow_archer.tres",
		"res://resources/generals/siege_architect.tres",
		"res://resources/generals/phalanx_warden.tres",
		"res://resources/generals/fox_of_war.tres",
		"res://resources/generals/grand_strategist.tres",
		"res://resources/generals/citadel_defender.tres"
	]
	var definitions_seen: Dictionary = {}
	for path in general_paths:
		var definition = load(path)
		assert(definition != null)
		assert(definition.is_valid_definition())
		assert(not definition.specialization_description.strip_edges().is_empty())
		assert(definition.tactic_ids.size() == 2)
		assert(not definitions_seen.has(definition.general_id))
		definitions_seen[definition.general_id] = true
		if definition.general_id != "ironclad_vanguard":
			assert(manager.register_general(definition))
	assert(definitions_seen.size() == 8)
	assert(manager.get_available_general_ids().size() == 8)

	# Definitions can be registered without creating or recruiting any general.
	var data = GeneralDataScript.new()
	data.general_id = "test_general"
	data.display_name = "Test General"
	data.description = "Test-only definition."
	data.command_unit_ids.assign(["light_infantry", "heavy_infantry"])
	data.mastery_unit_ids.assign(["archer"])
	data.tactic_ids.assign(["test_tactic"])
	assert(data.is_valid_definition())
	assert(manager.register_general(data))
	assert(manager.get_general("test_general") == data)
	assert(manager.get_general_state("test_general") == GeneralManagerScript.STATE_AVAILABLE)
	assert(manager.get_available_general_ids().size() == 9)
	assert(manager.get_recruited_general_ids().is_empty())

	# Duplicate IDs and invalid definitions are rejected.
	assert(not manager.register_general(data))
	var invalid_data = GeneralDataScript.new()
	invalid_data.general_id = ""
	invalid_data.display_name = "Invalid"
	assert(not manager.register_general(invalid_data))
	var duplicate_unit_ids = GeneralDataScript.new()
	duplicate_unit_ids.general_id = "duplicate_units"
	duplicate_unit_ids.display_name = "Duplicate Unit IDs"
	duplicate_unit_ids.command_unit_ids.assign(["archer", "archer"])
	assert(not manager.register_general(duplicate_unit_ids))

	# Lifecycle: available -> recruited -> dead; no duplicate recruitment or revival.
	assert(manager.recruit_general("test_general"))
	assert(manager.is_recruited("test_general"))
	assert(not manager.recruit_general("test_general"))
	assert(not manager.mark_general_dead("unknown_general"))
	assert(manager.mark_general_dead("test_general"))
	assert(manager.get_general_state("test_general") == GeneralManagerScript.STATE_DEAD)
	assert(not manager.recruit_general("test_general"))
	assert(not manager.mark_general_dead("test_general"))
	assert(manager.get_recruited_general_ids().is_empty())
	assert(manager.get_dead_general_ids() == ["test_general"])

	print("General Foundation tests: PASS")
	quit(0)
