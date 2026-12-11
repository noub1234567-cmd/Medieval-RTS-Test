extends RefCounted

# Order-driven tactics for the enemy AI (team 1): Unbreakable Phalanx, Fighting Retreat,
# Volley Focus and Shielded Advance. The player triggers these with buttons; the AI
# decides on its own and then uses the exact same tactic definitions and modifiers.

const PhalanxScript := preload("res://scripts/unbreakable_phalanx.gd")
const FightingRetreatScript := preload("res://scripts/fighting_retreat.gd")
const VolleyFocusFormationScript := preload("res://scripts/volley_focus_formation.gd")
const ShieldedAdvanceFormationScript := preload("res://scripts/shielded_advance_formation.gd")
const TacticDefinitionsScript := preload("res://scripts/tactic_definitions.gd")
const ProjectileScript := preload("res://scripts/projectile.gd")
const PincerFlankFormationScript := preload("res://scripts/pincer_flank_formation.gd")
const PincerFlankMonitorScript := preload("res://scripts/pincer_flank_monitor.gd")
const BaitFlankScript := preload("res://scripts/bait_flank_hammer.gd")
const VanguardHoldScript := preload("res://scripts/vanguard_perimeter_hold.gd")
const SiegeEscortScript := preload("res://scripts/siege_escort.gd")
const TacticRequirementValidatorScript := preload("res://scripts/tactic_requirement_validator.gd")

const TEAM := 1
const FOE := 0
const DECISION_INTERVAL := 0.5
const PHALANX_WARNING_RADIUS := 420.0
const PHALANX_GROUP_RADIUS := 300.0
const RETREAT_GROUP_RADIUS := 360.0
const VOLLEY_MIN_RANGE := 300.0
const VOLLEY_MAX_RANGE := 950.0
# Volley Focus sustains fire: after the first synchronized volley the formation
# keeps shooting every enemy within weapon range until the range is clear. It
# dissolves early only when fewer than 6 soldiers remain (the formation
# minimum). The idle window releases the formation once nothing is shootable,
# and the hard cap is a safety net against pathological immortal targets.
const VOLLEY_SUSTAIN_IDLE_SECONDS := 4.0
const VOLLEY_SUSTAIN_MAX_SECONDS := 90.0
const VOLLEY_SUSTAIN_EFFECT_REFRESH := 7.0
const ADVANCE_STAGING_DISTANCE := 320.0
const ADVANCE_TIMEOUT := 30.0
# Lateral distance of the cavalry wings from the target.
const WING_OFFSET := 150.0

var decision_timer := 0.0
var clock := 0.0
const GROUP_STALL_SECONDS := 8.0
const GROUP_STALL_DISTANCE := 6.0
var group_stall_pos := {}
var group_stall_time := {}
var cooldown_until := {}
var phalanx_units: Array = []
var retreat_shields: Array = []
var retreat_archers: Array = []
var saved_targets := {}
var volley: Dictionary = {}
var advance: Dictionary = {}
var pincer: Dictionary = {}
var pincer_monitor = PincerFlankMonitorScript.new()
var bait: Dictionary = {}
var vanguard: Dictionary = {}
var escort: Dictionary = {}
var wave_counter := 0


func process(game: Node, delta: float) -> void:
        clock += delta
        _process_volley(game, delta)
        _process_advance(game, delta)
        _process_pincer(game, delta)
        _process_bait(game, delta)
        _process_vanguard(game, delta)
        _process_escort(game, delta)
        _release_stalled_orders(delta)
        _release_finished(game)
        decision_timer -= delta
        if decision_timer > 0.0:
                return
        decision_timer = DECISION_INTERVAL
        _phalanx_step(game)
        _retreat_step(game)
        _volley_step(game)
        _pincer_step(game)
        _bait_step(game)


# A blocked formation is a failed formation: when a long-running order keeps units
# 'moving' with no target, no task and no progress for a while, release them before
# the sanity monitor would flag them as stuck. Actively fighting groups (units with
# a target or standing still on purpose) are never touched.
func _release_stalled_orders(delta: float) -> void:
        if not volley.is_empty() and _stall_check("volley", volley.get("participants", []), delta):
                _finish_volley(true)
        if not advance.is_empty() and _stall_check("advance", advance.get("participants", []), delta):
                _finish_advance(true)
        if not pincer.is_empty() and _stall_check("pincer", pincer.get("participants", []), delta):
                _end_pincer(true)
        if not bait.is_empty() and _stall_check("bait", bait.get("bait", []) + bait.get("hammer", []), delta):
                _finish_bait(false)
        if not vanguard.is_empty() and str(vanguard.get("phase", "")) == "gathering" \
                                and _stall_check("vanguard", vanguard.get("units", []), delta):
                _finish_vanguard()
        if not escort.is_empty() and _stall_check("escort", escort.get("escorts", []), delta):
                _finish_escort()


func _stall_check(key: String, units: Array, delta: float) -> bool:
        var stuck: Array = []
        for unit in units:
                if not _alive(unit):
                        continue
                if bool(unit.get("moving")) and not bool(unit.get("path_pending")) and unit.get("target") == null \
                                        and unit.get("harvest_target_node") == null and unit.get("build_target_site") == null:
                        stuck.append(unit)
        if stuck.is_empty():
                group_stall_pos.erase(key)
                group_stall_time.erase(key)
                return false
        var centroid := Vector2.ZERO
        for unit in stuck:
                centroid += unit.position
        centroid /= float(stuck.size())
        var last: Variant = group_stall_pos.get(key)
        if last == null or (last as Vector2).distance_to(centroid) > GROUP_STALL_DISTANCE:
                group_stall_pos[key] = centroid
                group_stall_time[key] = 0.0
                return false
        var stalled: float = float(group_stall_time.get(key, 0.0)) + delta
        group_stall_time[key] = stalled
        return stalled >= GROUP_STALL_SECONDS


