extends SceneTree

# Phase 14: general <-> tactic leadership tests.
#
# Covers the three claims the feature makes:
#  1. LINK: every general .tres agrees with the authoritative TacticDefinitions
#     registry in both directions (8 generals x 2 tactics = 16 tactics).
#  2. LEAD: a linked tactic started while its owning general is recruited AND
#     alive is recorded as led; without the general it stays unled; leadership
#     drops when the tactic ends or the general falls.
#  3. BONUS: every mechanically-carried general_bonus effect applies through
#     the tested modifier system or the exact attack/defense/window hook, and
#     the two deferred effects are recognized (not silently faked).

const UnitScript = preload("res://scripts/unit.gd")
const BuildingScript = preload("res://scripts/building.gd")
const TacticManagerScript = preload("res://scripts/tactic_manager.gd")
const LeadershipScript = preload("res://scripts/general_leadership.gd")
const TacticDefinitionsScript = preload("res://scripts/tactic_definitions.gd")
const GeneralManagerScript = preload("res://scripts/general_manager.gd")

const LIGHT_INFANTRY_DATA = preload("res://resources/soldiers/light_infantry.tres")
const ARCHER_DATA = preload("res://resources/soldiers/archer.tres")
const CROSSBOW_DATA = preload("res://resources/soldiers/crossbowman.tres")
const SHIELD_DATA = preload("res://resources/soldiers/large_shield_bearer.tres")
const SPEARMAN_DATA = preload("res://resources/soldiers/spearman.tres")
const HEAVY_INFANTRY_DATA = preload("res://resources/soldiers/heavy_infantry.tres")
const HEAVY_CAVALRY_DATA = preload("res://resources/soldiers/heavy_cavalry.tres")
const LIGHT_CAVALRY_DATA = preload("res://resources/soldiers/light_cavalry.tres")
const BATTERING_RAM_DATA = preload("res://resources/soldiers/battering_ram.tres")
const CATAPULT_DATA = preload("res://resources/soldiers/catapult.tres")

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

var _failed := false
var _units: Array = []
var _buildings: Array = []
var _manager: Variant = null
var _tactics: Variant = null
var _activations: Array = []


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
        _units.append(unit)
        return unit


func _make_general(team_id: int, definition: Resource) -> Variant:
        var general = UnitScript.new()
        root.add_child(general)
        general.call("set_team", team_id)
        general.call("apply_general_data", definition)
        _units.append(general)
        return general


func _make_building(building_type: String, position: Vector2, attack_range: float) -> Variant:
        var building = BuildingScript.new()
        root.add_child(building)
        building.building_type = building_type
        building.team = 0
        building.is_complete = true
        building.health = 500
        building.attack_range = attack_range
        building.position = position
        _buildings.append(building)
        return building


func _reset_world() -> void:
        for unit in _units:
                if is_instance_valid(unit):
                        unit.queue_free()
        _units.clear()
        for building in _buildings:
                if is_instance_valid(building):
                        building.queue_free()
        _buildings.clear()
        _manager = GeneralManagerScript.new()
        for path in GENERAL_PATHS:
                _manager.register_general(load(path))
        _activations.clear()
        await process_frame


func _recruit(general_id: String) -> Variant:
        _manager.recruit_general(general_id)
        return _make_general(0, _manager.get_general(general_id))


func _leadership() -> Variant:
        var leadership = LeadershipScript.new()
        leadership.tactic_manager = _tactics
        leadership.units_provider = func() -> Array: return _units
        leadership.buildings_provider = func() -> Array: return _buildings
        leadership.general_unit_provider = _leadership_general
        leadership.activation_listener = _on_activation
        # Mirror game.gd's wiring: the tactic manager must notify leadership on
        # every successful start.
        _tactics.leadership_hook = leadership
        return leadership


func _leadership_general(team_id: int, general_id: String) -> Node2D:
        if team_id != 0 or not _manager.is_recruited(general_id):
                return null
        for u in _units:
                if is_instance_valid(u) and u.get("team") == team_id and int(u.get("health")) > 0 \
                                and bool(u.get("is_general")) and u.get("general_data") != null \
                                and str(u.general_data.general_id) == general_id:
                        return u
        return null


