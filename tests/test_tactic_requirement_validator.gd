extends SceneTree

const UnitScript = preload("res://scripts/unit.gd")
const Validator = preload("res://scripts/tactic_requirement_validator.gd")
const Definitions = preload("res://scripts/tactic_definitions.gd")
const SHIELD_DATA = preload("res://resources/soldiers/large_shield_bearer.tres")
const ARCHER_DATA = preload("res://resources/soldiers/archer.tres")
const SPEARMAN_DATA = preload("res://resources/soldiers/spearman.tres")
const LIGHT_INFANTRY_DATA = preload("res://resources/soldiers/light_infantry.tres")
const HEAVY_INFANTRY_DATA = preload("res://resources/soldiers/heavy_infantry.tres")
const LIGHT_CAVALRY_DATA = preload("res://resources/soldiers/light_cavalry.tres")
const HEAVY_CAVALRY_DATA = preload("res://resources/soldiers/heavy_cavalry.tres")

var failed := false


func _initialize() -> void:
	call_deferred("_run_tests")


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failed = true
		push_error("FAIL: " + message)


func _make_unit(team_id: int, data: Resource) -> Node:
	var unit = UnitScript.new()
	root.add_child(unit)
	unit.call("set_team", team_id)
	unit.call("apply_soldier_data", data)
	return unit


func _run_tests() -> void:
	var shield = _make_unit(0, SHIELD_DATA)
	var second_shield = _make_unit(0, SHIELD_DATA)
	var archer = _make_unit(0, ARCHER_DATA)
	var second_archer = _make_unit(0, ARCHER_DATA)
	var extra_shield = _make_unit(0, SHIELD_DATA)
	var extra_archer = _make_unit(0, ARCHER_DATA)
	var spearman = _make_unit(0, SPEARMAN_DATA)
	var light_infantry = _make_unit(0, LIGHT_INFANTRY_DATA)
	var heavy_infantry = _make_unit(0, HEAVY_INFANTRY_DATA)
	var cavalry = _make_unit(0, LIGHT_CAVALRY_DATA)
	var second_light_cavalry = _make_unit(0, LIGHT_CAVALRY_DATA)
	var heavy_cavalry = _make_unit(0, HEAVY_CAVALRY_DATA)
	var second_heavy_cavalry = _make_unit(0, HEAVY_CAVALRY_DATA)
	var enemy_archer = _make_unit(1, ARCHER_DATA)
	await process_frame

	var shielded = Definitions.get_definition("shielded_advance")
	var result = Validator.validate(shielded, [shield, second_shield, archer, second_archer], 0)
	_check(result.valid and result.participants.size() == 4, "accept minimum two shields and two ranged units")
	result = Validator.validate(shielded, [shield, second_shield, extra_shield, archer, second_archer, extra_archer], 0)
	_check(result.valid and result.participants.size() == 6, "include all selected matching units after minimum composition is met")
	_check(not Validator.validate(shielded, [shield, archer, second_archer], 0).valid, "reject composition with only one shield bearer")
	_check(not Validator.validate(shielded, [shield, second_shield, archer], 0).valid, "reject composition with only one ranged unit")
	_check(not Validator.validate(shielded, [shield, second_shield, archer, enemy_archer], 0).valid, "reject enemy-team units")

	var ambush = Definitions.get_definition("ambush_cover")
	result = Validator.validate(ambush, [archer, light_infantry], 0)
	_check(result.valid, "retain Light Infantry as valid tactic 11 participant")
	_check(not Validator.validate(ambush, [archer], 0).valid, "reject incomplete tactic 11 composition")

	var phalanx = Definitions.get_definition("unbreakable_phalanx")
	_check(Validator.validate(phalanx, [spearman, shield], 0).valid, "validate spear and shield composition")

	var pincer = Definitions.get_definition("pincer_flank")
	result = Validator.validate(pincer, [light_infantry, heavy_infantry, cavalry, heavy_cavalry, second_light_cavalry, second_heavy_cavalry], 0)
	_check(result.valid and result.participants.size() == 6, "accept two center infantry and four mixed cavalry for both wings")
	_check(result.group_matches["left_cavalry_wing"].size() == 2 and result.group_matches["right_cavalry_wing"].size() == 2, "split the shared cavalry pool evenly between left and right wings")
	_check(result.group_matches["left_cavalry_wing"].has(cavalry) and result.group_matches["left_cavalry_wing"].has(heavy_cavalry) and result.group_matches["right_cavalry_wing"].has(second_light_cavalry) and result.group_matches["right_cavalry_wing"].has(second_heavy_cavalry), "allow both cavalry types to mix within each wing")
	result = Validator.validate(pincer, [light_infantry, spearman, cavalry, heavy_cavalry, second_light_cavalry, second_heavy_cavalry], 0)
	_check(result.valid and result.group_matches["infantry_center"].has(spearman), "accept Spearman as a center infantry type")
	_check(not Validator.validate(pincer, [light_infantry, cavalry, second_light_cavalry, heavy_cavalry, second_heavy_cavalry], 0).valid, "reject Pincer Flank with fewer than two center infantry")
	_check(not Validator.validate(pincer, [light_infantry, heavy_infantry, cavalry, second_light_cavalry, heavy_cavalry], 0).valid, "reject Pincer Flank with fewer than four cavalry across its two wings")
	result = Validator.validate(pincer, [light_infantry, heavy_infantry, cavalry, second_light_cavalry, heavy_cavalry, second_heavy_cavalry, shield], 0)
	_check(result.valid and result.participants.size() == 6 and not result.participants.has(shield), "ignore extra shield bearer without allowing it to fill a Pincer Flank role")
	result = Validator.validate(pincer, [light_infantry, heavy_infantry, cavalry, second_light_cavalry, heavy_cavalry, second_heavy_cavalry, enemy_archer], 0)
	_check(result.valid and result.participants.size() == 6 and not result.participants.has(enemy_archer), "exclude enemy units from Pincer Flank participants")

	var flank = Definitions.get_definition("bait_and_flank_hammer")
	_check(Validator.validate(flank, [shield, heavy_infantry, cavalry], 0).valid, "validate three distinct required groups")

	heavy_infantry.health = 0
	_check(not Validator.validate(flank, [shield, heavy_infantry, cavalry], 0).valid, "ignore dead units")

	var duplicated = Validator.validate(shielded, [shield, shield, archer, archer], 0)
	_check(not duplicated.valid, "duplicate references cannot satisfy minimum unit counts")

	if failed:
		print("Tactic Requirement Validator tests: FAIL")
		quit(1)
	else:
		print("Tactic Requirement Validator tests: PASS")
		quit(0)