func _ready_for(key: String) -> bool:
        return clock >= float(cooldown_until.get(key, 0.0))


func _cool(key: String, seconds: float) -> void:
        cooldown_until[key] = clock + seconds


func _remember_target(unit: Variant) -> void:
        var target: Variant = unit.get("target")
        if target != null and is_instance_valid(target):
                saved_targets[unit] = target


func _restore_target(unit: Variant) -> void:
        if not is_instance_valid(unit) or int(unit.get("health")) <= 0:
                return
        var target: Variant = saved_targets.get(unit)
        saved_targets.erase(unit)
        if target != null and is_instance_valid(target) and int(target.get("health")) > 0 and unit.has_method("attack_target"):
                unit.attack_target(target)


# M10: called from game.enemy_unit_died. saved_targets kept a restore entry for
# every unit pulled out of an order, and nothing cleaned it when the unit died
# mid-order - a slow reference leak across long battles. The per-unit group
# stall trackers leak the same way, so they are dropped here too.
func forget_unit(unit: Variant) -> void:
        saved_targets.erase(unit)
        group_stall_pos.erase(unit)
        group_stall_time.erase(unit)


# ---------------------------------------------------------------- Unbreakable Phalanx

func _phalanx_step(game: Node) -> void:
        if not phalanx_units.is_empty() or game.tactic_manager.is_tactic_active("unbreakable_phalanx", TEAM) or not _ready_for("phalanx"):
                return
        var members: Array = PhalanxScript.collect_members(game.units, TEAM)
        if members.size() < 2 or not PhalanxScript.can_brace(members):
                return
        # Find the member that a player cavalry unit is closing in on, then brace the group around it.
        var anchor: Node2D = null
        var anchor_distance := INF
        for foe in game.units:
                if not is_instance_valid(foe) or int(foe.get("team")) != FOE or int(foe.get("health")) <= 0:
                        continue
                var data: Variant = foe.get("soldier_data")
                if data == null or str(data.get("unit_class")) != "cavalry":
                        continue
                for member in members:
                        var distance: float = member.position.distance_to(foe.position)
                        if distance < anchor_distance:
                                anchor_distance = distance
                                anchor = member
        if anchor == null or anchor_distance > PHALANX_WARNING_RADIUS:
                return
        var group: Array = []
        for member in members:
                if member.position.distance_to(anchor.position) <= PHALANX_GROUP_RADIUS:
                        group.append(member)
        if not PhalanxScript.can_brace(group):
                return
        if PhalanxScript.cavalry_too_close(group, game.units, FOE):
                return
        var definition: Dictionary = TacticDefinitionsScript.get_definition("unbreakable_phalanx")
        if not game.tactic_manager.start_tactic_with_requirements("unbreakable_phalanx", definition, TEAM, group, float(definition.get("duration", 10.0)), {}):
                return
        phalanx_units = group
        for unit in group:
                _remember_target(unit)
                unit.hold_position = true
                unit.target = null
                unit.moving = false
                unit.auto_engaged = false
        _cool("phalanx", 25.0)


# ---------------------------------------------------------------- Fighting Retreat

func _retreat_step(game: Node) -> void:
        if not retreat_shields.is_empty() or game.tactic_manager.is_tactic_active("fighting_retreat", TEAM) or not _ready_for("retreat"):
                return
        var archers: Array = []
        var shields: Array = []
        for unit in game.units:
                if not is_instance_valid(unit) or int(unit.get("team")) != TEAM or int(unit.get("health")) <= 0:
                        continue
                # A unit inside an active Volley Focus formation belongs to that
                # order until it finishes or dissolves; a retreat must not steal it.
                if bool(unit.get("volley_focus_managed")):
                        continue
                if FightingRetreatScript.is_archer(unit):
                        archers.append(unit)
                elif FightingRetreatScript.is_shield(unit):
                        shields.append(unit)
        if archers.size() < 2 or shields.is_empty():
                return
        var lead: Node2D = archers[0]
        var group_archers: Array = []
        var group_shields: Array = []
        for archer in archers:
                if archer.position.distance_to(lead.position) <= RETREAT_GROUP_RADIUS:
                        group_archers.append(archer)
        for shield in shields:
                if shield.position.distance_to(lead.position) <= RETREAT_GROUP_RADIUS:
                        group_shields.append(shield)
        if group_archers.size() < 2 or group_shields.is_empty():
                return
        var candidates: Array = group_archers + group_shields
        if not FightingRetreatScript.in_combat(candidates, game.units, FOE):
                return
        var enemies: Array = FightingRetreatScript.nearby_enemies(candidates, game.units, FOE)
        if not _is_losing(candidates, enemies):
                return
        var modifiers_by_unit: Dictionary = {}
        for unit in group_archers:
                modifiers_by_unit[unit] = FightingRetreatScript.archer_modifiers()
        for unit in group_shields:
                modifiers_by_unit[unit] = FightingRetreatScript.rearguard_modifiers()
        var definition: Dictionary = TacticDefinitionsScript.get_definition("fighting_retreat")
        if not game.tactic_manager.start_tactic_with_requirements("fighting_retreat", definition, TEAM, candidates, float(definition.get("duration", 8.0)), modifiers_by_unit):
                _cool("retreat", 5.0)
                return
        var destination: Vector2 = FightingRetreatScript.retreat_destination(candidates, enemies)
        retreat_archers = group_archers
        retreat_shields = group_shields
        for unit in group_archers:
                _remember_target(unit)
                unit.move_to(destination, false)
        for unit in group_shields:
                _remember_target(unit)
                unit.hold_position = true
        _cool("retreat", 35.0)


# Retreat only when the group is outnumbered or its archers are badly hurt.
func _is_losing(candidates: Array, enemies: Array) -> bool:
        if enemies.size() > candidates.size():
                return true
        var hurt := 0
        for unit in candidates:
                if not FightingRetreatScript.is_archer(unit):
                        continue
                if float(unit.get("health")) < 0.5 * float(unit.get("max_health")):
                        hurt += 1
        return hurt >= 2


