class_name GeneralLeadership
extends RefCounted

# Phase 14: the general <-> tactic link made real.
#
# Before this system the only tie between a general and his tactics was nominal:
# GeneralData.tactic_ids stored IDs that gameplay never read, and the
# general_bonus entries inside TacticDefinitions were validated by tests but
# applied by nothing. A general stood on the map as a 1-population commander
# with a rally cry (B1) while his formations fought unled.
#
# This manager closes that loop:
#  1. LINK   - tactic -> general comes from TacticDefinitions[tactic].general_id
#              (the authoritative source); general -> tactics is derived from the
#              same table and validate_links() proves every .tres file agrees.
#  2. LEAD   - when a linked tactic starts for a team and that team's owning
#              general is recruited AND alive on the battlefield, the tactic is
#              recorded as LED by him. A tactic may still start without its
#              general: it then runs unled and simply grants no general bonus.
#  3. BONUS  - while a tactic is led, its general_bonus effects apply:
#              stat-carried effects go through the tested unit modifier system
#              (source "general_leadership:<tactic>:<team>", reconciled every
#              frame so spawned/dead/promoted units always match the scope);
#              attack-time, defense-time and trigger-window effects are queried
#              by game.gd at the exact mechanical moment they describe.
#
# Leadership requires the general to be alive, not nearby: the scopes read
# "general_owned_...", which is ownership, not proximity. Proximity combat
# presence stays the B1 aura's job (160px, general_damage_multiplier).
#
# Deferred effects (no honest mechanical carrier exists yet - never faked):
#  - bait_and_flank_hammer "automatic_formation_cooldown_reduction_percent":
#    no automatic formation cooldown mechanic exists in the simulation.
#  - fighting_retreat "health_regeneration_rate_percent": there is no base
#    out-of-combat regeneration rate to multiply (the vanguard regen belongs to
#    another tactic's immediate effect). Both stay listed in the record so UI,
#    debug tooling and tests can see they are recognized, not forgotten.

const TacticDefinitionsScript = preload("res://scripts/tactic_definitions.gd")

# --- canonical unit vocabularies (single source for every scope) ---
const MILITARY_UNIT_IDS: Array[String] = [
        "light_infantry", "heavy_infantry", "spearman", "large_shield_bearer",
        "archer", "crossbowman", "light_cavalry", "heavy_cavalry",
        "battering_ram", "catapult", "siege_tower"
]
const INFANTRY_UNIT_IDS: Array[String] = ["light_infantry", "heavy_infantry", "spearman"]
const CAVALRY_UNIT_IDS: Array[String] = ["light_cavalry", "heavy_cavalry"]
const ARCHER_UNIT_IDS: Array[String] = ["archer", "crossbowman"]
const SIEGE_UNIT_IDS: Array[String] = ["battering_ram", "catapult", "siege_tower"]
# Heavy Lancers' general bonus strikes "unarmored infantry and archers".
const UNARMORED_STRIKE_UNIT_IDS: Array[String] = [
        "light_infantry", "heavy_infantry", "archer", "crossbowman"
]
# "Near a friendly defensive building" - the four types that actually shoot
# (building.gd fires from Guard Tower / Archer Tower / Cannon Tower / Keep).
const DEFENSIVE_BUILDING_TYPES: Array[String] = [
        "Guard Tower", "Archer Tower", "Cannon Tower", "Keep"
]
# "Inside the main base" reuses the Castle Keep perimeter from citadel_bastion.gd.
const KEEP_PERIMETER := 350.0
# Flank/rear geometry mirrors PincerFlankMonitor.FRONT_DOT_MINIMUM: an attacker
# standing within the target's frontal 120-degree cone is not flanking.
const FRONT_DOT_MINIMUM := 0.5

