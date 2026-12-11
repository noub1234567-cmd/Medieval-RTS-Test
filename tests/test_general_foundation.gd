extends SceneTree

func check(condition: bool, description: String) -> void:
        if condition:
                print("PASS: ", description)
        else:
                push_error("FAIL: " + description)
                quit(1)


const GeneralDataScript = preload("res://scripts/general_data.gd")
const GeneralManagerScript = preload("res://scripts/general_manager.gd")


func _initialize() -> void:
        call_deferred("_run_tests")


func _run_tests() -> void:
        var manager = GeneralManagerScript.new()

        # The first real definition must preserve the source-approved specialization.
        var ironclad = load("res://resources/generals/ironclad_vanguard.tres")
        check(ironclad != null, "ironclad != null")
        check(ironclad.is_valid_definition(), "ironclad.is_valid_definition()")
        check(ironclad.general_id == "ironclad_vanguard", "ironclad.general_id == \"ironclad_vanguard\"")
        check(ironclad.command_unit_ids == ["large_shield_bearer", "heavy_infantry"], "ironclad.command_unit_ids == [\"large_shield_bearer\", \"heavy_infantry\"]")
        check(ironclad.mastery_unit_ids == ["large_shield_bearer"], "ironclad.mastery_unit_ids == [\"large_shield_bearer\"]")
        # Phase 14: the declared tactics must be the real registry links (the
        # legacy alias "creeping_outpost" was renamed to its registry ID).
        check(ironclad.tactic_ids == ["shielded_advance", "vanguard_perimeter_hold"], "ironclad.tactic_ids == [\"shielded_advance\", \"vanguard_perimeter_hold\"]")
        check(manager.register_general(ironclad), "manager.register_general(ironclad)")
        check(manager.get_general_state("ironclad_vanguard") == GeneralManagerScript.STATE_AVAILABLE, "manager.get_general_state(\"ironclad_vanguard\") == GeneralManagerScript.STATE_AVAILABLE")
        check(manager.get_recruited_general_ids().is_empty(), "manager.get_recruited_general_ids().is_empty()")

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
                check(definition != null, "definition != null")
                check(definition.is_valid_definition(), "definition.is_valid_definition()")
                check(not definition.specialization_description.strip_edges().is_empty(), "not definition.specialization_description.strip_edges().is_empty()")
                check(definition.tactic_ids.size() == 2, "definition.tactic_ids.size() == 2")
                check(not definitions_seen.has(definition.general_id), "not definitions_seen.has(definition.general_id)")
                definitions_seen[definition.general_id] = true
                if definition.general_id != "ironclad_vanguard":
                        check(manager.register_general(definition), "manager.register_general(definition)")
        check(definitions_seen.size() == 8, "definitions_seen.size() == 8")
        check(manager.get_available_general_ids().size() == 8, "manager.get_available_general_ids().size() == 8")

        # Definitions can be registered without creating or recruiting any general.
        var data = GeneralDataScript.new()
        data.general_id = "test_general"
        data.display_name = "Test General"
        data.description = "Test-only definition."
        data.command_unit_ids.assign(["light_infantry", "heavy_infantry"])
        data.mastery_unit_ids.assign(["archer"])
        data.tactic_ids.assign(["test_tactic"])
        check(data.is_valid_definition(), "data.is_valid_definition()")
        check(manager.register_general(data), "manager.register_general(data)")
        check(manager.get_general("test_general") == data, "manager.get_general(\"test_general\") == data")
        check(manager.get_general_state("test_general") == GeneralManagerScript.STATE_AVAILABLE, "manager.get_general_state(\"test_general\") == GeneralManagerScript.STATE_AVAILABLE")
        check(manager.get_available_general_ids().size() == 9, "manager.get_available_general_ids().size() == 9")
        check(manager.get_recruited_general_ids().is_empty(), "manager.get_recruited_general_ids().is_empty()")

        # Duplicate IDs and invalid definitions are rejected.
        check(not manager.register_general(data), "not manager.register_general(data)")
        var invalid_data = GeneralDataScript.new()
        invalid_data.general_id = ""
        invalid_data.display_name = "Invalid"
        check(not manager.register_general(invalid_data), "not manager.register_general(invalid_data)")
        var duplicate_unit_ids = GeneralDataScript.new()
        duplicate_unit_ids.general_id = "duplicate_units"
        duplicate_unit_ids.display_name = "Duplicate Unit IDs"
        duplicate_unit_ids.command_unit_ids.assign(["archer", "archer"])
        check(not manager.register_general(duplicate_unit_ids), "not manager.register_general(duplicate_unit_ids)")

        # Lifecycle: available -> recruited -> dead; no duplicate recruitment or revival.
        check(manager.recruit_general("test_general"), "manager.recruit_general(\"test_general\")")
        check(manager.is_recruited("test_general"), "manager.is_recruited(\"test_general\")")
        check(not manager.recruit_general("test_general"), "not manager.recruit_general(\"test_general\")")
        check(not manager.mark_general_dead("unknown_general"), "not manager.mark_general_dead(\"unknown_general\")")
        check(manager.mark_general_dead("test_general"), "manager.mark_general_dead(\"test_general\")")
        check(manager.get_general_state("test_general") == GeneralManagerScript.STATE_DEAD, "manager.get_general_state(\"test_general\") == GeneralManagerScript.STATE_DEAD")
        check(not manager.recruit_general("test_general"), "not manager.recruit_general(\"test_general\")")
        check(not manager.mark_general_dead("test_general"), "not manager.mark_general_dead(\"test_general\")")
        check(manager.get_recruited_general_ids().is_empty(), "manager.get_recruited_general_ids().is_empty()")
        check(manager.get_dead_general_ids() == ["test_general"], "manager.get_dead_general_ids() == [\"test_general\"]")

        print("General Foundation tests: PASS")
        quit(0)