# ---------------------------------------------------------------- Volley Focus

func _volley_step(game: Node) -> void:
        if not volley.is_empty() or not _ready_for("volley"):
                return
        var archers: Array = []
        for unit in VolleyFocusFormationScript.collect_ranged_units(game.units, TEAM):
                if not bool(unit.get("volley_focus_managed")) and not retreat_archers.has(unit):
                        archers.append(unit)
        if archers.size() < VolleyFocusFormationScript.MINIMUM_UNITS:
                return
        var army_center := Vector2.ZERO
        for unit in archers:
                army_center += unit.position
        army_center /= float(archers.size())
        var explicit_target: Node2D = null
        var best := INF
        for source in [game.units, game.buildings]:
                for candidate in source:
                        if not is_instance_valid(candidate) or int(candidate.get("team")) != FOE or int(candidate.get("health")) <= 0:
                                continue
                        if source == game.buildings and candidate.has_method("is_terrain_work") and candidate.is_terrain_work():
                                continue
                        var distance: float = candidate.position.distance_to(army_center)
                        if distance < best:
                                best = distance
                                explicit_target = candidate
        if explicit_target == null or best < VOLLEY_MIN_RANGE or best > VOLLEY_MAX_RANGE:
                return
        var direction: Vector2 = (explicit_target.position - army_center).normalized()
        if direction.length() < 0.1:
                direction = Vector2.RIGHT
        var radius: float = game.VOLLEY_FOCUS_RADIUS
        var center: Vector2 = explicit_target.position + direction * radius
        var targets: Array[Node2D] = [explicit_target]
        var assignments: Dictionary = VolleyFocusFormationScript.build_assignments(archers, targets, center, radius, game.VOLLEY_FOCUS_RING_MARGIN)
        if assignments.size() != archers.size():
                _cool("volley", 6.0)
                return
        var group_id: int = game.next_formation_group_id
        game.next_formation_group_id += 1
        var destinations: Dictionary = {}
        for unit in archers:
                _remember_target(unit)
                var assignment: Dictionary = assignments[unit]
                unit.volley_focus_managed = true
                unit.formation_group_id = group_id
                unit.target = null
                unit.harvest_target_node = null
                unit.storage_target = null
                unit.build_target_site = null
                unit.upgrade_target_building = null
                unit.destination = assignment["position"]
                unit.moving = true
                unit.set_route(unit.destination)
                destinations[unit] = unit.destination
        volley = {"participants": archers.duplicate(), "assignments": assignments, "destinations": destinations, "center": center, "radius": radius, "phase": "moving", "elapsed": 0.0}


func _process_volley(game: Node, delta: float) -> void:
        if volley.is_empty():
                return
        volley["elapsed"] = float(volley["elapsed"]) + delta
        if str(volley["phase"]) == "fired":
                if float(volley["elapsed"]) >= 0.8:
                        # One synchronized volley is only the opening shot: the
                        # formation now sustains fire until the range is clear.
                        volley["phase"] = "sustained"
                        volley["elapsed"] = 0.0
                        volley["sustain_idle"] = 0.0
                        volley["effects_refresh"] = 0.0
                        # Full roster of the formation: dead participants are
                        # pruned from participants while firing, but they must
                        # still be released when the formation ends.
                        volley["roster"] = (volley["participants"] as Array).duplicate()
                return
        if str(volley["phase"]) == "sustained":
                _process_volley_sustained(game, delta)
                return
        if float(volley["elapsed"]) > 35.0:
                _finish_volley(true)
                return
        var participants: Array = volley["participants"]
        var destinations: Dictionary = volley["destinations"]
        var all_arrived := true
        for unit in participants:
                if not is_instance_valid(unit) or int(unit.get("health")) <= 0 or not bool(unit.get("volley_focus_managed")):
                        _finish_volley(true)
                        return
                if unit.moving or unit.path_pending or not destinations.has(unit) or unit.position.distance_to(destinations[unit]) > 12.0:
                        all_arrived = false
        if not all_arrived:
                return
        var assignments: Dictionary = volley["assignments"]
        for unit in participants:
                var target: Variant = assignments.get(unit, {}).get("target")
                if target == null or not is_instance_valid(target) or int(target.get("health")) <= 0 or unit.position.distance_to(target.position) > unit.effective_attack_range():
                        _finish_volley(true)
                        return
        # H5: open the formal Volley Focus effect window (+10% range, +25% damage
        # vs unarmored) and book the tactic as the volley fires, so these very
        # projectiles already carry the damage bonus.
        game.start_volley_focus_combat_effects(TEAM, participants)
        for unit in participants:
                var target: Node2D = assignments[unit]["target"]
                var projectile: Node2D = Node2D.new()
                projectile.set_script(ProjectileScript)
                projectile.set("target", target)
                # M2: volley projectiles carry the tactical damage multiplier at
                # launch like the player volley and the melee path do.
                projectile.set("damage", roundi(float(unit.get_damage_for_target(target)) * float(game.get_tactical_attack_damage_multiplier(unit, target))))
                projectile.set("attacker_team", unit.team)
                projectile.set("attacker", unit)
                projectile.set("speed", 420.0)
                projectile.position = unit.position + Vector2(0, -6)
                game.add_child(projectile)
                unit.attack_timer = unit.attack_cooldown
        volley["phase"] = "fired"
        volley["elapsed"] = 0.0


