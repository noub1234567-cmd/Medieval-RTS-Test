extends SceneTree

func check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		push_error("FAIL: " + description)
		quit(1)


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
	check(Definitions.get_count() == 16, "Exactly 16 tactics must be registered")
	check(tactics.size() == 16, "Registry must contain 16 definitions")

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
	check(Definitions.get_ids_in_order() == expected_ids, "Tactic order and IDs must match the revised reference")

	var used_numbers: Dictionary = {}
	for tactic_id in tactics:
		var definition: Dictionary = tactics[tactic_id]
		check(int(definition.get("number", 0)) >= 1 and int(definition.get("number", 0)) <= 16, "int(definition.get(\"number\", 0)) >= 1 and int(definition.get(\"number\", 0)) <= 16")
		check(not used_numbers.has(int(definition["number"])), "Tactic numbers must be unique")
		used_numbers[int(definition["number"])] = true
		check(not str(definition.get("name", "")).is_empty(), "not str(definition.get(\"name\", \"\")).is_empty()")
		check(not str(definition.get("trigger", "")).is_empty(), "not str(definition.get(\"trigger\", \"\")).is_empty()")
		check(float(definition.get("duration", 0.0)) > 0.0, "float(definition.get(\"duration\", 0.0)) > 0.0")
		check(not str(definition.get("general_id", "")).is_empty(), "not str(definition.get(\"general_id\", \"\")).is_empty()")
		check(APPROVED_GENERAL_IDS.has(str(definition["general_id"])), "APPROVED_GENERAL_IDS.has(str(definition[\"general_id\"]))")
		check(definition.get("required_groups", []).size() > 0, "definition.get(\"required_groups\", []).size() > 0")
		check(definition.get("immediate_effects", []).size() > 0, "definition.get(\"immediate_effects\", []).size() > 0")
		check(definition.get("general_bonus", []).size() > 0, "definition.get(\"general_bonus\", []).size() > 0")

		for group in definition["required_groups"]:
			check(group is Dictionary, "group is Dictionary")
			var alternatives: Array = group.get("any_unit_ids", []) + group.get("any_role_ids", [])
			check(not alternatives.is_empty(), "Every required group needs at least one unit or role")
			for unit_id in alternatives:
				check(APPROVED_UNIT_IDS.has(str(unit_id)), "Unknown or unapproved unit/role ID: " + str(unit_id))

		for effect in definition["immediate_effects"]:
			check(effect is Dictionary, "effect is Dictionary")
			check(not str(effect.get("effect", "")).is_empty(), "not str(effect.get(\"effect\", \"\")).is_empty()")
			check(effect.has("value"), "effect.has(\"value\")")

		for effect in definition["general_bonus"]:
			check(effect is Dictionary, "effect is Dictionary")
			check(not str(effect.get("effect", "")).is_empty(), "not str(effect.get(\"effect\", \"\")).is_empty()")
			check(effect.has("value"), "effect.has(\"value\")")
			check(bool(effect.get("permanent", false)), "bool(effect.get(\"permanent\", false))")

	# Shielded Advance starts with two large shield bearers and two ranged units.
	var shielded := Definitions.get_definition("shielded_advance")
	check(int(shielded["required_groups"][0].get("minimum_total", 1)) == 2, "int(shielded[\"required_groups\"][0].get(\"minimum_total\", 1)) == 2")
	check(int(shielded["required_groups"][1].get("minimum_total", 1)) == 2, "int(shielded[\"required_groups\"][1].get(\"minimum_total\", 1)) == 2")

	# Pincer Flank requires two center infantry and two cavalry on each wing.
	var pincer := Definitions.get_definition("pincer_flank")
	check(pincer["required_groups"].size() == 3, "pincer[\"required_groups\"].size() == 3")
	check(pincer["required_groups"][0]["any_role_ids"] == ["light_infantry", "heavy_infantry", "spearman"], "pincer[\"required_groups\"][0][\"any_role_ids\"] == [\"light_infantry\", \"heavy_infantry\", \"spearman\"]")
	check(int(pincer["required_groups"][0]["minimum_total"]) == 2, "int(pincer[\"required_groups\"][0][\"minimum_total\"]) == 2")
	check(int(pincer["required_groups"][1]["minimum_total"]) == 2, "int(pincer[\"required_groups\"][1][\"minimum_total\"]) == 2")
	check(int(pincer["required_groups"][2]["minimum_total"]) == 2, "int(pincer[\"required_groups\"][2][\"minimum_total\"]) == 2")
	check(pincer["required_groups"][1]["any_role_ids"] == pincer["required_groups"][2]["any_role_ids"], "pincer[\"required_groups\"][1][\"any_role_ids\"] == pincer[\"required_groups\"][2][\"any_role_ids\"]")
	check(not pincer["required_groups"][0].has("large_shield_bearer"), "not pincer[\"required_groups\"][0].has(\"large_shield_bearer\")")

	# Tactic 8 uses the attacking Guard Tower, not the non-attacking Watchtower.
	var tower_defense := Definitions.get_definition("tower_support_defense")
	check(str(tower_defense["trigger"]).contains("friendly_guard_tower_attack_range"), "str(tower_defense[\"trigger\"]).contains(\"friendly_guard_tower_attack_range\")")
	check(not str(tower_defense["trigger"]).contains("watchtower"), "not str(tower_defense[\"trigger\"]).contains(\"watchtower\")")

	# Light Infantry is explicitly retained in tactic 11 (Ambush Cover).
	var ambush := Definitions.get_definition("ambush_cover")
	check(ambush["required_groups"][1]["any_unit_ids"].has("light_infantry"), "ambush[\"required_groups\"][1][\"any_unit_ids\"].has(\"light_infantry\")")

	# The four additional units remain outside the tactic requirements.
	for tactic_id in tactics:
		for group in tactics[tactic_id]["required_groups"]:
			var required_ids: Array = group.get("any_unit_ids", []) + group.get("any_role_ids", [])
			for unit_id in required_ids:
				check(not ["medic", "siege_tower", "cavalry"].has(str(unit_id)), "not [\"medic\", \"siege_tower\", \"cavalry\"].has(str(unit_id))")

	# Definitions are returned as copies so callers cannot mutate the registry.
	var copied := Definitions.get_definition("ambush_cover")
	copied["name"] = "corrupted"
	check(Definitions.get_definition("ambush_cover")["name"] == "Ambush Cover", "Definitions.get_definition(\"ambush_cover\")[\"name\"] == \"Ambush Cover\"")

	print("Tactic Definitions tests: PASS")
	quit(0)