# Effects carried by the unit modifier system: effect name -> stat mapping.
# "armor_percent" / "defense_percent" map onto damage_reduction (reduction
# mode) because units have no separate armor mitigation stat; the mapping is
# deliberate and documented, not a silent no-op.
const STAT_CARRIED_EFFECTS := {
        "max_health_percent": {"stat": "max_health", "mode": "additive_percent"},
        "move_speed_percent": {"stat": "movement_speed", "mode": "additive_percent"},
        "attack_damage_percent": {"stat": "attack_damage", "mode": "additive_percent"},
        "building_damage_percent": {"stat": "building_damage", "mode": "additive_percent"},
        "attack_speed_percent": {"stat": "attack_cooldown", "mode": "attack_speed"},
        "armor_percent": {"stat": "damage_reduction", "mode": "reduction"},
        "defense_percent": {"stat": "damage_reduction", "mode": "reduction"},
        "damage_reduction": {"stat": "damage_reduction", "mode": "reduction"}
}

# Recognized but not yet mechanically carried (see header comment).
const DEFERRED_EFFECTS := {
        "automatic_formation_cooldown_reduction_percent": "no automatic formation cooldown mechanic exists yet",
        "health_regeneration_rate_percent": "no base out-of-combat regeneration rate exists yet"
}

# Effects consumed at attack time by attack_damage_multiplier() (game.gd's
# central get_tactical_attack_damage_multiplier hook).
const ATTACK_TIME_EFFECTS := [
        "attack_damage_percent", "armor_piercing_percent", "critical_damage_percent"
]
# Effects consumed at defense time by tower_arrow_damage_multiplier().
const DEFENSE_TIME_EFFECTS := ["tower_arrow_evasion_percent"]
# Effects consumed as trigger-window adjustments by ambush_setup_time().
const WINDOW_EFFECTS := ["ambush_setup_time_seconds"]

# scope -> resolution plan. "units" scopes resolve to unit sets (optionally
# conditioned); "attack_time" / "defense_time" / "window" scopes are queried at
# their mechanical moment instead of becoming unit modifiers; "deferred" scopes
# carry the deferred effect of this tactic.
const SCOPE_PLAN := {
        "general_owned_large_shield_bearers": {"kind": "units", "unit_ids": ["large_shield_bearer"]},
        "general_owned_large_shield_bearers_while_shield_raised": {"kind": "units", "unit_ids": ["large_shield_bearer"], "condition": "shield_raised"},
        "general_army_flank_or_rear_attacks": {"kind": "attack_time"},
        "general_owned_archers_and_crossbowmen": {"kind": "attack_time", "unit_ids": ["archer", "crossbowman"]},
        "general_owned_siege_and_escorting_infantry": {"kind": "units", "unit_ids": ["battering_ram", "catapult", "siege_tower", "heavy_infantry"]},
        "general_owned_cavalry": {"kind": "units", "unit_ids": ["light_cavalry", "heavy_cavalry"]},
        "general_owned_cavalry_vs_tower_arrows": {"kind": "defense_time", "unit_ids": ["light_cavalry", "heavy_cavalry"]},
        "general_owned_cavalry_vs_unarmored_infantry_and_archers": {"kind": "attack_time", "unit_ids": ["light_cavalry", "heavy_cavalry"]},
        "general_owned_spearmen_vs_cavalry": {"kind": "attack_time", "unit_ids": ["spearman"]},
        "general_owned_spearmen": {"kind": "units", "unit_ids": ["spearman"]},
        "general_owned_military_units_near_friendly_defensive_building": {"kind": "units", "unit_ids": MILITARY_UNIT_IDS, "condition": "near_defensive"},
        "general_and_owned_infantry_and_shield_bearers": {"kind": "units", "unit_ids": ["light_infantry", "heavy_infantry", "spearman", "large_shield_bearer"], "include_general": true},
        "general_owned_military_units_inside_main_base": {"kind": "units", "unit_ids": MILITARY_UNIT_IDS, "condition": "inside_keep"},
        "general_owned_units_ambush_setup": {"kind": "window"},
        "general_owned_units": {"kind": "attack_time"},
        "general_commanded_battalion": {"kind": "deferred"},
        "general_commanded_battalion_while_holding_or_fighting_at_contested_points": {"kind": "units", "unit_ids": [], "participants": true},
        "general_commanded_battalion_out_of_combat": {"kind": "deferred"},
        "general_owned_siege_units": {"kind": "units", "unit_ids": ["battering_ram", "catapult", "siege_tower"]},
        "general_and_all_general_owned_military_units": {"kind": "units", "unit_ids": MILITARY_UNIT_IDS, "include_general": true}
}