# Sustained fire: keep the formation in its firing positions and keep shooting
# every enemy within weapon range until the range is clear. Dead participants
# are pruned instead of cancelling the order; the formation dissolves the
# moment fewer than 6 soldiers remain (the Volley Focus requirement). While it
# holds, the H5 effect window (+10% range, +25% damage vs unarmored) is kept
# open so every sustained arrow carries the same bonus as the first volley.
func _process_volley_sustained(game: Node, delta: float) -> void:
        var participants: Array = volley["participants"]
        var alive: Array = []
        for unit in participants:
                if is_instance_valid(unit) and int(unit.get("health")) > 0 and bool(unit.get("volley_focus_managed")):
                        alive.append(unit)
        if alive.size() != participants.size():
                volley["participants"] = alive
        if alive.size() < VolleyFocusFormationScript.MINIMUM_UNITS:
                _finish_volley(false)
                return
        volley["sustain_idle"] = float(volley.get("sustain_idle", 0.0)) + delta
        volley["effects_refresh"] = float(volley.get("effects_refresh", 0.0)) + delta
        if float(volley["effects_refresh"]) >= VOLLEY_SUSTAIN_EFFECT_REFRESH:
                volley["effects_refresh"] = 0.0
                game.start_volley_focus_combat_effects(TEAM, alive)
        if float(volley["elapsed"]) >= VOLLEY_SUSTAIN_MAX_SECONDS:
                _finish_volley(false)
                return
        var fired_any := false
        for unit in alive:
                if float(unit.get("attack_timer")) > 0.0:
                        continue
                var target: Node2D = _find_sustained_volley_target(game, unit)
                if target == null:
                        continue
                var projectile: Node2D = Node2D.new()
                projectile.set_script(ProjectileScript)
                projectile.set("target", target)
                # M2: sustained projectiles carry the tactical damage multiplier
                # at launch exactly like the synchronized opening volley.
                projectile.set("damage", roundi(float(unit.get_damage_for_target(target)) * float(game.get_tactical_attack_damage_multiplier(unit, target))))
                projectile.set("attacker_team", unit.team)
                projectile.set("attacker", unit)
                projectile.set("speed", 420.0)
                projectile.position = unit.position + Vector2(0, -6)
                game.add_child(projectile)
                unit.attack_timer = unit.attack_cooldown
                fired_any = true
        if fired_any:
                volley["sustain_idle"] = 0.0
        if float(volley["sustain_idle"]) >= VOLLEY_SUSTAIN_IDLE_SECONDS:
                _finish_volley(false)


# Nearest living enemy within the unit's weapon range; enemies inside the
# bombardment circle are preferred so the focus stays on the selected area.
func _find_sustained_volley_target(game: Node, unit: Node2D) -> Node2D:
        var radius: float = float(volley.get("radius", 0.0))
        var center: Vector2 = volley.get("center", Vector2.ZERO)
        var best_inside: Node2D = null
        var best_inside_distance := INF
        var best_any: Node2D = null
        var best_any_distance := INF
        for source in [game.units, game.buildings]:
                for candidate in source:
                        if not is_instance_valid(candidate) or int(candidate.get("team")) != FOE or int(candidate.get("health")) <= 0:
                                continue
                        if source == game.buildings and candidate.has_method("is_terrain_work") and candidate.is_terrain_work():
                                continue
                        var distance: float = unit.position.distance_to(candidate.position)
                        if distance > float(unit.effective_attack_range()):
                                continue
                        if distance < best_any_distance:
                                best_any_distance = distance
                                best_any = candidate
                        if radius > 0.0 and candidate.position.distance_to(center) <= radius and distance < best_inside_distance:
                                best_inside_distance = distance
                                best_inside = candidate
        if best_inside != null:
                return best_inside
        return best_any


func _finish_volley(cancelled: bool) -> void:
        # Release every soldier that ever joined the formation, including
        # participants pruned as dead during sustained fire.
        var release_list: Array = volley.get("roster", volley.get("participants", []))
        for unit in release_list:
                if not is_instance_valid(unit):
                        continue
                unit.volley_focus_managed = false
                unit.formation_group_id = -1
                if cancelled:
                        unit.moving = false
                        unit.path_pending = false
                        unit.route = PackedVector2Array()
                        unit.route_index = 0
                        unit.destination = unit.position
                _restore_target(unit)
        volley.clear()
        _cool("volley", 40.0 if not cancelled else 12.0)


# ---------------------------------------------------------------- Shielded Advance

# Called when an attack wave leaves the base. Returns true when the shield/ranged core was
# handed to the advance; the caller sends everyone else straight at the target.
func begin_shielded_advance(game: Node, squad: Array, target_structure: Node2D) -> Array:
        var shields: Array = []
        var ranged: Array = []
        if not advance.is_empty() or game.tactic_manager.is_tactic_active("shielded_advance", TEAM) or not is_instance_valid(target_structure):
                return []
        for unit in squad:
                if not is_instance_valid(unit) or int(unit.get("health")) <= 0 or unit.get("soldier_data") == null or _in_order(unit):
                        continue
                var unit_id: String = str(unit.soldier_data.unit_id)
                if unit_id == "large_shield_bearer":
                        shields.append(unit)
                elif unit_id in ["archer", "crossbowman"]:
                        ranged.append(unit)
        if shields.size() < 2 or ranged.size() < 2:
                return []
        var center := Vector2.ZERO
        var participants: Array = shields + ranged
        for unit in participants:
                center += unit.position
        center /= float(participants.size())
        var approach: Vector2 = (center - target_structure.position).normalized()
        if approach.length() < 0.1:
                approach = Vector2(0, -1)
        var staging: Vector2 = target_structure.position + approach * ADVANCE_STAGING_DISTANCE
        var group_id: int = game.next_formation_group_id
        game.next_formation_group_id += 1
        var destinations: Dictionary = game.issue_shielded_formation_move(staging, shields, ranged, group_id)
        if destinations.is_empty():
                return []
        advance = {
                "shields": shields.duplicate(), "ranged": ranged.duplicate(), "participants": participants.duplicate(),
                "destinations": destinations, "forward": (staging - center).normalized(),
                "target": target_structure, "elapsed": 0.0
        }
        return participants


