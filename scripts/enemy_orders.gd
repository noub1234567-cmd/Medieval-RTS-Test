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

const TEAM := 1
const FOE := 0
const DECISION_INTERVAL := 0.5
const PHALANX_WARNING_RADIUS := 420.0
const PHALANX_GROUP_RADIUS := 300.0
const RETREAT_GROUP_RADIUS := 360.0
const VOLLEY_MIN_RANGE := 300.0
const VOLLEY_MAX_RANGE := 950.0
const ADVANCE_STAGING_DISTANCE := 320.0
const ADVANCE_TIMEOUT := 30.0

var decision_timer := 0.0
var clock := 0.0
var cooldown_until := {}
var phalanx_units: Array = []
var retreat_shields: Array = []
var retreat_archers: Array = []
var saved_targets := {}
var volley: Dictionary = {}
var advance: Dictionary = {}


func process(game: Node, delta: float) -> void:
	clock += delta
	_process_volley(game, delta)
	_process_advance(game, delta)
	_release_finished(game)
	decision_timer -= delta
	if decision_timer > 0.0:
		return
	decision_timer = DECISION_INTERVAL
	_phalanx_step(game)
	_retreat_step(game)
	_volley_step(game)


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
			_finish_volley(false)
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
		if target == null or not is_instance_valid(target) or int(target.get("health")) <= 0 or unit.position.distance_to(target.position) > float(unit.get("attack_range")):
			_finish_volley(true)
			return
	for unit in participants:
		var target: Node2D = assignments[unit]["target"]
		var projectile: Node2D = Node2D.new()
		projectile.set_script(ProjectileScript)
		projectile.set("target", target)
		projectile.set("damage", unit.get_damage_for_target(target))
		projectile.set("attacker_team", unit.team)
		projectile.set("attacker", unit)
		projectile.set("speed", 420.0)
		projectile.position = unit.position + Vector2(0, -6)
		game.add_child(projectile)
		unit.attack_timer = unit.attack_cooldown
	volley["phase"] = "fired"
	volley["elapsed"] = 0.0


func _finish_volley(cancelled: bool) -> void:
	for unit in volley.get("participants", []):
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
		if not is_instance_valid(unit) or int(unit.get("health")) <= 0 or unit.get("soldier_data") == null:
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