# --- wiring (set by game.gd; standalone tests may set fakes) ---
var tactic_manager: Variant = null
var units_provider: Callable = Callable()                # -> Array of unit nodes
var buildings_provider: Callable = Callable()            # -> Array of building nodes
var general_unit_provider: Callable = Callable()         # (team:int, general_id:String) -> Node2D or null
var activation_listener: Callable = Callable()           # (general_id, tactic_id, team, general_node)

# key "team:tactic" -> record. At most one general per team can lead, and only
# the two tactics linked to him can be led concurrently.
var _records: Dictionary = {}


# ------------------------------------------------------------------ linking

static func general_for_tactic(tactic_id: String) -> String:
        var definition: Dictionary = TacticDefinitionsScript.get_definition(tactic_id)
        return str(definition.get("general_id", ""))


static func tactics_for_general(general_id: String) -> Array[String]:
        var result: Array[String] = []
        for tactic_id in TacticDefinitionsScript.get_ids_in_order():
                if general_for_tactic(tactic_id) == general_id:
                        result.append(tactic_id)
        return result


static func tactic_display_name(tactic_id: String) -> String:
        var definition: Dictionary = TacticDefinitionsScript.get_definition(tactic_id)
        return str(definition.get("name", tactic_id))


# Cross-checks every registered definition resource against the authoritative
# TacticDefinitions table. Returns a list of human-readable problems; empty
# means every general is exactly linked to his formations, both directions.
static func validate_links(definitions: Array) -> Array[String]:
        var problems: Array[String] = []
        var claimed_tactics: Dictionary = {}
        for definition in definitions:
                if definition == null:
                        continue
                # Resource.get() takes exactly one argument (no default), so read the
                # properties directly after guarding they exist.
                if not ("general_id" in definition and "tactic_ids" in definition):
                        problems.append("a definition is missing general_id/tactic_ids fields")
                        continue
                var general_id := str(definition.general_id)
                var declared: Array = definition.tactic_ids
                var derived := tactics_for_general(general_id)
                if declared.size() != derived.size():
                        problems.append("%s declares %d tactic(s) but the tactic registry links %d" % [general_id, declared.size(), derived.size()])
                for tactic_id in declared:
                        if not derived.has(str(tactic_id)):
                                problems.append("%s declares unknown or unlinked tactic \"%s\"" % [general_id, str(tactic_id)])
                        claimed_tactics[str(tactic_id)] = true
                for tactic_id in derived:
                        if not declared.has(tactic_id):
                                problems.append("tactic \"%s\" links %s but the definition does not declare it" % [tactic_id, general_id])
        for tactic_id in TacticDefinitionsScript.get_ids_in_order():
                var owner := general_for_tactic(tactic_id)
                if owner.is_empty():
                        problems.append("tactic \"%s\" has no owning general" % tactic_id)
                elif not claimed_tactics.has(tactic_id):
                        problems.append("tactic \"%s\" links %s but no definition claims it" % [tactic_id, owner])
        return problems


# ------------------------------------------------------- effect translation