func _process_advance(game: Node, delta: float) -> void:
        if advance.is_empty():
                return
        advance["elapsed"] = float(advance["elapsed"]) + delta
        var participants: Array = advance["participants"]
        var destinations: Dictionary = advance["destinations"]
        for unit in participants:
                if not is_instance_valid(unit) or int(unit.get("health")) <= 0 or not destinations.has(unit) or unit.destination.distance_to(destinations[unit]) > 1.0:
                        _finish_advance(false)
                        return
        var shields: Array = advance["shields"]
        var ranged: Array = advance["ranged"]
        var forward: Vector2 = advance["forward"]
        if ShieldedAdvanceFormationScript.row_is_organized(shields, destinations, forward) and ShieldedAdvanceFormationScript.row_is_organized(ranged, destinations, forward) and ShieldedAdvanceFormationScript.shield_row_is_forward(shields, ranged, forward):
                var definition: Dictionary = TacticDefinitionsScript.get_definition("shielded_advance")
                var ranged_bonus: Dictionary = {
                        "projectile_damage_taken_multiplier": {"mode": "multiplicative", "value": 0.35},
                        "attack_cooldown": {"mode": "multiplicative", "value": 1.0 / 1.15}
                }
                var modifiers_by_unit: Dictionary = {}
                for unit in ranged:
                        modifiers_by_unit[unit] = ranged_bonus
                game.tactic_manager.start_tactic_with_requirements("shielded_advance", definition, TEAM, participants, float(definition.get("duration", 10.0)), modifiers_by_unit)
                _finish_advance(true)
                return
        if float(advance["elapsed"]) >= ADVANCE_TIMEOUT:
                _finish_advance(false)


# Release the formation and send the core at the target wave objective.
func _finish_advance(_activated: bool) -> void:
        var target: Variant = advance.get("target")
        for unit in advance.get("participants", []):
                if not is_instance_valid(unit):
                        continue
                unit.formation_group_id = -1
                if FightingRetreatScript.is_shield(unit):
                        unit.set_shield_wall_active(false)
                if target != null and is_instance_valid(target) and int(target.get("health")) > 0 and int(unit.get("health")) > 0:
                        unit.attack_target(target)
        advance.clear()


# ---------------------------------------------------------------- cleanup

func _release_finished(game: Node) -> void:
        if not phalanx_units.is_empty() and not game.tactic_manager.is_tactic_active("unbreakable_phalanx", TEAM):
                for unit in phalanx_units:
                        if is_instance_valid(unit):
                                unit.hold_position = false
                                _restore_target(unit)
                phalanx_units = []
        if not retreat_shields.is_empty() and not game.tactic_manager.is_tactic_active("fighting_retreat", TEAM):
                for unit in retreat_shields:
                        if is_instance_valid(unit):
                                unit.hold_position = false
                                _restore_target(unit)
                for unit in retreat_archers:
                        _restore_target(unit)
                retreat_shields = []
                retreat_archers = []


# ---------------------------------------------------------------- helpers

func _uid(unit: Variant) -> String:
        if unit == null or not is_instance_valid(unit):
                return ""
        var data: Variant = unit.get("soldier_data")
        return "" if data == null else str(data.get("unit_id"))


func _alive(unit: Variant) -> bool:
        return unit != null and is_instance_valid(unit) and int(unit.get("health")) > 0


# True while a unit belongs to any long-running order, so two orders never fight over it.
func _in_order(unit: Variant) -> bool:
        for group in [advance.get("participants", []), pincer.get("participants", []), bait.get("bait", []), bait.get("hammer", []), vanguard.get("units", []), escort.get("units", []), phalanx_units, retreat_shields, retreat_archers, volley.get("participants", [])]:
                if group.has(unit):
                        return true
        return false


func _free_units(game: Node, ids: Array) -> Array:
        var result: Array = []
        for unit in game.units:
                if _alive(unit) and int(unit.get("team")) == TEAM and ids.has(_uid(unit)) and not _in_order(unit):
                        result.append(unit)
        return result


func _nearest(from: Vector2, candidates: Array) -> Node2D:
        var best: Node2D = null
        var best_distance := INF
        for candidate in candidates:
                var distance: float = candidate.position.distance_to(from)
                if distance < best_distance:
                        best_distance = distance
                        best = candidate
        return best


func _centroid(units: Array) -> Vector2:
        var center := Vector2.ZERO
        for unit in units:
                center += unit.position
        return center / float(maxi(1, units.size()))


# ---------------------------------------------------------------- attack-wave hand-off

# Called when an attack wave leaves the base. Returns the units that were taken by an
# order (Siege Escort, Vanguard Hold or Shielded Advance); everyone else attacks directly.
func begin_wave(game: Node, squad: Array, target_structure: Node2D) -> Array:
        var claimed: Array = []
        if not is_instance_valid(target_structure):
                return claimed
        wave_counter += 1
        claimed.append_array(_begin_escort(game, squad, target_structure))
        var rest: Array = []
        for unit in squad:
                if not claimed.has(unit):
                        rest.append(unit)
        if wave_counter % 2 == 0:
                var held: Array = _begin_vanguard(game, rest, target_structure)
                if held.is_empty():
                        held = begin_shielded_advance(game, rest, target_structure)
                claimed.append_array(held)
        else:
                var moved: Array = begin_shielded_advance(game, rest, target_structure)
                if moved.is_empty():
                        moved = _begin_vanguard(game, rest, target_structure)
                claimed.append_array(moved)
        return claimed


# ---------------------------------------------------------------- Siege Escort

