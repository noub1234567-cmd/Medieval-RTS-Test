extends SceneTree

const UnitScript = preload("res://scripts/unit.gd")
const TacticManagerScript = preload("res://scripts/tactic_manager.gd")
const LIGHT_INFANTRY_DATA = preload("res://resources/soldiers/light_infantry.tres")
const ARCHER_DATA = preload("res://resources/soldiers/archer.tres")
const SHIELD_DATA = preload("res://resources/soldiers/large_shield_bearer.tres")
const TacticDefinitionsScript = preload("res://scripts/tactic_definitions.gd")

var _failed := false


func _initialize() -> void:
	call_deferred("_run_tests")


func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		_failed = true
		push_error("FAIL: " + description)


func _make_unit(team_id: int, data: Resource = null) -> Variant:
	var unit = UnitScript.new()
	root.add_child(unit)
	unit.call("set_team", team_id)
	if data != null:
		unit.call("apply_soldier_data", data)
	return unit


func _run_tests() -> void:
	var manager = TacticManagerScript.new()
	var first = _make_unit(0, LIGHT_INFANTRY_DATA)
	var second = _make_unit(0, ARCHER_DATA)
	var third = _make_unit(0, LIGHT_INFANTRY_DATA)
	var enemy = _make_unit(1, ARCHER_DATA)
	var rollback_first = _make_unit(0, LIGHT_INFANTRY_DATA)
	var rollback_second = _make_unit(0, ARCHER_DATA)
	var worker = _make_unit(0)
	var shield = _make_unit(0, SHIELD_DATA)
	var second_shield = _make_unit(0, SHIELD_DATA)
	var composition_archer = _make_unit(0, ARCHER_DATA)
	var second_composition_archer = _make_unit(0, ARCHER_DATA)
	var incomplete_archer = _make_unit(0, ARCHER_DATA)

	await process_frame

	var attack_bonus := {
		"attack_damage": {"mode": "additive_percent", "value": 0.20}
	}
	_check(manager.start_tactic("test_alpha", 0, [first, second], 5.0, {
		first: attack_bonus,
		second: attack_bonus
	}), "start tactic with two valid units")
	_check(first.attack_damage == roundi(float(LIGHT_INFANTRY_DATA.attack_damage) * 1.20), "apply bonus to light infantry")
	_check(second.attack_damage == roundi(float(ARCHER_DATA.attack_damage) * 1.20), "apply bonus to archer using its own base damage")
	var shielded_definition = TacticDefinitionsScript.get_definition("shielded_advance")
	var shielded_archer_bonus := {
		"projectile_damage_taken_multiplier": {"mode": "multiplicative", "value": 0.35},
		"attack_cooldown": {"mode": "multiplicative", "value": 1.0 / 1.15}
	}
	_check(manager.start_tactic_with_requirements("shielded_advance", shielded_definition, 0, [shield, second_shield, composition_archer, second_composition_archer], 10.0, {
		composition_archer: shielded_archer_bonus,
		second_composition_archer: shielded_archer_bonus
	}), "activate tactic while reserving shield participants without direct stat effects")
	_check(shield.attack_damage == SHIELD_DATA.attack_damage and second_shield.attack_damage == SHIELD_DATA.attack_damage, "keep shield bearers reserved without changing their attack stats")
	_check(is_equal_approx(composition_archer.attack_cooldown, ARCHER_DATA.attack_cooldown / 1.15), "apply 15 percent faster ranged attack cadence")
	composition_archer.take_damage(100, "projectile")
	_check(composition_archer.health == ARCHER_DATA.max_health - 35, "reduce projectile damage taken by ranged participant to 35 percent")
	_check(not manager.start_tactic_with_requirements("shielded_advance_incomplete", shielded_definition, 0, [shield, second_shield, composition_archer], 10.0, {
		composition_archer: shielded_archer_bonus
	}), "reject tactic activation when required composition is incomplete")
	_check(manager.cancel_tactic("shielded_advance", 0), "clean up validated tactic after activation test")
	_check(is_equal_approx(composition_archer.attack_cooldown, ARCHER_DATA.attack_cooldown), "restore ranged attack cadence after tactic ends")
	_check(not manager.is_unit_reserved(shield) and not manager.is_unit_reserved(second_shield) and not manager.is_unit_reserved(composition_archer) and not manager.is_unit_reserved(second_composition_archer), "release all tactic participants after cleanup")

	_check(manager.is_unit_reserved(first), "reserve participating unit")
	_check(manager.get_active_tactic_for_unit(first) == "test_alpha", "report unit's active tactic")
	_check(is_equal_approx(manager.get_remaining_time("test_alpha", 0), 5.0), "report tactic duration")

	_check(not manager.start_tactic("test_beta", 0, [second, third], 8.0, {
		second: attack_bonus,
		third: attack_bonus
	}), "reject overlapping participant")
	_check(manager.start_tactic("test_beta", 0, [third], 8.0, {
		third: attack_bonus
	}), "allow separate group to run concurrently")
	_check(manager.get_active_tactic_count() == 2, "track two concurrent tactics")

	_check(manager.start_tactic("test_alpha", 1, [enemy], 8.0, {
		enemy: attack_bonus
	}), "allow same tactic for another team")

	_check(not manager.start_tactic("worker_test", 0, [worker], 2.0, {
		worker: attack_bonus
	}), "reject worker without soldier data")
	_check(not manager.start_tactic("duplicate_test", 0, [third, third], 2.0, {
		third: attack_bonus
	}), "reject duplicate participant")
	_check(not manager.start_tactic("mixed_team_test", 0, [rollback_first, enemy], 2.0, {
		rollback_first: attack_bonus,
		enemy: attack_bonus
	}), "reject mixed-team participants")

	var invalid_bonus := {
		"attack_damage": {"mode": "unknown_mode", "value": 0.50}
	}
	_check(not manager.start_tactic("rollback_test", 0, [rollback_first, rollback_second], 2.0, {
		rollback_first: attack_bonus,
		rollback_second: invalid_bonus
	}), "reject invalid modifier and roll back partial application")
	_check(rollback_first.attack_damage == LIGHT_INFANTRY_DATA.attack_damage, "rollback earlier participant's modifier")
	_check(not manager.is_unit_reserved(rollback_first), "do not reserve units after failed start")

	manager.process(4.9)
	_check(manager.is_tactic_active("test_alpha", 0), "keep tactic active before expiration")
	manager.process(0.2)
	_check(not manager.is_tactic_active("test_alpha", 0), "expire tactic after duration")
	_check(first.attack_damage == LIGHT_INFANTRY_DATA.attack_damage, "restore light infantry base damage")
	_check(second.attack_damage == ARCHER_DATA.attack_damage, "restore archer base damage")
	_check(not manager.is_unit_reserved(first), "release unit after expiration")
	_check(manager.is_tactic_active("test_beta", 0), "keep independent tactic active")
	_check(manager.is_tactic_active("test_alpha", 1), "keep other team's tactic active")

	_check(manager.cancel_tactic("test_beta", 0), "cancel tactic explicitly")
	_check(third.attack_damage == LIGHT_INFANTRY_DATA.attack_damage, "remove canceled tactic modifier")
	_check(not manager.is_unit_reserved(third), "release unit after cancellation")

	enemy.health = 0
	manager.process(0.1)
	_check(not manager.is_tactic_active("test_alpha", 1), "end tactic when its last participant dies")
	_check(not manager.is_unit_reserved(enemy), "release dead participant")
	_check(enemy.attack_damage == ARCHER_DATA.attack_damage, "remove modifier from dead participant")

	manager.clear()
	_check(manager.get_active_tactic_count() == 0, "clear all remaining tactics")

	var pincer_participant = _make_unit(0, LIGHT_INFANTRY_DATA)
	var pincer_effect_target = _make_unit(1, ARCHER_DATA)
	var vulnerability := {
		"incoming_damage_multiplier": {"mode": "multiplicative", "value": 1.15}
	}
	_check(manager.start_tactic("pincer_effect_target_test", 0, [pincer_participant], 5.0, {}, {
		pincer_effect_target: vulnerability
	}), "apply a tactic modifier to an enemy effect target")
	_check(manager.is_unit_reserved(pincer_participant) and not manager.is_unit_reserved(pincer_effect_target), "reserve participants without reserving the enemy effect target")
	pincer_effect_target.take_damage(20)
	_check(pincer_effect_target.health == ARCHER_DATA.max_health - 23, "apply 15 percent incoming damage vulnerability to the separate target")
	_check(manager.cancel_tactic("pincer_effect_target_test", 0), "cancel tactic with a separate effect target")
	pincer_effect_target.take_damage(20)
	_check(pincer_effect_target.health == ARCHER_DATA.max_health - 43, "remove the enemy vulnerability when the tactic ends")

	if _failed:
		print("Tactic Manager Foundation tests: FAIL")
		quit(1)
	else:
		print("Tactic Manager Foundation tests: PASS")
		quit(0)