# Unit-modifier stats for a stat-carried effect; {} when the effect is carried
# elsewhere (attack time, defense time, window) or deferred.
static func stat_modifiers_for_effect(effect: String, value: float) -> Dictionary:
        var mapping: Dictionary = STAT_CARRIED_EFFECTS.get(effect, {})
        if mapping.is_empty():
                return {}
        var stat := str(mapping["stat"])
        var mode := str(mapping["mode"])
        var mapped_value := value
        if mode == "attack_speed":
                # +10% attack speed = attack every 1/1.10 as long (game.gd precedent).
                mode = "multiplicative"
                mapped_value = 1.0 / maxf(1.0 + value, 0.01)
        return {stat: {"mode": mode, "value": mapped_value}}


static func is_deferred_effect(effect: String) -> bool:
        return DEFERRED_EFFECTS.has(effect)


static func deferred_reason(effect: String) -> String:
        return str(DEFERRED_EFFECTS.get(effect, ""))


# ------------------------------------------------------------- runtime lead

func is_leading(team_id: int, tactic_id: String) -> bool:
        return _records.has(_make_key(team_id, tactic_id))


func leading_general_id(team_id: int, tactic_id: String) -> String:
        var record: Dictionary = _records.get(_make_key(team_id, tactic_id), {})
        return str(record.get("general_id", ""))


func active_leadership_count() -> int:
        return _records.size()


# [{team, tactic_id, general_id, participants}] for debug panels and tests.
func leadership_summary() -> Array:
        var result: Array = []
        for key in _records:
                var record: Dictionary = _records[key]
                result.append({
                        "team": int(record.get("team", 0)),
                        "tactic_id": str(record.get("tactic_id", "")),
                        "general_id": str(record.get("general_id", "")),
                        "participants": int(record.get("participants", []).size())
                })
        result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
                return str(a["tactic_id"]) < str(b["tactic_id"]))
        return result


# Called by tactic_manager (leadership_hook) after a tactic actually started.
# Returns true when the owning general took command of it.
func on_tactic_started(tactic_id: String, team_id: int, participants: Array) -> bool:
        var key := _make_key(team_id, tactic_id)
        # Re-leading the same tactic is a no-op (start_tactic rejects duplicates,
        # so reaching here twice means a stale record survived; reconcile it).
        if _records.has(key):
                return true
        var general_id := general_for_tactic(tactic_id)
        if general_id.is_empty():
                return false
        var general_node: Node = _resolve_general_node(team_id, general_id)
        if general_node == null:
                return false
        _records[key] = {
                "tactic_id": tactic_id,
                "team": team_id,
                "general_id": general_id,
                "participants": participants.duplicate(),
                "source_id": _make_source_id(tactic_id, team_id),
                "applied": {}
        }
        _reconcile_record(key)
        if activation_listener.is_valid():
                activation_listener.call(general_id, tactic_id, team_id, general_node)
        return true


# Every frame: drop records whose tactic ended or whose general fell, then
# reconcile the surviving records with the live unit roster.
func process(_delta: float) -> void:
        var dead_keys: Array[String] = []
        for key in _records:
                var record: Dictionary = _records[key]
                if not _record_still_valid(record):
                        dead_keys.append(str(key))
        for key in dead_keys:
                _strip_record(key)
        for key in _records.keys():
                _reconcile_record(str(key))


func clear() -> void:
        for key in _records.keys().duplicate():
                _strip_record(str(key))
        _records.clear()


# ------------------------------------------------- attack / defense queries