func _begin_escort(game: Node, squad: Array, target_structure: Node2D) -> Array:
        if not escort.is_empty() or game.tactic_manager.is_tactic_active("siege_escort", TEAM):
                return []
        var siege: Node2D = null
        var spearmen: Array = []
        var shields: Array = []
        for unit in squad:
                if not _alive(unit) or _in_order(unit):
                        continue
                if SiegeEscortScript.is_siege_unit(unit, TEAM):
                        if siege == null:
                                siege = unit
                elif _uid(unit) == SiegeEscortScript.SPEARMAN_ID:
                        spearmen.append(unit)
                elif _uid(unit) == SiegeEscortScript.SHIELD_ID:
                        shields.append(unit)
        if siege == null or spearmen.is_empty() or shields.is_empty():
                return []
        var escorts: Array = spearmen + shields
        var slots: Array = SiegeEscortScript.escort_slots(escorts.size())
        var slot_by_unit: Dictionary = {}
        for i in range(escorts.size()):
                slot_by_unit[escorts[i]] = slots[i]
        siege.attack_target(target_structure)
        var units: Array = [siege]
        units.append_array(escorts)
        escort = {"siege": siege, "escorts": escorts, "slots": slot_by_unit, "units": units, "target": target_structure, "follow_timer": 1.0, "last_pos": siege.position, "restart_timer": 0.0}
        _start_escort_tactic(game)
        for unit in escorts:
                unit.move_to(siege.position + slot_by_unit[unit], false)
        return units


func _start_escort_tactic(game: Node) -> void:
        var definition: Dictionary = TacticDefinitionsScript.get_definition("siege_escort")
        var siege: Node2D = escort["siege"]
        game.tactic_manager.start_tactic_with_requirements("siege_escort", definition, TEAM, escort["units"], float(definition.get("duration", 10.0)), {siege: SiegeEscortScript.siege_modifiers()})


func _process_escort(game: Node, delta: float) -> void:
        if escort.is_empty():
                return
        var siege: Variant = escort["siege"]
        var target: Variant = escort["target"]
        if not _alive(siege) or target == null or not is_instance_valid(target) or int(target.get("health")) <= 0:
                _finish_escort()
                return
        escort["restart_timer"] = float(escort["restart_timer"]) - delta
        if float(escort["restart_timer"]) <= 0.0 and not game.tactic_manager.is_tactic_active("siege_escort", TEAM):
                escort["restart_timer"] = 12.0
                _start_escort_tactic(game)
        escort["follow_timer"] = float(escort["follow_timer"]) - delta
        if float(escort["follow_timer"]) > 0.0:
                return
        escort["follow_timer"] = 1.0
        if siege.position.distance_to(escort["last_pos"]) < SiegeEscortScript.FOLLOW_DISTANCE:
                return
        escort["last_pos"] = siege.position
        var slots: Dictionary = escort["slots"]
        for unit in escort["escorts"]:
                if not _alive(unit) or bool(unit.get("moving")) or bool(unit.get("path_pending")) or unit.get("target") != null:
                        continue
                unit.move_to(siege.position + slots[unit], false)


func _finish_escort() -> void:
        var target: Variant = escort.get("target")
        for unit in escort.get("escorts", []):
                if _alive(unit) and target != null and is_instance_valid(target) and int(target.get("health")) > 0:
                        unit.attack_target(target)
        escort.clear()


# ---------------------------------------------------------------- Vanguard Perimeter Hold

func _begin_vanguard(game: Node, squad: Array, target_structure: Node2D) -> Array:
        if not vanguard.is_empty() or game.tactic_manager.is_tactic_active("vanguard_perimeter_hold", TEAM):
                return []
        var members: Array = []
        var seen: Dictionary = {}
        for unit in squad:
                if _alive(unit) and not _in_order(unit) and VanguardHoldScript.is_member(unit, TEAM):
                        members.append(unit)
                        seen[_uid(unit)] = true
        for needed in VanguardHoldScript.MEMBER_IDS:
                if not seen.has(needed):
                        return []
        var point: Vector2 = game.map_center()
        for i in range(members.size()):
                members[i].move_to(point + Vector2(float(i % 3) * 30.0, float(i / 3) * 30.0), false)
        vanguard = {"units": members, "target": target_structure, "phase": "gathering", "elapsed": 0.0, "progress": 0.0, "regen_timer": 0.0, "point": point}
        return members


func _process_vanguard(game: Node, delta: float) -> void:
        if vanguard.is_empty():
                return
        vanguard["elapsed"] = float(vanguard["elapsed"]) + delta
        var living: Array = []
        for unit in vanguard["units"]:
                if _alive(unit):
                        living.append(unit)
        if living.is_empty():
                vanguard.clear()
                return
        vanguard["units"] = living
        if str(vanguard["phase"]) == "gathering":
                var settled := true
                for unit in living:
                        if bool(unit.get("moving")) or bool(unit.get("path_pending")):
                                settled = false
                if settled or float(vanguard["elapsed"]) > 25.0:
                        vanguard["phase"] = "holding"
                        vanguard["elapsed"] = 0.0
                        for unit in living:
                                unit.hold_position = true
                                unit.target = null
                                unit.moving = false
                return
        var active: bool = game.tactic_manager.is_tactic_active("vanguard_perimeter_hold", TEAM)
        if active:
                vanguard["regen_timer"] = float(vanguard["regen_timer"]) + delta
                if float(vanguard["regen_timer"]) >= 2.0:
                        vanguard["regen_timer"] = 0.0
                        for unit in living:
                                var max_hp: int = int(unit.get("max_health"))
                                if int(unit.get("health")) < max_hp:
                                        unit.set("health", mini(max_hp, int(unit.get("health")) + maxi(1, roundi(float(max_hp) * VanguardHoldScript.REGEN_FRACTION_PER_TICK))))
                return
        if bool(vanguard.get("tactic_started", false)) or float(vanguard["elapsed"]) > 50.0:
                _finish_vanguard()
                return
        if VanguardHoldScript.under_combat(living, game.units, FOE):
                vanguard["progress"] = float(vanguard["progress"]) + delta
        else:
                vanguard["progress"] = 0.0
        if float(vanguard["progress"]) < VanguardHoldScript.HOLD_TIME:
                return
        var definition: Dictionary = TacticDefinitionsScript.get_definition("vanguard_perimeter_hold")
        var validation: Dictionary = TacticRequirementValidatorScript.validate(definition, living, TEAM)
        if not bool(validation.get("valid", false)):
                vanguard["progress"] = 0.0
                return
        var participants: Array = validation.get("participants", [])
        var modifiers_by_unit: Dictionary = {}
        for unit in participants:
                modifiers_by_unit[unit] = VanguardHoldScript.perimeter_modifiers()
        if game.tactic_manager.start_tactic("vanguard_perimeter_hold", TEAM, participants, float(definition.get("duration", 10.0)), modifiers_by_unit):
                vanguard["tactic_started"] = true
        vanguard["progress"] = 0.0