func _on_activation(general_id: String, tactic_id: String, team_id: int, general_node: Node) -> void:
        _activations.append({"general": general_id, "tactic": tactic_id, "team": team_id, "node": general_node})


func _drop_leadership(leadership: Variant, tactic_id: String) -> void:
        # End the tactic, then let the leadership poll strip its modifiers.
        _tactics.cancel_tactic(tactic_id, 0)
        leadership.process(0.016)


func _run_tests() -> void:
        # ---------------------------------------------------------------- 1. LINK
        var definitions: Array = []
        for path in GENERAL_PATHS:
                definitions.append(load(path))
        _check(LeadershipScript.validate_links(definitions).is_empty(), "validate_links(definitions) is empty for all eight .tres files")

        var all_tactics := TacticDefinitionsScript.get_ids_in_order()
        _check(all_tactics.size() == 16, "registry holds 16 tactics")
        var covered := {}
        for definition in definitions:
                var general_id := str(definition.general_id)
                var linked := LeadershipScript.tactics_for_general(general_id)
                var declared: Array = definition.tactic_ids
                _check(linked.size() == 2, "%s leads exactly 2 tactics" % general_id)
                _check(linked.size() == declared.size() \
                                and linked.all(func(t: String) -> bool: return declared.has(t)) \
                                and declared.all(func(t: String) -> bool: return linked.has(t)), "%s.tactic_ids == registry derivation (set-equal)" % general_id)
                for tactic_id in linked:
                        _check(LeadershipScript.general_for_tactic(str(tactic_id)) == general_id, "general_for_tactic(\"%s\") == \"%s\"" % [tactic_id, general_id])
                        covered[str(tactic_id)] = true
        _check(covered.size() == 16, "the 16 tactics are a perfect partition across the 8 generals")

        # Broken data must be reported, not swallowed.
        var broken := LeadershipScript.tactics_for_general("unknown_general")
        _check(broken.is_empty(), "tactics_for_general(unknown) is empty")
        var corrupted = load("res://resources/generals/ironclad_vanguard.tres").duplicate()
        corrupted.tactic_ids.assign(["shielded_advance", "creeping_outpost"])
        var problems := LeadershipScript.validate_links([corrupted])
        _check(problems.size() >= 1, "validate_links reports a drifted .tres declaration")

        # ------------------------------------------------- 2. effect translation
        var attack_speed := LeadershipScript.stat_modifiers_for_effect("attack_speed_percent", 0.10)
        _check(attack_speed["attack_cooldown"]["mode"] == "multiplicative" and is_equal_approx(float(attack_speed["attack_cooldown"]["value"]), 1.0 / 1.10), "attack_speed_percent maps to attack_cooldown multiplicative 1/1.10")
        var armor := LeadershipScript.stat_modifiers_for_effect("armor_percent", 0.20)
        _check(armor["damage_reduction"]["mode"] == "reduction" and is_equal_approx(float(armor["damage_reduction"]["value"]), 0.20), "armor_percent maps to damage_reduction reduction mode")
        var defense := LeadershipScript.stat_modifiers_for_effect("defense_percent", 0.15)
        _check(defense["damage_reduction"]["mode"] == "reduction", "defense_percent maps to damage_reduction reduction mode")
        var max_health := LeadershipScript.stat_modifiers_for_effect("max_health_percent", 0.25)
        _check(max_health["max_health"]["mode"] == "additive_percent" and is_equal_approx(float(max_health["max_health"]["value"]), 0.25), "max_health_percent maps to max_health additive_percent")
        var move_speed := LeadershipScript.stat_modifiers_for_effect("move_speed_percent", 0.12)
        _check(move_speed["movement_speed"]["mode"] == "additive_percent", "move_speed_percent maps to movement_speed additive_percent")
        var building_damage := LeadershipScript.stat_modifiers_for_effect("building_damage_percent", 0.20)
        _check(building_damage["building_damage"]["mode"] == "additive_percent", "building_damage_percent maps to building_damage additive_percent")
        var plain_reduction := LeadershipScript.stat_modifiers_for_effect("damage_reduction", 0.15)
        _check(plain_reduction["damage_reduction"]["mode"] == "reduction", "damage_reduction maps to damage_reduction reduction mode")
        _check(LeadershipScript.stat_modifiers_for_effect("critical_damage_percent", 0.10).is_empty(), "critical_damage_percent is not a unit modifier (attack-time)")
        _check(LeadershipScript.stat_modifiers_for_effect("tower_arrow_evasion_percent", 0.10).is_empty(), "tower_arrow_evasion_percent is not a unit modifier (defense-time)")
        _check(LeadershipScript.stat_modifiers_for_effect("ambush_setup_time_seconds", 2.0).is_empty(), "ambush_setup_time_seconds is not a unit modifier (window)")
        _check(LeadershipScript.is_deferred_effect("automatic_formation_cooldown_reduction_percent"), "bait cooldown reduction is recognized as deferred")
        _check(LeadershipScript.is_deferred_effect("health_regeneration_rate_percent"), "regen rate is recognized as deferred")
        _check(not LeadershipScript.deferred_reason("health_regeneration_rate_percent").is_empty(), "deferred effects carry a documented reason")
        _check(not LeadershipScript.is_deferred_effect("armor_percent"), "armor_percent is not deferred")
        await _reset_world()

        # ----------------------------------------------- 3. runtime: unled start
        _tactics = TacticManagerScript.new()
        var leadership = _leadership()
        var shield_a = _make_unit(0, SHIELD_DATA)
        var shield_b = _make_unit(0, SHIELD_DATA)
        var archer_a = _make_unit(0, ARCHER_DATA)
        var archer_b = _make_unit(0, ARCHER_DATA)
        await process_frame
        _check(_tactics.start_tactic("shielded_advance", 0, [shield_a, shield_b, archer_a, archer_b], 10.0, {}), "book shielded_advance without any recruited general")
        _check(not leadership.is_leading(0, "shielded_advance"), "tactic stays unled without its general")
        _check(shield_a.max_health == SHIELD_DATA.max_health, "no general_bonus max_health while unled")
        _check(_activations.is_empty(), "no activation events while unled")
        _drop_leadership(leadership, "shielded_advance")
        await process_frame

        # ------------------------------------------------- 4. runtime: led start
        var ironclad = _recruit("ironclad_vanguard")
        await process_frame
        _check(_tactics.start_tactic("shielded_advance", 0, [shield_a, shield_b, archer_a, archer_b], 10.0, {}), "book shielded_advance again with ironclad recruited")
        _check(leadership.is_leading(0, "shielded_advance"), "ironclad_vanguard leads shielded_advance")
        _check(leadership.leading_general_id(0, "shielded_advance") == "ironclad_vanguard", "leading_general_id reports the owner")
        _check(_activations.size() == 1 and _activations[0]["general"] == "ironclad_vanguard", "activation event fired once for ironclad_vanguard")
        _check(shield_a.max_health == roundi(float(SHIELD_DATA.max_health) * 1.15) and shield_b.max_health == roundi(float(SHIELD_DATA.max_health) * 1.15), "led shield bearers gain +15% max_health")
        _check(archer_a.max_health == ARCHER_DATA.max_health, "archers are outside the max_health scope")
        _check(int(ironclad.max_health) == 100, "the general himself is outside this scope")
        # Shield-wall-conditioned move speed: raised shields only.
        shield_a.set("shield_wall_active", true)
        leadership.process(0.016)
        _check(is_equal_approx(float(shield_a.speed), float(SHIELD_DATA.movement_speed) * 1.10), "raised shield gains the +10% move speed bonus")
        _check(is_equal_approx(float(shield_b.speed), float(SHIELD_DATA.movement_speed)), "lowered shield keeps base move speed")
        shield_a.set("shield_wall_active", false)
        leadership.process(0.016)
        _check(is_equal_approx(float(shield_a.speed), float(SHIELD_DATA.movement_speed)), "lowering the shield drops the move speed bonus")
        # Expiry strips the bonus.
        _tactics.process(10.1)
        leadership.process(0.016)
        _check(not leadership.is_leading(0, "shielded_advance"), "leadership ends with the tactic")
        _check(shield_a.max_health == SHIELD_DATA.max_health and shield_b.max_health == SHIELD_DATA.max_health, "max_health restored after the led tactic expires")
        await _reset_world()

        # ---------------------------------------- 5. runtime: general falls first
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var spear_a = _make_unit(0, SPEARMAN_DATA)
        var shield_c = _make_unit(0, SHIELD_DATA)
        await process_frame
        var phalanx_warden = _recruit("phalanx_warden")
        await process_frame
        _check(_tactics.start_tactic("unbreakable_phalanx", 0, [spear_a, shield_c], 10.0, {}), "book unbreakable_phalanx with phalanx_warden recruited")
        _check(leadership.is_leading(0, "unbreakable_phalanx"), "phalanx_warden leads unbreakable_phalanx")
        _check(is_equal_approx(float(spear_a.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.10), "led spearmen carry +10% armor as damage_reduction")
        _check(is_equal_approx(float(shield_c.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "shield bearers are outside the spearman armor scope")
        # The general falls: leadership drops immediately, the tactic itself continues.
        phalanx_warden.health = 0
        leadership.process(0.016)
        _check(_tactics.is_tactic_active("unbreakable_phalanx", 0), "the tactic itself survives the general's fall")
        _check(not leadership.is_leading(0, "unbreakable_phalanx"), "leadership ends when the general falls")
        _check(is_equal_approx(float(spear_a.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "spearman armor restored when the general falls")
        _drop_leadership(leadership, "unbreakable_phalanx")
        await _reset_world()

        # ------------------------------------- 6. runtime: live roster reconcile
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var spear_b = _make_unit(0, SPEARMAN_DATA)
        var shield_d = _make_unit(0, SHIELD_DATA)
        await process_frame
        _recruit("phalanx_warden")
        await process_frame
        _check(_tactics.start_tactic("unbreakable_phalanx", 0, [spear_b, shield_d], 10.0, {}), "book unbreakable_phalanx for the reconcile test")
        _check(is_equal_approx(float(spear_b.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.10), "first spearman carries the armor bonus")
        var spear_c = _make_unit(0, SPEARMAN_DATA)
        leadership.process(0.016)
        _check(is_equal_approx(float(spear_c.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.10), "a spearman recruited mid-leadership joins the scope")
        spear_b.health = 0
        leadership.process(0.016)
        _check(is_equal_approx(float(spear_b.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "a dead spearman leaves the scope")
        _drop_leadership(leadership, "unbreakable_phalanx")
        await _reset_world()

        # --------------------------------------------- 7. wrong team never leads
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var enemy_rider = _make_unit(1, LIGHT_CAVALRY_DATA)
        await process_frame
        _recruit("storm_marshal")
        await process_frame
        _check(_tactics.start_tactic("deep_raid", 1, [enemy_rider], 10.0, {}), "book deep_raid for team 1")
        _check(not leadership.is_leading(1, "deep_raid"), "team 1 gets no leadership while only the player recruited storm_marshal")
        _check(is_equal_approx(float(enemy_rider.speed), float(LIGHT_CAVALRY_DATA.movement_speed)), "team-1 cavalry keep base speed")
        _drop_leadership(leadership, "deep_raid")
        await _reset_world()

        # --------------------------------------------- 8. attack-time: pincer rear
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var flanker = _make_unit(0, LIGHT_INFANTRY_DATA)
        var target = _make_unit(1, ARCHER_DATA)
        var booker = _make_unit(0, LIGHT_INFANTRY_DATA)
        await process_frame
        _check(is_equal_approx(leadership.attack_damage_multiplier(flanker, target), 1.0), "no attack-time bonus while pincer_flank is unled")
        _recruit("fox_of_war")
        await process_frame
        _check(_tactics.start_tactic("pincer_flank", 0, [booker], 8.0, {}), "book pincer_flank with fox_of_war recruited")
        target.set("facing_direction", Vector2(1, 0))
        target.set("has_facing_order", true)
        flanker.position = Vector2(0, -100)
        target.position = Vector2.ZERO
        _check(is_equal_approx(leadership.attack_damage_multiplier(flanker, target), 1.12), "a side attack from the flank gains +12% while fox leads pincer_flank")
        flanker.position = Vector2(100, 0)
        _check(is_equal_approx(leadership.attack_damage_multiplier(flanker, target), 1.0), "a frontal attack gains nothing")
        target.set("has_facing_order", false)
        _check(is_equal_approx(leadership.attack_damage_multiplier(flanker, target), 1.0), "a target without a facing order exposes no flanks")
        _drop_leadership(leadership, "pincer_flank")
        await _reset_world()

        # --------------------------------- 9. attack-time: armor piercing + crits
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var snipers: Array = [_make_unit(0, ARCHER_DATA), _make_unit(0, CROSSBOW_DATA)]
        var infantry_shooter = _make_unit(0, LIGHT_INFANTRY_DATA)
        var armored_target = _make_unit(1, HEAVY_INFANTRY_DATA)
        var unarmored_target = _make_unit(1, LIGHT_INFANTRY_DATA)
        var ambush_booker = _make_unit(0, ARCHER_DATA)
        await process_frame
        _recruit("shadow_archer")
        await process_frame
        _check(_tactics.start_tactic("volley_focus", 0, [ambush_booker], 8.0, {}), "book volley_focus with shadow_archer recruited")
        _check(is_equal_approx(leadership.attack_damage_multiplier(snipers[0], armored_target), 1.15), "led archers pierce armor for +15%")
        _check(is_equal_approx(leadership.attack_damage_multiplier(snipers[1], armored_target), 1.15), "led crossbowmen pierce armor for +15%")
        _check(is_equal_approx(leadership.attack_damage_multiplier(snipers[0], unarmored_target), 1.0), "armor piercing does nothing against armor 0")
        _check(is_equal_approx(leadership.attack_damage_multiplier(infantry_shooter, armored_target), 1.0), "non-ranged attackers gain no armor piercing")
        _tactics.cancel_tactic("volley_focus", 0)
        leadership.process(0.016)
        _check(_tactics.start_tactic("ambush_cover", 0, [snipers[0]], 6.0, {}), "book ambush_cover with shadow_archer recruited")
        _check(leadership.is_leading(0, "ambush_cover"), "shadow_archer leads ambush_cover")
        _check(is_equal_approx(leadership.ambush_setup_time(0, 5.0), 3.0), "led ambush setup drops from 5s to 3s")
        _check(is_equal_approx(leadership.effect_value(0, "ambush_cover", "critical_damage_percent"), 0.10), "crit query exposes the +10% first-strike value")
        _check(is_equal_approx(leadership.ambush_setup_time(1, 5.0), 5.0), "team 1 keeps the full setup time")
        _drop_leadership(leadership, "ambush_cover")
        _check(is_equal_approx(leadership.ambush_setup_time(0, 5.0), 5.0), "setup window restored when leadership ends")
        await _reset_world()

        # ---------------------------- 10. attack-time: lancers vs unarmored + raid
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var charger = _make_unit(0, HEAVY_CAVALRY_DATA)
        var raider = _make_unit(0, LIGHT_CAVALRY_DATA)
        var raid_booker = _make_unit(0, LIGHT_CAVALRY_DATA)
        var soft_target = _make_unit(1, ARCHER_DATA)
        var hard_target = _make_unit(1, HEAVY_INFANTRY_DATA)
        await process_frame
        var storm = _recruit("storm_marshal")
        await process_frame
        _check(_tactics.start_tactic("heavy_lancers_charge", 0, [charger], 6.0, {}), "book heavy_lancers_charge with storm_marshal recruited")
        _check(is_equal_approx(leadership.attack_damage_multiplier(charger, soft_target), 1.15), "led cavalry hit unarmored archers for +15%")
        _check(is_equal_approx(leadership.attack_damage_multiplier(charger, hard_target), 1.0), "armored infantry are outside the unarmored-strike scope")
        _tactics.cancel_tactic("heavy_lancers_charge", 0)
        leadership.process(0.016)
        _check(_tactics.start_tactic("deep_raid", 0, [raider, raid_booker], 10.0, {}), "book deep_raid with storm_marshal recruited")
        _check(is_equal_approx(leadership.tower_arrow_damage_multiplier(raider), 0.90), "led cavalry evade 10% of tower arrow damage")
        _check(is_equal_approx(leadership.tower_arrow_damage_multiplier(charger), 0.90), "heavy cavalry evade too (still in the raid scope)")
        var footman = _make_unit(0, LIGHT_INFANTRY_DATA)
        _check(is_equal_approx(leadership.tower_arrow_damage_multiplier(footman), 1.0), "infantry do not evade tower arrows")
        _check(is_equal_approx(leadership.tower_arrow_damage_multiplier(soft_target), 1.0), "enemy units gain nothing from team 0's leadership")
        # Cavalry ride faster while storm leads deep raid.
        _check(is_equal_approx(float(raider.speed), float(LIGHT_CAVALRY_DATA.movement_speed) * 1.12), "led cavalry gain the +12% deep raid move speed")
        # Death removes every led bonus at once.
        storm.health = 0
        leadership.process(0.016)
        _check(not leadership.is_leading(0, "deep_raid"), "storm's fall ends deep raid leadership")
        _check(is_equal_approx(float(raider.speed), float(LIGHT_CAVALRY_DATA.movement_speed)), "cavalry speed restored")
        _check(is_equal_approx(leadership.tower_arrow_damage_multiplier(raider), 1.0), "tower evasion restored")
        _drop_leadership(leadership, "deep_raid")
        await _reset_world()

        # --------------------------------- 11. phalanx vs cavalry + double front
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var phalanx_spear = _make_unit(0, SPEARMAN_DATA)
        var front_booker = _make_unit(0, LIGHT_INFANTRY_DATA)
        var cavalry_target = _make_unit(1, HEAVY_CAVALRY_DATA)
        var infantry_target = _make_unit(1, HEAVY_INFANTRY_DATA)
        await process_frame
        var grand = _recruit("grand_strategist")
        await process_frame
        _check(_tactics.start_tactic("unbreakable_phalanx", 0, [phalanx_spear, front_booker], 10.0, {}), "book unbreakable_phalanx for the vs-cavalry test")
        # Note: phalanx_warden is NOT recruited here, so the attack bonus must be
        # silent; only the tactic's own SPEARMAN_VS_CAVALRY applies elsewhere.
        _check(is_equal_approx(leadership.attack_damage_multiplier(phalanx_spear, cavalry_target), 1.0), "no leadership vs-cavalry bonus without phalanx_warden")
        _drop_leadership(leadership, "unbreakable_phalanx")
        _recruit("phalanx_warden")
        await process_frame
        _check(_tactics.start_tactic("unbreakable_phalanx", 0, [phalanx_spear, front_booker], 10.0, {}), "book unbreakable_phalanx with phalanx_warden recruited")
        _check(is_equal_approx(leadership.attack_damage_multiplier(phalanx_spear, cavalry_target), 1.20), "led spearmen hit cavalry for +20%")
        _check(is_equal_approx(leadership.attack_damage_multiplier(phalanx_spear, infantry_target), 1.0), "led spearmen gain nothing against infantry")
        var worker = _make_unit(0)
        var front_archer = _make_unit(0, ARCHER_DATA)
        await process_frame
        var worker_speed_before := float(worker.speed)
        _check(_tactics.start_tactic("double_front_pressure", 0, [front_archer], 10.0, {}), "book double_front_pressure with grand_strategist recruited")
        _check(is_equal_approx(float(grand.speed), 132.0), "the general himself rides +10% faster under his own pressure bonus")
        _check(is_equal_approx(float(front_archer.speed), float(ARCHER_DATA.movement_speed) * 1.10), "military units gain +10% move speed")
        _check(is_equal_approx(float(front_archer.attack_cooldown), float(ARCHER_DATA.attack_cooldown) / 1.10), "military units attack 10% faster")
        _check(is_equal_approx(float(worker.speed), worker_speed_before), "workers stay outside every military scope")
        _check(is_equal_approx(float(grand.attack_cooldown), 1.0 / 1.10), "the general's attack cadence also improves")
        _drop_leadership(leadership, "double_front_pressure")
        await _reset_world()

        # --------------------------------------- 12. siege bonuses + base scopes
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var ram = _make_unit(0, BATTERING_RAM_DATA)
        var catapult = _make_unit(0, CATAPULT_DATA)
        var escort = _make_unit(0, HEAVY_INFANTRY_DATA)
        var siege_booker = _make_unit(0, CATAPULT_DATA)
        await process_frame
        _recruit("siege_architect")
        await process_frame
        _check(_tactics.start_tactic("siege_escort", 0, [ram, escort], 10.0, {}), "book siege_escort with siege_architect recruited")
        _check(ram.max_health == roundi(float(BATTERING_RAM_DATA.max_health) * 1.25), "led siege engines gain +25% max_health")
        _check(is_equal_approx(float(ram.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.25), "led siege engines carry +25% armor")
        _check(escort.max_health == HEAVY_INFANTRY_DATA.max_health, "siege max_health bonus does not leak to infantry")
        _drop_leadership(leadership, "siege_escort")
        _check(_tactics.start_tactic("breach_and_storm", 0, [siege_booker, escort], 8.0, {}), "book breach_and_storm with siege_architect recruited")
        _check(catapult.building_damage == roundi(float(CATAPULT_DATA.building_damage) * 1.20), "led siege engines gain +20% building damage")
        _check(escort.building_damage == roundi(float(HEAVY_INFANTRY_DATA.building_damage) * 1.20), "escorting heavy infantry gains +20% building damage")
        var far_infantry = _make_unit(0, HEAVY_INFANTRY_DATA)
        far_infantry.position = Vector2(4000, 4000)
        leadership.process(0.016)
        _check(far_infantry.building_damage == roundi(float(HEAVY_INFANTRY_DATA.building_damage) * 1.20), "the bonus follows ownership (unit type), not position - far escort infantry gain it too")
        _drop_leadership(leadership, "breach_and_storm")
        await _reset_world()

        # --------------------------- 13. proximity scopes: towers and the keep
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var tower = _make_building("Guard Tower", Vector2(1000, 1000), 230.0)
        var keeper = _make_building("Keep", Vector2(-1000, -1000), 350.0)
        var garrison = _make_unit(0, HEAVY_INFANTRY_DATA)
        garrison.position = Vector2(1100, 1000)
        var wanderer = _make_unit(0, ARCHER_DATA)
        wanderer.position = Vector2(2400, 1000)
        var home_guard = _make_unit(0, SPEARMAN_DATA)
        home_guard.position = Vector2(-1200, -1000)
        var tower_booker = _make_unit(0, SPEARMAN_DATA)
        tower_booker.position = Vector2(1200, 1000)
        await process_frame
        _recruit("phalanx_warden")
        await process_frame
        _check(_tactics.start_tactic("tower_support_defense", 0, [tower_booker], 10.0, {}), "book tower_support_defense with phalanx_warden recruited")
        _check(is_equal_approx(float(garrison.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.15), "units inside tower coverage gain +15% damage reduction")
        _check(is_equal_approx(float(wanderer.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "units outside tower coverage gain nothing")
        _drop_leadership(leadership, "tower_support_defense")
        _recruit("citadel_defender")
        await process_frame
        var bastion_booker = _make_unit(0, ARCHER_DATA)
        bastion_booker.position = Vector2(-1200, -1000)
        _check(_tactics.start_tactic("citadel_last_bastion", 0, [bastion_booker], 12.0, {}), "book citadel_last_bastion with citadel_defender recruited")
        _check(home_guard.attack_damage == roundi(float(SPEARMAN_DATA.attack_damage) * 1.15), "units inside the Keep perimeter hit +15% harder")
        _check(is_equal_approx(float(home_guard.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.15), "units inside the Keep perimeter defend +15%")
        _check(wanderer.attack_damage == ARCHER_DATA.attack_damage, "units outside the Keep perimeter gain no bastion bonus")
        _drop_leadership(leadership, "citadel_last_bastion")
        await _reset_world()

        # --------------------- 14. participant scopes and the deferred effects
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var holder = _make_unit(0, SHIELD_DATA)
        var holder_mate = _make_unit(0, SPEARMAN_DATA)
        await process_frame
        var ironclad_again = _recruit("ironclad_vanguard")
        await process_frame
        _check(_tactics.start_tactic("vanguard_perimeter_hold", 0, [holder, holder_mate], 10.0, {}), "book vanguard_perimeter_hold with ironclad recruited")
        _check(is_equal_approx(float(holder.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.15), "the holding battalion gains +15% damage reduction")
        _check(is_equal_approx(float(holder_mate.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.15), "every participant shares the battalion bonus")
        var outsider = _make_unit(0, ARCHER_DATA)
        leadership.process(0.016)
        _check(is_equal_approx(float(outsider.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "non-participants stay outside the battalion")
        _drop_leadership(leadership, "vanguard_perimeter_hold")
        await _reset_world()

        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var bait_infantry = _make_unit(0, LIGHT_INFANTRY_DATA)
        var bait_shield = _make_unit(0, SHIELD_DATA)
        await process_frame
        _recruit("fox_of_war")
        await process_frame
        _check(_tactics.start_tactic("bait_and_flank_hammer", 0, [bait_shield], 8.0, {}), "book bait_and_flank_hammer with fox recruited")
        _check(leadership.is_leading(0, "bait_and_flank_hammer"), "fox leads bait_and_flank_hammer")
        _check(bait_infantry.attack_damage == LIGHT_INFANTRY_DATA.attack_damage and is_equal_approx(float(bait_infantry.speed), float(LIGHT_INFANTRY_DATA.movement_speed)), "the deferred cooldown bonus applies no fake stat modifiers")
        var summary: Array = leadership.leadership_summary()
        _check(summary.size() == 1 and summary[0]["tactic_id"] == "bait_and_flank_hammer" and summary[0]["general_id"] == "fox_of_war", "leadership_summary reports the led tactic")
        _drop_leadership(leadership, "bait_and_flank_hammer")
        await _reset_world()

        # -------------------------------------------- 15. last stand + clear()
        _tactics = TacticManagerScript.new()
        leadership = _leadership()
        var gate_general = _recruit("citadel_defender")
        var gate_infantry = _make_unit(0, LIGHT_INFANTRY_DATA)
        var gate_shield = _make_unit(0, SHIELD_DATA)
        var gate_archer = _make_unit(0, ARCHER_DATA)
        await process_frame
        _check(_tactics.start_tactic("last_stand_at_the_gate", 0, [gate_shield], 10.0, {}), "book last_stand_at_the_gate with citadel_defender recruited")
        _check(is_equal_approx(float(gate_general.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.20), "the general shares his own last stand armor")
        _check(is_equal_approx(float(gate_infantry.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.20), "his infantry gain the +20% armor")
        _check(is_equal_approx(float(gate_shield.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.20), "his shield bearers gain the +20% armor")
        _check(is_equal_approx(float(gate_archer.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "archers are outside the last stand scope")
        _check(leadership.active_leadership_count() == 1, "one active leadership record")
        leadership.clear()
        _check(leadership.active_leadership_count() == 0 and not leadership.is_leading(0, "last_stand_at_the_gate"), "clear() strips every leadership record")
        _check(is_equal_approx(float(gate_infantry.modifier_manager.get_final_stat("damage_reduction", 0.0)), 0.0), "clear() removed the applied modifiers")

        if _failed:
                print("General Leadership tests: FAIL")
                quit(1)
        else:
                print("General Leadership tests: PASS")
                quit(0)