# Attack-time general_bonus effects, applied exactly when their scope describes
# the attack. Called from game.gd's get_tactical_attack_damage_multiplier.
func attack_damage_multiplier(attacker: Node, target: Node) -> float:
        var multiplier := 1.0
        if not is_instance_valid(attacker) or not is_instance_valid(target):
                return multiplier
        var team := int(attacker.get("team"))
        # Fox of War: every flank or rear attack his army lands while he leads
        # Pincer Flank hits 12% harder.
        if is_leading(team, "pincer_flank") and is_flank_or_rear_attack(attacker, target):
                multiplier *= 1.0 + effect_value(team, "pincer_flank", "attack_damage_percent")
        # Shadow Archer: Armor Piercing - archers and crossbowmen punch through
        # armored targets (armor > 0) 15% harder while he leads Volley Focus.
        if is_leading(team, "volley_focus") and _unit_id_in(attacker, ARCHER_UNIT_IDS):
                var target_data: Variant = target.get("soldier_data")
                if target_data != null and int(target_data.get("armor")) > 0:
                        multiplier *= 1.0 + effect_value(team, "volley_focus", "armor_piercing_percent")
        # Storm Marshal: cavalry ride down unarmored infantry and archers 15%
        # harder while he leads Heavy Lancers Charge.
        if is_leading(team, "heavy_lancers_charge") and _unit_id_in(attacker, CAVALRY_UNIT_IDS):
                var target_data: Variant = target.get("soldier_data")
                if target_data != null and int(target_data.get("armor")) <= 0 \
                                and _unit_id_in(target, UNARMORED_STRIKE_UNIT_IDS):
                        multiplier *= 1.0 + effect_value(team, "heavy_lancers_charge", "attack_damage_percent")
        # Phalanx Warden: his spearmen stab cavalry 20% harder while he leads
        # Unbreakable Phalanx.
        if is_leading(team, "unbreakable_phalanx") and _unit_id_in(attacker, ["spearman"]):
                var target_data: Variant = target.get("soldier_data")
                if target_data != null and str(target_data.get("unit_class")) == "cavalry":
                        multiplier *= 1.0 + effect_value(team, "unbreakable_phalanx", "attack_damage_percent")
        return multiplier


# Flank/rear geometry shared with the pincer monitor: an attacker inside the
# target's frontal cone (dot > 0.5 against its facing) is not flanking; a
# target without a facing order has no flanks to expose.
static func is_flank_or_rear_attack(attacker: Node, target: Node) -> bool:
        if not is_instance_valid(attacker) or not is_instance_valid(target):
                return false
        var facing: Variant = target.get("facing_direction")
        if not (facing is Vector2) or (facing as Vector2).length() < 0.1:
                return false
        if not bool(target.get("has_facing_order")):
                return false
        var direction_to_attacker: Vector2 = ((attacker.get("position") as Vector2) - (target.get("position") as Vector2)).normalized()
        return (facing as Vector2).normalized().dot(direction_to_attacker) <= FRONT_DOT_MINIMUM


# Raw data value of an effect while its tactic is led by this team's general;
# 0.0 when not led (so callers add `1.0 + value` and stay neutral).
func effect_value(team_id: int, tactic_id: String, effect: String) -> float:
        if not is_leading(team_id, tactic_id):
                return 0.0
        var definition: Dictionary = TacticDefinitionsScript.get_definition(tactic_id)
        for bonus in definition.get("general_bonus", []):
                if str(bonus.get("effect", "")) == effect:
                        return float(bonus.get("value", 0.0))
        return 0.0


# Ambush Cover's setup shortens by the general bonus while Shadow Archer leads
# it for this team (5s -> 3s with the shipped data).
func ambush_setup_time(team_id: int, base_time: float) -> float:
        var reduction := effect_value(team_id, "ambush_cover", "ambush_setup_time_seconds")
        if reduction <= 0.0:
                return base_time
        return maxf(0.5, base_time - reduction)


# Tower arrows (building-sourced projectiles) miss cavalry 10% of their damage
# while Storm Marshal leads Deep Raid for the target's team.
func tower_arrow_damage_multiplier(target_unit: Node) -> float:
        if not is_instance_valid(target_unit):
                return 1.0
        var team := int(target_unit.get("team"))
        if not is_leading(team, "deep_raid"):
                return 1.0
        if not _unit_id_in(target_unit, CAVALRY_UNIT_IDS):
                return 1.0
        return 1.0 - effect_value(team, "deep_raid", "tower_arrow_evasion_percent")


# ---------------------------------------------------------------- internals