func _finish_vanguard() -> void:
        var target: Variant = vanguard.get("target")
        for unit in vanguard.get("units", []):
                if not _alive(unit):
                        continue
                unit.hold_position = false
                if target != null and is_instance_valid(target) and int(target.get("health")) > 0:
                        unit.attack_target(target)
        vanguard.clear()


# ---------------------------------------------------------------- Bait & Flank Hammer

func _bait_step(game: Node) -> void:
        if not bait.is_empty() or game.tactic_manager.is_tactic_active("bait_and_flank_hammer", TEAM) or not _ready_for("bait"):
                return
        var shield: Node2D = null
        for unit in _free_units(game, ["large_shield_bearer"]):
                var foe: Variant = unit.get("target")
                if foe != null and is_instance_valid(foe) and (foe is Node2D) and int(foe.get("team")) == FOE and foe.get("soldier_data") != null and unit.position.distance_to(foe.position) < 90.0:
                        shield = unit
                        break
        if shield == null:
                return
        var pursuer: Node2D = shield.get("target")
        var hammer: Array = []
        for rider in _free_units(game, ["light_cavalry"]):
                if rider.position.distance_to(pursuer.position) < 420.0:
                        hammer.append(rider)
        if hammer.is_empty():
                return
        var bait_units: Array = []
        for unit in _free_units(game, BaitFlankScript.BAIT_IDS):
                if unit.position.distance_to(shield.position) <= 160.0:
                        bait_units.append(unit)
        var has_infantry := false
        for unit in bait_units:
                if ["light_infantry", "heavy_infantry", "spearman"].has(_uid(unit)):
                        has_infantry = true
        if not has_infantry:
                _cool("bait", 8.0)
                return
        var away: Vector2 = (shield.position - pursuer.position).normalized()
        if away.length() < 0.1:
                away = Vector2(0, -1)
        for unit in bait_units:
                _remember_target(unit)
                unit.move_to(unit.position + away * 140.0, false)
        for rider in hammer:
                _remember_target(rider)
        bait = {"bait": bait_units, "hammer": hammer, "pursuer": pursuer, "window": BaitFlankScript.WINDOW, "strike_delay": 1.0, "struck": false}


func _process_bait(game: Node, delta: float) -> void:
        if bait.is_empty():
                return
        bait["window"] = float(bait["window"]) - delta
        bait["strike_delay"] = float(bait["strike_delay"]) - delta
        var pursuer: Variant = bait["pursuer"]
        if not bool(bait["struck"]) and float(bait["strike_delay"]) <= 0.0 and _alive(pursuer):
                bait["struck"] = true
                for rider in bait["hammer"]:
                        if _alive(rider):
                                rider.attack_target(pursuer)
        if float(bait["window"]) <= 0.0 or game.tactic_manager.is_tactic_active("bait_and_flank_hammer", TEAM):
                _finish_bait(float(bait["window"]) > 0.0)


func _finish_bait(_success: bool) -> void:
        for unit in bait.get("bait", []) + bait.get("hammer", []):
                _restore_target(unit)
        bait.clear()
        _cool("bait", 40.0)


# ---------------------------------------------------------------- Pincer Flank

