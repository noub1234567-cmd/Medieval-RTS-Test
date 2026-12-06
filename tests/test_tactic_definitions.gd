extends SceneTree

const Definitions = preload("res://scripts/tactic_definitions.gd")

const APPROVED_UNIT_IDS := [
	"spearman",
	"heavy_infantry",
	"large_shield_bearer",
	"archer",
	"crossbowman",
	"light_cavalry",
	"heavy_cavalry",
	"battering_ram",
	"catapult",
	"light_infantry"
]

const APPROVED_GENERAL_IDS := [
	"ironclad_vanguard",
	"storm_marshal",
	"shadow_archer",
	"siege_architect",
	"phalanx_warden",
	"fox_of_war",
	"grand_strategist",
	"citadel_defender"
]


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var tactics := Definitions.get_all()
	assert(Definitions.get_count() == 16, "Exactly 16 tactics must be registered")
	assert(tactics.size() == 16, "Registry must contain 16 definitions")

	var expected_ids := [
		"shielded_advance",
		"pincer_flank",
		"volley_focus",
		"breach_and_storm",
		"deep_raid",
		"heavy_lancers_charge",
		"unbreakable_phalanx",
		"tower_support_defense",
		"last_stand_at_the_gate",
		"citadel_last_bastion",
		"ambush_cover",
		"bait_and_flank_hammer",
		"vanguard_perimeter_hold",
		"fighting_retreat",
		"siege_escort",
		"double_front_pressure"
	]
	assert(Definitions.get_ids_in_order() == expected_ids, "Tactic order and IDs must match the revised reference")

	var used_numbers: Dictionary = {}
	for tactic_id in tactics:
		var definition: Dictionary = tactics[tactic_id]
		assert(int(definition.get("number", 0)) >= 1 and int(definition.get("number", 0)) <= 16)
		assert(not used_numbers.has(int(definition["number"])), "Tactic numbers must be unique")
		used_numbers[int(definition["number"])] = true
		assert(not str(definition.get("name", "")).is_empty())
		assert(not str(definition.get("trigger", "")).is_empty())
		assert(float(definition.get("duration", 0.0)) > 0.0)
		assert(not str(definition.get("general_id", "")).is_empty())
		assert(APPROVED_GENERAL_IDS.has(str(definition["general_id"])))
		assert(definition.get("required_groups", []).size() > 0)
		assert(definition.get("immediate_effects", []).size() > 0)
		assert(definition.get("general_bonus", []).size() > 0)

		for group in definition["required_groups"]:
			assert(group is Dictionary)
			var alternatives: Array = group.get("any_unit_ids", []) + group.get("any_role_ids", [])
			assert(not alternatives.is_empty(), "Every required group needs at least one unit or role")
			for unit_id in alternatives:
				assert(APPROVED_UNIT_IDS.has(str(unit_id)), "Unknown or unapproved unit/role ID: " + str(unit_id))

		for effect in definition["immediate_effects"]:
			assert(effect is Dictionary)
			assert(not str(effect.get("effect", "")).is_empty())
			assert(effect.has("value"))

		for effect in definition["general_bonus"]:
			assert(effect is Dictionary)
			assert(not str(effect.get("effect", "")).is_empty())
			assert(effect.has("value"))
			assert(bool(effect.get("permanent", false)))

	# Shielded Advance starts with two large shield bearers and two ranged units.
	var shielded := Definitions.get_definition("shielded_advance")
	assert(int(shielded["required_groups"][0].get("minimum_total", 1)) == 2)
	assert(int(shielded["required_groups"][1].get("minimum_total", 1)) == 2)

	# Pincer Flank requires two center infantry and two cavalry on each wing.
	var pincer := Definitions.get_definition("pincer_flank")
	assert(pincer["required_groups"].size() == 3)
	assert(pincer["required_groups"][0]["any_role_ids"] == ["light_infantry", "heavy_infantry", "spearman"])
	assert(int(pincer["required_groups"][0]["minimum_total"]) == 2)
	assert(int(pincer["required_groups"][1]["minimum_total"]) == 2)
	assert(int(pincer["required_groups"][2]["minimum_total"]) == 2)
	assert(pincer["required_groups"][1]["any_role_ids"] == pincer["required_groups"][2]["any_role_ids"])
	assert(not pincer["required_groups"][0].has("large_shield_bearer"))

	# Tactic 8 uses the attacking Guard Tower, not the non-attacking Watchtower.
	var tower_defense := Definitions.get_definition("tower_support_defense")
	assert(str(tower_defense["trigger"]).contains("friendly_guard_tower_attack_range"))
	assert(not str(tower_defense["trigger"]).contains("watchtower"))

	# Light Infantry is explicitly retained in tactic 11 (Ambush Cover).
	var ambush := Definitions.get_definition("ambush_cover")
	assert(ambush["required_groups"][1]["any_unit_ids"].has("light_infantry"))

	# The four additional units remain outside the tactic requirements.
	for tactic_id in tactics:
		for group in tactics[tactic_id]["required_groups"]:
			var required_ids: Array = group.get("any_unit_ids", []) + group.get("any_role_ids", [])
			for unit_id in required_ids:
				assert(not ["medic", "siege_tower", "cavalry"].has(str(unit_id)))

	# Definitions are returned as copies so callers cannot mutate the registry.
	var copied := Definitions.get_definition("ambush_cover")
	copied["name"] = "corrupted"
	assert(Definitions.get_definition("ambush_cover")["name"] == "Ambush Cover")

	print("Tactic Definitions tests: PASS")
	quit(0)