func _make_key(team_id: int, tactic_id: String) -> String:
        return "%d:%s" % [team_id, tactic_id]


func _make_source_id(tactic_id: String, team_id: int) -> String:
        return "general_leadership:%s:%d" % [tactic_id, team_id]


func _resolve_general_node(team_id: int, general_id: String) -> Node:
        if not general_unit_provider.is_valid():
                return null
        var node: Variant = general_unit_provider.call(team_id, general_id)
        if node is Node and is_instance_valid(node) and int(node.get("health")) > 0:
                return node
        return null


func _record_still_valid(record: Dictionary) -> bool:
        if tactic_manager == null or not tactic_manager.is_tactic_active(str(record.get("tactic_id", "")), int(record.get("team", 0))):
                return false
        return _resolve_general_node(int(record.get("team", 0)), str(record.get("general_id", ""))) != null


func _strip_record(key: String) -> void:
        if not _records.has(key):
                return
        var record: Dictionary = _records[key]
        var source_id := str(record.get("source_id", ""))
        for unit_instance_id in record.get("applied", {}):
                var unit: Variant = record["applied"][unit_instance_id]
                if is_instance_valid(unit) and unit.has_method("remove_unit_modifiers_by_source"):
                        unit.call("remove_unit_modifiers_by_source", source_id)
        _records.erase(key)


# Rebuilds the desired modifier set for one led tactic and applies/removes the
# difference. Handles spawned units, deaths and condition flips (a shield wall
# being raised or a unit leaving tower coverage) without re-leading: a unit
# whose stat set changed gets its modifier replaced (add_unit_modifier with the
# same id and source is an idempotent replace).
func _reconcile_record(key: String) -> void:
        if not _records.has(key):
                return
        var record: Dictionary = _records[key]
        var source_id := str(record.get("source_id", ""))
        var definition: Dictionary = TacticDefinitionsScript.get_definition(str(record.get("tactic_id", "")))
        var team := int(record.get("team", 0))
        var general_node: Node = _resolve_general_node(team, str(record.get("general_id", "")))
        var desired: Dictionary = {}
        for bonus in definition.get("general_bonus", []):
                var effect := str(bonus.get("effect", ""))
                if is_deferred_effect(effect):
                        continue
                var plan: Dictionary = SCOPE_PLAN.get(str(bonus.get("scope", "")), {})
                if plan.is_empty() or str(plan.get("kind", "")) != "units":
                        continue
                var stat_modifiers := stat_modifiers_for_effect(effect, float(bonus.get("value", 0.0)))
                if stat_modifiers.is_empty():
                        continue
                var scope_units := _resolve_scope_units(plan, record, team, general_node)
                for unit in scope_units:
                        var existing: Dictionary = desired.get(unit, {})
                        for stat_name in stat_modifiers:
                                existing[stat_name] = stat_modifiers[stat_name]
                        desired[unit] = existing
        var source_modifiers := str(source_id)
        var applied: Dictionary = record.get("applied", {})
        var applied_stats: Dictionary = record.get("applied_stats", {})
        for unit in desired:
                var modifier_id := "%s:%d" % [source_modifiers, unit.get_instance_id()]
                var unit_stats: Dictionary = desired[unit]
                if applied.has(unit.get_instance_id()) and _same_stats(applied_stats.get(unit.get_instance_id(), {}), unit_stats):
                        continue
                if unit.has_method("add_unit_modifier") and bool(unit.call("add_unit_modifier", modifier_id, source_id, unit_stats)):
                        applied[unit.get_instance_id()] = unit
                        applied_stats[unit.get_instance_id()] = unit_stats.duplicate(true)
        for unit_instance_id in applied.keys().duplicate():
                if not desired.keys().has(applied[unit_instance_id]):
                        var unit: Variant = applied[unit_instance_id]
                        if is_instance_valid(unit) and unit.has_method("remove_unit_modifier"):
                                unit.call("remove_unit_modifier", "%s:%d" % [source_modifiers, int(unit_instance_id)])
                        applied.erase(unit_instance_id)
                        applied_stats.erase(unit_instance_id)
        record["applied"] = applied
        record["applied_stats"] = applied_stats
        _records[key] = record