func _pincer_step(game: Node) -> void:
        if not pincer.is_empty() or game.tactic_manager.is_tactic_active("pincer_flank", TEAM) or not _ready_for("pincer"):
                return
        var cavalry: Array = _free_units(game, ["light_cavalry", "heavy_cavalry"])
        var infantry: Array = _free_units(game, ["light_infantry", "heavy_infantry", "spearman"])
        if cavalry.size() < 4 or infantry.size() < 2:
                return
        var cav_center: Vector2 = _centroid(cavalry)
        var candidates: Array = []
        for foe in game.units:
                if _alive(foe) and int(foe.get("team")) == FOE and foe.get("soldier_data") != null and bool(foe.get("has_facing_order")):
                        candidates.append(foe)
        var target: Node2D = _nearest(cav_center, candidates)
        if target == null:
                return
        var distance: float = target.position.distance_to(cav_center)
        if distance < 250.0 or distance > 1000.0:
                return
        cavalry.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.position.distance_to(target.position) < b.position.distance_to(target.position))
        infantry.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.position.distance_to(target.position) < b.position.distance_to(target.position))
        cavalry = cavalry.slice(0, mini(cavalry.size(), 8))
        infantry = infantry.slice(0, mini(infantry.size(), 6))
        var participants: Array = infantry + cavalry
        var anchor: Vector2 = _centroid(participants)
        # The infantry meet the target head-on, so the formation axis runs against the target's facing.
        var facing: Vector2 = target.get("facing_direction")
        var forward: Vector2 = -facing.normalized() if facing.length() > 0.1 else (target.position - anchor).normalized()
        if forward.length() < 0.1:
                forward = Vector2.RIGHT
        var wings: Dictionary = PincerFlankFormationScript.split_cavalry_wings(cavalry, anchor, forward)
        if wings.is_empty():
                _cool("pincer", 6.0)
                return
        var layout: Dictionary = PincerFlankFormationScript.build_layout(infantry, wings["left"], wings["right"], target.position, forward, PincerFlankFormationScript.DEFAULT_SLOT_SPACING, WING_OFFSET)
        if layout.is_empty():
                _cool("pincer", 6.0)
                return
        var positions: Dictionary = layout["positions"]
        # Wings wait level with, and just behind, the target so their charge lands on its flank or rear.
        var lateral := Vector2(-forward.y, forward.x)
        for wing_key in ["left", "right"]:
                var side := -1.0 if wing_key == "left" else 1.0
                var ordered: Array = layout["left_cavalry"] if wing_key == "left" else layout["right_cavalry"]
                for index in range(ordered.size()):
                        var rank: int = index / 2
                        var inner: float = (float(index % 2) - 0.5) * PincerFlankFormationScript.DEFAULT_SLOT_SPACING * 0.7
                        positions[ordered[index]] = target.position + lateral * (side * WING_OFFSET + inner) + forward * (120.0 - float(rank) * PincerFlankFormationScript.DEFAULT_SLOT_SPACING)
        var safe_positions: Dictionary = {}
        for unit in participants:
                if not positions.has(unit):
                        _cool("pincer", 6.0)
                        return
                safe_positions[unit] = unit.get_free_destination(positions[unit])
        if not PincerFlankFormationScript.positions_are_separated(safe_positions):
                _cool("pincer", 6.0)
                return
        var group_id: int = game.next_formation_group_id
        game.next_formation_group_id += 1
        var destinations: Dictionary = {}
        for unit in participants:
                _remember_target(unit)
                unit.target = null
                unit.move_to_formation(safe_positions[unit], group_id)
                destinations[unit] = unit.destination
        pincer = {
                "center": layout["center_infantry"].duplicate(), "left": layout["left_cavalry"].duplicate(), "right": layout["right_cavalry"].duplicate(),
                "participants": participants.duplicate(), "destinations": destinations, "group_id": group_id, "target": target,
                "anchor": target.position, "phase": "forming", "elapsed": 0.0, "release_timer": -1.0
        }


func _process_pincer(game: Node, delta: float) -> void:
        if pincer.is_empty():
                return
        pincer["elapsed"] = float(pincer["elapsed"]) + delta
        var participants: Array = pincer["participants"]
        var target: Variant = pincer["target"]
        for unit in participants:
                if not _alive(unit) or int(unit.get("formation_group_id")) != int(pincer["group_id"]):
                        _end_pincer(true)
                        return
        if not _alive(target) or target.position.distance_to(pincer["anchor"]) > 160.0:
                _end_pincer(true)
                return
        if str(pincer["phase"]) == "forming":
                if float(pincer["elapsed"]) > 30.0:
                        _end_pincer(true)
                elif PincerFlankFormationScript.all_units_arrived(participants, pincer["destinations"]):
                        pincer_monitor.clear()
                        if not pincer_monitor.begin_formation(TEAM, pincer["center"], pincer["left"], pincer["right"]):
                                _end_pincer(true)
                                return
                        pincer["phase"] = "engaged"
                        pincer["elapsed"] = 0.0
                        for unit in pincer["center"]:
                                unit.attack_target(target)
                return
        pincer_monitor.process(delta)
        var release: float = float(pincer["release_timer"])
        if release > 0.0:
                release = maxf(0.0, release - delta)
                pincer["release_timer"] = release
                if release <= 0.0:
                        for rider in pincer["left"] + pincer["right"]:
                                if _alive(rider):
                                        rider.attack_target(target)
        if float(pincer["elapsed"]) > 25.0:
                _end_pincer(true)


func _end_pincer(_cancelled: bool) -> void:
        for unit in pincer.get("participants", []):
                if is_instance_valid(unit):
                        unit.formation_group_id = -1
                        _restore_target(unit)
        pincer_monitor.clear()
        pincer.clear()
        _cool("pincer", 45.0)


# Damage bonus for cavalry wings striking a flanked target (team 1 only; the player has its own monitor).
func pincer_multiplier(attacker: Node, target: Node) -> float:
        if pincer.is_empty():
                return 1.0
        return pincer_monitor.get_attack_damage_multiplier(attacker, target)


# Called for every confirmed melee hit; drives Pincer Flank and Bait & Flank Hammer.
func on_hit(game: Node, attacker: Node, target: Node) -> void:
        if not is_instance_valid(attacker) or int(attacker.get("team")) != TEAM:
                return
        if not bait.is_empty():
                var hammer: Array = BaitFlankScript.hammer_candidates(attacker, TEAM)
                if not hammer.is_empty():
                        var candidates: Array = bait["bait"].duplicate()
                        candidates.append_array(hammer)
                        var modifiers_by_unit: Dictionary = {}
                        for unit in candidates:
                                modifiers_by_unit[unit] = BaitFlankScript.modifiers_for(unit)
                        game.start_enemy_tactic("bait_and_flank_hammer", candidates, modifiers_by_unit, 8.0)
                        if game.tactic_manager.is_tactic_active("bait_and_flank_hammer", TEAM):
                                bait["window"] = 0.0
                                return
        if pincer.is_empty() or target != pincer.get("target"):
                return
        var result: Dictionary = pincer_monitor.record_hit(attacker, target)
        if not bool(result.get("accepted", false)):
                return
        if pincer["center"].has(attacker) and float(pincer["release_timer"]) < 0.0:
                pincer["release_timer"] = 1.0
        if bool(result.get("completed", false)):
                var definition: Dictionary = TacticDefinitionsScript.get_definition("pincer_flank")
                game.tactic_manager.start_tactic("pincer_flank", TEAM, result.get("participants", []), float(definition.get("duration", 8.0)), {}, {result.get("effect_target"): {"incoming_damage_multiplier": {"mode": "multiplicative", "value": 1.15}}})
                _end_pincer(false)
                _cool("pincer", 50.0)