static func _same_stats(left: Dictionary, right: Dictionary) -> bool:
        if left.size() != right.size():
                return false
        for stat_name in right:
                if not left.has(stat_name):
                        return false
                var left_spec: Dictionary = left[stat_name]
                var right_spec: Dictionary = right[stat_name]
                if str(left_spec.get("mode", "")) != str(right_spec.get("mode", "")):
                        return false
                if not is_equal_approx(float(left_spec.get("value", 0.0)), float(right_spec.get("value", 0.0))):
                        return false
        return true


func _resolve_scope_units(plan: Dictionary, record: Dictionary, team: int, general_node: Node) -> Array:
        var result: Array = []
        if bool(plan.get("participants", false)):
                for unit in record.get("participants", []):
                        if is_instance_valid(unit) and int(unit.get("health")) > 0 and int(unit.get("team")) == team:
                                result.append(unit)
                return result
        var wanted: Array = plan.get("unit_ids", [])
        if wanted.is_empty():
                return result
        for unit in _team_units(team):
                if not _unit_id_in(unit, wanted):
                        continue
                match str(plan.get("condition", "")):
                        "shield_raised":
                                if not bool(unit.get("shield_wall_active")):
                                        continue
                        "near_defensive":
                                if not _near_friendly_defensive_building(unit, team):
                                        continue
                        "inside_keep":
                                if not _inside_friendly_keep(unit, team):
                                        continue
                result.append(unit)
        if bool(plan.get("include_general", false)) and general_node != null:
                result.append(general_node)
        return result


func _team_units(team: int) -> Array:
        var result: Array = []
        if not units_provider.is_valid():
                return result
        var all_units: Variant = units_provider.call()
        if not (all_units is Array):
                return result
        for unit in all_units:
                if not is_instance_valid(unit) or int(unit.get("health")) <= 0:
                        continue
                if int(unit.get("team")) != team:
                        continue
                # Workers and medics support the economy; the general joins only when a
                # scope explicitly includes him.
                if unit.get("soldier_data") == null:
                        continue
                if _unit_id_in(unit, ["worker", "medic", "scout"]):
                        continue
                result.append(unit)
        return result


static func _unit_id_in(unit: Node, ids: Array) -> bool:
        var data: Variant = unit.get("soldier_data")
        if data == null:
                return false
        return ids.has(str(data.get("unit_id")))


static func _building_usable(building: Node, team: int) -> bool:
        return is_instance_valid(building) \
                and int(building.get("team")) == team \
                and int(building.get("health")) > 0 \
                and bool(building.get("is_complete"))


func _near_friendly_defensive_building(unit: Node, team: int) -> bool:
        if not buildings_provider.is_valid():
                return false
        var buildings: Variant = buildings_provider.call()
        if not (buildings is Array):
                return false
        for building in buildings:
                if not _building_usable(building, team):
                        continue
                if not DEFENSIVE_BUILDING_TYPES.has(str(building.get("building_type"))):
                        continue
                var coverage := float(building.get("attack_range"))
                if coverage <= 0.0:
                        coverage = KEEP_PERIMETER
                if (unit.get("position") as Vector2).distance_to(building.get("position")) <= coverage:
                        return true
        return false


func _inside_friendly_keep(unit: Node, team: int) -> bool:
        if not buildings_provider.is_valid():
                return false
        var buildings: Variant = buildings_provider.call()
        if not (buildings is Array):
                return false
        for building in buildings:
                if not _building_usable(building, team):
                        continue
                if str(building.get("building_type")) != "Keep":
                        continue
                if (unit.get("position") as Vector2).distance_to(building.get("position")) <= KEEP_PERIMETER:
                        return true
        return false
